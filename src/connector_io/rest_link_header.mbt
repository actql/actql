///|
fn rest_link_ows(value : String, start : Int32) -> Int32 {
  let mut index = start
  while index < value.length() && (value[index] == ' ' || value[index] == '\t') {
    index += 1
  }
  index
}

///|
fn rest_link_token(value : String, start : Int32) -> Int32 {
  let mut index = start
  while index < value.length() {
    let c = value[index]
    if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      "!#$%&'*+-.^_`|~".contains(value[index:index + 1]) {
      index += 1
    } else {
      break
    }
  }
  index
}

///|
fn rest_link_parameter(
  value : String,
  start : Int32,
) -> Result[(String, Int32), RestPageIssue] {
  guard start < value.length() else { return Err(InvalidContinuation) }
  if value[start] != '"' {
    let end = rest_link_token(value, start)
    guard end > start else { return Err(InvalidContinuation) }
    return Ok((value[start:end].to_owned(), end))
  }
  let result = StringBuilder()
  let mut index = start + 1
  while index < value.length() {
    let mut c = value[index]
    if c == '"' {
      return Ok((result.to_string(), index + 1))
    }
    if c == '\\' {
      index += 1
      guard index < value.length() else { return Err(InvalidContinuation) }
      c = value[index]
    }
    guard (c >= ' ' && c != '\u{007f}') || c == '\t' else {
      return Err(InvalidContinuation)
    }
    result.write_view(value[index:index + 1])
    index += 1
  }
  Err(InvalidContinuation)
}

///|
/// The source may follow one unambiguous next link in the original context.
/// Honor quoted parameters and their delimiters before selecting the relation.
fn rest_next_link(
  headers : Array[(String, String)],
  max_bytes : Int32,
) -> Result[String?, RestPageIssue] {
  let mut selected = None
  let mut remaining = max_bytes
  for entry in headers {
    let (name, value) = entry
    if name.to_lower() != "link" {
      continue
    }
    guard rest_text_fits(value, remaining) else {
      return Err(InvalidContinuation)
    }
    remaining -= @utf8.encode(value).length()
    let mut index = rest_link_ows(value, 0)
    while index < value.length() {
      if value[index] == ',' {
        index = rest_link_ows(value, index + 1)
        continue
      }
      guard value[index] == '<' else { return Err(InvalidContinuation) }
      let begin = index + 1
      index = begin
      while index < value.length() && value[index] != '>' {
        index += 1
      }
      guard index < value.length() else { return Err(InvalidContinuation) }
      let end = index
      index = rest_link_ows(value, index + 1)
      let mut relation = None
      let mut anchor = false
      while index < value.length() && value[index] == ';' {
        let key_start = rest_link_ows(value, index + 1)
        let key_end = rest_link_token(value, key_start)
        guard key_end > key_start else { return Err(InvalidContinuation) }
        let key = value[key_start:key_end].to_owned().to_lower()
        index = rest_link_ows(value, key_end)
        if key == "anchor" {
          anchor = true
        }
        if index < value.length() && value[index] == '=' {
          let start = rest_link_ows(value, index + 1)
          guard rest_link_parameter(value, start) is Ok((parameter, after)) else {
            return Err(InvalidContinuation)
          }
          if key == "rel" && relation is None {
            relation = Some(parameter)
          }
          index = rest_link_ows(value, after)
        }
      }
      guard index == value.length() || value[index] == ',' else {
        return Err(InvalidContinuation)
      }
      guard relation is Some(relation) else { return Err(InvalidContinuation) }
      if !anchor && relation.to_lower().split(" ").any(rel => rel == "next") {
        guard selected is None && begin != end else {
          return Err(InvalidContinuation)
        }
        selected = Some(value[begin:end].to_owned())
      }
    }
  }
  Ok(selected)
}
