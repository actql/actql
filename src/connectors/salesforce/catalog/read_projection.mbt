///|
#derive(Eq, Debug)
pub(all) enum ReadProjectionIssue {
  Observation(CatalogObservationIssue)
  Describe(DescribeIssue)
  Requirement(ResourceRequirementIssue)
  EmptyProjection
  QueryLimit
  UnconfirmedNullability(String)
  UnsupportedReadType(String)
  ForeignCurrentObservation
  SchemaChanged(String)
}

///|
/// A provider-specific, pure candidate derived from one supplied observation.
/// It grants neither current source authority nor an executable acquisition.
pub struct ReadProjection {
  observation_cid : String?
  binding : CatalogExecutionBinding
  resource : String
  fields : Array[FieldMetadata]
  field_components : Array[Array[(String, FieldMetadata)]]
  contracts : Array[@contract.Contract]
  soql : String
  max_soql_bytes : Int32
  prefiltered : Bool
  id_sortable : Bool
  ordered_by_id : Bool
  row_limit : Int32?
}

///|
#derive(Eq, Debug)
pub(all) enum ExactIntComparison {
  Equal
  Less
  LessEqual
  Greater
  GreaterEqual
}

///|
pub(all) enum ReadComparison {
  IntComparison(String, ExactIntComparison, Int32)
  BooleanEquals(String, Bool)
}

///|
/// Only wire forms with an exact, lossless ActQL value admission are
/// enabled. A `datetime` is admitted after its one documented UTC spelling
/// (`+0000`) is written with `Z`, and Number, Currency and Percent as `decimal(P,S)`
/// from its reply's original number text. `time` is not admitted here.
fn read_field_contract(
  field : FieldMetadata,
  components~ : Array[(String, FieldMetadata)] = [],
) -> @contract.Contract? {
  if field.native_type == "location" {
    return geolocation_contract(field, components)
  }
  if field.native_type == "address" {
    return address_contract(field, components)
  }
  let kind = match field.native_type {
    "id"
    | "reference"
    | "string"
    | "textarea"
    | "email"
    | "phone"
    | "url"
    | "picklist"
    | "combobox" => @contract.StringType
    "boolean" => @contract.BooleanType
    "int" => @contract.NumberType
    "double" | "currency" | "percent" =>
      return match described_decimal(field) {
        Some((precision, scale)) =>
          @contract.decimal_contract(precision, scale, nullable=field.nullable)
        None => None
      }
    "multipicklist" =>
      return @contract.array_contract(
        @contract.primitive(@contract.StringType, nullable=false),
        nullable=field.nullable,
      )
    "date" => @contract.DateType
    "datetime" => @contract.TimestampType
    _ => return None
  }
  Some(@contract.primitive(kind, nullable=field.nullable))
}

///|
/// The Resource's record Id is a described, sortable `id` field.
fn sortable_record_id(resource : ResourceMetadata) -> Bool {
  resource.fields
  .iter()
  .any(field => {
    field.name == "Id" && field.native_type == "id" && field.sortable.enabled()
  })
}

///|
pub fn prepare_read_projection(
  observation : CatalogObservation,
  current : CatalogObservationBinding,
  resource_name : String,
  field_names : Array[String],
  max_soql_bytes : Int32,
) -> Result[ReadProjection, ReadProjectionIssue] {
  let resource = match
    catalog_observation_resource(observation, current, resource_name) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  prepare_described_read_projection(
    resource,
    SiteCatalog(current),
    Some(observation.cid),
    field_names,
    max_soql_bytes,
  )
}

///|
/// Project the body of the accepted Describe for an adopted view. The
/// Host owns the receipt, and the plan borrows the adopted declaration binding.
pub fn prepare_adopted_read_projection(
  declaration : StaticDeclaration,
  resource_name : String,
  field_names : Array[String],
  body : Bytes,
  describe_limits : DescribeLimits,
  max_soql_bytes : Int32,
) -> Result[ReadProjection, ReadProjectionIssue] {
  project_describe(body, resource_name, describe_limits)
  .map_err(issue => ReadProjectionIssue::Describe(issue))
  .bind(resource => {
    prepare_described_read_projection(
      resource,
      declaration.binding,
      None,
      field_names,
      max_soql_bytes,
    )
  })
}

///|
fn prepare_described_read_projection(
  resource : ResourceMetadata,
  binding : CatalogExecutionBinding,
  observation_cid : String?,
  field_names : Array[String],
  max_soql_bytes : Int32,
) -> Result[ReadProjection, ReadProjectionIssue] {
  if field_names.is_empty() {
    return Err(EmptyProjection)
  }
  let fields = match require_read_fields(resource, field_names) {
    Ok(value) => value
    Err(issue) => return Err(Requirement(issue))
  }
  let contracts = []
  let field_components = []
  for field in fields {
    if !field.nullability_confirmed {
      return Err(UnconfirmedNullability(field.name))
    }
    let components = if field.native_type == "location" ||
      field.native_type == "address" {
      guard compound_read_components(field, resource.fields) is Some(parts) else {
        return Err(UnsupportedReadType(field.name))
      }
      parts
    } else {
      []
    }
    field_components.push(components)
    match read_field_contract(field, components~) {
      Some(value) => contracts.push(value)
      None => return Err(UnsupportedReadType(field.name))
    }
  }
  // All identifiers came from the bounded describe projection. Its API-name
  // grammar excludes SOQL punctuation; no caller text is interpolated here.
  let mut bytes = 13 + resource.name.length()
  if max_soql_bytes < bytes {
    return Err(QueryLimit)
  }
  for field in fields {
    if field.name.length() > max_soql_bytes - bytes {
      return Err(QueryLimit)
    }
    bytes += field.name.length()
  }
  if fields.length() - 1 > max_soql_bytes - bytes {
    return Err(QueryLimit)
  }
  bytes += fields.length() - 1
  let sql = StringBuilder()
  sql.write_string("SELECT ")
  for index in 0..<fields.length() {
    if index != 0 {
      sql.write_string(",")
    }
    sql.write_string(fields[index].name)
  }
  sql.write_string(" FROM ")
  sql.write_string(resource.name)
  Ok({
    observation_cid,
    binding,
    resource: resource.name,
    fields,
    field_components,
    contracts,
    soql: sql.to_string(),
    max_soql_bytes,
    prefiltered: false,
    id_sortable: sortable_record_id(resource),
    ordered_by_id: false,
    row_limit: None,
  })
}

///|
/// A checked 32-bit integer comparison is exact for the admitted Number
/// domain. Text, decimal, temporal, and provider-specific coercions are not
/// covered. The checked filter remains in the Local residual.
pub fn with_exact_int_comparison(
  plan : ReadProjection,
  field_name : String,
  operator : ExactIntComparison,
  threshold : Int32,
) -> ReadProjection? {
  match
    with_comparison_prefilter(
      plan,
      [IntComparison(field_name, operator, threshold)][:],
    ) {
    Ok((candidate, _)) => Some(candidate)
    Err(_) => None
  }
}

///|
fn read_filter_supported(field : FieldMetadata) -> Bool {
  field.filterable.enabled() &&
  (field.native_type == "int" || field.native_type == "boolean")
}

///|
fn comparison_clause(
  plan : ReadProjection,
  comparison : ReadComparison,
) -> Result[String, @environment.PushdownResidualReason] {
  let (field_name, native_type, suffix) = match comparison {
    IntComparison(field, operator, threshold) => {
      let symbol = match operator {
        Equal => " = "
        Less => " < "
        LessEqual => " <= "
        Greater => " > "
        GreaterEqual => " >= "
      }
      (field, "int", symbol + threshold.to_string())
    }
    BooleanEquals(field, value) => (field, "boolean", " = " + value.to_string())
  }
  let selected = for field in plan.fields {
    if field.name == field_name {
      break Some(field)
    }
  } nobreak {
    None
  }
  guard selected is Some(field) else {
    return Err(ColumnCapabilityUnknown(field_name))
  }
  if field.native_type != native_type {
    return Err(ColumnCapabilityUnsupported(field_name))
  }
  match field.filterable {
    Unobserved => Err(ColumnCapabilityUnknown(field_name))
    Unsupported => Err(ColumnCapabilityUnsupported(field_name))
    Supported => Ok(field.name + suffix)
  }
}

///|
/// The caller has proved that every comparison can be evaluated on a checked
/// row without a scalar failure. Unproved provider comparisons stay local.
pub fn with_comparison_prefilter(
  plan : ReadProjection,
  comparisons : ArrayView[ReadComparison],
) -> Result[
  (ReadProjection, @environment.PushdownDecision),
  @environment.PushdownResidualReason,
] {
  if plan.prefiltered || plan.ordered_by_id || plan.row_limit is Some(_) {
    return Err(EarlierResidual)
  }
  let soql = StringBuilder()
  soql.write_string(plan.soql)
  let mut remaining = plan.max_soql_bytes - plan.soql.length()
  let mut sent = false
  let mut residual = None
  for comparison in comparisons {
    match comparison_clause(plan, comparison) {
      Err(reason) => if residual is None { residual = Some(reason) }
      Ok(clause) => {
        let conjunction = if sent { " AND " } else { " WHERE " }
        if clause.length() > remaining - conjunction.length() {
          return Err(ImplementationUnavailable)
        }
        remaining -= clause.length() + conjunction.length()
        soql.write_string(conjunction)
        soql.write_string(clause)
        sent = true
      }
    }
  }
  if !sent {
    return Err(residual.unwrap_or(ImplementationUnavailable))
  }
  let decision = if residual is None {
    @environment.Exact
  } else {
    @environment.Prefilter
  }
  Ok(({ ..plan, soql: soql.to_string(), prefiltered: true, }, decision))
}

///|
/// Fix the provider's retrieval order to ascending record Id, where the
/// described Resource reports a sortable `id` field. This orders one reply
/// only: reruns against a changing org may return different rows, and it is
/// neither a snapshot nor a determinism guarantee across time.
pub fn with_id_order(plan : ReadProjection) -> ReadProjection? {
  if !plan.id_sortable || plan.ordered_by_id || plan.row_limit is Some(_) {
    return None
  }
  let suffix = " ORDER BY Id"
  if suffix.length() > plan.max_soql_bytes - plan.soql.length() {
    return None
  }
  Some({ ..plan, soql: plan.soql + suffix, ordered_by_id: true, })
}

///|
pub fn read_projection_id_sortable(plan : ReadProjection) -> Bool {
  plan.id_sortable
}

///|
pub fn read_projection_ordered_by_id(plan : ReadProjection) -> Bool {
  plan.ordered_by_id
}

///|
/// A preview of at most `limit` rows. The limit bounds only the provider
/// reply: the rows are a prefix in provider order, never a complete read, and
/// no further filter can follow it.
pub fn with_row_limit(plan : ReadProjection, limit : Int32) -> ReadProjection? {
  if limit < 1 || limit > 2000 || plan.row_limit is Some(_) {
    return None
  }
  let suffix = " LIMIT " + limit.to_string()
  if suffix.length() > plan.max_soql_bytes - plan.soql.length() {
    return None
  }
  Some({ ..plan, soql: plan.soql + suffix, row_limit: Some(limit), })
}

///|
pub fn read_projection_row_limit(plan : ReadProjection) -> Int32? {
  plan.row_limit
}

///|
pub fn read_projection_soql(plan : ReadProjection) -> String {
  plan.soql
}

///|
pub fn read_projection_has_prefilter(plan : ReadProjection) -> Bool {
  plan.prefiltered
}

///|
pub fn read_projection_observation(plan : ReadProjection) -> String? {
  plan.observation_cid
}

///|
pub fn read_projection_resource(plan : ReadProjection) -> String {
  plan.resource
}

///|
fn same_read_field_meaning(
  before : FieldMetadata,
  after : FieldMetadata,
) -> Bool {
  before.name == after.name &&
  before.native_type == after.native_type &&
  after.nullability_confirmed &&
  before.nullable == after.nullable &&
  before.filterable.enabled() == after.filterable.enabled() &&
  before.sortable.enabled() == after.sortable.enabled() &&
  before.precision == after.precision &&
  before.scale == after.scale &&
  before.compound_field_name == after.compound_field_name &&
  before.reference_to == after.reference_to
}

///|
/// Recheck the fields used by this historical plan against a newly observed
/// Resource Catalog. The new sync occurrence and dispatch are independent;
/// the connection, authority, and Site must still be exact. This does not
/// establish a provider-wide point-in-time snapshot or grant query access.
pub fn recheck_read_projection(
  plan : ReadProjection,
  current : CatalogObservation,
) -> Result[Unit, ReadProjectionIssue] {
  let old = plan.binding
  let next = current.binding
  if !catalog_execution_binding_matches(old, next) {
    return Err(ForeignCurrentObservation)
  }
  let resource = match
    catalog_owned_observation_resource(current, next, plan.resource) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  recheck_described_read_projection(plan, resource)
}

///|
fn recheck_described_read_projection(
  plan : ReadProjection,
  resource : ResourceMetadata,
) -> Result[Unit, ReadProjectionIssue] {
  if plan.ordered_by_id && !sortable_record_id(resource) {
    return Err(SchemaChanged("Id"))
  }
  let names = read_projection_fields(plan)
  let fields = match require_read_fields(resource, names) {
    Ok(value) => value
    Err(issue) => return Err(Requirement(issue))
  }
  for index in 0..<fields.length() {
    let before = plan.fields[index]
    let after = fields[index]
    if !same_read_field_meaning(before, after) {
      return Err(SchemaChanged(before.name))
    }
    if before.native_type == "location" || before.native_type == "address" {
      guard compound_read_components(after, resource.fields) is Some(parts) &&
        parts.length() == plan.field_components[index].length() else {
        return Err(SchemaChanged(before.name))
      }
      for component in 0..<parts.length() {
        let old = plan.field_components[index][component]
        let next = parts[component]
        if old.0 != next.0 || !same_read_field_meaning(old.1, next.1) {
          return Err(SchemaChanged(before.name))
        }
      }
    }
  }
  Ok(())
}

///|
/// The physical credential use must belong to the same observed authority
/// and Site. The catalog-sync dispatch is historical observation evidence;
/// a query has its own dispatch. Credential control separately verifies the
/// signed query grant and its current use conditions.
pub fn read_projection_matches_site_scope(
  plan : ReadProjection,
  namespace_id : String,
  principal : String,
  environment : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
) -> Bool {
  guard plan.observation_cid is Some(_) && plan.binding is SiteCatalog(binding) else {
    return false
  }
  binding.namespace_id == namespace_id &&
  binding.principal == principal &&
  binding.environment == environment &&
  binding.site_key == site_key &&
  binding.site_generation == site_generation &&
  binding.connector_registration == connector_registration &&
  binding.connector_revision == connector_revision &&
  binding.resource_origin == resource_origin &&
  binding.run_invocation_cid == run_invocation_cid &&
  observation_cid(dispatch_request_cid)
}

///|
pub fn read_projection_fields(plan : ReadProjection) -> Array[String] {
  let names = []
  for field in plan.fields {
    names.push(field.name)
  }
  names
}

///|
pub fn read_projection_field_contract(
  plan : ReadProjection,
  index : Int32,
) -> @contract.Contract? {
  plan.contracts.get(index)
}

///|
/// Bind the exact checked output contracts before any provider value is read.
/// A merely equivalent contract may select this plan, but cannot later attach
/// its identity to values that were admitted under another output owner.
pub fn bind_read_projection_contracts(
  plan : ReadProjection,
  contracts : Array[@contract.Contract],
) -> ReadProjection? {
  if contracts.length() != plan.contracts.length() {
    return None
  }
  for index in 0..<contracts.length() {
    // A compound value is the original Object plus its described scalar children.
    // Scalar and Array plans retain their existing two-pair comparison bound.
    let pairs = if plan.fields[index].native_type == "location" ||
      plan.fields[index].native_type == "address" {
      1 + plan.field_components[index].length()
    } else {
      2
    }
    if !(@contract.type_equal(plan.contracts[index], contracts[index], pairs) catch {
        _ => false
      }) {
      return None
    }
  }
  Some({ ..plan, contracts: contracts.copy(), })
}
