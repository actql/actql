///|
/// Detached provider data for the existing File Listing receiver. Resource
/// references are lent by the selected Site, never derived from a response's
/// claimed bucket or a URL in the body.
fn file_listing_optional_text(
  item : @decode.ObjectView,
  field : String,
  maximum : Int32,
) -> Result[String?, ObjectMetadataIssue] {
  match @decode.field(item, field) {
    Missing => Ok(None)
    _ => {
      guard metadata_text(item, field, maximum) is Some(value) &&
        value.iter().all(char => char >= ' ' && char.to_int() != 127) else {
        return Err(InvalidMetadata)
      }
      Ok(Some(value))
    }
  }
}

///|
/// Interpret the bounded JSON original after the shared HTTP reader accepts
/// its response. The File Listing receiver owns selection and the limits on
/// examined and retained items, requests, pages and total size.
pub fn admit_gcs_file_listing_page(
  original : @decode.Cursor,
  bucket : String,
  prefix : String,
  max_items : Int32,
  resource_for : (String) -> Json?,
  exact_timestamp~ : Bool = true,
) -> Result[@reader.FileListingPage, ObjectMetadataIssue] {
  guard @decode.open_object(original) is Ok(object) &&
    metadata_text(object, "kind", 32) == Some("storage#objects") else {
    return Err(InvalidLimits)
  }
  if @decode.lookup(object, "prefixes") is Some(prefixes) &&
    @decode.array_length(prefixes) != Some(0) {
    return Err(InvalidLimits)
  }
  let next_token = match
    file_listing_optional_text(object, "nextPageToken", 8192) {
    Ok(token) => token
    Err(_) => return Err(InvalidLimits)
  }
  let observed_rows = []
  if @decode.lookup(object, "items") is Some(observed) {
    guard @decode.array_length(observed) is Some(count) else {
      return Err(InvalidLimits)
    }
    guard count <= max_items else { return Err(BudgetExceeded) }
    for index in 0..<count {
      guard @decode.element_at(observed, index).bind(value => {
          @decode.open_object(value).to_option()
        })
        is Some(item) else {
        return Err(InvalidMetadata)
      }
      let row = match
        gcs_file_listing_item(item, bucket, prefix, exact_timestamp) {
        Ok(row) => row
        Err(issue) => return Err(issue)
      }
      observed_rows.push(row)
    }
  }
  let items = []
  for (name, row) in observed_rows {
    guard resource_for(name) is Some(resource) else {
      return Err(ObjectMismatch)
    }
    row["resource"] = resource
    items.push(Json::object(row))
  }
  Ok({ items, next_token, })
}

///|
fn file_listing_timestamp(value : String, exact : Bool) -> String? {
  guard value.has_suffix("Z") else { return None }
  if exact {
    return object_source_timestamp(value)
  }
  // Source-only installations retain the reported spelling. Their report has
  // always checked the UTC lexical form before the separate value admission.
  guard object_timestamp_fraction(value) is Some((zone, _)) &&
    zone == value.length() - 1 else {
    return None
  }
  for index in 0..<19 {
    let unit = value[index]
    let matches = match index {
      4 | 7 => unit == '-'
      10 => unit == 'T'
      13 | 16 => unit == ':'
      _ => unit >= '0' && unit <= '9'
    }
    guard matches else { return None }
  }
  Some(value)
}

///|
let gcs_file_generation_bytes : Int32 = 20

///|
let gcs_file_listing_media_type_bytes : Int32 = 1024

///|
/// Physical file generations are exact, positive decimal identifiers.
pub fn gcs_file_generation(version : String) -> Bool {
  !version.is_empty() &&
  version.length() <= gcs_file_generation_bytes &&
  version[0] >= '1' &&
  version[0] <= '9' &&
  version.iter().all(char => char >= '0' && char <= '9')
}

///|
fn gcs_file_listing_item(
  item : @decode.ObjectView,
  bucket : String,
  prefix : String,
  exact_timestamp : Bool,
) -> Result[(String, Map[String, Json]), ObjectMetadataIssue] {
  guard metadata_text(item, "bucket", 222) == Some(bucket) &&
    metadata_text(item, "name", 1024) is Some(name) &&
    name.has_prefix(prefix) &&
    !name.contains("\r") &&
    !name.contains("\n") else {
    return Err(ObjectMismatch)
  }
  // File generations are opaque provider version tokens. They do not use the
  // signed integer contract of the separate Objects view.
  guard metadata_text(item, "generation", gcs_file_generation_bytes)
    is Some(version) &&
    gcs_file_generation(version) &&
    metadata_integer(item, "size", positive=false) is Some(size) &&
    size <= 9007199254740991L else {
    return Err(InvalidMetadata)
  }
  let media_type = match
    file_listing_optional_text(
      item, "contentType", gcs_file_listing_media_type_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let modified = match file_listing_optional_text(item, "updated", 128) {
    Ok(None) => None
    Ok(Some(value)) => {
      guard file_listing_timestamp(value, exact_timestamp) is Some(timestamp) else {
        return Err(InvalidMetadata)
      }
      Some(timestamp)
    }
    Err(issue) => return Err(issue)
  }
  Ok(
    (
      name,
      Map::from_array([
        ("name", Json(name)),
        ("path", Json(name)),
        ("version", Json(version)),
        ("size_bytes", Json::number(size.to_double())),
        ("media_type", media_type.map_or(Json::null(), Json::string)),
        ("modified_at", modified.map_or(Json::null(), Json::string)),
      ]),
    ),
  )
}
