///|
/// Opaque native DATA, not an admitted Program or an SDK snapshot receipt.
/// The fixed Node caller retains the original SDK capture and Request parent.
#external
type NativeJsonValue

///|
extern "js" fn native_json_kind(value : NativeJsonValue) -> Int32 =
  #|(value) => value === null || typeof value === 'number' && !Number.isFinite(value) ? 0 : typeof value === 'boolean' ? 1 :
  #| typeof value === 'number' ? 2 : typeof value === 'string' ? 3 :
  #| Array.isArray(value) ? 4 : value !== null && typeof value === 'object' ? 5 : 6

///|
extern "js" fn native_json_bool(value : NativeJsonValue) -> Bool =
  #|(value) => value

///|
extern "js" fn native_json_text(value : NativeJsonValue) -> String =
  #|(value) => value

///|
extern "js" fn native_json_number_text(value : NativeJsonValue) -> String =
  #|(value) => String(value)

///|
extern "js" fn native_json_keys(value : NativeJsonValue) -> FixedArray[String] =
  #|(value) => Object.keys(value)

///|
extern "js" fn native_json_length(value : NativeJsonValue) -> Int32 =
  #|(value) => Object.getOwnPropertyDescriptor(value, 'length').value

///|
// Own DATA only: a malformed internal caller cannot invoke a getter while
// pretending to supply a detached native snapshot. The original SDK capture
// has plain dense arrays/objects; no second caller traversal is performed.
extern "js" fn native_json_field(
  value : NativeJsonValue,
  key : String,
) -> NativeJsonValue =
  #|(value, key) => {
  #| const field = Object.getOwnPropertyDescriptor(value, key);
  #| return field !== undefined && Object.hasOwn(field, 'value') ? field.value : undefined;
  #|}

///|
let native_json_reader : @source.JsonDataReader[NativeJsonValue] = {
  kind: native_json_kind,
  boolean: native_json_bool,
  text: native_json_text,
  number_text: native_json_number_text,
  keys: native_json_keys,
  length: native_json_length,
  field: native_json_field,
}

///|
// Only the literal null in the captured SDK envelope means absent values.
// Nonfinite numbers reached through native rawJSON still serialize to a
// supplied null and must enter the original Parameter reader, not a default.
extern "js" fn native_json_parameter_is_absent(value : NativeJsonValue) -> Bool =
  #|(value) => value === null

///|
extern "js" fn native_duckdb_number(value : NativeJsonValue) -> Double = "(value) => value"

///|
extern "js" fn native_duckdb_is_number(value : NativeJsonValue) -> Bool = "(value) => typeof value === 'number'"

///|
priv suberror InvalidDuckDBPlanningData {
  InvalidDuckDBPlanningData
}

///|
fn read_duckdb_planning_data(
  value : NativeJsonValue,
  depth : Int32,
  remaining : Ref[Int32],
) -> Json raise InvalidDuckDBPlanningData {
  guard depth <= 7 && remaining.val > 0 else { raise InvalidDuckDBPlanningData }
  remaining.val -= 1
  if native_duckdb_is_number(value) {
    let number = native_duckdb_number(value)
    if number.is_nan() || number.is_inf() {
      raise InvalidDuckDBPlanningData
    }
    return Json::number(number)
  }
  match native_json_kind(value) {
    0 => Json::null()
    1 => Json(native_json_bool(value))
    3 => Json::string(native_json_text(value))
    4 => {
      let length = native_json_length(value)
      guard length >= 0 && length <= 11 else { raise InvalidDuckDBPlanningData }
      let items = []
      for index in 0..<length {
        let child = native_json_field(value, index.to_string())
        items.push(read_duckdb_planning_data(child, depth + 1, remaining))
      }
      Json::array(items)
    }
    5 => {
      let keys = native_json_keys(value)
      guard keys.length() <= 5 else { raise InvalidDuckDBPlanningData }
      let fields = Map([])
      for key in keys {
        fields[key] = read_duckdb_planning_data(
          native_json_field(value, key),
          depth + 1,
          remaining,
        )
      }
      Json::object(fields)
    }
    _ => raise InvalidDuckDBPlanningData
  }
}

///|
// The existing policy allows two estimates of up to eleven work lines, each
// with at most eleven slots. Bound the fixed-depth transport before admission.
#export_name("clientProgramCheckInstalledDuckDBPlanning")
pub fn client_program_check_installed_duckdb_planning(
  value : NativeJsonValue,
) -> @client_local_host.InstalledDuckDBPlanning? {
  @client_local_host.check_installed_duckdb_planning(
    read_duckdb_planning_data(value, 0, { val: 400, }),
  ) catch {
    InvalidDuckDBPlanningData => None
  }
}
