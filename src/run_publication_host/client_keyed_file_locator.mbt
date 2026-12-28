///|
/// This continuation borrows the original listing under its original lookup
/// reservation. Its fixed control fields fit the lookup's 4096-byte control
/// allowance; it never allocates a per-file map or another row representation.
struct ClientKeyedFileLocator {
  lookup : ClientKeyedLookupInput
  request : ClientKeyedRequest
  mut cursor : @query.CapturedFileLocator
  listings : (
    Array[@query.CapturedInputSource],
    Array[@execution.SuppliedRelationRead?],
  )?
  mut position : Int32
  mut located : String?
}

///|
fn client_keyed_file_locator_available(
  lookup : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
) -> Bool {
  !lookup.closed &&
  lookup.completed is None &&
  lookup.copying is None &&
  lookup.preparation is None &&
  lookup.selected_request is Some(selected) &&
  physical_equal(selected, request) &&
  physical_equal(request.left, lookup.left) &&
  lookup.selected_index == Some(-1) &&
  request.attempts == 0L &&
  !request.io_complete &&
  lookup.left.lookup_issue is None &&
  client_keyed_request_matches_acquisition(request, lookup.left.acquisition)
}

///|
pub fn start_client_keyed_file_locator(
  lookup : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  source : @query.CapturedInputSource,
  read : @execution.SuppliedRelationRead,
) -> Result[ClientKeyedFileLocator, ClientKeyedRequestIssue] {
  prepare_client_keyed_file_locator(lookup, request, source, read).map(cursor => {
    lookup,
    request,
    cursor,
    listings: None,
    position: 0,
    located: None,
  })
}

///|
fn prepare_client_keyed_file_locator(
  lookup : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  source : @query.CapturedInputSource,
  read : @execution.SuppliedRelationRead,
) -> Result[@query.CapturedFileLocator, ClientKeyedRequestIssue] {
  if !client_keyed_file_locator_available(lookup, request) ||
    !client_keyed_left_source_matches(lookup.left, source) {
    return Err(Assembly("invalid_file_locator_request"))
  }
  if !charge_keyed_lookup_input_work(lookup, 1) {
    return Err(LookupLimit("work"))
  }
  guard @acquisition.keyed_row_request_field(request.request, "resource")
    is Some(resource) &&
    resource.value is @values.Reference(reference) &&
    @acquisition.keyed_row_request_field(request.request, "version")
    is Some(version) &&
    version.value is @values.Text(version) &&
    @query.start_captured_file_locator(
      source,
      read,
      reference,
      version,
      lookup.max_bytes,
    )
    is Some(cursor) else {
    return Err(Assembly("file_locator_unavailable"))
  }
  Ok(cursor)
}

///|
pub fn start_client_composed_keyed_file_locator(
  lookup : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  sources : Array[@query.CapturedInputSource],
  reads : Array[@execution.SuppliedRelationRead?],
) -> Result[ClientKeyedFileLocator, ClientKeyedRequestIssue] {
  guard lookup.left.composed is Some(original) &&
    client_keyed_file_locator_available(lookup, request) &&
    sources.length() == original.sources.length() &&
    reads.length() == sources.length() &&
    client_composed_keyed_original_current(original) else {
    return Err(Assembly("invalid_file_locator_request"))
  }
  for index, source in sources {
    if !physical_equal(source, original.sources[index]) || reads[index] is None {
      return Err(ForeignLeft)
    }
  }
  guard sources.get(0) is Some(source) && reads[0] is Some(read) else {
    return Err(ForeignLeft)
  }
  prepare_client_keyed_file_locator(lookup, request, source, read).map(cursor => {
    lookup,
    request,
    cursor,
    listings: Some((sources, reads)),
    position: 0,
    located: None,
  })
}

///|
pub fn cancel_client_keyed_file_locator(
  cursor : ClientKeyedFileLocator,
) -> Unit {
  @query.cancel_captured_file_locator(cursor.cursor)
  cursor.located = None
}

///|
fn fail_client_keyed_file_locator(
  cursor : ClientKeyedFileLocator,
  issue : ClientKeyedRequestIssue,
) -> Result[String?, ClientKeyedRequestIssue] {
  cancel_client_keyed_file_locator(cursor)
  ignore(keyed_lookup_fail(cursor.lookup.left, issue))
  Err(issue)
}

///|
/// Charge the same original allowance before every bounded metadata step.
/// Cleanup/cancellation neither sends nor renews that allowance.
pub fn advance_client_keyed_file_locator(
  cursor : ClientKeyedFileLocator,
) -> Result[String?, ClientKeyedRequestIssue] {
  if !client_keyed_file_locator_available(cursor.lookup, cursor.request) {
    cancel_client_keyed_file_locator(cursor)
    return Err(Assembly("invalid_file_locator_request"))
  }
  if !charge_keyed_lookup_input_work(cursor.lookup, 1) {
    cancel_client_keyed_file_locator(cursor)
    return Err(LookupLimit("work"))
  }
  match @query.advance_captured_file_locator(cursor.cursor) {
    CapturedFileLocatorContinue => return Ok(None)
    CapturedFileLocatorComplete(path) => {
      if cursor.located is Some(_) {
        return fail_client_keyed_file_locator(
          cursor,
          Assembly("ambiguous_file_locator"),
        )
      }
      cursor.located = Some(path)
    }
    CapturedFileLocatorAbsent => ()
    CapturedFileLocatorFailed =>
      return fail_client_keyed_file_locator(
        cursor,
        Assembly("file_locator_unavailable"),
      )
  }
  if cursor.listings is Some((sources, reads)) {
    cursor.position += 1
    if cursor.position < sources.length() {
      guard reads[cursor.position] is Some(read) else {
        return Err(ForeignLeft)
      }
      return prepare_client_keyed_file_locator(
        cursor.lookup,
        cursor.request,
        sources[cursor.position],
        read,
      ).map(next => {
        cursor.cursor = next
        None
      })
    }
  }
  let located = cursor.located
  cancel_client_keyed_file_locator(cursor)
  guard located is Some(path) else {
    return fail_client_keyed_file_locator(
      cursor,
      Assembly("file_locator_unavailable"),
    )
  }
  Ok(Some(path))
}
