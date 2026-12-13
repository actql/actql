///|
/// Portable framing for the canonical ordered-row payload. This parser owns
/// structure and limit decisions; adapters only supply bounded byte chunks.
struct DurableResultRowFrames {
  max_bytes : Int64
  max_rows : Int64
  max_row_bytes : Int32
  max_depth : Int32
  max_frame_bytes : Int32
  mut row : FixedArray[Byte]
  stack : Array[Byte]
  mut state : Int32
  mut bytes : Int64
  mut rows : Int64
  mut size : Int32
  mut depth : Int32
  mut quoted : Bool
  mut escaped : Bool
  mut closed : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum DurableResultRowFrameIssue {
  DurableRowFrameInvalidLimits
  DurableRowFrameClosed
  DurableRowFrameByteLimit
  DurableRowFrameInvalidArray
  DurableRowFrameTrailingContent
  DurableRowFrameInvalidSeparator
  DurableRowFrameInvalidObject
  DurableRowFrameRowLimit
  DurableRowFrameRowSizeLimit
  DurableRowFrameDepthLimit
  DurableRowFrameInvalidNesting
  DurableRowFrameInvalidUtf8
  DurableRowFrameIncomplete
}

///|
#derive(Eq, Debug)
pub(all) struct DurableResultRowFrameSummary {
  bytes : Int64
  rows : Int64
}

///|
pub fn prepare_durable_result_row_frames(
  max_bytes : Int64,
  max_rows : Int64,
  max_row_bytes : Int32,
  max_depth : Int32,
  max_frame_bytes : Int32,
) -> Result[DurableResultRowFrames, DurableResultRowFrameIssue] {
  if max_bytes < 0L ||
    max_rows < 0L ||
    max_row_bytes < 1 ||
    max_depth < 1 ||
    max_depth > 64 ||
    max_frame_bytes < 1 {
    return Err(DurableRowFrameInvalidLimits)
  }
  Ok({
    max_bytes,
    max_rows,
    max_row_bytes,
    max_depth,
    max_frame_bytes,
    // The existing total-byte guard bounds every row byte as well. Retain the
    // original row limit; only unused private backing is reduced here. The
    // caller funds this same total-bounded backing before this constructor.
    // Physical chunk limits remain independent of the logical row bound.
    row: FixedArray::make(
      Int64::min(max_row_bytes.to_int64(), max_bytes).to_int(),
      0x00,
    ),
    stack: Array::make(max_depth, 0x00),
    state: 0,
    bytes: 0L,
    rows: 0L,
    size: 0,
    depth: 0,
    quoted: false,
    escaped: false,
    closed: false,
  })
}

///|
/// The installed READ owner reserves only this initial backing. Its original
/// Resource grow must complete before grow_durable_result_row_frame_buffer.
pub fn prepare_growing_durable_result_row_frames(
  max_bytes : Int64,
  max_rows : Int64,
  max_row_bytes : Int32,
  max_depth : Int32,
  max_frame_bytes : Int32,
) -> Result[DurableResultRowFrames, DurableResultRowFrameIssue] {
  let frames = match
    prepare_durable_result_row_frames(
      Int64::min(max_bytes, 32L),
      max_rows,
      Int32::min(max_row_bytes, 32),
      max_depth,
      max_frame_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ ..frames, max_bytes, max_row_bytes, })
}

///|
/// Pure upper bound from the SAME partial row and actual next chunk extent;
/// no second wire scan, row parsing, allocation or capacity issuance.
pub fn durable_result_row_frame_growth(
  frames : DurableResultRowFrames,
  chunk_bytes : Int32,
) -> Result[Int32, DurableResultRowFrameIssue] {
  if frames.closed {
    return Err(DurableRowFrameClosed)
  }
  if chunk_bytes < 0 ||
    chunk_bytes > frames.max_frame_bytes ||
    chunk_bytes.to_int64() > frames.max_bytes - frames.bytes {
    return Err(DurableRowFrameByteLimit)
  }
  let maximum = Int64::min(frames.max_row_bytes.to_int64(), frames.max_bytes).to_int()
  let needed = if chunk_bytes > maximum - frames.size {
    maximum
  } else {
    frames.size + chunk_bytes
  }
  if needed <= frames.row.length() {
    return Ok(frames.row.length())
  }
  let doubled = if frames.row.length() > maximum / 2 {
    maximum
  } else {
    Int32::min(maximum, Int32::max(32, frames.row.length() * 2))
  }
  Ok(Int32::max(needed, doubled))
}

///|
/// The caller's SAME READ parent must have admitted the old/new buffer peak
/// before this constructor; this typed framing operation grants no resources.
pub fn grow_durable_result_row_frame_buffer(
  frames : DurableResultRowFrames,
  bytes : Int32,
) -> Result[Unit, DurableResultRowFrameIssue] {
  if frames.closed {
    return Err(DurableRowFrameClosed)
  }
  if bytes < frames.row.length() ||
    bytes > frames.max_row_bytes ||
    bytes.to_int64() > frames.max_bytes {
    return Err(DurableRowFrameInvalidLimits)
  }
  if bytes == frames.row.length() {
    return Ok(())
  }
  let original = frames.row
  let next = FixedArray::makei(bytes, index => {
    if index < frames.size {
      original[index]
    } else {
      0x00
    }
  })
  frames.row = next
  Ok(())
}

///|
fn[T] durable_row_frame_fail(
  frames : DurableResultRowFrames,
  issue : DurableResultRowFrameIssue,
) -> Result[T, DurableResultRowFrameIssue] {
  frames.closed = true
  Err(issue)
}

///|
fn durable_row_frame_text(
  frames : DurableResultRowFrames,
) -> Result[String, DurableResultRowFrameIssue] {
  // Decode within this synchronous loan. The immutable String is the only
  // value returned, so the same input backing can be used for the next row.
  let bytes = frames.row.unsafe_reinterpret_as_bytes()
  Ok(@utf8.decode(bytes[:frames.size])) catch {
    _ => Err(DurableRowFrameInvalidUtf8)
  }
}

///|
/// Consumes one physical chunk and returns the complete canonical row frames
/// found in that chunk. The returned collection is bounded by both the input
/// chunk and the admitted row count; incomplete rows remain in parser state.
pub fn feed_durable_result_row_frames(
  frames : DurableResultRowFrames,
  chunk : Bytes,
) -> Result[Array[String], DurableResultRowFrameIssue] {
  feed_durable_result_row_frames_into(frames, chunk, () => [], (rows, row) => {
    rows.push(row)
  })
}

///|
/// Feed one chunk into a runtime-owned collector. Its callbacks only create
/// the collector and append rows; expose it to the consumer only on success.
pub fn[T] feed_durable_result_row_frames_into(
  frames : DurableResultRowFrames,
  chunk : Bytes,
  make : () -> T,
  push : (T, String) -> Unit,
) -> Result[T, DurableResultRowFrameIssue] {
  advance_durable_result_row_frames(frames, chunk, make, push, true)
}

///|
/// Verify the same frame and UTF-8 limits without materializing ASCII rows.
/// Non-ASCII bytes still pass through the original UTF-8 decoder.
pub fn validate_durable_result_row_frames(
  frames : DurableResultRowFrames,
  chunk : Bytes,
) -> Result[Unit, DurableResultRowFrameIssue] {
  advance_durable_result_row_frames(
    frames,
    chunk,
    () => (),
    (_, _) => (),
    false,
  )
}

///|
fn durable_row_frame_is_ascii(frames : DurableResultRowFrames) -> Bool {
  let row = frames.row
  let mut bits : Byte = 0x00
  for index in 0..<frames.size {
    bits = bits | row[index]
  }
  bits < 0x80
}

///|
fn[T] advance_durable_result_row_frames(
  frames : DurableResultRowFrames,
  chunk : Bytes,
  make : () -> T,
  push : (T, String) -> Unit,
  emit_text : Bool,
) -> Result[T, DurableResultRowFrameIssue] {
  if frames.closed {
    return Err(DurableRowFrameClosed)
  }
  if chunk.length() > frames.max_frame_bytes ||
    chunk.length().to_int64() > frames.max_bytes - frames.bytes {
    return durable_row_frame_fail(frames, DurableRowFrameByteLimit)
  }
  frames.bytes += chunk.length().to_int64()
  let completed = make()
  for byte in chunk {
    if frames.state == 0 {
      if byte != 0x5B {
        return durable_row_frame_fail(frames, DurableRowFrameInvalidArray)
      }
      frames.state = 1
      continue
    }
    if frames.state == 5 {
      return durable_row_frame_fail(frames, DurableRowFrameTrailingContent)
    }
    if frames.state == 3 {
      if byte == 0x5D {
        frames.state = 5
        continue
      }
      if byte != 0x2C {
        return durable_row_frame_fail(frames, DurableRowFrameInvalidSeparator)
      }
      frames.state = 4
      continue
    }
    if frames.state == 1 && byte == 0x5D {
      frames.state = 5
      continue
    }
    if frames.state == 1 || frames.state == 4 {
      if byte != 0x7B {
        return durable_row_frame_fail(frames, DurableRowFrameInvalidObject)
      }
      if frames.rows == frames.max_rows {
        return durable_row_frame_fail(frames, DurableRowFrameRowLimit)
      }
      frames.state = 2
      frames.size = 0
      frames.depth = 0
      frames.quoted = false
      frames.escaped = false
    }
    if frames.size == frames.max_row_bytes {
      return durable_row_frame_fail(frames, DurableRowFrameRowSizeLimit)
    }
    if frames.size == frames.row.length() {
      return durable_row_frame_fail(frames, DurableRowFrameRowSizeLimit)
    }
    frames.row[frames.size] = byte
    frames.size += 1
    if frames.quoted {
      if frames.escaped {
        frames.escaped = false
      } else if byte == 0x5C {
        frames.escaped = true
      } else if byte == 0x22 {
        frames.quoted = false
      }
      continue
    }
    if byte == 0x22 {
      frames.quoted = true
      continue
    }
    if byte == 0x7B || byte == 0x5B {
      if frames.depth == frames.max_depth {
        return durable_row_frame_fail(frames, DurableRowFrameDepthLimit)
      }
      frames.stack[frames.depth] = byte
      frames.depth += 1
    } else if byte == 0x7D || byte == 0x5D {
      let expected : Byte = if byte == 0x7D { 0x7B } else { 0x5B }
      if frames.depth == 0 || frames.stack[frames.depth - 1] != expected {
        return durable_row_frame_fail(frames, DurableRowFrameInvalidNesting)
      }
      frames.depth -= 1
      if frames.depth == 0 {
        if emit_text || !durable_row_frame_is_ascii(frames) {
          let text = match durable_row_frame_text(frames) {
            Ok(value) => value
            Err(issue) => return durable_row_frame_fail(frames, issue)
          }
          if emit_text {
            push(completed, text)
          }
        }
        frames.rows += 1L
        frames.state = 3
        frames.size = 0
      }
    }
  }
  Ok(completed)
}

///|
pub fn finish_durable_result_row_frames(
  frames : DurableResultRowFrames,
) -> Result[DurableResultRowFrameSummary, DurableResultRowFrameIssue] {
  if frames.closed {
    return Err(DurableRowFrameClosed)
  }
  frames.closed = true
  if frames.state != 5 {
    return Err(DurableRowFrameIncomplete)
  }
  Ok({ bytes: frames.bytes, rows: frames.rows, })
}

///|
pub fn cancel_durable_result_row_frames(
  frames : DurableResultRowFrames,
) -> Unit {
  frames.closed = true
}
