///|
priv enum WireFrame {
  WireRetired
  Read(Value)
  TextNext(@encode.StringEmitCursor)
  KeyNext(@encode.OrderedKeyEmitCursor)
  ArrayNext(FrozenArray[Value], Int32)
  ObjectNext(FrozenArray[(String, Value)], Int32)
  ObjectValueNext(FrozenArray[(String, Value)], Int32)
  VectorNext(FrozenArray[Double], Int32)
  ReferenceNext(@identity.CanonicalEmit)
  JsonEnd
}

///|
// Admitted coefficients contain at most 38 digits. This bounded leaf conversion
// never parses through binary64 or a machine integer.
pub fn decimal_wire_text(value : DecimalValue) -> String {
  if value.scale == 0 {
    return value.coefficient
  }
  let negative = value.coefficient.has_prefix("-")
  let digits = if negative {
    value.coefficient[1:].to_owned()
  } else {
    value.coefficient
  }
  let padded = String::make((value.scale + 1 - digits.length()).max(0), '0') +
    digits
  let split = padded.length() - value.scale
  (if negative { "-" } else { "" }) +
  padded[:split].to_owned() +
  "." +
  padded[split:].to_owned()
}

///|
/// Canonical scalar spelling used by the normative `to_string` conversion.
/// Structured values, references, and null have no scalar string conversion.
/// The caller supplies the complete output byte ceiling before any result is
/// exposed.
pub fn canonical_scalar_text(
  value : CheckedValue,
  max_utf8_bytes : Int32,
) -> String? {
  guard start_scalar_text(value, max_utf8_bytes) is Some(cursor) else {
    return None
  }
  while true {
    match advance_scalar_text(cursor) {
      ScalarTextContinue => ()
      ScalarTextComplete(text, _, _) => return Some(text)
      ScalarTextFailed => return None
    }
  } nobreak {
    None
  }
}

///|
struct ScalarText {
  mut text : String?
  mut recheck : RecheckCursor?
  max_utf8_bytes : Int32
}

///|
pub enum ScalarTextPoll {
  ScalarTextContinue
  ScalarTextComplete(String, Int32, Int32)
  ScalarTextFailed
}

///|
/// Stage the normative scalar spelling without scanning long borrowed Text.
/// A successful poll returns text, scalar count and exact preserved UTF-8 bytes.
pub fn start_scalar_text(
  value : CheckedValue,
  max_utf8_bytes : Int32,
) -> ScalarText? {
  if max_utf8_bytes < 0 {
    return None
  }
  let text = match value.value {
    Boolean(v) => if v { "true" } else { "false" }
    Number(v) => v.to_string()
    Text(v) | Date(v) | Timestamp(v) => v
    Decimal(v) => decimal_wire_text(v)
    Null
    | Array(_)
    | Object(_)
    | JsonData(_)
    | Vector(_)
    | Reference(_)
    | Signed64(_)
    | Binary(_) => return None
  }
  if text.length() > max_utf8_bytes {
    return None
  }
  Some({ text: Some(text), recheck: None, max_utf8_bytes, })
}

///|
pub fn cancel_scalar_text(cursor : ScalarText) -> Unit {
  if cursor.recheck is Some(recheck) {
    cancel_recheck_runtime_value(recheck)
  }
  cursor.recheck = None
  cursor.text = None
}

///|
/// Inspect one existing recheck frame, with a bounded short-scalar fast path.
pub fn advance_scalar_text(cursor : ScalarText) -> ScalarTextPoll {
  guard cursor.text is Some(text) else { return ScalarTextFailed }
  if text.length() <= 64 {
    let result = match @scalar.admit_utf8_length(text, cursor.max_utf8_bytes) {
      Ok(bytes) =>
        match @scalar.unicode_scalar_count(text) {
          Some(count) => ScalarTextComplete(text, count, bytes)
          None => ScalarTextFailed
        }
      Err(_) => ScalarTextFailed
    }
    cancel_scalar_text(cursor)
    return result
  }
  if cursor.recheck is None {
    cursor.recheck = start_recheck_runtime_text(
      text,
      @contract.primitive(@contract.StringType, nullable=false),
      { max_nodes: 1, max_depth: 0, max_text_bytes: cursor.max_utf8_bytes, },
    )
  }
  guard cursor.recheck is Some(recheck) else { return ScalarTextFailed }
  match advance_recheck_runtime_value(recheck) {
    RecheckContinue => ScalarTextContinue
    RecheckComplete(_, _, _) => {
      guard recheck.text_counts is Some((count, bytes)) else {
        cancel_scalar_text(cursor)
        return ScalarTextFailed
      }
      cancel_scalar_text(cursor)
      ScalarTextComplete(text, count.to_int(), bytes.to_int())
    }
    RecheckFailed => {
      cancel_scalar_text(cursor)
      ScalarTextFailed
    }
  }
}

///|
/// Emit an admitted value's canonical typed JSON wire representation into the
/// caller's bounded sink. This is not the tagged typed-identity projection.
/// Objects retain admitted UTF-16 order; business keys are never interpreted.
/// The writer owns aggregate bytes/nodes/depth and finalization. Failed output
/// remains unavailable, including when embedding multiple values in one row.
pub fn emit_wire_value(
  value : Value,
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  let cursor = start_wire_emit(value, output)
  while !advance_wire_emit(cursor) {
    ()
  }
}

///|
/// Emit the retained canonical value without exposing the checked value's
/// mutable construction representation to another package.
pub fn emit_checked_wire_value(
  value : CheckedValue,
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_wire_value(value.value, output)
}

///|
/// Resumable form of `emit_wire_value`: one node, key or container end per
/// advance into the same writer, so a caller can stop between nodes.
struct WireEmitCursor {
  pending : Array[WireFrame]
  output : @encode.Writer
  mut reference_frames : Int32
  mut json_frames : Int32
}

///|
pub fn start_wire_emit(
  value : Value,
  output : @encode.Writer,
) -> WireEmitCursor {
  { pending: [Read(value)], output, reference_frames: 0, json_frames: 0, }
}

///|
/// Drop pending frames; the writer stays owned by the caller.
pub fn cancel_wire_emit(cursor : WireEmitCursor) -> Unit {
  for index, frame in cursor.pending {
    match frame {
      TextNext(text) => @encode.cancel_string_value(text)
      KeyNext(key) => @encode.cancel_ordered_key(key)
      ReferenceNext(reference) => @identity.cancel_emit(reference)
      _ => ()
    }
    cursor.pending[index] = WireRetired
  }
  cursor.pending.clear()
  cursor.reference_frames = 0
  cursor.json_frames = 0
}

///|
/// Number of owned continuations, for callers that reserve traversal custody
/// before advancing. One frame can grow the pending stack by at most one.
pub fn wire_emit_pending_frames(cursor : WireEmitCursor) -> Int32 {
  cursor.pending.length() + cursor.reference_frames
}

///|
/// Borrow only the opaque authority at the next semantic value frame. The
/// caller may retain it beside the exact row being exported; bytes or another
/// equal envelope cannot manufacture this handle. Peeking does not advance or
/// issue a reference, and reference-envelope serialization is not a new value.
pub fn wire_emit_next_reference(cursor : WireEmitCursor) -> ReferenceValue? {
  match cursor.pending.last() {
    Some(Read(Reference(reference))) => Some(reference)
    _ => None
  }
}

///|
/// Data at the next canonical event, before the emitter advances it.
/// Depth omits JSON transport wrappers; those wrappers are not admitted
/// value nodes. A vector's children are charged by its whole value event.
pub enum WireAdmissionEvent {
  AdmitValue(Value, Int32)
  AdmitElement
  AdmitKey(String)
  AdmitTextChunk(String, Int32)
  NoAdmission
}

///|
pub fn wire_emit_next_admission(cursor : WireEmitCursor) -> WireAdmissionEvent {
  match cursor.pending.last() {
    Some(Read(value)) =>
      AdmitValue(
        value,
        @encode.writer_open_depth(cursor.output) - cursor.json_frames,
      )
    Some(ArrayNext(items, index)) if index < items.values.length() =>
      AdmitElement
    Some(ObjectNext(items, index)) =>
      match items.values.get(index) {
        Some((name, _)) => AdmitKey(name)
        None => NoAdmission
      }
    Some(KeyNext(key)) =>
      match @encode.ordered_key_emit_position(key) {
        Some((source, position)) => AdmitTextChunk(source, position)
        None => NoAdmission
      }
    Some(TextNext(text)) => {
      let (source, position) = @encode.string_emit_position(text)
      AdmitTextChunk(source, position)
    }
    _ => NoAdmission
  }
}

///|
/// Emit one frame. Returns true once the value is completely written.
pub fn advance_wire_emit(
  cursor : WireEmitCursor,
) -> Bool raise @encode.EncodeFailure {
  let pending = cursor.pending
  let output = cursor.output
  guard pending.last() is Some(frame) else { return true }
  // Pop alone keeps native backing references alive. The original current
  // frame stays in this local while its vacated slot becomes payload-free.
  pending[pending.length() - 1] = WireRetired
  pending.truncate(pending.length() - 1)
  match frame {
    WireRetired => raise @encode.InvalidStructure
    Read(value) =>
      match value {
        Null => @encode.null_value(output)
        Boolean(v) => @encode.bool_value(output, v)
        Number(v) => @encode.number_value(output, v)
        Signed64(v) => @encode.string_value(output, v.to_string())
        Text(v) | Date(v) | Timestamp(v) | Binary({ wire: v, }) =>
          if v.length() <= 64 {
            @encode.string_value(output, v)
          } else {
            pending.push(TextNext(@encode.start_string_value(output, v)))
          }
        Decimal(v) => @encode.string_value(output, decimal_wire_text(v))
        Array(items) => {
          @encode.begin_array(output)
          pending.push(ArrayNext(items, 0))
        }
        Object(items) => {
          @encode.begin_ordered_object(output)
          pending.push(ObjectNext(items, 0))
        }
        Vector(items) => {
          @encode.begin_array(output)
          pending.push(VectorNext(items, 0))
        }
        Reference(reference) => {
          let canonical = @identity.start_emit(reference.envelope, output)
          cursor.reference_frames = @identity.emit_pending_frames(canonical)
          pending.push(ReferenceNext(canonical))
        }
        JsonData(value) => {
          @encode.begin_object(output)
          @encode.key(output, "$json")
          cursor.json_frames += 1
          pending.push(JsonEnd)
          pending.push(Read(value))
        }
      }
    TextNext(text) =>
      if !@encode.advance_string_value(text) {
        pending.push(TextNext(text))
      }
    KeyNext(key) =>
      if !@encode.advance_ordered_key(key) {
        pending.push(KeyNext(key))
      }
    ArrayNext(items, index) =>
      if items.values.get(index) is Some(child) {
        pending.push(ArrayNext(items, index + 1))
        pending.push(Read(child))
      } else {
        @encode.end_array(output)
      }
    ObjectNext(items, index) =>
      if items.values.get(index) is Some((name, child)) {
        if name.length() > 64 {
          let key = @encode.start_ordered_key(output, name)
          pending.push(ObjectValueNext(items, index))
          pending.push(KeyNext(key))
        } else {
          @encode.ordered_key(output, name)
          pending.push(ObjectNext(items, index + 1))
          pending.push(Read(child))
        }
      } else {
        @encode.end_object(output)
      }
    ObjectValueNext(items, index) => {
      guard items.values.get(index) is Some((_, child)) else {
        raise @encode.InvalidStructure
      }
      pending.push(ObjectNext(items, index + 1))
      pending.push(Read(child))
    }
    VectorNext(items, index) =>
      if items.values.get(index) is Some(child) {
        @encode.number_value(output, child)
        pending.push(VectorNext(items, index + 1))
      } else {
        @encode.end_array(output)
      }
    ReferenceNext(reference) => {
      // Keep the child cursor reachable if its writer fails during advance.
      // The enclosing cleanup can then close the exact pending child once.
      pending.push(ReferenceNext(reference))
      if @identity.advance_emit(reference) {
        pending[pending.length() - 1] = WireRetired
        pending.truncate(pending.length() - 1)
        cursor.reference_frames = 0
      } else {
        cursor.reference_frames = @identity.emit_pending_frames(reference)
      }
    }
    JsonEnd => {
      @encode.end_object(output)
      cursor.json_frames -= 1
    }
  }
  pending.is_empty()
}
