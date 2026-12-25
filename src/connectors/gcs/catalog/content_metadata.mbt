// A versioned Content read uses the original provider bytes, not the logical
// object-row projection (which has a different Int64/custom-metadata schema).
// This admission issues DATA only: capture and physical custody stay with the
// existing RowRun and installed Source.

///|
#derive(Eq, Debug)
pub(all) enum ContentMetadataIssue {
  InvalidMetadata
  MetadataMismatch
  VersionMismatch
  RepresentationUnsupported
  InvalidDigest
}

///|
fn content_decimal(text : String, positive~ : Bool) -> Bool {
  !text.is_empty() &&
  text.length() <= 20 &&
  text.iter().all(character => character >= '0' && character <= '9') &&
  ((text == "0" && !positive) || !text.has_prefix("0"))
}

///|
fn content_digest(text : String, expected : Int32) -> Bool {
  try {
    let bytes = @base64.decode(text[:])
    bytes.length() == expected && @base64.encode(bytes.exact_view()) == text
  } catch {
    _ => false
  }
}

///|
pub struct GcsContentMetadata {
  bucket : String
  object_name : String
  generation : String
  metageneration : String
  size_bytes : Int64
  media_type : String
  gzip : Bool
  crc32c : String
  md5 : String?
}

///|
// The complete original bounded parser rejects duplicate keys, including
// escaped-equivalent keys. Unknown provider fields are not normalized into
// replacement metadata or interpreted as authority.
pub fn admit_gcs_content_metadata(
  bytes : Bytes,
  bucket : String,
  name : String,
  generation : String,
  max_content_bytes : Int64,
  limits : ObjectMetadataLimits,
) -> Result[GcsContentMetadata, ContentMetadataIssue] {
  let root = match metadata_cursor(bytes, limits) {
    Ok(value) => value
    Err(_) => return Err(InvalidMetadata)
  }
  guard @decode.open_object(root) is Ok(object) else {
    return Err(MetadataMismatch)
  }
  guard metadata_text(object, "bucket", limits.max_bytes) == Some(bucket) &&
    metadata_text(object, "name", limits.max_bytes) == Some(name) &&
    metadata_text(object, "generation", 20) is Some(observed_generation) &&
    content_decimal(observed_generation, positive=true) &&
    metadata_text(object, "metageneration", 20) is Some(metageneration) &&
    content_decimal(metageneration, positive=true) &&
    metadata_text(object, "size", 20) is Some(size) &&
    content_decimal(size, positive=false) &&
    metadata_text(object, "contentType", 1024) is Some(media_type) &&
    upload_text(media_type, 1024) else {
    return Err(MetadataMismatch)
  }
  guard observed_generation == generation else { return Err(VersionMismatch) }
  // There is no binary64 conversion of the provider's integer text.
  guard @scalar.read_decimal_int64(size) is Ok(size_bytes) &&
    size_bytes <= max_content_bytes else {
    return Err(MetadataMismatch)
  }
  let gzip = match @decode.lookup(object, "contentEncoding") {
    None => false
    Some(value) => {
      guard @decode.text(value) is Ok(text) &&
        (text == "identity" || text == "gzip") else {
        return Err(RepresentationUnsupported)
      }
      text == "gzip"
    }
  }
  guard metadata_text(object, "crc32c", limits.max_bytes) is Some(crc32c) &&
    content_digest(crc32c, 4) else {
    return Err(InvalidDigest)
  }
  let md5 = match @decode.lookup(object, "md5Hash") {
    None => None
    Some(value) => {
      guard @decode.text(value) is Ok(text) && content_digest(text, 16) else {
        return Err(InvalidDigest)
      }
      Some(text)
    }
  }
  Ok({
    bucket,
    object_name: name,
    generation,
    metageneration,
    size_bytes,
    media_type,
    gzip,
    crc32c,
    md5,
  })
}

///|
pub fn content_metadata_json(
  bytes : Bytes,
  bucket : String,
  name : String,
  generation : String,
  max_content_bytes : Int64,
  limits : ObjectMetadataLimits,
) -> Result[String, ContentMetadataIssue] {
  admit_gcs_content_metadata(
    bytes, bucket, name, generation, max_content_bytes, limits,
  ).bind(metadata => metadata.wire(limits))
}

///|
fn GcsContentMetadata::wire(
  self : Self,
  limits : ObjectMetadataLimits,
) -> Result[String, ContentMetadataIssue] {
  let fields : Map[String, Json] = {
    "bucket": Json(self.bucket),
    "objectName": Json(self.object_name),
    "generation": Json(self.generation),
    "metageneration": Json(self.metageneration),
    "sizeBytes": Json(self.size_bytes.to_string()),
    "mediaType": Json(self.media_type),
    "crc32c": Json(self.crc32c),
  }
  if self.gzip {
    fields["contentEncoding"] = Json("gzip")
  }
  if self.md5 is Some(value) {
    fields["md5"] = Json(value)
  }
  // The private projection has bounded additional key spelling, not another
  // response allowance or a capacity grant. It overlaps the original bytes.
  if limits.max_bytes > 2147483391 {
    return Err(InvalidMetadata)
  }
  mutation_json(Json::object(fields), limits.max_bytes + 256, limits).map_err(_ => {
    InvalidMetadata
  })
}
