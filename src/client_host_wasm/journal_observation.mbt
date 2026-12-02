///|
fn physical_journal_current(ticket : Int32) -> Int32 = "actql_host" "journal_current"

///|
fn physical_journal_live_return_clock(ticket : Int32) -> Int64 = "actql_host" "journal_live_return_clock"

///|
#unsafe_skip_stub_check
#borrow(key, header)
fn physical_journal_live_return_header(
  ticket : Int32,
  key : Bytes,
  key_bytes : Int32,
  header : FixedArray[Byte],
) -> Int32 = "actql_host" "journal_live_return_header"

///|
fn journal_live_return_clock(
  ticket : Int32,
  clock : @host.ClientJournalPhysicalClock,
) -> Result[Int64, Int32] {
  guard clock is @host.UnixMilliseconds else { return Err(-41) }
  let observed = physical_journal_live_return_clock(ticket)
  if observed < 0L {
    Err(-41)
  } else {
    Ok(observed)
  }
}

///|
fn journal_live_return_header(
  ticket : Int32,
  target : @host.ClientJournalPhysicalReadTarget,
) -> Result[@host.ClientJournalPhysicalHeader?, Int32] {
  guard target is @host.ReadKey(key) && key.namespace_name == "client_runs" else {
    return Err(-41)
  }
  let raw_key = @utf8.encode(key.key)
  guard raw_key.length() == 71 else { return Err(-41) }
  let header : FixedArray[Byte] = FixedArray::make(16, 0)
  let status = physical_journal_live_return_header(
    ticket,
    raw_key,
    raw_key.length(),
    header,
  )
  if status == 1 {
    return Ok(None)
  }
  if status != 0 {
    return Err(status)
  }
  let mut revision = 0L
  let mut body_bytes = 0L
  for index in 0..<8 {
    revision = revision | (header[index].to_int().to_int64() << (8 * index))
    body_bytes = body_bytes |
      (header[index + 8].to_int().to_int64() << (8 * index))
  }
  guard revision >= 0L && body_bytes > 0L && body_bytes <= 262144L else {
    return Err(-41)
  }
  Ok(Some({ key: key.key, revision, body_bytes, }))
}

///|
// A positive reader serial is valid only on this original physical scope.
#unsafe_skip_stub_check
#borrow(stamp)
fn physical_journal_read_scope(
  ticket : Int32,
  mode : Int32,
  stamp : FixedArray[Byte],
) -> Int64 = "actql_host" "journal_read_scope"

///|
fn physical_journal_saved_reader(ticket : Int32) -> Int64 {
  physical_journal_read_scope(ticket, 0, [])
}

///|
fn physical_journal_live_read_scope(ticket : Int32) -> Int64 {
  physical_journal_read_scope(ticket, 1, [])
}

///|
/// Drive a closed journal observation after its fresh physical and Account
/// checks. Task and Publisher effects occur after the reader serial returns.
fn[T] with_sdk_original_journal_read(
  scope : StoredHostCurrent,
  physical_current : () -> Result[Unit, Int32],
  inspect : (() -> Result[Unit, Int32], Int64, Bytes?) -> Result[T, Int32],
  stamped~ : Bool = false,
  custody~ : () -> Result[Unit, Int32] = () => Ok(()),
) -> Result[T, Int32] {
  guard scope.read_operation.try_enter() is Some(entered) else {
    return Err(-41)
  }
  scope.read_operation = entered
  let admitted = scope.installed_read
  let (serial, stamp) = if admitted is Some((reader, _, _)) {
    (reader, None)
  } else if stamped {
    // Invalid i64 fields distinguish a closed Read without a sampled mark.
    let buffer : FixedArray[Byte] = FixedArray::make(40, 0xFF)
    let serial = physical_journal_read_scope(scope.physical, 2, buffer)
    (serial, Some(buffer.unsafe_reinterpret_as_bytes()))
  } else {
    (physical_journal_live_read_scope(scope.physical), None)
  }
  fn current() -> Result[Unit, Int32] {
    if scope.closing || scope.output_closed || !scope.read_operation.may_reuse() {
      return Err(-41)
    }
    if serial == 0L {
      physical_current()
    } else {
      custody()
    }
  }
  let result = if serial < 0L {
    Err(-41)
  } else {
    inspect(current, serial, stamp)
  }
  let outcome = result.bind(observed => {
    if serial == 0L {
      return Ok(observed)
    }
    match current() {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
    if admitted is None &&
      physical_journal_live_read_scope(scope.physical) != serial {
      return Err(-41)
    }
    current().map(_ => observed)
  })
  scope.read_operation = @host.client_journal_read_operation_idle()
  outcome
}

///|
// The closed Saved scope can also lend DATA for the old generation of its
// Publication writer. This does not enter a Publication Read or ACK a write.
fn physical_saved_journal_scope(
  scope : StoredHostCurrent,
  lend_predecessor : Bool,
) -> (Int64, InstalledJournalRead?) {
  let packet : FixedArray[Byte] = FixedArray::make(48, 0)
  let status = physical_journal_read_scope(scope.physical, 3, packet)
  if status != 1L || !lend_predecessor {
    return (status, None)
  }
  let wire = packet.unsafe_reinterpret_as_bytes()
  let serial = reader_evidence_word(wire, 0).reinterpret_as_int64()
  if serial <= 0L {
    return (status, None)
  }
  let predecessor = sdk_live_run_read_mark(
    scope,
    serial,
    reader_evidence_word(wire, 8),
    reader_evidence_word(wire, 16),
    reader_evidence_word(wire, 24).reinterpret_as_int64(),
    reader_evidence_word(wire, 32).reinterpret_as_int64(),
    reader_evidence_word(wire, 40).reinterpret_as_int64(),
    publication=true,
  ).map(pair => (serial, pair.0, pair.1))
  (status, predecessor)
}

///|
fn physical_journal_saved_reader_status(ticket : Int32) -> Int64 {
  let observed = physical_journal_saved_reader(ticket)
  if observed > 0L {
    1L
  } else {
    observed
  }
}

///|
// Check the one current catalog on the original Reader. 1 acknowledges
// the check; it carries no authority or supported-format selection.
fn physical_journal_schema(ticket : Int32) -> Int32 = "actql_host" "journal_schema"

///|
// Literal little-endian u32 key length, u32 body length and i64 revision.
// The original ticket retains the row until the second bounded import succeeds.
// Borrow the buffers through the actual import, not an earlier offset extractor.
#unsafe_skip_stub_check
#borrow(namespace_buffer, key_buffer, header_buffer)
fn physical_journal_query_header(
  ticket : Int32,
  mode : Int32,
  namespace_buffer : Bytes,
  namespace_bytes : Int32,
  key_buffer : Bytes,
  key_bytes : Int32,
  header_buffer : FixedArray[Byte],
) -> Int32 = "actql_host" "journal_query_header"

///|
// Ordered ClientJournalPhysicalExactRow fields. Little-endian u32 UTF-8
// namespace/key lengths, i64 revision/body extent, then the original bytes.
#unsafe_skip_stub_check
#borrow(rows_buffer)
fn physical_journal_match_exact_rows(
  ticket : Int32,
  rows_buffer : FixedArray[Byte],
  rows_bytes : Int32,
  row_count : Int32,
) -> Int32 = "actql_host" "journal_match_exact_rows"

///|
fn journal_match_exact_rows(
  ticket : Int32,
  rows : Array[@host.ClientJournalPhysicalExactRow],
) -> Result[Bool, Int32] {
  guard rows.length() > 0 && rows.length() <= 16 else { return Err(-4) }
  let mut size = 0
  let keys = []
  for original in rows {
    let table = @utf8.encode(original.namespace_name)
    let key = @utf8.encode(original.row.key)
    let row_bytes = 24 + table.length() + key.length()
    guard table.length() > 0 &&
      table.length() <= 4096 &&
      key.length() > 0 &&
      key.length() <= 4096 &&
      original.row.revision >= 0L &&
      row_bytes <= 16384 - size &&
      original.row.body.length() <= 16384 - size - row_bytes else {
      return Err(-4)
    }
    keys.push((table, key))
    size += row_bytes + original.row.body.length()
  }
  let wire : FixedArray[Byte] = FixedArray::make(size, 0)
  let mut pos = 0
  for ordinal, original in rows {
    let (table, key) = keys[ordinal]
    let row = original.row
    bundle_put_u32(wire, pos, table.length())
    bundle_put_u32(wire, pos + 4, key.length())
    for index in 0..<8 {
      wire[pos + 8 + index] = (row.revision >> (8 * index)).to_int().to_byte()
    }
    bundle_put_u32(wire, pos + 16, row.body.length())
    pos += 24
    for bytes in [table, key, row.body] {
      for byte in bytes {
        wire[pos] = byte
        pos += 1
      }
    }
  }
  match physical_journal_match_exact_rows(ticket, wire, size, rows.length()) {
    1 => Ok(true)
    0 => Ok(false)
    code if code < 0 => Err(code)
    _ => Err(-41)
  }
}

///|
/// An ordered physical batch under one explicit original Store Reader.
/// Both memory windows end before the physical import returns.
#unsafe_skip_stub_check
#borrow(request_buffer, response_buffer)
fn physical_journal_read_body_batch(
  ticket : Int32,
  mode : Int32,
  request_buffer : FixedArray[Byte],
  request_bytes : Int32,
  response_buffer : FixedArray[Byte],
  response_capacity : Int32,
  row_count : Int32,
) -> Int32 = "actql_host" "journal_read_body_batch"

///|
#unsafe_skip_stub_check
#borrow(key_buffer, body_buffer)
fn physical_journal_copy_row(
  ticket : Int32,
  key_buffer : FixedArray[Byte],
  key_bytes : Int32,
  body_buffer : FixedArray[Byte],
  body_bytes : Int32,
) -> Int32 = "actql_host" "journal_copy_row"

///|
// Source-pinned wasm32 payload offset only. Callers must retain the Bytes
// separately across any later foreign call; this extraction extends no loan.
// Python validates original memory and never decodes a Moon object header.
#borrow(bytes)
extern "wasm" fn journal_bytes_offset(bytes : Bytes) -> Int32 =
  #|(func (param i32) (result i32) local.get 0)

///|
/// Original Core inputs and transient physical query custody only. The Host
/// keeps the same SQLite transaction and epoch/config/current fences borrowed.
priv struct StoredJournalObservation {
  material : Int32
  configuration : Int32
  physical : Int32
  slot : @buffers.BufferSlot
  mut invoked : Bool
  mut closing : Bool
  mut outcome : StoredJournalObservationOutcome?
  mut admission_produced : Bool
}

///|
fn journal_observation_authority(
  value : Instance,
  child : StoredJournalObservation,
  plan : @local_run.LocalRunPlan,
) -> Result[Unit, Int32] {
  if value.closing || value.runtime_closing || child.closing {
    return Err(-5)
  }
  guard value.run_configurations.get(child.configuration) is Some(current) else {
    return Err(-2)
  }
  match run_configuration_current(value, current) {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  let permit = @authorization.bind_dispatch_authorization(
    current.account,
    current.tuple,
    @authorization.Activation,
    @host.prepared_client_identity(@local_run.local_run_prepared(plan)).program_definition_cid,
    current.context_cid,
  )
  guard permit is Ok(permit) &&
    @local_run.authorize_local_compute_configuration(
      plan,
      permit,
      current.account,
      current.tuple,
      current.context_cid,
    )
    is Ok(_) else {
    return Err(-32)
  }
  Ok(())
}

///|
fn journal_current(
  value : Instance,
  child : StoredJournalObservation,
  plan : @local_run.LocalRunPlan,
) -> Result[Unit, Int32] {
  journal_observation_authority(value, child, plan).bind(_ => {
    // This exact physical child still owns entry, return and any unscoped read.
    if physical_journal_current(child.physical) == 0 {
      Ok(())
    } else {
      Err(-41)
    }
  })
}

///|
// Validate the literal header before either exact-sized payload allocation.
// This pure private decoder is independently exercised with malformed headers.
fn journal_row_header(header : Bytes) -> Result[(Int32, Int32, Int64), Int32] {
  if header.length() != 16 {
    return Err(-41)
  }
  let mut key_length = 0
  let mut body_length = 0
  let mut revision = 0L
  for index in 0..<4 {
    key_length = key_length | (header[index].to_int() << (8 * index))
    body_length = body_length | (header[4 + index].to_int() << (8 * index))
  }
  for index in 0..<8 {
    revision = revision | (header[8 + index].to_int().to_int64() << (8 * index))
  }
  if key_length <= 0 ||
    key_length > 4096 ||
    body_length < 0 ||
    body_length > 262144 ||
    revision < 0L {
    return Err(-41)
  }
  Ok((key_length, body_length, revision))
}

///|
/// Shared physical transfer for an original scoped namespace-reader loan.
/// The owning caller supplies its existing typed current fence before/after
/// every query. This transfer cannot issue scope, completeness or permission.
fn physical_journal_row(
  physical : Int32,
  current : () -> Result[Unit, Int32],
  mode : Int32,
  table_name : String,
  key : String,
  expected_body_length~ : Int32? = None,
  maximum_body_length~ : Int32? = None,
  expected_successor_lengths~ : (Int64, Int32, Int32)? = None,
) -> Result[@host.ClientJournalPhysicalRow?, Int32] {
  match current() {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  let namespace_bytes = @utf8.encode(table_name)
  let key_bytes = @utf8.encode(key)
  if namespace_bytes.length() > 4096 || key_bytes.length() > 4096 {
    return Err(-41)
  }
  // The original current/journal ticket's physical-copy reservation includes
  // a separate 64-byte header/control envelope before this allocation. The
  // existing fixed VM and row reservations still own the exact-sized fields.
  // This replaces the old input list, fields Array and two tuple staging loop;
  // none of that removed staging is needed to fund the new header.
  let header : FixedArray[Byte] = FixedArray::make(16, 0)
  let code = physical_journal_query_header(
    physical,
    mode,
    namespace_bytes,
    namespace_bytes.length(),
    key_bytes,
    key_bytes.length(),
    header,
  )
  finish_physical_journal_row(
    physical,
    current,
    code,
    header,
    expected_body_length~,
    maximum_body_length~,
    expected_successor_lengths~,
  )
}

///|
fn finish_physical_journal_row(
  physical : Int32,
  current : () -> Result[Unit, Int32],
  code : Int32,
  header : FixedArray[Byte],
  expected_body_length~ : Int32? = None,
  maximum_body_length~ : Int32? = None,
  expected_successor_lengths~ : (Int64, Int32, Int32)? = None,
) -> Result[@host.ClientJournalPhysicalRow?, Int32] {
  if code == 1 {
    return current().map(_ => None)
  }
  if code != 0 {
    return Err(-41)
  }
  let (key_length, body_length, revision) = match
    journal_row_header(header.unsafe_reinterpret_as_bytes()) {
    Ok(fields) => fields
    Err(code) => return Err(code)
  }
  if (expected_body_length is Some(expected) && expected != body_length) ||
    (maximum_body_length is Some(maximum) && body_length > maximum) {
    return Err(-41)
  }
  if expected_successor_lengths is Some((before, original, successor)) &&
    !((revision == before && body_length == original) ||
    (revision == before + 1L && body_length == successor)) {
    return Err(-41)
  }
  let actual_key : FixedArray[Byte] = FixedArray::make(key_length, 0)
  let body : FixedArray[Byte] = FixedArray::make(body_length, 0)
  if physical_journal_copy_row(
      physical, actual_key, key_length, body, body_length,
    ) !=
    0 {
    return Err(-41)
  }
  let actual_key = @utf8.decode(actual_key.unsafe_reinterpret_as_bytes()) catch {
    _ => return Err(-41)
  }
  let body = body.unsafe_reinterpret_as_bytes()
  match current() {
    Ok(_) => ()
    Err(code) => return Err(code)
  }
  Ok(Some({ key: actual_key, body, revision, }))
}

///|
/// Reserve the physical query/decoder holding before allocating/calling it.
/// The original material's input borrow owns the Reference and checked rows.
pub fn reserve_journal_observation(
  nonce : Int64,
  material : Int32,
  configuration : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.materials.get(material) is Some(parent) &&
    parent.produced &&
    (
      parent.submission is Some({ rows: Some(_), .. }) ||
      parent.submission is Some({ journal_candidate: Some(Retained(_, _)), .. }) ||
      parent.submission
      is Some({ journal_candidate: Some(RetainedFile(_, _, _)), .. })
    ) &&
    value.run_configurations.contains(configuration) else {
    return -2
  }
  // Explicit transport retirement leaves the nominal saved rows/input alive.
  // A full-close attempt or missing parent cannot issue a new child.
  if value.closing || value.runtime_closing || parent.closing {
    return -5
  }
  if physical_ticket <= 0 ||
    value.next_handle == 2147483647 ||
    value.copies.values().any(pair => pair.1 == physical_ticket) ||
    value.workspaces.values().any(pair => pair.0 == physical_ticket) ||
    value.native_commands
    .values()
    .any(command => command.physical_ticket == physical_ticket) ||
    value.result_chunks
    .values()
    .any(chunk => chunk.physical_ticket == physical_ticket) {
    return -3
  }
  // The canonical saved-admission writer bounds this output at 4096 bytes.
  // The separate physical allowance still covers the original Journal rows.
  let slot = match
    @buffers.reserve_output_buffer(value.pool, 4096, physical_copy_bytes, () => {
      physical_input_cleanup(physical_ticket) == 0
    }) {
    Ok(value) => value
    Err(issue) => return issue_code(issue)
  }
  let handle = value.next_handle
  value.journal_observations[handle] = {
    material,
    configuration,
    physical: physical_ticket,
    slot,
    invoked: false,
    closing: false,
    outcome: None,
    admission_produced: false,
  }
  value.copies[handle] = (slot, physical_ticket)
  value.next_handle += 1
  handle
}

///|
/// Core chooses each query and validates the same original saved snapshot.
/// Completion here is inspection only; physical COMMIT/Store ACK is separate.
pub fn inspect_journal_observation(nonce : Int64, handle : Int32) -> Int32 {
  if selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    value.materials.get(child.material)
    is Some(
      {
        submission: Some({ journal_candidate: Some(RetainedFile(_, _, _)), .. }),
        ..
      },
    ) {
    return inspect_sdk_whole_file_journal_observation(value, handle, child)
  }
  if selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    value.materials.get(child.material)
    is Some({ submission: Some({ effect: true, .. }), .. }) {
    return inspect_mock_effect_journal_observation(value, handle, child)
  }
  guard selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    value.materials.get(child.material) is Some(material) &&
    material.submission is Some(submission) &&
    submission.rows is Some(rows) &&
    value.runs.get(material.run) is Some(record) &&
    record.outcome is Some(Ok(plan)) &&
    value.preparations.get(record.preparation)
    is Some({ kind: preparation_kind, submitted: Some(original), .. }) else {
    return -2
  }
  if child.invoked {
    return -33
  }
  match journal_current(value, child, plan) {
    Ok(_) => ()
    Err(code) => return code
  }
  child.invoked = true
  let frame = open_journal_decode_frame(
    value,
    handle,
    child,
    @host.client_request_scope_cid(@local_run.local_run_request(plan)),
  )
  let inspect_run = row => {
    match frame {
      None => submission_append_run_inspection(row)
      Some(frame) => journal_decode_run_inspection(value, child, frame, row)
    }
  }
  let configuration = value.run_configurations.get(child.configuration)
  let selected_sdk = configuration is Some({ sdk: Some(_), .. }) &&
    record.configuration == child.configuration
  let first = selected_sdk &&
    material.output_closed &&
    submission.sdk_wire is Some(_) &&
    submission.current_configuration == child.configuration &&
    !submission.first_journal_observed &&
    preparation_kind == 3 &&
    !submission.portable_model &&
    record.restoration is None &&
    record.sdk_submission is Some(_) &&
    !record.physical_start_reserved &&
    !record.source_free_compute_reserved
  let observe = (check : () -> Result[Unit, Int32]) => {
    let read = (table, key) => {
      physical_journal_row(child.physical, check, 1, table, key)
    }
    let observed = if selected_sdk {
      if physical_journal_schema(child.physical) != 1 {
        Err(@local_run.Inspection(-41))
      } else if first {
        @local_run.read_local_first_saved_submission(
          rows, plan, original, read, inspect_run, -31,
        )
      } else {
        @local_run.read_local_current_saved_submission(
          rows,
          plan,
          original,
          read,
          inspect_run,
          -31,
          require_claimed=record.restoration is None &&
            record.source_free_compute_reserved &&
            record.sdk_submission is Some(_),
        )
      }
    } else {
      let scan = (table, cursor) => {
        physical_journal_row(child.physical, check, 0, table, cursor)
      }
      let cancellation = () => submission_cancellation_inventory(scan, read)
      @local_run.inspect_local_saved_submission(
        rows, plan, original, 1024, scan, read, inspect_run, cancellation, -31,
      )
    }
    observed.map_err(issue => {
      match issue {
        Inspection(code) => code
        UnresolvedHistory => -43
        NotAdmitted => -44
        Rows(_) => -31
      }
    })
  }
  let check = () => journal_current(value, child, plan)
  let outcome = if selected_sdk &&
    preparation_kind == 3 &&
    record.restoration is None &&
    !submission.portable_model &&
    configuration is Some(current) &&
    current.mock_project is None &&
    current.local_project is None &&
    configuration_host_current(value, current) is Some(scope) &&
    scope.journal_reader is Some(_) {
    // Take one original physical Read for the complete Common admission.
    // The actual return checks the same scope again before keeping any rows.
    let custody = () => {
      guard value.journal_observations.get(handle) is Some(retained) &&
        physical_equal(retained, child) &&
        value.run_configurations.get(child.configuration)
        is Some(retained_configuration) &&
        physical_equal(retained_configuration, current) else {
        return Err(-41)
      }
      journal_observation_authority(value, child, plan)
    }
    with_sdk_original_journal_read(
      scope,
      check,
      (current, _, _) => observe(current),
      custody~,
    )
  } else {
    observe(check)
  }
  let outcome = match journal_current(value, child, plan) {
    Ok(_) => outcome
    Err(code) => Err(code)
  }
  let keep_selected = outcome is Ok(_)
  let retained_frame = match frame {
    None => None
    Some(frame) => {
      let code = dispose_journal_decode_rows(value, frame, keep_selected)
      if code != 0 {
        // The original inspection failure stays primary; all exact pending
        // tokens remain reachable under this child's normal cleanup.
        let outcome = match outcome {
          Err(original) => Err(original)
          Ok(_) => Err(code)
        }
        child.outcome = Some(Observed(outcome, Some(frame)))
        return match outcome {
          Ok(_) => 0
          Err(code) => code
        }
      }
      if frame.selected is Some(_) {
        // All foreign cells have retired; the selected pure result and its
        // distinct fresh row copy now belong to this SAME child's outcome.
        guard journal_decode_frame_capacity() is Some(retention) &&
          @resources.shrink_capacity_reservation(
            value.root,
            frame.capacity,
            retention,
            0L,
          )
          is Ok(_) else {
          child.outcome = Some(Observed(Err(-4), Some(frame)))
          return -4
        }
        Some(frame)
      } else {
        match @resources.settle_capacity(value.root, frame.capacity) {
          Err(_) => {
            let failure = match outcome {
              Err(original) => original
              Ok(_) => -4
            }
            child.outcome = Some(Observed(Err(failure), Some(frame)))
            return failure
          }
          Ok(_) => None
        }
      }
    }
  }
  if first && outcome is Ok(_) {
    submission.first_journal_observed = true
  }
  child.outcome = Some(Observed(outcome, retained_frame))
  match outcome {
    Ok(_) => 0
    Err(code) => code
  }
}

///|
pub fn journal_observation_revision(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    !child.closing &&
    child.outcome is Some(Observed(Ok(observed), _)) &&
    value.materials.get(child.material) is Some(material) &&
    material.submission is Some({ rows: Some(rows), .. }) &&
    value.runs.get(material.run) is Some(record) &&
    record.outcome is Some(Ok(plan)) &&
    value.preparations.get(record.preparation)
    is Some({ submitted: Some(original), .. }) &&
    journal_current(value, child, plan) is Ok(_) else {
    return -1L
  }
  match
    @local_run.local_saved_submission_revisions(observed, rows, plan, original) {
    Ok((admission, run, submission)) =>
      match field {
        0 => admission
        1 => run
        2 => submission
        _ => -1L
      }
    Err(_) => -1L
  }
}

///|
/// Produce the saved Owner admission under the original current/snapshot
/// frame. Cached output still requires current validation on every read.
pub fn journal_admission_length(nonce : Int64, handle : Int32) -> Int32 {
  if selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    value.materials.get(child.material)
    is Some(
      {
        submission: Some({ journal_candidate: Some(RetainedFile(_, _, _)), .. }),
        ..
      },
    ) {
    if child.closing {
      return -5
    }
    guard child.admission_produced else { return -33 }
    let original = match
      sdk_whole_file_journal_observation_original(value, child) {
      Err(code) => return code
      Ok(selected) => selected
    }
    match
      sdk_whole_file_journal_observation_current(value, handle, child, original) {
      Err(code) => return code
      Ok(_) =>
        return @buffers.buffer_length(value.pool, child.slot).unwrap_or(-33)
    }
  }
  if selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    value.materials.get(child.material)
    is Some({ submission: Some({ effect: true, .. }), .. }) {
    if child.closing {
      return -5
    }
    guard child.admission_produced else { return -33 }
    match
      mock_effect_journal_observation_original(
        value,
        child.material,
        child.configuration,
      ) {
      Err(code) => return code
      Ok(original) => {
        let code = mock_effect_journal_observation_current(
          value,
          child.material,
          child.configuration,
          child.physical,
          original,
        )
        if code != 0 {
          return code
        }
        return @buffers.buffer_length(value.pool, child.slot).unwrap_or(-33)
      }
    }
  }
  guard selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) &&
    !child.closing &&
    child.outcome is Some(Observed(Ok(observed), _)) &&
    value.materials.get(child.material) is Some(material) &&
    material.submission is Some({ rows: Some(rows), .. }) &&
    value.runs.get(material.run) is Some(record) &&
    record.outcome is Some(Ok(plan)) &&
    value.preparations.get(record.preparation)
    is Some({ submitted: Some(original), .. }) else {
    return -2
  }
  match journal_current(value, child, plan) {
    Ok(_) => ()
    Err(code) => return code
  }
  if !child.admission_produced {
    let wire = match
      @local_run.local_saved_submission_admission_wire(
        observed, rows, plan, original,
      ) {
      Ok(wire) => wire
      Err(UnrepresentableRevision) => return -45
      Err(_) => return -31
    }
    let code = status(
      @buffers.supply_buffer_output(value.pool, child.slot, @utf8.encode(wire)),
    )
    if code != 0 {
      return code
    }
    child.admission_produced = true
  }
  match journal_current(value, child, plan) {
    Ok(_) => ()
    Err(code) => return code
  }
  @buffers.buffer_length(value.pool, child.slot).unwrap_or(-33)
}

///|
// A close debt contains NO successful T payload. The same function is used
// for the actual saved observation; returning ends its temporary payload loan
// before the caller may settle selected backing. It grants no operation.
fn[T] journal_close_payload(
  observed : Result[T, Int32],
  frame : StoredJournalDecodeFrame,
) -> StoredJournalObservationOutcome {
  frame.active = false
  match observed {
    Err(issue) => frame.issue = issue
    Ok(_) => ()
  }
  Decoding(frame)
}

///|
fn begin_journal_observation_close(child : StoredJournalObservation) -> Unit {
  child.closing = true
  match child.outcome {
    Some(Observed(observed, Some(frame))) =>
      child.outcome = Some(journal_close_payload(observed, frame))
    Some(Observed(Ok(_), None)) => child.outcome = None
    Some(Decoding(frame)) => frame.active = false
    _ => ()
  }
  // No successful snapshot remains in the child, or in this helper's stack
  // after return. Exact pending tokens/original error remain in the frame.
}

///|
// Drop the actual frame while its SAME controller token still covers it.
// No frame reference escapes this helper's return; pending close then owns
// only the existing token/scalar debt phase, never an unfunded controller.
fn prepare_journal_observation_close(
  value : Instance,
  child : StoredJournalObservation,
) -> Int32 {
  begin_journal_observation_close(child)
  match child.outcome {
    Some(Decoding(frame)) => {
      let code = dispose_journal_decode_rows(value, frame, false)
      if code != 0 {
        return code
      }
      child.outcome = Some(ReservingDecode(frame.capacity, frame.issue))
      0
    }
    Some(Observed(_, Some(_))) => -4
    _ => 0
  }
}

///|
fn settle_journal_observation_close_capacity(
  value : Instance,
  child : StoredJournalObservation,
) -> Int32 {
  match child.outcome {
    Some(ReservingDecode(capacity, issue)) => {
      let code = settle_journal_decode_original(value, capacity)
      if code != 0 {
        return code
      }
      child.outcome = if issue == 0 {
        None
      } else {
        Some(Observed(Err(issue), None))
      }
      0
    }
    _ => 0
  }
}

///|
pub fn close_journal_observation(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.journal_observations.get(handle) is Some(child) else {
    return -2
  }
  let prepared = prepare_journal_observation_close(value, child)
  if prepared != 0 {
    return prepared
  }
  // The prior helper returned with NO successful payload or frame loan.
  let cleanup = settle_journal_observation_close_capacity(value, child)
  if cleanup != 0 {
    return cleanup
  }
  let result = status(@buffers.close_buffer(value.pool, child.slot))
  if result == 0 {
    child.outcome = None
    value.journal_observations.remove(handle) |> ignore
    value.copies.remove(handle) |> ignore
  }
  result
}
