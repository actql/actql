///|
#export_name("clientProgramReserveRequestResultRead")
pub fn client_program_reserve_request_result_read(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  max_row : Int32,
  frame : Int32,
  schema_units : Int32,
  max_nodes : Int32,
  desired_window : Int32,
) -> Result[Int32, @client_local_host.ClientRequestPreparationIssue] {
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
  units : Int32,
) -> Result[(Int32, Int32), @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.grow_request_result_read_row(parent, input, units)
}

///|
#export_name("clientProgramReserveRequestResultMetadata")
pub fn client_program_reserve_request_result_metadata(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  bytes : Int32,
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
  peak : Int32,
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
  read : ((Int32) -> Bool) -> Bool,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.with_request_result_capture_scratch(parent, input, read)
}

///|
#export_name("clientProgramWithRequestEffectDispatchOriginal")
pub fn client_program_with_request_effect_dispatch_original(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  write : ((() -> Bool) -> Bool) -> Bool,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.with_request_effect_dispatch_original(parent, input, write)
}

///|
#export_name("clientProgramReserveRequestJournalRowConstruction")
pub fn client_program_reserve_request_journal_row_construction(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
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
  bytes : Int32,
  text : Int64,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  if !submission {
    let (stage, require_retained_identity) = match phase {
      "parse" => (@publication_host.RunJournalParse(bytes), false)
      "canonical" =>
        (
          @publication_host.RunJournalCanonical(bytes, text, nodes, depth),
          false,
        )
      "definition" =>
        (
          @publication_host.RunJournalDefinition(
            bytes,
            text.to_int(),
            (text >> 32).to_int(),
            nodes,
            depth,
          ),
          false,
        )
      "retained" =>
        (@publication_host.RunJournalRetained(bytes, text, nodes, depth), false)
      "retained-identity-parse" =>
        (@publication_host.RunJournalParse(bytes), true)
      "retained-identity-canonical" =>
        (@publication_host.RunJournalCanonical(bytes, text, nodes, depth), true)
      "retained-identity-retained" =>
        (@publication_host.RunJournalRetained(bytes, text, nodes, depth), true)
      _ => return Err(Policy)
    }
    return @client_local_host.reserve_request_run_journal_decode(
      parent,
      input,
      stage,
      require_retained_identity~,
    )
  }
  let stage = match phase {
    "parse" => @publication_host.SubmittedJournalParse(bytes)
    "intent" => {
      if text <= 0L || text > bytes.to_int64() {
        return Err(Policy)
      }
      @publication_host.SubmittedJournalIntent(
        bytes,
        text.to_int(),
        nodes,
        depth,
      )
    }
    "canonical" =>
      @publication_host.SubmittedJournalCanonical(bytes, text, nodes, depth)
    "retained" =>
      @publication_host.SubmittedJournalRetained(bytes, text, nodes, depth)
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
  slot : Int32,
  contract : @publication.PublicationContract,
  mode : Int32,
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
  slot : Int32,
  nodes : Int32,
  text_units : Int32,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.retain_request_result_metadata_data(
    parent, input, slot, nodes, text_units,
  )
}

///|
#export_name("clientProgramReleaseRequestResultMetadata")
pub fn client_program_release_request_result_metadata(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  slot : Int32,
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
  row_count : Int64,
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
  row_count : Int64,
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
  units : Int32,
) -> Result[(Int32, Int32), @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.grow_request_result_read_frame(parent, input, units)
}

///|
#export_name("clientProgramFundRequestResultReadWireRows")
pub fn client_program_fund_request_result_read_wire_rows(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  rows : FixedArray[String],
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.fund_request_result_read_wire_rows(parent, input, rows)
}
