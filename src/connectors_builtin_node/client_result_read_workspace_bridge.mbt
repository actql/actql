///|
#export_name("clientProgramReserveRequestResultRead")
pub fn client_program_reserve_request_result_read(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  max_row : Int,
  frame : Int,
  schema_units : Int,
  max_nodes : Int,
  desired_window : Int,
) -> Result[Int, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_result_read(
    parent, input, max_row, frame, schema_units, max_nodes, desired_window,
  )
}

///|
#export_name("clientProgramGrowRequestResultReadRow")
pub fn client_program_grow_request_result_read_row(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  units : Int,
) -> Result[(Int, Int), @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.grow_request_result_read_row(parent, input, units)
}

///|
#export_name("clientProgramReserveRequestResultMetadata")
pub fn client_program_reserve_request_result_metadata(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  bytes : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_result_read_metadata(parent, input, bytes)
}

///|
#export_name("clientProgramReserveRequestResultConstruction")
pub fn client_program_reserve_request_result_construction(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  peak : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_result_read_construction(
    parent, input, peak,
  )
}

///|
#export_name("clientProgramWithRequestResultCaptureScratch")
pub fn client_program_with_request_result_capture_scratch(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  read : ((Int) -> Bool) -> Bool,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.with_request_result_capture_scratch(parent, input, read)
}

///|
#export_name("clientProgramReserveRequestJournalRowConstruction")
pub fn client_program_reserve_request_journal_row_construction(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_journal_row_construction(
    parent, input, bytes, nodes, depth,
  )
}

///|
#export_name("clientProgramReserveRequestResultJournalDecode")
pub fn client_program_reserve_request_result_journal_decode(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  submission : Bool,
  phase : String,
  bytes : Int,
  text : Int64,
  nodes : Int,
  depth : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  if !submission {
    let stage = match phase {
      "parse" => @publication_host.RunJournalParse(bytes)
      "canonical" =>
        @publication_host.RunJournalCanonical(bytes, text, nodes, depth)
      "retained" =>
        @publication_host.RunJournalRetained(bytes, text, nodes, depth)
      _ => return Err(Policy)
    }
    return @client_local_host.reserve_request_run_journal_decode(
      parent, input, stage,
    )
  }
  let stage = match phase {
    "parse" => @publication_host.SubmittedJournalParse(bytes)
    "canonical" =>
      @publication_host.SubmittedJournalCanonical(bytes, text, nodes, depth)
    "retained" =>
      @publication_host.SubmittedJournalRetained(bytes, text, nodes, depth)
    "intent_parse" =>
      @publication_host.SubmittedJournalIntentParse(bytes, nodes, depth)
    _ => return Err(Policy)
  }
  @client_local_host.reserve_request_submitted_journal_decode(
    parent, input, stage,
  )
}

///|
#export_name("clientProgramRetainRequestResultMetadataContract")
pub fn client_program_retain_request_result_metadata_contract(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  slot : Int,
  contract : @publication.PublicationContract,
  mode : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.retain_request_result_metadata_contract(
    parent, input, slot, contract, mode,
  )
}

///|
#export_name("clientProgramRetainRequestResultMetadataData")
pub fn client_program_retain_request_result_metadata_data(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  slot : Int,
  nodes : Int,
  text_units : Int,
  fund_shortage : Bool,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.retain_request_result_metadata_data(
    parent,
    input,
    slot,
    nodes,
    text_units,
    fund_shortage~,
  )
}

///|
#export_name("clientProgramReleaseRequestResultMetadata")
pub fn client_program_release_request_result_metadata(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  slot : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.release_request_result_metadata(parent, input, slot)
}

///|
#export_name("clientProgramFinishRequestResultMetadata")
pub fn client_program_finish_request_result_metadata(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.finish_request_result_metadata(parent, input)
}

///|
#export_name("clientProgramHoldRequestResultMetadata")
pub fn client_program_hold_request_result_metadata(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.finish_request_result_metadata(parent, input, retain=true)
}

///|
#export_name("clientProgramReconcileRequestResultReadSerializer")
pub fn client_program_reconcile_request_result_read_serializer(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  serializer : @publication.ResultDeliverySerializer,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reconcile_request_result_read_serializer(
    parent, input, serializer,
  )
}

///|
#export_name("clientProgramBeginRequestResultReadWire")
pub fn client_program_begin_request_result_read_wire(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  payload_bytes : Int64,
  row_count : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.begin_request_result_read_wire(
    parent, input, payload_bytes, row_count,
  )
}

///|
#export_name("clientProgramBeginCanonicalRequestResultReadWire")
pub fn client_program_begin_canonical_request_result_read_wire(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  payload_bytes : Int64,
  row_count : Int,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.begin_request_result_read_wire(
    parent,
    input,
    payload_bytes,
    row_count,
    preserve_window=true,
  )
}

///|
#export_name("clientProgramGrowRequestResultReadFrame")
pub fn client_program_grow_request_result_read_frame(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  units : Int,
) -> Result[(Int, Int), @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.grow_request_result_read_frame(parent, input, units)
}

///|
#export_name("clientProgramBeginRequestResultReadWireRow")
pub fn client_program_begin_request_result_read_wire_row(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  wire : String,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.begin_request_result_read_wire_row(parent, input, wire)
}

///|
#export_name("clientProgramAdvanceRequestResultReadWireRow")
pub fn client_program_advance_request_result_read_wire_row(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  quantum : Int,
) -> Result[(Bool, Int, Int), @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.advance_request_result_read_wire_row(
    parent, input, quantum,
  )
}
