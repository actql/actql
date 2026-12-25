///|
/// Project the already declared Objects view from its own physical page.
pub async fn[Charge] read_gcs_objects(
  bucket : String,
  installed_prefix : String,
  request_wire : Bytes,
  page_items : Int32,
  request_bytes : Int32,
  response_bytes : Int32,
  max_pages : Int32,
  max_rows : Int32,
  exchange : async (@http.Request, Array[(String, String)], String?, Int32) -> Result[
    (@http.Receipt, Charge),
    Unit,
  ] noraise,
  receive : async (
    Int32,
    (Int32) -> Result[String, ObjectMetadataIssue],
    Charge,
  ) -> Result[Unit, Unit] noraise,
) -> String noraise {
  guard @http.encode_async_query_component(bucket, 3 * 222) is Some(segment) &&
    !segment.is_empty() &&
    @utf8.encode(bucket).length() <= 222 &&
    page_items > 0 &&
    page_items <= 1000 &&
    request_bytes > 0 &&
    response_bytes > 0 &&
    request_wire.length() <= response_bytes &&
    max_pages > 0 &&
    max_rows > 0 else {
    return "InvalidGcsObjectListing"
  }
  let limits : ObjectMetadataLimits = {
    max_bytes: response_bytes,
    max_nodes: response_bytes,
    max_depth: 64,
    max_metadata_entries: response_bytes,
  }
  let prefix = match
    object_listing_prefix(installed_prefix, request_wire, limits) {
    Ok(value) => value
    Err(issue) => return object_metadata_failure_code(issue)
  }
  let page_size = (remaining : Int64) => {
    Int64::min(page_items.to_int64(), remaining).to_int()
  }
  let request = gcs_listing_request(segment, request_bytes, response_bytes)
  let result = @reader.read_http_listing(
    request,
    max_pages,
    max_rows.to_int64(),
    (request, position, ordinal) => {
      exchange(
        request,
        gcs_listing_query(
          prefix,
          page_size(position.remaining_rows),
          position.cursor,
        ),
        position.cursor,
        ordinal,
      )
    },
    (bytes, position) => {
      admit_object_metadata_page(
        bytes,
        bucket,
        prefix,
        page_size(position.remaining_rows),
        limits,
      )
      .map(page => {
        (
          page,
          object_metadata_page_count(page),
          object_metadata_page_next_token(page),
        )
      })
      .map_err(issue => @reader.Projection(object_metadata_failure_code(issue)))
    },
    (page, charge) => {
      receive(
        object_metadata_page_count(page),
        index => {
          object_metadata_page_row_json(page, index, response_bytes, limits)
        },
        charge,
      )
    },
  )
  match result {
    Ok(_) => ""
    Err(BodyLimit) => "GcsObjectListingPageBytesExceeded"
    Err(Rejected) => "GcsObjectListingRejected"
    Err(RepresentationUnsupported) =>
      "GcsObjectListingRepresentationUnsupported"
    Err(RepeatedCursor) => "GcsObjectListingRepeatedToken"
    Err(RequestLimit) => "GcsObjectListingLimit"
    Err(Projection(reason)) => reason
    Err(_) => "InvalidGcsObjectListingPage"
  }
}
