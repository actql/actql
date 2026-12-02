///|
/// Mark only grammar-owned annotation fields. A business value may itself
/// contain a field named meta, so removing every such key would alter input.
fn mark_annotation(
  root : @wire.Cursor,
  declaration : @wire.Cursor,
  omitted : Map[Int32, Bool],
) -> Unit {
  guard @wire.open_object(declaration) is Ok(view) else { return }
  if @wire.lookup(view, "meta") is Some(annotation) {
    omitted[@wire.tree_index(root, annotation).unwrap()] = true
  }
}

///|
fn mark_declaration_annotations(
  root : @wire.Cursor,
  owner : @wire.Cursor,
  name : String,
  omitted : Map[Int32, Bool],
) -> Unit {
  guard @wire.open_object(owner) is Ok(view) else { return }
  guard @wire.lookup(view, name) is Some(declarations) else { return }
  guard @wire.object_length(declarations) is Some(count) else { return }
  for i in 0..<count {
    let (_, declaration) = @wire.field_at(declarations, i).unwrap()
    mark_annotation(root, declaration, omitted)
  }
}

///|
fn mark_step_annotations(
  root : @wire.Cursor,
  stage : @wire.Cursor,
  omitted : Map[Int32, Bool],
) -> Unit {
  guard @wire.open_object(stage) is Ok(view) else { return }
  guard @wire.lookup(view, "steps") is Some(steps) else { return }
  guard @wire.array_length(steps) is Some(count) else { return }
  for i in 0..<count {
    mark_annotation(root, @wire.element_at(steps, i).unwrap(), omitted)
  }
}

///|
fn emit_without_annotations(
  root : @wire.Cursor,
  cursor : @wire.Cursor,
  omitted : Map[Int32, Bool],
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  if @wire.array_length(cursor) is Some(count) {
    @encode.begin_array(out)
    for i in 0..<count {
      emit_without_annotations(
        root,
        @wire.element_at(cursor, i).unwrap(),
        omitted,
        out,
      )
    }
    @encode.end_array(out)
  } else if @wire.object_length(cursor) is Some(count) {
    let fields : Array[(String, @wire.Cursor)] = []
    for i in 0..<count {
      let field = @wire.field_at(cursor, i).unwrap()
      if !omitted.contains(@wire.tree_index(root, field.1).unwrap()) {
        fields.push(field)
      }
    }
    fields.sort_by((a, b) => @canonical.compare_utf16(a.0, b.0))
    @encode.begin_object(out)
    for (name, value) in fields {
      @encode.key(out, name)
      emit_without_annotations(root, value, omitted, out)
    }
    @encode.end_object(out)
  } else {
    match @wire.view(cursor) {
      @wire.NullValue => @encode.null_value(out)
      @wire.BoolValue(value) => @encode.bool_value(out, value)
      @wire.NumberValue(value) => @encode.number_value(out, value)
      @wire.TextValue(value) => @encode.string_value(out, value)
      _ => raise @encode.InvalidStructure
    }
  }
}

///|
/// Canonical authored semantics for one checked Effect declaration. The
/// resolved Mapping or Command identity is bound separately by its owner.
pub fn emit_effect_header_semantics(
  header : EffectHeader,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(out)
  @encode.key(out, "body")
  emit_without_annotations(header.body, header.body, Map([]), out)
  @encode.key(out, "failure_policy")
  @encode.string_value(out, header.failure_policy)
  @encode.key(out, "kind")
  @encode.string_value(out, header.kind)
  @encode.key(out, "source_result")
  match header.source_result {
    Some(name) => @encode.string_value(out, name)
    None => @encode.null_value(out)
  }
  // Leave existing Result-backed preimages unchanged. Keep canonical key order
  // when the distinct private source is present; it is identity-bearing.
  if header.source_table_input is Some(name) {
    @encode.key(out, "source_table_input")
    @encode.string_value(out, name)
  }
  @encode.end_object(out)
}

///|
/// Emit the accepted AQL document without its grammar-owned authoring
/// annotations. This is private Plan material, not a checked execution grant.
pub fn emit_metadata_stripped_program(
  program : Program,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  let root = program.body
  let omitted : Map[Int32, Bool] = Map([])
  mark_annotation(root, root, omitted)
  for name in ["params", "bindings", "results"] {
    mark_declaration_annotations(root, root, name, omitted)
  }
  for stage in program.stages {
    mark_annotation(root, stage.body, omitted)
    for name in ["inputs", "results", "effects"] {
      mark_declaration_annotations(root, stage.body, name, omitted)
    }
    mark_step_annotations(root, stage.body, omitted)
  }
  emit_without_annotations(root, root, omitted, out)
}

///|
/// Extract the source-free single Stage as a unit-form Program input for
/// compilation. The caller must still check and bind its Unit identity.
/// Parameters, bindings, imports and Effect stages need their own extraction
/// path; dropping any of them here would change the Program's meaning.
pub fn emit_source_free_unit_program(
  program : Program,
  out : @encode.Writer,
) -> Bool raise @encode.EncodeFailure {
  if program.stages.length() != 1 {
    return false
  }
  let root = program.body
  let root_view = @wire.open_object(root).unwrap()
  if @wire.lookup(root_view, "params") is Some(_) ||
    @wire.lookup(root_view, "bindings") is Some(_) {
    return false
  }
  let stage = program.stages[0]
  let body = stage.body
  let view = @wire.open_object(body).unwrap()
  if @wire.lookup(view, "after") is Some(_) ||
    @wire.lookup(view, "from") is Some(_) ||
    @wire.lookup(view, "effects") is Some(_) ||
    @wire.lookup(view, "table_inputs") is Some(_) ||
    !stage.imports.is_empty() {
    return false
  }
  let inputs = @wire.lookup(view, "inputs").unwrap()
  if @wire.object_length(inputs) != Some(0) {
    return false
  }
  let omitted : Map[Int32, Bool] = Map([])
  mark_declaration_annotations(root, body, "results", omitted)
  mark_step_annotations(root, body, omitted)
  @encode.begin_object(out)
  @encode.key(out, "id")
  @encode.string_value(out, stage.id)
  @encode.key(out, "inputs")
  emit_without_annotations(root, inputs, omitted, out)
  @encode.key(out, "results")
  emit_without_annotations(
    root,
    @wire.lookup(view, "results").unwrap(),
    omitted,
    out,
  )
  @encode.key(out, "steps")
  emit_without_annotations(
    root,
    @wire.lookup(view, "steps").unwrap(),
    omitted,
    out,
  )
  @encode.key(out, "version")
  @encode.string_value(out, "actql/0.1")
  @encode.end_object(out)
  true
}
