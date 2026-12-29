///|
pub(all) struct Case {
  name : String
  connection : String
  resource : String
  profile : String
  store : (String, String, String)?
  site : String
  files : Map[String, String]
  queries : Array[(String, Array[String], Bool)]
  whole : Bool
  input_format : String
  score_type : String
  requests : Int32
  respond : (@connector_io.Request, Int32) -> Bytes
}

///|
pub fn text_cases(
  table : String,
  field : String,
) -> Array[(String, Array[String], Bool)] {
  let start = "SELECT " + field + " AS score FROM " + table
  let a = "{\"score\":\"a\"}"
  let b = "{\"score\":\"b\"}"
  [
    (start + " WHERE TRUE", [b, a, b, "{\"score\":null}"], false),
    (
      start + " WHERE " + field + " IS NOT NULL ORDER BY " + field + " ASC",
      [a, b, b],
      true,
    ),
    (start + " WHERE " + field + " = 'missing'", [], false),
    (start + " WHERE " + field + " IS NULL", ["{\"score\":null}"], false),
  ]
}

///|
pub fn trends(statement : String) -> Array[String] {
  if statement.contains("missing") {
    return []
  }
  if statement.contains(" IS NULL") {
    return ["null"]
  }
  if statement.contains(" IS NOT NULL") {
    return if statement.contains("ORDER BY") {
      ["\"a\"", "\"b\"", "\"b\""]
    } else {
      ["\"b\"", "\"a\"", "\"b\""]
    }
  }
  ["\"b\"", "\"a\"", "\"b\"", "null"]
}
