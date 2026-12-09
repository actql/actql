///|
/// A provisional replay of one sealed Result. The producer distinguishes
/// bounded progress with no complete row from verified end of input.
pub(all) enum CapturedResultReplayStep {
  ReplayProgress
  ReplayRow(String)
  ReplayComplete
}

///|
struct CapturedResultReplay {
  poll : () -> Result[CapturedResultReplayStep, CapturedRunIssuanceIssue]
  close : () -> Unit
  reopen : (() -> CapturedResultReplay)?
}

///|
pub fn captured_result_replay(
  poll : () -> Result[CapturedResultReplayStep, CapturedRunIssuanceIssue],
  close : () -> Unit,
  reopen~ : (() -> CapturedResultReplay)? = None,
) -> CapturedResultReplay {
  { poll, close, reopen, }
}

///|
pub fn prepare_captured_result_replay_snapshot(
  definition : PublicationContract,
  artifact : PublicationContract,
  fields : Array[String],
  extent : (Int32, Int32, Int32, Int32),
  replay : CapturedResultReplay,
  physical_sha256~ : String? = None,
) -> Result[CapturedResultSnapshot, CapturedRunIssuanceIssue] {
  let (bytes, nodes, count, depth) = extent
  guard definition.name == "result_definition" &&
    artifact.name == "result_artifact" &&
    contract_string(definition, "result_name") is Some(name) &&
    contract_string(artifact, "result_definition_cid") ==
    Some(definition.identity) &&
    contract_count(artifact, "actual_row_count") == Some(count.to_int64()) &&
    bytes >= 2 &&
    nodes >= 1 &&
    count >= 0 &&
    depth >= 1 else {
    return Err(CaptureIssuanceReferenceMismatch("captured_result_replay"))
  }
  Ok({
    name,
    definition,
    artifact,
    physical_sha256,
    rows: None,
    replay: Some(replay),
    row_count: count,
    fields: fields.copy(),
    row_wire_bytes: bytes,
    row_nodes: nodes,
    row_depth: depth,
  })
}
