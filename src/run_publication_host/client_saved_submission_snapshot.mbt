///|
/// Read-only original journal observation. Issuance is not a COMMIT ACK,
/// current authority, a new acceptance, dispatch or permission to resend.
/// Its caller retains the original same-Store snapshot and input/workspace
/// loans until observation transfer and cleanup finish.
pub struct ClientSavedSubmissionSnapshot {
  record : ClientSubmittedJournalEncoding
  submission : ClientJournalPhysicalRow
  run : ClientJournalPhysicalRow?
  inspection : ClientRunJournalInspection?
  physical_start_unclaimed : Bool
  effect_start_without_checkpoint : Bool
  state_original : ClientRetainedRunStateOriginal?
  task_materials : String?
  physically_unstarted : Bool
}

///|
/// Exact logical codec wire selected from immutable bounded chunk rows in
/// this same original read. Historical absence never synthesizes material.
pub fn client_saved_submission_task_materials_original(
  value : ClientSavedSubmissionSnapshot,
) -> String? {
  value.task_materials
}

///|
/// Inspect the Model contract fields in the same Run's admitted material.
/// This makes a recovery candidate eligible for inspection without issuing
/// authority, rebuilding the Program or proving that a call was sent.
pub fn ClientSavedSubmissionSnapshot::has_model_original(
  self : ClientSavedSubmissionSnapshot,
  before_body : (String, Int32, Int32, Int32) -> Bool,
) -> Result[Bool, ClientValuesRunMaterialsIssue] {
  guard self.task_materials is Some(wire) else { return Ok(false) }
  read_client_run_materials_envelope(wire, Some(before_body))
  .bind(materials => read_client_run_materials_infer_originals(materials.object))
  .map(originals => originals.0 is Some(_) || originals.1 is Some(_))
}

///|
pub fn client_saved_submission_record(
  value : ClientSavedSubmissionSnapshot,
) -> ClientSubmittedJournalEncoding {
  value.record
}

///|
pub fn client_saved_submission_revision(
  value : ClientSavedSubmissionSnapshot,
) -> Int64 {
  value.submission.revision
}

///|
/// Original physical row, not a re-encoding of decoded or candidate fields.
pub fn client_saved_submission_row(
  value : ClientSavedSubmissionSnapshot,
) -> ClientJournalPhysicalRow {
  value.submission
}

///|
/// Actual retained Run bytes, never the earlier candidate-byte projection.
pub fn client_saved_submission_run_row(
  value : ClientSavedSubmissionSnapshot,
) -> ClientJournalPhysicalRow? {
  value.run
}

///|
/// Immutable scoped Run identity from the already inspected Submission/Run
/// pair. The caller retains its original current Read and cancellation checks.
pub fn client_saved_submission_run_identity(
  value : ClientSavedSubmissionSnapshot,
) -> (ClientRequestIdentity, @publication.PublicationContract)? {
  guard value.run is Some(row) &&
    value.inspection is Some(original) &&
    value.record.run_admission is Some(admission) &&
    validate_client_submitted_retained_run(
      value.record.reference,
      admission,
      original.request,
      original.definition,
      row.revision,
    )
    is Ok(_) else {
    return None
  }
  Some((original.request, original.definition))
}

///|
/// The authenticated metadata from this snapshot, with its Model failure
/// locator still opaque. Only the current Read can resolve an exact proof.
pub fn client_saved_submission_retained_state_original(
  value : ClientSavedSubmissionSnapshot,
) -> ClientRetainedRunStateOriginal? {
  value.state_original
}

///|
/// The accepted cancellation observed in this admitted Submission/Run pair.
/// This observation does not confirm stop, cleanup or a terminal Run state.
pub fn ClientSavedSubmissionSnapshot::cancellation_requested(
  self : ClientSavedSubmissionSnapshot,
) -> Bool {
  self.inspection is Some(original) && original.cancellation_head is Some(_)
}

///|
/// Confirm the cancellation head attached to the Run validated in this
/// snapshot. Callers retaining an earlier snapshot first reobserve the exact
/// current Run bytes and generation in the same reader. False means this
/// snapshot contains no inspected Run, so a caller requiring the complete
/// custody audit still has to perform it.
pub fn[E] confirm_client_saved_submission_cancellation(
  value : ClientSavedSubmissionSnapshot,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  guard value.run is Some(row) && value.inspection is Some(original) else {
    return Ok(false)
  }
  guard original.cancellation_head is Some(head) else { return Ok(true) }
  guard @publication.run_definition_namespace(original.definition)
    is Some(namespace_id) else {
    return Err(custody_lost)
  }
  confirm_client_cancellation_head_original(
    head,
    namespace_id,
    original.request,
    original.definition,
    row.revision,
    () => Ok(value.record),
    read,
    custody_lost,
  ).map(_ => true)
}

///|
/// Confirm the immutable reference locator for the Run that was admitted in
/// this same snapshot. The locator is subordinate to the checked Run.
pub fn[E] confirm_client_saved_submission_locator(
  value : ClientSavedSubmissionSnapshot,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  guard value.inspection is Some(original) &&
    client_saved_run_reference_locator(
      value.record.reference,
      original.request,
      original.definition,
    )
    is Ok((key, body)) else {
    return Err(custody_lost)
  }
  match read("client_run_reference_index", key) {
    Ok(Some(row)) if row.key == key && row.revision == 0L && row.body == body =>
      Ok(())
    Err(issue) => Err(issue)
    _ => Err(custody_lost)
  }
}

///|
/// Reobserve only this original snapshot's immutable admitted DATA. This does
/// not run a different validator or claim its success. The caller must retain
/// the same completed issuer/purpose and independently check current scope,
/// cancellation and all publication/File fences. The selected slot reader
/// supplies the caller's custody refusal and uses the same physical snapshot.
/// Only the general point reader can return None for an unmatched original.
/// An optional material proof belongs to the caller's same physical reader
/// after it has already checked this exact snapshot's full material inventory.
pub fn[E] reobserve_client_saved_submission_original(
  original : ClientSavedSubmissionSnapshot,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read_task_slots~ : (
    (String, Int32) -> Result[ClientJournalPhysicalRow?, E],
    E,
  )? = None,
  prove_task_material~ : (() -> Result[Bool, E])? = None,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  let no_exact_original = () => {
    match read_task_slots {
      Some((_, custody_lost)) => Err(custody_lost)
      None => Ok(None)
    }
  }
  guard original.record.run_admission is Some(_) &&
    original.run is Some(run) &&
    original.inspection is Some(inspection) else {
    return no_exact_original()
  }
  let submission = match
    read("client_submitted_intents", original.submission.key) {
    Err(issue) => return Err(issue)
    Ok(Some(row)) => row
    Ok(None) => return no_exact_original()
  }
  if submission.key != original.submission.key ||
    submission.revision != original.submission.revision ||
    submission.body != original.submission.body {
    return no_exact_original()
  }
  match read("client_runs", run.key) {
    Err(issue) => Err(issue)
    Ok(Some(row)) if row.key == run.key &&
      row.revision == run.revision &&
      row.body == run.body =>
      match original.task_materials {
        None => Ok(Some(original))
        Some(wire) => {
          // Snapshot construction checked this wire under this inspection CID.
          // Reuse it only after the complete fresh exact material observation.
          guard inspection.task_materials_cid is Some(cid) else {
            return no_exact_original()
          }
          if prove_task_material is Some(prove) {
            match prove() {
              Ok(true) => return Ok(Some(original))
              Ok(false) => ()
              Err(issue) => return Err(issue)
            }
          }
          // A selected physical reader receives only the already matched Run
          // key and the next ordinal. A physical refusal never selects a point
          // read. The physical reader and its close stay with the caller.
          let read_slot = match read_task_slots {
            Some((take, _)) => (index, _) => take(run.key, index)
            None => (_, key) => read("client_task_run_materials", key)
          }
          match
            read_saved_task_material_original(
              run.key,
              cid,
              original.task_materials,
              (index, key) => {
                read_slot(index, key).map_err(issue => Some(issue))
              },
              None,
            ) {
            Ok(actual) if actual == wire => Ok(Some(original))
            Ok(_) | Err(None) => no_exact_original()
            Err(Some(issue)) => Err(issue)
          }
        }
      }
    _ => no_exact_original()
  }
}

///|
fn[Plan, E] read_client_saved_submission_row_with_task_original(
  row : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow, ClientSubmittedIntent) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  expected_reference~ : ClientSubmissionReferenceRecord? = None,
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_run~ : (() -> Result[Unit, E])? = None,
  require_original~ : ((ClientSubmittedJournalEncoding) -> Result[Unit, E])? = None,
  unreadable_run_admission~ : Ref[Bool]? = None,
) -> Result[ClientSavedSubmissionSnapshot, E] {
  let record = match
    decode_client_submitted_journal_row_with_admission_observation(
      row.body,
      before_construction,
      unreadable_run_admission,
    ) {
    Ok(value) => value
    Err(_) => return Err(custody_lost)
  }
  read_decoded_client_saved_submission_row(
    row,
    record,
    read,
    validate_run,
    custody_lost,
    task_original,
    before_construction~,
    expected_reference~,
    require_original~,
    before_run~,
    read_task_slots~,
    fund_task_read~,
  )
}

///|
// Only the canonical constructors in this module supply this local value.
// No decoded record is accepted from a physical or public caller.
fn[Plan, E] read_decoded_client_saved_submission_row(
  row : ClientJournalPhysicalRow,
  record : ClientSubmittedJournalEncoding,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow, ClientSubmittedIntent) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  expected_reference~ : ClientSubmissionReferenceRecord? = None,
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  internally_accepted~ : (ClientJournalPhysicalRow, ClientRunJournalInspection)? = None,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  require_original~ : ((ClientSubmittedJournalEncoding) -> Result[Unit, E])? = None,
  before_run~ : (() -> Result[Unit, E])? = None,
) -> Result[ClientSavedSubmissionSnapshot, E] {
  if row.revision < 0L ||
    row.key != client_submission_reference_record_request_id(record.reference) {
    return Err(custody_lost)
  }
  if expected_reference is Some(reference) &&
    client_submission_reference_record_wire(record.reference) !=
    client_submission_reference_record_wire(reference) {
    return Err(custody_lost)
  }
  if require_original is Some(require) {
    match require(record) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let (run, inspection) = match record.run_admission {
    None =>
      match internally_accepted {
        Some((retained, selected)) => (Some(retained), Some(selected))
        None => (None, None)
      }
    Some(admission) => {
      if before_run is Some(admit) {
        match admit() {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      let key = client_request_scope_cid(admission.0)
      let retained = match read("client_runs", key) {
        Ok(Some(value)) if value.key == key && value.revision >= 0L => value
        Err(issue) => return Err(issue)
        _ => return Err(custody_lost)
      }
      // The same original nested Run/Policy/Checkpoint/Effect validator is
      // mandatory. Outer JSON fields alone cannot validate retained custody.
      let run = match validate_run(retained, record.intent) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        validate_client_submitted_retained_run(
          record.reference,
          admission,
          run.request,
          run.definition,
          retained.revision,
        ) {
        Ok(_) => (Some(retained), Some(run))
        Err(_) => return Err(custody_lost)
      }
    }
  }
  let state_original = match
    inspect_client_saved_submission_state_original(
      record,
      inspection.map(value => value.definition),
      custody_lost,
      before_construction,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let task_materials = match (run, inspection) {
    (Some(row), Some(original)) =>
      match original.task_materials_cid {
        None => None
        Some(cid) => {
          let read_slot = match read_task_slots {
            Some(take) => (ordinal, _) => take(row.key, ordinal)
            None => (_, key) => read("client_task_run_materials", key)
          }
          match
            read_task_material_original_slots(
              row.key,
              cid,
              read_slot,
              custody_lost,
              task_original,
              fund_workspace=fund_task_read,
            ) {
            Ok((wire, _)) => Some(wire)
            Err(issue) => return Err(issue)
          }
        }
      }
    _ => None
  }
  Ok({
    record,
    submission: row,
    run,
    inspection,
    physical_start_unclaimed: false,
    effect_start_without_checkpoint: false,
    state_original,
    task_materials,
    physically_unstarted: false,
  })
}

///|
/// Validate one scanned row within its SAME original read call. Its canonical
/// decode remains local across the fresh point read; exact key/revision/whole
/// bytes permit reuse, never a normalized replacement or earlier transaction.
/// All Run/task/snapshot validation remains in the original reader below.
/// Complete inventories, current and transaction fences stay with the caller.
/// The caller retains original construction backing through this same call
/// and its existing snapshot consumption; this creates no new retained owner.
pub fn[Plan, E] read_client_scanned_submission_with_task_original(
  scanned : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientSavedSubmissionSnapshot, E] {
  // Keep malformed canonical input before physical IO, as in the original
  // scan/decode/reference-reader composition. Carry only this canonical local
  // result; do not infer backing or object liveness from compiler optimizations.
  let record = match
    decode_client_submitted_journal_row(scanned.body, before_construction~) {
    Ok(value) => value
    Err(_) => return Err(custody_lost)
  }
  let reference = record.reference
  let key = client_submission_reference_record_request_id(reference)
  let actual = match read("client_submitted_intents", key) {
    Ok(Some(row)) if row.key == key => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  let same = actual.key == scanned.key &&
    actual.revision == scanned.revision &&
    actual.body == scanned.body
  let observed = if same {
    read_decoded_client_saved_submission_row(
      actual,
      record,
      read,
      (row, _) => validate_run(row),
      custody_lost,
      task_original,
      expected_reference=Some(reference),
      before_construction~,
    )
  } else {
    // A miss retains the original validator and its failure/callback order.
    // No changed body or revision borrows the earlier pure result.
    read_client_saved_submission_row_with_task_original(
      actual,
      read,
      (row, _) => validate_run(row),
      custody_lost,
      task_original,
      expected_reference=Some(reference),
      before_construction~,
    )
  }
  let snapshot = match observed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !same {
    return Err(custody_lost)
  }
  Ok(snapshot)
}

///|
/// The original retained-submission reader. The physical Host authenticates
/// the exact epoch and current scope before and inside its original transaction.
/// Confirmed missing history remains None; it cannot authorize a new operation.
/// Complete inventory checks remain a separate, explicit caller obligation.
pub fn[E] read_client_saved_submission(
  reference : ClientSubmissionReferenceRecord,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_run~ : (() -> Result[Unit, E])? = None,
  unreadable_admission_is_unresolved~ : Bool = false,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  let original : ClientTaskMaterialsOriginal[Unit]? = None
  read_client_saved_submission_at(
    client_submission_reference_record_request_id(reference),
    read,
    (row, _) => validate_run(row),
    custody_lost,
    original,
    expected_reference=Some(reference),
    before_construction~,
    before_run~,
    read_task_slots~,
    unreadable_admission_is_unresolved~,
  )
}

///|
/// Same saved-row read with an already retained pure material original. All
/// nested Run/binding/construction callbacks and physical reads still execute.
pub fn[Plan, E] read_client_saved_submission_with_task_original(
  reference : ClientSubmissionReferenceRecord,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_run~ : (() -> Result[Unit, E])? = None,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  read_client_saved_submission_at(
    client_submission_reference_record_request_id(reference),
    read,
    (row, _) => validate_run(row),
    custody_lost,
    task_original,
    expected_reference=Some(reference),
    before_construction~,
    before_run~,
    fund_task_read~,
    read_task_slots~,
  )
}

///|
/// Read the intent selected by an authenticated name. Require its exact
/// original and epoch before opening any linked Run.
pub fn[E] read_named_client_saved_submission(
  key : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  require_original : (ClientSubmittedJournalEncoding) -> Result[Unit, E],
  custody_lost : E,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  let task_original : ClientTaskMaterialsOriginal[Unit]? = None
  read_client_saved_submission_at(
    key,
    read,
    (row, _) => validate_run(row),
    custody_lost,
    task_original,
    require_original=Some(require_original),
    before_construction~,
  )
}

///|
fn[Plan, E] read_client_saved_submission_at(
  key : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow, ClientSubmittedIntent) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  expected_reference~ : ClientSubmissionReferenceRecord? = None,
  require_original~ : ((ClientSubmittedJournalEncoding) -> Result[Unit, E])? = None,
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_run~ : (() -> Result[Unit, E])? = None,
  unreadable_admission_is_unresolved~ : Bool = false,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  let row = match read("client_submitted_intents", key) {
    Ok(Some(value)) if value.key == key => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  // A reference-only lookup can report an unusable admission as unresolved.
  // Resource and physical Read failures remain distinct.
  let unreadable_run_admission = if unreadable_admission_is_unresolved {
    Some(Ref(false))
  } else {
    None
  }
  match
    read_client_saved_submission_row_with_task_original(
      row,
      read,
      validate_run,
      custody_lost,
      task_original,
      expected_reference~,
      require_original~,
      before_construction~,
      before_run~,
      read_task_slots~,
      fund_task_read~,
      unreadable_run_admission~,
    ) {
    Ok(snapshot) => Ok(Some(snapshot))
    Err(_) if unreadable_run_admission is Some(observed) && observed.val =>
      Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
/// Join full original Run/Submission inventories and the exact saved row using
/// one trusted same-transaction physical port. All required namespaces remain
/// selected; a partial scan, count, validator Unit or candidate cannot replace
/// these observations. No write, preparation, dispatch or automatic retry runs.
pub fn[E] inspect_client_saved_submission(
  reference : ClientSubmissionReferenceRecord,
  max_records : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  confirm_cancellation : () -> Result[Unit, E],
  custody_lost : E,
  task_material_count~ : ((Int32) -> Result[Bool?, E])? = None,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  let original : ClientTaskMaterialsOriginal[Unit]? = None
  inspect_client_saved_submission_with_task_original(
    reference,
    max_records,
    scan,
    read,
    validate_run,
    confirm_cancellation,
    custody_lost,
    original,
    task_material_count~,
  )
}

///|
/// The same complete read with a nominal Task material original already held
/// by the caller. Every physical row, chunk and cancellation check still runs.
/// The Task-only caller funds both the full index and each chunk restore.
pub fn[Plan, E] inspect_client_saved_submission_with_task_original(
  reference : ClientSubmissionReferenceRecord,
  max_records : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  confirm_cancellation : () -> Result[Unit, E],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  task_funding~ : ((Int64) -> Result[Unit, E], (Int64) -> Result[Unit, E])? = None,
  task_material_count~ : ((Int32) -> Result[Bool?, E])? = None,
) -> Result[ClientSavedSubmissionSnapshot?, E] {
  let (fund_indexes, fund_task_read) = match task_funding {
    Some((indexes, task)) => (Some(indexes), Some(task))
    None => (None, None)
  }
  match
    inspect_client_run_journal_inventory_with_index_funding(
      max_records,
      scan,
      read,
      validate_run,
      confirm_cancellation,
      custody_lost,
      task_original,
      fund_indexes,
      fund_task_read,
      task_material_count~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    inspect_client_submitted_journal_inventory(
      max_records,
      scan,
      read,
      row => {
        read_client_saved_submission_row_with_task_original(
          row,
          read,
          (row, _) => validate_run(row),
          custody_lost,
          task_original,
          fund_task_read~,
        ).map(snapshot => snapshot.record)
      },
      custody_lost,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  read_client_saved_submission_with_task_original(
    reference,
    read,
    validate_run,
    custody_lost,
    task_original,
    fund_task_read~,
  )
}

///|
fn[E] inspect_client_saved_submission_state_original(
  record : ClientSubmittedJournalEncoding,
  definition : @publication.PublicationContract?,
  custody_lost : E,
  before_construction : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
) -> Result[ClientRetainedRunStateOriginal?, E] {
  guard record.run_state_original is Some(wire) else { return Ok(None) }
  guard definition is Some(contract) else { return Err(custody_lost) }
  match record.run_state_observation {
    None =>
      validate_client_historical_run_state_original(contract, wire)
      .map(_ => None)
      .map_err(_ => custody_lost)
    Some((revision, Some(key))) =>
      admit_client_retained_run_state_original(
        contract,
        wire,
        revision,
        key,
        before_construction~,
      )
      .map(value => Some(value))
      .map_err(_ => custody_lost)
    Some((_, None)) => Err(custody_lost)
  }
}
