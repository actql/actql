///|
// Intrinsic wire bound from this SAME admitted source. Each admitted Number
// is a Double (not an arbitrary source lexeme): 32 units cover its finite
// shortest decimal spelling, while six bytes per text unit cover JSON escaping.
// Punctuation, null/boolean tokens and key quotes fit the same per-node bound.
// This is constructor DATA, not a selected allowance or permission to emit.
fn client_effect_material_source_geometry(
  cursor : @decode.Cursor,
  input_bytes : Int32,
) -> (Int32, Int32, Int32)? {
  let usage = @decode.admission_usage(cursor)
  let span = @decode.cursor_span(cursor)
  let original_bytes = Int32::max(input_bytes, span.end_byte - span.start_byte)
  let units = Int32::max(0, original_bytes).to_int64() +
    usage.total_string_bytes.to_int64() +
    32L * usage.nodes.to_int64()
  guard @execution.checked_preparation_add_product(2L, units, 6L) is Some(bytes) &&
    bytes < 2147483647L else {
    return None
  }
  Some((bytes.to_int(), usage.nodes, Int32::max(1, usage.depth)))
}

///|
fn client_effect_funded_material_input(
  purpose : String,
  geometry : (Int32, Int32, Int32),
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
  before_body : (String, Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientEffectRunMaterialsIssue] {
  if !before_body(purpose, geometry.0, geometry.1, geometry.2) {
    return Err(Input(MaterialsConstructionRefused(purpose)))
  }
  try {
    let writer = @encode.writer(geometry.0, geometry.1, geometry.2)
    emit(writer)
    Ok(@encode.finish(writer))
  } catch {
    issue => Err(Input(MaterialsEncoding(purpose, issue)))
  }
}

///|
// The selected Local parent backs each construction before entry. Completed
// strings coexist until the outer material encoder returns; no environment,
// supplied value, source or identity is reconstructed from current defaults.
fn client_effect_funded_original_input_wires(
  prepared : PreparedClientEffectComputation,
  before_body : (String, Int32, Int32, Int32) -> Bool,
) -> Result[(String, String?, String), ClientEffectRunMaterialsIssue] {
  client_funded_original_input_wires(
    prepared.source,
    prepared.supplied,
    @checked.effect_program_static_environment(prepared.candidate),
    before_body,
  )
}

///|
// Both issued compilation families borrow their original admitted inputs.
// The Request caller supplies its retained Parameter cursor, never a reparse.
fn client_funded_original_input_wires(
  source : @syntax.Program,
  supplied : @decode.Cursor?,
  environment : @environment.WireEnvironment,
  before_body : (String, Int32, Int32, Int32) -> Bool,
) -> Result[(String, String?, String), ClientEffectRunMaterialsIssue] {
  guard client_effect_material_source_geometry(
      @syntax.program_body(source),
      @syntax.program_usage(source).source.input_bytes,
    )
    is Some(program_geometry) else {
    return Err(Input(MaterialsConstructionRefused("program")))
  }
  let program = match
    client_effect_funded_material_input(
      "program",
      program_geometry,
      writer => @syntax.emit_program_source(source, writer),
      before_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let parameters = match supplied {
    None => None
    Some(original) => {
      guard client_effect_material_source_geometry(original, 0)
        is Some(geometry) else {
        return Err(Input(MaterialsConstructionRefused("parameters")))
      }
      match
        client_effect_funded_material_input(
          "parameters",
          geometry,
          writer => @syntax.emit_admitted_source_value(original, writer),
          before_body,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
  }
  let wire = match
    client_effect_funded_material_input(
      "environment",
      @environment.emission_geometry(environment),
      writer => @environment.emit(environment, writer),
      before_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok((program, parameters, wire))
}

///|
// Reserve the SAME Local inverse's next nested parser before UTF8 conversion.
// Byte-derived node bounds are intrinsic to this JSON value, not capacity.
fn client_effect_material_read_funded(
  purpose : String,
  wire : String,
  nodes : Int32,
  depth : Int32,
  before_body : ((String, Int32, Int32, Int32) -> Bool)?,
) -> Bool {
  match before_body {
    None => true
    Some(fund) =>
      match @scalar.admit_utf8_length(wire, 2147483646) {
        Err(_) => false
        Ok(bytes) =>
          fund(purpose, bytes, Int32::min(nodes, Int32::max(1, bytes)), depth)
      }
  }
}

///|
/// Borrow the SAME allowed compiler's checked owner before Local funding.
/// This does not validate a Run, issue authority or copy any original input.
pub fn client_effect_allowed_run_owner(
  value : ClientEffectAllowedRun,
) -> PreparedClientEffectComputation {
  value.compilation.owner
}

///|
// Verify exact canonical correspondence without constructing a second copy
// of the original inputs. Each bounded comparator borrows the admitted wire.
fn client_effect_original_inputs_match(
  prepared : PreparedClientEffectComputation,
  program : String,
  parameters : String?,
  environment : String?,
) -> Bool {
  try {
    guard @scalar.admit_utf8_length(program, 2147483646) is Ok(bytes) else {
      return false
    }
    let source = @encode.comparing_writer(program, bytes, bytes, 64)
    @syntax.emit_program_source(prepared.source, source)
    guard @encode.finish_comparison_usage(source).0 else { return false }
    match (prepared.supplied, parameters) {
      (None, None) => ()
      (Some(value), Some(wire)) => {
        guard @scalar.admit_utf8_length(wire, 2147483646) is Ok(bytes) else {
          return false
        }
        let writer = @encode.comparing_writer(wire, bytes, bytes, 64)
        @syntax.emit_admitted_source_value(value, writer)
        if !@encode.finish_comparison_usage(writer).0 {
          return false
        }
      }
      _ => return false
    }
    match environment {
      None => true
      Some(wire) =>
        client_effect_environment_matches(
          @checked.effect_program_static_environment(prepared.candidate),
          wire,
        )
    }
  } catch {
    _ => false
  }
}

///|
fn client_effect_environment_matches(
  original : @environment.WireEnvironment,
  wire : String,
) -> Bool {
  let (bytes, nodes, depth) = @environment.emission_geometry(original)
  try {
    let writer = @encode.comparing_writer(wire, bytes, nodes, depth)
    @environment.emit(original, writer)
    @encode.finish_comparison_usage(writer).0
  } catch {
    _ => false
  }
}
