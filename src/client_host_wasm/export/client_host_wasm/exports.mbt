// Scalar exports for the release artifact. The implementation stays in the
// owning package so its white-box targets keep their original link surface.

///|
#export_name("actql_bootstrap_reserve")
pub fn reserve_bootstrap(
  nonce : Int64,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_bootstrap(nonce, input, physical_ticket, physical_copy_bytes)
}

///|
#export_name("actql_bootstrap_produce")
pub fn produce_bootstrap(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_bootstrap(nonce, handle)
}

///|
#export_name("actql_bootstrap_produce_sdk")
pub fn produce_sdk_bootstrap(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_sdk_bootstrap(nonce, handle)
}

///|
#export_name("actql_bootstrap_length")
pub fn bootstrap_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.bootstrap_length(nonce, handle)
}

///|
#export_name("actql_bootstrap_close")
pub fn close_bootstrap(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_bootstrap(nonce, handle)
}

///|
#export_name("actql_buffer_open_live")
pub fn open_live(
  nonce : Int64,
  total_bytes : Int64,
  max_slots : Int32,
  max_wire_bytes : Int32,
) -> Int32 {
  @host.open_live(nonce, total_bytes, max_slots, max_wire_bytes)
}

///|
#export_name("actql_buffer_report_live")
pub fn report_live(nonce : Int64) -> Int32 {
  @host.report_live(nonce)
}

///|
#export_name("actql_buffer_stop_live")
pub fn stop_live(nonce : Int64) -> Int32 {
  @host.stop_live(nonce)
}

///|
#export_name("actql_buffer_open")
pub fn open(
  nonce : Int64,
  total_bytes : Int64,
  max_slots : Int32,
  max_wire_bytes : Int32,
  planning_work : Int32,
  attempts : Int32,
  holdings : Int32,
  transfer_bytes : Int64,
  retained_bytes : Int64,
  execution_bytes : Int64,
  host_capacity_bytes : Int64,
) -> Int32 {
  @host.open(
    nonce, total_bytes, max_slots, max_wire_bytes, planning_work, attempts, holdings,
    transfer_bytes, retained_bytes, execution_bytes, host_capacity_bytes,
  )
}

///|
#export_name("actql_buffer_open_platform")
pub fn open_platform(
  nonce : Int64,
  total_bytes : Int64,
  max_slots : Int32,
  max_wire_bytes : Int32,
  planning_work : Int32,
  attempts : Int32,
  holdings : Int32,
  transfer_bytes : Int64,
  retained_bytes : Int64,
  execution_bytes : Int64,
  host_capacity_bytes : Int64,
) -> Int32 {
  @host.open_platform(
    nonce, total_bytes, max_slots, max_wire_bytes, planning_work, attempts, holdings,
    transfer_bytes, retained_bytes, execution_bytes, host_capacity_bytes,
  )
}

///|
#export_name("actql_buffer_reserve")
pub fn reserve(
  nonce : Int64,
  physical_input : Int32,
  wire_bytes : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve(nonce, physical_input, wire_bytes, physical_copy_bytes)
}

///|
#export_name("actql_buffer_fill")
pub fn fill(
  nonce : Int64,
  handle : Int32,
  start : Int32,
  count : Int32,
) -> Int32 {
  @host.fill(nonce, handle, start, count)
}

///|
#export_name("actql_buffer_fill_block")
pub fn fill_block(
  nonce : Int64,
  handle : Int32,
  start : Int32,
  count : Int32,
) -> Int32 {
  @host.fill_block(nonce, handle, start, count)
}

///|
#export_name("actql_buffer_seal")
pub fn seal(nonce : Int64, handle : Int32) -> Int32 {
  @host.seal(nonce, handle)
}

///|
#export_name("actql_buffer_byte")
pub fn byte(nonce : Int64, handle : Int32, index : Int32) -> Int32 {
  @host.byte(nonce, handle, index)
}

///|
#export_name("actql_buffer_read_packed")
pub fn read_packed(
  nonce : Int64,
  handle : Int32,
  start : Int32,
  count : Int32,
) -> Int64 {
  @host.read_packed(nonce, handle, start, count)
}

///|
#export_name("actql_buffer_read_block")
pub fn read_block(
  nonce : Int64,
  handle : Int32,
  start : Int32,
  length : Int32,
) -> Int32 {
  @host.read_block(nonce, handle, start, length)
}

///|
#export_name("actql_buffer_borrow")
pub fn borrow(nonce : Int64, handle : Int32) -> Int32 {
  @host.borrow(nonce, handle)
}

///|
#export_name("actql_buffer_return")
pub fn return_reader(nonce : Int64, reader : Int32) -> Int32 {
  @host.return_reader(nonce, reader)
}

///|
#export_name("actql_buffer_close")
pub fn close(nonce : Int64, handle : Int32) -> Int32 {
  @host.close(nonce, handle)
}

///|
#export_name("actql_buffer_allocated")
pub fn allocated(nonce : Int64) -> Int64 {
  @host.allocated(nonce)
}

///|
#export_name("actql_buffer_reserved")
pub fn reserved(nonce : Int64) -> Int64 {
  @host.reserved(nonce)
}

///|
#export_name("actql_buffer_close_pool")
pub fn close_pool(nonce : Int64) -> Int32 {
  @host.close_pool(nonce)
}

///|
#export_name("actql_check_reserve")
pub fn reserve_client_check(
  nonce : Int64,
  environment : Int32,
  configuration : Int32,
  input : Int32,
  kind : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_client_check(
    nonce, environment, configuration, input, kind, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_check_current")
pub fn current_client_check(
  nonce : Int64,
  handle : Int32,
  current : Int32,
) -> Int32 {
  @host.current_client_check(nonce, handle, current)
}

///|
#export_name("actql_check_produce")
pub fn produce_client_check(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_client_check(nonce, handle)
}

///|
#export_name("actql_check_length")
pub fn client_check_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.client_check_length(nonce, handle)
}

///|
#export_name("actql_check_close")
pub fn close_client_check(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_client_check(nonce, handle)
}

///|
#export_name("actql_current_reserve")
pub fn reserve_host_current(
  nonce : Int64,
  input : Int32,
  physical_ticket : Int32,
  publication_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_host_current(
    nonce, input, physical_ticket, publication_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_current_bind")
pub fn bind_host_current(nonce : Int64, handle : Int32) -> Int32 {
  @host.bind_host_current(nonce, handle)
}

///|
#export_name("actql_current_validate")
pub fn validate_host_current(nonce : Int64, handle : Int32) -> Int32 {
  @host.validate_host_current(nonce, handle)
}

///|
#export_name("actql_current_enter_read")
pub fn enter_host_current_read(
  nonce : Int64,
  handle : Int32,
  physical_ticket : Int32,
  installation_input : Int32,
  read_mode : Int32,
  reader : Int64,
  device_bits : Int64,
  inode_bits : Int64,
  data_version : Int64,
  returned : Int64,
  writer : Int64,
) -> Int32 {
  @host.enter_host_current_read(
    nonce, handle, physical_ticket, installation_input, read_mode, reader, device_bits,
    inode_bits, data_version, returned, writer,
  )
}

///|
#export_name("actql_current_leave_read")
pub fn leave_host_current_read(
  nonce : Int64,
  handle : Int32,
  physical_ticket : Int32,
  reader : Int64,
) -> Int32 {
  @host.leave_host_current_read(nonce, handle, physical_ticket, reader)
}

///|
#export_name("actql_current_project_authority_scope")
pub fn project_host_authority_scope(nonce : Int64, handle : Int32) -> Int32 {
  @host.project_host_authority_scope(nonce, handle)
}

///|
#export_name("actql_current_close")
pub fn close_host_current(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_host_current(nonce, handle)
}

///|
#export_name("actql_journal_reserve")
pub fn reserve_journal_observation(
  nonce : Int64,
  material : Int32,
  configuration : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_journal_observation(
    nonce, material, configuration, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_journal_inspect")
pub fn inspect_journal_observation(nonce : Int64, handle : Int32) -> Int32 {
  @host.inspect_journal_observation(nonce, handle)
}

///|
#export_name("actql_journal_revision")
pub fn journal_observation_revision(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  @host.journal_observation_revision(nonce, handle, field)
}

///|
#export_name("actql_journal_admission_length")
pub fn journal_admission_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.journal_admission_length(nonce, handle)
}

///|
#export_name("actql_journal_close")
pub fn close_journal_observation(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_journal_observation(nonce, handle)
}

///|
#export_name("actql_task_reserve")
pub fn reserve_managed_task(
  nonce : Int64,
  compute : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.reserve_managed_task(nonce, compute, current_configuration)
}

///|
#export_name("actql_task_prepare_model_dispatch")
pub fn prepare_portable_model_dispatch(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
) -> Int32 {
  @host.prepare_portable_model_dispatch(nonce, handle, clock_input)
}

///|
#export_name("actql_task_stage_model_entry")
pub fn stage_portable_model_entry(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
) -> Int32 {
  @host.stage_portable_model_entry(nonce, handle, clock_input)
}

///|
#export_name("actql_task_model_entry_bound")
pub fn portable_model_entry_bound(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
) -> Int32 {
  @host.portable_model_entry_bound(nonce, handle, compute)
}

///|
#export_name("actql_task_reserve_model_entry")
pub fn reserve_portable_model_entry(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_portable_model_entry(
    nonce, handle, compute, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_task_produce_model_entry")
pub fn produce_portable_model_entry(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
) -> Int32 {
  @host.produce_portable_model_entry(nonce, handle, clock_input, material)
}

///|
#export_name("actql_task_inspect_model_entry")
pub fn inspect_portable_model_entry(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
  kind : Int32,
) -> Int32 {
  @host.inspect_portable_model_entry(nonce, handle, clock_input, material, kind)
}

///|
#export_name("actql_task_finish_model_entry")
pub fn finish_portable_model_entry(
  nonce : Int64,
  handle : Int32,
  material : Int32,
  kind : Int32,
) -> Int32 {
  @host.finish_portable_model_entry(nonce, handle, material, kind)
}

///|
#export_name("actql_task_model_request_bound")
pub fn portable_model_request_bound(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
) -> Int32 {
  @host.portable_model_request_bound(nonce, handle, compute)
}

///|
#export_name("actql_task_reserve_model_request")
pub fn reserve_portable_model_request(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_portable_model_request(
    nonce, handle, compute, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_task_produce_model_request")
pub fn produce_portable_model_request(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
) -> Int32 {
  @host.produce_portable_model_request(nonce, handle, clock_input, material)
}

///|
#export_name("actql_task_check_model_request")
pub fn check_portable_model_request(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
) -> Int32 {
  @host.check_portable_model_request(nonce, handle, clock_input, material)
}

///|
#export_name("actql_task_claim_model_request")
pub fn claim_portable_model_request(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
) -> Int32 {
  @host.claim_portable_model_request(nonce, handle, clock_input, material)
}

///|
#export_name("actql_task_finish_model_request")
pub fn finish_portable_model_request(
  nonce : Int64,
  handle : Int32,
  material : Int32,
  input : Int32,
  http_status : Int32,
) -> Int32 {
  @host.finish_portable_model_request(
    nonce, handle, material, input, http_status,
  )
}

///|
#export_name("actql_task_model_raw_bound")
pub fn portable_model_raw_bound(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
) -> Int32 {
  @host.portable_model_raw_bound(nonce, handle, compute)
}

///|
#export_name("actql_task_reserve_model_raw")
pub fn reserve_portable_model_raw(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_portable_model_raw(
    nonce, handle, compute, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_task_produce_model_raw")
pub fn produce_portable_model_raw(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
) -> Int32 {
  @host.produce_portable_model_raw(nonce, handle, clock_input, material)
}

///|
#export_name("actql_task_model_raw_sealed_bound")
pub fn portable_model_raw_sealed_bound(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
) -> Int32 {
  @host.portable_model_raw_sealed_bound(nonce, handle, compute)
}

///|
#export_name("actql_task_reserve_model_raw_sealed")
pub fn reserve_portable_model_raw_sealed(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_portable_model_raw_sealed(
    nonce, handle, compute, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_task_produce_model_raw_sealed")
pub fn produce_portable_model_raw_sealed(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
  input : Int32,
) -> Int32 {
  @host.produce_portable_model_raw_sealed(
    nonce, handle, clock_input, material, input,
  )
}

///|
#export_name("actql_task_inspect_model_raw_store")
pub fn inspect_portable_model_raw_store(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
  input : Int32,
) -> Int32 {
  @host.inspect_portable_model_raw_store(
    nonce, handle, clock_input, material, input,
  )
}

///|
#export_name("actql_task_finish_model_raw_store")
pub fn finish_portable_model_raw_store(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
  mode : Int32,
) -> Int32 {
  @host.finish_portable_model_raw_store(
    nonce, handle, clock_input, material, mode,
  )
}

///|
#export_name("actql_task_advance_model_response")
pub fn advance_portable_model_response(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_portable_model_response(nonce, handle, clock_input, quantum)
}

///|
#export_name("actql_task_model_settlement_bound")
pub fn portable_model_settlement_bound(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
) -> Int32 {
  @host.portable_model_settlement_bound(nonce, handle, compute)
}

///|
#export_name("actql_task_reserve_model_settlement")
pub fn reserve_portable_model_settlement(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_portable_model_settlement(
    nonce, handle, compute, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_task_advance_model_settlement")
pub fn advance_portable_model_settlement(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_portable_model_settlement(nonce, handle, clock_input, quantum)
}

///|
#export_name("actql_task_produce_model_settlement")
pub fn produce_portable_model_settlement(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
) -> Int32 {
  @host.produce_portable_model_settlement(nonce, handle, clock_input, material)
}

///|
#export_name("actql_task_model_settlement_store_bound")
pub fn portable_model_settlement_store_bound(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
) -> Int32 {
  @host.portable_model_settlement_store_bound(nonce, handle, compute)
}

///|
#export_name("actql_task_reserve_model_settlement_store")
pub fn reserve_portable_model_settlement_store(
  nonce : Int64,
  handle : Int32,
  compute : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_portable_model_settlement_store(
    nonce, handle, compute, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_task_produce_model_settlement_store")
pub fn produce_portable_model_settlement_store(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
  input : Int32,
) -> Int32 {
  @host.produce_portable_model_settlement_store(
    nonce, handle, clock_input, material, input,
  )
}

///|
#export_name("actql_task_inspect_model_settlement_store")
pub fn inspect_portable_model_settlement_store(
  nonce : Int64,
  handle : Int32,
  clock_input : Int32,
  material : Int32,
  mode : Int32,
) -> Int32 {
  @host.inspect_portable_model_settlement_store(
    nonce, handle, clock_input, material, mode,
  )
}

///|
#export_name("actql_task_finish_model_settlement_store")
pub fn finish_portable_model_settlement_store(
  nonce : Int64,
  handle : Int32,
  material : Int32,
  mode : Int32,
) -> Int32 {
  @host.finish_portable_model_settlement_store(nonce, handle, material, mode)
}

///|
#export_name("actql_task_start")
pub fn start_managed_task(nonce : Int64, handle : Int32) -> Int32 {
  @host.start_managed_task(nonce, handle)
}

///|
#export_name("actql_task_started")
pub fn managed_task_started(nonce : Int64, handle : Int32) -> Int32 {
  @host.managed_task_started(nonce, handle)
}

///|
#export_name("actql_task_advance")
pub fn advance_managed_task(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_managed_task(nonce, handle, quantum)
}

///|
#export_name("actql_task_progress")
pub fn managed_task_progress(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  @host.managed_task_progress(nonce, handle, field)
}

///|
#export_name("actql_task_close")
pub fn close_managed_task(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_managed_task(nonce, handle)
}

///|
#export_name("actql_task_feed")
pub fn feed_managed_task(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  @host.feed_managed_task(nonce, handle, quantum)
}

///|
#export_name("actql_task_prepare_finalization")
pub fn prepare_managed_task_finalization(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.prepare_managed_task_finalization(nonce, handle)
}

///|
#export_name("actql_task_advance_finalization")
pub fn advance_managed_task_finalization(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_managed_task_finalization(nonce, handle, quantum)
}

///|
#export_name("actql_task_complete")
pub fn complete_managed_task(nonce : Int64, handle : Int32) -> Int32 {
  @host.complete_managed_task(nonce, handle)
}

///|
#export_name("actql_task_drive")
pub fn advance_managed_task_lifecycle(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_managed_task_lifecycle(nonce, handle, quantum)
}

///|
#export_name("actql_task_inputs_ready")
pub fn managed_task_inputs_ready(nonce : Int64, handle : Int32) -> Int32 {
  @host.managed_task_inputs_ready(nonce, handle)
}

///|
#export_name("actql_task_issue")
pub fn managed_task_issue(nonce : Int64, handle : Int32) -> Int32 {
  @host.managed_task_issue(nonce, handle)
}

///|
#export_name("actql_task_assessment")
pub fn managed_task_assessment(
  nonce : Int64,
  handle : Int32,
  index : Int32,
  field : Int32,
) -> Int64 {
  @host.managed_task_assessment(nonce, handle, index, field)
}

///|
#export_name("actql_task_reserve_next_sdk")
pub fn reserve_next_sdk_task(
  nonce : Int64,
  compute : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.reserve_next_sdk_task(nonce, compute, current_configuration)
}

///|
#export_name("actql_material_reserve")
pub fn reserve_material(
  nonce : Int64,
  run : Int32,
  kind : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_material(nonce, run, kind, physical_ticket, physical_copy_bytes)
}

///|
#export_name("actql_material_reserve_submitted_rows")
pub fn reserve_submitted_rows_material(
  nonce : Int64,
  run : Int32,
  current_configuration : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_submitted_rows_material(
    nonce, run, current_configuration, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_material_validate_submitted_rows")
pub fn validate_submitted_rows_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.validate_submitted_rows_material(nonce, handle)
}

///|
#export_name("actql_material_inspect_run_definition_collision")
pub fn inspect_submitted_run_definition_collision(
  nonce : Int64,
  handle : Int32,
  current_handle : Int32,
) -> Int32 {
  @host.inspect_submitted_run_definition_collision(
    nonce, handle, current_handle,
  )
}

///|
#export_name("actql_material_produce")
pub fn produce_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_material(nonce, handle)
}

///|
#export_name("actql_material_length")
pub fn material_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.material_length(nonce, handle)
}

///|
#export_name("actql_material_close")
pub fn close_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_material(nonce, handle)
}

///|
#export_name("actql_material_retire_output")
pub fn retire_material_output(nonce : Int64, handle : Int32) -> Int32 {
  @host.retire_material_output(nonce, handle)
}

///|
#export_name("actql_source_reserve_attempt")
pub fn reserve_native_attempt(
  nonce : Int64,
  configuration : Int32,
  start : Int32,
  input : Int32,
) -> Int32 {
  @host.reserve_native_attempt(nonce, configuration, start, input)
}

///|
#export_name("actql_source_start")
pub fn start_native_attempt(nonce : Int64, handle : Int32) -> Int32 {
  @host.start_native_attempt(nonce, handle)
}

///|
#export_name("actql_source_started")
pub fn native_attempt_started(nonce : Int64, handle : Int32) -> Int32 {
  @host.native_attempt_started(nonce, handle)
}

///|
#export_name("actql_source_close_attempt")
pub fn close_native_attempt(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_native_attempt(nonce, handle)
}

///|
#export_name("actql_source_reserve_command")
pub fn reserve_native_command(
  nonce : Int64,
  attempt : Int32,
  kind : Int32,
  account_input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_native_command(
    nonce, attempt, kind, account_input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_source_produce_command")
pub fn produce_native_command(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_native_command(nonce, handle)
}

///|
#export_name("actql_source_command_length")
pub fn native_command_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.native_command_length(nonce, handle)
}

///|
#export_name("actql_source_close_command")
pub fn close_native_command(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_native_command(nonce, handle)
}

///|
#export_name("actql_compute_reserve")
pub fn reserve_native_compute(
  nonce : Int64,
  attempt : Int32,
  input : Int32,
) -> Int32 {
  @host.reserve_native_compute(nonce, attempt, input)
}

///|
#export_name("actql_compute_configure")
pub fn configure_native_compute(nonce : Int64, handle : Int32) -> Int32 {
  @host.configure_native_compute(nonce, handle)
}

///|
#export_name("actql_compute_configured")
pub fn native_compute_configured(nonce : Int64, handle : Int32) -> Int32 {
  @host.native_compute_configured(nonce, handle)
}

///|
#export_name("actql_compute_close")
pub fn close_native_compute(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_native_compute(nonce, handle)
}

///|
#export_name("actql_source_accept")
pub fn accept_native_event(
  nonce : Int64,
  handle : Int32,
  kind : Int32,
  input : Int32,
) -> Int32 {
  @host.accept_native_event(nonce, handle, kind, input)
}

///|
#export_name("actql_source_close_event")
pub fn close_native_event(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_native_event(nonce, handle)
}

///|
#export_name("actql_source_completed")
pub fn native_source_completed(nonce : Int64, handle : Int32) -> Int32 {
  @host.native_source_completed(nonce, handle)
}

///|
#export_name("actql_source_reserve_configuration")
pub fn reserve_native_source_configuration(
  nonce : Int64,
  run : Int32,
  input : Int32,
) -> Int32 {
  @host.reserve_native_source_configuration(nonce, run, input)
}

///|
#export_name("actql_source_configure")
pub fn configure_native_source(nonce : Int64, handle : Int32) -> Int32 {
  @host.configure_native_source(nonce, handle)
}

///|
#export_name("actql_source_capacity")
pub fn native_source_capacity(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  @host.native_source_capacity(nonce, handle, field)
}

///|
#export_name("actql_source_configured")
pub fn native_source_configured(nonce : Int64, handle : Int32) -> Int32 {
  @host.native_source_configured(nonce, handle)
}

///|
#export_name("actql_source_configuration_issue")
pub fn native_source_configuration_issue(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.native_source_configuration_issue(nonce, handle)
}

///|
#export_name("actql_source_close_configuration")
pub fn close_native_source_configuration(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.close_native_source_configuration(nonce, handle)
}

///|
#export_name("actql_original_reserve")
pub fn reserve_original_metadata(
  nonce : Int64,
  input : Int32,
  kind : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_original_metadata(
    nonce, input, kind, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_original_produce")
pub fn produce_original_metadata(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_original_metadata(nonce, handle)
}

///|
#export_name("actql_original_length")
pub fn original_metadata_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.original_metadata_length(nonce, handle)
}

///|
#export_name("actql_original_close")
pub fn close_original_metadata(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_original_metadata(nonce, handle)
}

///|
#export_name("actql_payload_allocation_reserve")
pub fn reserve_payload_allocation(
  nonce : Int64,
  parent : Int32,
  kind : Int32,
  physical_ticket : Int32,
  max_wire_bytes : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_allocation(
    nonce, parent, kind, physical_ticket, max_wire_bytes, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_allocation_produce")
pub fn produce_payload_allocation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_allocation(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_allocation_validate")
pub fn validate_payload_allocation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_allocation(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_allocation_begin")
pub fn begin_payload_allocation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.begin_payload_allocation(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_allocation_confirm")
pub fn confirm_payload_allocation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.confirm_payload_allocation(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_allocation_length")
pub fn payload_allocation_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_allocation_length(nonce, handle)
}

///|
#export_name("actql_payload_allocation_close")
pub fn close_payload_allocation(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_allocation(nonce, handle)
}

///|
#export_name("actql_payload_binding_transport_limit")
pub fn payload_binding_transport_limit(nonce : Int64, parent : Int32) -> Int32 {
  @host.payload_binding_transport_limit(nonce, parent)
}

///|
#export_name("actql_payload_binding_reserve")
pub fn reserve_payload_binding(
  nonce : Int64,
  parent : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_binding(
    nonce, parent, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_binding_produce")
pub fn produce_payload_binding(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_binding(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_binding_validate")
pub fn validate_payload_binding(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_binding(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_binding_length")
pub fn payload_binding_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_binding_length(nonce, handle)
}

///|
#export_name("actql_payload_binding_close")
pub fn close_payload_binding(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_binding(nonce, handle)
}

///|
#export_name("actql_payload_request_start_replay")
pub fn start_payload_replay(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.start_payload_replay(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_chunk_reserve")
pub fn reserve_payload_chunk(
  nonce : Int64,
  request : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_chunk(
    nonce, request, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_chunk_produce")
pub fn produce_payload_chunk(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_chunk(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_chunk_validate")
pub fn validate_payload_chunk(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_chunk(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_chunk_length")
pub fn payload_chunk_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_chunk_length(nonce, handle)
}

///|
#export_name("actql_payload_chunk_final")
pub fn payload_chunk_final(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_chunk_final(nonce, handle)
}

///|
#export_name("actql_payload_chunk_close")
pub fn close_payload_chunk(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_chunk(nonce, handle)
}

///|
#export_name("actql_payload_names_reserve")
pub fn reserve_payload_names(
  nonce : Int64,
  parent : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_names(
    nonce, parent, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_names_produce")
pub fn produce_payload_names(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_names(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_names_validate")
pub fn validate_payload_names(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_names(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_names_length")
pub fn payload_names_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_names_length(nonce, handle)
}

///|
#export_name("actql_payload_names_close")
pub fn close_payload_names(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_names(nonce, handle)
}

///|
#export_name("actql_payload_record_reserve")
pub fn reserve_payload_record(
  nonce : Int64,
  request : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_record(
    nonce, request, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_record_produce")
pub fn produce_payload_record(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_record(nonce, handle, current_configuration)
}

///|
#export_name("actql_submission_advance_saved_read")
pub fn advance_saved_read_operation(
  nonce : Int64,
  handle : Int32,
  current : Int32,
  descriptor_ticket : Int32,
  descriptor_copy_bytes : Int64,
) -> Int64 {
  @host.advance_saved_read_operation(
    nonce, handle, current, descriptor_ticket, descriptor_copy_bytes,
  )
}

///|
#export_name("actql_payload_record_validate")
pub fn validate_payload_record(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_record(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_record_begin")
pub fn begin_payload_record(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.begin_payload_record(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_record_confirm")
pub fn confirm_payload_record(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.confirm_payload_record(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_record_length")
pub fn payload_record_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_record_length(nonce, handle)
}

///|
#export_name("actql_payload_record_close")
pub fn close_payload_record(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_record(nonce, handle)
}

///|
#export_name("actql_payload_request_reserve")
pub fn reserve_payload_request(
  nonce : Int64,
  publication : Int32,
  index : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_request(
    nonce, publication, index, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_request_produce")
pub fn produce_payload_request(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_request(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_request_length")
pub fn payload_request_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_request_length(nonce, handle)
}

///|
#export_name("actql_payload_request_close")
pub fn close_payload_request(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_request(nonce, handle)
}

///|
#export_name("actql_payload_reservation_reserve")
pub fn reserve_payload_reservation(
  nonce : Int64,
  parent : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_reservation(
    nonce, parent, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_reservation_produce")
pub fn produce_payload_reservation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_reservation(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_reservation_validate")
pub fn validate_payload_reservation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_reservation(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_reservation_begin")
pub fn begin_payload_reservation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.begin_payload_reservation(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_reservation_confirm")
pub fn confirm_payload_reservation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.confirm_payload_reservation(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_reservation_length")
pub fn payload_reservation_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_reservation_length(nonce, handle)
}

///|
#export_name("actql_payload_reservation_close")
pub fn close_payload_reservation(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_reservation(nonce, handle)
}

///|
#export_name("actql_payload_writing_reserve")
pub fn reserve_payload_writing(
  nonce : Int64,
  parent : Int32,
  kind : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_payload_writing(
    nonce, parent, kind, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_payload_writing_produce")
pub fn produce_payload_writing(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_payload_writing(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_writing_validate")
pub fn validate_payload_writing(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_payload_writing(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_writing_begin")
pub fn begin_payload_writing(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.begin_payload_writing(nonce, handle, current_configuration)
}

///|
#export_name("actql_payload_writing_confirm")
pub fn confirm_payload_writing(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.confirm_payload_writing(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_payload_writing_length")
pub fn payload_writing_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.payload_writing_length(nonce, handle)
}

///|
#export_name("actql_payload_writing_close")
pub fn close_payload_writing(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_payload_writing(nonce, handle)
}

///|
#export_name("actql_run_dispatch_action")
pub fn dispatch_action(
  nonce : Int64,
  run : Int32,
  current_configuration : Int32,
  input : Int32,
) -> Int32 {
  @host.dispatch_action(nonce, run, current_configuration, input)
}

///|
#export_name("actql_run_reserve_physical_start")
pub fn reserve_physical_start(
  nonce : Int64,
  run : Int32,
  current_configuration : Int32,
  input : Int32,
) -> Int32 {
  @host.reserve_physical_start(nonce, run, current_configuration, input)
}

///|
#export_name("actql_run_confirm_physical_start")
pub fn confirm_physical_start(nonce : Int64, handle : Int32) -> Int32 {
  @host.confirm_physical_start(nonce, handle)
}

///|
#export_name("actql_run_physical_start_ready")
pub fn physical_start_ready(nonce : Int64, handle : Int32) -> Int32 {
  @host.physical_start_ready(nonce, handle)
}

///|
#export_name("actql_run_close_physical_start")
pub fn close_physical_start(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_physical_start(nonce, handle)
}

///|
#export_name("actql_program_install_environment")
pub fn install_environment(nonce : Int64, input : Int32) -> Int32 {
  @host.install_environment(nonce, input)
}

///|
#export_name("actql_program_install_source_environment")
pub fn install_source_environment(nonce : Int64, input : Int32) -> Int32 {
  @host.install_source_environment(nonce, input)
}

///|
#export_name("actql_program_reserve_preparation")
pub fn reserve_preparation(
  nonce : Int64,
  environment : Int32,
  input : Int32,
  kind : Int32,
) -> Int32 {
  @host.reserve_preparation(nonce, environment, input, kind)
}

///|
#export_name("actql_program_prepare")
pub fn prepare_program(nonce : Int64, handle : Int32) -> Int32 {
  @host.prepare_program(nonce, handle)
}

///|
#export_name("actql_program_prepared_outcome")
pub fn prepared_outcome(nonce : Int64, handle : Int32) -> Int32 {
  @host.prepared_outcome(nonce, handle)
}

///|
#export_name("actql_program_prepared_results")
pub fn prepared_results(nonce : Int64, handle : Int32) -> Int32 {
  @host.prepared_results(nonce, handle)
}

///|
#export_name("actql_program_prepared_tasks")
pub fn prepared_tasks(nonce : Int64, handle : Int32) -> Int32 {
  @host.prepared_tasks(nonce, handle)
}

///|
#export_name("actql_program_close_preparation")
pub fn close_preparation(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_preparation(nonce, handle)
}

///|
#export_name("actql_program_close_environment")
pub fn close_environment(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_environment(nonce, handle)
}

///|
#export_name("actql_publication_reserve")
pub fn reserve_publication(
  nonce : Int64,
  source : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_publication(
    nonce, source, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_publication_prepare_resolved_effect")
pub fn prepare_resolved_effect_publication(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_resolved_effect_publication(
    nonce, handle, current_configuration,
  )
}

///|
#export_name("actql_publication_advance_wait_capture")
pub fn advance_wait_publication_capture(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  quantum : Int32,
) -> Int64 {
  @host.advance_wait_publication_capture(
    nonce, handle, current_configuration, quantum,
  )
}

///|
#export_name("actql_publication_work")
pub fn publication_work(nonce : Int64, handle : Int32) -> Int64 {
  @host.publication_work(nonce, handle)
}

///|
#export_name("actql_publication_length")
pub fn publication_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.publication_length(nonce, handle)
}

///|
#export_name("actql_publication_retire_output")
pub fn retire_publication_output(nonce : Int64, handle : Int32) -> Int32 {
  @host.retire_publication_output(nonce, handle)
}

///|
#export_name("actql_publication_close")
pub fn close_publication(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_publication(nonce, handle)
}

///|
#export_name("actql_publication_prepare_commit")
pub fn prepare_publication_commit(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_publication_commit(nonce, handle, input, current_configuration)
}

///|
#export_name("actql_publication_advance_commit")
pub fn advance_publication_commit(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  quantum : Int32,
) -> Int64 {
  @host.advance_publication_commit(
    nonce, handle, current_configuration, quantum,
  )
}

///|
#export_name("actql_publication_finish_commit")
pub fn finish_publication_commit(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.finish_publication_commit(nonce, handle, current_configuration)
}

///|
#export_name("actql_publication_commit_export_reserve")
pub fn reserve_publication_commit_export(
  nonce : Int64,
  publication : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_publication_commit_export(
    nonce, publication, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_publication_commit_export_reserve_bounded")
pub fn reserve_bounded_publication_commit_export(
  nonce : Int64,
  publication : Int32,
  physical_ticket : Int32,
  max_wire_bytes : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_bounded_publication_commit_export(
    nonce, publication, physical_ticket, max_wire_bytes, physical_copy_bytes,
  )
}

///|
#export_name("actql_publication_commit_export_count")
pub fn publication_commit_export_count(
  nonce : Int64,
  publication : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.publication_commit_export_count(
    nonce, publication, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_result_count")
pub fn publication_commit_export_result_count(
  nonce : Int64,
  publication : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.publication_commit_export_result_count(
    nonce, publication, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_produce_storage_window")
pub fn produce_publication_commit_storage_window(
  nonce : Int64,
  publication : Int32,
  handle : Int32,
  current_configuration : Int32,
  ordinal : Int32,
) -> Int32 {
  @host.produce_publication_commit_storage_window(
    nonce, publication, handle, current_configuration, ordinal,
  )
}

///|
#export_name("actql_publication_commit_export_produce_observed_index")
pub fn produce_publication_observed_index(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  field : Int32,
) -> Int32 {
  @host.produce_publication_observed_index(
    nonce, handle, current_configuration, field,
  )
}

///|
#export_name("actql_publication_commit_export_produce_lookup_dependencies")
pub fn produce_publication_lookup_dependencies(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_publication_lookup_dependencies(
    nonce, handle, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_produce_index_key")
pub fn produce_publication_commit_index_key(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_publication_commit_index_key(
    nonce, handle, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_produce")
pub fn produce_publication_commit_export(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_publication_commit_export(nonce, handle, current_configuration)
}

///|
#export_name("actql_publication_commit_export_length")
pub fn publication_commit_export_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.publication_commit_export_length(nonce, handle)
}

///|
#export_name("actql_publication_commit_export_retire_sdk_delivery_output")
pub fn retire_publication_sdk_delivery_output(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.retire_publication_sdk_delivery_output(nonce, handle)
}

///|
#export_name("actql_publication_commit_export_begin_sdk_delivery_preparation_cleanup")
pub fn begin_publication_sdk_delivery_preparation_cleanup(
  nonce : Int64,
  publication : Int32,
  first_handle : Int32,
) -> Int32 {
  @host.begin_publication_sdk_delivery_preparation_cleanup(
    nonce, publication, first_handle,
  )
}

///|
#export_name("actql_publication_commit_export_close")
pub fn close_publication_commit_export(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_publication_commit_export(nonce, handle)
}

///|
#export_name("actql_publication_commit_export_acquire_reader_evidence")
pub fn acquire_result_reader_evidence(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int64 {
  @host.acquire_result_reader_evidence(
    nonce, publication, payload_record, current_configuration, result, binding_index,
    physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_publication_commit_export_validate_saved_reader_facts")
pub fn validate_saved_result_reader_facts(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  observation : Int32,
) -> Int32 {
  @host.validate_saved_result_reader_facts(
    nonce, publication, payload_record, current_configuration, result, binding_index,
    observation,
  )
}

///|
#export_name("actql_publication_commit_export_validate_live_reader_facts")
pub fn validate_live_result_reader_facts(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  observation : Int32,
) -> Int32 {
  @host.validate_live_result_reader_facts(
    nonce, publication, payload_record, current_configuration, result, binding_index,
    observation,
  )
}

///|
#export_name("actql_publication_commit_export_validate_sealed_reader_facts")
pub fn validate_sealed_result_reader_facts(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  observation : Int32,
) -> Int32 {
  @host.validate_sealed_result_reader_facts(
    nonce, publication, payload_record, current_configuration, result, binding_index,
    observation,
  )
}

///|
#export_name("actql_publication_prepare_lookup")
pub fn prepare_publication_lookup(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_publication_lookup(
    nonce, handle, input, publisher, current_configuration,
  )
}

///|
#export_name("actql_publication_admit_index_conflict")
pub fn admit_publication_index_conflict(
  nonce : Int64,
  handle : Int32,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.admit_publication_index_conflict(
    nonce, handle, publisher, current_configuration,
  )
}

///|
#export_name("actql_publication_retire_lookup")
pub fn retire_publication_lookup(nonce : Int64, handle : Int32) -> Int32 {
  @host.retire_publication_lookup(nonce, handle)
}

///|
#export_name("actql_publication_prepare_observation")
pub fn prepare_publication_observation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_publication_observation(
    nonce, handle, input, publisher, current_configuration,
  )
}

///|
#export_name("actql_publication_prepare_exact_observation")
pub fn prepare_exact_publication_observation(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  publisher : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_exact_publication_observation(
    nonce, handle, input, publisher, current_configuration,
  )
}

///|
#export_name("actql_publication_retire_exact_observation_transport")
pub fn retire_publication_exact_observation_transport(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.retire_publication_exact_observation_transport(nonce, handle)
}

///|
#export_name("actql_publication_advance_wait_observation")
pub fn advance_wait_publication_observation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  quantum : Int32,
) -> Int64 {
  @host.advance_wait_publication_observation(
    nonce, handle, current_configuration, quantum,
  )
}

///|
#export_name("actql_publication_retire_observation")
pub fn retire_publication_observation(nonce : Int64, handle : Int32) -> Int32 {
  @host.retire_publication_observation(nonce, handle)
}

///|
#export_name("actql_publication_preflight_reserve")
pub fn reserve_publication_preflight(
  nonce : Int64,
  source : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_publication_preflight(
    nonce, source, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_publication_preflight_prepare")
pub fn prepare_publication_preflight(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_publication_preflight(nonce, handle, current_configuration)
}

///|
#export_name("actql_publication_preflight_length")
pub fn publication_preflight_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.publication_preflight_length(nonce, handle)
}

///|
#export_name("actql_publication_preflight_retire_output")
pub fn retire_publication_preflight_output(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.retire_publication_preflight_output(nonce, handle)
}

///|
#export_name("actql_publication_preflight_begin_file_cleanup")
pub fn begin_file_prepublication_cleanup_after_unwind(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.begin_file_prepublication_cleanup_after_unwind(nonce, handle)
}

///|
#export_name("actql_publication_preflight_close")
pub fn close_publication_preflight(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_publication_preflight(nonce, handle)
}

///|
#export_name("actql_publication_preflight_result_count")
pub fn publication_preflight_result_count(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.publication_preflight_result_count(nonce, handle, current_configuration)
}

///|
#export_name("actql_publication_validate_run")
pub fn validate_publication_run(
  nonce : Int64,
  handle : Int32,
  run : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_publication_run(nonce, handle, run, current_configuration)
}

///|
#export_name("actql_publication_commit_export_produce_run_state")
pub fn produce_publication_observed_run_state(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_publication_observed_run_state(
    nonce, handle, input, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_prepare_sdk_read_delivery_storage")
pub fn prepare_publication_sdk_read_delivery_storage(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
  observed_at_ms : Int64,
  maximum_scopes : Int64,
) -> Int32 {
  @host.prepare_publication_sdk_read_delivery_storage(
    nonce, handle, input, run, current_configuration, observed_at_ms, maximum_scopes,
  )
}

///|
#export_name("actql_publication_commit_export_validate_sdk_read_delivery_storage")
pub fn validate_publication_sdk_read_delivery_storage(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_publication_sdk_read_delivery_storage(
    nonce, handle, input, run, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_observe_sdk_first_commit")
pub fn observe_publication_sdk_first_commit(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  mode : Int32,
) -> Int32 {
  @host.observe_publication_sdk_first_commit(nonce, handle, input, run, mode)
}

///|
#export_name("actql_publication_commit_export_produce_sdk_delivery_lookup")
pub fn produce_publication_sdk_delivery_lookup(
  nonce : Int64,
  handle : Int32,
  input : Int32,
  run : Int32,
  current_configuration : Int32,
  observed_at_ms : Int64,
) -> Int32 {
  @host.produce_publication_sdk_delivery_lookup(
    nonce, handle, input, run, current_configuration, observed_at_ms,
  )
}

///|
#export_name("actql_publisher_reserve")
pub fn reserve_publisher(
  nonce : Int64,
  parent : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_publisher(
    nonce, parent, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_publisher_install")
pub fn install_publisher(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.install_publisher(nonce, handle, current_configuration)
}

///|
#export_name("actql_publisher_authorize")
pub fn authorize_publisher(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  stage : Int32,
  publication : Int32,
) -> Int32 {
  @host.authorize_publisher(
    nonce, handle, current_configuration, stage, publication,
  )
}

///|
#export_name("actql_publisher_close")
pub fn close_publisher(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_publisher(nonce, handle)
}

///|
#export_name("actql_material_reserve_restoration")
pub fn reserve_restoration(nonce : Int64, input : Int32) -> Int32 {
  @host.reserve_restoration(nonce, input)
}

///|
#export_name("actql_material_restore")
pub fn restore_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.restore_material(nonce, handle)
}

///|
#export_name("actql_material_restore_sdk")
pub fn restore_sdk_material(
  nonce : Int64,
  handle : Int32,
  configuration_handle : Int32,
  submission : Int32,
) -> Int32 {
  @host.restore_sdk_material(nonce, handle, configuration_handle, submission)
}

///|
#export_name("actql_material_restored")
pub fn material_restored(nonce : Int64, handle : Int32) -> Int32 {
  @host.material_restored(nonce, handle)
}

///|
#export_name("actql_material_close_restoration")
pub fn close_restoration(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_restoration(nonce, handle)
}

///|
#export_name("actql_program_bind_restored")
pub fn bind_restored_preparation(
  nonce : Int64,
  handle : Int32,
  restoration_handle : Int32,
) -> Int32 {
  @host.bind_restored_preparation(nonce, handle, restoration_handle)
}

///|
#export_name("actql_result_binding_reserve")
pub fn reserve_result_binding(
  nonce : Int64,
  publication : Int32,
  index : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_result_binding(
    nonce, publication, index, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_result_binding_produce")
pub fn produce_result_binding(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_result_binding(nonce, handle, current_configuration)
}

///|
#export_name("actql_result_binding_length")
pub fn result_binding_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.result_binding_length(nonce, handle)
}

///|
#export_name("actql_result_binding_close")
pub fn close_result_binding(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_result_binding(nonce, handle)
}

///|
#export_name("actql_result_reserve")
pub fn reserve_result_export(
  nonce : Int64,
  task : Int32,
  result : Int32,
) -> Int32 {
  @host.reserve_result_export(nonce, task, result)
}

///|
#export_name("actql_result_reserve_chunk")
pub fn reserve_result_chunk(
  nonce : Int64,
  result : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_result_chunk(
    nonce, result, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_result_produce_chunk")
pub fn produce_result_chunk(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_result_chunk(nonce, handle)
}

///|
#export_name("actql_result_chunk_length")
pub fn result_chunk_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.result_chunk_length(nonce, handle)
}

///|
#export_name("actql_result_chunk_final")
pub fn result_chunk_final(nonce : Int64, handle : Int32) -> Int32 {
  @host.result_chunk_final(nonce, handle)
}

///|
#export_name("actql_result_close_chunk")
pub fn close_result_chunk(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_result_chunk(nonce, handle)
}

///|
#export_name("actql_result_advance_wait")
pub fn advance_wait_result(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_wait_result(nonce, handle, quantum)
}

///|
#export_name("actql_result_close")
pub fn close_result_export(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_result_export(nonce, handle)
}

///|
#export_name("actql_result_reserve_from_compute")
pub fn reserve_result_from_compute(
  nonce : Int64,
  compute : Int32,
  result : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.reserve_result_from_compute(
    nonce, compute, result, current_configuration,
  )
}

///|
#export_name("actql_run_install_configuration")
pub fn install_run_configuration(nonce : Int64, input : Int32) -> Int32 {
  @host.install_run_configuration(nonce, input)
}

///|
#export_name("actql_run_install_current_configuration")
pub fn install_current_run_configuration(
  nonce : Int64,
  current : Int32,
  input : Int32,
) -> Int32 {
  @host.install_current_run_configuration(nonce, current, input)
}

///|
#export_name("actql_run_reserve")
pub fn reserve_run(
  nonce : Int64,
  configuration : Int32,
  preparation : Int32,
  input : Int32,
) -> Int32 {
  @host.reserve_run(nonce, configuration, preparation, input)
}

///|
#export_name("actql_run_prepare")
pub fn prepare_run(nonce : Int64, handle : Int32) -> Int32 {
  @host.prepare_run(nonce, handle)
}

///|
#export_name("actql_run_restore")
pub fn restore_run(nonce : Int64, handle : Int32, materials : Int32) -> Int32 {
  @host.restore_run(nonce, handle, materials)
}

///|
#export_name("actql_run_prepared")
pub fn run_prepared(nonce : Int64, handle : Int32) -> Int32 {
  @host.run_prepared(nonce, handle)
}

///|
#export_name("actql_run_close")
pub fn close_run(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_run(nonce, handle)
}

///|
#export_name("actql_run_close_configuration")
pub fn close_run_configuration(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_run_configuration(nonce, handle)
}

///|
#export_name("actql_run_install_sdk_configuration")
pub fn install_sdk_run_configuration(
  nonce : Int64,
  current_handle : Int32,
  input : Int32,
) -> Int32 {
  @host.install_sdk_run_configuration(nonce, current_handle, input)
}

///|
#export_name("actql_run_prepare_sdk")
pub fn prepare_sdk_run(
  nonce : Int64,
  handle : Int32,
  submission : Int32,
) -> Int32 {
  @host.prepare_sdk_run(nonce, handle, submission)
}

///|
#export_name("actql_publication_commit_export_observe_sdk_terminal")
pub fn observe_publication_sdk_terminal(
  nonce : Int64,
  first_handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.observe_publication_sdk_terminal(
    nonce, first_handle, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_confirm_sdk_terminal_commit")
pub fn confirm_publication_sdk_terminal_commit(
  nonce : Int64,
  handle : Int32,
  first_handle : Int32,
) -> Int32 {
  @host.confirm_publication_sdk_terminal_commit(nonce, handle, first_handle)
}

///|
#export_name("actql_publication_commit_export_produce_sdk_terminal_storage")
pub fn produce_publication_sdk_terminal_storage(
  nonce : Int64,
  handle : Int32,
  first_handle : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
  mode : Int32,
) -> Int32 {
  @host.produce_publication_sdk_terminal_storage(
    nonce, handle, first_handle, observed_at_ms, current_configuration, mode,
  )
}

///|
#export_name("actql_publication_commit_export_prepare_sdk_payload_input")
pub fn prepare_publication_sdk_payload_input(
  nonce : Int64,
  first_handle : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_publication_sdk_payload_input(
    nonce, first_handle, observed_at_ms, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_produce_sdk_payload_chunk")
pub fn produce_publication_sdk_payload_chunk(
  nonce : Int64,
  handle : Int32,
  first_handle : Int32,
  source_extent : Int32,
  observed_at_ms : Int64,
  eof : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.produce_publication_sdk_payload_chunk(
    nonce, handle, first_handle, source_extent, observed_at_ms, eof, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_confirm_sdk_payload_chunk")
pub fn confirm_publication_sdk_payload_chunk(
  nonce : Int64,
  handle : Int32,
) -> Int64 {
  @host.confirm_publication_sdk_payload_chunk(nonce, handle)
}

///|
#export_name("actql_publication_commit_export_prepare_sdk_payload_selection")
pub fn prepare_publication_sdk_payload_selection(
  nonce : Int64,
  handle : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_publication_sdk_payload_selection(
    nonce, handle, observed_at_ms, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_prepare_sdk_saved_payload")
pub fn prepare_publication_sdk_saved_payload(
  nonce : Int64,
  first_handle : Int32,
  payload_record : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
) -> Int32 {
  @host.prepare_publication_sdk_saved_payload(
    nonce, first_handle, payload_record, observed_at_ms, current_configuration, result,
    binding_index,
  )
}

///|
#export_name("actql_publication_commit_export_bind_sdk_payload_record")
pub fn bind_publication_sdk_payload_record(
  nonce : Int64,
  first_handle : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
) -> Int32 {
  @host.bind_publication_sdk_payload_record(
    nonce, first_handle, payload_record, current_configuration, result, binding_index,
  )
}

///|
#export_name("actql_publication_commit_export_validate_sdk_live_return")
pub fn validate_publication_sdk_live_return(
  nonce : Int64,
  first_handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_publication_sdk_live_return(
    nonce, first_handle, current_configuration,
  )
}

///|
#export_name("actql_material_validate_sdk_publication")
pub fn validate_sdk_publication_material(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  @host.validate_sdk_publication_material(nonce, handle)
}

///|
#export_name("actql_material_confirm_sdk_publication")
pub fn confirm_sdk_publication_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.confirm_sdk_publication_material(nonce, handle)
}

///|
#export_name("actql_publication_commit_export_measure_sdk_run_state")
pub fn measure_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  run : Int32,
  input : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.measure_publication_sdk_run_state(
    nonce, handle, run, input, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_emit_sdk_run_state_bytes")
pub fn emit_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  first_handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.emit_publication_sdk_run_state(
    nonce, handle, first_handle, current_configuration,
  )
}

///|
#export_name("actql_publication_commit_export_validate_sdk_run_state")
pub fn validate_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.validate_publication_sdk_run_state(nonce, handle, current_configuration)
}

///|
#export_name("actql_publication_commit_export_confirm_sdk_run_state")
pub fn confirm_publication_sdk_run_state(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.confirm_publication_sdk_run_state(nonce, handle, current_configuration)
}

///|
#export_name("actql_material_stage_sdk_start")
pub fn stage_sdk_start_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.stage_sdk_start_material(nonce, handle)
}

///|
#export_name("actql_material_confirm_sdk_dispatch")
pub fn confirm_sdk_dispatch_material(nonce : Int64, handle : Int32) -> Int32 {
  @host.confirm_sdk_dispatch_material(nonce, handle)
}

///|
#export_name("actql_run_reserve_sdk_physical_start")
pub fn reserve_sdk_physical_start(
  nonce : Int64,
  run : Int32,
  step_handle : Int32,
) -> Int32 {
  @host.reserve_sdk_physical_start(nonce, run, step_handle)
}

///|
#export_name("actql_compute_reserve_source_free")
pub fn reserve_source_free_compute(
  nonce : Int64,
  run : Int32,
  start : Int32,
  input : Int32,
) -> Int32 {
  @host.reserve_source_free_compute(nonce, run, start, input)
}

///|
#export_name("actql_compute_configure_source_free")
pub fn configure_source_free_compute_current(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.configure_source_free_compute_current(
    nonce, handle, current_configuration,
  )
}

///|
#export_name("actql_run_invocation_reserve_source_free")
pub fn reserve_source_free_invocation(
  nonce : Int64,
  compute : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_source_free_invocation(
    nonce, compute, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_run_invocation_prepare_source_free")
pub fn prepare_source_free_invocation(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_source_free_invocation(nonce, handle, current_configuration)
}

///|
#export_name("actql_run_invocation_length_source_free")
pub fn source_free_invocation_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.source_free_invocation_length(nonce, handle)
}

///|
#export_name("actql_run_invocation_close_source_free")
pub fn close_source_free_invocation(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_source_free_invocation(nonce, handle)
}

///|
#export_name("actql_source_publication_reserve")
pub fn reserve_source_publication(
  nonce : Int64,
  compute : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_source_publication(
    nonce, compute, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_source_publication_prepare")
pub fn prepare_source_publication(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.prepare_source_publication(nonce, handle, current_configuration)
}

///|
#export_name("actql_source_publication_advance")
pub fn advance_source_publication(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  @host.advance_source_publication(nonce, handle, quantum)
}

///|
#export_name("actql_source_publication_progress")
pub fn source_publication_progress(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  @host.source_publication_progress(nonce, handle, field)
}

///|
#export_name("actql_source_publication_finish")
pub fn finish_source_publication(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  @host.finish_source_publication(nonce, handle, current_configuration)
}

///|
#export_name("actql_source_publication_length")
pub fn source_publication_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.source_publication_length(nonce, handle)
}

///|
#export_name("actql_source_publication_close")
pub fn close_source_publication(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_source_publication(nonce, handle)
}

///|
#export_name("actql_submission_reserve")
pub fn reserve_submission_projection(
  nonce : Int64,
  configuration : Int32,
  input : Int32,
  kind : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_submission_projection(
    nonce, configuration, input, kind, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_submission_reserve_failure")
pub fn reserve_submission_preparation_failure(
  nonce : Int64,
  configuration : Int32,
  preparation : Int32,
  input : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  @host.reserve_submission_preparation_failure(
    nonce, configuration, preparation, input, physical_ticket, physical_copy_bytes,
  )
}

///|
#export_name("actql_submission_produce")
pub fn produce_submission_projection(nonce : Int64, handle : Int32) -> Int32 {
  @host.produce_submission_projection(nonce, handle)
}

///|
#export_name("actql_submission_read_saved_admission")
pub fn read_saved_submission_admission(
  nonce : Int64,
  handle : Int32,
  current : Int32,
) -> Int64 {
  @host.read_saved_submission_admission(nonce, handle, current)
}

///|
#export_name("actql_submission_length")
pub fn submission_projection_length(nonce : Int64, handle : Int32) -> Int32 {
  @host.submission_projection_length(nonce, handle)
}

///|
#export_name("actql_submission_retire_output")
pub fn retire_submission_output(nonce : Int64, handle : Int32) -> Int32 {
  @host.retire_submission_output(nonce, handle)
}

///|
#export_name("actql_submission_close")
pub fn close_submission_projection(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_submission_projection(nonce, handle)
}

///|
#export_name("actql_submission_begin_cleanup")
pub fn begin_submission_cleanup(nonce : Int64, handle : Int32) -> Int32 {
  @host.begin_submission_cleanup(nonce, handle)
}

///|
#export_name("actql_submission_validate_append")
pub fn validate_submission_append(
  nonce : Int64,
  handle : Int32,
  current : Int32,
) -> Int32 {
  @host.validate_submission_append(nonce, handle, current)
}

///|
#export_name("actql_submission_cancellation_stop_interest")
pub fn observe_cancellation_stop_interest(
  nonce : Int64,
  handle : Int32,
  run : Int32,
  current : Int32,
) -> Int32 {
  @host.observe_cancellation_stop_interest(nonce, handle, run, current)
}

///|
#export_name("actql_host_abi_version")
pub fn host_abi_version() -> Int32 {
  @host.host_abi_version()
}

///|
#export_name("actql_workspace_reserve")
pub fn reserve_workspace(nonce : Int64, ticket : Int32, bytes : Int64) -> Int32 {
  @host.reserve_workspace(nonce, ticket, bytes)
}

///|
#export_name("actql_workspace_close")
pub fn close_workspace(nonce : Int64, handle : Int32) -> Int32 {
  @host.close_workspace(nonce, handle)
}

///|
#export_name("actql_workspace_root_reserved")
pub fn root_reserved(nonce : Int64) -> Int64 {
  @host.root_reserved(nonce)
}
