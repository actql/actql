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
/// A fresh slot still needs its original atomic write.
pub(all) enum DeliveryStartObservation[Original] {
  ReadStart(Original?)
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
    ReadStart(Some(_)) => ConflictingStart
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
