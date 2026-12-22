///|
/// One decoded completed predecessor and its original destination reader.
/// Closing this Owner revokes the imported output before returning the reader;
/// neither the producer nor destination holding is released here.
struct NativeRemoteRetainedTaskOutput {
  token : NativeRemoteTransferSourceToken
  output : @execution.CompletedOutput
  wire_bytes : Int32
}

///|
pub fn native_remote_retained_task_output(
  value : NativeRemoteRetainedTaskOutput,
) -> @execution.CompletedOutput {
  value.output
}

///|
/// Exact extent admitted by the existing bounded row decoder, not an estimate
/// copied from the original Source or supplied by the execution-view caller.
pub fn native_remote_retained_task_output_wire_bytes(
  value : NativeRemoteRetainedTaskOutput,
) -> Int32 {
  value.wire_bytes
}

///|
pub fn finish_native_remote_retained_task_output(
  value : NativeRemoteRetainedTaskOutput,
) -> Bool {
  finish_transfer_source_token(value.token)
}

///|
/// Decode a checked completed task at its own original preparation and target.
/// Source capture remains a separate API; no Source query is acquired here.
pub fn acquire_native_remote_retained_task_output(
  input : NativeRemoteRetainedTaskInput,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  dispatch : @remote.DispatchRequest,
  codec : NativeRemoteStandardRowCodec,
  generated : @execution.GeneratedSequence,
  program : @context.ProgramSourceIdentity,
  limits : NativeRemoteStandardTransferSourceLimits,
  current : NativeRemoteRetainedInputCurrent,
  physical_attempt : (@resources.Ledger, @resources.Reservation),
) -> Result[NativeRemoteRetainedTaskOutput, NativeRemoteRetainedTaskSourceIssue] {
  guard native_retained_task_consumer_edge(input, dispatch, current)
    is Some(edge) else {
    return Err(ForeignConsumer)
  }
  let preparation = @execution.generated_completion_preparation(generated)
  if !@publication_host.client_retained_input_output_owner_matches(
      edge, preparation, program,
    ) {
    return Err(ForeignCapture)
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
      // Refused metadata, codec, limits and currentness never consume use.
      // Only this original stream entry can begin physical decoder work.
      let (ledger, reservation) = physical_attempt
      match @resources.consume_reserved_attempt(ledger, reservation) {
        Ok(_) => ()
        Err(_) => return Err("retained-input-attempt")
      }
      @transfer_client.stream_destination_material_use(
        material, max_bytes, emit,
      ).map_err(_ => "retained-input-stream")
    },
    () => @transfer_client.release_destination_material_use(material) is Ok(_),
  )
  let admission = match
    prepare_native_remote_standard_output_admission(
      input.physical,
      physical,
      codec,
      preparation,
      @publication_host.client_retained_input_edge_target(edge),
      None,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  match stream_native_remote_standard_physical_admission(admission) {
    Ok(_) => ()
    Err(issue) => return Err(Source(issue))
  }
  finish_native_remote_standard_output_admission(admission).map_err(issue => {
    Source(issue)
  })
}

///|
/// Decode the ordered output received by the original publication Store.
/// The Store supplies the already admitted Transfer and the physical read;
/// the same bounded verifier used for retained predecessors admits the rows.
pub fn read_native_remote_standard_published_task_output(
  request : @transfer.RemoteTransferRequest,
  preparation : @execution.CompletionPreparation,
  target : @pipeline.Target,
  limits : NativeRemoteStandardTransferSourceLimits,
  available : () -> Bool,
  stream : (Int32, (Int32, Bytes) -> Result[Unit, String]) -> Result[
    Unit,
    String,
  ],
  release : () -> Bool,
) -> Result[NativeRemoteRetainedTaskOutput, NativeRemoteStandardInputFailure] {
  let codec = match
    register_native_remote_standard_row_codec(
      @transfer.request_schema_contract_cid(request),
      @transfer.request_view_contract_cid(request),
      @execution.ordered_rows_canonical_contract_cid(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(transfer_source_failure(None, issue))
  }
  let physical = {
    request_cid: @transfer.request_cid(request),
    input_binding_cid: None,
    available,
    stream,
    release,
  }
  let admission = match
    prepare_native_remote_standard_manifest_admission(
      request,
      physical,
      None,
      codec,
      preparation,
      target,
      None,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  stream_native_remote_standard_physical_admission(admission).bind(_ => {
    finish_native_remote_standard_output_admission(admission)
  })
}
