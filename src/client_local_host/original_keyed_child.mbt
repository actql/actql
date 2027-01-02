///|
pub(all) enum ClientOriginalKeyedChildIssue {
  Lookup(@publication_host.ClientKeyedRequestIssue)
  Acquisition(@row_source_host.RowHostIssue)
}

///|
// The caller still owns the same child RowRun until consumer/transport cleanup.
// Borrow only its actual retained exact request, never response-rebuilt input
// or a same-schema foreign capture. Response cardinality/correlation was checked
// by that Row owner and is rechecked by the existing bounded assembly admission.
pub fn begin_client_original_keyed_lookup_response(
  keyed : @publication_host.ClientKeyedAcquisition,
  lookup : @publication_host.ClientKeyedLookupInput,
  request : @publication_host.ClientKeyedRequest,
  capture : @row_source_host.RowKeyedSourceCapture,
) -> Result[Unit, ClientOriginalKeyedChildIssue] {
  guard @publication_host.client_keyed_request_value(request, keyed)
    is Some(original_request) &&
    @row_source_host.keyed_row_capture_matches_request(
      capture, original_request,
    ) else {
    return Err(Lookup(@publication_host.ForeignLeft))
  }
  let read = match @row_source_host.keyed_row_capture_read(capture) {
    Ok(value) => value
    Err(issue) => return Err(Acquisition(issue))
  }
  @publication_host.begin_client_keyed_lookup_response(
    lookup,
    request,
    read,
    capture=Some(capture),
  ).map_err(issue => Lookup(issue))
}
