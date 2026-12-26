///|
/// Constructor geometry for the registered DELETE recipe. Common reserves
/// the physical receive, credential and durable control storage separately.
pub fn object_delete_construction_capacity(
  phase : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  entries : Int32,
  path_bytes : Int32,
  projection_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard bytes >= 0 &&
    nodes >= 1 &&
    depth >= 1 &&
    entries >= 0 &&
    entries <= 16 &&
    path_bytes >= 1 &&
    projection_bytes >= 1 else {
    return None
  }
  match phase {
    "request" => @installed_effect.conditional_path_capacity(path_bytes)
    "target" | "restore" =>
      @installed_effect.conditional_target_capacity(
        bytes,
        nodes,
        depth,
        entries,
        path_bytes,
        projection_bytes,
        envelope_nodes=36,
      )
    // A status-only acknowledgement borrows the body without decoding it.
    "reply" => {
      let outcome = 256L
      @installed_effect.codec_capacity(
        Layout([Records(1L, headers=12L, references=24L, words=0L)], [
          OwnedText(outcome, copies=1L),
        ]),
        transform=[
          Layout([Records(1L, headers=40L, references=80L, words=0L)], [
            OwnedText(outcome, copies=4L),
            OwnedWire(outcome, copies=1L),
          ]),
        ],
      )
    }
    _ => None
  }
}
