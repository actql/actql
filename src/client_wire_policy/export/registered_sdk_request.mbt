///|
extern "js" fn request_item(value : WireValue, index : Int32) -> WireValue = "(value, index) => value[index]"

///|
extern "js" fn request_text(value : String) -> WireValue = "value => value"

///|
extern "js" fn request_boolean(value : Bool) -> WireValue = "value => Boolean(value)"

///|
extern "js" fn request_empty_record() -> WireValue = "() => ({})"

///|
extern "js" fn request_set_field(
  target : WireValue,
  name : String,
  value : WireValue,
) -> Unit = "(target, name, value) => { target[name] = value; }"

///|
fn request_record(entries : Array[(String, WireValue)]) -> WireValue {
  let target = request_empty_record()
  for (name, value) in entries {
    request_set_field(target, name, value)
  }
  target
}

///|
extern "js" fn request_array(items : FixedArray[WireValue]) -> WireValue = "items => items"

///|
extern "js" fn request_is_text(value : WireValue, expected : String) -> Bool = "(value, expected) => value === expected"

///|
extern "js" fn request_is_boolean(value : WireValue, expected : Bool) -> Bool = "(value, expected) => value === Boolean(expected)"

///|
extern "js" fn request_is_number(value : WireValue) -> Bool = "value => typeof value === 'number'"

///|
extern "js" fn request_number_is(value : WireValue, expected : Double) -> Bool = "(value, expected) => value === expected"

///|
let registered_request_wire : @model.RegisteredSdkRequestWire[WireValue] = {
  field: wire_field,
  optional_field: optional_wire_field,
  item: request_item,
  text: request_text,
  boolean: request_boolean,
  record: request_record,
  array: request_array,
  is_missing: wire_undefined,
  is_text: request_is_text,
  is_boolean: request_is_boolean,
  is_number: request_is_number,
  is_string: wire_is_text,
  number_is: request_number_is,
}

///|
#export_name("registeredSdkRequestMatches")
pub fn registered_sdk_request_matches(
  provider : String,
  options : WireValue,
  route : WireValue,
  provider_options : WireValue,
  compare_wire : (WireValue) -> Bool,
  same_value : (WireValue, WireValue) -> Bool,
) -> Bool {
  @model.registered_sdk_request_matches(
    registered_request_wire, provider, options, route, provider_options, compare_wire,
    same_value,
  )
}

///|
#export_name("registeredSdkFactoryRouteMatches")
pub fn registered_sdk_factory_route_matches(
  provider : String,
  model_id : String,
  route : WireValue,
) -> Bool {
  @model.registered_sdk_factory_route_matches(
    registered_request_wire, provider, model_id, route,
  )
}
