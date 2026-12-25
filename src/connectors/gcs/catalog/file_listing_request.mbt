///|
fn gcs_listing_request(
  bucket_segment : String,
  request_bytes : Int32,
  response_bytes : Int32,
) -> @http.Request {
  {
    operation: "gcs:file:list",
    verb: Get,
    path: "/storage/v1/b/" + bucket_segment + "/o",
    headers: [("accept-encoding", "identity")],
    response_headers: ["content-encoding"],
    body: b"",
    max_request_bytes: request_bytes,
    max_response_bytes: response_bytes,
  }
}

///|
fn gcs_listing_query(
  prefix : String,
  items : Int32,
  cursor : String?,
) -> Array[(String, String)] {
  let query = [
    ("prefix", prefix),
    ("maxResults", items.to_string()),
    ("projection", "noAcl"),
  ]
  if cursor is Some(token) {
    query.push(("pageToken", token))
  }
  query
}

///|
/// The selected Site lends its original I/O ports and File Listing RowRun.
pub async fn[Charge] read_gcs_files(
  bucket : String,
  prefix : String,
  page_items : Int32,
  request_bytes : Int32,
  response_bytes : Int32,
  exact_timestamp : Bool,
  exchange : async (@http.Request, Array[(String, String)], String?, Int32) -> Result[
    (@http.Receipt, Charge),
    Unit,
  ] noraise,
  resource_for : (String) -> Json?,
  receive : async (Bytes, Charge) -> Result[Unit, Unit] noraise,
) -> String noraise {
  guard @http.encode_async_query_component(bucket, 3 * 222)
    is Some(bucket_segment) &&
    !bucket_segment.is_empty() &&
    bucket.iter().all(c => c >= ' ' && c.to_int() != 127) &&
    @utf8.encode(bucket).length() <= 222 &&
    @utf8.encode(prefix).length() <= 1024 &&
    page_items > 0 &&
    page_items <= 1000 &&
    request_bytes > 0 &&
    response_bytes > 0 else {
    return "InvalidGcsFileListing"
  }
  let request = gcs_listing_request(
    bucket_segment, request_bytes, response_bytes,
  )
  let result = @reader.read_http_file_listing(
    request,
    (request, cursor, ordinal) => {
      exchange(
        request,
        gcs_listing_query(prefix, page_items, cursor),
        cursor,
        ordinal,
      )
    },
    document => {
      admit_gcs_file_listing_page(
        document,
        bucket,
        prefix,
        page_items,
        resource_for,
        exact_timestamp~,
      ).map_err(issue => {
        match issue {
          BudgetExceeded => "GcsFileListingPageItemsExceeded"
          InvalidLimits => "InvalidGcsFileListingPage"
          _ => "GcsFileListingMetadataMismatch"
        }
      })
    },
    receive,
  )
  match result {
    Ok(_) => ""
    Err(BodyLimit) => "GcsFileListingPageBytesExceeded"
    Err(Rejected) => "GcsFileListingRejected"
    Err(RepresentationUnsupported) => "GcsFileListingRepresentationUnsupported"
    Err(EnvelopeLimit) => "GcsFileListingEnvelopeBytesExceeded"
    Err(InvalidJson(InvalidUnicodeEscape)) => "GcsFileListingMetadataMismatch"
    Err(InvalidJson(_) | InvalidOriginal) => "InvalidGcsFileListingPage"
    Err(Projection(reason)) => reason
    Err(RepeatedCursor | RequestLimit | Transport) =>
      "GcsFileListingReadStopped"
  }
}
