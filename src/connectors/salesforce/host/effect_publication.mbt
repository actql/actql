///|
pub(all) suberror SalesforceEffectPublicationIssue {
  InvalidSalesforceEffectPublication
  ForeignSalesforceEffectPublication
  SalesforceEffectPublicationCapacity
  SalesforceEffectEvidence(InstalledSalesforceIssue)
  SalesforceEffectMapping(@catalog.ExecutionMappingIssue)
}

///|
/// Checked declaration and mappings restored from the adopted publication.
/// This value carries no credential, authorization or right to dispatch.
pub struct SalesforceEffectPublication {
  declaration : InstalledSalesforceDeclaration
  observation : @catalog.CatalogObservation
  describe_limits : @catalog.DescribeLimits
  max_observation_bytes : Int32
  environment_cid : String
  mappings : Array[@catalog.ExecutionMapping]
}

///|
priv struct RestoredSalesforcePublicationDeclaration {
  declaration : InstalledSalesforceDeclaration
  observation : @catalog.CatalogObservation
  describe_bytes : Array[Int32]
  describe_limits : @catalog.DescribeLimits
  max_observation_bytes : Int32
}

///|
pub fn SalesforceEffectPublication::environment_cid(self : Self) -> String {
  self.environment_cid
}

///|
pub fn SalesforceEffectPublication::mapping(
  self : Self,
  reference : String,
  cid : String,
) -> @catalog.ExecutionMapping? {
  self.mappings
  .iter()
  .find_first(mapping => {
    mapping.mapping_ref == reference && mapping.mapping_cid == cid
  })
}

///|
/// The Program has already admitted its Check Environment. Prove that the
/// reconstructed Catalog and Mappings are members of that same environment.
pub fn SalesforceEffectPublication::matches_environment(
  self : Self,
  environment : @environment.WireEnvironment,
) -> Bool {
  @environment.cid(environment) == self.environment_cid &&
  effect_environment_contains(
    environment,
    @environment.ConnectorCatalogs,
    self.declaration.declaration.catalog,
  ) &&
  self.mappings.all(mapping => {
    effect_environment_contains(
      environment,
      @environment.MappingContracts,
      mapping.body,
    )
  })
}

///|
fn effect_environment_contains(
  environment : @environment.WireEnvironment,
  section : @environment.Section,
  body : String,
) -> Bool {
  guard @sha.text_hex(body) is Ok(digest) else { return false }
  let cid = "sha256:" + digest
  for index in 0..<@environment.member_count(environment, section) {
    if @environment.member_at(environment, section, index) is Some(entry) &&
      @environment.member_cid(entry) == cid {
      return true
    }
  }
  false
}

///|
fn[A] require_effect_publication(
  result : Result[A, @decode.Issue],
) -> A raise SalesforceEffectPublicationIssue {
  result.unwrap_or_else(() => raise InvalidSalesforceEffectPublication)
}

///|
fn effect_publication_text(
  fields : @decode.ObjectView,
  field : String,
) -> String raise SalesforceEffectPublicationIssue {
  let value = require_effect_publication(
    @decode.required(fields, field).bind(@decode.text),
  )
  guard !value.is_empty() else { raise InvalidSalesforceEffectPublication }
  value
}

///|
fn effect_publication_integer(
  cursor : @decode.Cursor,
) -> Int32 raise SalesforceEffectPublicationIssue {
  let value = require_effect_publication(@decode.safe_integer(cursor))
  guard value >= 0L && value <= 2147483647L else {
    raise InvalidSalesforceEffectPublication
  }
  value.to_int()
}

///|
fn effect_publication_texts(
  cursor : @decode.Cursor,
) -> Array[String] raise SalesforceEffectPublicationIssue {
  require_effect_publication(@decode.elements(cursor)).map(value => {
    require_effect_publication(@decode.text(value))
  })
}

///|
fn effect_publication_optional_text(
  cursor : @decode.Cursor,
) -> String? raise SalesforceEffectPublicationIssue {
  if @decode.is_null(cursor) {
    None
  } else {
    Some(require_effect_publication(@decode.text(cursor)))
  }
}

///|
fn effect_publication_binding(
  cursor : @decode.Cursor,
) -> @catalog.CatalogObservationBinding raise SalesforceEffectPublicationIssue {
  let fields = require_effect_publication(
    @decode.closed_object(cursor, [
      "namespace_id", "principal", "environment", "connection_revision", "org_id",
      "site_key", "site_generation", "connector_registration", "connector_revision",
      "resource_origin", "run_invocation_cid", "dispatch_request_cid", "sync_occurrence",
    ]),
  )
  {
    namespace_id: effect_publication_text(fields, "namespace_id"),
    principal: effect_publication_text(fields, "principal"),
    environment: effect_publication_text(fields, "environment"),
    connection_revision: effect_publication_text(fields, "connection_revision"),
    org_id: effect_publication_text(fields, "org_id"),
    site_key: effect_publication_text(fields, "site_key"),
    site_generation: effect_publication_integer(
      require_effect_publication(@decode.required(fields, "site_generation")),
    ),
    connector_registration: effect_publication_text(
      fields, "connector_registration",
    ),
    connector_revision: effect_publication_text(fields, "connector_revision"),
    resource_origin: effect_publication_text(fields, "resource_origin"),
    run_invocation_cid: effect_publication_text(fields, "run_invocation_cid"),
    dispatch_request_cid: effect_publication_text(
      fields, "dispatch_request_cid",
    ),
    sync_occurrence: effect_publication_text(fields, "sync_occurrence"),
  }
}

///|
/// The adopted Host lends the checked named-Catalog write declarations.
pub fn salesforce_catalog_effect_writes(writes : @decode.Cursor) -> Bool {
  guard @decode.elements(writes) is Ok(writes) &&
    !writes.is_empty() &&
    writes.length() <= 16 else {
    return false
  }
  writes.all(write => {
    let selected = effect_publication_write(write) catch { _ => return false }
    match selected {
      (_, @catalog.UpsertByExternalId(key, _)) => @catalog.valid_api_name(key)
      (_, @catalog.CreateFromResult(_) | @catalog.UpdateById(_)) => true
      (_, @catalog.CreatePayload(_)) => false
    }
  })
}

///|
fn effect_publication_write(
  cursor : @decode.Cursor,
) -> (String, @catalog.ExecutionWrite) raise SalesforceEffectPublicationIssue {
  let fields = require_effect_publication(
    @decode.closed_object(cursor, [
      "resource", "kind", "fields", "key", "sources",
    ]),
  )
  let resource = effect_publication_text(fields, "resource")
  let kind = effect_publication_text(fields, "kind")
  let key = @decode.lookup(fields, "key")
  let fields_wire = @decode.lookup(fields, "fields")
  let sources = @decode.lookup(fields, "sources")
  let write : @catalog.ExecutionWrite = match
    (kind, fields_wire, key, sources) {
    ("update", Some(wire), None, None) =>
      UpdateById(effect_publication_texts(wire))
    ("upsert", Some(wire), Some(key), None) =>
      UpsertByExternalId(
        require_effect_publication(@decode.text(key)),
        effect_publication_texts(wire),
      )
    ("createFromResult", None, None, Some(wire)) =>
      CreateFromResult(
        require_effect_publication(@decode.elements(wire)).map(cursor => {
          let source = require_effect_publication(
            @decode.closed_object(cursor, ["target", "field", "nullBehavior"]),
          )
          {
            target: effect_publication_text(source, "target"),
            source: effect_publication_text(source, "field"),
            null_behavior: effect_publication_text(source, "nullBehavior"),
          }
        }),
      )
    _ => raise InvalidSalesforceEffectPublication
  }
  let field_count = match write {
    @catalog.CreateFromResult(sources) => sources.length()
    @catalog.UpdateById(fields)
    | @catalog.UpsertByExternalId(_, fields)
    | @catalog.CreatePayload(fields) => fields.length()
  }
  guard field_count >= 1 && field_count <= 100 else {
    raise InvalidSalesforceEffectPublication
  }
  (resource, write)
}

///|
let published_salesforce_source_fields : Array[String] = [
  "binding", "catalog_cid", "complete", "connector_id", "evidence", "observation_cid",
  "resource_states", "resources", "version",
]

///|
fn restore_salesforce_publication_declaration(
  site : InstalledSalesforceSite,
  source : @decode.Cursor,
  connector_id : String,
  resources : Array[String],
  declaration_limits : @catalog.DeclarationLimits,
  fund : (@execution.ExecutionCapacity) -> Bool,
  resource_catalog~ : Bool = false,
) -> RestoredSalesforcePublicationDeclaration raise SalesforceEffectPublicationIssue {
  let fields = require_effect_publication(
    @decode.closed_object(source, published_salesforce_source_fields),
  )
  guard effect_publication_text(fields, "version") ==
    "actql-salesforce-publication/0.1" &&
    require_effect_publication(
      @decode.required(fields, "complete").bind(@decode.boolean),
    ) ==
    false &&
    effect_publication_text(fields, "connector_id") == connector_id &&
    effect_publication_texts(
      require_effect_publication(@decode.required(fields, "resources")),
    ) ==
    resources else {
    raise ForeignSalesforceEffectPublication
  }
  let binding = effect_publication_binding(
    require_effect_publication(@decode.required(fields, "binding")),
  )
  guard site_binding_matches(site, binding) else {
    raise ForeignSalesforceEffectPublication
  }
  let evidence = require_effect_publication(
    @decode.required(fields, "evidence"),
  )
  let named = restore_named_effect_observation(
    site, binding, evidence, connector_id, resources, declaration_limits, fund,
  )
  let observation = named.observation
  guard observation.cid == effect_publication_text(fields, "observation_cid") else {
    raise ForeignSalesforceEffectPublication
  }
  guard initialization_declaration_construction_capacity(
      @catalog.catalog_observation_construction_dimensions(observation),
      named.observation_units,
      named.name_lengths,
      named.binding_units,
      connector_id.length(),
      connector_revision.length(),
      named.describe_limits,
      named.observation_bytes,
      declaration_limits,
      resource_catalog~,
    )
    is Some(quote) &&
    fund(quote) else {
    raise SalesforceEffectPublicationCapacity
  }
  match
    restore_installed_salesforce_declaration(
      site,
      observation,
      connector_id,
      effect_publication_text(fields, "catalog_cid"),
      declaration_limits,
    ) {
    Ok(declaration) =>
      {
        declaration,
        observation,
        describe_bytes: named.describe_bytes,
        describe_limits: named.describe_limits,
        max_observation_bytes: named.max_observation_bytes,
      }
    Err(issue) => raise SalesforceEffectEvidence(issue)
  }
}

///|
priv struct RestoredNamedEffectObservation {
  observation : @catalog.CatalogObservation
  describe_bytes : Array[Int32]
  describe_limits : @catalog.DescribeLimits
  max_observation_bytes : Int32
  observation_bytes : Int32
  observation_units : Int32
  name_lengths : Array[Int32]
  binding_units : Int32
}

///|
fn restore_named_effect_observation(
  site : InstalledSalesforceSite,
  binding : @catalog.CatalogObservationBinding,
  evidence : @decode.Cursor,
  connector_id : String,
  resources : Array[String],
  declaration_limits : @catalog.DeclarationLimits,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> RestoredNamedEffectObservation raise SalesforceEffectPublicationIssue {
  let evidence = require_effect_publication(
    @decode.closed_object(evidence, [
      "version", "names", "outcomes", "describeBodyBase64", "describeUseCids", "describeResponseSha256",
      "describeLimits", "maxObservationBytes", "observationJson",
    ]),
  )
  guard effect_publication_text(evidence, "version") ==
    "actql-salesforce-named-evidence/0.1" &&
    effect_publication_texts(
      require_effect_publication(@decode.required(evidence, "names")),
    ) ==
    resources else {
    raise ForeignSalesforceEffectPublication
  }
  let outcomes = require_effect_publication(
    @decode.required(evidence, "outcomes").bind(@decode.elements),
  ).map(effect_publication_integer)
  let uses = require_effect_publication(
    @decode.required(evidence, "describeUseCids").bind(@decode.elements),
  ).map(effect_publication_optional_text)
  let digests = require_effect_publication(
    @decode.required(evidence, "describeResponseSha256").bind(@decode.elements),
  ).map(effect_publication_optional_text)
  let encoded_bodies = require_effect_publication(
    @decode.required(evidence, "describeBodyBase64").bind(@decode.elements),
  ).map(effect_publication_optional_text)
  let limits = require_effect_publication(
    @decode.required(evidence, "describeLimits").bind(cursor => {
      @decode.closed_object(cursor, [
        "maxBytes", "maxNodes", "maxDepth", "maxFields", "maxNameUnits",
      ])
    }),
  )
  let limit = field => {
    effect_publication_integer(
      require_effect_publication(@decode.required(limits, field)),
    )
  }
  let describe_limits : @catalog.DescribeLimits = {
    max_bytes: limit("maxBytes"),
    max_nodes: limit("maxNodes"),
    max_depth: limit("maxDepth"),
    max_fields: limit("maxFields"),
    max_name_units: limit("maxNameUnits"),
  }
  let observation_wire = effect_publication_text(evidence, "observationJson")
  let maximum = effect_publication_integer(
    require_effect_publication(
      @decode.required(evidence, "maxObservationBytes"),
    ),
  )
  guard @scalar.utf8_length_within(observation_wire, maximum)
    is Some(observation_bytes) else {
    raise InvalidSalesforceEffectPublication
  }
  let name_lengths = resources.map(name => name.length())
  let binding_units = observation_wire.length() +
    site.namespace_id.length() +
    site.principal.length() +
    site.environment.length() +
    site.connection_revision.length() +
    site.org_id.length() +
    site.site_key.length() +
    site.resource_origin.length()
  guard initialization_observation_construction_capacity(
      encoded_bodies,
      observation_wire.length(),
      name_lengths,
      binding_units,
      connector_id.length(),
      connector_revision.length(),
      describe_limits,
      observation_bytes,
      declaration_limits,
    )
    is Some(quote) &&
    fund(quote) else {
    raise SalesforceEffectPublicationCapacity
  }
  let bodies = encoded_bodies.map(encoded => {
    match encoded {
      None => None
      Some(value) => {
        let body = @base64.decode(value[:]) catch {
          _ => raise InvalidSalesforceEffectPublication
        }
        Some(body)
      }
    }
  })
  let observation = match
    recover_installed_salesforce_observation(
      site,
      observation_wire,
      binding.run_invocation_cid,
      binding.dispatch_request_cid,
      binding.sync_occurrence,
      resources,
      bodies,
      outcomes,
      uses,
      digests,
      describe_limits,
      observation_bytes,
      None,
    ) {
    Ok(value) => value
    Err(issue) => raise SalesforceEffectEvidence(issue)
  }
  {
    observation,
    describe_bytes: bodies.map(body => body.map(Bytes::length).unwrap_or(0)),
    describe_limits,
    max_observation_bytes: maximum,
    observation_bytes,
    observation_units: observation_wire.length(),
    name_lengths,
    binding_units,
  }
}

///|
/// Recover a read declaration from the selected publication and the existing
/// Site binding. The retained Describe evidence is checked by the same
/// original restorer used for Effect installation.
pub fn restore_selected_salesforce_source_publication(
  site : InstalledSalesforceSite,
  publication : @decode.Cursor,
  connector_id : String,
  resources : Array[String],
  declaration_limits : @catalog.DeclarationLimits,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> (
  InstalledSalesforceDeclaration,
  @local.InstalledDiscoveryCatalog,
  @catalog.DescribeLimits,
) raise SalesforceEffectPublicationIssue {
  guard @decode.lookup_original_field(publication, "resource_states").bind(
      @decode.array_length,
    )
    is Some(_) else {
    raise InvalidSalesforceEffectPublication
  }
  let original = restore_salesforce_publication_declaration(
    site,
    publication,
    connector_id,
    resources,
    declaration_limits,
    fund,
    resource_catalog=true,
  )
  let discovery = installed_salesforce_resource_catalog(
    original.observation,
    original.declaration,
  )
  (
    original.declaration,
    discovery.discovery_catalog(),
    original.describe_limits,
  )
}

///|
/// Restore the existing 0.1 publication against the installed Site and the
/// profile's authored writes. The unchanged Catalog and Mapping owners
/// reconstruct the checked facts from retained evidence, without provider I/O.
fn restore_salesforce_effect_publication(
  site : InstalledSalesforceSite,
  connector_id : String,
  writes : @decode.Cursor,
  publication : @decode.Cursor,
  expected_environment : String?,
  declaration_limits : @catalog.DeclarationLimits,
  mapping_limits : @catalog.DeclarationLimits,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> SalesforceEffectPublication raise SalesforceEffectPublicationIssue {
  let record = require_effect_publication(
    @decode.closed_object(publication, [
      "environment_cid", "mappings", "source", "version",
    ]),
  )
  let environment_cid = effect_publication_text(record, "environment_cid")
  guard effect_publication_text(record, "version") ==
    "actql-salesforce-effect-publication/0.1" &&
    @publication.valid_contract_cid(environment_cid) &&
    expected_environment.map_or(true, cid => environment_cid == cid) else {
    raise ForeignSalesforceEffectPublication
  }
  let writes = require_effect_publication(@decode.elements(writes))
  let entries = require_effect_publication(
    @decode.required(record, "mappings").bind(@decode.elements),
  )
  guard !writes.is_empty() &&
    writes.length() <= 16 &&
    entries.length() == writes.length() else {
    raise InvalidSalesforceEffectPublication
  }
  let requests = writes.map(effect_publication_write)
  let resources : Array[String] = []
  for index, request in requests {
    guard !requests[0:index].contains(request) else {
      raise InvalidSalesforceEffectPublication
    }
    if !resources.contains(request.0) {
      resources.push(request.0)
    }
  }
  let {
    declaration,
    observation,
    describe_bytes,
    describe_limits,
    max_observation_bytes,
  } = restore_salesforce_publication_declaration(
    site,
    require_effect_publication(@decode.required(record, "source")),
    connector_id,
    resources,
    declaration_limits,
    fund,
  )
  let mappings = entries.mapi((index, cursor) => {
    let entry = require_effect_publication(
      @decode.closed_object(cursor, ["mapping_cid", "mapping_ref", "write"]),
    )
    let (resource, write) = requests[index]
    guard effect_publication_write(
        require_effect_publication(@decode.required(entry, "write")),
      ) ==
      (resource, write) else {
      raise ForeignSalesforceEffectPublication
    }
    let (fields, sources, key) = match write {
      @catalog.CreateFromResult(sources) => ([], sources, "")
      @catalog.UpdateById(fields) => (fields, [], "")
      @catalog.UpsertByExternalId(key, fields) => (fields, [], key)
      @catalog.CreatePayload(fields) => (fields, [], "")
    }
    let source_units = sources
      .iter()
      .fold(init=0, (size, source) => {
        size +
        source.target.length() +
        source.source.length() +
        source.null_behavior.length()
      })
    let field_units = fields
      .iter()
      .fold(init=0, (size, field) => size + field.length())
    guard resources.search(resource) is Some(resource_index) &&
      execution_mapping_construction_capacity(
        fields.length(),
        field_units,
        sources.length(),
        source_units,
        key.length(),
        resource.length(),
        connector_id.length(),
        connector_revision.length(),
        describe_bytes[resource_index],
        describe_limits.max_fields,
        mapping_limits,
      )
      is Some(quote) &&
      fund(quote) else {
      raise SalesforceEffectPublicationCapacity
    }
    let mapping = match
      @catalog.prepare_execution_mapping(
        declaration.declaration,
        resource,
        write,
        mapping_limits,
      ) {
      Ok(value) => value
      Err(issue) => raise SalesforceEffectMapping(issue)
    }
    guard mapping.mapping_cid == effect_publication_text(entry, "mapping_cid") &&
      mapping.mapping_ref == effect_publication_text(entry, "mapping_ref") else {
      raise ForeignSalesforceEffectPublication
    }
    mapping
  })
  {
    declaration,
    observation,
    describe_limits,
    max_observation_bytes,
    environment_cid,
    mappings,
  }
}

///|
/// Lend the original declaration for Check after restoring its existing
/// provider publication. The caller supplies the Account visibility test.
pub fn installed_salesforce_effect_declaration(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  visible : (String) -> Bool,
) -> Result[
  @installed_effect.InstalledHttpEffectPublishedDeclaration,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  verified_salesforce_effect_publication(input).map(original => {
    let (restored, declaration) = original
    let mappings = restored.mappings.filter(mapping => visible(mapping.resource))
    @installed_effect.installed_http_effect_published_declaration(
      declaration,
      if mappings.is_empty() {
        None
      } else {
        Some(mappings.map(mapping => mapping.body))
      },
    )
  })
}

///|
/// Restore the original once, then check its full issued Environment before
/// lending the declaration or any individual Mapping to a composed Run.
fn verified_salesforce_effect_publication(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
) -> Result[
  (SalesforceEffectPublication, @rows.RowDeclaration),
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard installed_salesforce_published_effect_site(input.site) is Some(site) &&
    input.site.fields
    .get("apiVersion")
    .bind(value => @decode.text(value).to_option())
    is Some(_) else {
    return Err(InvalidConfiguration)
  }
  let restored = restore_salesforce_effect_publication(
    site,
    input.connector_id,
    input.writes,
    input.publication,
    None,
    { max_bytes: 4000000, max_nodes: 400000, max_depth: 64, },
    { max_bytes: 400000, max_nodes: 40000, max_depth: 64, },
    quote => {
      (input.fund)(
        @execution.execution_capacity_retained_bytes(quote),
        @execution.execution_capacity_execution_bytes(quote),
      )
    },
  ) catch {
    SalesforceEffectPublicationCapacity => return Err(ConfigurationCapacity)
    _ => return Err(InvalidConfiguration)
  }
  guard installed_salesforce_row_declaration(restored.declaration)
    is Ok(declaration) else {
    return Err(InvalidConfiguration)
  }
  (input.publication_environment)(
    declaration,
    restored.mappings.map(mapping => mapping.body),
  ).bind(cid => {
    if cid == restored.environment_cid {
      Ok((restored, declaration))
    } else {
      Err(InvalidConfiguration)
    }
  })
}

///|
fn installed_salesforce_published_effect_site(
  site : @installed_effect.InstalledHttpEffectPublishedSite,
) -> InstalledSalesforceSite? {
  let field = name => {
    site.fields.get(name).bind(value => @decode.text(value).to_option())
  }
  guard field("orgId") is Some(org) &&
    field("connectionRevision") is Some(revision) else {
    return None
  }
  installed_salesforce_site(
    site.namespace_id,
    site.principal,
    site.environment,
    revision,
    org,
    site.site_key,
    site.site_generation,
    site.origin,
  ).to_option()
}

///|
/// Restore the existing CLI connection assertion from the adopted Effect Site.
pub fn installed_salesforce_effect_command(
  site : @installed_effect.InstalledHttpEffectPublishedSite,
) -> @local.InstalledHttpSourceCommandCredential? {
  guard installed_salesforce_published_effect_site(site) is Some(binding) &&
    site.fields.get("cliAlias").bind(value => @decode.text(value).to_option())
    is Some(org_alias) &&
    site.fields
    .get("cliUsername")
    .bind(value => @decode.text(value).to_option())
    is Some(username) else {
    return None
  }
  salesforce_query_command_credential(binding, org_alias, username)
}

///|
/// Restore the installed publication before authorizing the provider-specific
/// check for an absent Upsert target.
pub fn admit_installed_salesforce_effect_target(
  input : @installed_effect.InstalledHttpEffectPublishedTargetInput,
) -> Result[
  @installed_effect.InstalledHttpEffectMissingTarget?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let (restored, _) = match
    verified_salesforce_effect_publication({
      connector_id: input.connector_id,
      writes: input.writes,
      site: input.site,
      publication: input.publication,
      publication_bytes: input.publication_bytes,
      publication_environment: input.publication_environment,
      project_scope: None,
      fund: input.fund,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard effect_environment_contains(
      input.environment,
      @environment.ConnectorCatalogs,
      restored.declaration.declaration.catalog,
    ) &&
    (input.members_match)((kind, reference, cid) => {
      guard restored.mapping(reference, cid) is Some(mapping) &&
        effect_environment_contains(
          input.environment,
          @environment.MappingContracts,
          mapping.body,
        ) else {
        return false
      }
      match (kind, mapping.operation) {
        ("create", @catalog.WriteCreate)
        | ("update", @catalog.WriteUpdateById)
        | ("upsert", @catalog.WriteUpsertByExternalId(_)) => true
        _ => false
      }
    }) else {
    return Err(InvalidConfiguration)
  }
  Ok(
    @catalog.registered_missing_target_read(input.operation, input.path).map(read => {
      operation: read.operation,
      path: read.path,
    }),
  )
}
