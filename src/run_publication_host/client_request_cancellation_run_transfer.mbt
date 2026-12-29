///|
pub const CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE : String = "client_run_cancellation_transfers"

///|
const CLIENT_REQUEST_CANCELLATION_TRANSFER_VERSION : String = "actql-local-request-cancellation-transfer/0.1"

///|
// Version, two CIDs, one raw SHA-256, four separators, and a bounded revision.
const CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES : Int32 = 265

///|
/// Bounded original data to install in the same Write as the exact Run CAS.
/// Both receipt keys are derived from originals outside the public cancelId
/// domain. The Host still owns Write currentness and the physical outcome.
pub struct ClientRequestCancellationRunTransfer {
  before : ClientJournalPhysicalRow
  request_receipt : Bytes
  run : ClientJournalPhysicalMutation
  receipt : ClientJournalPhysicalMutation
  retire : ClientJournalPhysicalExactRow?
  closed_waiting_checkpoint : Bool
  pending_effect : (String, String, String, String)?
}

///|
/// The exact admitted Run and locator of an authenticated cancellation target.
/// A Run can be admitted internally before its public Submission is Ready.
struct ClientRequestCancellationRun {
  record : ClientRunJournalEncoding
}

///|
pub fn client_request_cancellation_run_publication_originals(
  selected : ClientRequestCancellationRun,
) -> (ClientRequestIdentity, @publication.PublicationContract, String?) {
  let run = selected.record
  (run.request, run.definition, run.publication_binding)
}

///|
pub(all) enum ClientRequestCancellationTransferIssue[E] {
  Observation(E)
  Unauthorized
  CustodyLost
  Encoding(ClientJournalEncodingIssue)
}

///|
fn client_request_cancellation_transfer_body(
  key : String,
  request_receipt : Bytes,
  definition_cid : String,
  revision : Int64,
) -> Bytes {
  @utf8.encode(
    CLIENT_REQUEST_CANCELLATION_TRANSFER_VERSION +
    "\n" +
    key +
    "\n" +
    @sha.hex(request_receipt) +
    "\n" +
    definition_cid +
    "\n" +
    revision.to_string(),
  )
}

///|
/// Select only the original Run whose persisted reference locator bears the
/// same accepted Submission. The current Publisher observation must use the
/// Run's original physical binding, under the Host's existing current fence.
pub fn[E] prepare_client_request_cancellation_run_transfer(
  target : ClientRequestCancellationTarget,
  before : ClientJournalPhysicalRow,
  observe_terminal : (ClientRequestCancellationRun) -> Result[Bool, E],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  current : () -> Bool,
  policy : ClientLocalNodeValuesInstalledPolicy,
  fund_nested : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_tasks : (Int64) -> Result[Unit, E],
  at : String,
  model_stop_confirmed : (String) -> Bool,
) -> Result[
  (ClientRunCancellationAction, ClientRequestCancellationRunTransfer?),
  ClientRequestCancellationTransferIssue[E],
] {
  if !current() {
    return Err(Unauthorized)
  }
  guard before.key == target.key else { return Err(CustodyLost) }
  let scope = client_submission_epoch_token_authority_scope_cid(
    client_submission_reference_record_epoch(target.record.reference),
  )
  let selected = match
    read_client_local_node_retained_submission(
      target.namespace_id,
      scope,
      target.record,
      target.submission,
      before,
      policy,
      (table, key, extent) => {
        read(table, key, extent).map_err(issue => {
          ClientRequestCancellationTransferIssue::Observation(issue)
        })
      },
      fund_run,
      (bytes, nodes, depth) => {
        fund_nested(bytes, nodes, depth).map_err(issue => {
          ClientRequestCancellationTransferIssue::Observation(issue)
        })
      },
      bytes => {
        fund_tasks(bytes).map_err(issue => {
          ClientRequestCancellationTransferIssue::Observation(issue)
        })
      },
      ClientRequestCancellationTransferIssue::CustodyLost,
    ) {
    Ok(selected) => selected
    Err(issue) => return Err(issue)
  }
  let (original, _) = selected
  let run = original.original.run
  guard original.owner_required is (None | Some(SavedSourceOwnerRequired)) ||
    original.supports_cancellation() ||
    original.claimed_effect_without_checkpoint() else {
    return Err(CustodyLost)
  }
  if !current() {
    return Err(Unauthorized)
  }
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let terminal_observed = match observe_terminal({ record: run, }) {
    Ok(observed) => observed
    Err(issue) => return Err(Observation(issue))
  }
  if !current() {
    return Err(Unauthorized)
  }
  let was_unpublished_terminal = match original.snapshot.state_original {
    None => false
    Some(state) =>
      match state.resolve() {
        Ok(original) => original.is_unpublished_terminal()
        Err(_) => return Err(CustodyLost)
      }
  }
  match
    prepare_client_run_cancellation(
      run.definition,
      definition_cid,
      true,
      terminal_observed ||
      was_unpublished_terminal ||
      original.checkpoint_is_terminal(),
      run.cancellation_requested(),
    ) {
    Ok(AlreadyRequested) => Ok((AlreadyRequested, None))
    Ok(AlreadyTerminal) => Ok((AlreadyTerminal, None))
    Err(_) => Err(CustodyLost)
    Ok(AcceptCancellation) => {
      if before.revision >= 2147483647L {
        return Err(CustodyLost)
      }
      let observed_revision = before.revision + 1L
      match fund_encode(CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES, 1, 0) {
        Ok(_) => ()
        Err(issue) => return Err(Encoding(issue))
      }
      let receipt_body = client_request_cancellation_transfer_body(
        target.key,
        target.body,
        definition_cid,
        observed_revision,
      )
      if receipt_body.length() > CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES {
        return Err(Encoding(CapacityExceeded))
      }
      let record_key = @sha.hex(receipt_body)
      let cancellation_head = { record_key, observed_revision, }
      let paused = match
        client_cancel_paused_checkpoint(
          original,
          AcceptCancellation,
          () => "sha256:" + record_key,
          at,
          () => model_stop_confirmed(definition_cid),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Encoding(issue))
      }
      let run_body = match
        client_run_journal_row_body(
          {
            ..run,
            cancellation_head: Some(cancellation_head),
            checkpoint: paused.map_or(run.checkpoint, value => Some(value.0)),
            debug_park: None,
          },
          local_run_policy_originals=Some(original.run_policy_wire),
          run_observation_originals=Some(original.run_observation_wire),
          checkpoint_companion=original.checkpoint_companion,
          before_construction=Some(fund_encode),
        ) {
        Ok(body) if body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES => body
        Ok(_) => return Err(Encoding(CapacityExceeded))
        Err(issue) => return Err(Encoding(issue))
      }
      if !current() {
        return Err(Unauthorized)
      }
      Ok(
        (
          AcceptCancellation,
          Some({
            before,
            request_receipt: target.body,
            run: {
              target: { namespace_name: "client_runs", key: before.key, },
              expected_revision: Some(before.revision),
              body: run_body,
            },
            receipt: {
              target: {
                namespace_name: CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE,
                key: record_key,
              },
              expected_revision: None,
              body: receipt_body,
            },
            retire: paused.bind(value => value.1),
            closed_waiting_checkpoint: paused.map_or(false, value => value.2),
            pending_effect: client_cancellation_pending_effect_target(
              original,
              AcceptCancellation,
            ),
          }),
        ),
      )
    }
  }
}

///|
pub fn client_request_cancellation_run_transfer_rows(
  transfer : ClientRequestCancellationRunTransfer,
) -> (
  ClientJournalPhysicalRow,
  ClientJournalPhysicalMutation,
  ClientJournalPhysicalMutation,
) {
  (transfer.before, transfer.run, transfer.receipt)
}

///|
/// Confirm the same receipts, Run successor, and pending index removal.
/// If confirmation is incomplete the Host keeps the uncertain outcome.
pub fn[E] confirm_client_request_cancellation_run_transfer(
  target : ClientRequestCancellationTarget,
  transfer : ClientRequestCancellationRunTransfer,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  let expected_revision = transfer.before.revision + 1L
  guard transfer.before.key == target.key &&
    transfer.run.target.key == target.key &&
    transfer.request_receipt == target.body else {
    return Err(custody_lost)
  }
  let exact = [
    (CLIENT_REQUEST_CANCELLATION_NAMESPACE, target.key, 0L, target.body),
    (
      transfer.receipt.target.namespace_name,
      transfer.receipt.target.key,
      0L,
      transfer.receipt.body,
    ),
    (
      transfer.run.target.namespace_name,
      target.key,
      expected_revision,
      transfer.run.body,
    ),
  ]
  for (table, key, revision, body) in exact {
    match read(table, key, body.length().to_int64()) {
      Ok(Some(row)) if row.key == key &&
        row.revision == revision &&
        row.body == body => ()
      Err(issue) => return Err(issue)
      _ => return Err(custody_lost)
    }
  }
  if transfer.retire is Some(original) {
    match read(original.namespace_name, original.row.key, 0L) {
      Ok(None) => ()
      Ok(Some(_)) => return Err(custody_lost)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
fn[E] confirm_client_request_cancellation_transfer_head(
  head : ClientAcceptedCancellationHead,
  namespace_id : String,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  revision : Int64,
  submitted : ClientSubmittedJournalEncoding,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  guard head.observed_revision <= revision &&
    client_submission_reference_matches_request(submitted.reference, request) else {
    return Err(custody_lost)
  }
  let attempt = match
    read_client_submission_preparing_attempt_original(
      Some(namespace_id),
      submitted.reference,
      submitted.intent,
      (table, key, _) => read(table, key),
      custody_lost,
    ) {
    Ok(Some((_, row))) => row
    Ok(None) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let request_key = client_request_scope_cid(request)
  let request_receipt = client_request_cancellation_body(
    submitted.reference,
    submitted.intent,
    attempt.body,
  )
  let expected_body = client_request_cancellation_transfer_body(
    request_key,
    request_receipt,
    @publication.publication_contract_identity(definition),
    head.observed_revision,
  )
  if @sha.hex(expected_body) != head.record_key {
    return Err(custody_lost)
  }
  for
    (namespace_name, key, body) in [
      (
        CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE,
        head.record_key,
        expected_body,
      ),
      (CLIENT_REQUEST_CANCELLATION_NAMESPACE, request_key, request_receipt),
    ] {
    match read(namespace_name, key) {
      Ok(Some(row)) if row.key == key && row.revision == 0L && row.body == body =>
        ()
      Err(issue) => return Err(issue)
      _ => return Err(custody_lost)
    }
  }
  Ok(())
}

///|
/// Point/cursor bounds shared by Host cancellation inventory readers.
/// The underlying Submission and the two kinds of cancellation receipts
/// use the same existing physical namespaces on every Host.
pub fn client_request_cancellation_inventory_row_bound(
  namespace_name : String,
) -> Int64? {
  match namespace_name {
    CLIENT_REQUEST_CANCELLATION_NAMESPACE =>
      Some(CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64())
    CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE =>
      Some(CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES.to_int64())
    "client_submitted_intents" =>
      Some(CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64())
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE =>
      Some(CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64())
    _ => None
  }
}

///|
/// Each counted transfer points back to one exact current Run head. The
/// same borrowed transfer row is reused when verifying its immutable body.
fn[E] inspect_client_request_cancellation_run_inventory(
  max_records : Int32,
  max_transfers : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (
    ClientJournalPhysicalRow,
    (ClientRequestIdentity, @publication.PublicationContract)?,
  ) -> Result[ClientCancellationRunJournalInspection, E],
  custody_lost : E,
) -> Result[Int32, E] {
  let mut cursor = ""
  let mut requests = 0
  while true {
    let row = match scan(CLIENT_REQUEST_CANCELLATION_NAMESPACE, cursor) {
      Ok(None) => break
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    // The targeted Control read authenticates the original Request and
    // attempt. Inventory also rejects any misplaced Run receipt.
    if requests >= max_records ||
      row.key <= cursor ||
      row.revision != 0L ||
      !valid_client_request_cid(row.key) ||
      row.body.length() != CLIENT_REQUEST_CANCELLATION_BODY_BYTES {
      return Err(custody_lost)
    }
    cursor = row.key
    requests += 1
  }
  let mut cursor = ""
  let mut transfers = 0
  while true {
    let row = match scan(CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE, cursor) {
      Ok(None) => break
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    if transfers >= max_transfers ||
      row.key <= cursor ||
      row.revision != 0L ||
      !valid_sha256_hex_from(row.key, 0) ||
      row.body.length() == 0 ||
      row.body.length() > CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES {
      return Err(custody_lost)
    }
    cursor = row.key
    match
      confirm_client_request_cancellation_inventory_transfer(
        row, read, validate_run, custody_lost,
      ) {
      Ok(_) => transfers += 1
      Err(issue) => return Err(issue)
    }
  }
  Ok(transfers)
}

///|
fn[E] confirm_client_request_cancellation_inventory_transfer(
  row : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (
    ClientJournalPhysicalRow,
    (ClientRequestIdentity, @publication.PublicationContract)?,
  ) -> Result[ClientCancellationRunJournalInspection, E],
  custody_lost : E,
) -> Result[Unit, E] {
  let body = @utf8.decode(row.body) catch { _ => return Err(custody_lost) }
  let fields = body.split("\n").collect()
  guard fields is [version, request_key, _, _, _] &&
    version == CLIENT_REQUEST_CANCELLATION_TRANSFER_VERSION else {
    return Err(custody_lost)
  }
  let request_key = request_key.to_owned()
  guard valid_client_request_cid(request_key) else { return Err(custody_lost) }
  let run_row = match read("client_runs", request_key) {
    Ok(Some(value)) if value.key == request_key && value.revision >= 0L => value
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let run = match validate_run(run_row, None) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.cancellation_head is Some(head) &&
    head.record_key == row.key &&
    client_request_scope_cid(run.request) == request_key &&
    @publication.run_definition_namespace(run.definition) is Some(namespace_id) else {
    return Err(custody_lost)
  }
  let request_id = client_request_caller_id(run.request)
  let submitted = match read("client_submitted_intents", request_id) {
    Ok(Some(value)) if value.key == request_id &&
      value.revision >= 0L &&
      value.body.length() <= CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES => value
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  guard decode_client_submitted_journal_row(submitted.body) is Ok(original) &&
    original.preparation_problem is None else {
    return Err(custody_lost)
  }
  if original.run_admission is Some(admission) &&
    validate_client_submitted_retained_run(
      original.reference,
      admission,
      run.request,
      run.definition,
      run_row.revision,
    )
    is Err(_) {
    return Err(custody_lost)
  }
  confirm_client_request_cancellation_transfer_head(
    head,
    namespace_id,
    run.request,
    run.definition,
    run_row.revision,
    original,
    (table, key) => {
      if table == CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE && key == row.key {
        Ok(Some(row))
      } else {
        read(table, key)
      }
    },
    custody_lost,
  )
}
