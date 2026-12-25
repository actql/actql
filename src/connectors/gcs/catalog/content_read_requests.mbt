///|
pub struct GcsVersionedContentTarget {
  bucket : String
  object_name : String
  generation : String
  priv path : String
  priv target_bytes : Int32
}

///|
/// The object path comes from the original File Listing locator. Scope comes
/// from the selected Site, and the version remains opaque provider text.
pub fn prepare_gcs_versioned_content_target(
  bucket : String,
  prefix : String,
  object_name : String,
  generation : String,
  target_bytes : Int32,
) -> GcsVersionedContentTarget? {
  guard upload_text(bucket, 222) &&
    @scalar.admit_utf8_length(prefix, 1024) is Ok(_) &&
    @scalar.admit_utf8_length(object_name, 1024) is Ok(_) &&
    !object_name.is_empty() &&
    !object_name.contains("\r") &&
    !object_name.contains("\n") &&
    object_name.has_prefix(prefix) &&
    gcs_file_generation(generation) &&
    @http.encode_async_query_component(bucket, target_bytes)
    is Some(bucket_segment) &&
    @http.encode_async_query_component(object_name, target_bytes)
    is Some(name_segment) else {
    return None
  }
  let path = "/storage/v1/b/" + bucket_segment + "/o/" + name_segment
  Some({ bucket, object_name, generation, path, target_bytes, })
}

///|
fn GcsVersionedContentTarget::request(
  self : Self,
  query : ArrayView[(String, String)],
  headers : Array[(String, String)],
  max_response_bytes : Int32,
) -> @http.Request? {
  guard max_response_bytes > 0 &&
    @http.credential_query_target(self.path, query, self.target_bytes)
    is Some(target) else {
    return None
  }
  Some({
    operation: "gcs:file:read",
    verb: Get,
    path: target.text(),
    headers,
    response_headers: [
      "content-encoding", "content-range", "x-goog-generation", "x-goog-metageneration",
    ],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes,
  })
}

///|
pub fn GcsVersionedContentTarget::metadata_request(
  self : Self,
  max_metadata_bytes : Int32,
) -> @http.Request? {
  self.request(
    [("generation", self.generation), ("ifGenerationMatch", self.generation)][:],
    [("accept-encoding", "identity")],
    max_metadata_bytes,
  )
}

///|
pub fn GcsVersionedContentTarget::media_request(
  self : Self,
  metadata : GcsContentMetadata,
) -> @http.Request? {
  guard self.bucket == metadata.bucket &&
    self.object_name == metadata.object_name &&
    self.generation == metadata.generation &&
    metadata.size_bytes <= 2147483647L else {
    return None
  }
  let headers = [
    ("accept-encoding", if metadata.gzip { "gzip" } else { "identity" }),
  ]
  if metadata.gzip && metadata.size_bytes > 0L {
    headers.push(("range", "bytes=0-" + (metadata.size_bytes - 1L).to_string()))
  }
  self.request(
    [
      ("generation", self.generation),
      ("ifGenerationMatch", self.generation),
      ("alt", "media"),
      ("ifMetagenerationMatch", metadata.metageneration),
    ][:],
    headers,
    Int32::max(1, metadata.size_bytes.to_int()),
  )
}

///|
pub(all) enum GcsStoredResponseIssue {
  Rejected
  UnexpectedHeader
  RepresentationMismatch
  VersionMismatch
  Metadata(ContentMetadataIssue)
}

///|
/// Select only the declared headers of the original response. The Range is
/// the exact stored-byte interval from Metadata, never provider-selected.
fn gcs_check_stored_response(
  receipt : @http.Receipt,
  gzip : Bool,
  complete_range : String?,
  generation : String,
  metageneration : String,
) -> Result[Unit, GcsStoredResponseIssue] {
  let response = receipt.response
  let mut encoding = None
  let mut range = None
  let mut observed_generation = None
  let mut observed_metageneration = None
  for (name, value) in response.headers {
    match name {
      "content-encoding" if encoding is None => encoding = Some(value)
      "content-range" if range is None => range = Some(value)
      "x-goog-generation" if observed_generation is None =>
        observed_generation = Some(value)
      "x-goog-metageneration" if observed_metageneration is None =>
        observed_metageneration = Some(value)
      _ => return Err(UnexpectedHeader)
    }
  }
  let expected_range = if response.status == 206 {
    complete_range
  } else {
    None
  }
  guard range == expected_range &&
    (if gzip {
      encoding == Some("gzip")
    } else {
      encoding is (None | Some("identity"))
    }) else {
    return Err(RepresentationMismatch)
  }
  guard observed_generation.map_or(true, value => value == generation) &&
    observed_metageneration.map_or(true, value => value == metageneration) else {
    return Err(VersionMismatch)
  }
  Ok(())
}

///|
pub fn GcsVersionedContentTarget::admit_metadata_response(
  self : Self,
  receipt : @http.Receipt,
  max_content_bytes : Int64,
  limits : ObjectMetadataLimits,
) -> Result[GcsContentMetadata, GcsStoredResponseIssue] {
  guard @http.accepted_credential_http_status(
    receipt.response.accepted,
    () => receipt.response.status.to_double(),
    false,
  ) else {
    return Err(Rejected)
  }
  admit_gcs_content_metadata(
    receipt.response.body,
    self.bucket,
    self.object_name,
    self.generation,
    max_content_bytes,
    limits,
  )
  .map_err(issue => GcsStoredResponseIssue::Metadata(issue))
  .bind(metadata => {
    gcs_check_stored_response(
      receipt,
      false,
      None,
      metadata.generation,
      metadata.metageneration,
    ).map(_ => metadata)
  })
}

///|
pub fn GcsContentMetadata::check_media_response(
  self : Self,
  response : @http.Receipt,
) -> Result[Unit, GcsStoredResponseIssue] {
  let range = if self.gzip && self.size_bytes > 0L {
    Some(
      "bytes 0-" +
      (self.size_bytes - 1L).to_string() +
      "/" +
      self.size_bytes.to_string(),
    )
  } else {
    None
  }
  guard @http.accepted_credential_http_status(
    response.response.accepted,
    () => response.response.status.to_double(),
    range is Some(_),
  ) else {
    return Err(Rejected)
  }
  gcs_check_stored_response(
    response,
    self.gzip,
    range,
    self.generation,
    self.metageneration,
  )
}
