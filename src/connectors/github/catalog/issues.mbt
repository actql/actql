///|
/// Limits on one listing page body.
#derive(Eq, Debug)
pub(all) struct PageLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_rows : Int32
}

///|
/// One Issue row of the `issues` Resource. Nullable provider fields keep
/// their explicit null; a missing required field refuses the page.
#derive(Eq, Debug)
pub(all) struct IssueRow {
  number : Int64
  node_id : String
  title : String
  state : String
  state_reason : String?
  body : String?
  author : String?
  assignees : Array[String]
  labels : Array[String]
  url : String
  comments : Int64
  milestone : String?
  created_at : String
  updated_at : String
  closed_at : String?
}

///|
#derive(Eq, Debug)
pub(all) enum IssuePageIssue {
  MissingRequiredField(String)
  NullRequiredField(String)
  InvalidField(String)
}

///|
fn required_field(
  object : @decode.ObjectView,
  name : String,
) -> Result[@decode.Cursor, IssuePageIssue] {
  match @decode.field(object, name) {
    Missing => Err(MissingRequiredField(name))
    ExplicitNull => Err(NullRequiredField(name))
    Present(value) => Ok(value)
  }
}

///|
fn required_text(
  object : @decode.ObjectView,
  name : String,
) -> Result[String, IssuePageIssue] {
  match required_field(object, name) {
    Err(issue) => Err(issue)
    Ok(value) =>
      match @decode.text(value) {
        Ok(text) => Ok(text)
        Err(_) => Err(InvalidField(name))
      }
  }
}

///|
fn original_integer(
  body : Bytes,
  cursor : @decode.Cursor,
  max_bytes : Int32,
) -> Int64? {
  guard @decode.view(cursor) is @decode.NumberValue(_) else { return None }
  let span = @decode.cursor_span(cursor)
  guard span.start_byte >= 0 &&
    span.end_byte > span.start_byte &&
    span.end_byte <= body.length() else {
    return None
  }
  let raw = @utf8.decode(body[span.start_byte:span.end_byte]) catch {
    _ => return None
  }
  guard @admitted.normalize_decimal_text(raw, 19, 0, max_bytes) is Ok(text) else {
    return None
  }
  match @scalar.read_decimal_int64(text) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
fn required_integer(
  object : @decode.ObjectView,
  name : String,
  body : Bytes,
  max_bytes : Int32,
) -> Result[Int64, IssuePageIssue] {
  match required_field(object, name) {
    Err(issue) => Err(issue)
    Ok(value) =>
      match original_integer(body, value, max_bytes) {
        Some(number) => Ok(number)
        None => Err(InvalidField(name))
      }
  }
}

///|
/// A nullable text field: present text, explicit null, or (when the provider
/// omits it) refusal; omission and null are not the same observation.
fn nullable_text(
  object : @decode.ObjectView,
  name : String,
) -> Result[String?, IssuePageIssue] {
  match @decode.field(object, name) {
    Missing => Err(MissingRequiredField(name))
    ExplicitNull => Ok(None)
    Present(value) =>
      match @decode.text(value) {
        Ok(text) => Ok(Some(text))
        Err(_) => Err(InvalidField(name))
      }
  }
}

///|
// Shared Issue/PullRequest milestone shape. The title is Source data, not an
// ID or an API selector: numeric, empty and selector-looking titles stay text.
// An explicitly absent object is NULL; incomplete requested objects refuse.
fn milestone_title(
  object : @decode.ObjectView,
) -> Result[String?, IssuePageIssue] {
  match @decode.field(object, "milestone") {
    Missing => Err(MissingRequiredField("milestone"))
    ExplicitNull => Ok(None)
    Present(value) => {
      guard @decode.open_object(value) is Ok(milestone) else {
        return Err(InvalidField("milestone"))
      }
      match @decode.field(milestone, "title") {
        Missing => Err(MissingRequiredField("milestone.title"))
        ExplicitNull => Err(NullRequiredField("milestone.title"))
        Present(title) =>
          match @decode.text(title) {
            Ok(text) => Ok(Some(text))
            Err(_) => Err(InvalidField("milestone.title"))
          }
      }
    }
  }
}

///|
// The provider's array order and exact text are data. Missing/null/partial
// objects are refused; no lookup, deduplication or text normalization occurs.
fn object_text_array(
  object : @decode.ObjectView,
  name : String,
  field : String,
) -> Result[Array[String], IssuePageIssue] {
  let cursor = match required_field(object, name) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.elements(cursor) is Ok(items) else {
    return Err(InvalidField(name))
  }
  let values = []
  for item in items {
    guard @decode.open_object(item) is Ok(entry) else {
      return Err(InvalidField(name))
    }
    match required_text(entry, field) {
      Ok(value) => values.push(value)
      Err(issue) => return Err(issue)
    }
  }
  Ok(values)
}

///|
/// GitHub states timestamps as whole-second UTC `YYYY-MM-DDTHH:MM:SSZ`. The
/// ActQL timestamp spelling carries milliseconds, so the exact same instant
/// is `YYYY-MM-DDTHH:MM:SS.000Z`. Any other spelling is not converted.
pub fn canonical_timestamp(text : String) -> String? {
  if text.length() != 20 ||
    text[4] != '-' ||
    text[7] != '-' ||
    text[10] != 'T' ||
    text[13] != ':' ||
    text[16] != ':' ||
    text[19] != 'Z' {
    return None
  }
  for index in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18] {
    let unit = text[index].to_int()
    if unit < 48 || unit > 57 {
      return None
    }
  }
  Some(text.unsafe_view(start=0, end=19).to_owned() + ".000Z")
}
