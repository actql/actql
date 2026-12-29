///|
pub(all) enum InstalledSalesforceIssue {
  InvalidInput
  ForeignBinding
  Recovery(@catalog.CatalogObservationRecoveryIssue)
  UnknownRevision
  Declaration(@catalog.DeclarationIssue)
  ForeignDeclaration
  UndeclaredSource
  Projection(@catalog.ReadProjectionIssue)
  Preparation(SalesforceReadPreparationIssue)
  Row(@rows.RowHostIssue)
  Source(@rows.RowSourceIssue)
}

///|
let connector_registration = "salesforce"

///|
let connector_revision = "salesforce/0.1"

///|
/// The installed Salesforce Site this runtime reads for: every observation
/// and declaration it accepts must carry exactly this binding (apart from the
/// dispatch that observed it).
pub struct InstalledSalesforceSite {
  namespace_id : String
  principal : String
  environment : String
  connection_revision : String
  org_id : String
  site_key : String
  site_generation : Int32
  resource_origin : String
  priv classify : (String) -> @environment.DataClassification
}

///|
/// Use the same admitted Site for every read, publication and restoration.
fn installed_salesforce_site_from_original(
  original : @local.InstalledHttpSourceSite,
  principal : String,
  field : (String) -> String?,
) -> Result[InstalledSalesforceSite, InstalledSalesforceIssue] {
  guard field("orgId") is Some(org) &&
    field("connectionRevision") is Some(revision) else {
    return Err(InvalidInput)
  }
  let credential = original.credential
  installed_salesforce_site(
    credential.namespace_id,
    principal,
    credential.environment,
    revision,
    org,
    credential.site_key,
    credential.site_generation,
    original.origin,
    classify=resource => original.resource_classification(resource),
  )
}

///|
pub fn installed_salesforce_site(
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  resource_origin : String,
  classify~ : (String) -> @environment.DataClassification = _ => {
    @environment.Unknown
  },
) -> Result[InstalledSalesforceSite, InstalledSalesforceIssue] {
  if [
      namespace_id, principal, environment, connection_revision, org_id, site_key,
      resource_origin,
    ].any(value => value.is_empty()) ||
    site_generation < 0 {
    return Err(InvalidInput)
  }
  Ok({
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    resource_origin,
    classify,
  })
}

///|
pub fn site_binding_matches(
  site : InstalledSalesforceSite,
  binding : @catalog.CatalogObservationBinding,
) -> Bool {
  binding.namespace_id == site.namespace_id &&
  binding.principal == site.principal &&
  binding.environment == site.environment &&
  binding.connection_revision == site.connection_revision &&
  binding.org_id == site.org_id &&
  binding.site_key == site.site_key &&
  binding.site_generation == site.site_generation &&
  binding.resource_origin == site.resource_origin &&
  binding.connector_registration == connector_registration &&
  binding.connector_revision == connector_revision
}

///|
/// Reproject one describe-only observation from its exact retained provider
/// bytes. The bytes must reproduce `observation_json` exactly, and the
/// observation must be bound to `site`; with `run_invocation_cid`, it must
/// also belong to that dispatch. Nothing here is current read authority.
pub fn recover_installed_salesforce_observation(
  site : InstalledSalesforceSite,
  observation_json : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  names : Array[String],
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  describe_limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  expected_run_invocation_cid : String?,
) -> Result[@catalog.CatalogObservation, InstalledSalesforceIssue] {
  if observation_json.length() > max_observation_bytes || names.is_empty() {
    return Err(InvalidInput)
  }
  match expected_run_invocation_cid {
    Some(expected) if expected != run_invocation_cid =>
      return Err(ForeignBinding)
    _ => ()
  }
  let binding = installed_salesforce_catalog_binding(
    site, run_invocation_cid, dispatch_request_cid, sync_occurrence,
  )
  // The retained bytes must reproduce the exact observation text, which
  // carries its binding: another Site's observation cannot match `binding`.
  @catalog.recover_named_catalog_observation(
    observation_json, names, describe_bytes, outcomes, binding, describe_use_cids,
    describe_response_sha256, describe_limits, max_observation_bytes,
  ).map_err(issue => Recovery(issue))
}

///|
/// A published declaration, regenerated in this runtime from its published
/// observation. It is the Check-time declaration the acquisition must stay
/// within; it is not current authority.
pub struct InstalledSalesforceDeclaration {
  site : InstalledSalesforceSite
  declaration : @catalog.StaticDeclaration
}

///|
/// Regenerate the declaration of the described targets of a published
/// observation. It must reproduce the published Catalog exactly.
pub fn restore_installed_salesforce_declaration(
  site : InstalledSalesforceSite,
  observation : @catalog.CatalogObservation,
  connector_id : String,
  catalog_cid : String,
  limits : @catalog.DeclarationLimits,
) -> Result[InstalledSalesforceDeclaration, InstalledSalesforceIssue] {
  guard observation.binding is @catalog.SiteCatalog(binding) else {
    return Err(ForeignBinding)
  }
  if !site_binding_matches(site, binding) {
    return Err(ForeignBinding)
  }
  guard @catalog.salesforce_implementation(connector_revision)
    is Some(implementation) else {
    return Err(UnknownRevision)
  }
  let described = []
  for index, name in observation.names {
    if observation.outcomes[index] is Described(_) {
      described.push(name)
    }
  }
  if described.is_empty() {
    return Err(ForeignDeclaration)
  }
  let declaration = match
    @catalog.generate_static_declaration(
      observation,
      binding,
      implementation,
      connector_id,
      described,
      limits,
      classify=site.classify,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Declaration(issue))
  }
  if declaration.catalog_cid != catalog_cid {
    return Err(ForeignDeclaration)
  }
  Ok({ site, declaration, })
}

///|
/// The declared view the checked Program reads: its Resource and fields.
/// A source outside the published declaration is refused.
pub fn installed_salesforce_source_target(
  value : InstalledSalesforceDeclaration,
  requirement : @planning.QueryRequirement,
) -> Result[(String, Array[String]), InstalledSalesforceIssue] {
  let source_ref = @planning.query_requirement_source(requirement).0
  for view in value.declaration.views {
    if view.source_ref == source_ref {
      return Ok((view.resource, view.fields.copy()))
    }
  }
  Err(UndeclaredSource)
}

///|
/// Prepare the declared checked source without observing the provider. The
/// exact returned acquisition supplies both capacity bounds and the run owner.
pub fn prepare_installed_salesforce_declared_row_acquisition(
  declaration : InstalledSalesforceDeclaration,
  requirement : @planning.QueryRequirement,
  query_contract_body : String,
  evidence_contract_body : String,
) -> Result[@rows.RowAcquisition, InstalledSalesforceIssue] {
  let source_ref = @planning.query_requirement_source(requirement).0
  for view in declaration.declaration.views {
    if view.source_ref == source_ref {
      let preparation = match
        @rows.prepare_declared_row_source(
          requirement,
          declaration.declaration.connector_id,
          @rows.declared_row_view(
            view.resource,
            view.source_ref,
            view.view_cid,
            view.fields,
            view.carrier_schema_cid,
            view.data_policy_cid,
            classification=view.classification,
          ),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Source(issue))
      }
      return @rows.prepare_declared_row_acquisition(
        preparation,
        connector_registration,
        query_contract_body,
        evidence_contract_body,
        read_limits=None,
      ).map_err(issue => Row(issue))
    }
  }
  Err(UndeclaredSource)
}

///|
/// Recheck a fresh projection against the same acquisition prepared before
/// dispatch. This module owns no admission, custody, retention or capture.
pub fn recheck_installed_salesforce_row_projection(
  declaration : InstalledSalesforceDeclaration,
  acquisition : @rows.RowAcquisition,
  current : @catalog.CatalogObservation,
  max_soql_bytes : Int32,
) -> Result[@catalog.ReadProjection, InstalledSalesforceIssue] {
  guard current.binding is @catalog.SiteCatalog(binding) else {
    return Err(ForeignBinding)
  }
  if !site_binding_matches(declaration.site, binding) {
    return Err(ForeignBinding)
  }
  let requirement = @rows.row_acquisition_requirement(acquisition)
  let (resource, fields) = match
    installed_salesforce_source_target(declaration, requirement) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let plan = match
    @catalog.prepare_read_projection(
      current, binding, resource, fields, max_soql_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  // Reuse exact declaration/type validation and checked integer prefiltering.
  prepare_salesforce_row_projection(
    requirement,
    plan,
    declaration.declaration.connector_id,
    declaration.declaration,
  )
  .map(provider => salesforce_read_plan(provider))
  .map_err(issue => Preparation(issue))
}

///|
/// Recheck the same complete-input acquisition without constructing a Query
/// requirement. Its exact declared view fixes the bounded snapshot/empty
/// request protocol; authored operations remain in the original full sequence.
pub fn recheck_installed_salesforce_input_projection(
  declaration : InstalledSalesforceDeclaration,
  acquisition : @rows.RowInputAcquisition,
  current : @catalog.CatalogObservation,
  max_soql_bytes : Int32,
) -> Result[@catalog.ReadProjection, InstalledSalesforceIssue] {
  guard current.binding is @catalog.SiteCatalog(binding) else {
    return Err(ForeignBinding)
  }
  if !site_binding_matches(declaration.site, binding) {
    return Err(ForeignBinding)
  }
  let facts = @rows.row_input_acquisition_facts(acquisition)
  let (resource, columns) = @rows.row_input_acquisition_target(acquisition)
  let mut declared = false
  for view in declaration.declaration.views {
    if view.source_ref == facts.source_ref &&
      view.resource == resource &&
      view.view_cid == facts.source_contract_cid &&
      view.view_cid == facts.source_view_contract_cid &&
      view.carrier_schema_cid == facts.carrier_schema_contract_cid &&
      view.data_policy_cid == facts.source_data_policy_cid &&
      facts.data_classification ==
      @environment.data_classification_name(view.classification) &&
      view.fields.length() == columns.length() &&
      columns.all(name => view.fields.contains(name)) {
      declared = true
      break
    }
  }
  if !declared {
    return Err(UndeclaredSource)
  }
  let plan = match
    @catalog.prepare_read_projection(
      current, binding, resource, columns, max_soql_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  // Bind the actual input contracts in the native plan's field order. A
  // separately admitted equal schema cannot stand in for these originals.
  let contracts = []
  for name in @catalog.read_projection_fields(plan) {
    let mut original = None
    for index, column in columns {
      if column == name {
        original = @rows.row_input_acquisition_column_contract(
          acquisition, index,
        )
        break
      }
    }
    guard original is Some(contract) else {
      return Err(Preparation(InvalidInputSchema))
    }
    contracts.push(contract)
  }
  guard @catalog.bind_read_projection_contracts(plan, contracts) is Some(bound) else {
    return Err(Preparation(InvalidInputSchema))
  }
  match
    @catalog.check_declared_read(
      declaration.declaration,
      bound,
      facts.source_view_contract_cid,
    ) {
    Ok(_) => Ok(bound)
    Err(issue) => Err(Preparation(Undeclared(issue)))
  }
}

///|
/// Compatibility preparation for callers that already hold a fresh describe.
/// Installed dispatch prepares first, then rechecks this exact acquisition.
pub fn prepare_installed_salesforce_row_acquisition(
  declaration : InstalledSalesforceDeclaration,
  requirement : @planning.QueryRequirement,
  current : @catalog.CatalogObservation,
  query_contract_body : String,
  evidence_contract_body : String,
  max_soql_bytes : Int32,
) -> Result[
  (@catalog.ReadProjection, @rows.RowAcquisition),
  InstalledSalesforceIssue,
] {
  let acquisition = match
    prepare_installed_salesforce_declared_row_acquisition(
      declaration, requirement, query_contract_body, evidence_contract_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  recheck_installed_salesforce_row_projection(
    declaration, acquisition, current, max_soql_bytes,
  ).map(plan => (plan, acquisition))
}

///|
fn installed_salesforce_catalog_binding(
  site : InstalledSalesforceSite,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
) -> @catalog.CatalogObservationBinding {
  {
    namespace_id: site.namespace_id,
    principal: site.principal,
    environment: site.environment,
    connection_revision: site.connection_revision,
    org_id: site.org_id,
    site_key: site.site_key,
    site_generation: site.site_generation,
    connector_registration,
    connector_revision,
    resource_origin: site.resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
}
