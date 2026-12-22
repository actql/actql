///|
/// Check the compact Checkpoint and its quoted Run envelope using their
/// original writers. Only the added CID list is projected as a byte delta.
pub fn check_client_effect_companion_extent(
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
  local_policy : String?,
  observation : String?,
  growth : Int32,
  before_compact_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[Unit, ClientJournalEncodingIssue] {
  let entries = checkpoint.effect_ledger.length()
  guard growth >= 0 &&
    growth <= CLIENT_EFFECT_LEDGER_COMPANION_RECORDS - entries else {
    return Err(CapacityExceeded)
  }
  let request = match client_request_identity_record_wire(run.request) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let limit = CLIENT_RUN_JOURNAL_BODY_BYTES
  try {
    let meter = @encode.measuring_writer(
      262144,
      CLIENT_EFFECT_LEDGER_COMPANION_NODES,
      4,
    )
    write_client_checkpoint_journal(checkpoint, meter, true)
    let (compact_bytes, nodes, depth) = @encode.finish_measurement_usage(meter)
    let first_separator = if entries == 0 && growth > 0 { 1L } else { 0L }
    let added = growth.to_int64()
    if compact_bytes.to_int64() + 74L * added - first_separator > 262144L ||
      nodes + growth > CLIENT_EFFECT_LEDGER_COMPANION_NODES {
      return Err(CapacityExceeded)
    }
    if before_compact_encode(compact_bytes, nodes, depth) is Err(issue) {
      return Err(issue)
    }
    // An empty companion is used only as a size origin. No bytes from this
    // calculation are submitted to a Journal or offered to a reader.
    let writer = @encode.writer(compact_bytes, nodes, depth)
    write_client_checkpoint_journal(checkpoint, writer, true)
    let compact = @encode.finish(writer)
    let meter = @encode.measuring_writer(limit, 32, 4)
    match
      write_original_client_run_journal_row(
        meter,
        { ..run, checkpoint: Some(compact), },
        request,
        @publication.publication_contract_json(run.definition),
        local_policy,
        observation,
        None,
        "actql-native-client-run-row-with-effect-ledger/0.1",
        limit,
        0L,
        None,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let bytes = @encode.finish_measurement(meter).to_int64()
    // Two extra backslashes per reference appear in the outer JSON string.
    // A later accepted cancellation may add its exact bounded head (64-byte
    // key and at most ten digits). Its cleanup remains the existing writer's.
    let cancellation = if run.cancellation_head is None {
      "{\"observed_revision\":\"\",\"record_key\":\"\"}".length().to_int64() +
      64L +
      10L -
      4L
    } else {
      0L
    }
    if bytes + 76L * added - first_separator + cancellation > limit.to_int64() {
      return Err(CapacityExceeded)
    }
    Ok(())
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}
