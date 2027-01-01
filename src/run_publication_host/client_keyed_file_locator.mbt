///|
/// This continuation borrows the original listing under its original lookup
/// reservation. Its fixed control fields fit the lookup's 4096-byte control
/// allowance; it never allocates a per-file map or another row representation.
struct ClientKeyedFileLocator {
  lookup : ClientKeyedLookupInput
  request : ClientKeyedRequest
  mut cursor : @query.CapturedFileLocator?
  listings : ClientKeyedFileListings?
  mut position : Int32
  mut located : String?
}

///|
priv struct ClientKeyedFileListings {
  lookup : ClientKeyedLookupInput
  original : ClientComposedKeyedOriginal
  run : @strategy.CapturedDAG
  decisions : @strategy_view.BoundSourceDecisions
  left : ArrayView[Int32]
  reads : Array[@execution.SuppliedRelationRead?]
  mut next_read : Int32
}

///|
fn ClientKeyedFileListings::borrow(
  self : Self,
  position : Int32,
) -> (@query.CapturedInputSource, @execution.SuppliedRelationRead)? {
  guard self.left.get(position).bind(index => self.decisions.at(index))
    is Some(decision) &&
    decision.direct_read_index() is Some(direct) else {
    return None
  }
  // Walk the admitted inventory in the same order as the checked left.
  // Native Source evidence provides the original Direct index for both owners.
  while self.original.sources.get(self.next_read) is Some(source) {
    let index = self.next_read
    guard client_keyed_native_source_index(self.lookup, index) is Some(bound) &&
      bound <= direct else {
      return None
    }
    self.next_read += 1
    if bound == direct {
      guard self.reads.get(index) is Some(Some(read)) &&
        client_bound_direct_source_matches(self.run, decision, source) else {
        return None
      }
      return Some((source, read))
    }
  }
  None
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
pub fn start_client_keyed_file_locator(
  lookup : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  sources : Array[@query.CapturedInputSource],
  reads : Array[@execution.SuppliedRelationRead?],
) -> Result[ClientKeyedFileLocator, ClientKeyedRequestIssue] {
  guard client_keyed_file_locator_available(lookup, request) else {
    return Err(Assembly("invalid_file_locator_request"))
  }
  guard lookup.left.composed is Some(original) else {
    guard sources is [source] && reads is [Some(read)] else {
      return Err(ForeignLeft)
    }
    return prepare_client_keyed_file_locator(lookup, request, source, read).map(cursor => {
        lookup,
        request,
        cursor: Some(cursor),
        listings: None,
        position: 0,
        located: None,
      },
    )
  }
  guard sources.length() == original.sources.length() &&
    reads.length() == sources.length() &&
    client_composed_keyed_original_current(original) else {
    return Err(Assembly("invalid_file_locator_request"))
  }
  for index, source in sources {
    if !physical_equal(source, original.sources[index]) {
      return Err(ForeignLeft)
    }
  }
  let run = match original.origin {
    SourceReadOrigin(_, run, _, _) => run
    _ => {
      guard original.host is Some(host) else { return Err(ForeignLeft) }
      @strategy.captured_effect_run_dag(host)
    }
  }
  // The bound key's left lineage, not the surrounding Unit, selects the
  // original Reads. A split listing retains every member of that lineage.
  guard bound_client_keyed_source_port(
      original.keyed,
      @strategy.captured_dag_graph(run),
    )
    is Some((acquisition, _, decisions)) &&
    decisions.lookup_left_acquisitions(acquisition) is Some(left) else {
    return Err(ForeignLeft)
  }
  let listings = ClientKeyedFileListings::{
    lookup,
    original,
    run,
    decisions,
    left,
    reads,
    next_read: 0,
  }
  guard listings.borrow(0) is Some((source, read)) else {
    return Err(ForeignLeft)
  }
  prepare_client_keyed_file_locator(lookup, request, source, read).map(cursor => {
    lookup,
    request,
    cursor: Some(cursor),
    listings: Some(listings),
    position: 0,
    located: None,
  })
}

///|
pub fn cancel_client_keyed_file_locator(
  cursor : ClientKeyedFileLocator,
) -> Unit {
  if cursor.cursor is Some(active) {
    cursor.cursor = None
    @query.cancel_captured_file_locator(active)
  }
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
  guard cursor.cursor is Some(active) &&
    client_keyed_file_locator_available(cursor.lookup, cursor.request) else {
    cancel_client_keyed_file_locator(cursor)
    return Err(Assembly("invalid_file_locator_request"))
  }
  if !charge_keyed_lookup_input_work(cursor.lookup, 1) {
    cancel_client_keyed_file_locator(cursor)
    return Err(LookupLimit("work"))
  }
  match @query.advance_captured_file_locator(active) {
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
  cursor.cursor = None
  if cursor.listings is Some(listings) {
    cursor.position += 1
    if cursor.position < listings.left.length() {
      guard listings.borrow(cursor.position) is Some((source, read)) else {
        return fail_client_keyed_file_locator(cursor, ForeignLeft)
      }
      match
        prepare_client_keyed_file_locator(
          cursor.lookup,
          cursor.request,
          source,
          read,
        ) {
        Ok(next) => {
          cursor.cursor = Some(next)
          return Ok(None)
        }
        Err(issue) => return fail_client_keyed_file_locator(cursor, issue)
      }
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
