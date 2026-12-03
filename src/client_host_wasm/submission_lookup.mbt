///|
/// Current installed Read purpose, independent of submission permission.
fn submission_lookup_current(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
) -> Result[Unit, Int32] {
  if value.closing || value.runtime_closing || record.output_closed {
    return Err(-5)
  }
  if record.borrow is Err(issue) {
    return Err(issue_code(issue))
  }
  if configuration.host_current is None {
    return Err(-32)
  }
  match run_configuration_current(value, configuration) {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  let tuple : @authorization.AccessTuple = {
    principal: configuration.tuple.principal,
    connection: configuration.tuple.connection,
    resource: "run",
    operation: if record.kind == 10 || record.kind == 11 {
      "cancel"
    } else {
      "read"
    },
  }
  if @authorization.evaluate_account(configuration.account, tuple)
    is @authorization.Allow(_) {
    Ok(())
  } else {
    Err(-32)
  }
}

///|
// A lexically scoped synchronous journal read. Only the closed physical
// Reader can lend its observation. Physical effects end that proof.
priv struct SavedJournalReadPhase {
  check : () -> Result[Unit, Int32]
  finish : (() -> Result[Unit, Int32])?
  closed_points : Bool
  publication_predecessor : InstalledJournalRead?
}

///|
fn open_saved_journal_read_phase(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  permission : () -> Result[Unit, Int32],
  eligible : Bool,
  grouped_points~ : Bool = false,
  lend_publication_predecessor~ : Bool = false,
  retained_result~ : Ref[StoredSavedResultRead?]? = None,
) -> Result[SavedJournalReadPhase, Int32] {
  match permission() {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  if !eligible {
    return Ok({
      check: permission,
      finish: None,
      closed_points: false,
      publication_predecessor: None,
    })
  }
  guard configuration.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) else {
    return Err(-32)
  }
  let (serial, publication_predecessor) = if grouped_points {
    physical_saved_journal_scope(current, lend_publication_predecessor)
  } else if current.installed_read is Some((reader, _, _)) {
    (reader, None)
  } else {
    (physical_journal_saved_reader(current.physical), None)
  }
  if serial == 0L {
    return Ok({
      check: permission,
      finish: None,
      closed_points: false,
      publication_predecessor: None,
    })
  }
  if serial < 0L {
    return Err(-41)
  }
  let check = saved_journal_phase_current(
    value,
    record,
    configuration,
    handle,
    current,
    retained_result~,
  )
  // The closed physical imports guard the original snapshot and statement
  // epoch. This callback only consumes their result under the same holders.
  if grouped_points || current.installed_read is Some(_) {
    // The actual Host guard forbids effects for the remainder of this export
    // and checks the original Reader again before returning its result.
    return Ok({
      check,
      finish: Some(check),
      closed_points: true,
      publication_predecessor,
    })
  }
  let finish = () => {
    check().bind(_ => {
      if physical_journal_saved_reader(current.physical) != serial {
        Err(-41)
      } else {
        check()
      }
    })
  }
  Ok({
    check,
    finish: Some(finish),
    closed_points: false,
    publication_predecessor: None,
  })
}

///|
// Same holders must survive the physical read that qualified the closed phase.
fn saved_journal_phase_current(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  handle : Int32,
  current : StoredHostCurrent,
  retained_result~ : Ref[StoredSavedResultRead?]? = None,
) -> () -> Result[Unit, Int32] {
  let saved = record.saved_result
  () => {
    if value.closing ||
      value.runtime_closing ||
      record.output_closed ||
      current.closing ||
      current.output_closed {
      return Err(-5)
    }
    let original = match retained_result {
      Some(retained) => retained.val
      None => saved
    }
    guard value.run_configurations.get(record.configuration) is Some(installed) &&
      physical_equal(installed, configuration) &&
      value.host_currents.get(handle) is Some(active) &&
      physical_equal(active, current) &&
      physical_equal(record.saved_result, original) else {
      return Err(-32)
    }
    Ok(())
  }
}

///|
type SavedLookupRow = Result[@host.ClientJournalPhysicalRow?, Int32]

///|
const SAVED_JOURNAL_LOOKUP_BYTES : Int64 = 2L * 524288L + 24576L

///|
/// An attach may hand its paid, authenticated Journal data to the very next
/// completed original Read. The common point binds the actual connection,
/// peer and local generations, and return of the original reader. The next
/// operation still runs its own authority and physical Publication checks.
priv struct StoredSavedAttachment {
  output : Int32
  configuration : Int32
  facts : @host.ClientSavedAttachmentFacts
  capacity : @resources.CapacityReservation
}

///|
fn retire_saved_attachment(
  ledger : @resources.Ledger,
  current : StoredHostCurrent,
) -> Result[Unit, Int32] {
  guard current.saved_attachment is Some(attachment) else { return Ok(()) }
  if @resources.settle_capacity(ledger, attachment.capacity) is Err(_) {
    return Err(-4)
  }
  current.saved_attachment = None
  Ok(())
}

///|
fn retain_saved_attachment(
  value : Instance,
  output : Int32,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  snapshot : @host.ClientSavedSubmissionSnapshot,
) -> Unit {
  guard configuration.mock_project is None &&
    configuration.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) &&
    current.saved_attachment is None &&
    current.installed_read is Some((reader, stamp, _)) &&
    @host.prepare_client_saved_attachment_facts(stamp, reader, snapshot)
    is Some(facts) else {
    return
  }
  guard @resources.reserve_capacity(value.root, SAVED_JOURNAL_LOOKUP_BYTES, 0L)
    is Ok(capacity) else {
    return
  }
  current.saved_attachment = Some({
    output,
    configuration: record.configuration,
    facts,
    capacity,
  })
}

///|
fn select_saved_attachment(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  current : StoredHostCurrent,
  object : @decode.ObjectView,
) -> (StoredSavedAttachment, @host.ClientSavedSubmissionSnapshot)? {
  guard current.saved_attachment is Some(held) &&
    held.configuration == record.configuration &&
    value.submissions.get(held.output) is None &&
    current.installed_read is Some((reader, stamp, returned)) &&
    required_text(object, "namespaceId") == Some(configuration.run_namespace) &&
    required_text(object, "authorityScopeCid") ==
    Some(configuration.authority_scope_cid) &&
    required_text(object, "runDefinitionCid") is Some(definition) else {
    return None
  }
  held.facts
  .select(
    stamp,
    reader,
    returned,
    configuration.run_namespace,
    configuration.authority_scope_cid,
    definition,
  )
  .map(snapshot => (held, snapshot))
}

///|
fn[T] with_saved_lookup_workspace(
  value : Instance,
  record : StoredSubmissionProjection,
  inspect : () -> Result[T, Int32],
) -> Result[T, Int32] {
  guard record.lookup_capacity is None else { return Err(-4) }
  let capacity = match
    @resources.reserve_capacity(value.root, 0L, SAVED_JOURNAL_LOOKUP_BYTES) {
    Ok(capacity) => capacity
    Err(_) => return Err(-4)
  }
  record.lookup_capacity = Some(capacity)
  let result = inspect()
  match @resources.settle_capacity(value.root, capacity) {
    Ok(_) => record.lookup_capacity = None
    Err(_) => if result is Ok(_) { return Err(-4) }
  }
  result
}

///|
/// Bounded rows from the original closed Saved lookup Reader. The caller
/// chooses the keys from admitted coordinates and admits the returned bytes.
fn read_saved_lookup_rows(
  physical : Int32,
  targets : Array[(String, String, Int32)],
  oversized_code : (Int32) -> Int32,
) -> Result[FixedArray[SavedLookupRow], Int32] {
  guard @local_run.local_sdk_ordered_body_window(targets)
    is Some((keys, request, maximum)) else {
    return Err(-4)
  }
  @local_run.read_local_sdk_saved_points(
    keys,
    Int32::min(16384, maximum).to_int64(),
    maximum.to_int64(),
    batch => {
      read_journal_physical_body_batch(
        physical,
        batch,
        request,
        oversized_code,
        mode=PublicationLookup,
      )
    },
  ).map_err(saved_read_window_code)
}

///|
fn saved_lookup_task_rows(
  physical : Int32,
  check : () -> Result[Unit, Int32],
) -> (String, Int32) -> SavedLookupRow {
  let saved : Ref[(String, FixedArray[SavedLookupRow])?] = Ref(None)
  (run, ordinal) => {
    match check() {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
    if ordinal < 0 || ordinal >= 4 {
      return Err(-41)
    }
    if saved.val is None {
      if ordinal != 0 {
        return Err(-41)
      }
      let targets = @host.client_task_material_read_keys(run).mapi((
        ordinal,
        key,
      ) => {
        // Slot three must be absent. If present, its body is never needed.
        ("client_task_run_materials", key, if ordinal < 3 { 131072 } else { 0 })
      })
      match
        read_saved_lookup_rows(physical, targets, ordinal => {
          if ordinal == 3 {
            -31
          } else {
            -41
          }
        }) {
        Err(code) => return Err(code)
        Ok(rows) => saved.val = Some((run, rows))
      }
    }
    guard saved.val is Some((original, rows)) &&
      original == run &&
      rows.length() == 4 else {
      return Err(-41)
    }
    rows[ordinal]
  }
}

///|
/// A reference-only read of the original same-Store history. The physical
/// Host authenticates its retained epoch before entering this snapshot. No
/// intent, preparation, candidate row, clock issuance or write is accepted.
fn observe_submission_lookup(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  original~ : @host.ClientSavedSubmissionSnapshot? = None,
  read_phase~ : SavedJournalReadPhase? = None,
  effect_state~ : Ref[Bytes?]? = None,
  effect_read_fences~ : Array[(String, String, Int64, Bytes)]? = None,
) -> Result[@host.ClientSavedSubmissionSnapshot?, Int32] {
  // The ordinary reference and Saved result paths perform only closed
  // journal reads. Effectful Project lookup keeps its original checks.
  let phase = match read_phase {
    Some(phase) => phase
    None => {
      let eligible = configuration.sdk is Some(_) &&
        configuration.mock_project is None &&
        (record.kind == 5 || record.kind == 7 || record.kind == 8)
      match
        open_saved_journal_read_phase(
          value,
          record,
          configuration,
          () => submission_lookup_current(value, record, configuration),
          eligible,
          grouped_points=record.kind == 5,
        ) {
        Ok(phase) => phase
        Err(code) => return Err(code)
      }
    }
  }
  let borrow = match record.borrow {
    Ok(value) => value
    Err(issue) => return Err(issue_code(issue))
  }
  guard input_cursor(value, borrow.slot) is Some(cursor) &&
    configuration.host_current is Some(current_handle) &&
    value.host_currents.get(current_handle) is Some(current) else {
    return Err(-31)
  }
  let check = phase.check
  let finish = phase.finish.unwrap_or(check)
  let scan = (table, cursor) => {
    physical_journal_row(current.physical, check, 0, table, cursor)
  }
  fn read_bounded(
    table : String,
    key : String,
    maximum : Int64,
  ) -> Result[@host.ClientJournalPhysicalRow?, Int32] {
    if phase.closed_points {
      check().bind(_ => {
        read_saved_lookup_rows(
          current.physical,
          [(table, key, maximum.to_int())],
          _ => -41,
        )
        .map(rows => rows[0])
        .bind(row => row)
      })
    } else {
      physical_journal_row(
        current.physical,
        check,
        1,
        table,
        key,
        maximum_body_length=Some(maximum.to_int()),
      )
    }
  }
  let read = (table, key) => read_bounded(table, key, 262144L)
  let read_publication = (table, key) => {
    read_sdk_publication_observation_row(current, check, table, key)
  }
  let cancellation = () => submission_cancellation_inventory(scan, read)
  // Saved readers require only their own head. Writers and explicit
  // cancellation lookup retain the complete operation census.
  let target_cancellation = configuration.sdk is Some(_) &&
    (
      record.kind == 4 ||
      record.kind == 5 ||
      record.kind == 7 ||
      record.kind == 8 ||
      saved_result_projection_kind(record.kind)
    )
  if physical_journal_schema(current.physical) != 1 {
    return Err(-41)
  }
  let read_task_slots = if phase.closed_points {
    Some(saved_lookup_task_rows(current.physical, check))
  } else {
    None
  }
  // Reuse only immutable request/Definition DATA from this already completed
  // saved source. Initial inventory rows and selected revalidation rows are
  // still physically read; foreign/changed identity takes full admission.
  // Nested policies/evidence and all current/cancellation checks remain fresh.
  let identity = record.saved_result
    .bind(saved => saved.planning.bind(plan => plan.source()))
    .map(@local_run.local_sdk_read_source_run_identity)
  let inspect_run = (row : @host.ClientJournalPhysicalRow) => {
    if effect_read_fences is Some(fences) &&
      configuration.mock_project is Some(_) &&
      row.revision >= 9L {
      fn retain_fences(
        inspect : (String, String) -> Result[
          @host.ClientJournalPhysicalRow?,
          Int32,
        ],
      ) {
        (table, key) => {
          inspect(table, key).map(original => {
            if original is Some(actual) &&
              !fences.any(item => item.0 == table && item.1 == key) {
              fences.push((table, key, actual.revision, actual.body))
            }
            original
          })
        }
      }
      inspect_saved_effect_checkpoint_candidate(
        value,
        record,
        configuration,
        current,
        row,
        retain_fences(read),
        retain_fences(read_publication),
        Ref(None),
      )
    } else if effect_state is Some(state) &&
      configuration.mock_project is Some(_) &&
      (record.kind == 4 || record.kind == 5 || record.kind == 7) {
      inspect_saved_effect_checkpoint_candidate(
        value, record, configuration, current, row, read, read_publication, state,
      )
    } else {
      submission_run_inspection_with_identity(row, identity)
    }
  }
  if record.kind == 5 ||
    saved_result_projection_kind(record.kind) ||
    record.kind == 7 ||
    record.kind == 8 ||
    record.kind == 10 ||
    record.kind == 11 ||
    record.kind == 12 {
    let input = if saved_result_projection_kind(record.kind) {
      saved_read_request_object(cursor)
    } else {
      @decode.closed_object(
        cursor,
        if record.kind == 10 {
          [
            "namespaceId", "authorityScopeCid", "runDefinitionCid", "cancelId", "expectedRevision",
            "attemptId",
          ]
        } else if record.kind == 12 {
          [
            "namespaceId", "authorityScopeCid", "runDefinitionCid", "run", "observed_at",
          ]
        } else if record.kind == 11 {
          [
            "namespaceId", "authorityScopeCid", "runDefinitionCid", "cancelId", "expectedRevision",
          ]
        } else {
          ["namespaceId", "authorityScopeCid", "runDefinitionCid"]
        },
      ).map_err(_ => -31)
    }
    guard input is Ok(object) &&
      required_text(object, "namespaceId") is Some(run_namespace) &&
      required_text(object, "authorityScopeCid") is Some(scope) &&
      required_text(object, "runDefinitionCid") is Some(definition) else {
      return Err(-31)
    }
    if run_namespace != configuration.run_namespace ||
      scope != configuration.authority_scope_cid {
      return Err(-32)
    }
    fn resolve(
      take : (String, String) -> SavedLookupRow,
    ) -> Result[@host.ClientSavedSubmissionSnapshot?, Int32] {
      submission_run_reference_snapshot(
        run_namespace,
        scope,
        definition,
        original,
        take,
        inspect_run,
        cancellation,
        original_identity=identity,
        target_cancellation~,
        read_task_slots~,
      )
    }
    let observed = if phase.closed_points {
      with_saved_lookup_workspace(value, record, () => resolve(read))
    } else {
      resolve(read)
    }
    return match finish() {
      Ok(_) => observed
      Err(code) => Err(code)
    }
  }
  guard (record.kind == 4 || record.kind == 9) &&
    @decode.closed_object(
      cursor,
      if record.kind == 4 {
        ["reference", "intent", "intentCid"]
      } else {
        ["reference"]
      },
    )
    is Ok(object) &&
    required_text(object, "reference") is Some(wire) &&
    @host.admit_client_submission_reference_record(wire) is Ok(reference) else {
    return Err(-31)
  }
  if @host.client_submission_epoch_token_authority_scope_cid(
      @host.client_submission_reference_record_epoch(reference),
    ) !=
    configuration.authority_scope_cid {
    return Err(-32)
  }
  let observed = match
    @host.read_client_saved_submission(reference, read, inspect_run, -31) {
    Err(code) => Err(code)
    Ok(snapshot) => {
      let attempt = match snapshot {
        Some(original) =>
          @host.confirm_client_saved_initial_problem_attempt(
            original,
            configuration.run_namespace,
            read_bounded,
            -31,
          )
        None => Ok(())
      }
      attempt.bind(_ => {
        confirm_submission_cancellation(
          snapshot, read, cancellation, target_cancellation,
        ).map(_ => snapshot)
      })
    }
  }
  if observed is Ok(Some(snapshot)) &&
    @host.client_saved_submission_run_row(snapshot) is Some(row) {
    guard @host.decode_client_run_journal_row_with_observation_originals(
        row.body,
      )
      is Ok((run, _, _)) &&
      @publication.run_definition_namespace(run.definition) ==
      Some(configuration.run_namespace) else {
      return Err(-32)
    }
  }
  match finish() {
    Ok(_) => observed
    Err(code) => Err(code)
  }
}

///|
fn confirm_submission_cancellation(
  snapshot : @host.ClientSavedSubmissionSnapshot?,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32],
  audit : () -> Result[Unit, Int32],
  target : Bool,
) -> Result[Unit, Int32] {
  if !target {
    return audit()
  }
  // An indexed absence or a preparing Submission has no admitted Run whose
  // cancellation could affect this read.
  match snapshot {
    None => Ok(())
    Some(original) =>
      @host.confirm_client_saved_submission_cancellation(original, read, -31).map(_ => {
          ()
        },
      )
  }
}

///|
// Only a completed same-holder caller supplies original. It selects DATA;
// fresh target rows, nested admission and cancellation still come from the
// current physical snapshot. Initial/cold callers keep complete admission.
fn submission_run_reference_snapshot(
  run_namespace : String,
  scope : String,
  definition : String,
  original : @host.ClientSavedSubmissionSnapshot?,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32],
  inspect_run : (@host.ClientJournalPhysicalRow) -> Result[
    @host.ClientRunJournalInspection,
    Int32,
  ],
  cancellation : () -> Result[Unit, Int32],
  target_cancellation~ : Bool = false,
  original_identity~ : (
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  )? = None,
  read_task_slots~ : ((String, Int32) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int32,
  ])? = None,
) -> Result[@host.ClientSavedSubmissionSnapshot?, Int32] {
  guard original is Some(before) else {
    let selected = match
      @host.read_client_saved_run_reference(
        run_namespace,
        scope,
        definition,
        read,
        inspect_run,
        -31,
        read_task_slots~,
      ) {
      Ok(value) => value
      Err(code) => return Err(code)
    }
    return match
      confirm_submission_cancellation(
        Some(selected),
        read,
        cancellation,
        target_cancellation,
      ) {
      Ok(_) => Ok(Some(selected))
      Err(code) => Err(code)
    }
  }
  let reference = @host.client_saved_submission_record(before).reference
  // Only the actual completed saved source supplies this original identity.
  // A generic Snapshot does not certify this caller's full nested validator.
  // Reuse preserves that original result; it never certifies a new validator.
  let reobserved = match original_identity {
    Some((request, original_definition)) => {
      let record = @host.client_saved_submission_record(before)
      let run = @host.client_saved_submission_run_row(before)
      if @host.client_request_authority_scope_cid(request) == scope &&
        @publication.publication_contract_identity(original_definition) ==
        definition &&
        @publication.run_definition_namespace(original_definition) ==
        Some(run_namespace) &&
        @publication.publication_contract_check_limits(
          original_definition, 65536, 4096, 64,
        )
        is Ok(_) &&
        record.run_admission is Some(admission) &&
        run is Some(row) &&
        @host.validate_client_submitted_retained_run(
          reference,
          admission,
          request,
          original_definition,
          row.revision,
        )
        is Ok(_) {
        match @host.reobserve_client_saved_submission_original(before, read) {
          Ok(value) => value
          Err(code) => return Err(code)
        }
      } else {
        None
      }
    }
    None => None
  }
  let observation = if reobserved is Some(actual) {
    Ok(Some(actual))
  } else {
    @host.read_client_saved_submission(
      reference,
      read,
      row => {
        let run = match inspect_run(row) {
          Ok(value) => value
          Err(code) => return Err(code)
        }
        if @host.client_request_authority_scope_cid(run.request) != scope ||
          @publication.publication_contract_identity(run.definition) !=
          definition ||
          @publication.run_definition_namespace(run.definition) !=
          Some(run_namespace) {
          return Err(-32)
        }
        Ok(run)
      },
      -31,
    )
  }
  let observed = match observation {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  match
    confirm_submission_cancellation(
      observed, read, cancellation, target_cancellation,
    ) {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  guard observed is Some(actual) else { return Ok(None) }
  let before_submission = @host.client_saved_submission_row(before)
  let after_submission = @host.client_saved_submission_row(actual)
  if before_submission.key != after_submission.key ||
    before_submission.revision != after_submission.revision ||
    before_submission.body != after_submission.body {
    return Err(-32)
  }
  guard @host.client_saved_submission_run_row(before) is Some(before_run) &&
    @host.client_saved_submission_run_row(actual) is Some(after_run) &&
    before_run.key == after_run.key &&
    before_run.revision == after_run.revision &&
    before_run.body == after_run.body else {
    return Err(-32)
  }
  Ok(Some(actual))
}

///|
/// Private transport of existing Owner facts, not a new admission or state.
fn submission_lookup_wire(
  snapshot : @host.ClientSavedSubmissionSnapshot?,
  expected~ : @host.ClientSubmittedIntent? = None,
) -> Result[Bytes, Int32] {
  let phase = snapshot
    .map(@host.client_saved_submission_public_phase)
    .unwrap_or("missing")
  try {
    let writer = @encode.writer(1048576, 8, 1)
    @encode.begin_object(writer)
    if expected is Some(expected) {
      let retained = snapshot.map(snapshot => {
        let original = @host.client_saved_submission_record(snapshot)
        (original.intent, phase)
      })
      let observation = match
        @host.observe_client_submitted_intent(expected, retained) {
        Ok(value) => value
        Err(_) => return Err(-31)
      }
      @encode.key(writer, "observation")
      @encode.string_value(
        writer,
        @host.client_submitted_intent_observation_action(observation, false),
      )
      @encode.key(writer, "expectedIntentCid")
      @encode.string_value(writer, @host.client_submitted_intent_cid(expected))
    }
    @encode.key(writer, "kind")
    @encode.string_value(writer, phase)
    match snapshot {
      None => ()
      Some(snapshot) => {
        let record = @host.client_saved_submission_record(snapshot)
        @encode.key(writer, "intentCid")
        @encode.string_value(
          writer,
          @host.client_submitted_intent_cid(record.intent),
        )
        if record.preparation_problem is Some((code, classification)) {
          @encode.key(writer, "problemCode")
          @encode.string_value(writer, code)
          @encode.key(writer, "problemClassification")
          @encode.string_value(writer, classification)
        }
        if record.run_admission is Some(_) {
          let admission = match
            @host.client_saved_submission_admission_wire(snapshot) {
            Ok(value) => value
            Err(_) => return Err(-31)
          }
          @encode.key(writer, "admission")
          @encode.string_value(writer, admission)
        }
      }
    }
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(-34)
  }
}

///|
/// Admit the same bounded original intent before observing retained history.
/// This extends only the existing read projection: no write, clock, Run
/// construction, authorization refresh or physical acknowledgement is issued.
fn submission_lookup_expected_intent(
  value : Instance,
  record : StoredSubmissionProjection,
) -> Result[@host.ClientSubmittedIntent?, Int32] {
  if record.kind != 4 {
    return Ok(None)
  }
  let borrow = match record.borrow {
    Ok(value) => value
    Err(issue) => return Err(issue_code(issue))
  }
  guard input_cursor(value, borrow.slot) is Some(cursor) &&
    @decode.closed_object(cursor, ["reference", "intent", "intentCid"])
    is Ok(object) else {
    return Err(-31)
  }
  if @decode.lookup(object, "intent") is None &&
    @decode.lookup(object, "intentCid") is None {
    return Ok(None)
  }
  guard required_text(object, "intent") is Some(wire) &&
    required_text(object, "intentCid") is Some(identity) else {
    return Err(-31)
  }
  admit_submission_lookup_intent(wire, identity).map(intent => Some(intent))
}

///|
/// Observation must not impose the fresh-append profile on a valid retained
/// original. Bound this admission by the actual retained transport, as the
/// existing Node journal does, without allocating a second UTF8 sizing copy.
fn admit_submission_lookup_intent(
  wire : String,
  identity : String,
) -> Result[@host.ClientSubmittedIntent, Int32] {
  let units = wire.length()
  if units <= 0 || units > 715827882 {
    return Err(-31)
  }
  guard @host.prepare_client_submitted_intent(wire, units * 3, units, units)
    is Ok(intent) &&
    @host.client_submitted_intent_cid(intent) == identity else {
    return Err(-31)
  }
  Ok(intent)
}

///|
/// Private bounded transport from the same admitted saved snapshot. These
/// original input/admission bytes are neither a prepared Program nor a grant.
fn saved_sdk_original_descriptor_wire(
  snapshot : @host.ClientSavedSubmissionSnapshot?,
) -> Result[Bytes, Int32] {
  guard snapshot is Some(snapshot) else { return Err(-42) }
  let admission = match @host.client_saved_submission_admission_wire(snapshot) {
    Ok(value) => value
    Err(_) => return Err(-35)
  }
  let submitted = @host.client_saved_submission_record(snapshot)
  try {
    let writer = @encode.writer(1048576, 8, 1)
    @encode.begin_object(writer)
    @encode.key(writer, "intent")
    @encode.string_value(
      writer,
      @host.client_submitted_intent_wire(submitted.intent),
    )
    @encode.key(writer, "admission")
    @encode.string_value(writer, admission)
    // Routing DATA only. A positive observation cannot replace the complete
    // original material/Run/current binding performed by restore_sdk_material.
    @encode.key(writer, "materials_available")
    @encode.bool_value(
      writer,
      @host.client_saved_submission_task_materials_original(snapshot) is Some(_),
    )
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(-34)
  }
}

///|
fn produce_submission_lookup(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
) -> Int32 {
  if record.output_closed {
    return -5
  }
  if (record.kind == 7 || record.kind == 8) && configuration.sdk is None {
    return -32
  }
  if record.kind == INCREMENTAL_SAVED_RESULT_KIND {
    return -32
  }
  match submission_lookup_current(value, record, configuration) {
    Ok(_) => ()
    Err(code) => return code
  }
  if record.produced {
    return 0
  }
  if record.invoked {
    return -33
  }
  record.invoked = true
  let expected = match submission_lookup_expected_intent(value, record) {
    Ok(value) => value
    Err(code) => return code
  }
  let effect_state : Ref[Bytes?] = Ref(None)
  let snapshot = match
    observe_submission_lookup(
      value,
      record,
      configuration,
      effect_state=Some(effect_state),
    ) {
    Ok(value) => value
    Err(code) => return code
  }
  let projected = if record.kind == 11 {
    submission_cancellation_lookup_wire(value, record, configuration, snapshot)
  } else if record.kind == 7 {
    match effect_state.val {
      Some(state) => Ok(state)
      None => saved_sdk_run_state_wire(snapshot)
    }
  } else if record.kind == 8 {
    saved_sdk_original_descriptor_wire(snapshot)
  } else {
    submission_lookup_wire(snapshot, expected~)
  }
  let wire = match projected {
    Ok(value) => value
    Err(code) => return code
  }
  match submission_lookup_current(value, record, configuration) {
    Ok(_) => ()
    Err(code) => return code
  }
  if record.kind == 7 || record.kind == 8 || record.kind == 11 {
    // Retain the actual admitted rows before transferring their saved facts.
    // Later validation must reobserve this exact original, not an equal reply.
    record.saved_snapshot = snapshot
  }
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, wire),
  )
  if result == 0 {
    record.produced = true
  }
  result
}

///|
/// Observe and make the canonical Saved Run admission available from one Read.
/// The offset and extent describe the existing output slot for an immediate
/// copy by the same Host. They carry no authority into a later operation.
pub fn read_saved_submission_admission(
  nonce : Int64,
  handle : Int32,
  current : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.submissions.get(handle) is Some(record) &&
    record.kind == 5 &&
    value.run_configurations.get(record.configuration) is Some(configuration) &&
    configuration.host_current == Some(current) &&
    configuration.sdk is Some(_) else {
    return -2L
  }
  if record.invoked || record.produced {
    return -33L
  }
  let phase = match
    open_saved_journal_read_phase(
      value,
      record,
      configuration,
      () => submission_lookup_current(value, record, configuration),
      configuration.mock_project is None,
      grouped_points=true,
    ) {
    Ok(phase) => phase
    Err(code) => return code.to_int64()
  }
  if value.host_currents.get(current) is Some(scope) &&
    retire_saved_attachment(value.root, scope) is Err(_) {
    return -4L
  }
  record.invoked = true
  let effect_state = Ref(None)
  let saved = match
    observe_submission_lookup(
      value,
      record,
      configuration,
      read_phase=Some(phase),
      effect_state=Some(effect_state),
    ) {
    Ok(saved) => saved
    Err(code) => return code.to_int64()
  }
  let admission = match saved {
    None => None
    Some(snapshot) =>
      match @host.client_saved_submission_admission_wire(snapshot) {
        Ok(wire) => Some(@utf8.encode(wire))
        Err(NotAdmitted) => None
        Err(_) => return -31L
      }
  }
  // One closed reader spans lookup, canonical projection and return. Effect
  // and other unqualified readers still make a fresh physical return check.
  match phase.finish.unwrap_or(phase.check)() {
    Ok(_) => ()
    Err(code) => return code.to_int64()
  }
  guard admission is Some(bytes) else { return -42L }
  guard bytes.length() > 0 && bytes.length() <= SAVED_RUN_ADMISSION_WIRE_BYTES else {
    return -33L
  }
  let offset = journal_bytes_offset(bytes)
  if offset <= 0 {
    return -5L
  }
  let code = status(
    @buffers.supply_buffer_output(value.pool, record.slot, bytes),
  )
  if code != 0 {
    return code.to_int64()
  }
  record.produced = true
  if phase.closed_points && saved is Some(snapshot) {
    retain_saved_attachment(value, handle, record, configuration, snapshot)
  }
  (bytes.length().to_int64() << 32) | offset.to_int64()
}

///|
fn validate_submission_lookup(
  nonce : Int64,
  handle : Int32,
  current : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.submissions.get(handle) is Some(record) &&
    (
      (record.kind == 4 || record.kind == 7 || record.kind == 8) ||
      record.kind == 11 ||
      record.kind == INCREMENTAL_SAVED_RESULT_KIND ||
      record.kind == SAVED_EFFECT_CHECKPOINT_PAGE_KIND ||
      record.kind == SAVED_EFFECT_CHECKPOINT_REVIEW_KIND ||
      record.kind == SAVED_EFFECT_RESOLUTION_PROOF_KIND ||
      record.kind == SAVED_EFFECT_ATTESTATION_USE_KIND ||
      record.kind == SAVED_EFFECT_DECISION_KIND ||
      record.kind == SAVED_EFFECT_DECISION_FIELD_KIND ||
      record.kind == SAVED_EFFECT_RESUME_KIND ||
      record.kind == SAVED_EFFECT_APPLICATION_KIND ||
      saved_effect_file_dispatch_kind(record.kind) ||
      saved_effect_file_operation_kind(record.kind) ||
      saved_effect_file_response_kind(record.kind)
    ) &&
    record.produced &&
    !record.output_closed &&
    value.run_configurations.get(record.configuration) is Some(configuration) &&
    configuration.host_current == Some(current) else {
    return -2
  }
  if record.kind == SAVED_EFFECT_CHECKPOINT_PAGE_KIND {
    return validate_saved_effect_checkpoint_page(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_CHECKPOINT_REVIEW_KIND {
    return validate_saved_effect_checkpoint_review(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_FILE_COMPLETION_KIND {
    return validate_saved_effect_file_completion(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_FILE_RESPONSE_KIND ||
    record.kind == SAVED_EFFECT_FILE_TERMINAL_KIND ||
    record.kind == SAVED_EFFECT_FILE_PUBLISHED_KIND {
    return match
      observe_saved_effect_file_journal(value, record, configuration) {
      Ok(_) => 0
      Err(code) => code
    }
  }
  if record.kind == SAVED_EFFECT_FILE_RESPONSE_FIELD_KIND {
    guard record.append_plan is EffectDecisionField(parent) &&
      value.submissions.get(parent) is Some(holder) else {
      return -32
    }
    return validate_saved_effect_file_field_parent(value, holder, configuration)
  }
  if saved_effect_file_operation_kind(record.kind) {
    return validate_saved_effect_file_operation(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_FILE_DISPATCH_KIND {
    return match
      observe_saved_effect_file_dispatch(value, record, configuration) {
      Ok(_) => 0
      Err(code) => code
    }
  }
  if record.kind == SAVED_EFFECT_FILE_DISPATCH_FIELD_KIND {
    guard record.append_plan is EffectDecisionField(parent) &&
      value.submissions.get(parent) is Some(holder) else {
      return -32
    }
    return match
      observe_saved_effect_file_dispatch(value, holder, configuration) {
      Ok(false) => 0
      Ok(true) => -32
      Err(code) => code
    }
  }
  if record.kind == SAVED_EFFECT_APPLICATION_KIND {
    return validate_saved_effect_application(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_RESUME_KIND {
    return validate_saved_effect_resume_claim(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_DECISION_KIND {
    return validate_saved_effect_decision(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_DECISION_FIELD_KIND {
    return validate_saved_effect_decision_field(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_ATTESTATION_USE_KIND {
    return validate_saved_effect_attestation_use(value, record, configuration)
  }
  if record.kind == SAVED_EFFECT_RESOLUTION_PROOF_KIND {
    return validate_saved_effect_resolution_proof(value, record, configuration)
  }
  if saved_result_projection_kind(record.kind) {
    guard saved_result_export_parent(value, handle) is Some((parent, saved)) &&
      physical_equal(parent, record) else {
      return -32
    }
    return match
      validate_saved_delivery_source(value, record, configuration, saved) {
      Ok(_) => 0
      Err(code) => code
    }
  }
  if (record.kind == 7 || record.kind == 8 || record.kind == 11) &&
    record.saved_snapshot is None {
    return -42
  }
  let expected = match submission_lookup_expected_intent(value, record) {
    Ok(value) => value
    Err(code) => return code
  }
  let effect_state : Ref[Bytes?] = Ref(None)
  let snapshot = match
    observe_submission_lookup(
      value,
      record,
      configuration,
      original=record.saved_snapshot,
      effect_state=Some(effect_state),
    ) {
    Ok(value) => value
    Err(code) => return code
  }
  let projected = if record.kind == 11 {
    submission_cancellation_lookup_wire(value, record, configuration, snapshot)
  } else if record.kind == 7 {
    match effect_state.val {
      Some(state) => Ok(state)
      None => saved_sdk_run_state_wire(snapshot)
    }
  } else if record.kind == 8 {
    saved_sdk_original_descriptor_wire(snapshot)
  } else {
    submission_lookup_wire(snapshot, expected~)
  }
  let wire = match projected {
    Ok(value) => value
    Err(code) => return code
  }
  match @buffers.buffer_wire(value.pool, record.slot) {
    Some(original) if original == wire => 0
    _ => -32
  }
}
