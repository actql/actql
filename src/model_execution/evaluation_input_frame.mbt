///|
pub fn client_program_model_request_input_frame_bounded(
  request : ModelRequest,
  max_bytes : Int32,
) -> String? {
  if max_bytes < 1 || max_bytes > 65536 {
    return None
  }
  let writer = @encode.writer(max_bytes, 10000, 64) catch { _ => return None }
  try {
    emit_client_program_model_request_input_frame(writer, request)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}

///|
fn emit_client_program_model_request_input_frame(
  writer : @encode.Writer,
  request : ModelRequest,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (name, value) in [
      (
        "model_task_contract_cid",
        @environment.model_task_identity(request.task).2,
      ),
      ("model_call_slot_cid", request.slot_cid),
      ("semantic_request_cid", request.fixed_request_cid),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  @encode.key(writer, "input_contract")
  @contract.emit_checked(@environment.model_task_input(request.task), writer)
  @encode.key(writer, "output_contract")
  @contract.emit_checked(@environment.model_task_output(request.task), writer)
  @encode.key(writer, "key")
  @encode.begin_array(writer)
  for value in request.key {
    @admitted.emit_checked_wire_value(value, writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "key_contracts")
  @encode.begin_array(writer)
  for value in request.key {
    @contract.emit_checked(value.contract, writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "inputs")
  @encode.begin_object(writer)
  for (name, value) in request.inputs {
    @encode.key(writer, name)
    @admitted.emit_checked_wire_value(value, writer)
  }
  @encode.end_object(writer)
  @encode.end_object(writer)
}

///|
pub fn client_program_model_request_input_frame_geometry(
  request : ModelRequest,
  max_bytes : Int32,
) -> Result[@encode.EncodingConstructionGeometry, ModelExecutionIssue] {
  if max_bytes < 1 || max_bytes > 65536 {
    return Err(InvalidLimits)
  }
  let writer = @encode.construction_measuring_writer(max_bytes, 10000, 64) catch {
    _ => return Err(InvalidLimits)
  }
  try {
    emit_client_program_model_request_input_frame(writer, request)
    Ok(@encode.finish_construction_measurement(writer))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(OutputValue)
    }
  }
}
