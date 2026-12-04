///|
/// The transport owns this detached ECMAScript value. Primitive operations
/// give MoonBit its data without a JS schema callback or a JSON re-encoding.
#external
type JsonData

///|
extern "js" fn JsonData::is_number(self : JsonData) -> Bool = "value => typeof value === 'number'"

///|
extern "js" fn JsonData::is_string(self : JsonData) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn JsonData::is_boolean(self : JsonData) -> Bool = "value => typeof value === 'boolean'"

///|
extern "js" fn JsonData::is_object(self : JsonData) -> Bool = "value => typeof value === 'object' && value !== null"

///|
extern "js" fn JsonData::is_array(self : JsonData) -> Bool = "value => Array.isArray(value)"

///|
extern "js" fn JsonData::absent(self : JsonData) -> Bool = "value => value === undefined || value === null"

///|
extern "js" fn json_null() -> JsonData = "() => null"

///|
extern "js" fn JsonData::keys(self : JsonData) -> FixedArray[String] = "value => Object.keys(value)"

///|
extern "js" fn JsonData::field(self : JsonData, key : String) -> JsonData = "(value, key) => value[key]"

///|
extern "js" fn JsonData::element(self : JsonData, index : Int32) -> JsonData = "(value, index) => value[index]"

///|
extern "js" fn JsonData::length(self : JsonData) -> Double = "value => value.length"

///|
fn JsonData::as_text(self : JsonData) -> String = "%identity"

///|
fn JsonData::as_number(self : JsonData) -> Double = "%identity"

///|
fn JsonData::as_bool(self : JsonData) -> Bool = "%identity"

///|
fn json_text(value : String) -> JsonData = "%identity"

///|
fn json_number(value : Double) -> JsonData = "%identity"

///|
fn JsonData::read(self : JsonData, depth : Int32) -> Json {
  if self.is_number() {
    Json::number(self.as_number())
  } else if self.is_string() {
    Json::string(self.as_text())
  } else if self.is_boolean() {
    Json(self.as_bool())
  } else if depth > 0 && self.is_object() {
    if self.is_array() {
      // A sparse or over-wide foreign array has no JSON representation.
      let length = self.length()
      if length > self.keys().length().to_double() || length > 2147483647.0 {
        return Json::null()
      }
      Json::array(
        Array::makei(length.to_int(), index => {
          self.element(index).read(depth - 1)
        }),
      )
    } else {
      let fields : Map[String, Json] = Map([])
      for key in self.keys() {
        fields[key] = self.field(key).read(depth - 1)
      }
      Json::object(fields)
    }
  } else {
    Json::null()
  }
}

///|
// Only omitted or null public wait options default to JSON null.
fn JsonData::wait_option(self : JsonData) -> Json {
  if self.absent() {
    Json::null()
  } else if self.is_number() {
    Json::number(self.as_number())
  } else if self.is_string() {
    Json::string(self.as_text())
  } else {
    Json(false)
  }
}
