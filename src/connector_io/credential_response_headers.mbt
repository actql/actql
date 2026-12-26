///|
struct CredentialResponseHeaderNames {
  names : Array[String]
}

///|
pub fn credential_response_header_names(
  names : Array[String],
) -> CredentialResponseHeaderNames? {
  if valid_credential_response_header_names(names) {
    Some({ names: names.copy(), })
  } else {
    None
  }
}

///|
pub fn CredentialResponseHeaderNames::names(
  self : CredentialResponseHeaderNames,
) -> Array[String] {
  self.names.copy()
}

///|
pub(all) struct CredentialObservedHeader {
  name : String
  value : String
  occurrences : Int32
}

///|
pub fn CredentialResponseHeaderNames::observe_fields(
  self : CredentialResponseHeaderNames,
  received : Array[(String, String)],
  combined~ : Bool = false,
) -> Array[CredentialObservedHeader]? {
  let selected = []
  for entry in received {
    let (name, value) = entry
    if self.names.search(name.to_lower()) is Some(index) {
      // Fetch joins repeated fields with comma + SP. A comma alone can
      // occur in a single ETag or URI. HTTP dates include the separator
      // itself, so require the complete date when it is present.
      let field = self.names[index]
      if combined && singleton_response_header(field) && value.contains(", ") {
        match field {
          "retry-after"
          | "expires"
          | "if-modified-since"
          | "if-unmodified-since"
          | "last-modified" =>
            if retry_after_date(value) is None {
              return None
            }
          _ => return None
        }
      }
      selected.push((index, value))
    }
  }
  self.observe(selected)
}

///|
fn credential_header_append_fits(
  previous : Int32,
  added : Int32,
  total : Int32,
) -> Bool {
  added <= CREDENTIAL_MAX_HEADER_VALUE_BYTES - previous &&
  added <= CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES - total
}

///|
// Node HTTP's singleton fields keep the first received value. The occurrence
// count remains separate so proof such as an ETag cannot hide duplicates.
fn singleton_response_header(name : String) -> Bool {
  match name {
    "age"
    | "etag"
    | "expires"
    | "from"
    | "if-modified-since"
    | "if-unmodified-since"
    | "last-modified"
    | "location"
    | "max-forwards"
    | "referer"
    | "retry-after"
    | "server"
    | "user-agent" => true
    _ => false
  }
}

///|
/// Project ordered occurrences from a physical capture to one observation
/// per declared name. The index identifies a name in the same declaration.
pub fn CredentialResponseHeaderNames::observe(
  self : CredentialResponseHeaderNames,
  received : Array[(Int32, String)],
) -> Array[CredentialObservedHeader]? {
  let values : Array[StringBuilder?] = Array::make(self.names.length(), None)
  let lengths = Array::make(self.names.length(), 0)
  let counts = Array::make(self.names.length(), 0)
  let mut total = 0
  for entry in received {
    let (index, value) = entry
    guard self.names.get(index) is Some(name) else { return None }
    counts[index] += 1
    if values[index] is Some(_) && singleton_response_header(name) {
      continue
    }
    let separator = if values[index] is Some(_) { 2 } else { 0 }
    let added = @utf8.encode(value).length() + separator
    if !credential_header_append_fits(lengths[index], added, total) {
      return None
    }
    lengths[index] += added
    total += added
    let text = match values[index] {
      Some(previous) => {
        previous.write_string(", ")
        previous
      }
      None => {
        let fresh = StringBuilder()
        values[index] = Some(fresh)
        fresh
      }
    }
    text.write_string(value)
  }
  let result = []
  for index, name in self.names {
    if values[index] is Some(value) {
      result.push({
        name,
        value: value.to_string(),
        occurrences: counts[index],
      })
    }
  }
  Some(result)
}
