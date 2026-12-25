///|
pub fn rest_get_parameter_valid(name : String) -> Bool {
  if name.is_empty() {
    return false
  }
  for index in 0..<name.length() {
    let c = name[index]
    let alpha = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
    if !alpha && (index == 0 || !((c >= '0' && c <= '9') || c == '_')) {
      return false
    }
  }
  true
}

///|
pub fn rest_request_text_valid(text : String, space : Bool) -> Bool {
  if @scalar.unicode_scalar_count(text) is None {
    return false
  }
  for index in 0..<text.length() {
    let c = text[index]
    if c <= (if space { ' ' } else { '\u{001f}' }) || c == '\u{007f}' {
      return false
    }
  }
  true
}

///|
pub fn rest_get_path_valid(path : String, bound : Int32) -> Bool {
  if !path.has_prefix("/") ||
    path.has_prefix("//") ||
    !rest_request_text_valid(path, true) ||
    @scalar.admit_utf8_length(path, bound) is Err(_) {
    return false
  }
  for index in 0..<path.length() {
    // Keep the author's existing exact URL-path contract: no implicit
    // WHATWG percent-encoding or dot-segment normalization is permitted.
    let c = path[index]
    if c > '~' ||
      c == '\\' ||
      c == '?' ||
      c == '#' ||
      c == '"' ||
      c == '<' ||
      c == '>' ||
      c == '`' ||
      c == '{' ||
      c == '}' {
      return false
    }
    if path[index] == '%' && index <= path.length() - 3 {
      let a = path[index + 1]
      let b = path[index + 2]
      if (a == '2' && (b == 'f' || b == 'F' || b == 'e' || b == 'E')) ||
        (a == '5' && (b == 'c' || b == 'C')) {
        return false
      }
    }
  }
  let mut segment = 1
  let mut end = 1
  while end <= path.length() {
    if end == path.length() || path[end] == '/' {
      let length = end - segment
      if (length == 1 && path[segment] == '.') ||
        (length == 2 && path[segment] == '.' && path[segment + 1] == '.') {
        return false
      }
      if end == path.length() {
        break
      }
      segment = end + 1
    }
    end += 1
  }
  true
}

///|
pub fn rest_version_header_valid(
  name : String,
  value : String,
  max_name_bytes : Int32,
  max_value_bytes : Int32,
) -> Bool {
  if !name.has_suffix("version") ||
    reserved_credential_header(name) ||
    name.length() > max_name_bytes ||
    value.is_empty() ||
    value.has_prefix(" ") ||
    value.has_suffix(" ") ||
    value.length() > max_value_bytes {
    return false
  }
  let mut segment = 0
  for index in 0..<name.length() {
    let c = name[index]
    if c == '-' {
      if segment == 0 {
        return false
      }
      segment = 0
    } else if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') {
      segment += 1
    } else {
      return false
    }
  }
  if segment != 7 {
    return false
  }
  for index in 0..<value.length() {
    let c = value[index]
    if c < ' ' || c > '~' {
      return false
    }
  }
  true
}
