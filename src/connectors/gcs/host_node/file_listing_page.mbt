///|
priv enum FileListingPageIssue {
  Malformed
  ItemLimit
  MetadataMismatch
}

///|
priv struct FileListingItem {
  name : String
  generation : String
  size : Int64
  media_type : String?
  updated : String?
}

///|
priv struct FileListingPage {
  items : Array[FileListingItem]
  next_token : String?
}

///|
fn file_listing_text(text : String, max_bytes : Int32) -> Bool {
  !text.is_empty() &&
  @scalar.admit_utf8_length(text, max_bytes) is Ok(_) &&
  text
  .iter()
  .all(character => character.to_int() >= 32 && character.to_int() != 127)
}

///|
fn file_listing_target_valid(bucket : String, prefix : String) -> Bool {
  file_listing_text(bucket, 222) &&
  @scalar.admit_utf8_length(prefix, 1024) is Ok(_)
}

///|
fn file_listing_digits(text : String, allow_zero : Bool) -> Bool {
  if text == "0" {
    return allow_zero
  }
  !text.is_empty() &&
  text.length() <= 20 &&
  text[0] != '0' &&
  text.iter().all(character => character >= '0' && character <= '9')
}

///|
fn file_listing_size(text : String) -> Int64? {
  guard file_listing_digits(text, true) && text.length() <= 16 else {
    return None
  }
  let mut size = 0L
  for digit in text {
    size = size * 10L + (digit.to_int() - 48).to_int64()
  }
  if size <= 9007199254740991L {
    Some(size)
  } else {
    None
  }
}

///|
fn file_listing_timestamp(text : String) -> Bool {
  let length = text.length()
  if length < 20 || length > 30 || text[length - 1] != 'Z' {
    return false
  }
  let timestamp_end = length - 1
  for index in 0..<timestamp_end {
    let unit = text[index]
    let valid = match index {
      4 | 7 => unit == '-'
      10 => unit == 'T'
      13 | 16 => unit == ':'
      19 => length > 21 && unit == '.'
      _ => unit >= '0' && unit <= '9'
    }
    if !valid {
      return false
    }
  }
  true
}

///|
extern "js" fn decode_listing_json(text : String) -> JsGcsListingValue = "JSON.parse"

///|
extern "js" fn absent_listing_field(value : JsGcsListingValue) -> Bool = "value => value === undefined"

///|
fn listing_text_field(object : JsGcsListingValue, name : String) -> String? {
  let value = listing_field(object, name)
  if listing_string(value) {
    Some(listing_to_string(value))
  } else {
    None
  }
}

///|
fn file_listing_optional_text(
  field : JsGcsListingValue,
  admit : (String) -> Bool,
) -> Result[String?, FileListingPageIssue] {
  if absent_listing_field(field) {
    return Ok(None)
  }
  if listing_string(field) {
    let value = listing_to_string(field)
    if admit(value) {
      return Ok(Some(value))
    }
  }
  Err(MetadataMismatch)
}

///|
fn admit_file_listing_item(
  value : JsGcsListingValue,
  bucket : String,
  prefix : String,
  normalize_timestamps : Bool,
) -> Result[FileListingItem, FileListingPageIssue] {
  guard listing_object(value) &&
    listing_text_field(value, "bucket") == Some(bucket) &&
    listing_text_field(value, "name") is Some(name) &&
    !name.is_empty() &&
    name.has_prefix(prefix) &&
    @scalar.admit_utf8_length(name, 1024) is Ok(_) &&
    !name.contains("\r") &&
    !name.contains("\n") &&
    listing_text_field(value, "generation") is Some(generation) &&
    file_listing_digits(generation, false) &&
    listing_text_field(value, "size") is Some(size_text) &&
    file_listing_size(size_text) is Some(size) else {
    return Err(MetadataMismatch)
  }
  let media_type = match
    file_listing_optional_text(listing_field(value, "contentType"), text => {
      file_listing_text(text, 1024)
    }) {
    Ok(item) => item
    Err(issue) => return Err(issue)
  }
  let updated = match
    file_listing_optional_text(
      listing_field(value, "updated"),
      file_listing_timestamp,
    ) {
    Ok(Some(text)) if normalize_timestamps => {
      guard @catalog.object_source_timestamp(text) is Some(normalized) &&
        normalized.length() <= 30 else {
        return Err(MetadataMismatch)
      }
      Some(normalized)
    }
    Ok(item) => item
    Err(issue) => return Err(issue)
  }
  Ok({ name, generation, size, media_type, updated, })
}

///|
/// The provider JSON codec preserves escaped UTF-16 code units so field
/// admission can distinguish malformed metadata from a malformed envelope.
fn admit_file_listing_page(
  bytes : Bytes,
  bucket : String,
  prefix : String,
  max_items : Int32,
  normalize_timestamps : Bool,
) -> Result[FileListingPage, FileListingPageIssue] {
  let text = @utf8.decode(bytes, ignore_bom=true) catch {
    _ => return Err(Malformed)
  }
  let parsed = match check_file_listing_port(() => decode_listing_json(text)) {
    Ok(value) => value
    Err(_) => return Err(Malformed)
  }
  guard listing_object(parsed) &&
    listing_text_field(parsed, "kind") == Some("storage#objects") else {
    return Err(Malformed)
  }
  let prefixes = listing_field(parsed, "prefixes")
  if !absent_listing_field(prefixes) &&
    (!listing_array(prefixes) || listing_array_length(prefixes) != 0) {
    return Err(Malformed)
  }
  let token = listing_field(parsed, "nextPageToken")
  let next_token = if absent_listing_field(token) {
    None
  } else {
    guard listing_string(token) &&
      file_listing_text(listing_to_string(token), 8192) else {
      return Err(Malformed)
    }
    Some(listing_to_string(token))
  }
  let original_items = listing_field(parsed, "items")
  if absent_listing_field(original_items) {
    return Ok({ items: [], next_token, })
  }
  if !listing_array(original_items) {
    return Err(Malformed)
  }
  let length = listing_array_length(original_items)
  if length > max_items {
    return Err(ItemLimit)
  }
  let items = []
  for index in 0..<length {
    match
      admit_file_listing_item(
        listing_array_item(original_items, index),
        bucket,
        prefix,
        normalize_timestamps,
      ) {
      Ok(item) => items.push(item)
      Err(issue) => return Err(issue)
    }
  }
  Ok({ items, next_token, })
}
