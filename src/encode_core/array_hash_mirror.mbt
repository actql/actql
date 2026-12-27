///|
/// The independently bounded logical writer has already emitted its prefix
/// through an opening array. Its body comes only from the paired writer.
struct ArrayHashMirror {
  physical : Writer
  logical : Writer
  physical_hash : @sha256.Hasher
  prefix_bytes : Int32
  prefix_nodes : Int32
  prefix_depth : Int32
  mut started : Bool
  mut ended : Bool
  mut payload : Bytes?
}

///|
/// Select the same original writers whether canonical bytes are streamed
/// directly or drained after a complete batch.
fn checked_array_hash_projection(
  physical : Writer,
  logical : Writer,
  buffered : Bool,
) -> BufferedHash raise EncodeFailure {
  idle(physical)
  idle(logical)
  guard !physical_equal(physical, logical) &&
    physical.frames.length() == 1 &&
    physical.frames[0] is ArrayItems(true) &&
    physical.output is BufferedHashOutput(buffer) &&
    buffer.hash is Some(_) &&
    buffer.streaming_projection is None &&
    physical.max_bytes - physical.remaining_bytes == 1 &&
    logical.output is HashOutput(_) &&
    logical.frames.last() is Some(ArrayItems(true)) &&
    (
      !buffered ||
      (
        buffer.text is Some(_) &&
        buffer.bytes == 1 &&
        physical.max_nodes - physical.remaining_nodes == 1
      )
    ) else {
    fail(if buffered { logical } else { physical }, InvalidStructure)
  }
  buffer
}

///|
fn BufferedHash::take_projection_hash(buffer : Self) -> @sha256.Hasher {
  let hash = buffer.hash.unwrap()
  buffer.hash = None
  hash
}

///|
fn array_projection_body_bytes(physical : Writer) -> Int32 {
  physical.max_bytes - physical.remaining_bytes - 1
}

///|
fn array_projection_body_nodes(physical : Writer) -> Int32 {
  physical.max_nodes - physical.remaining_nodes - 1
}

///|
/// Account for a single canonical array body in the independently framed
/// logical writer. Neither caller adds another record to the writer extent.
fn project_array_body_usage(
  physical : Writer,
  logical : Writer,
  remaining_bytes : Int32,
  opening_nodes : Int32,
  prefix_depth : Int32,
) -> Unit {
  logical.remaining_bytes = remaining_bytes
  logical.remaining_nodes = opening_nodes -
    array_projection_body_nodes(physical)
  logical.peak_depth = logical.peak_depth.max(
    physical.peak_depth + prefix_depth,
  )
}

///|
pub fn start_array_hash_mirror(
  physical : Writer,
  logical : Writer,
) -> ArrayHashMirror raise EncodeFailure {
  let buffer = checked_array_hash_projection(physical, logical, true)
  {
    physical,
    logical,
    physical_hash: buffer.take_projection_hash(),
    prefix_bytes: logical.max_bytes - logical.remaining_bytes,
    prefix_nodes: logical.max_nodes - logical.remaining_nodes,
    prefix_depth: logical.frames.length() - 1,
    started: false,
    ended: false,
    payload: None,
  }
}

///|
/// Check the original logical budgets at the same complete-row boundary.
/// The array body has the same byte and node use in either writer, and its
/// depth grows by the number of enclosing logical frames.
pub fn check_array_hash_mirror(
  mirror : ArrayHashMirror,
) -> Unit raise EncodeFailure {
  let physical = mirror.physical
  let logical = mirror.logical
  active(physical)
  idle(logical)
  guard !mirror.ended && logical.frames.last() is Some(ArrayItems(true)) else {
    fail(logical, InvalidStructure)
  }
  let bytes = array_projection_body_bytes(physical)
  let nodes = array_projection_body_nodes(physical)
  if bytes > logical.max_bytes - mirror.prefix_bytes {
    let admitted = logical.max_bytes -
      mirror.prefix_bytes -
      logical.remaining_bytes
    fail_output_bytes(logical, bytes - admitted)
  }
  if nodes > logical.max_nodes - mirror.prefix_nodes ||
    physical.peak_depth > logical.max_depth - mirror.prefix_depth {
    fail(logical, OutputLimit)
  }
}

///|
/// Drain the canonical bytes from the original buffer. The logical writer
/// owns its two array delimiters and continues to close its own outer frame.
pub fn drain_array_hash_mirror(
  mirror : ArrayHashMirror,
) -> String raise EncodeFailure {
  check_array_hash_mirror(mirror)
  let physical = mirror.physical
  let logical = mirror.logical
  let ended = physical.frames.is_empty()
  guard physical.output is BufferedHashOutput(buffer) && buffer.hash is None else {
    fail(physical, InvalidStructure)
  }
  let part = drain_buffered_hash_fragment(buffer)
  let start = if mirror.started { 0 } else { 1 }
  let limit = part.length() - (if ended { 1 } else { 0 })
  guard limit >= start &&
    (mirror.started || part[0] == '[') &&
    (!ended || part[limit] == ']') &&
    logical.output is HashOutput(hash) else {
    fail(logical, InvalidStructure)
  }
  let payload = @utf8.encode(part)
  let stop = payload.length() - (if ended { 1 } else { 0 })
  let bytes = if start == 0 && !ended {
    payload
  } else {
    payload[start:stop].to_owned()
  }
  let remaining = logical.max_bytes -
    mirror.prefix_bytes -
    array_projection_body_bytes(physical) +
    (if ended { 1 } else { 0 })
  guard logical.remaining_bytes - remaining == bytes.length() else {
    fail(logical, InvalidStructure)
  }
  // The opening bracket reached the physical hash before it was borrowed.
  // Both hashes absorb the same UTF-8 body, then close their own framing.
  hash_mirrored_bytes(physical, mirror.physical_hash, bytes)
  if ended {
    hash_byte(physical, mirror.physical_hash, ']'.to_int())
  }
  hash_mirrored_bytes(logical, hash, bytes)
  if ended {
    buffer.hash = Some(mirror.physical_hash)
  }
  project_array_body_usage(
    physical,
    logical,
    remaining,
    logical.max_nodes - mirror.prefix_nodes,
    mirror.prefix_depth,
  )
  mirror.started = true
  mirror.ended = ended
  mirror.payload = Some(payload)
  part
}

///|
fn hash_mirrored_bytes(
  writer : Writer,
  hash : @sha256.Hasher,
  bytes : Bytes,
) -> Unit raise EncodeFailure {
  @sha256.update(hash, bytes) catch {
    @sha256.ClosedHasher => fail(writer, ClosedWriter)
    @sha256.MessageTooLong => fail(writer, OutputLimit)
    @sha256.InvalidAsciiRange => fail(writer, InvalidUnicode)
  }
}

///|
/// Transfer the exact physical UTF-8 chunk already shared with the logical
/// writer. Each drain can transfer its chunk at most once.
pub fn ArrayHashMirror::take_payload(mirror : Self) -> Bytes? {
  let payload = mirror.payload
  mirror.payload = None
  payload
}

///|
priv struct StreamingArrayProjection {
  logical : Writer
  physical_hash : @sha256.Hasher
  byte_offset : Int32
  node_offset : Int32
  depth_limit : Int32
  mut depth_floor : Int32
}

///|
/// Share the canonical body of independently opened arrays. Each writer owns
/// its own framing and limits. Only the physical writer accepts body values.
pub fn start_streaming_array_hash_mirror(
  physical : Writer,
  logical : Writer,
) -> Unit raise EncodeFailure {
  let buffer = checked_array_hash_projection(physical, logical, false)
  // Use the original writer checks with the tighter of the two policies.
  // The offset changes the ceiling and remaining slots by the same amount,
  // so used bytes and nodes are still the physical document's exact counts.
  let byte_offset = Int32::max(
    0,
    physical.remaining_bytes - logical.remaining_bytes,
  )
  let node_offset = Int32::max(
    0,
    physical.remaining_nodes - logical.remaining_nodes,
  )
  let depth_limit = physical.max_depth
  physical.max_bytes -= byte_offset
  physical.remaining_bytes -= byte_offset
  physical.max_nodes -= node_offset
  physical.remaining_nodes -= node_offset
  physical.max_depth = Int32::min(
    depth_limit,
    logical.max_depth - (logical.frames.length() - 1),
  )
  buffer.streaming_projection = Some({
    logical,
    physical_hash: buffer.take_projection_hash(),
    byte_offset,
    node_offset,
    depth_limit,
    depth_floor: 0,
  })
}

///|
/// Return delimiter emission to the original writers after the shared body.
pub fn end_streaming_array_hash_mirror(
  physical : Writer,
) -> Unit raise EncodeFailure {
  idle(physical)
  guard physical.frames.length() == 1 &&
    physical.frames[0] is ArrayItems(_) &&
    physical.output is BufferedHashOutput(buffer) &&
    buffer.streaming_projection is Some(pair) else {
    fail(physical, InvalidStructure)
  }
  let logical = pair.logical
  idle(logical)
  guard logical.frames.last() is Some(ArrayItems(true)) else {
    fail(physical, InvalidStructure)
  }
  // Only the body was shared. The independent opening brackets are already
  // counted, and the closing delimiters still go to the original writers.
  project_array_body_usage(
    physical,
    logical,
    logical.remaining_bytes - array_projection_body_bytes(physical),
    logical.remaining_nodes,
    logical.frames.length() - 1,
  )
  physical.max_bytes += pair.byte_offset
  physical.remaining_bytes += pair.byte_offset
  physical.max_nodes += pair.node_offset
  physical.remaining_nodes += pair.node_offset
  physical.max_depth = pair.depth_limit
  buffer.hash = Some(pair.physical_hash)
  buffer.streaming_projection = None
}
