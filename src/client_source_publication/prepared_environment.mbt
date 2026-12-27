///|
/// Immutable installation metadata retained by its original Host. This is not
/// an Account decision, checked query, Run, attempt or Result. The Host owns its
/// publication generation, compiler namespace and closing/replacement fence.
pub struct PreparedPublishedQueryEnvironment {
  priv environment : @program_check.CheckEnvironment
  priv publication : String
  priv context : @query_program.Context
  priv table_writes : Array[@query_program.TableWriteBinding]
  priv update_targets : @query_program.UpdateTargetPublication?
  priv store_targets : @query_program.StoreTargetPublication?
  priv command_targets : @query_program.CommandTargetPublication?
  priv catalog : @program_check.PreparedSourceCatalog
  priv request_copy_nodes : Int32
  priv request_copy_utf16 : Int64
}

///|
/// Match the installed alias inputs already admitted with the publication.
pub fn PreparedPublishedQueryEnvironment::publishes_source_view(
  self : Self,
  connector : String,
  resource : String,
  view : String,
) -> Bool {
  self.context.inputs
  .iter()
  .any(input => {
    input.source is @query_program.Captured(body) &&
    @decode.lookup_original_field(body, "connector").bind(field => {
      @decode.text(field).to_option()
    }) ==
    Some(connector) &&
    @decode.lookup_original_field(body, "resource").bind(field => {
      @decode.text(field).to_option()
    }) ==
    Some(resource) &&
    @decode.lookup_original_field(body, "view").bind(field => {
      @decode.text(field).to_option()
    }) ==
    Some(view)
  })
}

///|
pub(all) enum PreparedPublicationIssue {
  Publication(PublicationIssue)
  ForeignEnvironment
  Frontend(@source_frontend.Issue)
}

///|
// Constructor-local sharing only. The sealed value retains no reader callback
// or mutable admission cache. Different publication sections consume the same
// existing Catalog and Mapping owners instead of readmitting them.
priv struct PublicationEnvironmentAdmission {
  environment : @program_check.CheckEnvironment
  read_catalog : (
    @program_check.CheckEnvironment,
    @program_check.SourceCatalogLimits,
    @check_environment.Limits?,
  ) -> @program_check.PreparedSourceCatalog raise @program_check.EnvironmentFailure
  original_registry : @check_environment.ContractRegistry?
  original_contents : @check_environment.CatalogContents?
  mut catalog : @program_check.PreparedSourceCatalog?
  mut catalog_contents_bounded : Bool
  mut mappings : @check_environment.MappingContractShapes?
}

///|
fn publication_environment_admission(
  environment : @program_check.CheckEnvironment,
  original_registry~ : @check_environment.ContractRegistry? = None,
  original_contents~ : @check_environment.CatalogContents? = None,
) -> PublicationEnvironmentAdmission {
  {
    environment,
    read_catalog: publication_read_catalog,
    original_registry,
    original_contents,
    catalog: None,
    catalog_contents_bounded: false,
    mappings: None,
  }
}

///|
fn publication_admission_catalog(
  admission : PublicationEnvironmentAdmission,
) -> @program_check.PreparedSourceCatalog raise PublicationStop {
  if admission.catalog is Some(value) {
    return value
  }
  let limits = publication_source_catalog_limits
  let value = try {
    match (admission.original_contents, admission.original_registry) {
      (Some(contents), _) =>
        @program_check.prepare_source_catalog_with_original_contents(
          admission.environment,
          limits,
          contents,
        )
      (None, Some(registry)) =>
        @program_check.prepare_source_catalog_with_original_registry(
          admission.environment,
          limits,
          publication_catalog_contents_limits,
          registry,
        )
      (None, None) =>
        (admission.read_catalog)(
          admission.environment,
          limits,
          if admission.catalog_contents_bounded {
            Some(publication_catalog_contents_limits)
          } else {
            None
          },
        )
    }
  } catch {
    @program_check.EnvironmentFailure::BudgetExceeded =>
      raise PublicationStop(Limit)
    _ => raise PublicationStop(Publication)
  }
  admission.catalog = Some(value)
  value
}

///|
let publication_source_catalog_limits : @program_check.SourceCatalogLimits = {
  max_work: 10000000,
  max_bytes: 1048576,
  max_nodes: 65536,
  max_depth: 64,
}

///|
pub let publication_catalog_contents_limits : @check_environment.Limits = {
  max_bytes: 1048576,
  max_nodes: 16384,
  max_depth: 32,
  max_members: 32768,
}

///|
/// Capacity of the original Registry only. Keep existing depth/member caps
/// and return no special path within the ordinary publication allowance.
pub fn adopted_store_registry_extent_limits(
  wire : @check_environment.WireEnvironment,
) -> @check_environment.Limits? {
  let ordinary = publication_catalog_contents_limits
  let (bytes, nodes) = publication_section_usage(wire, ContractRegistry)
  if bytes <= ordinary.max_bytes && nodes <= ordinary.max_nodes {
    None
  } else {
    Some({ ..ordinary, max_bytes: bytes, max_nodes: nodes, })
  }
}

///|
/// Measure the Catalog section in the same original wire. The published
/// aggregate budget also includes the Registry, even when each section fits.
pub fn adopted_store_catalog_extent_limits(
  wire : @check_environment.WireEnvironment,
) -> @check_environment.Limits? {
  let ordinary = publication_catalog_contents_limits
  let aggregate = publication_source_catalog_limits
  let (bytes, nodes) = publication_section_usage(wire, ConnectorCatalogs)
  let (registry_bytes, registry_nodes) = publication_section_usage(
    wire,
    ContractRegistry,
  )
  if bytes <= ordinary.max_bytes &&
    nodes <= ordinary.max_nodes &&
    bytes + registry_bytes <= aggregate.max_bytes &&
    nodes + registry_nodes <= aggregate.max_nodes {
    None
  } else {
    Some({ ..ordinary, max_bytes: bytes, max_nodes: nodes, })
  }
}

///|
fn publication_section_usage(
  wire : @check_environment.WireEnvironment,
  section : @check_environment.Section,
) -> (Int32, Int32) {
  let members = @check_environment.member_count(wire, section)
  let mut bytes = 0
  let mut nodes = 0
  for index in 0..<members {
    let entry = @check_environment.member_at(wire, section, index).unwrap()
    let (member_bytes, member_nodes) = @check_environment.member_usage(entry)
    bytes += member_bytes
    nodes += member_nodes
  }
  (bytes, nodes)
}

///|
fn publication_catalog_usage_fits(usage : (Int32, Int32, Int32)) -> Bool {
  let (bytes, nodes, members) = usage
  let limits = publication_catalog_contents_limits
  bytes <= limits.max_bytes &&
  nodes <= limits.max_nodes &&
  members <= limits.max_members
}

///|
fn publication_admission_contents(
  admission : PublicationEnvironmentAdmission,
) -> @check_environment.CatalogContents raise PublicationStop {
  // Only registry/Catalog admission has the stricter Store/Command bound.
  // Source value and carrier admission retain their original 64-deep bound.
  // These sections precede Source binding; never reuse an unproved admission.
  if admission.catalog is None {
    admission.catalog_contents_bounded = true
  }
  if !admission.catalog_contents_bounded {
    raise PublicationStop(Publication)
  }
  let contents = @check_environment.reference_contents(
    @check_environment.data_policy_references(
      @check_environment.value_contract_policies(
        @check_environment.source_view_shape_values(
          @check_environment.read_mode_shapes(
            @check_environment.carrier_schema_modes(
              @check_environment.source_request_carriers(
                @program_check.source_catalog_contracts(
                  publication_admission_catalog(admission),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  )
  if admission.original_contents is None &&
    (
      !publication_catalog_usage_fits(
        @check_environment.catalog_usage(contents),
      ) ||
      (
        admission.original_registry is None &&
        !publication_catalog_usage_fits(
          @check_environment.contract_registry_usage(
            @check_environment.catalog_registry(contents),
          ),
        )
      )
    ) {
    raise PublicationStop(Publication)
  }
  contents
}

///|
fn publication_admission_mappings(
  admission : PublicationEnvironmentAdmission,
) -> @check_environment.MappingContractShapes raise PublicationStop {
  if admission.mappings is Some(value) {
    return value
  }
  let carriers = @check_environment.source_request_carriers(
    @program_check.source_catalog_contracts(
      publication_admission_catalog(admission),
    ),
  )
  let value = @check_environment.check_mapping_contract_shapes(
    @program_check.checking_environment_wire(admission.environment),
    { max_bytes: 1048576, max_nodes: 16384, max_depth: 32, max_members: 32768, },
    1000000,
    carriers=Some(carriers),
  ).unwrap_or_else(() => raise PublicationStop(Publication))
  admission.mappings = Some(value)
  value
}

///|
/// Validate every public section before the Host installs this original.
/// Existing bounded readers supply all indices; no query or supplied Parameter
/// value is retained. Other Hosts may retain the same pure immutable facts.
pub fn prepare_published_query_environment(
  environment : @program_check.CheckEnvironment,
  publication : String,
) -> Result[PreparedPublishedQueryEnvironment, PublicationIssue] {
  prepare_published_query_environment_with_reader(
    environment, publication, source_publication_cursor,
  )
}

///|
/// Interpret the publication against the caller's already funded Catalog.
/// The checker still requires the identical Environment wire.
pub fn prepare_published_query_environment_with_original_catalog(
  environment : @program_check.CheckEnvironment,
  publication : String,
  catalog : @check_environment.CatalogContents,
) -> Result[PreparedPublishedQueryEnvironment, PublicationIssue] {
  prepare_published_query_environment_with_readers(
    environment,
    publication,
    source_publication_cursor,
    publication_read_catalog,
    original_contents=Some(catalog),
  )
}

///|
fn prepare_published_query_environment_with_reader(
  environment : @program_check.CheckEnvironment,
  publication : String,
  read : (String) -> @decode.Cursor raise PublicationStop,
) -> Result[PreparedPublishedQueryEnvironment, PublicationIssue] {
  prepare_published_query_environment_with_readers(
    environment, publication, read, publication_read_catalog,
  )
}

///|
fn publication_read_catalog(
  environment : @program_check.CheckEnvironment,
  limits : @program_check.SourceCatalogLimits,
  contents_limits : @check_environment.Limits?,
) -> @program_check.PreparedSourceCatalog raise @program_check.EnvironmentFailure {
  match contents_limits {
    None => @program_check.prepare_source_catalog(environment, limits)
    Some(contents_limits) =>
      @program_check.prepare_source_catalog_with_contents_limits(
        environment, limits, contents_limits,
      )
  }
}

///|
fn prepare_published_query_environment_with_readers(
  environment : @program_check.CheckEnvironment,
  publication : String,
  read : (String) -> @decode.Cursor raise PublicationStop,
  read_catalog : (
    @program_check.CheckEnvironment,
    @program_check.SourceCatalogLimits,
    @check_environment.Limits?,
  ) -> @program_check.PreparedSourceCatalog raise @program_check.EnvironmentFailure,
  original_contents~ : @check_environment.CatalogContents? = None,
) -> Result[PreparedPublishedQueryEnvironment, PublicationIssue] {
  let admission = {
    ..publication_environment_admission(environment, original_contents~),
    read_catalog,
  }
  bind_published_query_parts_with_reader(
    environment,
    publication,
    None,
    read,
    admission=Some(admission),
    query_receipt_boundary=true,
  ).map(parts => {
    let (
      context,
      table_writes,
      update_targets,
      store_targets,
      command_targets,
      catalog,
    ) = parts
    let mut request_copy_nodes = 0
    let mut request_copy_utf16 = 0L
    for input in context.inputs {
      if input.source is @query_program.Captured(body) &&
        @decode.open_object(body) is Ok(object) &&
        @decode.lookup(object, "request") is Some(request) {
        let geometry = @decode.observe_subtree_construction_geometry(request)
        request_copy_nodes = Int32::max(request_copy_nodes, geometry.nodes)
        request_copy_utf16 = Int64::max(
          request_copy_utf16,
          geometry.total_utf16,
        )
      }
    }
    {
      environment,
      publication,
      context,
      table_writes,
      update_targets,
      store_targets,
      command_targets,
      catalog,
      request_copy_nodes,
      request_copy_utf16,
    }
  })
}

///|
/// A cheap nominal join, never a CID-based replacement or current permission.
pub fn prepared_published_query_environment_matches(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
) -> Bool {
  physical_equal(prepared.environment, environment)
}

///|
/// Join a retained publication as well as its nominal Environment. Equal CIDs
/// or an unrelated publication cannot substitute for this admitted original.
pub fn prepared_published_query_environment_publication_matches(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
  publication : String,
) -> Bool {
  prepared_published_query_environment_matches(prepared, environment) &&
  prepared.publication == publication
}

///|
/// Formal JSON/YAML preparation uses this same Catalog without manufacturing
/// an alias or a second Environment owner. The Program checker still applies
/// the operation's current input, work and artifact bounds.
pub fn prepared_published_query_catalog(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
) -> Result[@program_check.PreparedSourceCatalog, PreparedPublicationIssue] {
  if !prepared_published_query_environment_matches(prepared, environment) {
    return Err(ForeignEnvironment)
  }
  Ok(prepared.catalog)
}

///|
/// Lower a new query with the retained static installation. Only this query's
/// declarations are read here; its parse, names, types, plan and later checking
/// remain ordinary per-query work. No mutable Context or alias array escapes.
pub fn lower_prepared_published_query(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
  document : String,
  format : @source_frontend.Format,
  declarations : String?,
  public_primary~ : Bool = false,
  query_receipt_boundary~ : Bool = false,
) -> Result[
  (@source_frontend.Lowered, @program_check.PreparedSourceCatalog),
  PreparedPublicationIssue,
] {
  let context = match
    prepared_published_query_context(
      prepared,
      environment,
      declarations,
      query_receipt_boundary~,
    ) {
    Err(issue) => return Err(issue)
    Ok(context) => context
  }
  @source_frontend.lower(
    document,
    format,
    Some(context),
    table_writes=prepared.table_writes,
    update_targets=prepared.update_targets,
    store_targets=prepared.store_targets,
    command_targets=prepared.command_targets,
    public_primary~,
  )
  .map(lowered => (lowered, prepared.catalog))
  .map_err(issue => Frontend(issue))
}

///|
fn prepared_published_query_context(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
  declarations : String?,
  query_receipt_boundary~ : Bool = false,
) -> Result[@query_program.Context, PreparedPublicationIssue] {
  if !prepared_published_query_environment_matches(prepared, environment) {
    return Err(ForeignEnvironment)
  }
  let parameters = client_source_declarations(declarations) catch {
    PublicationStop(issue) => return Err(Publication(issue))
  }
  Ok({
    ..prepared.context,
    parameter_declarations: parameters,
    query_only_source: if query_receipt_boundary {
      prepared.context.query_only_source
    } else {
      _ => false
    },
  })
}

///|
/// The same published installation and already parsed original query. Source
/// annotations survive this handoff; no query text, publication or Catalog is
/// reparsed to recover the original Program before its funded check.
pub fn lower_prepared_published_parsed_query(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
  query : @query_syntax.Query,
  declarations : String?,
  public_primary~ : Bool = false,
  calls_out~ : Ref[Int64]? = None,
  limits~ : @query_program.Limits? = None,
) -> Result[
  (
    @source_frontend.Lowered,
    @program_check.PreparedSourceCatalog,
    @source_frontend.DiagnosticSource,
  ),
  PreparedPublicationIssue,
] {
  let context = match
    prepared_published_query_context(prepared, environment, declarations) {
    Err(issue) => return Err(issue)
    Ok(context) => context
  }
  lower_prepared_query_in_context(
    prepared,
    query,
    context,
    public_primary,
    calls_out~,
    limits~,
  )
}

///|
/// JSON Effect preparation consumes these same original opaque targets and
/// Catalog. Their static admission is not target custody or execution approval.
pub fn prepared_published_effect_parts(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
) -> Result[
  (
    @query_program.UpdateTargetPublication?,
    @query_program.StoreTargetPublication?,
    @query_program.CommandTargetPublication?,
    @program_check.PreparedSourceCatalog,
  ),
  PreparedPublicationIssue,
] {
  if !prepared_published_query_environment_matches(prepared, environment) {
    return Err(ForeignEnvironment)
  }
  Ok(
    (
      prepared.update_targets,
      prepared.store_targets,
      prepared.command_targets,
      prepared.catalog,
    ),
  )
}

///|
/// Project the already interpreted installation Catalog for a funded borrowed
/// preparation phase. Unlike the legacy projection, a tighter later admission
/// cannot silently construct a replacement Catalog. The Root still owns the
/// original installation lifetime and must keep it current until borrows end.
/// Retain this shallow wrapper once with that owner, rather than readmitting
/// the publication or creating another Catalog cache for each query.
pub fn prepared_published_required_catalog(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
) -> Result[@program_check.PreparedSourceCatalog, PreparedPublicationIssue] {
  prepared_published_query_catalog(prepared, environment).map(
    @program_check.require_source_catalog_reuse,
  )
}

///|
/// Same admitted publication and original parsed Query, with declarations
/// already read from THIS Request's detached input. No parse or re-admission.
pub fn lower_prepared_query_with_declarations(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
  query : @query_syntax.Query,
  declarations : @parameter_binding.Declarations?,
  public_primary~ : Bool = false,
  calls_out~ : Ref[Int64]? = None,
  limits~ : @query_program.Limits? = None,
) -> Result[
  (
    @source_frontend.Lowered,
    @program_check.PreparedSourceCatalog,
    @source_frontend.DiagnosticSource,
  ),
  PreparedPublicationIssue,
] {
  if !prepared_published_query_environment_matches(prepared, environment) {
    return Err(ForeignEnvironment)
  }
  let context = {
    ..prepared.context,
    parameter_declarations: declarations,
    query_only_source: _ => false,
  }
  lower_prepared_query_in_context(
    prepared,
    query,
    context,
    public_primary,
    calls_out~,
    limits~,
  )
}

///|
fn lower_prepared_query_in_context(
  prepared : PreparedPublishedQueryEnvironment,
  query : @query_syntax.Query,
  context : @query_program.Context,
  public_primary : Bool,
  calls_out~ : Ref[Int64]? = None,
  limits~ : @query_program.Limits? = None,
) -> Result[
  (
    @source_frontend.Lowered,
    @program_check.PreparedSourceCatalog,
    @source_frontend.DiagnosticSource,
  ),
  PreparedPublicationIssue,
] {
  if calls_out is Some(observed) {
    observed.val += 1L
  }
  @source_frontend.lower_parsed_with_source(
    query,
    Some(context),
    table_writes=prepared.table_writes,
    update_targets=prepared.update_targets,
    store_targets=prepared.store_targets,
    command_targets=prepared.command_targets,
    public_primary~,
    limits~,
  )
  .map(pair => (pair.0, prepared.catalog, pair.1))
  .map_err(issue => Frontend(issue))
}

///|
/// Largest retained literal Request geometry in this exact installation. These
/// independent maxima bound every alias occurrence, not Catalog bytes or work.
/// The caller must fund repeated copies before lowering through its original
/// Request owner. This projection supplies no capacity or execution authority.
pub fn prepared_published_request_copy_geometry(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
) -> Result[(Int32, Int64), PreparedPublicationIssue] {
  if !prepared_published_query_environment_matches(prepared, environment) {
    return Err(ForeignEnvironment)
  }
  Ok((prepared.request_copy_nodes, prepared.request_copy_utf16))
}

///|
/// Count the retained Context's original top-level input fields and name UTF16. This is DATA
/// for constructor backing, not Catalog size, rows, visibility or permission.
/// No Context, input array or field vector is copied or returned.
pub fn prepared_published_query_input_field_geometry(
  prepared : PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
) -> Result[(Int64, Int64), PreparedPublicationIssue] {
  if !prepared_published_query_environment_matches(prepared, environment) {
    return Err(ForeignEnvironment)
  }
  let mut count = 0L
  let mut names = 0L
  // Both Array lengths are bounded by Int::max. Their complete sum is below
  // Int::max squared (<2^62), so this exact Int64 accumulation cannot overflow.
  for input in prepared.context.inputs {
    count += input.visible_fields.length().to_int64()
    for name in input.visible_fields {
      let units = name.length().to_int64()
      if units > 9223372036854775807L - names {
        return Err(Publication(Limit))
      }
      names += units
    }
  }
  Ok((count, names))
}
