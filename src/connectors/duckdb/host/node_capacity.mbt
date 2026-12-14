///|
/// Quote the Node driver's serialized frames, JS containers and pinned Neo
/// vector. This is a Host capacity estimate, not measured process memory.
/// Zero optional inputs mean the corresponding bound was not supplied.
pub fn duckdb_node_capacity_quote(
  database_bytes : Int64,
  transfer_bytes : Int64,
  cells : Int64,
  columns : Int64,
  parameters : Int64,
  sql_bytes : Int64,
  chunk_rows : Int64,
  chunk_bytes : Int64,
  singleton_bytes : Int64,
  container_bytes : Int64,
) -> FixedArray[Int64] {
  let big = @bigint.BigInt::from_int64
  let cell_bytes = big(256L)
  let sql = big(sql_bytes) * big(4L)
  let mut framing = big(transfer_bytes) * big(8L)
  let mut frame_cells = big(cells)
  if chunk_rows > 0L && chunk_bytes > 0L {
    framing = big(chunk_bytes) * big(32L)
    // A singleton can escape a frame, but does not coexist with a delivered batch.
    let singleton = big(singleton_bytes) * big(8L)
    if singleton > framing {
      framing = singleton
    }
    if container_bytes == 0L {
      let batch_cells = big(chunk_rows) * big(columns)
      if batch_cells < frame_cells {
        frame_cells = batch_cells
      }
      // One pinned Neo vector lives alongside the delivered frame.
      frame_cells = frame_cells + big(2048L) * big(columns)
    }
  }
  let containers = if container_bytes > 0L {
    big(container_bytes)
  } else {
    (frame_cells + big(columns) + big(parameters)) * cell_bytes
  }
  let scratch = framing + containers + sql
  let execution = big(database_bytes) + scratch
  if execution > big(9223372036854775807L) {
    []
  } else {
    [scratch.to_int64(), execution.to_int64()]
  }
}
