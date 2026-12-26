///|
const HTTP_ASYNC_QUERY_ORIGINALS = "client_http_async_query_originals"

///|
priv struct NativeHttpAsyncQueryKey {
  invocation : String
  definition : String
  request_scope : String
}

///|
fn NativeHttpAsyncQueryKey::storage_key(self : Self) -> String {
  self.request_scope + ":" + self.definition + ":" + self.invocation
}

///|
priv enum NativeHttpAsyncQuerySaved {
  SavedSubmit
  SavedAcceptance
  SavedRefusal(Int32)
}

///|
fn observe_original_http_async_query(
  journal : NativeClientRunJournal,
  operations : NativeClientJournalOperationAccess,
  key : NativeHttpAsyncQueryKey,
) -> Result[NativeHttpAsyncQuerySaved?, NativeClientRunJournalIssue] {
  let limit = Int64::min(journal.max_retained_intent_bytes, 2147483647L)
  let row = match
    (operations.reads.read_bounded)(
      HTTP_ASYNC_QUERY_ORIGINALS,
      key.storage_key(),
      limit,
    ) {
    Ok(row) => row
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Physical(issue))
  }
  if submitted_encode_construction(journal.database, operations) is Some(fund) {
    guard fund(row.body.length(), 16, 2) is Ok(_) else {
      return Err(CapacityExceeded)
    }
  }
  let object = local_read_evidence_object(
    row.body,
    ["run", "source", "request", "state", "handle", "receipt", "status"],
    row.body.length(),
  )
  guard object is Ok(fields) &&
    @decode.nonempty_text_field(fields, "run") == Some(key.definition) &&
    @decode.nonempty_text_field(fields, "source") == Some(key.invocation) &&
    @decode.nonempty_text_field(fields, "request") is Some(request) &&
    @publication.valid_contract_cid(request) else {
    return Err(CustodyLost)
  }
  match (@decode.nonempty_text_field(fields, "state"), row.revision) {
    (Some("entered"), 0L) if @decode.lookup(fields, "handle") is None &&
      @decode.lookup(fields, "receipt") is None &&
      @decode.lookup(fields, "status") is None => Ok(Some(SavedSubmit))
    (Some("accepted"), 1L) if @decode.nonempty_text_field(fields, "handle")
      is Some(_) &&
      @decode.nonempty_text_field(fields, "receipt") is Some(_) &&
      @decode.lookup(fields, "status") is None => Ok(Some(SavedAcceptance))
    (Some("refused"), 1L) if @decode.nonempty_text_field(fields, "receipt")
      is Some(_) &&
      @decode.lookup(fields, "handle") is None &&
      @decode.lookup(fields, "status") is Some(raw) &&
      @decode.safe_integer(raw) is Ok(status) &&
      status >= 300L &&
      status < 500L &&
      status != 408L => Ok(Some(SavedRefusal(status.to_int())))
    _ => Err(CustodyLost)
  }
}

///|
fn prepare_original_http_async_query(
  input : NativeLocalSiteReadRequest,
  invocation : String,
) -> Result[@local.InstalledHttpAsyncQueryRecord, NativeLocalSourceReadFailure] {
  let scope = input.read_scope
  let key : NativeHttpAsyncQueryKey = {
    invocation,
    definition: @publication.publication_contract_identity(input.definition),
    request_scope: @host.client_request_scope_cid(input.identity),
  }
  guard scope.phase is SourceExecution &&
    @host.client_request_identity_relation(
      input.identity,
      scope.access.base.request,
    ) ==
    @host.SameRequest else {
    return Err(HttpAsyncQueryUnresolved)
  }
  scope.phase = OriginalReadBorrowed
  defer {
    scope.phase = SourceExecution
  }
  let access = scope.access.base
  match
    access.in_original_read(
      (operations, current) => {
        if current() is Err(issue) {
          return Err(issue)
        }
        observe_original_http_async_query(access.host.journal, operations, key).map_err(issue => {
            Journal(issue)
          },
        )
      },
      source=scope.access.source,
    ) {
    Ok(None) => Ok(original_http_async_query_record(input, key))
    Ok(Some(SavedRefusal(status))) => Err(HttpStatus(status))
    Ok(Some(SavedSubmit | SavedAcceptance)) => Err(HttpAsyncQueryUnresolved)
    Err(AuthorizationDenied | SourceAccountDenied) => Err(AccountDenied)
    Err(_) => Err(HttpAsyncQueryUnresolved)
  }
}

///|
/// A selected occurrence may claim at most one submit, across all processes.
/// The request commitment contains the exact target and body CID. It carries
/// no authorization header, credential material or user response body.
fn original_http_async_query_record(
  input : NativeLocalSiteReadRequest,
  key : NativeHttpAsyncQueryKey,
) -> @local.InstalledHttpAsyncQueryRecord {
  let scope = input.read_scope
  let retained : Ref[(Int64, Bytes, String)?] = Ref(None)
  fn(observation) {
    guard scope.phase is SourceExecution &&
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
            if current() is Err(issue) {
              return Err(issue.journal_authorization_issue(AuthorizationDenied))
            }
            let run = match
              journal.retained(input.identity, reads~, observe_fresh_run=true) {
              Ok(Some(value)) => value
              Ok(None) => return Err(ForeignRun)
              Err(issue) => return Err(issue)
            }
            guard @publication.publication_contract_identity(run.definition) ==
              key.definition &&
              run.dispatch_reserved &&
              run.physical_start_claimed &&
              !run.cancellation_requested() else {
              return Err(CustodyLost)
            }
            retain_original_http_async_query(
              journal,
              operations,
              key,
              retained.val,
              observation,
            )
          },
          reads~,
        )
        .map_err(issue => issue.values_authorization_issue())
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
  key : NativeHttpAsyncQueryKey,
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
        key.definition.length().to_int64() +
        key.invocation.length().to_int64() +
        160L
      ) *
      6L
    guard bound <= 2147483647L && fund(bound.to_int(), 16, 2) is Ok(_) else {
      return Err(CapacityExceeded)
    }
  }
  let (commitment, fields) : (String, Map[String, Json]) = match
    (previous, observation) {
    (None, BeforeSend(request)) if request.verb is Post =>
      (
        http_source_binding_cid([
          request.operation,
          request.path,
          "sha256:" + @sha.hex(request.body),
        ]),
        { "state": Json::string("entered") },
      )
    (Some((_, _, commitment)), Accepted(handle, receipt)) =>
      (
        commitment,
        {
          "state": Json::string("accepted"),
          "handle": Json::string(handle),
          "receipt": Json::string(receipt),
        },
      )
    (Some((_, _, commitment)), Refused(status, receipt)) =>
      (
        commitment,
        {
          "state": Json::string("refused"),
          "status": Json::number(status.to_double()),
          "receipt": Json::string(receipt),
        },
      )
    _ => return Err(CustodyLost)
  }
  fields["run"] = Json::string(key.definition)
  fields["source"] = Json::string(key.invocation)
  fields["request"] = Json::string(commitment)
  let body = @utf8.encode(Json::object(fields).stringify())
  let acquisition = key.storage_key()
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
