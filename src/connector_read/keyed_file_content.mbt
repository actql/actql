///|
/// A projection of the checked keyed Request. The RowRun still owns the
/// original ResourceRef, authority, and admission of the returned row.
pub(all) struct KeyedFileContentKey {
  resource : Json
  version : String
}

///|
pub fn admit_keyed_file_content_key(wire : String) -> KeyedFileContentKey? {
  let request = @json.parse(wire) catch { _ => return None }
  guard request is Object(fields) &&
    fields.length() == 2 &&
    fields.get("resource") is Some(Object(_) as resource) &&
    fields.get("version") is Some(String(version)) else {
    return None
  }
  Some({ resource, version, })
}

///|
pub(all) struct KeyedFileContentColumns {
  name : Bool
  media_type : Bool
}

///|
pub fn keyed_file_content_columns(
  selected : FixedArray[String]?,
  metadata : Bool,
) -> KeyedFileContentColumns? {
  guard selected is Some(columns) else {
    return Some({ name: metadata, media_type: metadata, })
  }
  let seen = Set([])
  for column in columns {
    guard column is ("resource" | "version" | "name" | "media_type" | "content") &&
      !seen.contains(column) else {
      return None
    }
    seen.insert(column)
  }
  Some({
    name: metadata && seen.contains("name"),
    media_type: metadata && seen.contains("media_type"),
  })
}

///|
/// An intermediate provider observation cannot admit a row. The original
/// transport returns the retained value and its own final physical charge.
pub async fn[Content, Charge, Issue] read_keyed_file_content(
  key : KeyedFileContentKey,
  fetch : async (
    KeyedFileContentKey,
    async (Charge) -> Result[Unit, Issue] noraise,
  ) -> Result[(Content, Charge), Issue] noraise,
  observe : async (Charge) -> Result[Unit, Issue] noraise,
  finish : async (Content, Charge) -> Result[Unit, Issue] noraise,
) -> Result[Unit, Issue] noraise {
  match fetch(key, observe) {
    Ok((content, charge)) => finish(content, charge)
    Err(issue) => Err(issue)
  }
}
