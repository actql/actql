///|
pub struct HubSpotManagedHttpRead {
  budget : @http.HttpReadBudget
  selected : FixedArray[String]
  object_type : String
  object_path : String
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
    selected,
    object_type,
    object_path: "/crm/v3/objects/" + hubspot_path_segment(object_type),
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
#export_name("hubspotManagedHttpPropertyCatalog")
pub fn hubspot_managed_http_property_catalog(
  read : HubSpotManagedHttpRead,
  body : Bytes,
  original : @catalog.PropertyCatalog,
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
        original,
        current,
        read.metadata_limits.max_properties,
      )
    Err(issue) => Err(issue)
  }
}

///|
#export_name("hubspotManagedHttpCheckRows")
pub fn hubspot_managed_http_check_rows(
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
#export_name("hubspotManagedHttpPageResult")
pub fn hubspot_managed_http_page_result(
  page : @catalog.ObjectPage,
  wire : String,
) -> JsHubSpotHttpValue {
  hubspot_http_page(page, wire)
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
fn hubspot_object_page_query(
  read : HubSpotManagedHttpRead,
  page_rows : Int32,
  cursor : String?,
) -> FixedArray[JsHubSpotHttpValue] {
  let query = [
    hubspot_query_pair("archived", "false"),
    hubspot_query_pair("limit", page_rows.to_string()),
    hubspot_query_pair(
      "properties",
      Array::from_fixed_array(read.selected).join(","),
    ),
  ]
  if cursor is Some(cursor) {
    query.push(hubspot_query_pair("after", cursor))
  }
  FixedArray::from_array(query[:])
}

///|
async fn run_hubspot_managed_http(
  read : HubSpotManagedHttpRead,
  receive : (String, Bool, Int32, Int32, JsHubSpotHttpValue) -> @js_async.Promise[
    JsHubSpotHttpValue,
  ],
  consume_metadata : () -> @js_async.Promise[JsHubSpotHttpValue],
  consume_rows : (String) -> @js_async.Promise[JsHubSpotHttpValue],
  check_current : () -> @js_async.Promise[JsHubSpotHttpValue],
) -> Result[JsHubSpotHttpValue, JsHubSpotHttpValue] {
  if read.started {
    return Err(hubspot_http_error("ForeignHubSpotManagedSequence"))
  }
  if read.retired {
    return Err(hubspot_http_error("HubSpotManagedSequenceClosed"))
  }
  read.started = true
  let send = async fn(operation, metadata, page_rows, request) {
    match await_hubspot_http(check_current) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    match read.budget.take_request() {
      Ok(index) =>
        await_hubspot_http(() => {
          receive(operation, metadata, index, page_rows, request)
        })
      Err(issue) => Err(budget_error(issue))
    }
  }
  let observe_metadata = async fn(operation, path) {
    match
      send(operation, true, 0, hubspot_http_request("GET", path, [], "", false)) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    await_hubspot_http(consume_metadata)
  }
  match
    observe_metadata("hubspot:account:details", "/account-info/v3/details") {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let properties_operation = "hubspot:properties:read"
  match observe_metadata(properties_operation, read.schema_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let done = Ref(false)
  match
    @http.drive_http_pages(
      _ => {
        if done.val {
          Ok(None)
        } else {
          read.budget
          .page_request()
          .map(page => Some(page))
          .map_err(budget_error)
        }
      },
      async fn(page_request, _) {
        let (page_rows, cursor) = page_request
        let request = hubspot_http_request(
          "GET",
          read.object_path,
          hubspot_object_page_query(read, page_rows, cursor),
          "",
          false,
        )
        let result = match
          send("hubspot:objects:list", false, page_rows, request) {
          Ok(result) => result
          Err(error) => return Err(error)
        }
        let page = hubspot_http_page_original(result)
        let count = @catalog.object_page_row_count(page)
        match read.budget.check_page(count) {
          Err(issue) => return Err(budget_error(issue))
          Ok(_) => ()
        }
        match
          await_hubspot_http(() => consume_rows(hubspot_http_page_wire(result))) {
          Err(error) => return Err(error)
          Ok(_) => ()
        }
        read.budget
        .advance(count, page.next_after)
        .map(more => done.val = !more)
        .map_err(budget_error)
      },
    ) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match observe_metadata(properties_operation, read.schema_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  await_hubspot_http(check_current)
}

///|
#export_name("hubspotRunManagedHttpRead")
pub fn hubspot_run_managed_http_read(
  read : HubSpotManagedHttpRead,
  receive : (String, Bool, Int32, Int32, JsHubSpotHttpValue) -> @js_async.Promise[
    JsHubSpotHttpValue,
  ],
  consume_metadata : () -> @js_async.Promise[JsHubSpotHttpValue],
  consume_rows : (String) -> @js_async.Promise[JsHubSpotHttpValue],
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
