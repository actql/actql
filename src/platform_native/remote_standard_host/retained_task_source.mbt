///|
pub(all) enum NativeRemoteRetainedTaskSourceIssue {
  Input(NativeRemoteRetainedTaskInputIssue)
  ForeignConsumer
  ForeignCapture
  Source(NativeRemoteStandardInputFailure)
}

///|
pub(all) struct NativeRemoteRetainedComputeLimits {
  capacity : @connector.FixedComputeCapacity
  input_entries : Int32
  input_name_bytes : Int32
}

///|
pub(all) struct NativeRemotePlacedFileLimits {
  compute : NativeRemoteRetainedComputeLimits
  decoder : NativeRemoteStandardTransferSourceLimits
  cell_entries : Int32
  join_validation : @execution.FixedJoinValidationLimits
}

///|
/// One budget projection for the placed File sender and the retained receiver.
/// The received row count funds decoding. A checked Plan ceiling, when
/// present, remains independent of that count. The receiver additionally
/// reserves its installed engine and the actual manifest's decoder quote.
pub fn native_remote_retained_compute_limits(
  plan_rows : Int32?,
  captured_rows : Int32,
  budget : @remote.RemoteDispatchBudget,
) -> NativeRemotePlacedFileLimits? {
  let rows = plan_rows.unwrap_or(captured_rows)
  if captured_rows < 0 || captured_rows > rows {
    return None
  }
  let (retained, execution) = @remote.remote_dispatch_budget_capacity(budget)
  let template = native_remote_placed_file_decoder_limits(captured_rows, 0)
  let base = native_remote_standard_transfer_source_capacity(template).unwrap()
  if base.retained_bytes > retained || base.execution_bytes > execution {
    return None
  }
  // The same quote owns frame, text and read-copy accounting. With the
  // fixed shape held constant, all three byte limits grow together.
  let unit = native_remote_standard_transfer_source_capacity(
    native_remote_placed_file_decoder_limits(captured_rows, 1),
  ).unwrap()
  let bytes = Int64::min(
    2147483647L,
    Int64::min(
      (retained - base.retained_bytes) /
      (unit.retained_bytes - base.retained_bytes),
      (execution - base.execution_bytes) /
      (unit.execution_bytes - base.execution_bytes),
    ),
  ).to_int()
  let entries = Int64::min(
    2147483647L,
    Int64::min(retained, execution) / native_remote_transfer_source_entry_bytes,
  ).to_int()
  Some({
    compute: native_remote_retained_compute_profile(rows),
    decoder: native_remote_placed_file_decoder_limits(captured_rows, bytes),
    cell_entries: entries,
    join_validation: {
      max_rows: rows,
      max_work: placed_file_join_validation_work(rows, entries),
      max_entries: entries,
    },
  })
}

///|
/// Fund the two input scans and bottom-up merge passes from the admitted row
/// ceiling. The signed Dispatch also funds the key, name and scalar comparison
/// charges through its workspace-entry allowance. Neither allowance depends on
/// the canonical Transfer size. The validator still spends actual work and
/// checks workspace growth, including for variable-width comparison operands.
fn placed_file_join_validation_work(rows : Int32, entries : Int32) -> Int32 {
  let mut run_count = rows
  let mut passes = 0L
  while run_count > 1 {
    run_count = 1 + (run_count - 1) / 2
    passes += 1L
  }
  // Per side: input validation, sort shape and index initialization, the
  // duplicate scan, and one indexed move per merge pass.
  let row_visits = 2L * rows.to_int64() * (5L + passes)
  // Budget both operands in each merge pass and the fixed key resolution,
  // collection and adjacent-key checks outside the sort.
  let comparison_visits = 2L * entries.to_int64() * (3L + passes)
  Int64::min(2147483647L, row_visits + comparison_visits).to_int()
}

///|
/// Use the same finite shape profile for the budget ceiling, the actual
/// manifest decoder, and the receiver's minimum startup quote.
pub fn native_remote_placed_file_decoder_limits(
  rows : Int32,
  bytes : Int32,
) -> NativeRemoteStandardTransferSourceLimits {
  let base = native_remote_retained_consumer_input_limits(0)
  {
    ..base,
    max_rows: rows,
    max_wire_bytes: bytes,
    values: { ..base.values, max_text_bytes: bytes, },
    wire: { ..base.wire, max_bytes: bytes, max_text_bytes: bytes, },
  }
}

///|
/// Both the original transport and its budgeted decoder must admit the
/// complete canonical representation before any placed execution is chosen.
pub fn NativeRemotePlacedFileLimits::accepts_input(
  self : Self,
  canonical_wire_bytes : Int64,
  transfer_limit : Int64,
) -> Bool {
  canonical_wire_bytes >= 0L &&
  canonical_wire_bytes <=
  Int64::min(transfer_limit, self.decoder.max_wire_bytes.to_int64())
}

///|
/// Fixed shape and value limits are independent of a selected row ceiling.
pub fn native_remote_retained_compute_profile(
  max_rows : Int32,
) -> NativeRemoteRetainedComputeLimits {
  {
    capacity: {
      contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
      max_rows,
      max_value_bytes: 10000,
      common_fragment: None,
    },
    input_entries: 100,
    input_name_bytes: 10000,
  }
}

///|
/// Preserve the existing byte and value limits of the retained-row decoder.
pub fn native_remote_retained_consumer_input_limits(
  max_rows : Int32,
) -> NativeRemoteStandardTransferSourceLimits {
  let max_wire_bytes = 1000
  {
    // Every retained row consumes at least one byte of the original Transfer.
    max_rows: Int32::min(max_rows, max_wire_bytes),
    max_wire_bytes,
    max_read_bytes: 65536,
    max_entries: 100,
    max_name_bytes: 10000,
    values: {
      max_nodes: 10000,
      max_text_bytes: 100000,
      max_depth: 10,
      max_work: 200000,
    },
    wire: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
  }
}

///|
/// Attach an already-owned destination borrow to its checked consumer.
/// No reader or reservation is invented here. Pre-admission rejection leaves
/// that borrow with the caller; physical admission failure returns the
/// existing retryable input cleanup owner. The caller pins the reader using
/// the original consumer dispatch identity, including its exact attempt.
/// Success returns a captured source
/// whose close operation returns only this borrow, not either holding.
pub fn acquire_native_remote_retained_task_source(
  input : NativeRemoteRetainedTaskInput,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  dispatch : @remote.DispatchRequest,
  codec : NativeRemoteStandardRowCodec,
  sequence : @query.QuerySequence,
  program : @context.ProgramSourceIdentity,
  limits : NativeRemoteStandardTransferSourceLimits,
  current : NativeRemoteRetainedInputCurrent,
) -> Result[
  NativeRemoteStandardTransferSource,
  NativeRemoteRetainedTaskSourceIssue,
] {
  match
    retained_task_source_semantics(input, dispatch, sequence, program, current) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if @transfer_client.destination_material_use_reader_id(material) !=
    @remote.dispatch_request_identity(dispatch) {
    return Err(Input(ForeignTransfer))
  }
  match
    validate_native_remote_retained_task_input_borrow(input, material, current) {
    Ok(_) => ()
    Err(issue) => return Err(Input(issue))
  }
  let physical = register_native_remote_standard_physical_source(
    input.physical,
    () => {
      validate_native_remote_retained_task_input_borrow(
        input, material, current,
      )
      is Ok(_)
    },
    (max_bytes, emit) => {
      if validate_native_remote_retained_task_input_borrow(
          input, material, current,
        )
        is Err(_) {
        return Err("retained-input-unavailable")
      }
      @transfer_client.stream_destination_material_use(
        material, max_bytes, emit,
      ).map_err(_ => "retained-input-stream")
    },
    () => @transfer_client.release_destination_material_use(material) is Ok(_),
  )
  acquire_native_remote_retained_physical_source(
    input, physical, dispatch, codec, sequence, program, limits, current,
  )
}

///|
fn retained_task_source_semantics(
  input : NativeRemoteRetainedTaskInput,
  dispatch : @remote.DispatchRequest,
  sequence : @query.QuerySequence,
  program : @context.ProgramSourceIdentity,
  current : NativeRemoteRetainedInputCurrent,
) -> Result[Unit, NativeRemoteRetainedTaskSourceIssue] {
  guard native_retained_task_consumer_edge(input, dispatch, current)
    is Some(edge) else {
    return Err(ForeignConsumer)
  }
  if !@publication_host.client_retained_input_capture_owner_matches(
      edge, sequence, program,
    ) {
    return Err(ForeignCapture)
  }
  native_retained_task_input_current(input, current).map_err(issue => {
    Input(issue)
  })
}

///|
/// Registered physical routes share the same checked retained-input admission.
/// The provider owns its exact borrow and physical lifetime; this owner
/// verifies the consumer edge and rechecks trusted authorization around the
/// provisional stream. It neither executes Source nor frees a holding.
fn acquire_native_remote_retained_physical_source(
  input : NativeRemoteRetainedTaskInput,
  physical : NativeRemoteStandardPhysicalSource,
  dispatch : @remote.DispatchRequest,
  codec : NativeRemoteStandardRowCodec,
  sequence : @query.QuerySequence,
  program : @context.ProgramSourceIdentity,
  limits : NativeRemoteStandardTransferSourceLimits,
  current : NativeRemoteRetainedInputCurrent,
) -> Result[
  NativeRemoteStandardTransferSource,
  NativeRemoteRetainedTaskSourceIssue,
] {
  match
    retained_task_source_semantics(input, dispatch, sequence, program, current) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let guarded = register_native_remote_standard_physical_source(
    input.physical,
    () => {
      native_retained_task_input_current(input, current) is Ok(_) &&
      (physical.available)()
    },
    physical.stream,
    physical.release,
  )
  // Preserve the registered provider's binding rather than rebinding a
  // different physical generation under this consumer's input.
  if physical.request_cid != guarded.request_cid ||
    physical.input_binding_cid != guarded.input_binding_cid {
    return Err(ForeignConsumer)
  }
  acquire_native_remote_standard_physical_source(
    input.physical,
    guarded,
    codec,
    sequence,
    program,
    limits,
  ).map_err(issue => Source(issue))
}
