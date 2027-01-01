///|
/// Stateful bounded JSON emission. A failed operation closes the writer.
/// Errors are typed; partial output is never available through finalization.
#derive(Eq, Debug)
pub(all) suberror EncodeFailure {
  InvalidStructure
  InvalidUnicode
  InvalidNumber
  OutputLimit
  ClosedWriter
}

///|
priv enum Frame {
  RetiredFrame
  ArrayItems(Bool)
  ObjectKey(Bool, Map[String, Unit])
  ObjectValue(Map[String, Unit])
  OrderedObject(OrderedObjectFrame)
}

///|
/// The key/value state stays on its original frame for the entire object.
priv struct OrderedObjectFrame {
  mut previous : String
  mut fields : Int32
  mut expects_value : Bool
}

///|
priv enum OutputSink {
  TextOutput(StringBuilder)
  MeasureOutput
  MeasureRowOutput(Int32, Ref[Int32])
  GeometryOutput(ConstructionGeometryState)
  KeyGeometryOutput(ConstructionGeometryState, ConstructionKeyCensus)
  // Only the closed managed dependency measurer uses this sink. Its keys
  // must already be in canonical order; the existing ordered lane verifies
  // uniqueness without an input-sized key Map. It retains no output text.
  WorkGeometryOutput(ConstructionGeometryState, (Int32) -> Bool, Bool)
  WorkTextOutput(StringBuilder, (Int32) -> Bool)
  HashOutput(@sha256.Hasher)
  WorkHashOutput(@sha256.Hasher, (Int32) -> Bool)
  BufferedHashOutput(BufferedHash)
  BufferedTextOutput(BufferedText)
  CompareOutput(ComparedText)
  WorkCompareOutput(ComparedText, (Int32) -> Bool)
}

///|
priv struct ComparedText {
  mut expected : String
  mut offset : Int32
  mut equal : Bool
}

///|
fn compare_unit(output : ComparedText, unit : Int32) -> Unit {
  if output.offset >= output.expected.length() ||
    output.expected[output.offset].to_int() != unit {
    output.equal = false
  }
  output.offset += 1
}

///|
fn compare_range(
  output : ComparedText,
  text : String,
  start : Int32,
  end : Int32,
) -> Unit {
  for index in start..<end {
    compare_unit(output, text[index].to_int())
  }
}

///|
/// Compare the complete encoded text without retaining provisional fragments.
/// Mismatch does not short-circuit structural, Unicode or resource checks.
pub fn comparing_writer(
  expected : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Writer raise EncodeFailure {
  create_writer(
    max_bytes,
    max_nodes,
    max_depth,
    CompareOutput({ expected, offset: 0, equal: true, }),
  )
}

///|
// One bounded provisional batch, never a relation-sized text accumulator.
// Draining transfers bytes, not permission to publish a completed document.
priv struct BufferedHash {
  // A linked array mirror holds the hasher until its last drain.
  mut hash : @sha256.Hasher?
  mut streaming_projection : StreamingArrayProjection?
  mut text : StringBuilder?
  limit : Int32
  mut bytes : Int32
}

///|
// Exact bounded comparison fragments need text and usage, not a digest.
priv struct BufferedText {
  mut text : StringBuilder
  limit : Int32
  mut bytes : Int32
}

///|
// Keep the writer's original single scalar control slot. Above zero is the
// requested byte count from an actual refusal.
priv struct WriterState(Int32)

///|
let writer_open : WriterState = WriterState(-1)

///|
let writer_closed : WriterState = WriterState(0)

///|
struct Writer {
  mut output : OutputSink
  mut frames : Array[Frame]
  mut max_bytes : Int32
  mut max_nodes : Int32
  mut peak_depth : Int32
  mut remaining_bytes : Int32
  mut remaining_nodes : Int32
  mut max_depth : Int32
  mut root_written : Bool
  mut string_active : Bool
  mut state : WriterState
}

///|
/// Caller-provided UTF-8 byte, value-node and open-container depth limits.
/// Scalar roots have depth zero; object keys are not separate value nodes.
pub fn writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Writer raise EncodeFailure {
  create_writer(max_bytes, max_nodes, max_depth, TextOutput(StringBuilder()))
}

///|
/// Same admission, escaping and budget rules; no output text is retained.
pub fn measuring_writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Writer raise EncodeFailure {
  create_writer(max_bytes, max_nodes, max_depth, MeasureOutput)
}

///|
/// Measure a physical JSON row without retaining text. The decoded UTF-8
/// allowance counts both keys and string values, before JSON escaping.
pub fn measuring_row_writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_text_bytes : Int32,
) -> Writer raise EncodeFailure {
  if max_text_bytes < 0 {
    raise OutputLimit
  }
  create_writer(
    max_bytes,
    max_nodes,
    max_depth,
    MeasureRowOutput(max_text_bytes, Ref(max_text_bytes)),
  )
}

///|
fn create_writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  output : OutputSink,
) -> Writer raise EncodeFailure {
  if max_bytes < 0 || max_nodes < 1 || max_depth < 0 {
    raise OutputLimit
  }
  {
    output,
    frames: [],
    max_bytes,
    max_nodes,
    peak_depth: 0,
    remaining_bytes: max_bytes,
    remaining_nodes: max_nodes,
    max_depth,
    root_written: false,
    string_active: false,
    state: writer_open,
  }
}

///|
/// Hash the same bounded UTF-8 stream without retaining serialized output.
pub fn hashing_writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Writer raise EncodeFailure {
  create_writer(max_bytes, max_nodes, max_depth, HashOutput(@sha256.hasher()))
}

///|
/// Emit and hash the same canonical stream in one traversal. The caller drains
/// provisional text between bounded batches and owns storage/I/O/backpressure.
/// No callback, file handle or platform-specific dependency enters this writer.
/// A batch overflow closes the writer, just like an aggregate output overflow.
pub fn buffered_hashing_writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_buffer_bytes : Int32,
) -> Writer raise EncodeFailure {
  if max_buffer_bytes < 0 {
    raise OutputLimit
  }
  create_writer(
    max_bytes,
    max_nodes,
    max_depth,
    BufferedHashOutput({
      hash: Some(@sha256.hasher()),
      streaming_projection: None,
      text: Some(StringBuilder()),
      limit: max_buffer_bytes,
      bytes: 0,
    }),
  )
}

///|
/// Bounded provisional text with the same cumulative structural limits as the
/// hashing sink. No digest is constructed or available from this writer.
pub fn buffered_writer(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_buffer_bytes : Int32,
) -> Writer raise EncodeFailure {
  if max_buffer_bytes < 0 {
    raise OutputLimit
  }
  create_writer(
    max_bytes,
    max_nodes,
    max_depth,
    BufferedTextOutput({
      text: StringBuilder(),
      limit: max_buffer_bytes,
      bytes: 0,
    }),
  )
}

///|
/// Drain only the current bounded text fragment, retaining aggregate limits.
pub fn drain_buffered_output(w : Writer) -> String raise EncodeFailure {
  active(w)
  guard w.output is BufferedTextOutput(buffer) else {
    fail(w, InvalidStructure)
  }
  let text = buffer.text.to_string()
  // A drained native String can share the old backing. Replace the builder
  // with its one-slot initial state rather than zeroing the old capacity.
  buffer.text = StringBuilder()
  buffer.bytes = 0
  text
}

///|
/// Complete a drained bounded text writer without manufacturing a digest.
pub fn finish_buffered_usage(
  w : Writer,
) -> (Int32, Int32, Int32) raise EncodeFailure {
  active(w)
  guard w.output is BufferedTextOutput(buffer) else {
    fail(w, InvalidStructure)
  }
  if buffer.bytes != 0 {
    fail(w, InvalidStructure)
  }
  finish_state(w)
  (
    w.max_bytes - w.remaining_bytes,
    w.max_nodes - w.remaining_nodes,
    w.peak_depth,
  )
}

///|
/// Drop the provisional text backing while preserving the same cumulative and
/// per-batch byte limits and SHA-256 state.
pub fn keep_buffered_hash_only(w : Writer) -> Unit raise EncodeFailure {
  active(w)
  guard w.output is BufferedHashOutput(buffer) &&
    (buffer.hash is Some(_) || buffer.streaming_projection is Some(_)) else {
    fail(w, InvalidStructure)
  }
  buffer.text = None
}

///|
/// Provisional canonical UTF-8 text only. Concatenate in drain order; draining
/// neither finalizes the document nor resets aggregate byte/node/depth limits.
/// All pending text must be drained before finish_hash[_usage].
pub fn drain_hash_output(w : Writer) -> String raise EncodeFailure {
  active(w)
  guard w.output is BufferedHashOutput(buffer) &&
    (buffer.hash is Some(_) || buffer.streaming_projection is Some(_)) else {
    fail(w, InvalidStructure)
  }
  drain_buffered_hash_fragment(buffer)
}

///|
fn drain_buffered_hash_fragment(buffer : BufferedHash) -> String {
  buffer.bytes = 0
  match buffer.text {
    Some(text) => {
      let part = text.to_string()
      text.reset()
      part
    }
    None => ""
  }
}

///|
/// Discard provisional text and frames after the physical emitter stops.
/// Idempotent, including failed writers; cancellation cannot finalize output.
pub fn cancel_writer(w : Writer) -> Unit {
  if !w.is_closed() {
    w.state = writer_closed
  }
  w.string_active = false
  for index in 0..<w.frames.length() {
    w.frames[index] = RetiredFrame
  }
  w.frames.clear()
  match w.output {
    TextOutput(text) | WorkTextOutput(text, _) => text.reset()
    BufferedHashOutput(buffer) => {
      buffer.streaming_projection = None
      buffer.text = None
      buffer.bytes = 0
    }
    BufferedTextOutput(buffer) => {
      buffer.text = StringBuilder()
      buffer.bytes = 0
    }
    CompareOutput(output) | WorkCompareOutput(output, _) => output.expected = ""
    MeasureOutput
    | MeasureRowOutput(_, _)
    | GeometryOutput(_)
    | KeyGeometryOutput(_, _)
    | WorkGeometryOutput(_, _, _)
    | HashOutput(_)
    | WorkHashOutput(_, _) => ()
  }
}

///|
fn reserve_buffer(w : Writer, bytes : Int32) -> Unit raise EncodeFailure {
  if w.output is BufferedHashOutput(buffer) {
    if bytes > buffer.limit - buffer.bytes {
      fail(w, OutputLimit)
    }
    buffer.bytes += bytes
  } else if w.output is BufferedTextOutput(buffer) {
    if bytes > buffer.limit - buffer.bytes {
      fail(w, OutputLimit)
    }
    buffer.bytes += bytes
  }
}

///|
fn hash_byte(
  w : Writer,
  h : @sha256.Hasher,
  byte : Int32,
) -> Unit raise EncodeFailure {
  if w.output is WorkHashOutput(_, _) {
    construction_work_step(w, 1)
  }
  @sha256.update_byte(h, byte.to_byte()) catch {
    @sha256.ClosedHasher => fail(w, ClosedWriter)
    @sha256.MessageTooLong => fail(w, OutputLimit)
    @sha256.InvalidAsciiRange => fail(w, InvalidUnicode)
  }
}

///|
fn hash_ascii_range(
  w : Writer,
  h : @sha256.Hasher,
  text : String,
  start : Int32,
  end : Int32,
) -> Unit raise EncodeFailure {
  if w.output is WorkHashOutput(_, _) {
    construction_work_step(w, end - start)
  }
  @sha256.update_ascii_range(h, text, start, end) catch {
    @sha256.ClosedHasher => fail(w, ClosedWriter)
    @sha256.MessageTooLong => fail(w, OutputLimit)
    @sha256.InvalidAsciiRange => fail(w, InvalidUnicode)
  }
}

///|
fn hash_streaming_ascii_range(
  w : Writer,
  buffer : BufferedHash,
  text : String,
  start : Int32,
  end : Int32,
) -> Unit raise EncodeFailure {
  if buffer.streaming_projection is Some(pair) &&
    pair.logical.output is HashOutput(logical_hash) {
    hash_ascii_range(w, pair.physical_hash, text, start, end)
    hash_ascii_range(w, logical_hash, text, start, end)
  }
}

///|
fn hash_scalar(
  w : Writer,
  h : @sha256.Hasher,
  scalar : Int32,
) -> Unit raise EncodeFailure {
  if scalar < 128 {
    hash_byte(w, h, scalar)
  } else if scalar < 2048 {
    hash_byte(w, h, 0xc0 | (scalar >> 6))
    hash_byte(w, h, 0x80 | (scalar & 63))
  } else if scalar < 65536 {
    hash_byte(w, h, 0xe0 | (scalar >> 12))
    hash_byte(w, h, 0x80 | ((scalar >> 6) & 63))
    hash_byte(w, h, 0x80 | (scalar & 63))
  } else {
    hash_byte(w, h, 0xf0 | (scalar >> 18))
    hash_byte(w, h, 0x80 | ((scalar >> 12) & 63))
    hash_byte(w, h, 0x80 | ((scalar >> 6) & 63))
    hash_byte(w, h, 0x80 | (scalar & 63))
  }
}

///|
fn[T] fail(w : Writer, error : EncodeFailure) -> T raise EncodeFailure {
  w.state = writer_closed
  raise error
}

///|
fn[T] fail_output_bytes(w : Writer, requested : Int32) -> T raise EncodeFailure {
  w.state = WriterState(requested)
  raise OutputLimit
}

///|
fn Writer::is_closed(self : Writer) -> Bool {
  let WriterState(state) = self.state
  state >= 0
}

///|
fn active(w : Writer) -> Unit raise EncodeFailure {
  if w.is_closed() {
    raise ClosedWriter
  }
}

///|
fn idle(w : Writer) -> Unit raise EncodeFailure {
  active(w)
  if w.string_active {
    fail(w, InvalidStructure)
  }
}

///|
fn ascii(w : Writer, text : String) -> Unit raise EncodeFailure {
  if text.length() > w.remaining_bytes {
    fail_output_bytes(w, text.length())
  }
  reserve_buffer(w, text.length())
  w.remaining_bytes -= text.length()
  match w.output {
    TextOutput(output) | WorkTextOutput(output, _) => output.write_string(text)
    MeasureOutput
    | MeasureRowOutput(_, _)
    | GeometryOutput(_)
    | KeyGeometryOutput(_, _)
    | WorkGeometryOutput(_, _, _) => ()
    CompareOutput(output) | WorkCompareOutput(output, _) =>
      compare_range(output, text, 0, text.length())
    BufferedTextOutput(buffer) => buffer.text.write_string(text)
    HashOutput(h) | WorkHashOutput(h, _) =>
      hash_ascii_range(w, h, text, 0, text.length())
    BufferedHashOutput(buffer) => {
      if buffer.hash is Some(hash) {
        hash_ascii_range(w, hash, text, 0, text.length())
      } else {
        hash_streaming_ascii_range(w, buffer, text, 0, text.length())
      }
      if buffer.text is Some(output) {
        output.write_string(text)
      }
    }
  }
}

///|
fn charge_decoded_text(
  remaining : Ref[Int32],
  bytes : Int32,
  w : Writer,
) -> Unit raise EncodeFailure {
  if bytes > remaining.val {
    fail(w, OutputLimit)
  }
  remaining.val -= bytes
}

///|
fn quoted_contents(
  w : Writer,
  text : String,
  start : Int32,
  end : Int32,
  prefix~ : String = "",
) -> Int32 raise EncodeFailure {
  let decoded_text = match w.output {
    MeasureRowOutput(_, remaining) => Some(remaining)
    _ => None
  }
  let mut i = start
  while i < end {
    let source = if i < prefix.length() { prefix } else { text }
    let offset = if i < prefix.length() { 0 } else { prefix.length() }
    let unit = source[i - offset].to_int()
    if unit >= 32 && unit < 128 && unit != 34 && unit != 92 {
      // Bounded ASCII spans avoid a builder append and buffer reservation for
      // every ordinary character. Inspect at most one byte beyond the current
      // allowance, preserving limit failure before a later invalid surrogate.
      let capacity = match w.output {
        BufferedHashOutput(buffer) =>
          Int32::min(w.remaining_bytes, buffer.limit - buffer.bytes)
        BufferedTextOutput(buffer) =>
          Int32::min(w.remaining_bytes, buffer.limit - buffer.bytes)
        _ => w.remaining_bytes
      }
      let bound = Int32::min(256, capacity)
      let start = i
      let source_end = offset + source.length()
      while i < end && i < source_end && i - start <= bound {
        let next = source[i - offset].to_int()
        if next < 32 || next >= 128 || next == 34 || next == 92 {
          break
        }
        i += 1
      }
      ascii_span(w, source, start - offset, i - offset)
      if decoded_text is Some(remaining) {
        charge_decoded_text(remaining, i - start, w)
      }
      continue
    }
    if unit < 128 && decoded_text is Some(remaining) {
      charge_decoded_text(remaining, 1, w)
    }
    match unit {
      0x22 => ascii(w, "\\\"")
      0x5c => ascii(w, "\\\\")
      8 => ascii(w, "\\b")
      12 => ascii(w, "\\f")
      10 => ascii(w, "\\n")
      13 => ascii(w, "\\r")
      9 => ascii(w, "\\t")
      _ if unit < 32 => {
        let digits = "0123456789abcdef"
        ascii(w, "\\u00")
        ascii(w, digits[(unit >> 4) & 15].to_int().unsafe_to_char().to_string())
        ascii(w, digits[unit & 15].to_int().unsafe_to_char().to_string())
      }
      _ => {
        let scalar = if unit >= 0xd800 && unit <= 0xdbff {
          if i + 1 >= prefix.length() + text.length() {
            fail(w, InvalidUnicode)
          }
          let low = if i + 1 < prefix.length() {
            prefix[i + 1].to_int()
          } else {
            text[i + 1 - prefix.length()].to_int()
          }
          if low < 0xdc00 || low > 0xdfff {
            fail(w, InvalidUnicode)
          }
          i += 1
          0x10000 + ((unit - 0xd800) << 10) + low - 0xdc00
        } else if unit >= 0xdc00 && unit <= 0xdfff {
          fail(w, InvalidUnicode)
        } else {
          unit
        }
        let bytes = if scalar < 128 {
          1
        } else if scalar < 2048 {
          2
        } else if scalar < 65536 {
          3
        } else {
          4
        }
        if bytes > w.remaining_bytes {
          fail_output_bytes(w, bytes)
        }
        if decoded_text is Some(remaining) {
          charge_decoded_text(remaining, bytes, w)
        }
        reserve_buffer(w, bytes)
        w.remaining_bytes -= bytes
        match w.output {
          TextOutput(output) | WorkTextOutput(output, _) =>
            output.write_char(scalar.unsafe_to_char())
          MeasureOutput
          | MeasureRowOutput(_, _)
          | GeometryOutput(_)
          | KeyGeometryOutput(_, _)
          | WorkGeometryOutput(_, _, _) => ()
          CompareOutput(output) | WorkCompareOutput(output, _) =>
            if scalar < 65536 {
              compare_unit(output, scalar)
            } else {
              compare_unit(output, 0xd800 + ((scalar - 65536) >> 10))
              compare_unit(output, 0xdc00 + ((scalar - 65536) & 1023))
            }
          BufferedTextOutput(buffer) =>
            buffer.text.write_char(scalar.unsafe_to_char())
          HashOutput(h) | WorkHashOutput(h, _) => hash_scalar(w, h, scalar)
          BufferedHashOutput(buffer) => {
            if buffer.hash is Some(hash) {
              hash_scalar(w, hash, scalar)
            } else if buffer.streaming_projection is Some(pair) &&
              pair.logical.output is HashOutput(logical_hash) {
              hash_scalar(w, pair.physical_hash, scalar)
              hash_scalar(w, logical_hash, scalar)
            }
            if buffer.text is Some(output) {
              output.write_char(scalar.unsafe_to_char())
            }
          }
        }
      }
    }
    i += 1
  }
  i
}

///|
fn quoted(
  w : Writer,
  text : String,
  key~ : Bool = false,
) -> Unit raise EncodeFailure {
  ascii(w, "\"")
  let before = w.remaining_bytes
  quoted_contents(w, text, 0, text.length()) |> ignore
  if key {
    observe_construction_key_extent(w, before - w.remaining_bytes)
  }
  ascii(w, "\"")
  observe_construction_text(w, text.length(), value=!key)
}

///|
fn ascii_span_view(text : String, start : Int32, end : Int32) -> StringView {
  guard start >= 0 && start <= end && end <= text.length() else {
    abort("Invalid index for View")
  }
  text.unsafe_view(start~, end~)
}

///|
// Only quoted() calls this with a checked printable-ASCII slice, at most 257
// bytes. Measurement/hashing allocate no substring; text sinks append once.
// The span is already validated ASCII. Use a bounds-only view so a malformed
// following code unit reaches our typed Unicode check, not String::sub panic.
fn ascii_span(
  w : Writer,
  text : String,
  start : Int32,
  end : Int32,
) -> Unit raise EncodeFailure {
  let size = end - start
  if size > w.remaining_bytes {
    fail_output_bytes(w, size)
  }
  reserve_buffer(w, size)
  w.remaining_bytes -= size
  match w.output {
    MeasureOutput
    | MeasureRowOutput(_, _)
    | GeometryOutput(_)
    | KeyGeometryOutput(_, _)
    | WorkGeometryOutput(_, _, _) => ()
    CompareOutput(output) | WorkCompareOutput(output, _) =>
      compare_range(output, text, start, end)
    TextOutput(output) | WorkTextOutput(output, _) =>
      output.write_view(ascii_span_view(text, start, end))
    BufferedTextOutput(buffer) =>
      buffer.text.write_view(ascii_span_view(text, start, end))
    HashOutput(hash) | WorkHashOutput(hash, _) =>
      hash_ascii_range(w, hash, text, start, end)
    BufferedHashOutput(buffer) => {
      if buffer.hash is Some(hash) {
        hash_ascii_range(w, hash, text, start, end)
      } else {
        hash_streaming_ascii_range(w, buffer, text, start, end)
      }
      if buffer.text is Some(output) {
        output.write_view(ascii_span_view(text, start, end))
      }
    }
  }
}

///|
fn value_start(w : Writer) -> Unit raise EncodeFailure {
  idle(w)
  construction_work_step(w, 1)
  if w.remaining_nodes <= 0 {
    fail(w, OutputLimit)
  }
  if w.frames.is_empty() {
    if w.root_written {
      fail(w, InvalidStructure)
    }
    w.root_written = true
  } else {
    let index = w.frames.length() - 1
    match w.frames[index] {
      ArrayItems(first) => {
        if !first {
          ascii(w, ",")
        }
        w.frames[index] = ArrayItems(false)
      }
      RetiredFrame | ObjectKey(_, _) => fail(w, InvalidStructure)
      ObjectValue(keys) => w.frames[index] = ObjectKey(false, keys)
      OrderedObject(frame) => {
        if !frame.expects_value {
          fail(w, InvalidStructure)
        }
        frame.expects_value = false
      }
    }
  }
  w.remaining_nodes -= 1
}

///|
pub fn null_value(w : Writer) -> Unit raise EncodeFailure {
  value_start(w)
  ascii(w, "null")
}

///|
pub fn bool_value(w : Writer, value : Bool) -> Unit raise EncodeFailure {
  value_start(w)
  ascii(w, if value { "true" } else { "false" })
}

///|
/// Exact UTF-8 length for the plain decimal spelling of a small binary64 integer.
pub fn canonical_small_integer_byte_count(value : Double) -> Int32? {
  guard value >= -999999.0 &&
    value <= 999999.0 &&
    value.reinterpret_as_uint64() != 0x8000000000000000UL else {
    return None
  }
  let integer = value.to_int()
  guard integer.to_double() == value else { return None }
  let magnitude = Int32::abs(integer)
  let digits = if magnitude < 10 {
    1
  } else if magnitude < 100 {
    2
  } else if magnitude < 1000 {
    3
  } else if magnitude < 10000 {
    4
  } else if magnitude < 100000 {
    5
  } else {
    6
  }
  Some(digits + (if integer < 0 { 1 } else { 0 }))
}

///|
/// Upper bound for the canonical UTF-8 spelling of an admitted binary64.
/// The longest fixed spelling has a sign, "0.", five leading zeroes, and
/// seventeen significant digits. Scientific notation uses fewer bytes.
pub fn canonical_number_wire_byte_bound() -> Int32 {
  25
}

///|
/// Finite binary64 spelling only; NaN, infinities and negative zero are rejected.
pub fn number_value(w : Writer, value : Double) -> Unit raise EncodeFailure {
  active(w)
  construction_work_step(w, canonical_number_wire_byte_bound())
  if value.is_nan() ||
    value.is_inf() ||
    value.reinterpret_as_uint64() == 0x8000000000000000UL {
    fail(w, InvalidNumber)
  }
  value_start(w)
  if w.output is MeasureOutput &&
    canonical_small_integer_byte_count(value) is Some(bytes) {
    if bytes > w.remaining_bytes {
      fail_output_bytes(w, bytes)
    }
    w.remaining_bytes -= bytes
    return
  }
  ascii(w, value.to_string())
}

///|
/// Write exact decimal text as the JSON number with the same digits; the
/// text is copied, not converted through binary64. The
/// text is `-?(0|[1-9][0-9]*)(\.[0-9]+)?`: no exponent, no leading `+`, no
/// redundant leading zero, and no negative zero.
pub fn decimal_number_value(
  w : Writer,
  text : String,
) -> Unit raise EncodeFailure {
  active(w)
  let size = text.length()
  construction_work_step(w, size)
  let start = if size > 0 && text[0] == '-' { 1 } else { 0 }
  let mut index = start
  let mut nonzero = false
  while index < size && text[index] >= '0' && text[index] <= '9' {
    nonzero = nonzero || text[index] != '0'
    index += 1
  }
  let integer_digits = index - start
  if integer_digits == 0 || (integer_digits > 1 && text[start] == '0') {
    fail(w, InvalidNumber)
  }
  if index < size {
    if text[index] != '.' || index + 1 == size {
      fail(w, InvalidNumber)
    }
    index += 1
    while index < size {
      if text[index] < '0' || text[index] > '9' {
        fail(w, InvalidNumber)
      }
      nonzero = nonzero || text[index] != '0'
      index += 1
    }
  }
  if start == 1 && !nonzero {
    fail(w, InvalidNumber)
  }
  value_start(w)
  ascii(w, text)
}

///|
/// Escapes without normalization. Unpaired UTF-16 surrogates are rejected.
pub fn string_value(w : Writer, value : String) -> Unit raise EncodeFailure {
  value_start(w)
  construction_work_step(w, value.length())
  quoted(w, value)
}

///|
/// Exclusive unfinished string emission into the existing writer. The cursor
/// borrows the source and keeps the writer's aggregate limits; it is not a
/// second buffer or a separately finalizable document.
struct StringEmitCursor {
  writer : Writer
  prefix : String
  text : String
  mut position : Int32
  mut done : Bool
}

///|
pub fn start_string_value(
  w : Writer,
  text : String,
) -> StringEmitCursor raise EncodeFailure {
  start_prefixed_string_value(w, "", text)
}

///|
/// Borrow both spelling segments without concatenating them. This emits one
/// logical String, including a surrogate pair crossing the segment boundary.
/// No normalization, second document or extra construction node is introduced.
pub fn start_prefixed_string_value(
  w : Writer,
  prefix : String,
  text : String,
) -> StringEmitCursor raise EncodeFailure {
  active(w)
  if text.length() > 2147483647 - prefix.length() {
    fail(w, OutputLimit)
  }
  value_start(w)
  construction_work_step(w, prefix.length() + text.length())
  ascii(w, "\"")
  w.string_active = true
  { writer: w, prefix, text, position: 0, done: false, }
}

///|
/// Emit up to 64 UTF-16 units, completing a crossing surrogate pair, using
/// the same escaping, byte limits and sinks as synchronous string emission.
pub fn advance_string_value(
  cursor : StringEmitCursor,
) -> Bool raise EncodeFailure {
  if cursor.done {
    raise ClosedWriter
  }
  let w = cursor.writer
  active(w)
  // The String span was charged at start, but its synchronous view may have
  // expired before this resumed chunk. Zero validates the view without work.
  construction_work_step(w, 0)
  if !w.string_active {
    fail(w, InvalidStructure)
  }
  let length = cursor.prefix.length() + cursor.text.length()
  let end = cursor.position + Int32::min(64, length - cursor.position)
  cursor.position = quoted_contents(
    w,
    cursor.text,
    cursor.position,
    end,
    prefix=cursor.prefix,
  )
  if cursor.position == length {
    ascii(w, "\"")
    w.string_active = false
    cursor.done = true
    observe_construction_text(w, length, value=true)
    true
  } else {
    false
  }
}

///|
/// Cancel only an unfinished cursor. The caller still owns the writer, but
/// its incomplete string can never be finalized or continued by another owner.
pub fn cancel_string_value(cursor : StringEmitCursor) -> Unit {
  if !cursor.done {
    cursor.done = true
    cancel_writer(cursor.writer)
  }
}

///|
pub fn begin_array(w : Writer) -> Unit raise EncodeFailure {
  value_start(w)
  if w.frames.length() >= w.max_depth {
    fail(w, OutputLimit)
  }
  ascii(w, "[")
  w.frames.push(ArrayItems(true))
  observe_construction_container(w, object=false)
  w.peak_depth = w.peak_depth.max(w.frames.length())
}

///|
pub fn begin_object(w : Writer) -> Unit raise EncodeFailure {
  value_start(w)
  if w.frames.length() >= w.max_depth {
    fail(w, OutputLimit)
  }
  ascii(w, "{")
  match w.output {
    WorkGeometryOutput(_, _, _)
    | WorkTextOutput(_, _)
    | WorkHashOutput(_, _)
    | WorkCompareOutput(_, _) => push_ordered_object_frame(w)
    _ => w.frames.push(ObjectKey(true, Map([])))
  }
  observe_construction_container(w, object=true)
  w.peak_depth = w.peak_depth.max(w.frames.length())
}

///|
fn push_ordered_object_frame(w : Writer) -> Unit {
  w.frames.push(
    OrderedObject({ previous: "", fields: 0, expects_value: false, }),
  )
}

///|
/// An object whose keys must be strictly increasing in canonical UTF-16 order.
/// This checked lane borrows only the previous key instead of hashing whole
/// keys. It does not permit omission of uniqueness or Unicode validation.
pub fn begin_ordered_object(w : Writer) -> Unit raise EncodeFailure {
  value_start(w)
  if w.frames.length() >= w.max_depth {
    fail(w, OutputLimit)
  }
  ascii(w, "{")
  push_ordered_object_frame(w)
  observe_construction_container(w, object=true)
  w.peak_depth = w.peak_depth.max(w.frames.length())
}

///|
struct OrderedKeyEmitCursor {
  writer : Writer
  text : String
  previous : String?
  mut position : Int32
  mut phase : Int32
  mut done : Bool
}

///|
fn ordered_object_key_frame(
  w : Writer,
) -> OrderedObjectFrame raise EncodeFailure {
  let index = w.frames.length() - 1
  guard index >= 0 &&
    w.frames[index] is OrderedObject(frame) &&
    !frame.expects_value else {
    fail(w, InvalidStructure)
  }
  frame
}

///|
fn check_ordered_key_entry(
  w : Writer,
  name : String,
) -> OrderedObjectFrame raise EncodeFailure {
  idle(w)
  let frame = ordered_object_key_frame(w)
  // Reject the UTF-16 lower bound before touching the previous key. Exact
  // escaping and punctuation still use the existing bounded writer below.
  if name.length() > w.remaining_bytes {
    fail_output_bytes(w, name.length())
  }
  frame
}

///|
fn enter_ordered_key(
  w : Writer,
  name : String,
) -> OrderedObjectFrame raise EncodeFailure {
  let frame = check_ordered_key_entry(w, name)
  // One bounded ordering pass and one quoting pass over the borrowed name.
  // Charge before either scan, including a later duplicate/order refusal.
  construction_work_step(w, name.length())
  if !construction_census_mode(w) {
    construction_work_step(w, name.length())
  }
  construction_work_step(w, 1)
  w.string_active = true
  observe_construction_field(w)
  frame
}

///|
pub fn start_ordered_key(
  w : Writer,
  name : String,
) -> OrderedKeyEmitCursor raise EncodeFailure {
  let frame = enter_ordered_key(w, name)
  let previous = if frame.fields == 0 { None } else { Some(frame.previous) }
  {
    writer: w,
    text: name,
    previous,
    position: 0,
    phase: if construction_census_mode(w) {
      1
    } else {
      0
    },
    done: false,
  }
}

///|
fn finish_ordered_key(w : Writer, name : String) -> Unit raise EncodeFailure {
  ascii(w, "\":")
  complete_ordered_key(w, name)
}

///|
fn complete_ordered_key(w : Writer, name : String) -> Unit raise EncodeFailure {
  update_ordered_key(w, name)
  observe_construction_text(w, name.length(), value=false)
}

///|
fn update_ordered_key(w : Writer, name : String) -> Unit raise EncodeFailure {
  let frame = ordered_object_key_frame(w)
  frame.previous = name
  frame.fields += 1
  frame.expects_value = true
  w.string_active = false
}

///|
/// Check at most 64 ordering units, or emit at most 64 UTF-16 units with a
/// crossing surrogate pair. No key hash, substring or unbounded equality scan.
pub fn advance_ordered_key(
  cursor : OrderedKeyEmitCursor,
) -> Bool raise EncodeFailure {
  if cursor.done {
    raise ClosedWriter
  }
  let w = cursor.writer
  active(w)
  construction_work_step(w, 0)
  if !w.string_active {
    fail(w, InvalidStructure)
  }
  match cursor.phase {
    0 => {
      if cursor.previous is Some(previous) {
        for _ in 0..<64 {
          if cursor.position == previous.length() ||
            cursor.position == cursor.text.length() {
            if previous.length() >= cursor.text.length() {
              fail(w, InvalidStructure)
            }
            cursor.phase = 1
            break
          }
          let left = previous[cursor.position]
          let right = cursor.text[cursor.position]
          if left != right {
            if left > right {
              fail(w, InvalidStructure)
            }
            cursor.phase = 1
            break
          }
          cursor.position += 1
        }
      } else {
        cursor.phase = 1
      }
      false
    }
    1 => {
      if cursor.previous is Some(_) {
        ascii(w, ",")
      }
      ascii(w, "\"")
      cursor.position = 0
      if w.output is KeyGeometryOutput(_, census) {
        census.start_remaining = w.remaining_bytes
      }
      cursor.phase = 2
      false
    }
    2 => {
      let end = cursor.position +
        Int32::min(64, cursor.text.length() - cursor.position)
      cursor.position = quoted_contents(w, cursor.text, cursor.position, end)
      if cursor.position == cursor.text.length() {
        if w.output is KeyGeometryOutput(_, census) {
          observe_construction_key_extent(
            w,
            census.start_remaining - w.remaining_bytes,
          )
        }
        finish_ordered_key(w, cursor.text)
        cursor.done = true
        true
      } else {
        false
      }
    }
    _ => fail(w, InvalidStructure)
  }
}

///|
pub fn cancel_ordered_key(cursor : OrderedKeyEmitCursor) -> Unit {
  if !cursor.done {
    cursor.done = true
    cancel_writer(cursor.writer)
  }
}

///|
/// One ordered field's exact short ASCII spelling, including its separator.
struct PreparedOrderedAsciiKey {
  name : String
  fragment : String
}

///|
pub fn prepare_ordered_ascii_key(name : String) -> PreparedOrderedAsciiKey? {
  if name.length() > 64 {
    return None
  }
  for unit in name {
    if unit < ' ' || unit > '~' || unit == '"' || unit == '\\' {
      return None
    }
  }
  Some({ name, fragment: ",\"" + name + "\":", })
}

///|
pub fn ordered_prepared_ascii_key(
  w : Writer,
  key : PreparedOrderedAsciiKey,
) -> Unit raise EncodeFailure {
  // Ordinary hash sinks have neither work callbacks nor geometry observers.
  let plain_hash = match w.output {
    HashOutput(_) | BufferedHashOutput(_) => true
    WorkGeometryOutput(_, _, _)
    | WorkTextOutput(_, _)
    | WorkHashOutput(_, _)
    | WorkCompareOutput(_, _)
    | MeasureRowOutput(_, _) => {
      ordered_key(w, key.name)
      return
    }
    _ => false
  }
  let frame = if plain_hash {
    let frame = check_ordered_key_entry(w, key.name)
    w.string_active = true
    frame
  } else {
    enter_ordered_key(w, key.name)
  }
  if frame.fields > 0 && key.name.lexical_compare(frame.previous) <= 0 {
    fail(w, InvalidStructure)
  }
  let start = if frame.fields == 0 { 1 } else { 0 }
  ascii_span(w, key.fragment, start, key.fragment.length())
  if plain_hash {
    update_ordered_key(w, key.name)
  } else {
    observe_construction_key_extent(w, key.name.length())
    complete_ordered_key(w, key.name)
  }
}

///|
/// Short keys can complete in one call. Work-controlled and long keys keep
/// the same resumable ordering, quoting and work boundaries.
pub fn ordered_key(w : Writer, name : String) -> Unit raise EncodeFailure {
  if name.length() <= 64 && !construction_work_active(w) {
    let frame = enter_ordered_key(w, name)
    if frame.fields > 0 {
      if name.lexical_compare(frame.previous) <= 0 {
        fail(w, InvalidStructure)
      }
      ascii(w, ",")
    }
    ascii(w, "\"")
    let before = w.remaining_bytes
    quoted_contents(w, name, 0, name.length()) |> ignore
    observe_construction_key_extent(w, before - w.remaining_bytes)
    finish_ordered_key(w, name)
    return
  }
  let cursor = start_ordered_key(w, name)
  while !advance_ordered_key(cursor) {
    ()
  }
}

///|
pub fn key(w : Writer, name : String) -> Unit raise EncodeFailure {
  idle(w)
  if construction_work_active(w) {
    ordered_key(w, name)
    return
  }
  if w.frames.is_empty() {
    fail(w, InvalidStructure)
  }
  let index = w.frames.length() - 1
  match w.frames[index] {
    ObjectKey(first, keys) => {
      // Every UTF16 unit requires at least one emitted byte. Reject oversized
      // names before Map hashing scans caller-owned text. Exact escaping and
      // punctuation accounting still happens in quoted/ascii below.
      if name.length() > w.remaining_bytes {
        fail_output_bytes(w, name.length())
      }
      if keys.contains(name) {
        fail(w, InvalidStructure)
      }
      if !first {
        ascii(w, ",")
      }
      quoted(w, name, key=true)
      ascii(w, ":")
      keys[name] = ()
      w.frames[index] = ObjectValue(keys)
      observe_construction_field(w)
    }
    RetiredFrame | ArrayItems(_) | ObjectValue(_) | OrderedObject(_) =>
      fail(w, InvalidStructure)
  }
}

///|
pub fn end_array(w : Writer) -> Unit raise EncodeFailure {
  idle(w)
  construction_work_step(w, 1)
  match w.frames.last() {
    Some(ArrayItems(_)) => {
      // Native pop retains its backing slot. Retire the payload before the
      // O(1) pop so completed Maps and borrowed keys are no longer retained.
      w.frames[w.frames.length() - 1] = RetiredFrame
      ignore(w.frames.pop())
      ascii(w, "]")
    }
    Some(RetiredFrame)
    | Some(ObjectKey(_, _))
    | Some(ObjectValue(_))
    | Some(OrderedObject(_))
    | None => fail(w, InvalidStructure)
  }
}

///|
pub fn end_object(w : Writer) -> Unit raise EncodeFailure {
  idle(w)
  construction_work_step(w, 1)
  let index = w.frames.length() - 1
  if index < 0 {
    fail(w, InvalidStructure)
  }
  let fields = match w.frames[index] {
    ObjectKey(_, keys) => keys.length()
    OrderedObject(frame) if !frame.expects_value => frame.fields
    _ => fail(w, InvalidStructure)
  }
  observe_construction_object_end(w, fields)
  // Native pop retains its backing slot. Retire it before the O(1) pop.
  w.frames[index] = RetiredFrame
  ignore(w.frames.pop())
  ascii(w, "}")
}

///|
pub fn finish(w : Writer) -> String raise EncodeFailure {
  finish_text_usage(w).0
}

///|
/// Close one text writer and return the retained text with exact UTF-8 byte,
/// value-node, and peak-depth usage from that same traversal.
pub fn finish_text_usage(
  w : Writer,
) -> (String, Int32, Int32, Int32) raise EncodeFailure {
  active(w)
  construction_work_step(w, 1)
  construction_work_step(w, w.max_bytes - w.remaining_bytes)
  let output = match w.output {
    TextOutput(output) | WorkTextOutput(output, _) => output
    _ => fail(w, InvalidStructure)
  }
  finish_state(w)
  (
    output.to_string(),
    w.max_bytes - w.remaining_bytes,
    w.max_nodes - w.remaining_nodes,
    w.peak_depth,
  )
}

///|
/// Close a complete measured value and return its exact UTF-8 byte length.
/// A measurement cannot be promoted to EncodedDocument or read as text.
pub fn finish_measurement(w : Writer) -> Int32 raise EncodeFailure {
  finish_measurement_usage(w).0
}

///|
/// Complete one measured value, returning (UTF-8 bytes, value nodes, peak
/// open-container depth). No text is retained or second traversal performed.
pub fn finish_measurement_usage(
  w : Writer,
) -> (Int32, Int32, Int32) raise EncodeFailure {
  active(w)
  guard w.output is MeasureOutput ||
    w.output is MeasureRowOutput(_, _) ||
    w.output is GeometryOutput(_) ||
    w.output is KeyGeometryOutput(_, _) ||
    w.output is WorkGeometryOutput(_, _, _) else {
    fail(w, InvalidStructure)
  }
  finish_state(w)
  (
    w.max_bytes - w.remaining_bytes,
    w.max_nodes - w.remaining_nodes,
    w.peak_depth,
  )
}

///|
/// Finish a measured row and report its bytes, nodes and decoded UTF-8 text.
pub fn finish_row_measurement_usage(
  w : Writer,
) -> (Int32, Int32, Int32) raise EncodeFailure {
  guard w.output is MeasureRowOutput(limit, remaining) else {
    fail(w, InvalidStructure)
  }
  let (bytes, nodes, _) = finish_measurement_usage(w)
  (bytes, nodes, limit - remaining.val)
}

///|
/// Finalize only a complete comparison. Both byte/node/depth limits and all
/// encoding checks have been applied even when an earlier unit mismatched.
pub fn finish_comparison_usage(
  w : Writer,
) -> (Bool, Int32, Int32, Int32) raise EncodeFailure {
  active(w)
  construction_work_step(w, 1)
  let output = match w.output {
    CompareOutput(output) | WorkCompareOutput(output, _) => output
    _ => fail(w, InvalidStructure)
  }
  finish_state(w)
  let equal = output.equal && output.offset == output.expected.length()
  output.expected = ""
  (
    equal,
    w.max_bytes - w.remaining_bytes,
    w.max_nodes - w.remaining_nodes,
    w.peak_depth,
  )
}

///|
/// Current successful output usage without closing the writer. A caller may
/// compare snapshots around one complete value; an open container's prefix is
/// included in both snapshots. No digest or provisional text is exposed.
pub fn writer_progress(w : Writer) -> (Int32, Int32, Int32) raise EncodeFailure {
  active(w)
  (
    w.max_bytes - w.remaining_bytes,
    w.max_nodes - w.remaining_nodes,
    w.peak_depth,
  )
}

///|
fn finish_state(w : Writer) -> Unit raise EncodeFailure {
  idle(w)
  if !w.root_written || !w.frames.is_empty() {
    fail(w, InvalidStructure)
  }
  w.state = writer_closed
}

///|
/// A digest is exposed only after successful completion; wrong sink types close the writer.
pub fn finish_hash(w : Writer) -> String raise EncodeFailure {
  finish_hash_usage(w).0
}

///|
/// Complete the hash sink once, returning (hex digest, UTF-8 bytes, value nodes).
/// Counts cover the same successfully emitted stream, not a second traversal.
pub fn finish_hash_usage(
  w : Writer,
) -> (String, Int32, Int32) raise EncodeFailure {
  let (hash, bytes, nodes, _) = finish_hash_metrics(w)
  (hash, bytes, nodes)
}

///|
/// Complete once and expose the actual peak container depth as well as usage.
/// A retained identity may use these metrics to enforce subsequent hash limits
/// without rescanning the immutable value or assuming the original ceiling.
pub fn finish_hash_metrics(
  w : Writer,
) -> (String, Int32, Int32, Int32) raise EncodeFailure {
  active(w)
  let h = match w.output {
    HashOutput(h) => h
    WorkHashOutput(h, _) => {
      // SHA-256 finalization can add two padding blocks.
      construction_work_step(w, 128)
      h
    }
    BufferedHashOutput(buffer) => {
      guard buffer.bytes == 0 && buffer.hash is Some(hash) else {
        fail(w, InvalidStructure)
      }
      hash
    }
    TextOutput(_)
    | MeasureOutput
    | MeasureRowOutput(_, _)
    | GeometryOutput(_)
    | KeyGeometryOutput(_, _)
    | WorkGeometryOutput(_, _, _)
    | WorkTextOutput(_, _)
    | BufferedTextOutput(_)
    | CompareOutput(_)
    | WorkCompareOutput(_, _) => fail(w, InvalidStructure)
  }
  finish_state(w)
  let hex = @sha256.finish_hex(h) catch {
    @sha256.ClosedHasher => fail(w, ClosedWriter)
    @sha256.MessageTooLong => fail(w, OutputLimit)
    @sha256.InvalidAsciiRange => fail(w, InvalidUnicode)
  }
  // The successful receipt keeps the charged counters, not the drained
  // builder, hasher or former frame capacity of its closed writer.
  w.output = MeasureOutput
  w.frames = []
  (
    hex,
    w.max_bytes - w.remaining_bytes,
    w.max_nodes - w.remaining_nodes,
    w.peak_depth,
  )
}
