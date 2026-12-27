///|
/// Original charged writer cells, including a closed/refused writer. No output,
/// digest, completion, publication or permission can be obtained from this DATA.
/// Observing does not reopen, finish, rewind or alter the original writer.
pub fn observed_writer_usage(writer : Writer) -> (Int32, Int32, Int32) {
  (
    writer.max_bytes - writer.remaining_bytes,
    writer.max_nodes - writer.remaining_nodes,
    writer.peak_depth,
  )
}

///|
/// A refused write's byte extent, observed before any of its bytes were
/// debited. For an object key, the request can be its UTF-16 lower bound.
#derive(Eq, Debug)
pub(all) struct OutputByteRefusal {
  requested : Int32
  available : Int32
  limit : Int32
}

///|
/// Only an original encoded-byte refusal produces this observation. Node,
/// depth, work and provisional buffer limits still report their own failure.
pub fn observed_writer_byte_refusal(writer : Writer) -> OutputByteRefusal? {
  let WriterState(requested) = writer.state
  guard requested > 0 else { return None }
  Some({
    requested,
    available: writer.remaining_bytes,
    limit: writer.max_bytes,
  })
}

///|
/// The enclosing writer remains the owner of the output. This snapshot carries
/// counters only; it cannot be used to publish an unfinished value.
struct WriterValueExtent {
  bytes : Int32
  nodes : Int32
  depth : Int32
}

///|
pub fn start_writer_value_extent(
  writer : Writer,
) -> WriterValueExtent raise EncodeFailure {
  idle(writer)
  let depth = writer.frames.length()
  guard writer.output is BufferedHashOutput(buffer) &&
    buffer.streaming_projection is Some(stream) else {
    fail(writer, InvalidStructure)
  }
  stream.depth_floor = writer.peak_depth
  writer.peak_depth = depth
  { bytes: writer.remaining_bytes, nodes: writer.remaining_nodes, depth, }
}

///|
pub fn finish_writer_value_extent(
  writer : Writer,
  start : WriterValueExtent,
) -> (Int32, Int32, Int32) raise EncodeFailure {
  idle(writer)
  guard writer.frames.length() == start.depth &&
    writer.output is BufferedHashOutput(buffer) &&
    buffer.streaming_projection is Some(stream) else {
    fail(writer, InvalidStructure)
  }
  let depth = writer.peak_depth - start.depth
  writer.peak_depth = Int32::max(writer.peak_depth, stream.depth_floor)
  stream.depth_floor = 0
  (
    start.bytes - writer.remaining_bytes,
    start.nodes - writer.remaining_nodes,
    depth,
  )
}

///|
/// Current structural depth, including the enclosing caller's framing.
pub fn writer_open_depth(writer : Writer) -> Int32 {
  writer.frames.length()
}

///|
/// Read-only position within the original resumable string. The observer
/// cannot advance the cursor or obtain emitted text from a writer.
pub fn string_emit_position(cursor : StringEmitCursor) -> (String, Int32) {
  (cursor.text, cursor.position)
}

///|
/// A key cursor's quoting phase consumes the same bounded units as raw
/// UTF-8 admission. Ordering steps do not consume any input text allowance.
pub fn ordered_key_emit_position(
  cursor : OrderedKeyEmitCursor,
) -> (String, Int32)? {
  if cursor.phase == 2 && !cursor.done {
    Some((cursor.text, cursor.position))
  } else {
    None
  }
}
