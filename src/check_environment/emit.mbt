///|
priv enum Frame {
  Visit(@decode.Cursor)
  ArrayNext(@decode.Cursor, Int32, Int32)
  ObjectNext(@decode.Cursor, Int32, Int32, String?, Bool)
}

///|
/// Emit the admitted Host policy without the environment's resource inventory.
pub fn emit_host_policy(
  environment : WireEnvironment,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_cursor(host_policy(environment), writer, false)
}

///|
/// Canonical wire input is already key-ordered. Reject, never silently sort.
fn emit_cursor(
  root : @decode.Cursor,
  writer : @encode.Writer,
  omit_identity : Bool,
) -> Unit raise @encode.EncodeFailure {
  emit_except(
    root,
    writer,
    if omit_identity {
      Some("evidence_bundle_cid")
    } else {
      None
    },
  )
}

///|
fn emit_except(
  root : @decode.Cursor,
  writer : @encode.Writer,
  omitted : String?,
) -> Unit raise @encode.EncodeFailure {
  let pending = if omitted is Some(_) {
    @encode.begin_object(writer)
    [ObjectNext(root, 0, @decode.object_length(root).unwrap(), None, true)]
  } else {
    [Visit(root)]
  }
  while pending.pop() is Some(frame) {
    @encode.construction_work_step(writer, 1)
    match frame {
      Visit(cursor) =>
        if @decode.object_length(cursor) is Some(count) {
          @encode.begin_object(writer)
          pending.push(ObjectNext(cursor, 0, count, None, false))
        } else if @decode.array_length(cursor) is Some(count) {
          @encode.begin_array(writer)
          pending.push(ArrayNext(cursor, 0, count))
        } else {
          match @decode.view(cursor) {
            NullValue => @encode.null_value(writer)
            BoolValue(v) => @encode.bool_value(writer, v)
            NumberValue(v) => @encode.number_value(writer, v)
            TextValue(v) => @encode.string_value(writer, v)
            _ => raise @encode.InvalidStructure
          }
        }
      ArrayNext(cursor, i, count) =>
        if i == count {
          @encode.end_array(writer)
        } else {
          pending.push(ArrayNext(cursor, i + 1, count))
          pending.push(Visit(@decode.element_at(cursor, i).unwrap()))
        }
      ObjectNext(cursor, i, count, previous, omit) =>
        if i == count {
          @encode.end_object(writer)
        } else {
          let (key, value) = @decode.field_at(cursor, i).unwrap()
          // The closed census emits no text/hash. Its owned/compare second
          // pass uses the Writer's ordered-key checker once; legacy sinks
          // retain this exact admitted-environment ordering check.
          if !@encode.construction_work_active(writer) && previous is Some(p) {
            @encode.construction_work_step(writer, p.length())
            @encode.construction_work_step(writer, key.length())
            if @unicode.compare_utf16(p, key) >= 0 {
              raise @encode.InvalidStructure
            }
          }
          pending.push(ObjectNext(cursor, i + 1, count, Some(key), omit))
          if !(omit && omitted == Some(key)) {
            @encode.key(writer, key)
            pending.push(Visit(value))
          }
        }
    }
  }
}
