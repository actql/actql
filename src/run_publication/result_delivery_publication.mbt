///|
pub suberror ResultDeliveryPublicationIssue {
  DeliveryAuthorizationDenied
  DeliveryGrantExpired
  DeliveryByteLimit
  DeliveryInvalidDigest
  DeliveryInvalidAttempt
  DeliveryAttemptReissueFailed(Error)
  DeliveryUnresolvedAttempt
  DeliveryTerminalAttempt
}

///|
pub(all) enum DeliveryAttemptOriginal[Contract] {
  IssuedAttempt
  StoredAttempt(Contract, String)
}

///|
pub(all) enum DeliveryAttemptClaim[Contract] {
  NewAttempt(DeliveryAttemptOriginal[Contract])
  RetainedAttempt(DeliveryAttemptOriginal[Contract])
}

///|
pub(all) enum DeliveryWriteFailure {
  DeliveryUnconfirmed
  DeliveryInterrupted
}

///|
pub(all) struct ResultDeliveryStoreIO[Contract] {
  issue_attempt : (String) -> Contract raise
  claim : async (Contract, Contract) -> DeliveryAttemptClaim[Contract]
  same_contract : (Contract, Contract) -> Bool raise
  same_wire : (Contract, Contract) -> Bool raise
  latest : async (Contract) -> (Contract, PublicationContract)?
  confirm : async (Contract) -> Unit
  read_receipt : async (String) -> Contract
  issue_streaming : (Contract, String) -> Contract raise
  issue_failure : (
    Contract,
    Contract,
    DeliveryFailureTerminalAction,
    Int64,
    String,
  ) -> Contract raise
  issue_success : (Contract, Contract, String, String, Int64) -> (
    Contract,
    Contract,
  ) raise
  append : async (Contract) -> Unit
  append_completion : async (Contract, Contract, Contract) -> Unit
  retain_failure : (
    DeliveryWriteFailure,
    Error,
    FixedArray[Contract],
    Error,
    async (Contract) -> Unit,
  ) -> Error raise
}

///|
pub(all) enum ResultDeliveryCompletionOrigin {
  FirstDelivery
  ConfirmedDelivery
  RecoveredDeliveryCommit
}

///|
pub(all) struct ResultDeliveryCompletion[Contract] {
  attempt : Contract
  record : Contract
  receipt : Contract
  origin : ResultDeliveryCompletionOrigin
  confirmed : Int64
  sha256 : String
}

///|
pub(all) struct ResultDeliveryPublicationIO[Contract] {
  resolve : async () -> Bool
  clock : () -> String raise
  authorize_attempt : async (String) -> Bool
  transfer : async (Contract, async (Bytes) -> Unit) -> Unit
  write : async (Bytes, Int32) -> Unit
  finish : async () -> Unit
  grant_valid_at : (String) -> Bool raise
  grant_allows_bytes : (Int64) -> Bool raise
  hash : (Bytes) -> Unit raise
  digest : async () -> String
  check_cancellation : () -> Unit raise
  cancellation_observed : () -> Bool raise
}

///|
pub fn issue_delivery_start_record(
  attempt : PublicationContract,
  observed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  issue_delivery_record(
    attempt,
    None,
    "streaming",
    0,
    "exact",
    None,
    None,
    None,
    None,
    observed_at,
    [],
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// A fresh slot may still need its atomic write. A first claim returned by the
/// configured Store already has that Store's original selection.
pub(all) enum DeliveryStartObservation[Original] {
  ReadStart(Original?)
  ClaimedFirstStart(Original)
}

///|
pub(all) enum DeliveryStartSelection {
  FreshStart
  ExistingStart
  ConflictingStart
}

///|
pub fn[Original] select_delivery_start(
  observed : DeliveryStartObservation[Original],
  matches_start : (Original) -> Bool raise?,
) -> DeliveryStartSelection raise? {
  match observed {
    ReadStart(None) => FreshStart
    ReadStart(Some(value)) if matches_start(value) => ExistingStart
    ClaimedFirstStart(value) if matches_start(value) => FreshStart
    ReadStart(Some(_)) | ClaimedFirstStart(_) => ConflictingStart
  }
}

///|
priv enum SelectedResultDeliveryStart[Contract] {
  BeginSelectedDelivery(Contract)
  ConfirmSelectedDelivery(Contract)
}

///|
fn[Contract] select_delivery_attempt(
  store : ResultDeliveryStoreIO[Contract],
  issued : Contract,
  claim : DeliveryAttemptClaim[Contract],
) -> SelectedResultDeliveryStart[Contract] raise {
  let (original, observed) = match claim {
    NewAttempt(original) => (original, ClaimedFirstStart(original))
    RetainedAttempt(original) => (original, ReadStart(Some(original)))
  }
  let selected = match original {
    IssuedAttempt => issued
    StoredAttempt(contract, _) => contract
  }
  let selection = select_delivery_start(observed, evidence => {
    match evidence {
      IssuedAttempt => true
      StoredAttempt(contract, requested_at) =>
        try {
          let expected = (store.issue_attempt)(requested_at)
          (store.same_contract)(contract, expected) &&
          (claim is RetainedAttempt(_) || (store.same_wire)(contract, issued))
        } catch {
          DeliveryInvalidAttempt => raise DeliveryInvalidAttempt
          cause => raise DeliveryAttemptReissueFailed(cause)
        }
    }
  })
  match selection {
    FreshStart => BeginSelectedDelivery(selected)
    ExistingStart => ConfirmSelectedDelivery(selected)
    ConflictingStart => raise DeliveryInvalidAttempt
  }
}

///|
async fn[Contract] confirm_existing_delivery(
  io : ResultDeliveryPublicationIO[Contract],
  store : ResultDeliveryStoreIO[Contract],
  attempt : Contract,
) -> ResultDeliveryCompletion[Contract] {
  guard (store.latest)(attempt) is Some((record, original)) else {
    raise DeliveryUnresolvedAttempt
  }
  match prepare_existing_delivery_attempt(Some(original)) {
    DeliveryConfirmSucceededRecord => ()
    DeliveryRejectUnresolvedAttempt => raise DeliveryUnresolvedAttempt
    DeliveryRejectTerminalAttempt => raise DeliveryTerminalAttempt
    ExistingDeliveryAttemptInvalid => raise DeliveryInvalidAttempt
  }
  guard project_delivery_record(original) is Ok(facts) &&
    facts.result_delivery_receipt_cid is Some(receipt_cid) &&
    facts.delivered_sha256 is Some(sha256) else {
    raise DeliveryInvalidAttempt
  }
  (store.confirm)(record) catch {
    error =>
      raise (store.retain_failure)(
        DeliveryUnconfirmed,
        error,
        [record],
        error,
        store.append,
      )
  }
  (io.check_cancellation)()
  let receipt = (store.read_receipt)(receipt_cid)
  {
    attempt,
    record,
    receipt,
    origin: ConfirmedDelivery,
    confirmed: facts.confirmed_byte_count,
    sha256,
  }
}

///|
pub(all) enum ResultDeliveryTerminal[Confirmed, Issue] {
  FinishDeliverySink(Confirmed)
  RecordDeliveryReceipt(Confirmed)
  RecordInterruptedDelivery(Issue)
}

///|
pub fn[Confirmed, Issue] observe_result_delivery_transfer(
  transferred : Result[Confirmed, Issue],
) -> ResultDeliveryTerminal[Confirmed, Issue] {
  match transferred {
    Ok(confirmed) => FinishDeliverySink(confirmed)
    Err(issue) => RecordInterruptedDelivery(issue)
  }
}

///|
/// Only a confirmed physical finish advances to a receipt.
pub fn[Confirmed, Issue] observe_result_delivery_sink_finish(
  confirmed : Confirmed,
  finished : Result[Unit, Issue],
) -> ResultDeliveryTerminal[Confirmed, Issue] {
  match finished {
    Ok(_) => RecordDeliveryReceipt(confirmed)
    Err(issue) => RecordInterruptedDelivery(issue)
  }
}

///|
/// Drive the same terminal continuation for a synchronous poll or an async
/// sink. A failed receipt write leaves the selected action with its caller.
pub fn[Confirmed, Issue, Action] ResultDeliveryTerminal::drive_result_delivery_terminal(
  self : ResultDeliveryTerminal[Confirmed, Issue],
  finish : (Confirmed) -> Action,
  receipt : (Confirmed) -> Action,
  interrupted : (Issue) -> Action,
) -> Action {
  match self {
    FinishDeliverySink(confirmed) => finish(confirmed)
    RecordDeliveryReceipt(confirmed) => receipt(confirmed)
    RecordInterruptedDelivery(issue) => interrupted(issue)
  }
}

///|
pub(all) enum ResultDeliveryEntry[Original, Receipt] {
  ContinueResultDelivery(Original)
  ReturnResultDelivery(Receipt)
}

///|
/// A retained receipt can return at selection or atomic START. Only a started
/// delivery can transfer material or write a terminal. Failure to prepare a
/// receipt is an interruption. Failure to write that receipt belongs to the
/// same terminal attempt.
pub async fn[Selected, Started, Prepared, Receipt, Issue] drive_result_delivery_publication(
  select_original : async () -> Result[
    ResultDeliveryEntry[Selected, Receipt],
    Issue,
  ],
  start_original : async (Selected) -> Result[
    ResultDeliveryEntry[Started, Receipt],
    Issue,
  ],
  transfer : async (Started) -> Result[Int64, Issue],
  finish : async (Started, Int64) -> Result[Unit, Issue],
  prepare_receipt : async (Started, Int64) -> Result[Prepared, Issue],
  record_failure : async (Started, Issue) -> Issue,
  record_receipt : async (Started, Prepared, Int64) -> Result[Receipt, Issue],
) -> Result[Receipt, Issue] {
  let selected = match select_original() {
    Ok(ContinueResultDelivery(original)) => original
    Ok(ReturnResultDelivery(receipt)) => return Ok(receipt)
    Err(issue) => return Err(issue)
  }
  let started = match start_original(selected) {
    Ok(ContinueResultDelivery(original)) => original
    Ok(ReturnResultDelivery(receipt)) => return Ok(receipt)
    Err(issue) => return Err(issue)
  }
  let confirmed = match transfer(started) {
    Ok(confirmed) => confirmed
    Err(issue) => return Err(record_failure(started, issue))
  }
  if finish(started, confirmed) is Err(issue) {
    return Err(record_failure(started, issue))
  }
  match prepare_receipt(started, confirmed) {
    Ok(receipt) => record_receipt(started, receipt, confirmed)
    Err(issue) => Err(record_failure(started, issue))
  }
}

///|
// The driver consumes the refusal as a terminal fact.
#warnings("-result_error_return")
async fn[T] observe_result_delivery_effect(
  effect : async () -> T,
) -> Result[T, Error] {
  Ok(effect()) catch {
    cause => Err(cause)
  }
}

///|
/// Keep the original Start and terminal writes ordered around one physical
/// stream, and never reopen an existing attempt to write bytes.
pub async fn[Contract] drive_configured_result_delivery(
  io : ResultDeliveryPublicationIO[Contract],
  store : ResultDeliveryStoreIO[Contract],
) -> ResultDeliveryCompletion[Contract] {
  let mut confirmed = 0L
  let completion = drive_result_delivery_publication(
    () => {
      observe_result_delivery_effect(() => {
        if !(io.resolve)() {
          raise DeliveryAuthorizationDenied
        }
        if !(io.authorize_attempt)((io.clock)()) {
          raise DeliveryAuthorizationDenied
        }
        (io.check_cancellation)()
        let requested_at = (io.clock)()
        if !(io.grant_valid_at)(requested_at) {
          raise DeliveryGrantExpired
        }
        let issued = (store.issue_attempt)(requested_at)
        let streaming = (store.issue_streaming)(issued, requested_at)
        ContinueResultDelivery((issued, streaming))
      })
    },
    selected => {
      observe_result_delivery_effect(() => {
        let (issued, streaming) = selected
        let claim = (store.claim)(issued, streaming)
        match select_delivery_attempt(store, issued, claim) {
          ConfirmSelectedDelivery(attempt) =>
            ReturnResultDelivery(confirm_existing_delivery(io, store, attempt))
          BeginSelectedDelivery(attempt) =>
            ContinueResultDelivery((attempt, streaming))
        }
      })
    },
    delivery => {
      let (attempt, _) = delivery
      observe_result_delivery_effect(() => {
        (io.transfer)(attempt, bytes => {
          (io.check_cancellation)()
          let size = bytes.length()
          if size == 0 {
            return
          }
          let next = confirmed + size.to_int64()
          if !valid_publication_wire_count(next) ||
            !(io.grant_allows_bytes)(next) {
            raise DeliveryByteLimit
          }
          // The sink owns its copy. Keep the original for the receipt.
          (io.write)(bytes.to_fixedarray().unsafe_reinterpret_as_bytes(), size)
          confirmed = next
          (io.hash)(bytes)
        })
        confirmed
      })
    },
    (_, _) => {
      observe_result_delivery_effect(() => {
        (io.check_cancellation)()
        (io.finish)()
      })
    },
    (delivery, bytes) => {
      let (attempt, streaming) = delivery
      observe_result_delivery_effect(() => {
        let committed = (io.clock)()
        let digest = (io.digest)()
        (io.check_cancellation)()
        if !valid_digest(digest) {
          raise DeliveryInvalidDigest
        }
        let (receipt, record) = (store.issue_success)(
          attempt, streaming, digest, committed, bytes,
        )
        let append : async (Contract) -> Unit = original => {
          (store.append_completion)(attempt, receipt, original)
        }
        (receipt, record, digest, append)
      })
    },
    (delivery, cause) => {
      let (attempt, streaming) = delivery
      let action = prepare_delivery_failure_terminal(
        (io.cancellation_observed)(),
      )
      let terminal = (store.issue_failure)(
        attempt,
        streaming,
        action,
        confirmed,
        (io.clock)(),
      )
      try {
        (store.append)(terminal)
        cause
      } catch {
        error =>
          (store.retain_failure)(
            DeliveryInterrupted,
            cause,
            [terminal],
            error,
            store.append,
          )
      }
    },
    (delivery, ready, confirmed) => {
      let (attempt, _) = delivery
      let (receipt, record, digest, append) = ready
      append(record) catch {
        error =>
          return Err(
            (store.retain_failure)(
              DeliveryUnconfirmed,
              error,
              [record],
              error,
              append,
            ),
          )
      }
      Ok({
        attempt,
        record,
        receipt,
        origin: FirstDelivery,
        confirmed,
        sha256: digest,
      })
    },
  )
  match completion {
    Ok(value) => value
    Err(issue) => raise issue
  }
}
