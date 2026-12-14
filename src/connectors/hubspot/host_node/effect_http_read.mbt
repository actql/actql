///|
#export_name("hubspotRunHttpDescription")
pub fn hubspot_run_http_description(
  account : () -> @js_async.Promise[JsHubSpotHttpValue],
  schema : (JsHubSpotHttpValue) -> @js_async.Promise[JsHubSpotHttpValue],
) -> @js_async.Promise[JsHubSpotHttpValue] {
  @js_async.Promise::from_async(() => {
    let result = match await_hubspot_http(account) {
      Ok(identity) => await_hubspot_http(() => schema(identity))
      Err(error) => Err(error)
    }
    match result {
      Ok(value) => hubspot_http_success(value)
      Err(error) => hubspot_http_failure(error)
    }
  })
}

///|
extern "js" fn hubspot_effect_http_rows(
  rows : FixedArray[JsHubSpotHttpValue],
) -> JsHubSpotHttpValue =
  #|rows => Object.freeze(rows)

///|
#export_name("hubspotRunHttpTargets")
pub fn hubspot_run_http_targets(
  count : Int32,
  account : (Int32) -> @js_async.Promise[JsHubSpotHttpValue],
  schema_before : (Int32) -> @js_async.Promise[JsHubSpotHttpValue],
  target : (Int32, JsHubSpotHttpValue) -> @js_async.Promise[JsHubSpotHttpValue],
  schema_after : (Int32) -> @js_async.Promise[JsHubSpotHttpValue],
) -> @js_async.Promise[JsHubSpotHttpValue] {
  @js_async.Promise::from_async(() => {
    let rows = []
    let next = index => Ok(if index < count { Some(index) } else { None })
    let result = @http.drive_http_pages(next, async fn(row, _) {
      match await_hubspot_http(() => account(row)) {
        Err(error) => return Err(error)
        Ok(_) => ()
      }
      let fresh = match await_hubspot_http(() => schema_before(row)) {
        Ok(fresh) => fresh
        Err(error) => return Err(error)
      }
      let observed = match await_hubspot_http(() => target(row, fresh)) {
        Ok(observed) => observed
        Err(error) => return Err(error)
      }
      match await_hubspot_http(() => schema_after(row)) {
        Err(error) => Err(error)
        Ok(_) => {
          rows.push(observed)
          Ok(())
        }
      }
    })
    match result {
      Ok(_) =>
        hubspot_http_success(
          hubspot_effect_http_rows(FixedArray::from_array(rows[:])),
        )
      Err(error) => hubspot_http_failure(error)
    }
  })
}

///|
pub struct HubSpotPropertyHttpRead {
  path : String
  original : @catalog.PropertyCatalog
  limits : @catalog.PropertyLimits
  discard : Bool
  mut retired : Bool
  mut prepared : Result[@catalog.PropertyResponseSource, @catalog.PropertyIssue]?
}

///|
#export_name("hubspotOpenPropertyHttpRead")
pub fn hubspot_open_property_http_read(
  original : @catalog.PropertyCatalog,
  slot : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_properties : Int32,
  max_name_units : Int32,
) -> HubSpotPropertyHttpRead {
  {
    path: hubspot_http_properties_path(original.object_type),
    original,
    limits: { max_bytes, max_nodes, max_depth, max_properties, max_name_units, },
    discard: slot == "schema-after",
    retired: false,
    prepared: None,
  }
}

///|
extern "js" fn freeze_hubspot_http_geometry(
  geometry : FixedArray[Int32],
) -> FixedArray[Int32] =
  #|geometry => Object.freeze(geometry)

///|
#export_name("hubspotPreparePropertyHttpRead")
pub fn hubspot_prepare_property_http_read(
  read : HubSpotPropertyHttpRead,
  body : Bytes,
) -> FixedArray[Int32] {
  if read.retired || read.prepared is Some(_) {
    throw_hubspot_http_error("HubSpotPropertyResponseAlreadyPrepared")
  }
  let source = @catalog.prepare_property_response_source(
    body,
    read.path,
    read.original.object_type,
    read.limits,
  )
  read.prepared = Some(source)
  freeze_hubspot_http_geometry(
    FixedArray::from_array(
      @catalog.property_response_source_geometry_data(source)[:],
    ),
  )
}

///|
extern "js" fn hubspot_http_catalog_value(
  value : @catalog.PropertyCatalog,
) -> JsHubSpotHttpValue =
  #|value => value

///|
#export_name("hubspotConsumePropertyHttpRead")
pub fn hubspot_consume_property_http_read(
  read : HubSpotPropertyHttpRead,
  body : Bytes,
) -> Result[JsHubSpotHttpValue, @catalog.PropertyIssue] {
  if read.retired {
    throw_hubspot_http_error("HubSpotPropertyResponseRetired")
  }
  let value = match read.prepared {
    Some(source) =>
      @catalog.consume_property_response_source(source, read.path, body)
    None =>
      @catalog.project_properties(body, read.original.object_type, read.limits)
  }
  match value {
    Err(issue) => Err(issue)
    Ok(current) =>
      @catalog.recheck_property_catalog(
        read.original,
        current,
        read.limits.max_properties,
      ).map(_ => {
        if read.discard {
          hubspot_http_undefined()
        } else {
          hubspot_http_catalog_value(current)
        }
      })
  }
}

///|
#export_name("hubspotRetirePropertyHttpRead")
pub fn hubspot_retire_property_http_read(
  read : HubSpotPropertyHttpRead,
) -> Unit {
  if !read.retired {
    if read.prepared is Some(source) {
      @catalog.retire_property_response_source(source)
    }
    read.prepared = None
    read.retired = true
  }
}
