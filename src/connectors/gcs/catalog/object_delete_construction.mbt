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
  let path = path_bytes.to_int64()
  match phase {
    // Escape and encode the borrowed selector before returning the path,
    // condition and physical request digest.
    "request" =>
      @installed_effect.codec_capacity(
        Layout([Records(1L, headers=8L, references=16L, words=0L)], [
          OwnedText(71L, copies=1L),
        ]),
        transform=[
          Layout([Records(1L, headers=32L, references=48L, words=0L)], [
            OwnedText(path, copies=12L),
            OwnedWire(path, copies=6L),
          ]),
        ],
      )
    "target" | "restore" => {
      // The transport owns the received bytes. Observation and recovery
      // project the same document and header entries into one envelope.
      let output = projection_bytes.to_int64()
      let length = bytes.to_int64()
      let n = Int32::max(1, Int32::min(bytes, nodes))
      let d = Int32::min(n, depth)
      @installed_effect.codec_capacity(
        Layout(
          [
            Records(1L, headers=48L, references=96L, words=48L),
            Records(entries.to_int64(), headers=8L, references=16L, words=0L),
          ],
          [
            OwnedText(path, copies=4L),
            OwnedText(length, copies=1L),
            OwnedText(output, copies=2L),
          ],
        ),
        receive=[Preserving(Int32::max(1, bytes), n, d)],
        write=[
          DataJson(
            projection_bytes,
            Int32::max(4, d),
            parts=[(n, 3), (36, 3)],
            backing=[
              OwnedText(output, copies=4L),
              OwnedText(path, copies=8L),
              OwnedWire(output, copies=2L),
              OwnedWire(length, copies=1L),
            ],
          ),
        ],
      )
    }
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
