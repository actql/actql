///|
/// The transport owns this detached ECMAScript value. Primitive operations
/// give MoonBit its data without a JS schema callback or a JSON re-encoding.
#external
type JsonData

///|
extern "js" fn JsonData::kind(self : JsonData) -> String = "value => typeof value"

///|
extern "js" fn JsonData::is_array(self : JsonData) -> Bool = "value => Array.isArray(value)"

///|
extern "js" fn JsonData::same(self : JsonData, other : JsonData) -> Bool = "(value, other) => Object.is(value, other)"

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
fn JsonData::absent(self : JsonData) -> Bool {
  self.kind() == "undefined" || self.same(json_null())
}

///|
fn JsonData::read(self : JsonData, depth : Int32) -> Json {
  match self.kind() {
    "number" => Json::number(self.as_number())
    "string" => Json::string(self.as_text())
    "boolean" => Json(self.as_bool())
    "object" if depth > 0 && !self.same(json_null()) =>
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
    _ => Json::null()
  }
}

///|
// Only omitted or null public wait options default to JSON null.
fn JsonData::wait_option(self : JsonData) -> Json {
  if self.absent() {
    return Json::null()
  }
  match self.kind() {
    "number" => Json::number(self.as_number())
    "string" => Json::string(self.as_text())
    _ => Json(false)
  }
}
