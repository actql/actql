///|
/// Check the compact Checkpoint and its quoted Run envelope using their
/// original writers. Only the decimal width changes as the bundle grows.
/// The projected CIDs are sizing material and never enter a transaction.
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
  let count = checkpoint.effect_ledger.length().to_int64() + growth.to_int64()
  guard growth >= 0 && client_effect_history_work_fits(count) else {
    return Err(CapacityExceeded)
  }
  let cid = checkpoint.artifact.checkpoint_cid
  let ledger = if count == 0L {
    None
  } else {
    let frame : ClientEffectLedgerBundle = {
      count: count.to_int(),
      first: cid,
      head: cid,
      cid,
    }
    Some(frame.wire())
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
    write_client_checkpoint_journal(checkpoint, meter, ledger)
    let (compact_bytes, nodes, depth) = @encode.finish_measurement_usage(meter)
    if before_compact_encode(compact_bytes, nodes, depth) is Err(issue) {
      return Err(issue)
    }
    let writer = @encode.writer(compact_bytes, nodes, depth)
    write_client_checkpoint_journal(checkpoint, writer, ledger)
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
    if bytes + cancellation > limit.to_int64() {
      return Err(CapacityExceeded)
    }
    Ok(())
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}
