///|
pub fn client_program_salesforce_initialization_construction_capacity(
  body_lengths : Array[Int32],
  encoded_units : Int32,
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_construction_capacity(
    body_lengths,
    encoded_units,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_original_initialization_construction_capacity(
  encoded_bodies : Array[String?],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_original_construction_capacity(
    encoded_bodies,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_observation_construction_capacity(
  encoded_bodies : Array[String?],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_observation_construction_capacity(
    encoded_bodies,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_declaration_construction_capacity(
  dimensions : Array[Int32],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
  resource_catalog : Bool,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_declaration_construction_capacity(
    dimensions,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
    resource_catalog~,
  )
}

///|
pub fn client_program_salesforce_observation_construction_dimensions(
  observation : @salesforce_catalog.CatalogObservation,
) -> Array[Int32] {
  @salesforce_catalog.catalog_observation_construction_dimensions(observation)
}

///|
#export_name("clientProgramSalesforceExecutionMappingConstructionCapacity")
pub fn client_program_salesforce_execution_mapping_construction_capacity(
  field_count : Int32,
  field_units : Int32,
  source_count : Int32,
  source_units : Int32,
  key_units : Int32,
  resource_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe_bytes : Int32,
  max_fields : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.execution_mapping_construction_capacity(
    field_count,
    field_units,
    source_count,
    source_units,
    key_units,
    resource_units,
    connector_units,
    revision_units,
    describe_bytes,
    max_fields,
    { max_bytes, max_nodes, max_depth, },
  )
}

///|
#export_name("clientProgramSalesforceInitializationConstructionCapacity")
pub fn client_program_salesforce_initialization_construction_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : FixedArray[Int32],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
  js_arg_15 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_initialization_construction_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceOriginalInitializationConstructionCapacity")
pub fn client_program_salesforce_original_initialization_construction_capacity__js(
  js_arg_0 : FixedArray[String?],
  js_arg_1 : Int32,
  js_arg_2 : FixedArray[Int32],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_original_initialization_construction_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceObservationConstructionCapacity")
pub fn client_program_salesforce_observation_construction_capacity__js(
  js_arg_0 : FixedArray[String?],
  js_arg_1 : Int32,
  js_arg_2 : FixedArray[Int32],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_observation_construction_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceDeclarationConstructionCapacity")
pub fn client_program_salesforce_declaration_construction_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : FixedArray[Int32],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
  js_arg_15 : Bool,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_declaration_construction_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
  )
  js_boundary_export_result
}

///|
#external
pub type SalesforceResourceInstallation

///|
extern "js" fn salesforce_resource_installation(
  declaration : @salesforce_host.InstalledSalesforceDeclaration,
  discovery : @salesforce_host.InstalledSalesforceResourceCatalog,
  resource_catalog : @check_environment.InstalledResourceCatalogReader,
) -> SalesforceResourceInstallation = "(declaration, discovery, resourceCatalog) => Object.freeze({declaration, discovery, resourceCatalog})"

///|
#export_name("clientProgramRestoreSalesforceResourceInstallation")
pub fn client_program_restore_salesforce_resource_installation(
  site : @salesforce_host.InstalledSalesforceSite,
  observation : @salesforce_catalog.CatalogObservation,
  connector : String,
  catalog_cid : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[
  SalesforceResourceInstallation,
  @salesforce_host.InstalledSalesforceIssue,
] {
  @salesforce_host.restore_installed_salesforce_resource_catalog(
    site,
    observation,
    connector,
    catalog_cid,
    { max_bytes: bytes, max_nodes: nodes, max_depth: depth, },
  ).map(values => {
    let (declaration, discovery) = values
    salesforce_resource_installation(declaration, discovery, discovery.reader())
  })
}

///|
#external
type SalesforceDiscoveryReply

///|
#external
priv type SalesforceDiscoveryCause

///|
extern "js" fn salesforce_disclosure_call(
  authorize : (String, String) -> @js_async.Promise[Bool],
  name : String,
  subject : String,
  done : (Bool) -> Unit,
  refused : (SalesforceDiscoveryCause) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (authorize, name, subject, done, refused) => {
  #|  try { done(await authorize(name, subject)); } catch (cause) { refused(cause); }
  #|}

///|
async fn salesforce_resource_disclose(
  authorize : (String, String) -> @js_async.Promise[Bool],
  name : String,
  subject : String,
) -> Result[Bool, SalesforceDiscoveryCause?] {
  let result = Ref(Err(None))
  salesforce_disclosure_call(
    authorize,
    name,
    subject,
    value => result.val = Ok(value),
    cause => result.val = Err(Some(cause)),
  ).wait() catch {
    _ => return Err(None)
  }
  result.val
}

///|
extern "js" fn salesforce_discovery_refusal(
  code : String,
  cause : SalesforceDiscoveryCause?,
) -> SalesforceDiscoveryReply =
  #|(code, cause) => ({code, cause})

///|
extern "js" fn salesforce_discovery_listing(
  observation : String,
  names : FixedArray[String],
  outcomes : FixedArray[String],
  snapshot_truncated : Bool,
  snapshot_complete : Bool,
  result_truncated : Bool,
) -> SalesforceDiscoveryReply =
  #|(observationCid, names, outcomes, snapshotTruncated, snapshotComplete, resultTruncated) =>
  #|  Object.freeze({observationCid, resources: Object.freeze(names.map((name, index) =>
  #|    Object.freeze({name, outcome: outcomes[index]}))), snapshotTruncated, snapshotComplete, resultTruncated})

///|
extern "js" fn salesforce_discovery_summary(
  observation : String,
  summary : String?,
  reason : String,
) -> SalesforceDiscoveryReply =
  #|(observationCid, summaryJson, reason) => Object.freeze(summaryJson === undefined
  #|  ? {observationCid, status: 'catalog_required', reason}
  #|  : {observationCid, status: 'ready', summaryJson})

///|
#export_name("clientProgramListSalesforceResources")
pub fn client_program_list_salesforce_resources(
  catalog : @salesforce_host.InstalledSalesforceResourceCatalog,
  principal : String,
  connection : String,
  query : String,
  max_results : Double,
  authorize : (String, String) -> @js_async.Promise[Bool],
) -> @js_async.Promise[SalesforceDiscoveryReply] {
  @js_async.Promise::from_async(() => {
    if catalog.disclosure_issue(principal, connection) is Some(code) {
      return salesforce_discovery_refusal(code, None)
    }
    let limit = max_results.to_int()
    if query.length() > 255 ||
      limit < 1 ||
      limit > 1000 ||
      limit.to_double() != max_results {
      return salesforce_discovery_refusal("InvalidClientRequest", None)
    }
    let query = query.to_lower()
    let observation = catalog.observation_cid()
    let names = []
    let outcomes = []
    let mut truncated = false
    for index in 0..<catalog.listing_size() {
      let (name, outcome) = catalog.listing_entry(index)
      match salesforce_resource_disclose(authorize, name, observation) {
        Err(Some(cause)) => return salesforce_discovery_refusal("", Some(cause))
        Err(None) =>
          return salesforce_discovery_refusal("ResourceDiscoveryDenied", None)
        Ok(false) => continue
        Ok(true) => ()
      }
      if !name.to_lower().contains(query) {
        continue
      }
      if names.length() == limit {
        truncated = true
        continue
      }
      names.push(name)
      outcomes.push(outcome)
    }
    let (snapshot_truncated, complete) = catalog.listing_flags()
    salesforce_discovery_listing(
      observation,
      FixedArray::from_array(names[:]),
      FixedArray::from_array(outcomes[:]),
      snapshot_truncated,
      complete,
      truncated,
    )
  })
}

///|
#export_name("clientProgramInspectSalesforceResource")
pub fn client_program_inspect_salesforce_resource(
  catalog : @salesforce_host.InstalledSalesforceResourceCatalog,
  principal : String,
  connection : String,
  name : String,
  max_bytes : Double,
  authorize : (String, String) -> @js_async.Promise[Bool],
) -> @js_async.Promise[SalesforceDiscoveryReply] {
  @js_async.Promise::from_async(() => {
    if catalog.disclosure_issue(principal, connection) is Some(code) {
      return salesforce_discovery_refusal(code, None)
    }
    let bytes = max_bytes.to_int()
    if bytes.to_double() != max_bytes ||
      !@salesforce_host.salesforce_resource_inspection_request(name, bytes) {
      return salesforce_discovery_refusal("InvalidClientRequest", None)
    }
    let observation = catalog.observation_cid()
    match salesforce_resource_disclose(authorize, name, observation) {
      Err(Some(cause)) => return salesforce_discovery_refusal("", Some(cause))
      Err(None) | Ok(false) =>
        return salesforce_discovery_refusal("ResourceDiscoveryDenied", None)
      Ok(true) => ()
    }
    match catalog.inspect(name, bytes) {
      Ok(Ready(body)) =>
        salesforce_discovery_summary(observation, Some(body), "")
      Ok(CatalogRequired(reason)) =>
        salesforce_discovery_summary(observation, None, reason)
      Err(SummaryOutputLimit | InconsistentObservation) =>
        salesforce_discovery_refusal("MoonBitHostFailure", None)
    }
  })
}

///|
#export_name("clientProgramSalesforceResourceDisclosureIssue")
pub fn client_program_salesforce_resource_disclosure_issue(
  catalog : @salesforce_host.InstalledSalesforceResourceCatalog,
  principal : String,
  connection : String,
) -> String? {
  catalog.disclosure_issue(principal, connection)
}

///|
#export_name("clientProgramSalesforceObservationConstructionDimensions")
pub fn client_program_salesforce_observation_construction_dimensions__js(
  js_arg_0 : @salesforce_catalog.CatalogObservation,
) -> FixedArray[Int32] {
  let js_boundary_export_result = client_program_salesforce_observation_construction_dimensions(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
