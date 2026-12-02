///|
const SAVED_SDK_RUN_STATE_MAX_BYTES : Int32 = 65536

///|
/// Project only an already saved SDK observation from the original admitted
/// Submission/Run snapshot. Its observation counter/key remains independent of
/// the SQL and Run control revisions. This neither refreshes availability nor
/// issues a replacement observation, preparation, publication or start claim.
fn saved_sdk_run_state_wire(
  snapshot : @host.ClientSavedSubmissionSnapshot?,
) -> Result[Bytes, Int32] {
  guard snapshot is Some(snapshot) &&
    @host.client_saved_submission_run_row(snapshot) is Some(row) &&
    @host.client_saved_submission_retained_state_original(snapshot)
    is Some(retained) else {
    return Err(-42)
  }
  let submitted = @host.client_saved_submission_record(snapshot)
  guard submitted.run_admission is Some(_) &&
    submitted.run_state_original is Some(_) &&
    submitted.run_state_observation is Some((_, Some(_))) else {
    return Err(-42)
  }
  // Saved SDK status additionally requires the original SDK compiler provenance.
  guard @host.decode_client_run_journal_row_with_observation_originals(row.body)
    is Ok((run, Some(_), Some(_))) else {
    return Err(-32)
  }
  let restored : Result[
    @host.ClientSavedRunState?,
    @host.ClientSavedRunStateRestoreIssue[Unit],
  ] = @host.restore_client_saved_run_state(
    run.definition,
    row.revision,
    None,
    submitted.run_state_original,
    submitted.run_state_observation,
    Some(retained),
  )
  match restored {
    Ok(Some(state)) => Ok(@utf8.encode(state.state_wire))
    _ => Err(-32)
  }
}

///|
fn ordinary_sdk_run_state_snapshot(
  value : Instance,
  run : Int32,
  current_configuration : Int32,
) -> Result[
  (@local_run.LocalRunPlan, @host.ClientSavedSubmissionSnapshot),
  Int32,
] {
  guard value.runs.get(run) is Some(record) &&
    record.outcome is Some(Ok(plan)) &&
    record.sdk_submission is Some(submission) &&
    value.submissions.get(submission) is Some(original) &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    current.sdk is Some(_) else {
    return Err(-2)
  }
  if record.restoration is Some(_) {
    return sdk_restored_run_snapshot(value, run, plan).map(snapshot => {
      (plan, snapshot)
    })
  }
  let (snapshot, _, _) = match sdk_saved_original_snapshot(value, run, plan) {
    Err(code) => return Err(code)
    Ok(value) => value
  }
  if record.configuration == current_configuration {
    return Ok((plan, snapshot))
  }
  // A different selected configuration must still perform its own checks.
  match observe_submission_append(value, original, current) {
    Ok(@host.Retained(snapshot)) => Ok((plan, snapshot))
    Ok(@host.Append(_)) => Err(-35)
    Err(code) => Err(code)
  }
}

///|
/// Borrow the live File snapshot only inside its actual adopted Journal Read.
/// The callback receives the same checked Request and Definition used by the
/// ordinary state codec. It cannot become a second source-free preparation.
fn[T] with_sdk_file_state_snapshot(
  value : Instance,
  parent : StoredPublication,
  file : StoredFilePublicationCapture,
  run : Int32,
  current : StoredRunConfiguration,
  consume : (
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
    @host.ClientSavedSubmissionSnapshot,
  ) -> Result[T, Int32],
  saved_state_update~ : @host.ClientSavedRunStateUpdate? = None,
  read_predecessor~ : Bool = false,
) -> Result[T, Int32] {
  guard sdk_file_publication_owns_run(value, parent, file, run) &&
    value.publication_preflights.get(parent.preflight)
    is Some({ origin: FilePublicationPreflight(active), closing: false, .. }) &&
    physical_equal(active, file.original) &&
    active.prepared is Some(preflight) else {
    return Err(-35)
  }
  with_file_publication_preflight_read(
    value,
    active,
    (_, _, _, _, original, snapshot, locator, read) => {
      @local_run.check_local_captured_task_publication_run_state(
        preflight,
        snapshot,
        locator,
        current.account,
        original.context_cid,
        read,
        saved_state_update~,
        read_predecessor~,
      )
      .map_err(file_preflight_issue)
      .bind(materials => consume(materials.0, materials.1, snapshot))
    },
    selected_file_projection=true,
  )
}

///|
fn[T] with_sdk_run_state_snapshot(
  value : Instance,
  output : StoredPublicationCommitExport,
  run : Int32,
  current_configuration : Int32,
  consume : (
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
    @host.ClientSavedSubmissionSnapshot,
  ) -> Result[T, Int32],
  saved_state_update~ : @host.ClientSavedRunStateUpdate? = None,
) -> Result[T, Int32] {
  guard value.publications.get(output.publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return Err(-2)
  }
  if parent.file is Some(file) {
    return with_sdk_file_state_snapshot(
      value,
      parent,
      file,
      run,
      current,
      consume,
      saved_state_update~,
    )
  }
  ordinary_sdk_run_state_snapshot(value, run, current_configuration).bind(original => {
    let (plan, snapshot) = original
    consume(
      @local_run.local_run_request(plan),
      @local_run.local_run_definition(plan),
      snapshot,
    )
  })
}

///|
fn sdk_run_state_read_current(
  value : Instance,
  parent : StoredPublication,
  run : Int32,
  current : StoredRunConfiguration,
  saved_state_update~ : @host.ClientSavedRunStateUpdate? = None,
) -> Result[Unit, Int32] {
  guard value.publication_preflights.get(parent.preflight)
    is Some({ closing: false, .. } as original) else {
    return Err(-32)
  }
  match original.origin {
    ComputePublicationPreflight({ prepared: Some(preflight), .. }) =>
      @local_run.validate_local_preflight_run_read_current(
        preflight,
        current.account,
      ).map_err(_ => -35)
    FilePublicationPreflight(_) =>
      match parent.file {
        Some(file) =>
          with_sdk_file_state_snapshot(
            value,
            parent,
            file,
            run,
            current,
            (_, _, _) => Ok(()),
            saved_state_update~,
          )
        None => Err(-35)
      }
    _ => Err(-32)
  }
}

///|
fn sdk_run_state_current(
  value : Instance,
  output : StoredPublicationCommitExport,
  run : Int32,
  current_configuration : Int32,
  saved_state_update~ : @host.ClientSavedRunStateUpdate? = None,
) -> Result[
  (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
  ),
  Int32,
] {
  guard value.publications.get(output.publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    current.sdk is Some(_) &&
    parent.observation_checked &&
    !parent.observation_failed &&
    parent.observation_index is Some(index) &&
    parent.observation_publisher is Some(publisher) else {
    return Err(-32)
  }
  if output.closing || output.output_closed {
    return Err(-5)
  }
  let code = validate_publication_run(
    value.nonce,
    output.publication,
    run,
    current_configuration,
  )
  if code != 0 {
    return Err(code)
  }
  match run_configuration_current(value, current) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  match
    sdk_run_state_read_current(value, parent, run, current, saved_state_update~) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  let code = publication_observation_publisher(
    value,
    parent,
    publisher,
    current_configuration,
    Some(index),
    file_state=saved_state_update.map(update => (output.publication, update)),
  )
  if code != 0 {
    return Err(code)
  }
  match run_configuration_current(value, current) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  match
    sdk_run_state_read_current(value, parent, run, current, saved_state_update~) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  match (parent.file, saved_state_update) {
    (Some(file), Some(update)) =>
      checked_publication_commit_view(value, parent, () => {
        sdk_file_live_state_read_current(
          value,
          output.publication,
          parent,
          file,
          run,
          current,
          confirm_update=Some(update),
        )
      })
    _ => publication_commit_export_view(value, parent, current.account)
  }
}

///|
priv struct SDKRunStateAvailability {
  manifest : @publication.PublicationContract
  observed_at : String
  names : Array[String]
  states : Array[String]
  reasons : Array[String]
}

///|
/// The publication view belongs to this entered phase. Reading the original
/// payload bindings still checks their own physical custody and availability.
fn sdk_run_state_availability(
  value : Instance,
  output : StoredPublicationCommitExport,
  input : @buffers.BufferSlot,
  current_configuration : Int32,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
) -> Result[SDKRunStateAvailability, Int32] {
  guard input_cursor(value, input) is Some(cursor) &&
    @decode.closed_object(cursor, ["observed_at", "payloads"]) is Ok(fields) &&
    required_text(fields, "observed_at") is Some(at) &&
    @decode.required(fields, "payloads") is Ok(payloads_cursor) &&
    @decode.elements(payloads_cursor) is Ok(payloads) &&
    value.publications.get(output.publication) is Some(parent) &&
    payloads.length() == publication_result_count(parent) &&
    payloads.length() <= 8 else {
    return Err(-30)
  }
  let selected : Array[(Int32, Int32, @publication.PublicationContract)] = []
  for payload in payloads {
    guard @decode.closed_object(payload, ["record", "result", "binding"])
      is Ok(fields) else {
      return Err(-30)
    }
    let integer = name => {
      @decode.lookup(fields, name).bind(value => {
        @decode.safe_integer(value).to_option()
      })
    }
    guard integer("record") is Some(record) &&
      record > 0L &&
      record < 2147483648L &&
      integer("result") is Some(result) &&
      result >= 0L &&
      result < 2147483648L &&
      integer("binding") is Some(binding) &&
      binding >= 0L &&
      binding < 2147483648L else {
      return Err(-30)
    }
    let record = record.to_int()
    let result = result.to_int()
    let binding = binding.to_int()
    if selected.any(item => item.0 == record || item.1 == result) {
      return Err(-30)
    }
    let code = validate_original_publication_payload_binding(
      value.nonce,
      output.publication,
      record,
      current_configuration,
      result,
      binding,
    )
    if code != 0 {
      return Err(code)
    }
    let original = match owner.view_binding(view, binding) {
      Ok(value) => value
      Err(_) => return Err(-32)
    }
    selected.push((record, result, original))
  }
  let manifest = match owner.view_contract(view, 2) {
    Ok(value) if @publication.publication_contract_name(value) ==
      "result_manifest" => value
    _ => return Err(-32)
  }
  let names = match @publication.manifest_result_names(manifest) {
    Ok(value) => value
    Err(_) => return Err(-32)
  }
  let states : Array[String] = []
  let reasons : Array[String] = []
  for name in names {
    let materials = match owner.observed_result_read_materials(view, name, 8) {
      Ok(value) => value
      Err(_) => return Err(-32)
    }
    if !selected.any(item => {
        @publication.publication_contract_identity(item.2) ==
        materials.read.durable_result_binding_cid
      }) {
      return Err(-32)
    }
    match
      @publication.result_read_availability(
        manifest,
        name,
        materials.retention,
        at,
      ) {
      Ok("available") => {
        states.push("available")
        reasons.push("confirmed_present")
      }
      Ok("retention_expired" | "delete_due") => {
        states.push("unavailable")
        reasons.push("retention_expired")
      }
      _ => return Err(-32)
    }
  }
  Ok({ manifest, observed_at: at, names, states, reasons, })
}

///|
// Prepare the same RunState observation once on its own original buffer loan.
fn prepare_sdk_run_state_update(
  nonce : Int64,
  handle : Int32,
  run : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Result[
  (@host.ClientSavedRunStateUpdate, StoredPublicationCommitExport),
  Int32,
] {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.copies.get(input) is Some((slot, physical)) else {
    return Err(-2)
  }
  if output.invoked || output.pending || output.produced {
    return Err(-33)
  }
  output.pending = true
  let prepared = prepare_sdk_run_state_update_body(
    value, output, run, slot, physical, handle, input, current_configuration,
  )
  output.pending = false
  prepared.map(update => (update, output))
}

///|
fn prepare_sdk_run_state_update_body(
  value : Instance,
  output : StoredPublicationCommitExport,
  run : Int32,
  slot : @buffers.BufferSlot,
  physical : Int32,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Result[@host.ClientSavedRunStateUpdate, Int32] {
  let (owner, view) = match
    sdk_run_state_current(value, output, run, current_configuration) {
    Err(code) => return Err(code)
    Ok(original) => original
  }
  if output.closing {
    return Err(-5)
  }
  output.invoked = true
  output.projection = Some(SDKMeasuredRunState(input, run, 0, false))
  let borrow = match
    @buffers.borrow_buffer(value.pool, slot, () => {
      physical_reader_stop(physical, handle) == 0
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue_code(issue))
  }
  output.state_borrow = Some(borrow)
  guard sdk_run_state_update_construction_capacity() is Some((r, e)) else {
    return Err(-4)
  }
  match @resources.reserve_capacity(value.root, r, e) {
    Ok(capacity) => output.sdk_run_state_update_capacity = Some(capacity)
    Err(_) => return Err(-4)
  }
  let (update, prior_bytes) = match
    build_sdk_run_state_update(
      value, output, run, slot, current_configuration, owner, view,
    ) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  // Store the candidate before any reconciliation can fail. The constructor
  // frame has returned, so no parsed snapshot or wrapped-state alias escapes.
  output.sdk_run_state_update = Some(update)
  match
    reconcile_sdk_run_state_update_capacity(value, output, prior_bytes, update) {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  if output.closing {
    Err(-5)
  } else {
    Ok(update)
  }
}

///|
/// Lend only the current source-free Journal Read used by the exact SDK Run.
/// Adapters return the same physical reader before subsequent store stages.
fn sdk_run_state_source_read(
  value : Instance,
  output : StoredPublicationCommitExport,
  run : Int32,
  current_configuration : Int32,
) -> (
  StoredSubmissionProjection,
  StoredRunConfiguration,
  StoredHostCurrent,
  InstalledJournalRead,
)? {
  guard value.publications.get(output.publication)
    is Some({ preflight, file: None, saved_effect: None, .. }) &&
    value.publication_preflights.get(preflight)
    is Some({ origin: ComputePublicationPreflight(_), closing: false, .. }) &&
    value.runs.get(run)
    is Some(
      { configuration, restoration: None, sdk_submission: Some(handle), .. },
    ) &&
    configuration == current_configuration &&
    value.submissions.get(handle) is Some(submission) &&
    value.run_configurations.get(configuration) is Some(current) &&
    configuration_host_current(value, current) is Some(scope) &&
    scope.installed_read is Some(read) &&
    scope.journal_reader == Some(read.0) else {
    return None
  }
  Some((submission, current, scope, read))
}

///|
fn build_sdk_run_state_update(
  value : Instance,
  output : StoredPublicationCommitExport,
  run : Int32,
  slot : @buffers.BufferSlot,
  current_configuration : Int32,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
) -> Result[(@host.ClientSavedRunStateUpdate, Int32), Int32] {
  let observation = match
    sdk_run_state_availability(
      value, output, slot, current_configuration, owner, view,
    ) {
    Ok(original) => original
    Err(code) => return Err(code)
  }
  let original_read = sdk_run_state_source_read(
    value, output, run, current_configuration,
  )
  let prepared = with_sdk_run_state_snapshot(
    value,
    output,
    run,
    current_configuration,
    (request, definition, snapshot) => {
      let original_read = match
        (
          original_read,
          sdk_run_state_source_read(value, output, run, current_configuration),
        ) {
        (
          Some((submission, _, scope, (reader, stamp, _))),
          Some((same, _, owner, (active, mark, _))),
        ) =>
          if physical_equal(submission, same) &&
            physical_equal(scope, owner) &&
            active == reader &&
            stamp.same_original_data(mark) {
            Some((stamp, reader))
          } else {
            None
          }
        _ => None
      }
      let run_id = match @publication.run_definition_run_id(definition) {
        Ok(original) => original
        Err(_) => return Err(-32)
      }
      let at = observation.observed_at
      let names = observation.names
      let wire = match
        @publication.issue_succeeded_run_state_wire(
          run_id,
          at,
          names,
          names,
          observation.states,
          observation.reasons,
          names.map(_ => at),
          65536,
          8192,
          64,
        ) {
        Ok(original) => original
        Err(_) => return Err(-32)
      }
      @host.prepare_client_saved_run_state_update(
        snapshot,
        request,
        definition,
        observation.manifest,
        wire,
        original_read~,
      )
      .map_err(_ => -35)
      .map(update => {
        (update, @host.client_saved_submission_row(snapshot).body.length())
      })
    },
  )
  guard prepared is Ok(original) else { return prepared }
  match sdk_run_state_current(value, output, run, current_configuration) {
    Ok(_) => Ok(original)
    Err(code) => Err(code)
  }
}

///|
const SDK_RUN_STATE_TRANSPORT_HEADER : Int32 = 84

///|
fn sdk_run_state_transport_extent(
  key : String,
  body : Bytes,
  state : String,
) -> Int32? {
  guard @scalar.utf8_length_within(key, 71) == Some(71) &&
    body.length() > 0 &&
    body.length() < 1048576 - SDK_RUN_STATE_TRANSPORT_HEADER &&
    @scalar.utf8_length_within(
      state,
      1048576 - SDK_RUN_STATE_TRANSPORT_HEADER - body.length(),
    )
    is Some(state_bytes) &&
    state_bytes > 0 else {
    return None
  }
  Some(SDK_RUN_STATE_TRANSPORT_HEADER + body.length() + state_bytes)
}

///|
// The main output slot pays for the complete packet. The synchronous writer
// owns just the two UTF-8 temporaries and fixed output construction controls.
fn with_sdk_run_state_transport_capacity(
  value : Instance,
  output : StoredPublicationCommitExport,
  temporary_bytes : Int32,
  encode : () -> Result[Unit, Int32],
) -> Result[Unit, Int32] {
  guard @execution.preparation_representation_cost({
      record_headers: 12L,
      reference_slots: 16L,
      scalar_words: 16L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 2L * temporary_bytes.to_int64(),
    })
    is Some(working) else {
    return Err(-4)
  }
  with_sdk_export_transport_capacity(value, output, working, encode)
}

///|
// Private binary image: prior revision, body extent, change flag, exact
// Submission key, original row bytes, then original public State UTF-8.
fn sdk_run_state_transport_packet(
  key : String,
  prior : Int64,
  revision : Int64,
  body : Bytes,
  state : String,
  bytes : Int32,
) -> Bytes? {
  guard sdk_run_state_transport_extent(key, body, state) == Some(bytes) &&
    prior >= 0L &&
    (
      revision == prior ||
      (prior < 9223372036854775807L && revision == prior + 1L)
    ) else {
    return None
  }
  let key_bytes = @utf8.encode(key)
  let state_bytes = @utf8.encode(state)
  let body_end = SDK_RUN_STATE_TRANSPORT_HEADER + body.length()
  Some(
    Bytes::makei(bytes, index => {
      if index < 8 {
        (prior >> (index * 8)).to_byte()
      } else if index < 12 {
        (body.length() >> ((index - 8) * 8)).to_byte()
      } else if index == 12 {
        if revision == prior {
          b'\x00'
        } else {
          b'\x01'
        }
      } else if index < SDK_RUN_STATE_TRANSPORT_HEADER {
        key_bytes[index - 13]
      } else if index < body_end {
        body[index - SDK_RUN_STATE_TRANSPORT_HEADER]
      } else {
        state_bytes[index - body_end]
      }
    }),
  )
}

///|
fn emit_sdk_run_state_transport(
  value : Instance,
  output : StoredPublicationCommitExport,
  update : @host.ClientSavedRunStateUpdate,
  bytes : Int32,
) -> Result[Unit, Int32] {
  let (key, prior, revision, body) = @host.client_saved_run_state_update_row(
    update,
  )
  let state = @host.client_saved_run_state_update_candidate_wire(update)
  with_sdk_run_state_transport_capacity(value, output, bytes - body.length(), () => {
    guard sdk_run_state_transport_packet(
        key, prior, revision, body, state, bytes,
      )
      is Some(wire) else {
      return Err(-34)
    }
    let result = status(
      @buffers.supply_buffer_output(value.pool, output.slot, wire),
    )
    if result == 0 {
      Ok(())
    } else {
      Err(result)
    }
  })
}

///|
/// Prepare one actual update and measure its existing closed transport. The
/// small original holder is not a body output and cannot be confirmed alone.
pub fn measure_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  run : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    @buffers.buffer_output_limit(value.pool, output.slot) == Some(1) else {
    return -2
  }
  let (update, original) = match
    prepare_sdk_run_state_update(
      nonce, handle, run, input, current_configuration,
    ) {
    Ok(prepared) => prepared
    Err(code) => return code
  }
  let (key, _, _, body) = @host.client_saved_run_state_update_row(update)
  let state = @host.client_saved_run_state_update_candidate_wire(update)
  guard sdk_run_state_transport_extent(key, body, state) is Some(bytes) else {
    return -34
  }
  if original.closing {
    return -5
  }
  original.projection = Some(SDKMeasuredRunState(input, run, bytes, false))
  bytes
}

///|
/// Emit the same prepared update into its independently funded body slot.
/// Original current and prior-row validation still govern the subsequent CAS.
pub fn emit_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  first_handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.commit_exports.get(first_handle) is Some(original) &&
    output.publication == original.publication &&
    original.projection
    is Some(SDKMeasuredRunState(input, run, bytes, attempted)) &&
    bytes > 0 &&
    original.sdk_run_state_update is Some(update) else {
    return -2
  }
  if output.closing || original.closing {
    return -5
  }
  guard value.publications.get(original.publication) is Some(parent) else {
    return -2
  }
  if parent.file is Some(file) && file.state_export is Some(_) {
    return -33
  }
  if output.invoked ||
    output.pending ||
    attempted ||
    original.produced ||
    original.pending {
    return -33
  }
  guard @buffers.buffer_output_limit(value.pool, output.slot) == Some(bytes) else {
    return -4
  }
  // Retain this particular body before current callbacks or encoding can
  // fail. Even a partial write stays attached to the original update.
  output.invoked = true
  output.sdk_payload_parent = Some(first_handle)
  original.projection = Some(SDKMeasuredRunState(input, run, bytes, true))
  original.pending = true
  output.pending = true
  let result = match value.copies.get(input) {
    None => Err(-2)
    Some((slot, _)) => {
      let checked = sdk_run_state_validate_body(
        value,
        original,
        run,
        slot,
        current_configuration,
        update,
        BeforeSDKStateOutput,
      )
      if checked != 0 {
        Err(checked)
      } else if output.closing || original.closing {
        Err(-5)
      } else {
        emit_sdk_run_state_transport(value, output, update, bytes)
      }
    }
  }
  original.pending = false
  output.pending = false
  match result {
    Err(code) => return code
    Ok(_) => {
      output.produced = true
      original.produced = true
    }
  }
  if parent.file is Some(file) {
    guard !parent.closing &&
      !original.closing &&
      !output.closing &&
      value.publications.get(original.publication) is Some(active) &&
      physical_equal(active, parent) &&
      file.state_export is None else {
      return -35
    }
    // The existing export retains both the update and its capacity through
    // lost CAS return. This handle alone is never a confirmation.
    file.state_export = Some(first_handle)
  }
  0
}

///|
priv enum SDKRunStateValidationPhase {
  BeforeSDKStateOutput
  BeforeSDKStateCommit
  AfterSDKStateCommit
}

///|
fn sdk_run_state_validate(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  phase : SDKRunStateValidationPhase,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    output.produced &&
    output.sdk_run_state_update is Some(update) else {
    return -2
  }
  let (input, run) = match output.projection {
    Some(SDKMeasuredRunState(input, run, _, _)) => (input, run)
    _ => return -2
  }
  guard value.copies.get(input) is Some((slot, _)) else { return -2 }
  if output.pending {
    return -33
  }
  output.pending = true
  let code = sdk_run_state_validate_body(
    value, output, run, slot, current_configuration, update, phase,
  )
  output.pending = false
  code
}

///|
fn sdk_run_state_validate_body(
  value : Instance,
  output : StoredPublicationCommitExport,
  run : Int32,
  slot : @buffers.BufferSlot,
  current_configuration : Int32,
  update : @host.ClientSavedRunStateUpdate,
  phase : SDKRunStateValidationPhase,
) -> Int32 {
  let committed = phase is AfterSDKStateCommit
  let saved_state_update = if committed &&
    value.publications.get(output.publication) is Some({ file: Some(_), .. }) {
    Some(update)
  } else {
    None
  }
  let (owner, view) = match
    sdk_run_state_current(
      value,
      output,
      run,
      current_configuration,
      saved_state_update~,
    ) {
    Err(code) => return code
    Ok(original) => original
  }
  // Verify the live payload observations and exact row in this phase. The
  // issued State wire remains the candidate already owned by this export.
  match
    sdk_run_state_availability(
      value, output, slot, current_configuration, owner, view,
    ) {
    Err(code) => return code
    Ok(_) => ()
  }
  let validated = if phase is BeforeSDKStateOutput &&
    sdk_run_state_source_read(value, output, run, current_configuration)
    is Some((submission, configuration, scope, (reader, stamp, _))) &&
    update.matches_original_read(stamp, reader) {
    // Account and the actual installed Read remain live. The same snapshot
    // already admitted the bound Submission, Run, Task material and locator.
    submission_append_current(value, submission, configuration).bind(_ => {
      guard physical_journal_schema(scope.physical) == 1 &&
        sdk_run_state_source_read(value, output, run, current_configuration)
        is Some((same, _, owner, (active, mark, _))) &&
        physical_equal(same, submission) &&
        physical_equal(owner, scope) &&
        update.matches_original_read(mark, active) else {
        return Err(-41)
      }
      Ok(())
    })
  } else {
    with_sdk_run_state_snapshot(
      value,
      output,
      run,
      current_configuration,
      (_, _, snapshot) => {
        if committed {
          @host.confirm_client_saved_run_state_update(update, snapshot)
          .map(_ => ())
          .map_err(_ => -35)
        } else {
          @host.validate_client_saved_run_state_update_original(
            update, snapshot,
          ).map_err(_ => -35)
        }
      },
      saved_state_update~,
    )
  }
  match validated {
    Err(code) => return code
    Ok(_) => ()
  }
  match
    sdk_run_state_current(
      value,
      output,
      run,
      current_configuration,
      saved_state_update~,
    ) {
    Err(code) => code
    Ok(_) => 0
  }
}

///|
pub fn validate_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  sdk_run_state_validate(
    nonce,
    handle,
    current_configuration,
    BeforeSDKStateCommit,
  )
}

///|
pub fn confirm_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  sdk_run_state_validate(
    nonce,
    handle,
    current_configuration,
    AfterSDKStateCommit,
  )
}
