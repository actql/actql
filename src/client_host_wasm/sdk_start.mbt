///|
/// Original physical CAS projection and start Owner proof, never a Scheduler
/// or durable Run state. The same material/Plan/current/Store remain required.
priv struct StoredSDKStartStep {
  row : @host.ClientJournalPhysicalRow
  body : Bytes
  start : @local_run.LocalRunPhysicalStart?
  publication_material : Int32
}

///|
priv struct SDKRunPointObservation {
  step : Int32
  rows : Int32
  reader : Int64
  facts : @host.ClientSavedSubmissionPointFacts
}

///|
priv struct SDKJournalPointOwner {
  connection : @host.ClientJournalPhysicalConnection
  generation : @host.ClientJournalFactGeneration
  mut writer : Int64
  mut point : SDKRunPointObservation?
}

///|
fn sdk_live_run_physical_stamp(
  scope : StoredHostCurrent,
  reader : Int64,
  packet : Bytes?,
) -> (@host.ClientJournalOriginalDataStamp, Int64)? {
  guard packet is Some(wire) && wire.length() == 40 else {
    scope.journal_point_owner = None
    return None
  }
  sdk_live_run_read_mark(
    scope,
    reader,
    reader_evidence_word(wire, 0),
    reader_evidence_word(wire, 8),
    reader_evidence_word(wire, 16).reinterpret_as_int64(),
    reader_evidence_word(wire, 24).reinterpret_as_int64(),
    reader_evidence_word(wire, 32).reinterpret_as_int64(),
  )
}

///|
fn sdk_live_run_read_mark(
  scope : StoredHostCurrent,
  reader : Int64,
  device : UInt64,
  inode : UInt64,
  data_version : Int64,
  returned : Int64,
  writer : Int64,
  publication~ : Bool = false,
) -> (@host.ClientJournalOriginalDataStamp, Int64)? {
  fn retain(owner : SDKJournalPointOwner?) -> Unit {
    if publication {
      scope.publication_point_owner = owner
    } else {
      scope.journal_point_owner = owner
    }
  }
  let file = if publication {
    scope.publication_physical.map(physical => physical.database)
  } else {
    scope.generation
  }
  guard reader > 0L &&
    returned >= 0L &&
    returned < reader &&
    writer >= 0L &&
    file == Some((device, inode)) &&
    @host.client_journal_physical_data_version(data_version) is Some(version) else {
    retain(None)
    return None
  }
  let previous = if publication {
    scope.publication_point_owner
  } else {
    scope.journal_point_owner
  }
  let owner = match previous {
    Some(value) => value
    None => {
      let connection = @host.bind_client_journal_physical_connection({
        device,
        inode,
      })
      let value = {
        connection,
        generation: @host.bind_client_journal_fact_generation(connection),
        writer,
        point: None,
      }
      retain(Some(value))
      value
    }
  }
  if owner.writer != writer {
    owner.generation.invalidate()
    owner.writer = writer
    owner.point = None
  }
  guard owner.connection.observe_read_stamp({ device, inode, }, version)
    is Some(physical) else {
    retain(None)
    return None
  }
  owner.generation
  .admit_read_with_return(physical, reader, returned)
  .map(stamp => (stamp, returned))
}

///|
/// Keep the live first-admission Owner distinct from an actual saved snapshot.
priv enum StoredSDKOriginalRows {
  Submitted(
    @local_run.LocalSubmittedRunRows,
    @preparation.LocalSubmittedPreparation,
  )
  Saved(@host.ClientSavedSubmissionSnapshot)
}

///|
fn sdk_saved_original_snapshot(
  value : Instance,
  run : Int32,
  plan : @local_run.LocalRunPlan,
) -> Result[
  (@host.ClientSavedSubmissionSnapshot, StoredSDKOriginalRows, Int32),
  Int32,
] {
  guard value.runs.get(run) is Some(record) &&
    value.run_configurations.get(record.configuration) is Some(current) &&
    current.sdk is Some(_) &&
    record.sdk_submission is Some(held) &&
    value.submissions.get(held) is Some(observation) else {
    return Err(-2)
  }
  if record.restoration is Some(restoration) {
    let snapshot = match sdk_restored_run_snapshot(value, run, plan) {
      Ok(snapshot) => snapshot
      Err(code) => return Err(code)
    }
    guard @host.client_saved_submission_run_row(snapshot) is Some(row) else {
      return Err(-35)
    }
    let submission = @host.client_saved_submission_row(snapshot)
    if @local_run.validate_local_saved_snapshot_rows(
        plan, snapshot, row, submission,
      )
      is Err(_) {
      return Err(-31)
    }
    return Ok((snapshot, Saved(snapshot), restoration))
  }
  guard value.preparations.get(record.preparation)
    is Some({ submitted: Some(preparation), .. }) else {
    return Err(-2)
  }
  let saved = match
    observe_submission_append(
      value,
      observation,
      current,
      original_run=Some(run),
    ) {
    Ok(@host.Retained(saved)) => saved
    Ok(@host.Append(_)) => return Err(-35)
    Err(code) => return Err(code)
  }
  guard @host.client_saved_submission_run_row(saved) is Some(row) else {
    return Err(-35)
  }
  let submission = @host.client_saved_submission_row(saved)
  for (handle, material) in value.materials {
    if material.run == run &&
      material.kind == 6 &&
      material.produced &&
      material.submission is Some({ rows: Some(rows), .. }) {
      if @local_run.validate_local_saved_submitted_rows(
          rows,
          plan,
          preparation,
          row.key,
          row.revision,
          row.body,
          submission.key,
          submission.revision,
          submission.body,
          row_original=sdk_run_row_codec_original(value, run),
        )
        is Err(_) {
        return Err(-31)
      }
      return Ok((saved, Submitted(rows, preparation), handle))
    }
  }
  Err(-2)
}

///|
// Project rows from the same completed observation without another journal
// audit. The snapshot remains local to this call, not retained current proof.
fn sdk_saved_original_rows(
  value : Instance,
  run : Int32,
  plan : @local_run.LocalRunPlan,
) -> Result[
  (
    @host.ClientJournalPhysicalRow,
    @host.ClientJournalPhysicalRow,
    StoredSDKOriginalRows,
    Int32,
  ),
  Int32,
] {
  let (snapshot, original, handle) = match
    sdk_saved_original_snapshot(value, run, plan) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  guard @host.client_saved_submission_run_row(snapshot) is Some(row) else {
    return Err(-35)
  }
  Ok((row, @host.client_saved_submission_row(snapshot), original, handle))
}

///|
fn sdk_start_original_row(
  value : Instance,
  run : Int32,
  plan : @local_run.LocalRunPlan,
) -> Result[
  (
    @host.ClientJournalPhysicalRow,
    @host.ClientRunJournalEncoding,
    String?,
    String?,
    Int32,
  ),
  Int32,
] {
  let (row, submission, rows, rows_material) = match
    sdk_saved_original_rows(value, run, plan) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  let (encoding, policy, observation_originals) = match
    @host.decode_client_run_journal_row_with_observation_originals(
      row.body,
      original=sdk_run_row_codec_original(value, run),
    ) {
    Ok(value) => value
    Err(_) => return Err(-31)
  }
  if encoding.effect_material_originals is Some(_) ||
    encoding.checkpoint is Some(_) {
    return Err(-42)
  }
  // Saved strings alone cannot authorize start. Only the same Common Owner's
  // confirmed/retained nominal binding is accepted at this saved revision.
  for (handle, material) in value.materials {
    if material.run == run &&
      material.kind == 9 &&
      material.produced &&
      material.sdk_publication is Some({ original: Some(original), .. }) {
      match
        @local_run.validate_local_run_publication_binding_original(
          original,
          row,
          submission,
          row_original=sdk_run_row_codec_original(value, run),
        ) {
        Ok(_) =>
          return Ok((row, encoding, policy, observation_originals, handle))
        Err(issue) => return Err(sdk_publication_binding_issue(issue))
      }
    }
  }
  match rows {
    Submitted(_, _) => Err(-42)
    Saved(snapshot) =>
      // A cold process has no live kind-9 handle. Retain only the already
      // saved binding through the same Common Owner and current Store checks.
      match
        sdk_saved_publication_binding(
          value, run, plan, snapshot, row, submission,
        ) {
        Ok(@local_run.Retained(original)) =>
          match
            @local_run.validate_local_run_publication_binding_original(
              original,
              row,
              submission,
              row_original=sdk_run_row_codec_original(value, run),
            ) {
            Ok(_) =>
              Ok((row, encoding, policy, observation_originals, rows_material))
            Err(issue) => Err(sdk_publication_binding_issue(issue))
          }
        Ok(@local_run.Append(_)) => Err(-42)
        Err(code) => Err(code)
      }
  }
}

///|
fn prepare_sdk_start_step(
  value : Instance,
  material : StoredMaterial,
  record : StoredRun,
  plan : @local_run.LocalRunPlan,
) -> Result[StoredSDKStartStep, Int32] {
  guard value.run_configurations.get(record.configuration) is Some(current) &&
    current.sdk is Some(_) else {
    return Err(-2)
  }
  let (row, encoding, policy, observation_originals, publication_material) = match
    sdk_start_original_row(value, material.run, plan) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  if row.revision < 0L || row.revision == 9223372036854775807L {
    return Err(-4)
  }
  if encoding.cancellation_requested() || encoding.physical_start_claimed {
    return Err(-35)
  }
  let permit = match
    @authorization.bind_dispatch_authorization(
      current.account,
      current.tuple,
      @authorization.Activation,
      @host.prepared_client_identity(@local_run.local_run_prepared(plan)).program_definition_cid,
      current.context_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(-32)
  }
  let definition = @publication.publication_contract_identity(
    encoding.definition,
  )
  let start = match material.kind {
    7 => {
      match
        @local_run.prepare_local_run_start(
          plan,
          encoding.request,
          definition,
          encoding.dispatch_reserved,
          permit,
          current.account,
          current.tuple,
          current.context_cid,
        ) {
        Ok(@host.ReserveDispatch) => ()
        Ok(@host.ReconcileReservedDispatch) => return Err(-35)
        Err(_) => return Err(-32)
      }
      None
    }
    8 =>
      match
        @local_run.confirm_local_run_physical_start(
          plan,
          encoding.request,
          definition,
          encoding.dispatch_reserved,
          !encoding.physical_start_claimed,
          encoding.cancellation_requested(),
          false,
          permit,
          current.account,
          current.tuple,
          current.context_cid,
        ) {
        Ok(start) => Some(start)
        Err(_) => return Err(-35)
      }
    _ => return Err(-3)
  }
  let changed = if material.kind == 7 {
    { ..encoding, dispatch_reserved: true, }
  } else {
    { ..encoding, physical_start_claimed: true, }
  }
  let body = match
    @host.client_run_journal_row_body(
      changed,
      local_run_policy_originals=policy,
      run_observation_originals=observation_originals,
    ) {
    Ok(body) => body
    Err(_) => return Err(-34)
  }
  match run_configuration_current(value, current) {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  Ok({ row, body, start, publication_material, })
}

///|
fn sdk_start_mutation(
  row : @host.ClientJournalPhysicalRow,
  body : Bytes,
) -> @host.ClientJournalPhysicalMutation {
  {
    target: { namespace_name: "client_runs", key: row.key, },
    expected_revision: Some(row.revision),
    body,
  }
}

///|
/// Prepare one start CAS inside the original physical Write. The port only
/// lends its proposal; the successor is admitted through the separate read.
pub fn stage_sdk_start_material(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.materials.get(handle) is Some(material) &&
    (material.kind == 7 || material.kind == 8) &&
    value.runs.get(material.run) is Some(run) &&
    value.run_configurations.get(run.configuration) is Some(current) else {
    return -2
  }
  if value.closing ||
    value.runtime_closing ||
    material.closing ||
    material.output_closed {
    return -5
  }
  if material.invoked ||
    material.produced ||
    @buffers.buffer_output_limit(value.pool, material.slot) is None {
    return -33
  }
  material.invoked = true
  let prepared = match material.file_start {
    Some(start) =>
      stage_sdk_file_start(value, handle, material, start).map(row => (row, 0))
    None if mock_effect_start_run(value, run) =>
      stage_mock_effect_sdk_start(value, handle, material, run)
    None => {
      guard run.outcome is Some(Ok(plan)) &&
        value.preparations.get(run.preparation) is Some(preparation) &&
        preparation.outcome is Some(Ok(_)) else {
        return -2
      }
      if value.environments.get(preparation.environment) is None {
        guard run.sdk_submission is Some(submission) &&
          retained_sdk_portable_request(
            value,
            preparation,
            run.configuration,
            current,
            submission,
          )
          is Some({ model_run_handle: Some(original), .. }) &&
          original == material.run else {
          return -2
        }
      }
      prepare_sdk_start_step(value, material, run, plan).map(step => {
        material.sdk_start = Some(step)
        (sdk_start_mutation(step.row, step.body), 0)
      })
    }
  }
  let (row, source_count) = match prepared {
    Ok(prepared) => prepared
    Err(code) => return code
  }
  let transfer = offer_journal_mutations(
    value,
    current,
    handle,
    [row],
    0,
    (working, copy) => with_sdk_start_transport(value, material, working, copy),
    start=true,
  )
  match transfer {
    Err(code) => code
    Ok(_) => {
      material.produced = true
      source_count
    }
  }
}

///|
fn with_sdk_start_transport(
  value : Instance,
  material : StoredMaterial,
  working : Int64,
  transfer : () -> Result[Unit, Int32],
) -> Result[Unit, Int32] {
  let capacity = match @resources.reserve_capacity(value.root, 0L, working) {
    Err(_) => return Err(-4)
    Ok(capacity) => capacity
  }
  material.sdk_start_transport = Some(capacity)
  let result = transfer()
  match @resources.settle_capacity(value.root, capacity) {
    Ok(_) => material.sdk_start_transport = None
    Err(_) => if result is Ok(_) { return Err(-4) }
  }
  result
}

///|
/// Adopt an observed original physical claim, never the earlier CAS candidate.
fn confirm_sdk_start_step(
  value : Instance,
  step_handle : Int32,
  plan : @local_run.LocalRunPlan,
) -> Int32 {
  guard value.materials.get(step_handle) is Some(material) &&
    material.produced &&
    (material.kind == 7 || material.kind == 8) &&
    material.sdk_start is Some(step) &&
    value.runs.get(material.run) is Some(record) &&
    value.run_configurations.get(record.configuration) is Some(current) else {
    return -2
  }
  let (row, _, _, _, publication_material) = match
    sdk_start_original_row(value, material.run, plan) {
    Ok(value) => value
    Err(code) => return code
  }
  if publication_material != step.publication_material ||
    row.key != step.row.key ||
    row.revision != step.row.revision + 1L ||
    row.body != step.body {
    return -35
  }
  sdk_start_activation_current(current, plan)
}

///|
fn sdk_start_activation_current(
  current : StoredRunConfiguration,
  plan : @local_run.LocalRunPlan,
) -> Int32 {
  let permit = match
    @authorization.bind_dispatch_authorization(
      current.account,
      current.tuple,
      @authorization.Activation,
      @host.prepared_client_identity(@local_run.local_run_prepared(plan)).program_definition_cid,
      current.context_cid,
    ) {
    Ok(value) => value
    Err(_) => return -32
  }
  if @local_run.authorize_local_compute_configuration(
      plan,
      permit,
      current.account,
      current.tuple,
      current.context_cid,
    )
    is Err(_) {
    return -32
  }
  0
}

///|
// Fresh currentness of one already-confirmed live start, not namespace
// admission/recovery or a retained permission. Only exact point reads enter
// this boundary; missing originals never fall through to append or restart.
fn validate_live_sdk_started_run_current(
  value : Instance,
  step_handle : Int32,
  plan : @local_run.LocalRunPlan,
) -> Int32 {
  guard value.materials.get(step_handle)
    is Some(
      {
        run,
        kind: 8,
        produced: true,
        closing: false,
        sdk_start: Some(step),
        ..
      },
    ) &&
    step.start is Some(_) &&
    value.runs.get(run) is Some(record) &&
    record.restoration is None &&
    record.outcome is Some(Ok(original_plan)) &&
    physical_equal(original_plan, plan) &&
    value.run_configurations.get(record.configuration) is Some(current) &&
    current.sdk is Some(_) &&
    current.host_current is Some(current_handle) &&
    value.host_currents.get(current_handle) is Some(scope) &&
    record.sdk_submission is Some(submitted_handle) &&
    value.submissions.get(submitted_handle) is Some(submitted) &&
    value.preparations.get(record.preparation)
    is Some({ submitted: Some(preparation), .. }) &&
    value.materials.get(step.publication_material)
    is Some(
      {
        run: publication_run,
        kind: 9,
        produced: true,
        closing: false,
        sdk_publication: Some(binding),
        ..
      },
    ) &&
    publication_run == run &&
    binding.original is Some(publication) &&
    value.materials.get(binding.rows_material)
    is Some(
      {
        run: rows_run,
        kind: 6,
        produced: true,
        closing: false,
        submission: Some({ rows: Some(rows), task_materials, .. }),
        ..
      },
    ) &&
    rows_run == run else {
    return -2
  }
  let task_original = match
    @local_run.local_submitted_run_task_materials(rows, plan, preparation) {
    Ok(original) => original
    Err(_) => return -35
  }
  match (task_original, task_materials) {
    (None, None) => ()
    (Some(original), Some(retained)) if physical_equal(original, retained) => ()
    _ => return -35
  }
  guard @local_run.local_submitted_run_rows(rows, plan, preparation)
    is Ok((_, submission_key, _, _, submission_body)) else {
    return -35
  }
  let expected_run : @host.ClientJournalPhysicalRow = {
    key: step.row.key,
    revision: step.row.revision + 1L,
    body: step.body,
  }
  match submission_append_current(value, submitted, current) {
    Ok(_) => ()
    Err(code) => return code
  }
  let borrow = match submitted.borrow {
    Ok(borrow) => borrow
    Err(issue) => return issue_code(issue)
  }
  guard input_cursor(value, borrow.slot) is Some(cursor) &&
    submission_append_input(cursor) is Ok((object, _)) &&
    required_text(object, "reference") is Some(reference_wire) &&
    @host.admit_client_submission_reference_record(reference_wire)
    is Ok(reference) &&
    @host.client_submission_epoch_token_authority_scope_cid(
      @host.client_submission_reference_record_epoch(reference),
    ) ==
    current.authority_scope_cid else {
    return -31
  }
  let pending : Ref[SDKRunPointObservation?] = Ref(None)
  let checked = with_sdk_original_journal_read(
    scope,
    () => submission_append_current(value, submitted, current),
    (check, reader, wire) => {
      let physical = if @local_run.local_submitted_run_reference_matches(
          rows, reference,
        ) {
        match scope.installed_read {
          Some((_, stamp, returned)) => Some((stamp, returned))
          None => sdk_live_run_physical_stamp(scope, reader, wire)
        }
      } else {
        None
      }
      let retained = physical.bind(pair => {
        let (stamp, returned) = pair
        // A data-only Read still takes the physical scope route above. It can
        // retain a fact only after the current callback confirms that exact
        // reader and its original mark, including after a transport effect.
        let original_data_reader = match scope.journal_data_read {
          Some((data_reader, admitted_stamp, _)) =>
            data_reader == reader && admitted_stamp.same_original_data(stamp)
          None => false
        }
        guard scope.journal_point_owner is Some(owner) &&
          owner.point is Some(point) &&
          point.step == step_handle &&
          point.rows == binding.rows_material &&
          (
            (
              (scope.installed_read is Some(_) || original_data_reader) &&
              point.reader == reader
            ) ||
            (returned > 0L && point.reader == returned)
          ) else {
          return None
        }
        point.facts
        .submission_revision(
          stamp,
          expected_run.key,
          expected_run.revision,
          submission_key,
          task_original.map(@host.client_task_materials_original_cid),
        )
        .map(revision => (point.facts, revision))
      })
      let (row, submission, facts) = match retained {
        Some((facts, revision)) => {
          match check() {
            Ok(_) => ()
            Err(code) => return Err(code)
          }
          let submission : @host.ClientJournalPhysicalRow = {
            key: submission_key,
            revision,
            body: submission_body,
          }
          (expected_run, submission, Some(facts))
        }
        None => {
          let read = (table, key) => {
            physical_journal_row(scope.physical, check, 1, table, key)
          }
          let snapshot = match
            @host.read_client_saved_submission_with_task_original(
              reference,
              read,
              row => sdk_run_row_inspection(value, run, row),
              -31,
              task_original,
            ) {
            Ok(Some(snapshot)) => snapshot
            Ok(None) => return Err(-35)
            Err(code) => return Err(code)
          }
          guard @host.client_saved_submission_run_row(snapshot) is Some(row) else {
            return Err(-35)
          }
          let facts = physical.bind(pair => {
            @host.prepare_client_saved_submission_point_facts(
              pair.0,
              snapshot,
              expected_run,
              submission_key,
              submission_body,
              task_original,
            )
          })
          (row, @host.client_saved_submission_row(snapshot), facts)
        }
      }
      match
        @local_run.validate_local_saved_submitted_rows(
          rows,
          plan,
          preparation,
          row.key,
          row.revision,
          row.body,
          submission.key,
          submission.revision,
          submission.body,
          row_original=sdk_run_row_codec_original(value, run),
        ) {
        Ok(_) => ()
        Err(_) => return Err(-31)
      }
      match
        @local_run.validate_local_run_publication_binding_original(
          publication,
          row,
          submission,
          row_original=sdk_run_row_codec_original(value, run),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(sdk_publication_binding_issue(issue))
      }
      if row.key != step.row.key ||
        row.revision != step.row.revision + 1L ||
        row.body != step.body {
        return Err(-35)
      }
      match check() {
        Ok(_) => ()
        Err(code) => return Err(code)
      }
      let code = sdk_start_activation_current(current, plan)
      if code != 0 {
        return Err(code)
      }
      check().map(_ => {
        // A later phase of this same physical Read may use these originals.
        // A different Read first requires proof that this one returned.
        pending.val = facts.map(facts => {
          step: step_handle,
          rows: binding.rows_material,
          reader,
          facts,
        })
      })
    },
    stamped=true,
  )
  match checked {
    Ok(_) => {
      if scope.journal_point_owner is Some(owner) {
        owner.point = pending.val
      }
      0
    }
    Err(code) => {
      scope.journal_point_owner = None
      code
    }
  }
}

///|
fn validate_sdk_start_claim(
  value : Instance,
  step_handle : Int32,
  plan : @local_run.LocalRunPlan,
) -> Int32 {
  guard value.materials.get(step_handle)
    is Some({ kind: 8, sdk_start: Some({ start: Some(_), .. }), .. }) else {
    return -2
  }
  confirm_sdk_start_step(value, step_handle, plan)
}

///|
pub fn confirm_sdk_dispatch_material(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.materials.get(handle) is Some(material) &&
    material.kind == 7 else {
    return -2
  }
  if material.file_start is Some(start) {
    return observe_sdk_file_start(value, handle, start)
  }
  if material.mock_start is Some(start) {
    return observe_mock_effect_sdk_start(value, handle, start)
  }
  guard value.runs.get(material.run) is Some({ outcome: Some(Ok(plan)), .. }) else {
    return -2
  }
  confirm_sdk_start_step(value, handle, plan)
}

///|
/// Retain cleanup custody before admitting the durable start in its Read.
/// This loan is inert until the original start Owner confirms it.
pub fn reserve_sdk_physical_start(
  nonce : Int64,
  run : Int32,
  step_handle : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.runs.get(run) is Some(record) &&
    !record.physical_start_reserved &&
    value.materials.get(step_handle) is Some(material) &&
    material.run == run &&
    material.kind == 8 &&
    material.produced &&
    !material.closing &&
    !material.output_closed else {
    return -2
  }
  if value.closing || value.runtime_closing {
    return -5
  }
  guard material.file_start is Some({ step: Some(_), .. }) ||
    material.mock_start is Some({ step: Some(_), .. }) ||
    (
      record.outcome is Some(Ok(_)) &&
      material.sdk_start is Some({ start: Some(_), .. })
    ) else {
    return -35
  }
  retain_sdk_physical_start(value, run, record, step_handle)
}

///|
fn retain_sdk_physical_start(
  value : Instance,
  run : Int32,
  record : StoredRun,
  step_handle : Int32,
) -> Int32 {
  if record.physical_start_reserved {
    return -35
  }
  if value.next_handle == 2147483647 {
    return -4
  }
  let handle = value.next_handle
  // Borrow the original Run input, not the consumed transport output. Its
  // nominal proof remains under material/Run custody after output retirement.
  let borrow = match
    @buffers.borrow_buffer(value.pool, record.slot, () => {
      physical_reader_stop(record.input_physical, handle) == 0
    }) {
    Ok(borrow) => borrow
    Err(issue) => return issue_code(issue)
  }
  value.physical_starts[handle] = {
    run,
    current_configuration: record.configuration,
    borrow,
    invoked: false,
    outcome: None,
    sdk_step: Some(step_handle),
    file_managed: None,
    model_file: None,
    mock_managed: None,
    mock_effect_compute: None,
    mock_effect_compute_started: false,
  }
  record.physical_start_reserved = true
  value.next_handle += 1
  handle
}
