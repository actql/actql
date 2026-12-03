///|
/// Custody of existing bounded publication Owners, never durable Run state.
/// One reserved output retains the exact Source and all declared Result pins.
priv struct StoredPublication {
  source : Int32
  preflight : Int32
  file : StoredFilePublicationCapture?
  saved_effect : StoredSavedEffectPublicationPreflight?
  mut saved_effect_state_attempted : Bool
  mut saved_effect_commit_capacity : @resources.CapacityReservation?
  borrow : Result[@buffers.BufferBorrow, @buffers.BufferIssue]
  slot : @buffers.BufferSlot
  mut results : Array[Int32]
  publications : Array[@local_run.LocalResultPublication]
  snapshots : Array[@publication.CapturedResultSnapshot]
  mut snapshot : @host.PublicationOutputSnapshotPreparation?
  mut capture : @publication.CapturedRunIssuancePreparation?
  mut manifest : @local_run.LocalRunManifest?
  mut receipt : @publication.PublicationContract?
  mut captured : @publication.PublicationContract?
  mut index : Int32
  mut max_work : Int64
  mut max_workspace : Int32
  mut work : Int64
  mut progress : (Bool, Int32)?
  mut invoked : Bool
  mut prepared : Bool
  mut pending : Bool
  mut failed : Bool
  mut closing : Bool
  mut produced : Bool
  mut output_closed : Bool
  mut commit_input : Int32?
  mut commit_borrow : @buffers.BufferBorrow?
  mut commit : @publication.PublicationCommitPreparation?
  mut commit_view : @publication.PublicationCommitReadView?
  mut commit_index : @publication.PublicationContract?
  mut commit_progress : (Bool, Int32)?
  mut commit_failed : Bool
  mut commit_finished : Bool
  mut observation_input : Int32?
  mut observation_borrow : @buffers.BufferBorrow?
  mut observation_exact : Bool
  mut observation_publisher : Int32?
  mut observation : PublicationCommitObservation?
  mut observation_progress : (Bool, Int32)?
  mut observation_index : @publication.PublicationContract?
  mut observation_failed : Bool
  mut observation_checked : Bool
  mut observation_closing : Bool
  mut lookup_input : Int32?
  mut lookup_borrow : @buffers.BufferBorrow?
  mut lookup_publisher : Int32?
  mut lookup_index : @publication.PublicationContract?
  mut lookup_identity : String?
  mut lookup_failed : Bool
  mut lookup_closing : Bool
}

///|
fn stored_publication_output(
  source : Int32,
  preflight : Int32,
  file : StoredFilePublicationCapture?,
  saved_effect~ : StoredSavedEffectPublicationPreflight? = None,
  borrow : Result[@buffers.BufferBorrow, @buffers.BufferIssue],
  slot : @buffers.BufferSlot,
) -> StoredPublication {
  {
    source,
    preflight,
    file,
    saved_effect,
    saved_effect_state_attempted: false,
    saved_effect_commit_capacity: None,
    borrow,
    slot,
    results: [],
    publications: [],
    snapshots: [],
    snapshot: None,
    capture: None,
    manifest: None,
    receipt: None,
    captured: None,
    index: 0,
    max_work: 0L,
    max_workspace: 0,
    work: 0L,
    progress: None,
    invoked: false,
    prepared: false,
    pending: false,
    failed: false,
    closing: false,
    produced: false,
    output_closed: false,
    commit_input: None,
    commit_borrow: None,
    commit: None,
    commit_view: None,
    commit_index: None,
    commit_progress: None,
    commit_failed: false,
    commit_finished: false,
    observation_input: None,
    observation_borrow: None,
    observation_exact: false,
    observation_publisher: None,
    observation: None,
    observation_progress: None,
    observation_index: None,
    observation_failed: false,
    observation_checked: false,
    observation_closing: false,
    lookup_input: None,
    lookup_borrow: None,
    lookup_publisher: None,
    lookup_index: None,
    lookup_identity: None,
    lookup_failed: false,
    lookup_closing: false,
  }
}

///|
// Model uses its retained semantic preflight and commit projection.
fn publication_has_model_source(value : Instance, source : Int32) -> Bool {
  value.run_invocations.get(source)
  is Some({ model_issuance: Some({ binding: Some(_), .. }), .. })
}

///|
pub fn reserve_publication(
  nonce : Int64,
  source : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.copies.get(input) is Some((input_slot, physical)) else {
    return -2
  }
  let (preflight, file, saved_effect) = if value.run_invocations.get(source)
    is Some(
      { closing: false, produced: true, invocation: Some(_), compute, .. },
    ) {
    guard compute_publication_preflight(value, compute)
      is Some((preflight, prepared)) &&
      prepared.origin
      is ComputePublicationPreflight(
        { source: original, prepared: Some(_), .. },
      ) &&
      original == source &&
      !prepared.closing &&
      prepared.produced else {
      return -2
    }
    (preflight, None, None)
  } else if value.submissions.get(source)
    is Some({ append_plan: EffectFileCompletion(_), .. }) {
    guard select_saved_effect_publication(value, source)
      is Some((preflight, original)) else {
      return -2
    }
    if value.publications.values().any(child => child.preflight == preflight) {
      return -3
    }
    (preflight, None, Some(original))
  } else {
    guard select_sdk_file_publication_capture(value, source)
      is Some((preflight, original)) else {
      return -2
    }
    if original.capture_started ||
      value.publications.values().any(child => child.preflight == preflight) {
      return -3
    }
    (
      preflight,
      Some({
        original,
        results: [],
        manifest: None,
        capacity: None,
        retained: 0L,
        execution: 0L,
        state_export: None,
      }),
      None,
    )
  }
  if value.closing || value.runtime_closing {
    return -5
  }
  if physical_ticket <= 0 ||
    value.next_handle == 2147483647 ||
    value.copies.values().any(pair => pair.1 == physical_ticket) ||
    value.native_commands
    .values()
    .any(command => command.physical_ticket == physical_ticket) ||
    value.result_chunks
    .values()
    .any(chunk => chunk.physical_ticket == physical_ticket) ||
    value.workspaces.values().any(pair => pair.0 == physical_ticket) {
    return -3
  }
  // These captures expose retained contracts through the commit projection.
  // Their output slot only owns the physical cleanup callback.
  let wire_limit = if file is Some(_) ||
    saved_effect is Some(_) ||
    publication_has_model_source(value, source) {
    0
  } else {
    1048576
  }
  let slot = match
    @buffers.reserve_output_buffer(
      value.pool,
      wire_limit,
      physical_copy_bytes,
      () => physical_input_cleanup(physical_ticket) == 0,
    ) {
    Ok(slot) => slot
    Err(issue) => return issue_code(issue)
  }
  let handle = value.next_handle
  let borrow = @buffers.borrow_buffer(value.pool, input_slot, () => {
    physical_reader_stop(physical, handle) == 0
  })
  value.publications[handle] = stored_publication_output(
    source,
    preflight,
    file,
    borrow,
    slot,
    saved_effect~,
  )
  value.copies[handle] = (slot, physical_ticket)
  value.next_handle += 1
  handle
}

///|
fn publication_current(
  value : Instance,
  record : StoredPublication,
  account : @authorization.AdmittedAccountConfiguration,
  pending_confirmation~ : Bool = false,
) -> Bool {
  if record.file is Some(file) {
    return !pending_confirmation &&
      sdk_file_capture_publication_current(value, record, file, account) == 0
  }
  if record.saved_effect is Some(effect) {
    return (pending_confirmation || !record.closing) &&
      saved_effect_publication_preflight_current(value, effect, account) == 0
  }
  guard value.run_invocations.get(record.source) is Some(source) &&
    value.computes.get(source.compute) is Some(compute) &&
    value.publication_preflights.get(record.preflight) is Some(preflight) &&
    preflight.origin
    is ComputePublicationPreflight({ source: original_source, .. }) &&
    original_source == record.source &&
    stored_preflight_current(value, preflight, account, pending_confirmation~) else {
    return false
  }
  if !pending_confirmation && (source.closing || compute.closing) {
    return false
  }
  for result in record.results {
    guard value.result_exports.get(result) is Some(output) &&
      output.issue is None else {
      return false
    }
    if !pending_confirmation && output.closing {
      return false
    }
  }
  for publication in record.publications {
    if @local_run.validate_local_result_publication_current(
        publication, account,
      )
      is Err(_) {
      return false
    }
  }
  true
}

///|
pub fn prepare_resolved_effect_publication(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) &&
    record.saved_effect is Some(effect) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  prepare_saved_effect_publication(value, record, effect, current.account)
}

///|
fn prepare_wait_publication_capture(
  value : Instance,
  record : StoredPublication,
  current : StoredRunConfiguration,
) -> Int32 {
  if record.file is Some(file) {
    return prepare_sdk_file_publication_capture(
      value,
      record,
      file,
      current.account,
    )
  }
  guard value.run_invocations.get(record.source)
    is Some({ closing: false, invocation: Some(_), compute, .. }) &&
    value.computes.get(compute) is Some({ closing: false, host: Some(_), .. }) &&
    value.publication_preflights.get(record.preflight)
    is Some(
      {
        closing: false,
        origin: ComputePublicationPreflight({ prepared: Some(preflight), .. }),
        ..
      },
    ) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if record.prepared {
    return if publication_current(value, record, current.account) {
      0
    } else {
      -32
    }
  }
  if record.invoked {
    return -33
  }
  record.invoked = true
  let borrow = match record.borrow {
    Ok(borrow) => borrow
    Err(issue) => return issue_code(issue)
  }
  guard input_cursor(value, borrow.slot) is Some(cursor) else { return -31 }
  let (results, max_work, max_workspace) = match
    publication_capture_input(value, cursor) {
    Ok(value) => value
    Err(code) => return code
  }
  if results.length() != @local_run.local_publication_preflight_count(preflight) {
    return -2
  }
  if @local_run.validate_local_publication_preflight_current(
      preflight,
      current.account,
    )
    is Err(_) {
    return -32
  }
  let handles : Array[Int32] = []
  for result in results {
    guard @decode.int32(result) is Ok(result_handle) &&
      !handles.contains(result_handle) &&
      value.result_exports.get(result_handle)
      is Some(
        {
          origin: TaskResult(task),
          stream: Some(_),
          ended: true,
          closing: false,
          pending: false,
          issue: None,
          ..
        },
      ) &&
      value.tasks.get(task) is Some({ compute: result_compute, .. }) &&
      result_compute == compute else {
      return -2
    }
    handles.push(result_handle)
  }
  // Retain every original parent before an Owner call can trap.
  record.results = handles
  record.max_work = max_work.to_int64()
  record.max_workspace = max_workspace
  record.pending = true
  for index, result in handles {
    let parent = value.result_exports.get(result).unwrap()
    let stream = parent.stream.unwrap()
    let issued = match parent.publication {
      Some(publication) =>
        @local_run.reuse_local_preflight_result_publication(
          preflight,
          index,
          publication,
          stream,
          current.account,
        )
      None =>
        @local_run.issue_local_preflight_result_publication(
          preflight,
          index,
          stream,
          current.account,
          1048576,
          100000,
          64,
        )
    }
    match issued {
      Ok(publication) => {
        parent.publication = Some(publication)
        record.publications.push(publication)
      }
      Err(_) => {
        record.failed = true
        record.pending = false
        return -32
      }
    }
  }
  record.pending = false
  record.prepared = true
  0
}

///|
fn publication_capture_input(
  value : Instance,
  cursor : @decode.Cursor,
) -> Result[(Array[@decode.Cursor], Int32, Int32), Int32] {
  guard @decode.closed_object(cursor, [
      "results", "max_work", "max_workspace_slots",
    ])
    is Ok(object) &&
    @decode.required(object, "results") is Ok(results_cursor) &&
    @decode.elements(results_cursor) is Ok(results) &&
    results.length() > 0 &&
    results.length() <= value.workspace_slots &&
    required_int32(object, "max_work") is Some(max_work) &&
    max_work > 0 &&
    max_work <= 1000000 &&
    required_int32(object, "max_workspace_slots") is Some(max_workspace) &&
    max_workspace > 0 &&
    max_workspace <= 100000 else {
    return Err(-31)
  }
  Ok((results, max_work, max_workspace))
}

///|
fn advance_publication_owner(
  value : Instance,
  record : StoredPublication,
  account : @authorization.AdmittedAccountConfiguration,
  quantum : Int32,
) -> Result[(Bool, Int32), Int32] {
  if record.file is Some(file) {
    return advance_sdk_file_publication_capture(
      value, record, file, account, quantum,
    )
  }
  // A slice owns one work budget across the retained result snapshots and
  // capture. Finishing a snapshot does not need a new Host read.
  let mut used = 0
  while record.index < record.publications.length() && used < quantum {
    if record.snapshot is None {
      match
        @local_run.start_local_result_publication_snapshot(
          record.publications[record.index],
          account,
          1048576,
          100000,
          64,
        ) {
        Ok(snapshot) => record.snapshot = Some(snapshot)
        Err(_) => return Err(-32)
      }
    }
    let snapshot = record.snapshot.unwrap()
    let (done, work) = match snapshot.advance(quantum - used) {
      Ok(progress) => progress
      Err(_) => return Err(-32)
    }
    if work < 0 || work > quantum - used {
      return Err(-33)
    }
    used += work
    if !done {
      return Ok((false, used))
    }
    match snapshot.finish() {
      Ok(snapshot) => record.snapshots.push(snapshot)
      Err(_) => return Err(-32)
    }
    record.snapshot = None
    record.index += 1
  }
  if used == quantum {
    return Ok((false, used))
  }
  if record.capture is None {
    guard value.run_invocations.get(record.source)
      is Some({ invocation: Some(invocation), compute, .. }) &&
      value.computes.get(compute) is Some(compute) &&
      compute.host is Some(host) &&
      stored_compute_original_run(value, compute)
      is Some({ normalization: Some(normalization), .. }) else {
      return Err(-32)
    }
    let manifest = match
      @local_run.issue_local_run_manifest(
        host,
        invocation,
        record.publications,
        account,
        1048576,
        100000,
        64,
      ) {
      Ok(manifest) => manifest
      Err(_) => return Err(-32)
    }
    record.manifest = Some(manifest)
    match
      @local_run.start_local_run_capture(
        manifest,
        normalization,
        record.snapshots,
        account,
        1048576,
        100000,
        64,
        record.max_workspace,
      ) {
      Ok((capture, receipt)) => {
        record.receipt = Some(receipt)
        record.capture = Some(capture)
      }
      Err(_) => return Err(-32)
    }
  }
  record.capture
  .unwrap()
  .advance(quantum - used)
  .map(progress => (progress.0, used + progress.1))
  .map_err(_ => -32)
}

///|
fn publication_capture_current_status(
  value : Instance,
  record : StoredPublication,
  account : @authorization.AdmittedAccountConfiguration,
) -> Int32 {
  if record.file is Some(file) {
    sdk_file_capture_publication_current(value, record, file, account)
  } else if publication_current(value, record, account) {
    0
  } else {
    -32
  }
}

///|
pub fn advance_wait_publication_capture(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  quantum : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) &&
    record.saved_effect is None &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2L
  }
  if value.closing || record.closing || record.produced {
    return -5L
  }
  if quantum <= 0 || quantum > 8192 {
    return -3L
  }
  if record.pending || record.failed || record.progress is Some((true, _)) {
    return -33L
  }
  if !record.prepared {
    let prepared = prepare_wait_publication_capture(value, record, current)
    if prepared != 0 {
      return prepared.to_int64()
    }
  }
  let checked = publication_capture_current_status(
    value,
    record,
    current.account,
  )
  if checked != 0 {
    return checked.to_int64()
  }
  let remaining = record.max_work - record.work
  if remaining <= 0L {
    record.failed = true
    return -32L
  }
  // File capture keeps its original work bound while sharing the Wait entry.
  let quantum = if record.file is Some(_) {
    Int32::min(quantum, 1024)
  } else {
    quantum
  }
  let quantum = if remaining < quantum.to_int64() {
    remaining.to_int()
  } else {
    quantum
  }
  record.pending = true
  let result = advance_publication_capture(
    value,
    record,
    current.account,
    quantum,
  )
  record.pending = false
  match result {
    Ok((done, work)) => work.to_int64() * 2L + (if done { 1L } else { 0L })
    Err(code) => {
      record.failed = true
      code.to_int64()
    }
  }
}

///|
// Report completion only after finalizing the original capture in this same
// inspected read. The caller releases its read and yields before physical work.
fn advance_publication_capture(
  value : Instance,
  record : StoredPublication,
  account : @authorization.AdmittedAccountConfiguration,
  quantum : Int32,
) -> Result[(Bool, Int32), Int32] {
  let (done, work) = match
    advance_publication_owner(value, record, account, quantum) {
    Ok(progress) => progress
    Err(code) => return Err(code)
  }
  if work < 0 || work > quantum {
    return Err(-33)
  }
  record.work += work.to_int64()
  record.progress = Some((done, work))
  let checked = publication_capture_current_status(value, record, account)
  if checked != 0 {
    return Err(checked)
  }
  if done {
    guard record.capture is Some(capture) &&
      record.receipt is Some(receipt) &&
      stored_publication_manifest_contract(record) is Some(manifest) else {
      return Err(-7)
    }
    let code = finish_publication_capture_output(
      value, record, capture, manifest, receipt, account,
    )
    if code != 0 {
      return Err(code)
    }
  }
  Ok((done, work))
}

///|
/// Total charged work across capture, commit preparation and observation.
pub fn publication_work(nonce : Int64, handle : Int32) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) else {
    return -2L
  }
  record.work
}

///|
fn stored_publication_manifest_contract(
  record : StoredPublication,
) -> @publication.PublicationContract? {
  if record.saved_effect is Some({ prepared: Some(original), .. }) {
    return Some(original.original_evidence().0)
  }
  match record.file {
    Some(file) =>
      file.manifest.map(original => {
        @local_run.local_captured_task_publication_manifest_contract(original)
      })
    None => record.manifest.map(@local_run.local_run_manifest_contract)
  }
}

///|
fn finish_publication_capture_output(
  value : Instance,
  record : StoredPublication,
  capture : @publication.CapturedRunIssuancePreparation,
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  account : @authorization.AdmittedAccountConfiguration,
) -> Int32 {
  match capture.finish() {
    Ok(captured) => record.captured = Some(captured)
    Err(_) => {
      record.failed = true
      return -32
    }
  }
  guard record.captured is Some(captured) else { return -33 }
  let output = if record.file is Some(file) {
    let checked = sdk_file_capture_publication_current(
      value, record, file, account,
    )
    if checked != 0 {
      record.failed = true
      return checked
    }
    b""
  } else if publication_has_model_source(value, record.source) {
    b""
  } else {
    let writer = @encode.writer(1048576, 4, 1) catch {
      _ => {
        record.failed = true
        return -34
      }
    }
    let wire = try {
      @encode.begin_object(writer)
      for
        (name, contract) in [
          ("manifest", manifest),
          ("receipt", receipt),
          ("captured_run", captured),
        ] {
        @encode.key(writer, name)
        @encode.string_value(
          writer,
          @publication.publication_contract_json(contract),
        )
      }
      @encode.end_object(writer)
      @encode.finish(writer)
    } catch {
      _ => {
        record.failed = true
        return -34
      }
    }
    @utf8.encode(wire)
  }
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, output),
  )
  if result == 0 {
    record.produced = true
  } else {
    record.failed = true
  }
  result
}

///|
fn file_publication_output_read_status(
  value : Instance,
  record : StoredPublication,
) -> Int32 {
  if record.file is None && record.saved_effect is None {
    return 0
  }
  if value.closing ||
    value.runtime_closing ||
    record.closing ||
    record.output_closed {
    return -5
  }
  if record.pending || record.failed || !record.produced {
    return -33
  }
  0
}

///|
pub fn publication_length(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) else {
    return -2
  }
  let readable = file_publication_output_read_status(value, record)
  if readable != 0 {
    return readable
  }
  match @buffers.buffer_length(value.pool, record.slot) {
    Some(length) => length
    None => -33
  }
}

///|
/// Release only the completed wire projection. Original Receipt, Captured Run,
/// Result pins, preflight and input borrow remain under their existing Owners.
pub fn retire_publication_output(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) else {
    return -2
  }
  if record.pending ||
    !record.produced ||
    stored_publication_manifest_contract(record) is None ||
    record.receipt is None ||
    record.captured is None {
    return -33
  }
  if record.output_closed {
    return 0
  }
  let code = status(@buffers.close_buffer(value.pool, record.slot))
  if code == 0 {
    record.output_closed = true
    value.copies.remove(handle) |> ignore
  }
  code
}

///|
pub fn close_publication(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(handle) is Some(record) else {
    return -2
  }
  record.closing = true
  if value.payload_requests.values().any(child => child.publication == handle) {
    return -9
  }
  if value.commit_exports.values().any(child => child.publication == handle) {
    return -9
  }
  if value.result_bindings
    .values()
    .any(binding => binding.publication == handle) {
    return -9
  }
  if record.pending {
    return -33
  }
  if record.snapshot is Some(snapshot) {
    snapshot.cancel()
  }
  if record.capture is Some(capture) {
    capture.cancel()
  }
  if record.commit is Some(commit) {
    commit.cancel()
  }
  if record.observation_borrow is Some(borrow) {
    let result = status(@buffers.return_buffer_borrow(value.pool, borrow))
    if result != 0 {
      return result
    }
    record.observation_borrow = None
  }
  if record.lookup_borrow is Some(borrow) {
    let result = status(@buffers.return_buffer_borrow(value.pool, borrow))
    if result != 0 {
      return result
    }
    record.lookup_borrow = None
  }
  if record.commit_borrow is Some(borrow) {
    let result = status(@buffers.return_buffer_borrow(value.pool, borrow))
    if result != 0 {
      return result
    }
    record.commit_borrow = None
  }
  if !record.output_closed {
    let result = status(@buffers.close_buffer(value.pool, record.slot))
    if result != 0 {
      return result
    }
    record.output_closed = true
  }
  let result = match record.borrow {
    Ok(borrow) => status(@buffers.return_buffer_borrow(value.pool, borrow))
    Err(_) => 0
  }
  if result == 0 {
    // All child output use, the original commit input, the parent output and
    // the original Source/input borrow have acknowledged cleanup or stop.
    // A failed physical cleanup above retains this same cancelled view.
    if record.commit is Some(commit) && record.commit_view is Some(view) {
      match commit.release_view(view) {
        Err(_) => return -32
        Ok(_) => ()
      }
      record.commit_view = None
      record.commit = None
    }
    if record.file is Some(file) {
      let retired = retire_sdk_file_publication_capture(record, file)
      if retired != 0 {
        return retired
      }
    }
    if record.saved_effect_commit_capacity is Some(capacity) {
      if @resources.settle_capacity(value.root, capacity) is Err(_) {
        return -4
      }
      record.saved_effect_commit_capacity = None
    }
    value.publications.remove(handle) |> ignore
    value.copies.remove(handle) |> ignore
  }
  result
}
