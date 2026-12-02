///|
#cfg(target="js")
#external
type JsDurableResultRows

///|
#cfg(target="js")
extern "js" fn make_js_durable_result_rows() -> JsDurableResultRows =
  #|() => []

///|
#cfg(target="js")
extern "js" fn append_js_durable_result_row(
  rows : JsDurableResultRows,
  row : String,
) -> Unit =
  #|(rows, row) => { rows[rows.length] = row; }

///|
/// Collect a chunk directly into the JS array. The framer exposes it only
/// after every byte in the chunk passes the original parser.
#cfg(target="js")
pub fn feed_durable_result_row_frames_js(
  frames : DurableResultRowFrames,
  chunk : Bytes,
) -> Result[JsDurableResultRows, DurableResultRowFrameIssue] {
  feed_into(
    frames, chunk, make_js_durable_result_rows, append_js_durable_result_row,
  )
}
