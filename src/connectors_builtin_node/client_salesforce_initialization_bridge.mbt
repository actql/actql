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
pub type SalesforceDiscoveryInput

///|
#external
pub type SalesforceDiscoveryDecision

///|
#external
pub type SalesforcePeekOutput

///|
#external
priv type SalesforceDiscoveryValue

///|
#external
type SalesforceDiscoveryReply

///|
#external
priv type SalesforceDiscoveryCause

///|
priv enum SalesforceDiscoveryOperation {
  ListResources(String, Double)
  InspectResource(String, Double)
  PeekResource(String, FixedArray[String], Double, Double)
}

///|
priv struct SalesforceDiscoveryRequest {
  principal : String
  connection : String
  operation : SalesforceDiscoveryOperation
}

///|
priv enum SalesforceDiscoveryRead {
  ReadDispatch(SalesforceDiscoveryDecision)
  ReadWithheld
}

///|
priv enum SalesforceDiscoveryIssue {
  WrongScope(@salesforce_host.SalesforceResourceDisclosureIssue)
  InvalidRequest
  DiscoveryDenied
  PeekDenied
  DiscoveryHostFailure
}

///|
extern "js" fn SalesforceDiscoveryInput::read(
  self : Self,
  accept : (
    String,
    String,
    String,
    String?,
    Double,
    String?,
    FixedArray[String]?,
    Double,
    Double,
  ) -> Unit,
) -> Unit =
  #|(input, accept) => {
  #|  const {principalId, resourceConnection, query, limit, resource, fields, maxRows, maxBytes} = input.request;
  #|  accept(input.operation, principalId, resourceConnection, query, limit ?? NaN, resource, fields, maxRows ?? NaN, maxBytes ?? NaN);
  #|}

///|
fn SalesforceDiscoveryInput::decode(self : Self) -> SalesforceDiscoveryRequest? {
  let selected : Ref[SalesforceDiscoveryRequest?] = Ref(None)
  self.read((
    operation,
    principal,
    connection,
    query,
    limit,
    resource,
    fields,
    rows,
    bytes,
  ) => {
    let request = match
      (operation, query, limit, resource, fields, rows, bytes) {
      ("resources", Some(query), limit, _, _, _, _) =>
        Some(ListResources(query, limit))
      ("resource-inspect", _, _, Some(resource), _, _, bytes) =>
        Some(InspectResource(resource, bytes))
      ("resource-peek", _, _, Some(resource), Some(fields), rows, bytes) =>
        Some(PeekResource(resource, fields, rows, bytes))
      _ => None
    }
    selected.val = request.map(operation => {
      principal,
      connection,
      operation,
    })
  })
  selected.val
}

///|
extern "js" fn SalesforceDiscoveryDecision::action(self : Self) -> String? =
  #|decision => decision?.action

///|
fn SalesforceDiscoveryDecision::decode(self : Self) -> SalesforceDiscoveryRead {
  match self.action() {
    Some("dispatch") => ReadDispatch(self)
    _ => ReadWithheld
  }
}

///|
extern "js" fn SalesforceDiscoveryCause::code(self : Self) -> String? =
  #|cause => cause?.code

///|
fn SalesforceDiscoveryCause::decode_peek_issue(
  self : Self,
) -> SalesforceDiscoveryIssue? {
  match self.code() {
    Some("ExecutionAuthorizationDenied" | "SalesforcePeekNotAuthorized") =>
      Some(PeekDenied)
    Some("InvalidSalesforcePeek") => Some(InvalidRequest)
    _ => None
  }
}

///|
extern "js" fn SalesforcePeekOutput::wire(
  self : Self,
  connection : String,
  resource : String,
) -> SalesforceDiscoveryValue =
  #|(peek, resourceConnection, resource) => Object.freeze({
  #|  resourceConnection, resource, observationCid: peek.observationCid,
  #|  fields: peek.fields, rowsJson: peek.rowsJson, limited: peek.limited,
  #|})

///|
extern "js" fn salesforce_discovery_authorize(
  call : (String, String) -> @js_async.Promise[SalesforceDiscoveryDecision],
  name : String,
  subject : String,
  done : (SalesforceDiscoveryDecision) -> Unit,
  refused : (SalesforceDiscoveryCause) -> Unit,
) -> @js_async.Promise[Unit] = "(call, name, subject, done, refused) => Promise.resolve().then(() => call(name, subject)).then(done, refused)"

///|
extern "js" fn salesforce_discovery_peek(
  call : (SalesforceDiscoveryDecision, String, FixedArray[String], Int32, Int32) -> @js_async.Promise[
    SalesforcePeekOutput,
  ],
  decision : SalesforceDiscoveryDecision,
  name : String,
  fields : FixedArray[String],
  rows : Int32,
  bytes : Int32,
  done : (SalesforcePeekOutput) -> Unit,
  refused : (SalesforceDiscoveryCause) -> Unit,
) -> @js_async.Promise[Unit] = "(call, decision, name, fields, rows, bytes, done, refused) => Promise.resolve().then(() => call(decision, name, fields, rows, bytes)).then(done, refused)"

///|
async fn[T] salesforce_discovery_await(
  call : ((T) -> Unit, (SalesforceDiscoveryCause) -> Unit) -> @js_async.Promise[
    Unit,
  ],
) -> Result[T, SalesforceDiscoveryCause?] {
  let result = Ref(Err(None))
  call(value => result.val = Ok(value), cause => result.val = Err(Some(cause))).wait() catch {
    _ => return Err(None)
  }
  result.val
}

///|
async fn authorize_salesforce_discovery_read(
  authorize : (String, String) -> @js_async.Promise[SalesforceDiscoveryDecision],
  visible : (String) -> Bool,
  name : String,
  subject : String,
) -> Result[SalesforceDiscoveryRead, SalesforceDiscoveryCause?] {
  match salesforce_discovery_visibility(visible, name) {
    Ok(false) => return Ok(ReadWithheld)
    Err(cause) => return Err(Some(cause))
    Ok(true) => ()
  }
  salesforce_discovery_await((done, refused) => {
    salesforce_discovery_authorize(authorize, name, subject, done, refused)
  }).map(value => value.decode())
}

///|
extern "js" fn salesforce_discovery_guard(
  current : () -> Unit,
  refused : (SalesforceDiscoveryCause) -> Unit,
) -> Bool =
  #|(current, refused) => {
  #|  try { current(); return true; } catch (cause) { refused(cause); return false; }
  #|}

///|
extern "js" fn salesforce_discovery_check_visibility(
  visible : (String) -> Bool,
  name : String,
  observed : (Bool) -> Result[Bool, SalesforceDiscoveryCause],
  failed : (SalesforceDiscoveryCause) -> Result[Bool, SalesforceDiscoveryCause],
) -> Result[Bool, SalesforceDiscoveryCause] =
  #|(visible, name, observed, failed) => {
  #|  try { return observed(visible(name)); }
  #|  catch (cause) { return failed(cause); }
  #|}

///|
fn salesforce_discovery_visibility(
  visible : (String) -> Bool,
  name : String,
) -> Result[Bool, SalesforceDiscoveryCause] {
  salesforce_discovery_check_visibility(visible, name, value => Ok(value), cause => {
    Err(cause)
  })
}

///|
async fn salesforce_resource_disclose(
  authorize : (String, String) -> @js_async.Promise[SalesforceDiscoveryDecision],
  visible : (String) -> Bool,
  current : () -> Unit,
  name : String,
  subject : String,
) -> Result[Bool, SalesforceDiscoveryCause?] {
  let cause = Ref(None)
  let remember = error => cause.val = Some(error)
  if !salesforce_discovery_guard(current, remember) {
    return Err(cause.val)
  }
  match authorize_salesforce_discovery_read(authorize, visible, name, subject) {
    Ok(ReadDispatch(_)) =>
      if salesforce_discovery_guard(current, remember) {
        Ok(true)
      } else {
        Err(cause.val)
      }
    Ok(ReadWithheld) => Ok(false)
    Err(cause) => Err(cause)
  }
}

///|
fn SalesforceDiscoveryIssue::wire_code(self : Self) -> String {
  match self {
    WrongScope(ConnectionNotFound) => "ResourceConnectionNotFound"
    WrongScope(PrincipalMismatch) | DiscoveryDenied => "ResourceDiscoveryDenied"
    InvalidRequest => "InvalidClientRequest"
    PeekDenied => "ResourcePeekDenied"
    DiscoveryHostFailure => "MoonBitHostFailure"
  }
}

///|
extern "js" fn salesforce_discovery_code_wire(
  code : String,
) -> SalesforceDiscoveryReply =
  #|code => ({kind: "refused", code})

///|
extern "js" fn salesforce_discovery_failure_wire(
  code : String,
  cause : SalesforceDiscoveryCause,
) -> SalesforceDiscoveryReply =
  #|(code, cause) => ({kind: "refused", code, cause})

///|
extern "js" fn salesforce_discovery_rethrow(
  cause : SalesforceDiscoveryCause,
) -> SalesforceDiscoveryReply =
  #|cause => ({kind: "rethrow", cause})

///|
extern "js" fn salesforce_discovery_reply(
  value : SalesforceDiscoveryValue,
) -> SalesforceDiscoveryReply =
  #|value => ({kind: "reply", value})

///|
fn salesforce_discovery_code(
  issue : SalesforceDiscoveryIssue,
) -> SalesforceDiscoveryReply {
  salesforce_discovery_code_wire(issue.wire_code())
}

///|
fn salesforce_discovery_failure(
  issue : SalesforceDiscoveryIssue,
  cause : SalesforceDiscoveryCause,
) -> SalesforceDiscoveryReply {
  salesforce_discovery_failure_wire(issue.wire_code(), cause)
}

///|
extern "js" fn salesforce_discovery_listing(
  connection : String,
  observation : String,
  names : FixedArray[String],
  outcomes : FixedArray[String],
  snapshot_truncated : Bool,
  snapshot_complete : Bool,
  result_truncated : Bool,
) -> SalesforceDiscoveryValue =
  #|(resourceConnection, observationCid, names, outcomes, snapshotTruncated, snapshotComplete, resultTruncated) =>
  #|  Object.freeze({resourceConnection, observationCid, resources: Object.freeze(names.map((name, index) =>
  #|    Object.freeze({name, outcome: outcomes[index]}))), snapshotTruncated, snapshotComplete, resultTruncated})

///|
extern "js" fn salesforce_discovery_summary(
  connection : String,
  resource : String,
  observation : String,
  summary : String?,
  reason : String,
) -> SalesforceDiscoveryValue =
  #|(resourceConnection, resource, observationCid, summaryJson, reason) => Object.freeze(summaryJson === undefined
  #|  ? {resourceConnection, resource, observationCid, status: 'catalog_required', reason}
  #|  : {resourceConnection, resource, observationCid, status: 'ready', summaryJson})

///|
async fn list_salesforce_resources(
  catalog : @salesforce_host.InstalledSalesforceResourceCatalog,
  connection : String,
  query : String,
  max_results : Double,
  disclose : async (String, String) -> Result[Bool, SalesforceDiscoveryCause?],
) -> SalesforceDiscoveryReply {
  let limit = max_results.to_int()
  if query.length() > 255 ||
    limit < 1 ||
    limit > 1000 ||
    limit.to_double() != max_results {
    return salesforce_discovery_code(InvalidRequest)
  }
  let query = query.to_lower()
  let observation = catalog.observation_cid()
  let names = []
  let outcomes = []
  let mut truncated = false
  for index in 0..<catalog.listing_size() {
    let (name, outcome) = catalog.listing_entry(index)
    match disclose(name, observation) {
      Err(Some(cause)) => return salesforce_discovery_rethrow(cause)
      Err(None) => return salesforce_discovery_code(DiscoveryDenied)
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
  salesforce_discovery_reply(
    salesforce_discovery_listing(
      connection,
      observation,
      FixedArray::from_array(names[:]),
      FixedArray::from_array(outcomes[:]),
      snapshot_truncated,
      complete,
      truncated,
    ),
  )
}

///|
async fn inspect_salesforce_resource(
  catalog : @salesforce_host.InstalledSalesforceResourceCatalog,
  connection : String,
  name : String,
  max_bytes : Double,
  disclose : async (String, String) -> Result[Bool, SalesforceDiscoveryCause?],
) -> SalesforceDiscoveryReply {
  let bytes = max_bytes.to_int()
  if bytes.to_double() != max_bytes ||
    !@salesforce_host.salesforce_resource_inspection_request(name, bytes) {
    return salesforce_discovery_code(InvalidRequest)
  }
  let observation = catalog.observation_cid()
  match disclose(name, observation) {
    Err(Some(cause)) => return salesforce_discovery_rethrow(cause)
    Err(None) | Ok(false) => return salesforce_discovery_code(DiscoveryDenied)
    Ok(true) => ()
  }
  match catalog.inspect(name, bytes) {
    Ok(Ready(body)) =>
      salesforce_discovery_reply(
        salesforce_discovery_summary(
          connection,
          name,
          observation,
          Some(body),
          "",
        ),
      )
    Ok(CatalogRequired(reason)) =>
      salesforce_discovery_reply(
        salesforce_discovery_summary(
          connection,
          name,
          observation,
          None,
          reason,
        ),
      )
    Err(SummaryOutputLimit | InconsistentObservation) =>
      salesforce_discovery_code(DiscoveryHostFailure)
  }
}

///|
async fn peek_salesforce_resource(
  principal : String,
  connection : String,
  name : String,
  fields : FixedArray[String],
  max_rows : Double,
  max_bytes : Double,
  authorize : (String, String) -> @js_async.Promise[SalesforceDiscoveryDecision],
  visible : (String) -> Bool,
  peek : (SalesforceDiscoveryDecision, String, FixedArray[String], Int32, Int32) -> @js_async.Promise[
    SalesforcePeekOutput,
  ],
) -> SalesforceDiscoveryReply {
  let rows = max_rows.to_int()
  let bytes = max_bytes.to_int()
  if rows.to_double() != max_rows || bytes.to_double() != max_bytes {
    return salesforce_discovery_code(InvalidRequest)
  }
  let subject = @salesforce_host.salesforce_resource_peek_subject(
    principal, connection, name, fields, rows,
  ) catch {
    _ => return salesforce_discovery_code(InvalidRequest)
  }
  let decision = match
    authorize_salesforce_discovery_read(authorize, visible, name, subject) {
    Ok(ReadDispatch(decision)) => decision
    Ok(ReadWithheld) | Err(None) => return salesforce_discovery_code(PeekDenied)
    Err(Some(cause)) => return salesforce_discovery_rethrow(cause)
  }
  match
    salesforce_discovery_await((done, refused) => {
      salesforce_discovery_peek(
        peek, decision, name, fields, rows, bytes, done, refused,
      )
    }) {
    // The Account may change while the physical preview is in flight.
    Ok(output) =>
      match salesforce_discovery_visibility(visible, name) {
        Ok(true) => salesforce_discovery_reply(output.wire(connection, name))
        Ok(false) => salesforce_discovery_code(PeekDenied)
        Err(cause) => salesforce_discovery_rethrow(cause)
      }
    Err(Some(cause)) =>
      match cause.decode_peek_issue() {
        Some(issue) => salesforce_discovery_failure(issue, cause)
        None => salesforce_discovery_rethrow(cause)
      }
    Err(None) => salesforce_discovery_code(DiscoveryHostFailure)
  }
}

///|
#export_name("clientProgramDiscoverSalesforceResources")
pub fn client_program_discover_salesforce_resources(
  catalog : @salesforce_host.InstalledSalesforceResourceCatalog,
  input : SalesforceDiscoveryInput,
  authorize : (String, String) -> @js_async.Promise[SalesforceDiscoveryDecision],
  visible : (String) -> Bool,
  current : () -> Unit,
  peek : (SalesforceDiscoveryDecision, String, FixedArray[String], Int32, Int32) -> @js_async.Promise[
    SalesforcePeekOutput,
  ],
) -> @js_async.Promise[SalesforceDiscoveryReply] {
  let selected = input.decode()
  @js_async.Promise::from_async(() => {
    guard selected is Some({ principal, connection, operation: request, }) else {
      return salesforce_discovery_code(InvalidRequest)
    }
    if catalog.disclosure_issue(principal, connection) is Some(issue) {
      return salesforce_discovery_code(WrongScope(issue))
    }
    let disclose = async fn(name, subject) {
      salesforce_resource_disclose(authorize, visible, current, name, subject)
    }
    match request {
      ListResources(query, limit) =>
        list_salesforce_resources(catalog, connection, query, limit, disclose)
      InspectResource(resource, bytes) =>
        inspect_salesforce_resource(
          catalog, connection, resource, bytes, disclose,
        )
      PeekResource(resource, fields, rows, bytes) =>
        peek_salesforce_resource(
          principal, connection, resource, fields, rows, bytes, authorize, visible,
          peek,
        )
    }
  })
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
