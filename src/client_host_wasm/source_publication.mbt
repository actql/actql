///|
/// Invocation custody of the exact Compute and original input. Captured Source
/// evidence and source-free invocation retain their distinct original facts.
priv struct StoredRunInvocation {
  compute : Int32
  source_free : Bool
  borrow : Result[@buffers.BufferBorrow, @buffers.BufferIssue]
  slot : @buffers.BufferSlot
  mut preparation : @local_run.LocalSourcePublicationPreparation?
  mut publication : @local_run.LocalSourcePublication?
  mut invocation : @local_run.LocalRunInvocation?
  mut model_issuance : PortableModelInvocation?
  mut observed_at : String?
  mut capture_interval : (String, String)?
  mut invoked : Bool
  mut pending : Bool
  mut closing : Bool
  mut finished : Bool
  mut produced : Bool
  mut output_closed : Bool
  mut progress : (Bool, Int32)?
}

///|
pub fn reserve_source_publication(
  nonce : Int64,
  compute : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.computes.get(compute)
    is Some(
      {
        closing: false,
        outcome: Some(Ok(_)),
        host: Some(_),
        capture: Some(_),
        ..
      },
    ) &&
    value.copies.get(input) is Some((input_slot, physical)) else {
    return -2
  }
  reserve_run_invocation_output(
    value, compute, input_slot, physical, physical_ticket, physical_copy_bytes, false,
  )
}

///|
fn reserve_run_invocation_output(
  value : Instance,
  compute : Int32,
  input_slot : @buffers.BufferSlot,
  physical : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
  source_free : Bool,
) -> Int32 {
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
  let handle = value.next_handle
  // The installed Model's publisher borrows a nominal invocation. It needs
  // a physical close ticket but does not copy execution evidence to Python.
  let limit = if source_free &&
    value.computes.get(compute) is Some({ host: Some(host), .. }) &&
    @local_run.local_compute_model_run(host) is Some(_) {
    0
  } else {
    65536
  }
  let slot = match
    @buffers.reserve_output_buffer(value.pool, limit, physical_copy_bytes, () => {
      physical_input_cleanup(physical_ticket) == 0
    }) {
    Ok(slot) => slot
    Err(issue) => return issue_code(issue)
  }
  let borrow = @buffers.borrow_buffer(value.pool, input_slot, () => {
    physical_reader_stop(physical, handle) == 0
  })
  value.run_invocations[handle] = {
    compute,
    source_free,
    borrow,
    slot,
    preparation: None,
    publication: None,
    invocation: None,
    model_issuance: None,
    observed_at: None,
    capture_interval: None,
    invoked: false,
    pending: false,
    closing: false,
    finished: false,
    produced: false,
    output_closed: false,
    progress: None,
  }
  value.copies[handle] = (slot, physical_ticket)
  value.next_handle += 1
  handle
}

///|
pub fn prepare_source_publication(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.run_invocations.get(handle) is Some(record) &&
    !record.source_free &&
    value.computes.get(record.compute)
    is Some(
      {
        host: Some(host),
        capture: Some(capture),
        origin: Captured(attempt),
        closing: false,
        ..
      },
    ) &&
    value.native_attempts.get(attempt) is Some(original) &&
    !original.closing &&
    value.native_sources.get(original.configuration)
    is Some({ outcome: Some(Ok(configuration)), .. }) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if record.preparation is Some(_) {
    return 0
  }
  if record.invoked {
    return -33
  }
  record.invoked = true
  let borrow = match record.borrow {
    Ok(borrow) => borrow
    Err(issue) => return issue_code(issue)
  }
  guard input_cursor(value, borrow.slot) is Some(cursor) &&
    @decode.closed_object(cursor, [
      "observed_at", "capture_started_at", "capture_completed_at", "max_work", "max_workspace_slots",
    ])
    is Ok(object) &&
    required_text(object, "observed_at") is Some(observed_at) &&
    required_text(object, "capture_started_at") is Some(capture_started_at) &&
    required_text(object, "capture_completed_at") is Some(capture_completed_at) &&
    required_int32(object, "max_work") is Some(max_work) &&
    required_int32(object, "max_workspace_slots") is Some(max_workspace_slots) else {
    return -31
  }
  guard @local_run.local_compute_wasm_publication_limits(host) is Some(limits) else {
    return -4
  }
  record.pending = true
  let preparation = @local_run.prepare_local_source_publication(
    configuration,
    host,
    capture,
    current.account,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    max_work,
    max_workspace_slots,
  )
  record.pending = false
  match preparation {
    Err(_) => -32
    Ok(preparation) => {
      record.preparation = Some(preparation)
      record.observed_at = Some(observed_at)
      record.capture_interval = Some((capture_started_at, capture_completed_at))
      0
    }
  }
}

///|
pub fn advance_source_publication(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.run_invocations.get(handle) is Some(record) &&
    !record.source_free &&
    record.preparation is Some(preparation) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if record.pending || record.finished {
    return -33
  }
  record.pending = true
  let progress = preparation.advance(quantum)
  record.pending = false
  match progress {
    Err(_) => -32
    Ok(progress) => {
      record.progress = Some(progress)
      0
    }
  }
}

///|
pub fn source_publication_progress(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.run_invocations.get(handle) is Some(record) &&
    !record.source_free &&
    record.preparation is Some(preparation) else {
    return -2L
  }
  if field == 2 {
    return preparation.work()
  }
  guard record.progress is Some((done, work)) else { return -33L }
  match field {
    0 => if done { 1L } else { 0L }
    1 => work.to_int64()
    _ => -3L
  }
}

///|
pub fn finish_source_publication(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.run_invocations.get(handle) is Some(record) &&
    !record.source_free &&
    record.preparation is Some(preparation) &&
    record.observed_at is Some(observed_at) &&
    record.capture_interval is Some((capture_started_at, capture_completed_at)) &&
    value.computes.get(record.compute)
    is Some({ host: Some(host), closing: false, .. }) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if record.produced {
    return 0
  }
  if record.pending || record.finished {
    return -33
  }
  guard record.progress is Some((true, _)) else { return -7 }
  record.finished = true
  record.pending = true
  let publication = preparation.finish(current.account, observed_at)
  record.pending = false
  let publication = match publication {
    Ok(publication) => publication
    Err(_) => return -32
  }
  record.publication = Some(publication)
  let invocation = match
    @local_run.issue_local_source_invocation(
      host,
      publication,
      current.account,
      capture_started_at,
      capture_completed_at,
      65536,
      4096,
      64,
    ) {
    Ok(invocation) => invocation
    Err(_) => return -32
  }
  record.invocation = Some(invocation)
  guard record.invocation is Some(invocation) else { return -33 }
  guard record.publication is Some(publication) else { return -33 }
  let logical = @local_run.local_source_publication_logical(publication)
  let evidence = @local_run.local_source_publication_evidence(publication)
  let observation = @local_run.local_run_invocation_observation(invocation)
  let invocation_contract = @local_run.local_run_invocation_contract(invocation)
  let writer = @encode.writer(65536, 5, 1) catch { _ => return -34 }
  let wire = try {
    @encode.begin_object(writer)
    for
      (name, fact) in [
        ("logical", logical),
        ("evidence", evidence),
        ("observation", observation),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, @publication.run_evidence_value_json(fact))
    }
    @encode.key(writer, "invocation")
    @encode.string_value(
      writer,
      @publication.publication_contract_json(invocation_contract),
    )
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return -34
  }
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, @utf8.encode(wire)),
  )
  if result == 0 {
    record.produced = true
  }
  result
}

///|
pub fn source_publication_length(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.run_invocations.get(handle) is Some(record) &&
    !record.source_free else {
    return -2
  }
  run_invocation_length(value, record)
}

///|
fn run_invocation_length(
  value : Instance,
  record : StoredRunInvocation,
) -> Int32 {
  if record.closing || !record.produced {
    return -33
  }
  match @buffers.buffer_length(value.pool, record.slot) {
    Some(length) => length
    None => -33
  }
}

///|
pub fn close_source_publication(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.run_invocations.get(handle) is Some(record) &&
    !record.source_free else {
    return -2
  }
  close_run_invocation(value, handle, record)
}

///|
fn close_run_invocation(
  value : Instance,
  handle : Int32,
  record : StoredRunInvocation,
) -> Int32 {
  record.closing = true
  if record.pending {
    return -33
  }
  if value.publication_preflights
    .values()
    .any(child => {
      child.origin is ComputePublicationPreflight({ source, .. }) &&
      source == handle
    }) ||
    value.publications.values().any(publication => publication.source == handle) {
    return -9
  }
  if record.preparation is Some(preparation) {
    preparation.cancel() |> ignore
  }
  if record.model_issuance is Some(issuance) {
    if !close_portable_model_invocation(issuance) {
      return -9
    }
    record.invocation = None
    record.model_issuance = None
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
    value.run_invocations.remove(handle) |> ignore
    value.copies.remove(handle) |> ignore
  }
  result
}
