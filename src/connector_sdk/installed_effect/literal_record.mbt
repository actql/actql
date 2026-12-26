///|
/// Decode a complete record of scalar fields in the declared order. The
/// preserving parser admits the original bytes, keys and Unicode before
/// projection. The field map borrows that one tree for the duration of the
/// call and the resulting Array retains only the selected scalar values.
pub fn[Field, Issue] decode_literal_scalar_record(
  bytes : Bytes,
  limits : ParseLimits,
  fields : Array[Field],
  name : (Field) -> String,
  invalid_record : Issue,
  invalid_field : (String) -> Issue,
) -> Result[Array[Json], Issue] {
  guard @source.parse_json_bytes_preserving(bytes, limits) is Ok(root) &&
    root.value is @source.Object(original) &&
    original.length() == fields.length() &&
    original.all(field => fields.any(spec => name(spec) == field.key)) else {
    return Err(invalid_record)
  }
  let object : Map[String, @source.Node] = Map([])
  for field in original {
    object[field.key] = field.value
  }
  let values = []
  for field in fields {
    let key = name(field)
    guard object.get(key) is Some(value) else { return Err(invalid_field(key)) }
    let scalar : Json = match value.value {
      @source.Null => Json::null()
      @source.String(text) => Json(text)
      @source.Number(number) => Json(number)
      @source.Bool(boolean) => Json(boolean)
      _ => return Err(invalid_field(key))
    }
    values.push(scalar)
  }
  Ok(values)
}
