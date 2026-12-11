///|
/// Capture carries the sealed Result reference and only replays its own wire.
struct CapturedResultReplay {
  close : () -> Unit
  stream_wire : Bool
}

///|
pub fn captured_result_replay(
  close : () -> Unit,
  stream_wire~ : Bool = false,
) -> CapturedResultReplay {
  { close, stream_wire, }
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
