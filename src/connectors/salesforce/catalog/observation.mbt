///|
/// This is the identity of one authorized catalog observation, not a static
/// Connector Catalog or a grant to use the observed resources later.
#derive(Eq, Debug)
pub(all) struct CatalogObservationBinding {
  namespace_id : String
  principal : String
  environment : String
  connection_revision : String
  org_id : String
  site_key : String
  site_generation : Int32
  connector_registration : String
  connector_revision : String
  resource_origin : String
  run_invocation_cid : String
  dispatch_request_cid : String
  sync_occurrence : String
}

///|
#derive(Eq, Debug)
pub(all) enum CatalogObservationIssue {
  IncompleteSync
  InvalidBinding
  InvalidUseEvidence
  EvidenceCountMismatch
  OutputLimit
  ForeignBinding
  DescribeUnavailable(DescribeFailure)
  Resource(ResourceSelectionIssue)
}

///|
pub struct CatalogObservation {
  names : Array[String]
  outcomes : Array[ResourceDescribeOutcome]
  coverage : @environment.ResourceCatalogCoverage
  binding : CatalogExecutionBinding
  body : String
  cid : String
}

///|
/// A refresh is a new observation and may use a new sync dispatch. Its
/// execution authority, connection, and Site generation must remain exact.
fn catalog_site_execution_binding_matches(
  prior : CatalogObservationBinding,
  current : CatalogObservationBinding,
) -> Bool {
  prior.namespace_id == current.namespace_id &&
  prior.principal == current.principal &&
  prior.environment == current.environment &&
  prior.connection_revision == current.connection_revision &&
  prior.org_id == current.org_id &&
  prior.site_key == current.site_key &&
  prior.site_generation == current.site_generation &&
  prior.connector_registration == current.connector_registration &&
  prior.connector_revision == current.connector_revision &&
  prior.resource_origin == current.resource_origin &&
  prior.run_invocation_cid == current.run_invocation_cid
}

///|
fn copy_resource(resource : ResourceMetadata) -> ResourceMetadata {
  let fields = []
  for field in resource.fields {
    fields.push({ ..field, reference_to: field.reference_to.copy(), })
  }
  { ..resource, fields, }
}

///|
fn copy_outcome(outcome : ResourceDescribeOutcome) -> ResourceDescribeOutcome {
  match outcome {
    Described(resource) => Described(copy_resource(resource))
    Unavailable(reason) => Unavailable(reason)
    Pending => Pending
  }
}

///|
fn observation_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for index in 7..<71 {
    let character = value[index]
    if !((character >= '0' && character <= '9') ||
      (character >= 'a' && character <= 'f')) {
      return false
    }
  }
  true
}

///|
fn observation_digest(value : String) -> Bool {
  value.length() == 64 && observation_cid("sha256:" + value)
}

///|
pub fn catalog_response_sha256(bytes : Bytes) -> String {
  @sha.hex(bytes)
}

///|
fn observation_binding_valid(binding : CatalogObservationBinding) -> Bool {
  !binding.namespace_id.is_empty() &&
  !binding.principal.is_empty() &&
  !binding.environment.is_empty() &&
  !binding.connection_revision.is_empty() &&
  canonical_write_record_id(binding.org_id) is Some(_) &&
  !binding.site_key.is_empty() &&
  binding.site_generation >= 0 &&
  !binding.connector_registration.is_empty() &&
  !binding.connector_revision.is_empty() &&
  !binding.resource_origin.is_empty() &&
  observation_cid(binding.run_invocation_cid) &&
  observation_cid(binding.dispatch_request_cid) &&
  !binding.sync_occurrence.is_empty()
}

///|
fn observation_failure_name(failure : DescribeFailure) -> String {
  match failure {
    PermissionDenied => "permission_denied"
    RateLimited => "rate_limited"
    ProviderUnavailable => "provider_unavailable"
    TransportInterrupted => "transport_interrupted"
    InvalidMetadata => "invalid_metadata"
    Cancelled => "cancelled"
    NotFound => "not_found"
  }
}

///|
fn observation_field(
  writer : @encode.Writer,
  name : String,
  value : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, name)
  @encode.string_value(writer, value)
}

///|
fn emit_observation(
  sync : CatalogSync,
  binding : CatalogExecutionBinding,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  max_bytes : Int32,
) -> Result[String, CatalogObservationIssue] {
  let writer = @encode.writer(max_bytes, 100000, 4) catch {
    _ => return Err(OutputLimit)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "binding")
    match binding {
      SiteCatalog(binding) => {
        @encode.begin_object(writer)
        observation_field(
          writer,
          "connection_revision",
          binding.connection_revision,
        )
        observation_field(
          writer,
          "connector_registration",
          binding.connector_registration,
        )
        observation_field(
          writer,
          "connector_revision",
          binding.connector_revision,
        )
        observation_field(
          writer,
          "dispatch_request_cid",
          binding.dispatch_request_cid,
        )
        observation_field(writer, "environment", binding.environment)
        observation_field(writer, "org_id", binding.org_id)
        observation_field(writer, "principal", binding.principal)
        observation_field(writer, "resource_origin", binding.resource_origin)
        observation_field(
          writer,
          "run_invocation_cid",
          binding.run_invocation_cid,
        )
        @encode.key(writer, "site_generation")
        @encode.number_value(writer, binding.site_generation.to_double())
        observation_field(writer, "site_key", binding.site_key)
        observation_field(writer, "sync_occurrence", binding.sync_occurrence)
        observation_field(writer, "namespace_id", binding.namespace_id)
        @encode.end_object(writer)
      }
      DirectLocalCatalog(binding) =>
        emit_local_observation_binding(writer, binding)
    }
    @encode.key(writer, "listed_resources")
    @encode.begin_array(writer)
    for index in 0..<sync.listing.selected.length() {
      let entry = sync.listing.selected[index]
      @encode.begin_object(writer)
      observation_field(writer, "name", entry.name)
      @encode.key(writer, "outcome")
      @encode.string_value(writer, observation_outcome_name(sync.outcomes[index]))
      @encode.key(writer, "response_sha256")
      match describe_response_sha256[index] {
        Some(value) => @encode.string_value(writer, value)
        None => @encode.null_value(writer)
      }
      @encode.key(writer, "use_cid")
      match describe_use_cids[index] {
        Some(value) => @encode.string_value(writer, value)
        None => @encode.null_value(writer)
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    // A named, describe-only sync observed no listing.
    if sync.listed {
      observation_field(
        writer,
        "listing_response_sha256",
        sync.listing.response_sha256,
      )
      observation_field(writer, "listing_use_cid", list_use_cid)
    } else {
      @encode.key(writer, "listing_response_sha256")
      @encode.null_value(writer)
      @encode.key(writer, "listing_use_cid")
      @encode.null_value(writer)
    }
    @encode.key(writer, "truncated")
    @encode.bool_value(writer, sync.listing.truncated)
    observation_field(
      writer,
      "version",
      catalog_binding_observation_version(binding),
    )
    @encode.end_object(writer)
  } catch {
    _ => return Err(OutputLimit)
  }
  let body = @encode.finish(writer) catch { _ => return Err(OutputLimit) }
  Ok(body)
}

///|
/// The durable Store must retain this body and the referenced response bytes
/// before the observation can be used as retained Run evidence.
pub fn prepare_catalog_observation(
  sync : CatalogSync,
  binding : CatalogObservationBinding,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  max_bytes : Int32,
) -> Result[CatalogObservation, CatalogObservationIssue] {
  prepare_owned_catalog_observation(
    sync,
    SiteCatalog(binding),
    list_use_cid,
    describe_use_cids,
    describe_response_sha256,
    max_bytes,
  )
}

///|
fn prepare_owned_catalog_observation(
  sync : CatalogSync,
  binding : CatalogExecutionBinding,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  max_bytes : Int32,
) -> Result[CatalogObservation, CatalogObservationIssue] {
  if !sync.finished || sync.next_index != sync.outcomes.length() {
    return Err(IncompleteSync)
  }
  if !catalog_binding_valid(binding) {
    return Err(InvalidBinding)
  }
  if sync.listed && !observation_cid(list_use_cid) {
    return Err(InvalidUseEvidence)
  }
  if !sync.listed && list_use_cid != "" {
    return Err(InvalidUseEvidence)
  }
  if describe_use_cids.length() != sync.outcomes.length() ||
    describe_response_sha256.length() != sync.outcomes.length() {
    return Err(EvidenceCountMismatch)
  }
  for index in 0..<describe_use_cids.length() {
    match
      (
        sync.outcomes[index],
        describe_use_cids[index],
        describe_response_sha256[index],
      ) {
      (Described(resource), Some(value), Some(digest)) if observation_cid(value) &&
        digest == resource.response_sha256 => ()
      (Described(_), _, _) => return Err(InvalidUseEvidence)
      (_, Some(value), Some(digest)) if observation_cid(value) &&
        observation_digest(digest) => ()
      (_, None, None) => ()
      _ => return Err(InvalidUseEvidence)
    }
  }
  let body = match
    emit_observation(
      sync, binding, list_use_cid, describe_use_cids, describe_response_sha256, max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let names = []
  let outcomes = []
  for index in 0..<sync.listing.selected.length() {
    names.push(sync.listing.selected[index].name)
    outcomes.push(copy_outcome(sync.outcomes[index]))
  }
  Ok({
    names,
    outcomes,
    coverage: if !sync.listed {
      NamedResources
    } else if sync.listing.truncated {
      TruncatedListing
    } else {
      CompleteListing
    },
    binding,
    body,
    cid: "sha256:" + @sha.hex(@utf8.encode(body)),
  })
}

///|
pub fn catalog_observation_json(value : CatalogObservation) -> String {
  value.body
}

///|
pub fn catalog_observation_identity(value : CatalogObservation) -> String {
  value.cid
}

///|
/// A historical observation can be projected only under its exact owner.
/// This check does not authorize current metadata disclosure or execution.
pub fn catalog_observation_matches_binding(
  observation : CatalogObservation,
  current : CatalogObservationBinding,
) -> Bool {
  observation.binding == SiteCatalog(current)
}

///|
/// Complete means the listing was not truncated and every listed Resource
/// was described. Per-Resource use can still be possible when this is false.
pub fn catalog_observation_is_complete(
  observation : CatalogObservation,
) -> Bool {
  if !(observation.coverage is CompleteListing) {
    return false
  }
  for outcome in observation.outcomes {
    match outcome {
      Described(_) => ()
      _ => return false
    }
  }
  true
}

///|
/// Equal content in a different connection or Site generation is not the
/// observation admitted for this execution. Current authority remains separate.
pub fn catalog_observation_resource(
  observation : CatalogObservation,
  current : CatalogObservationBinding,
  name : String,
) -> Result[ResourceMetadata, CatalogObservationIssue] {
  catalog_owned_observation_resource(observation, SiteCatalog(current), name)
}

///|
fn catalog_owned_observation_resource(
  observation : CatalogObservation,
  current : CatalogExecutionBinding,
  name : String,
) -> Result[ResourceMetadata, CatalogObservationIssue] {
  match catalog_owned_observation_resource_outcome(observation, current, name) {
    Ok(Described(resource)) => Ok(resource)
    Ok(Unavailable(reason)) => Err(DescribeUnavailable(reason))
    Ok(Pending) => Err(IncompleteSync)
    Err(issue) => Err(issue)
  }
}

///|
/// A bounded metadata display projection. The owner checks disclosure first.
pub fn catalog_owned_observation_summary_json(
  observation : CatalogObservation,
  current : CatalogExecutionBinding,
  resource_name : String,
  max_bytes : Int32,
) -> Result[String, CatalogObservationIssue] {
  if current != observation.binding {
    return Err(ForeignBinding)
  }
  for index in 0..<observation.names.length() {
    if observation.names[index] == resource_name {
      return match observation.outcomes[index] {
        Described(resource) => resource_summary_json(resource, max_bytes)
        Unavailable(reason) => Err(DescribeUnavailable(reason))
        Pending => Err(IncompleteSync)
      }
    }
  }
  Err(Resource(if observation.coverage is CompleteListing { NotVisible } else { ListingTruncated }))
}

///|
fn resource_summary_json(
  resource : ResourceMetadata,
  max_bytes : Int32,
) -> Result[String, CatalogObservationIssue] {
  let writer = @encode.writer(max_bytes, 100000, 5) catch {
    _ => return Err(OutputLimit)
  }
  try {
    @encode.begin_object(writer)
    observation_field(writer, "name", resource.name)
    @encode.key(writer, "queryable")
    @encode.bool_value(writer, resource.queryable)
    @encode.key(writer, "createable")
    @encode.bool_value(writer, resource.createable)
    @encode.key(writer, "updateable")
    @encode.bool_value(writer, resource.updateable)
    @encode.key(writer, "fields")
    @encode.begin_array(writer)
    for field in resource.fields {
      @encode.begin_object(writer)
      observation_field(writer, "name", field.name)
      observation_field(writer, "native_type", field.native_type)
      @encode.key(writer, "nullable")
      @encode.bool_value(writer, field.nullable)
      @encode.key(writer, "nullability_confirmed")
      @encode.bool_value(writer, field.nullability_confirmed)
      @encode.key(writer, "defaulted_on_create")
      @encode.bool_value(writer, field.defaulted_on_create)
      @encode.key(writer, "default_on_create_confirmed")
      @encode.bool_value(writer, field.default_on_create_confirmed)
      @encode.key(writer, "createable")
      @encode.bool_value(writer, field.createable)
      @encode.key(writer, "updateable")
      @encode.bool_value(writer, field.updateable)
      @encode.key(writer, "filterable")
      @encode.bool_value(writer, field.filterable.enabled())
      @encode.key(writer, "sortable")
      @encode.bool_value(writer, field.sortable.enabled())
      @encode.key(writer, "external_id")
      @encode.bool_value(writer, field.external_id)
      @encode.key(writer, "unique")
      @encode.bool_value(writer, field.unique)
      @encode.key(writer, "case_sensitive")
      match field.case_sensitive {
        Some(value) => @encode.bool_value(writer, value)
        None => @encode.null_value(writer)
      }
      @encode.key(writer, "reference_to")
      @encode.begin_array(writer)
      for name in field.reference_to {
        @encode.string_value(writer, name)
      }
      @encode.end_array(writer)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.end_object(writer)
  } catch {
    _ => return Err(OutputLimit)
  }
  let body = @encode.finish(writer) catch { _ => return Err(OutputLimit) }
  Ok(body)
}

///|
fn observation_outcome_name(outcome : ResourceDescribeOutcome) -> String {
  match outcome {
    Described(_) => "described"
    Unavailable(reason) => observation_failure_name(reason)
    Pending => "pending"
  }
}

///|
/// At an installed observation's original index, borrow only its name and
/// the outcome label. The caller checks disclosure before returning the pair.
pub fn catalog_observation_discovery_entry(
  observation : CatalogObservation,
  index : Int,
) -> (String, String) {
  (observation.names[index], observation_outcome_name(observation.outcomes[index]))
}

///|
/// A failed describe is an incomplete observation, not proof of absence.
/// This accessor does not grant disclosure or current execution authority.
pub fn catalog_observation_resource_outcome(
  observation : CatalogObservation,
  current : CatalogObservationBinding,
  name : String,
) -> Result[ResourceDescribeOutcome, CatalogObservationIssue] {
  catalog_owned_observation_resource_outcome(
    observation,
    SiteCatalog(current),
    name,
  )
}

///|
fn catalog_owned_observation_resource_outcome(
  observation : CatalogObservation,
  current : CatalogExecutionBinding,
  name : String,
) -> Result[ResourceDescribeOutcome, CatalogObservationIssue] {
  if current != observation.binding {
    return Err(ForeignBinding)
  }
  for index in 0..<observation.names.length() {
    if observation.names[index] == name {
      return Ok(copy_outcome(observation.outcomes[index]))
    }
  }
  Err(
    Resource(
      if observation.coverage is CompleteListing {
        NotVisible
      } else {
        ListingTruncated
      },
    ),
  )
}
