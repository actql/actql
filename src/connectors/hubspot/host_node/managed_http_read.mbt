///|
pub struct HubSpotManagedHttpRead {
  budget : @http.HttpReadBudget
  original : @catalog.PropertyCatalog
  original_portal_id : String
  page_limits : @catalog.ObjectPageLimits
  wire_limits : (Int32, Int32, Int32)
  selected : FixedArray[String]
  object_type : String
  object_segment : String
  schema_path : String
  metadata_limits : @catalog.PropertyLimits
  mut started : Bool
  mut retired : Bool
  mut response_bytes : Int64
  bodies : Array[Int32]
  mut property_geometry : FixedArray[Int32]
  mut property_source : Result[
    @catalog.PropertyResponseSource,
    @catalog.PropertyIssue,
  ]?
}

///|
#export_name("hubspotOpenManagedHttpRead")
pub fn hubspot_open_managed_http_read(
  original : @catalog.PropertyCatalog,
  original_portal_id : String,
  object_type : String,
  selected : FixedArray[String],
  max_requests : Int32,
  max_pages : Int32,
  max_rows : Int32,
  per_page : Int32,
  max_columns : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_properties : Int32,
  max_name_units : Int32,
  max_cursor_units : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  row_wire_bytes : Int32,
  row_wire_nodes : Int32,
  row_wire_depth : Int32,
) -> HubSpotManagedHttpRead {
  if selected.length() > max_columns ||
    object_type == "" ||
    object_type == "." ||
    object_type == ".." ||
    object_type.length() > max_name_units ||
    original.object_type != object_type {
    throw_hubspot_http_error("InvalidHubSpotManagedSequence")
  }
  let names = @hashset.HashSet([])
  let mut units = 0
  for name in selected {
    if name == "" ||
      name == "id" ||
      name.contains(",") ||
      names.contains(name) ||
      name.length() > max_name_units - units {
      throw_hubspot_http_error("InvalidHubSpotManagedSequence")
    }
    names.insert(name)
    units += name.length()
  }
  {
    budget: @http.HttpReadBudget::new(
      max_requests, max_pages, max_rows, per_page,
    ),
    original,
    original_portal_id,
    page_limits: {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
      max_columns,
      max_cursor_units,
      max_value_nodes,
      max_value_text_bytes,
    },
    wire_limits: (row_wire_bytes, row_wire_nodes, row_wire_depth),
    selected,
    object_type,
    object_segment: hubspot_path_segment(object_type),
    schema_path: hubspot_http_properties_path(object_type),
    metadata_limits: {
      max_bytes,
      max_nodes,
      max_depth,
      max_properties,
      max_name_units,
    },
    started: false,
    retired: false,
    response_bytes: 0L,
    bodies: [],
    property_source: None,
    property_geometry: [],
  }
}

///|
#export_name("hubspotManagedHttpReadCurrent")
pub fn hubspot_managed_http_read_current(read : HubSpotManagedHttpRead) -> Unit {
  if read.retired {
    throw_hubspot_http_error("HubSpotManagedSequenceClosed")
  }
}

///|
extern "js" fn hubspot_response_capacity(
  bodies : FixedArray[Int32],
  geometry : FixedArray[Int32],
) -> JsHubSpotHttpValue =
  #|(bodies, geometry) => ({bodies: Object.freeze(bodies), geometry: Object.freeze(geometry)})

///|
#export_name("hubspotManagedHttpCapacity")
pub fn hubspot_managed_http_capacity(
  read : HubSpotManagedHttpRead,
  bytes : Double,
  body : Bytes,
  path : String,
  received_bytes : String,
  response_count : Double,
) -> JsHubSpotHttpValue {
  hubspot_managed_http_read_current(read)
  let length = body.length()
  if response_count != (read.bodies.length() + 1).to_double() ||
    bytes != length.to_double() ||
    !@http.http_response_fits_limit(
      length.to_int64(),
      read.metadata_limits.max_bytes.to_int64(),
    ) {
    throw_hubspot_http_error("ForeignHubSpotManagedResponse")
  }
  read.bodies.push(length)
  read.response_bytes += length.to_int64()
  if read.response_bytes.to_string() != received_bytes {
    throw_hubspot_http_error("ForeignHubSpotManagedResponse")
  }
  if read.bodies.length() == 2 {
    if read.property_source is Some(_) || path != read.schema_path {
      throw_hubspot_http_error("ForeignHubSpotManagedResponse")
    }
    let source = @catalog.prepare_property_response_source(
      body,
      path,
      read.object_type,
      read.metadata_limits,
    )
    read.property_source = Some(source)
    read.property_geometry = FixedArray::from_array(
      @catalog.property_response_source_geometry_data(source)[:],
    )
  }
  hubspot_response_capacity(
    FixedArray::from_array(read.bodies[:]),
    read.property_geometry,
  )
}

///|
fn hubspot_managed_http_property_catalog(
  read : HubSpotManagedHttpRead,
  body : Bytes,
) -> Result[Unit, @catalog.PropertyIssue] {
  let observed = match read.property_source {
    Some(source) if read.budget.request_count() == 2 =>
      @catalog.consume_property_response_source(source, read.schema_path, body)
    _ =>
      @catalog.project_properties(body, read.object_type, read.metadata_limits)
  }
  match observed {
    Ok(current) =>
      @catalog.recheck_property_catalog(
        read.original,
        current,
        read.metadata_limits.max_properties,
      )
    Err(issue) => Err(issue)
  }
}

///|
fn hubspot_managed_http_check_rows(
  read : HubSpotManagedHttpRead,
  page : @catalog.ObjectPage,
) -> Unit {
  if !@catalog.visit_object_page_ids(page, id => {
      read.budget.observe_record(id) is Ok(_)
    }) {
    throw_hubspot_http_error("HubSpotReadDuplicateRecord")
  }
}

///|
#export_name("hubspotRetireManagedHttpRead")
pub fn hubspot_retire_managed_http_read(read : HubSpotManagedHttpRead) -> Bool {
  if read.retired {
    return true
  }
  if read.property_source is Some(source) {
    @catalog.retire_property_response_source(source)
  }
  read.property_source = None
  read.property_geometry = []
  read.retired = true
  read.bodies.clear()
  read.budget.retire()
  true
}

///|
extern "js" fn hubspot_http_page(
  page : @catalog.ObjectPage,
  wire : String,
) -> JsHubSpotHttpValue =
  #|(page, wire) => ({page, wire})

///|
extern "js" fn hubspot_http_page_original(
  value : JsHubSpotHttpValue,
) -> @catalog.ObjectPage =
  #|value => value.page

///|
extern "js" fn hubspot_http_page_wire(value : JsHubSpotHttpValue) -> String =
  #|value => value.wire

///|
extern "js" fn throw_hubspot_property_projection(
  issue : @catalog.PropertyIssue,
) -> Unit =
  #|cause => { throw Object.assign(new Error("MoonBitHostFailure", {cause}), {code: "MoonBitHostFailure"}); }

///|
extern "js" fn throw_hubspot_page_projection(
  issue : @catalog.ObjectPageIssue,
) -> Unit =
  #|cause => { throw Object.assign(new Error("MoonBitHostFailure", {cause}), {code: "MoonBitHostFailure"}); }

///|
priv enum HubSpotManagedReadOperation {
  AccountDetails
  Properties
  Objects(Int32)
}

///|
fn HubSpotManagedReadOperation::credential_operation(
  self : HubSpotManagedReadOperation,
) -> (String, Bool) {
  match self {
    AccountDetails => ("hubspot:account:details", true)
    Properties => ("hubspot:properties:read", true)
    Objects(_) => ("hubspot:objects:list", false)
  }
}

///|
type HubSpotManagedResponseProjection = (Bool, () -> Double, () -> Bytes) -> JsHubSpotHttpValue

///|
type HubSpotManagedReceive = (
  String,
  Bool,
  Int32,
  JsHubSpotHttpValue,
  HubSpotManagedResponseProjection,
) -> @js_async.Promise[JsHubSpotHttpValue]

///|
fn project_hubspot_managed_http_response(
  read : HubSpotManagedHttpRead,
  operation : HubSpotManagedReadOperation,
  accepted : Bool,
  status : () -> Double,
  body : () -> Bytes,
) -> JsHubSpotHttpValue {
  hubspot_managed_http_read_current(read)
  hubspot_require_http_read_status(accepted, status, "HubSpotReadRejected")
  let bytes = body()
  match operation {
    AccountDetails =>
      hubspot_project_bound_account_identity(
        bytes,
        read.original_portal_id,
        read.metadata_limits.max_bytes,
        read.metadata_limits.max_nodes,
        read.metadata_limits.max_depth,
      )
    Properties =>
      match hubspot_managed_http_property_catalog(read, bytes) {
        Ok(_) => hubspot_http_undefined()
        Err(issue) => {
          throw_hubspot_property_projection(issue)
          panic()
        }
      }
    Objects(page_rows) => {
      let selected = Array::from_fixed_array(read.selected)
      let page = match
        @catalog.project_object_page(bytes, read.original, selected, {
          ..read.page_limits,
          max_rows: page_rows,
        }) {
        Ok(page) => page
        Err(issue) => {
          throw_hubspot_page_projection(issue)
          panic()
        }
      }
      let (wire_bytes, wire_nodes, wire_depth) = read.wire_limits
      let wire = match
        @catalog.encode_object_page_rows(
          page, wire_bytes, wire_nodes, wire_depth,
        ) {
        Ok(wire) => wire
        Err(issue) => {
          throw_hubspot_page_projection(issue)
          panic()
        }
      }
      hubspot_managed_http_check_rows(read, page)
      hubspot_http_page(page, wire)
    }
  }
}

///|
fn budget_error(issue : @http.HttpReadBudgetIssue) -> JsHubSpotHttpValue {
  hubspot_http_error(
    match issue {
      RequestLimit => "HubSpotReadRequestLimit"
      PageLimit => "HubSpotReadPageLimit"
      RowLimit => "HubSpotReadRowLimit"
      DuplicateRecord => "HubSpotReadDuplicateRecord"
      CursorCycle => "HubSpotReadCursorCycle"
    },
  )
}

///|
async fn run_hubspot_managed_http(
  read : HubSpotManagedHttpRead,
  receive : HubSpotManagedReceive,
  consume_metadata : () -> @js_async.Promise[JsHubSpotHttpValue],
  consume_rows : (String, Int32) -> @js_async.Promise[JsHubSpotHttpValue],
  check_current : () -> @js_async.Promise[JsHubSpotHttpValue],
) -> Result[JsHubSpotHttpValue, JsHubSpotHttpValue] {
  if read.started {
    return Err(hubspot_http_error("ForeignHubSpotManagedSequence"))
  }
  if read.retired {
    return Err(hubspot_http_error("HubSpotManagedSequenceClosed"))
  }
  read.started = true
  let send = async fn(operation : HubSpotManagedReadOperation, request) {
    match await_hubspot_http(check_current) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    match read.budget.take_request() {
      Ok(index) =>
        await_hubspot_http(() => {
          let (credential_operation, metadata) = operation.credential_operation()
          receive(credential_operation, metadata, index, request, fn(
            accepted,
            status,
            body,
          ) {
            project_hubspot_managed_http_response(
              read, operation, accepted, status, body,
            )
          })
        })
      Err(issue) => Err(budget_error(issue))
    }
  }
  let observe_metadata = async fn(operation, request) {
    match send(operation, request) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    await_hubspot_http(consume_metadata)
  }
  match observe_metadata(AccountDetails, hubspot_http_account_request()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let properties = () => hubspot_http_properties_request(read.object_type)
  match observe_metadata(Properties, properties()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match
    @http.drive_bounded_http_read_pages(
      read.budget,
      async fn(page_rows, cursor) {
        let request = hubspot_declared_http_request(
          object_list_http_read(
            read.object_segment,
            page_rows.to_string(),
            Array::from_fixed_array(read.selected).join(","),
            cursor,
          ),
          "",
          false,
        )
        send(Objects(page_rows), request).map(result => {
          (hubspot_http_page_original(result), result)
        })
      },
      page => @catalog.object_page_row_count(page.0),
      page => page.0.next_after,
      async fn(page) {
        let consume = () => {
          consume_rows(
            hubspot_http_page_wire(page.1),
            @catalog.object_page_row_count(page.0),
          )
        }
        await_hubspot_http(consume).map(_ => ())
      },
      budget_error,
    ) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match observe_metadata(Properties, properties()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  await_hubspot_http(check_current)
}

///|
#export_name("hubspotRunManagedHttpRead")
pub fn hubspot_run_managed_http_read(
  read : HubSpotManagedHttpRead,
  receive : HubSpotManagedReceive,
  consume_metadata : () -> @js_async.Promise[JsHubSpotHttpValue],
  consume_rows : (String, Int32) -> @js_async.Promise[JsHubSpotHttpValue],
  check_current : () -> @js_async.Promise[JsHubSpotHttpValue],
) -> @js_async.Promise[JsHubSpotHttpValue] {
  @js_async.Promise::from_async(() => {
    match
      run_hubspot_managed_http(
        read, receive, consume_metadata, consume_rows, check_current,
      ) {
      Ok(value) => hubspot_http_success(value)
      Err(error) => hubspot_http_failure(error)
    }
  })
}
