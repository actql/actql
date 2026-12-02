///|
priv struct TypedObjectAdmission {
  source : @decode.Cursor
  contract : @contract.Contract
  children : Map[String, @decode.Cursor]
  depth : Int32
}

///|
// The private record is issued only by ReadTyped's original Object arm.
// Project its same immutable fields; this runs no validation/callback or IO.
fn typed_object_fields(original : TypedObjectAdmission) -> @contract.Fields {
  guard original.contract.shape is @contract.Object(fields) else {
    abort("private typed Object lost original Contract")
  }
  fields
}

///|
priv enum TypedAdmissionFrame {
  ReadTyped(@decode.Cursor, @contract.Contract, Int32, Bool)
  TypedArrayNext(@decode.Cursor, @contract.Contract, ArrayBuilder, Int32, Int32)
  TypedObjectInput(TypedObjectAdmission, Int32)
  TypedObjectFind(
    TypedObjectAdmission,
    Int32,
    String,
    @decode.Cursor,
    Int32,
    Int32,
  )
  TypedObjectNames(TypedObjectAdmission, Int32)
  TypedObjectNext(TypedObjectAdmission, ObjectBuilder, Int32)
  TypedVectorNext(@decode.Cursor, VectorBuilder, Int32)
  TypedJson(JsonAdmission, @decode.Cursor)
  TypedReference(ReferenceAdmission, @decode.Cursor)
  TypedTextEnumeration(
    @decode.Cursor,
    String,
    @contract.TextLimits,
    Int32,
    Int32,
  )
  TypedBinary(@decode.Cursor, String, Int32)
  TypedArrayAppend(ArrayBuilder)
  TypedObjectAppend(ObjectBuilder, Int32)
}

///|
/// Resumed typed data admission in the existing Value owner. A checked result
/// is exposed only after all fields, children and budgets are admitted. Like
/// ordinary admit_usage, this entry has no reference issuance authority.
struct TypedAdmission {
  contract : @contract.Contract
  limits : Limits
  budget : Budget
  mut root : @decode.Cursor?
  frames : Array[TypedAdmissionFrame]
  mut value : Value?
  mut terminal : Bool
  mut reference_issuer : ReferenceIssuer?
  mut reference_limits : ReferenceLimits?
  wire : Bool
  authored_fields : Bool
}

///|
pub enum TypedAdmissionPoll {
  TypedAdmissionContinue
  TypedAdmissionComplete(CheckedValue, Int32, Int32)
  TypedAdmissionFailed(Issue)
  TypedAdmissionTerminal
}

///|
pub fn start_typed_admission(
  contract : @contract.Contract,
  root : @decode.Cursor,
  limits : Limits,
  wire~ : Bool = false,
  authored_fields~ : Bool = false,
) -> Result[TypedAdmission, Issue] {
  if limits.max_nodes < 0 ||
    limits.max_depth < 0 ||
    limits.max_text_bytes < 0 ||
    (wire && authored_fields) {
    return Err(
      ValueIssue(
        InvalidLimits,
        path=@decode.cursor_path(root),
        span=@decode.cursor_span(root),
      ),
    )
  }
  Ok({
    contract,
    limits,
    budget: {
      nodes: limits.max_nodes,
      text: limits.max_text_bytes,
      max_depth: limits.max_depth,
    },
    root: Some(root),
    frames: [ReadTyped(root, contract, 0, false)],
    value: None,
    terminal: false,
    reference_issuer: None,
    reference_limits: None,
    wire,
    authored_fields,
  })
}

///|
/// Host-only resumed admission through the same typed owner. Passing an
/// issuer does not grant authority to ordinary data; each reference still
/// crosses the existing canonical-envelope and current-authorization boundary.
pub fn start_host_typed_admission(
  issuer : ReferenceIssuer,
  contract : @contract.Contract,
  root : @decode.Cursor,
  limits : Limits,
  reference_limits : ReferenceLimits,
  wire~ : Bool = false,
) -> Result[TypedAdmission, Issue] {
  if reference_limits.max_bytes < 0 ||
    reference_limits.max_nodes < 1 ||
    reference_limits.max_depth < 0 ||
    reference_limits.max_text_units < 0 {
    return Err(
      ValueIssue(
        InvalidLimits,
        path=@decode.cursor_path(root),
        span=@decode.cursor_span(root),
      ),
    )
  }
  let admission = match start_typed_admission(contract, root, limits, wire~) {
    Ok(admission) => admission
    Err(issue) => return Err(issue)
  }
  admission.reference_issuer = Some(issuer)
  admission.reference_limits = Some(reference_limits)
  Ok(admission)
}

///|
fn typed_object_issue(
  cursor : @decode.Cursor,
  kind : @decode.IssueKind,
  name? : String,
) -> Unit raise Abort {
  let path = @decode.cursor_path(cursor)
  if name is Some(name) {
    path.push(Key(name))
  }
  let span = if kind == @decode.UnknownField || kind == @decode.DuplicateField {
    @decode.cursor_key_span(cursor).unwrap_or(@decode.cursor_span(cursor))
  } else {
    @decode.cursor_span(cursor)
  }
  raise Abort(Decode({ kind, path, span, }))
}

///|
fn TypedAdmission::step(admission : TypedAdmission) -> Unit raise Abort {
  let budget = admission.budget
  let root = admission.root.unwrap()
  guard admission.frames.pop() is Some(frame) else { fail(root, WrongType) }
  match frame {
    TypedBinary(source, wire, offset) =>
      if offset == wire.length() {
        admission.value = Some(Binary({ wire, }))
      } else if binary_quad_valid(wire, offset) {
        admission.frames.push(TypedBinary(source, wire, offset + 4))
      } else {
        fail(source, InvalidBytes)
      }
    TypedTextEnumeration(source, text, bounds, entry, offset) =>
      match text_membership_step(text, bounds, entry, offset) {
        TextMember => admission.value = Some(Text(text))
        TextNotMember => fail(source, StringConstraint)
        TextMembershipContinue(next, unit) =>
          admission.frames.push(
            TypedTextEnumeration(source, text, bounds, next, unit),
          )
      }
    ReadTyped(cursor, contract, parent_depth, reserved) => {
      if !reserved {
        reserve(cursor, 1, budget)
      }
      if @decode.is_null(cursor) {
        if !contract.nullable {
          fail(cursor, UnexpectedNull)
        }
        admission.value = Some(Null)
        return
      }
      let container = @decode.array_length(cursor) is Some(_) ||
        @decode.object_length(cursor) is Some(_)
      if container && parent_depth >= budget.max_depth {
        fail(cursor, BudgetExceeded)
      }
      let depth = parent_depth + (if container { 1 } else { 0 })
      match contract.shape {
        @contract.Array(item, max_items~) => {
          guard @decode.array_length(cursor) is Some(count) else {
            typed_object_issue(cursor, @decode.WrongType)
          }
          if max_items is Some(limit) && count.to_int64() > limit {
            fail(cursor, ArrayConstraint)
          }
          reserve(cursor, count, budget)
          guard prepare_array_value(count) is Some(builder) else {
            fail(cursor, BudgetExceeded)
          }
          admission.value = None
          admission.frames.push(TypedArrayNext(cursor, item, builder, 0, depth))
        }
        @contract.Object(_) => {
          if @decode.object_length(cursor) is None {
            typed_object_issue(cursor, @decode.WrongType)
          }
          let object : TypedObjectAdmission = {
            source: cursor,
            contract,
            children: Map([]),
            depth,
          }
          admission.value = None
          admission.frames.push(TypedObjectInput(object, 0))
        }
        @contract.Vector(dimensions~) => {
          guard @decode.array_length(cursor) is Some(count) else {
            typed_object_issue(cursor, @decode.WrongType)
          }
          if count.to_double() != dimensions {
            fail(cursor, VectorDimension)
          }
          reserve(cursor, count, budget)
          guard prepare_vector_value(count) is Some(builder) else {
            fail(cursor, VectorDimension)
          }
          admission.value = None
          admission.frames.push(TypedVectorNext(cursor, builder, 0))
        }
        @contract.Json => {
          // The root was charged by this typed read; the shared JSON owner
          // consumes that same node rather than reserving it a second time.
          let payload = if admission.wire {
            let object = decoded(@decode.closed_object(cursor, ["$json"]))
            guard @decode.lookup(object, "$json") is Some(payload) else {
              fail(cursor, WrongType)
            }
            payload
          } else {
            cursor
          }
          let json = match
            start_json_admission(
              payload,
              {
                max_nodes: budget.nodes + 1,
                max_depth: budget.max_depth - parent_depth,
                max_text_bytes: budget.text,
              },
              allow_json_null=admission.wire,
              data_keys=true,
            ) {
            Ok(json) => json
            Err(issue) => raise Abort(issue)
          }
          admission.value = None
          admission.frames.push(TypedJson(json, cursor))
        }
        @contract.ResourceRef(_) | @contract.ContentRef(_) => {
          guard admission.reference_issuer is Some(issuer) &&
            admission.reference_limits is Some(limits) else {
            fail(cursor, UnsupportedReference)
          }
          let reference = match
            start_reference_admission(issuer, contract, cursor, {
              ..limits,
              max_depth: Int32::min(
                limits.max_depth,
                budget.max_depth - parent_depth,
              ),
            }) {
            Ok(reference) => reference
            Err(Unauthorized) => fail(cursor, UnauthorizedReference)
            Err(_) => fail(cursor, InvalidReference)
          }
          admission.value = None
          admission.frames.push(TypedReference(reference, cursor))
        }
        @contract.Bytes => {
          let wire = decoded(@decode.text(cursor))
          if wire.length() % 4 != 0 {
            fail(cursor, InvalidBytes)
          }
          if wire.length() > budget.text {
            fail(cursor, BudgetExceeded)
          }
          budget.text -= wire.length()
          admission.value = None
          admission.frames.push(TypedBinary(cursor, wire, 0))
        }
        @contract.Text(bounds) => {
          let value = read_scalar(
            cursor,
            contract.shape,
            budget,
            defer_text_enum=true,
          )
          if @contract.text_enumerant_count(bounds) is Some(_) &&
            value is Text(text) {
            admission.value = None
            admission.frames.push(
              TypedTextEnumeration(cursor, text, bounds, 0, 0),
            )
          } else {
            admission.value = Some(value)
          }
        }
        shape => admission.value = Some(read_scalar(cursor, shape, budget))
      }
    }
    TypedArrayNext(cursor, item, builder, index, depth) =>
      if @decode.element_at(cursor, index) is Some(child) {
        admission.frames.push(
          TypedArrayNext(cursor, item, builder, index + 1, depth),
        )
        admission.frames.push(TypedArrayAppend(builder))
        admission.frames.push(ReadTyped(child, item, depth, true))
      } else {
        admission.value = finish_array_value(builder)
        if admission.value is None {
          fail(cursor, BudgetExceeded)
        }
      }
    TypedObjectInput(object, index) =>
      if @decode.field_at(object.source, index) is Some((name, child)) {
        // Effect source retains literal keys before a target type is known.
        // Only an explicitly authored Object path performs identifier
        // admission here. JSON children retain their data keys, and typed
        // wire never repairs names. The source cursor has already bounded
        // the raw key; the retained contract name is charged once below.
        let name = if admission.authored_fields {
          match @canonical.normalize_nfc_lf(name) {
            Ok(name) => name
            Err(_) => fail(child, InvalidUnicode)
          }
        } else {
          name
        }
        // Contracts already keep fields in canonical name order. Resume a
        // binary lookup instead of copying the entire admitted schema into a
        // second name map before the value's child-node budget is checked.
        admission.frames.push(
          TypedObjectFind(
            object,
            index,
            name,
            child,
            0,
            @contract.field_count(typed_object_fields(object)),
          ),
        )
      } else {
        reserve(
          object.source,
          @contract.field_count(typed_object_fields(object)),
          budget,
        )
        admission.frames.push(TypedObjectNames(object, 0))
      }
    TypedObjectFind(object, index, name, child, low, high) => {
      if low >= high {
        typed_object_issue(child, @decode.UnknownField)
      }
      let middle = low + (high - low) / 2
      let field = @contract.field_at(typed_object_fields(object), middle).unwrap()
      let order = @canonical.compare_utf16(name, field.name)
      if order < 0 {
        admission.frames.push(
          TypedObjectFind(object, index, name, child, low, middle),
        )
      } else if order > 0 {
        admission.frames.push(
          TypedObjectFind(object, index, name, child, middle + 1, high),
        )
      } else {
        if object.children.contains(name) {
          typed_object_issue(child, @decode.DuplicateField)
        }
        object.children[name] = child
        admission.frames.push(TypedObjectInput(object, index + 1))
      }
    }
    TypedObjectNames(object, index) =>
      if @contract.field_at(typed_object_fields(object), index) is Some(field) {
        guard object.children.get(field.name) is Some(child) else {
          typed_object_issue(
            object.source,
            @decode.MissingField,
            name=field.name,
          )
        }
        cursor_key_text(field.name, child, budget)
        admission.frames.push(TypedObjectNames(object, index + 1))
      } else {
        guard prepare_contract_object_value(object.contract) is Some(builder) else {
          fail(object.source, BudgetExceeded)
        }
        admission.frames.push(TypedObjectNext(object, builder, 0))
      }
    TypedObjectNext(object, builder, index) =>
      if @contract.field_at(typed_object_fields(object), index) is Some(field) {
        let child = object.children.get(field.name).unwrap()
        admission.frames.push(TypedObjectNext(object, builder, index + 1))
        admission.frames.push(TypedObjectAppend(builder, index))
        admission.frames.push(
          ReadTyped(child, field.contract, object.depth, true),
        )
      } else {
        admission.value = finish_object_value(builder)
        if admission.value is None {
          fail(object.source, BudgetExceeded)
        }
        object.children.clear()
      }
    TypedVectorNext(cursor, builder, index) =>
      if @decode.element_at(cursor, index) is Some(child) {
        if !append_vector_component(builder, number(child)) {
          fail(child, InvalidNumber)
        }
        admission.frames.push(TypedVectorNext(cursor, builder, index + 1))
      } else {
        admission.value = finish_vector_value(builder)
        if admission.value is None {
          fail(cursor, VectorDimension)
        }
      }
    TypedJson(json, cursor) =>
      match advance_json_admission(json) {
        JsonAdmissionContinue => admission.frames.push(TypedJson(json, cursor))
        JsonAdmissionComplete(checked, nodes, text) => {
          if nodes < 1 || nodes - 1 > budget.nodes || text > budget.text {
            fail(cursor, BudgetExceeded)
          }
          budget.nodes -= nodes - 1
          budget.text -= text
          admission.value = Some(checked.value)
        }
        JsonAdmissionFailed(issue) => raise Abort(issue)
        JsonAdmissionTerminal => fail(cursor, WrongType)
      }
    TypedReference(reference, cursor) =>
      match advance_reference_admission(reference) {
        ReferenceAdmissionContinue =>
          admission.frames.push(TypedReference(reference, cursor))
        ReferenceAdmissionComplete(checked, nodes, text) => {
          if nodes < 1 || nodes - 1 > budget.nodes || text > budget.text {
            fail(cursor, BudgetExceeded)
          }
          budget.nodes -= nodes - 1
          budget.text -= text
          admission.value = Some(checked.value)
        }
        ReferenceAdmissionFailed(Unauthorized) =>
          fail(cursor, UnauthorizedReference)
        ReferenceAdmissionFailed(_) | ReferenceAdmissionTerminal =>
          fail(cursor, InvalidReference)
      }
    TypedArrayAppend(builder) => {
      guard admission.value is Some(value) && append_array_item(builder, value) else {
        fail(root, BudgetExceeded)
      }
      admission.value = None
    }
    TypedObjectAppend(builder, index) => {
      guard admission.value is Some(value) &&
        append_contract_object_field(builder, index, value) else {
        fail(root, BudgetExceeded)
      }
      admission.value = None
    }
  }
}

///|
/// One typed read, indexed name lookup, name check, shared JSON step, append or
/// container completion. Complete usage counts value nodes and UTF-8 text, not
/// the number of resumed transitions; callers account each transition as work.
pub fn advance_typed_admission(
  admission : TypedAdmission,
) -> TypedAdmissionPoll {
  if admission.terminal {
    return TypedAdmissionTerminal
  }
  admission.step() catch {
    Abort(issue) => {
      cancel_typed_admission(admission)
      return TypedAdmissionFailed(issue)
    }
  }
  if admission.frames.is_empty() {
    guard admission.value is Some(value) else {
      let root = admission.root.unwrap()
      let issue = ValueIssue(
        WrongType,
        path=@decode.cursor_path(root),
        span=@decode.cursor_span(root),
      )
      cancel_typed_admission(admission)
      return TypedAdmissionFailed(issue)
    }
    admission.root = None
    admission.value = None
    admission.terminal = true
    admission.reference_issuer = None
    admission.reference_limits = None
    TypedAdmissionComplete(
      { contract: admission.contract, value, },
      admission.limits.max_nodes - admission.budget.nodes,
      admission.limits.max_text_bytes - admission.budget.text,
    )
  } else {
    TypedAdmissionContinue
  }
}

///|
pub fn cancel_typed_admission(admission : TypedAdmission) -> Unit {
  for frame in admission.frames {
    match frame {
      TypedArrayNext(_, _, builder, _, _) | TypedArrayAppend(builder) =>
        cancel_array_value(builder) |> ignore
      TypedObjectNext(object, builder, _) => {
        object.children.clear()
        cancel_object_value(builder) |> ignore
      }
      TypedObjectInput(object, _)
      | TypedObjectFind(object, _, _, _, _, _)
      | TypedObjectNames(object, _) => object.children.clear()
      TypedObjectAppend(builder, _) => cancel_object_value(builder) |> ignore
      TypedVectorNext(_, builder, _) => cancel_vector_value(builder) |> ignore
      TypedJson(json, _) => cancel_json_admission(json)
      TypedReference(reference, _) => cancel_reference_admission(reference)
      ReadTyped(_, _, _, _)
      | TypedTextEnumeration(_, _, _, _, _)
      | TypedBinary(_, _, _) => ()
    }
  }
  admission.frames.clear()
  admission.root = None
  admission.value = None
  admission.terminal = true
  admission.reference_issuer = None
  admission.reference_limits = None
}
