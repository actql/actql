///|
/// Bound occurrence evidence, not a caller-supplied reference table.
struct OrderedReferences {
  kernel : PreparedKernel
  entries : Array[OrderedReference]
}

///|
// Completed immutable occurrence material, not a kernel/Run grant. Keeping
// the original fields rather than the kernel avoids a kernel -> index cycle.
priv struct OrderedReferenceMaterial {
  owner : BoundPrepared
  step_index : Int32
  checked : @relation.CheckedOperation
  bindings : Array[(String, Expression)]
  entries : Array[OrderedReference]
  work : Int32
  pointer_bytes : Int32
  frames : Int32
}

///|
pub struct OrderedReference {
  at : String
  target : @relation.ReferenceTarget
}

///|
pub(all) struct OrderedReferenceLimits {
  max_references : Int32
  max_pointer_bytes : Int32
  max_work : Int32
  max_frames : Int32
}

///|
pub(all) enum OrderedReferenceIssue {
  NotOrderedKernel
  InvalidReferenceLimits
  ReferenceLimit
}

///|
priv enum ReferenceFrame {
  Visit(Expression, String)
  Children(Array[Expression], Int32, String)
  Clauses(Array[(Expression, Expression)], Int32, String)
  ObjectFields(Array[(String, Expression)], Int32, String)
}

///|
pub fn ordered_reference_kernel(index : OrderedReferences) -> PreparedKernel {
  index.kernel
}

///|
pub fn ordered_reference_count(index : OrderedReferences) -> Int32 {
  index.entries.length()
}

///|
pub fn ordered_reference_at(
  index : OrderedReferences,
  i : Int32,
) -> OrderedReference? {
  index.entries.get(i)
}

///|
/// Traverses the typed machine expression in semantic preorder, not emitter
/// object-key order. Literal values are opaque. Work includes every constructed
/// pointer byte; continuations keep wide expressions from filling the stack.
pub fn prepare_ordered_references(
  kernel : PreparedKernel,
  limits : OrderedReferenceLimits,
) -> Result[OrderedReferences, OrderedReferenceIssue] {
  prepare_ordered_references_owned(kernel, limits)
}

///|
fn prepare_ordered_references_owned(
  kernel : PreparedKernel,
  limits : OrderedReferenceLimits,
  prepare~ : (
    PreparedKernel,
    Array[(String, Expression)],
    OrderedReferenceLimits,
  ) -> Result[OrderedReferenceMaterial, OrderedReferenceIssue] = prepare_ordered_reference_material,
) -> Result[OrderedReferences, OrderedReferenceIssue] {
  if limits.max_references < 0 ||
    limits.max_pointer_bytes < 0 ||
    limits.max_work < 0 ||
    limits.max_frames < 0 {
    return Err(InvalidReferenceLimits)
  }
  guard kernel.body is OrderedBindings(bindings) else {
    return Err(NotOrderedKernel)
  }
  if kernel.ordered_reference_material is Some(original) &&
    physical_equal(original.owner, kernel.owner) &&
    original.step_index == kernel.step_index &&
    physical_equal(original.checked, kernel.checked) &&
    physical_equal(original.bindings, bindings) {
    // A larger ceiling is not another validation. Every smaller ceiling still
    // checks the complete successful traversal's actual finite requirements.
    if original.entries.length() > limits.max_references ||
      original.pointer_bytes > limits.max_pointer_bytes ||
      original.work > limits.max_work ||
      original.frames > limits.max_frames {
      return Err(ReferenceLimit)
    }
    return Ok({ kernel, entries: original.entries, })
  }
  let material = match prepare(kernel, bindings, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // No partial table, failed budget or copied body's old association enters.
  kernel.ordered_reference_material = Some(material)
  Ok({ kernel, entries: material.entries, })
}

///|
fn prepare_ordered_reference_material(
  kernel : PreparedKernel,
  bindings : Array[(String, Expression)],
  limits : OrderedReferenceLimits,
) -> Result[OrderedReferenceMaterial, OrderedReferenceIssue] {
  let entries : Array[OrderedReference] = []
  let pending : Array[ReferenceFrame] = []
  let mut work = limits.max_work
  let mut bytes = limits.max_pointer_bytes
  let mut peak_frames = 0
  // Object field segments may be Unicode; charge actual UTF-8 pointer bytes.
  fn append_path(base : String, suffix : String) -> String? {
    guard @scalar.admit_utf8_length(base, work) is Ok(base_bytes) &&
      @scalar.admit_utf8_length(suffix, work - base_bytes) is Ok(suffix_bytes) else {
      return None
    }
    work -= base_bytes + suffix_bytes
    Some(base + suffix)
  }
  fn field_segment(name : String) -> String? {
    guard @scalar.admit_utf8_length(name, work / 2) is Ok(size) else {
      return None
    }
    work -= size * 2
    let builder = StringBuilder()
    for ch in name.to_array() {
      if ch == '~' {
        builder.write_string("~0")
      } else if ch == '/' {
        builder.write_string("~1")
      } else {
        builder.write_char(ch)
      }
    }
    Some(builder.to_string())
  }
  fn push(frame : ReferenceFrame) -> Bool {
    if pending.length() >= limits.max_frames {
      return false
    }
    pending.push(frame)
    peak_frames = Int32::max(peak_frames, pending.length())
    true
  }
  for binding_index = 0
      binding_index < bindings.length()
      binding_index = binding_index + 1 {
    guard append_path("/bindings/", binding_index.to_string() + "/expr")
      is Some(pointer) else {
      return Err(ReferenceLimit)
    }
    if !push(Visit(bindings[binding_index].1, pointer)) {
      return Err(ReferenceLimit)
    }
    while pending.pop() is Some(frame) {
      if work == 0 {
        return Err(ReferenceLimit)
      }
      work -= 1
      match frame {
        Visit(expr, path) =>
          match expr.body {
            Field(_, target) => {
              guard entries.length() < limits.max_references &&
                @scalar.admit_utf8_length(path, bytes) is Ok(size) else {
                return Err(ReferenceLimit)
              }
              bytes -= size
              entries.push({ at: path, target, })
            }
            Literal(_)
            | DateLiteral(_)
            | TypedNull
            | EmptyArray
            | CurrentTimestamp
            | CurrentDate => ()
            Property(child, _, _) | Cast(child) => {
              guard append_path(path, "/body/value") is Some(child_path) else {
                return Err(ReferenceLimit)
              }
              if !push(Visit(child, child_path)) {
                return Err(ReferenceLimit)
              }
            }
            Subscript(value, index) | ArrayOffset(value, index, _) => {
              guard append_path(path, "/body/value") is Some(value_path) &&
                append_path(path, "/body/index") is Some(index_path) else {
                return Err(ReferenceLimit)
              }
              // Semantic demand order differs from canonical object-key order.
              if !push(Visit(index, index_path)) ||
                !push(Visit(value, value_path)) {
                return Err(ReferenceLimit)
              }
            }
            Object(fields) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              if !push(ObjectFields(fields, 0, body)) {
                return Err(ReferenceLimit)
              }
            }
            Unary(_, child) => {
              guard append_path(path, "/body") is Some(child_path) else {
                return Err(ReferenceLimit)
              }
              if !push(Visit(child, child_path)) {
                return Err(ReferenceLimit)
              }
            }
            Binary(_, left, right) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              if !push(Children([left, right], 0, body)) {
                return Err(ReferenceLimit)
              }
            }
            VectorScore(_, left, right) => {
              guard append_path(path, "/body/right") is Some(right_path) &&
                append_path(path, "/body/left") is Some(left_path) else {
                return Err(ReferenceLimit)
              }
              if !push(Visit(right, right_path)) ||
                !push(Visit(left, left_path)) {
                return Err(ReferenceLimit)
              }
            }
            Array(children) | VectorConcat(children) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              if !push(Children(children, 0, body)) {
                return Err(ReferenceLimit)
              }
            }
            Many(SplitPart, children) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              if !push(
                  ObjectFields(
                    [
                      ("value", children[0]),
                      ("delimiter", children[1]),
                      ("index", children[2]),
                    ],
                    0,
                    body,
                  ),
                ) {
                return Err(ReferenceLimit)
              }
            }
            Many(Substring, children) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              // The emitter uses a named body, while semantic child order is
              // value/start/length rather than canonical object-key order.
              let fields = [("value", children[0]), ("start", children[1])]
              if children.length() == 3 {
                fields.push(("length", children[2]))
              }
              if !push(ObjectFields(fields, 0, body)) {
                return Err(ReferenceLimit)
              }
            }
            Many(_, children) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              if !push(Children(children, 0, body)) {
                return Err(ReferenceLimit)
              }
            }
            Conditional(condition, yes, no) => {
              guard append_path(path, "/body") is Some(body) else {
                return Err(ReferenceLimit)
              }
              if !push(Children([condition, yes, no], 0, body)) {
                return Err(ReferenceLimit)
              }
            }
            Case(clauses, otherwise) | SimpleCase(_, clauses, otherwise) => {
              guard append_path(path, "/body/else") is Some(else_path) else {
                return Err(ReferenceLimit)
              }
              guard append_path(path, "/body/when") is Some(when_path) else {
                return Err(ReferenceLimit)
              }
              if !push(Visit(otherwise, else_path)) ||
                !push(Clauses(clauses, 0, when_path)) {
                return Err(ReferenceLimit)
              }
              if expr.body is SimpleCase(operand, _, _) {
                guard append_path(path, "/body/operand") is Some(operand_path) else {
                  return Err(ReferenceLimit)
                }
                if !push(Visit(operand, operand_path)) {
                  return Err(ReferenceLimit)
                }
              }
            }
          }
        Children(children, i, path) =>
          if children.get(i) is Some(child) {
            guard append_path(path, "/" + i.to_string()) is Some(child_path) else {
              return Err(ReferenceLimit)
            }
            if !push(Children(children, i + 1, path)) ||
              !push(Visit(child, child_path)) {
              return Err(ReferenceLimit)
            }
          }
        ObjectFields(fields, i, path) =>
          if fields.get(i) is Some((name, child)) {
            guard field_segment(name) is Some(segment) &&
              append_path(path, "/" + segment) is Some(child_path) else {
              return Err(ReferenceLimit)
            }
            if !push(ObjectFields(fields, i + 1, path)) ||
              !push(Visit(child, child_path)) {
              return Err(ReferenceLimit)
            }
          }
        Clauses(clauses, i, path) =>
          if clauses.get(i) is Some((condition, then_)) {
            guard append_path(path, "/" + i.to_string()) is Some(clause_path) else {
              return Err(ReferenceLimit)
            }
            guard append_path(clause_path, "/then") is Some(then_path) else {
              return Err(ReferenceLimit)
            }
            guard append_path(clause_path, "/when") is Some(when_path) else {
              return Err(ReferenceLimit)
            }
            if !push(Clauses(clauses, i + 1, path)) ||
              !push(Visit(then_, then_path)) ||
              !push(Visit(condition, when_path)) {
              return Err(ReferenceLimit)
            }
          }
      }
    }
  }
  Ok({
    owner: kernel.owner,
    step_index: kernel.step_index,
    checked: kernel.checked,
    bindings,
    entries,
    work: limits.max_work - work,
    pointer_bytes: limits.max_pointer_bytes - bytes,
    frames: peak_frames,
  })
}

///|
/// Emits only the occurrence array; this does not establish evidence closure.
pub fn emit_ordered_references(
  index : OrderedReferences,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(out)
  for entry in index.entries {
    @encode.begin_object(out)
    @encode.key(out, "at")
    @encode.string_value(out, entry.at)
    @encode.key(out, "target")
    @encode.begin_object(out)
    match entry.target {
      @relation.InputField(name) => {
        @encode.key(out, "input_field")
        @encode.string_value(out, @schema.reference_name(name))
      }
      @relation.PriorSlot(i) => {
        @encode.key(out, "prior_slot")
        @encode.number_value(out, i.to_double())
      }
    }
    @encode.end_object(out)
    @encode.end_object(out)
  }
  @encode.end_array(out)
}
