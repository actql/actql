///|
pub(all) enum ReadIssue {
  Columns
  NativeChunkRows
  Rows
  Cells
  TransportBytes
  ChunkBytes
  ContainerCapacity
}

///|
pub(all) struct ReadLimits {
  max_columns : Int64
  max_rows : Int64
  max_cells : Int64?
  max_transport_bytes : Int64?
  max_container_bytes : Int64?
  max_native_vector_rows : Int64?
}

///|
pub struct ReadBudget {
  priv limits : ReadLimits
  priv mut rows : Int64
  priv mut cells : Int64
  priv mut bytes : Int64
}

///|
pub fn ReadBudget::new(limits : ReadLimits) -> ReadBudget {
  { limits, rows: 0L, cells: 0L, bytes: 0L, }
}

///|
pub fn ReadBudget::observe_columns(
  self : ReadBudget,
  columns : Int64,
) -> Result[Unit, ReadIssue] {
  if columns > self.limits.max_columns {
    Err(Columns)
  } else {
    Ok(())
  }
}

///|
pub fn ReadBudget::observe_rows(
  self : ReadBudget,
  rows : Int64,
  columns : Int64,
) -> Result[Unit, ReadIssue] {
  if self.limits.max_container_bytes is Some(_) && columns == 0L {
    return Err(Columns)
  }
  if self.limits.max_native_vector_rows is Some(maximum) && rows > maximum {
    return Err(NativeChunkRows)
  }
  if rows > self.limits.max_rows - self.rows {
    return Err(Rows)
  }
  if self.limits.max_cells is Some(maximum) {
    if columns != 0L && rows > (maximum - self.cells) / columns {
      return Err(Cells)
    }
    self.cells += rows * columns
  }
  self.rows += rows
  Ok(())
}

///|
pub fn ReadBudget::transport_remaining(self : ReadBudget) -> Int64 {
  match self.limits.max_transport_bytes {
    Some(maximum) => maximum - self.bytes
    None => 9223372036854775807L
  }
}

///|
pub fn ReadBudget::charge(
  self : ReadBudget,
  bytes : Int64,
  apply : (Int64) -> Unit,
) -> Result[Unit, ReadIssue] {
  if bytes > self.transport_remaining() {
    return Err(TransportBytes)
  }
  // An outer capacity refusal must leave the local counter untouched.
  apply(bytes)
  self.bytes += bytes
  Ok(())
}

///|
pub fn ReadBudget::usage(self : ReadBudget) -> (Int64, Int64, Int64) {
  (self.rows, self.cells, self.bytes)
}

///|
/// Check the same pinned vector, receiving frame, columns and parameters
/// without overflowing on a wide descriptor.
pub fn ReadBudget::check_containers(
  self : ReadBudget,
  columns : Int64,
  parameters : Int64,
  pinned_rows : Int64,
  frame_rows : Int64,
) -> Result[Unit, ReadIssue] {
  guard self.limits.max_container_bytes is Some(bytes) else { return Ok(()) }
  let slots = bytes / 256L
  if columns > slots || parameters > slots - columns {
    return Err(ContainerCapacity)
  }
  if columns != 0L {
    let rows_available = (slots - columns - parameters) / columns
    if pinned_rows > rows_available || frame_rows > rows_available - pinned_rows {
      return Err(ContainerCapacity)
    }
  }
  Ok(())
}

///|
pub(all) enum FetchObservation {
  ResultRows
  EmptyChunk
  EndOfResult
  ReadFailed
  ReadClosed
  ReadCapacity
}

///|
pub fn classify_fetch(
  available : Bool,
  rows : Int64,
  engine_failed : Bool,
  closed : Bool,
  capacity : Bool,
) -> FetchObservation {
  if closed {
    ReadClosed
  } else if capacity {
    ReadCapacity
  } else if engine_failed {
    ReadFailed
  } else if !available {
    EndOfResult
  } else if rows == 0L {
    EmptyChunk
  } else {
    ResultRows
  }
}

///|
pub fn frame_rows(available : Int64, frame_limit : Int64) -> Int64 {
  Int64::min(available, frame_limit)
}

///|
pub fn frame_row_byte_limit(
  frame_bytes : Int64,
  single_row_bytes : Int64?,
  remaining_bytes : Int64,
  rows_already_staged : Int64,
) -> Int64 {
  if rows_already_staged == 0L && single_row_bytes is Some(bytes) {
    Int64::min(bytes, remaining_bytes)
  } else {
    frame_bytes
  }
}

///|
pub fn frame_refusal(
  row_limit : Int64,
  single_row_bytes : Int64?,
  remaining_bytes : Int64,
) -> ReadIssue {
  if single_row_bytes is Some(_) && row_limit == remaining_bytes {
    TransportBytes
  } else {
    ChunkBytes
  }
}

///|
/// The physical receiver and the configured batch both constrain each
/// frame. A zero cumulative allowance has no positive window to select.
pub fn transport_window(
  rows : Int64,
  bytes : Int64,
  chunk_rows : Int64?,
  chunk_bytes : Int64?,
  single_row : Int64?,
  receiver_rows : Int64,
  receiver_bytes : Int64,
) -> Result[(Int64, Int64, Int64?)?, Unit] {
  if rows == 0L || bytes == 0L {
    return Ok(None)
  }
  guard receiver_rows > 0L && receiver_bytes > 0L else { return Err(()) }
  let row_limit = frame_rows(receiver_rows, chunk_rows.unwrap_or(receiver_rows))
  let byte_limit = Int64::min(
    receiver_bytes,
    chunk_bytes.unwrap_or(receiver_bytes),
  )
  Ok(
    Some(
      (
        frame_rows(rows, row_limit),
        Int64::min(bytes, byte_limit),
        single_row.map(n => Int64::min(n, receiver_bytes)),
      ),
    ),
  )
}

///|
pub fn valid_frame_limits(
  total : Int64,
  rows : Int64?,
  bytes : Int64?,
  container : Int64?,
  single : Int64?,
) -> Bool {
  match (container, single) {
    (None, None) => true
    (Some(_), _) =>
      rows is Some(_) &&
      bytes is Some(width) &&
      (single is None || (single is Some(n) && n >= width && n <= total))
    _ => false
  }
}
