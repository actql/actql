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
  NewAttempt(DeliveryAttemptOriginal[Contract], Contract?)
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
  claim : async (Contract, () -> Contract raise) -> DeliveryAttemptClaim[
    Contract,
  ]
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
  put_receipt : async (Contract) -> Unit
  append : async (Contract) -> Unit
  append_completion : (async (Contract, Contract, Contract) -> Unit)?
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
  BeginSelectedDelivery(Contract, Contract?)
  ConfirmSelectedDelivery(Contract)
}

///|
fn[Contract] select_delivery_attempt(
  store : ResultDeliveryStoreIO[Contract],
  issued : Contract,
  claim : DeliveryAttemptClaim[Contract],
) -> SelectedResultDeliveryStart[Contract] raise {
  let (original, observed, initial) = match claim {
    NewAttempt(original, initial) =>
      (original, ClaimedFirstStart(original), initial)
    RetainedAttempt(original) => (original, ReadStart(Some(original)), None)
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
    FreshStart => BeginSelectedDelivery(selected, initial)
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
async fn[Contract] open_delivery_stream(
  io : ResultDeliveryPublicationIO[Contract],
  store : ResultDeliveryStoreIO[Contract],
  attempt : Contract,
  initial : Contract?,
) -> Contract {
  if initial is Some(streaming) {
    return streaming
  }
  let streaming = (store.issue_streaming)(attempt, (io.clock)())
  (store.append)(streaming) catch {
    error => {
      let failed = (store.issue_failure)(
        attempt,
        streaming,
        DeliveryAppendFailed,
        0L,
        (io.clock)(),
      )
      raise (store.retain_failure)(
        DeliveryInterrupted,
        error,
        [streaming, failed],
        error,
        store.append,
      )
    }
  }
  streaming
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
/// Prepare one terminal after the transfer, then write it once. A failure
/// preparing the receipt is an interruption. An uncertain terminal write is
/// owned by that same attempt and must never become a second failure write.
pub async fn[Prepared, Receipt, Issue] complete_result_delivery_transfer(
  transfer : async () -> Result[Int64, Issue],
  finish : async (Int64) -> Result[Unit, Issue],
  prepare_receipt : async (Int64) -> Result[Prepared, Issue],
  record_failure : async (Issue) -> Issue,
  record_receipt : async (Prepared, Int64) -> Result[Receipt, Issue],
) -> Result[Receipt, Issue] {
  async fn complete(
    terminal : ResultDeliveryTerminal[Int64, Issue],
  ) -> Result[Receipt, Issue] {
    let next : async () -> Result[Receipt, Issue] = terminal.drive_result_delivery_terminal(
      confirmed => {
        () => {
          complete(
            observe_result_delivery_sink_finish(confirmed, finish(confirmed)),
          )
        }
      },
      confirmed => {
        () => {
          match prepare_receipt(confirmed) {
            Ok(receipt) => record_receipt(receipt, confirmed)
            Err(issue) => Err(record_failure(issue))
          }
        }
      },
      issue => () => Err(record_failure(issue)),
    )
    next()
  }
  complete(observe_result_delivery_transfer(transfer()))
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
pub async fn[Contract] drive_result_delivery_publication(
  io : ResultDeliveryPublicationIO[Contract],
  store : ResultDeliveryStoreIO[Contract],
) -> ResultDeliveryCompletion[Contract] {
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
  let claim = (store.claim)(issued, () => {
    (store.issue_streaming)(issued, requested_at)
  })
  let (attempt, initial) = match select_delivery_attempt(store, issued, claim) {
    ConfirmSelectedDelivery(attempt) =>
      return confirm_existing_delivery(io, store, attempt)
    BeginSelectedDelivery(attempt, initial) => (attempt, initial)
  }
  let streaming = open_delivery_stream(io, store, attempt, initial)
  let mut confirmed = 0L
  let completion = complete_result_delivery_transfer(
    () => {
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
    _ => {
      observe_result_delivery_effect(() => {
        (io.check_cancellation)()
        (io.finish)()
      })
    },
    bytes => {
      observe_result_delivery_effect(() => {
        (io.check_cancellation)()
        let committed = (io.clock)()
        let digest = (io.digest)()
        (io.check_cancellation)()
        if !valid_digest(digest) {
          raise DeliveryInvalidDigest
        }
        let (receipt, record) = (store.issue_success)(
          attempt, streaming, digest, committed, bytes,
        )
        let append : async (Contract) -> Unit = match store.append_completion {
          Some(completion) => original => completion(attempt, receipt, original)
          None => {
            (store.put_receipt)(receipt)
            store.append
          }
        }
        (receipt, record, digest, append)
      })
    },
    cause => {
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
    (ready, confirmed) => {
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
