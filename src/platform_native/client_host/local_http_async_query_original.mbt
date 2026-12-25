///|
const HTTP_ASYNC_QUERY_ORIGINALS = "client_http_async_query_originals"

///|
/// A selected occurrence may claim at most one submit, across all processes.
/// The request commitment contains the exact target and body CID. It carries
/// no authorization header, credential material or user response body.
fn original_http_async_query_record(
  input : NativeLocalSiteReadRequest,
  acquisition : String,
) -> @local.InstalledHttpAsyncQueryRecord {
  let definition = @publication.publication_contract_identity(input.definition)
  let retained : Ref[(Int64, Bytes, String)?] = Ref(None)
  fn(observation) {
    guard input.read_scope is Some(scope) &&
      scope.phase is SourceExecution &&
      @host.client_request_identity_relation(
        input.identity,
        scope.access.base.request,
      ) ==
      @host.SameRequest else {
      return false
    }
    scope.phase = OriginalReadBorrowed
    defer {
      scope.phase = SourceExecution
    }
    let access = scope.access.base
    let journal = access.host.journal
    let recorded = access.in_original_read(
      (operations, current) => {
        let reads = Some(operations.reads)
        journal
        .transaction_with_reads(
          () => {
            guard current() else { return Err(AuthorizationDenied) }
            let run = match
              journal.retained(input.identity, reads~, observe_fresh_run=true) {
              Ok(Some(value)) => value
              Ok(None) => return Err(ForeignRun)
              Err(issue) => return Err(issue)
            }
            guard @publication.publication_contract_identity(run.definition) ==
              definition &&
              run.dispatch_reserved &&
              run.physical_start_claimed &&
              !run.cancellation_requested() else {
              return Err(CustodyLost)
            }
            retain_original_http_async_query(
              journal,
              operations,
              definition,
              acquisition,
              retained.val,
              observation,
            )
          },
          reads~,
        )
        .map_err(issue => Journal(issue))
      },
      source=scope.access.source,
    )
    match recorded {
      Ok(next) => {
        retained.val = Some(next)
        true
      }
      Err(_) => false
    }
  }
}

///|
fn retain_original_http_async_query(
  journal : NativeClientRunJournal,
  operations : NativeClientJournalOperationAccess,
  definition : String,
  acquisition : String,
  previous : (Int64, Bytes, String)?,
  observation : @local.InstalledHttpAsyncQueryObservation,
) -> Result[(Int64, Bytes, String), NativeClientRunJournalIssue] {
  if submitted_encode_construction(journal.database, operations) is Some(fund) {
    let text = match observation {
      BeforeSend(request) =>
        request.operation.length().to_int64() + request.path.length().to_int64()
      Accepted(handle, receipt) =>
        handle.length().to_int64() + receipt.length().to_int64()
      Refused(_, receipt) => receipt.length().to_int64()
    }
    // The same entered Read pays the JSON escaping and writer scratch.
    let bound = (
        text +
        definition.length().to_int64() +
        acquisition.length().to_int64() +
        128L
      ) *
      6L
    guard bound <= 2147483647L && fund(bound.to_int(), 16, 2) is Ok(_) else {
      return Err(CapacityExceeded)
    }
  }
  let (commitment, evidence) = match (previous, observation) {
    (None, BeforeSend(request)) if request.verb is Post =>
      (
        http_source_binding_cid([
          request.operation,
          request.path,
          "sha256:" + @sha.hex(request.body),
        ]),
        Json::array([Json::string("entered")]),
      )
    (Some((_, _, commitment)), Accepted(handle, receipt)) =>
      (
        commitment,
        Json::array([
          Json::string("accepted"),
          Json::string(handle),
          Json::string(receipt),
        ]),
      )
    (Some((_, _, commitment)), Refused(status, receipt)) =>
      (
        commitment,
        Json::array([
          Json::string("refused"),
          Json::number(status.to_double()),
          Json::string(receipt),
        ]),
      )
    _ => return Err(CustodyLost)
  }
  let body = @utf8.encode(
    Json::array([
      Json::string(definition),
      Json::string(acquisition),
      Json::string(commitment),
      evidence,
    ]).stringify(),
  )
  let bytes = body.length().to_int64()
  let byte_limit = journal.max_retained_intent_bytes
  let record_limit = journal.max_records.to_int64()
  let revision = match previous {
    None =>
      match
        (operations.reserve_capacity)(
          HTTP_ASYNC_QUERY_ORIGINALS,
          acquisition,
          bytes,
          1L,
          byte_limit,
          record_limit,
        ) {
        Ok(true) =>
          (operations.insert)(HTTP_ASYNC_QUERY_ORIGINALS, acquisition, body)
        Ok(false) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
    Some((revision, original, _)) => {
      let row : @host.ClientJournalPhysicalRow = {
        key: acquisition,
        revision,
        body: original,
      }
      match (operations.matches_row)(HTTP_ASYNC_QUERY_ORIGINALS, row) {
        Ok(true) => ()
        Ok(false) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
      let original_bytes = original.length().to_int64()
      let held : @sqlite.NativeCapacityUsage = {
        reserved_bytes: original_bytes,
        reserved_objects: 1L,
      }
      if bytes > original_bytes {
        match
          (operations.grow_capacity)(
            false,
            HTTP_ASYNC_QUERY_ORIGINALS,
            acquisition,
            held,
            bytes - original_bytes,
            0L,
            byte_limit,
            record_limit,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      (operations.compare_exchange)(
        HTTP_ASYNC_QUERY_ORIGINALS,
        acquisition,
        revision,
        body,
      )
    }
  }
  revision
  .map(value => (value, body, commitment))
  .map_err(issue => Physical(issue))
}
