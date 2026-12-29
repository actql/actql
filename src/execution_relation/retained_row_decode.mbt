///|
/// Physical per-row parsing limits. Cumulative value/identity/row budgets remain
/// owned by CompletedOutputImport; these limits cannot reset those budgets.
pub(all) struct RetainedRowDecodeLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_text_bytes : Int32
}

///|
pub(all) enum RetainedRowDecodeIssue {
  InvalidLimits
  InputLimit
  ShapeLimit
  InvalidJson
  InvalidShape
  Decode(@decode.Issue)
  Value(Int32, @admitted.Issue)
  Presence(RelationPresenceIssue)
}

///|
/// Failure while decoding one retained row directly into provisional admitted
/// output. This operation grants no completion or execution authority.
pub(all) enum AdmittedOutputWireIssue {
  Wire(RetainedRowDecodeIssue)
  Admission(CaptureIssue)
}

///|
fn preflight_retained_row(
  text : String,
  limits : RetainedRowDecodeLimits,
) -> Bool {
  let stack : Array[(Char, Bool)] = []
  let mut quoted = false
  let mut escaped = false
  let mut literal = false
  let mut nodes = 0
  for char in text.iter() {
    if quoted {
      if escaped {
        escaped = false
      } else if char == '\\' {
        escaped = true
      } else if char == '"' {
        quoted = false
      }
      continue
    }
    let mut node = false
    match char {
      '{' | '[' => {
        if stack.length() > limits.max_depth {
          return false
        }
        stack.push((char, char == '{'))
        node = true
        literal = false
      }
      '}' | ']' => {
        guard stack.pop() is Some((opening, _)) &&
          ((opening == '{' && char == '}') || (opening == '[' && char == ']')) else {
          return false
        }
        literal = false
      }
      ':' => {
        if stack.length() == 0 {
          return false
        }
        let (opening, _) = stack[stack.length() - 1]
        stack[stack.length() - 1] = (opening, false)
        literal = false
      }
      ',' => {
        if stack.length() == 0 {
          return false
        }
        let (opening, _) = stack[stack.length() - 1]
        stack[stack.length() - 1] = (opening, opening == '{')
        literal = false
      }
      '"' => {
        quoted = true
        node = !(stack.last() is Some(('{', true)))
        literal = false
      }
      ' ' | '\t' | '\n' | '\r' => literal = false
      _ =>
        if !literal {
          node = true
          literal = true
        }
    }
    if node {
      if nodes >= limits.max_nodes {
        return false
      }
      nodes += 1
    }
  }
  !quoted && stack.is_empty()
}

///|
fn decode_retained_row(
  schema : @schema.Schema,
  text : String,
  limits : RetainedRowDecodeLimits,
  reference_cells? : Array[Array[@admitted.ReferenceValue]],
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[Array[@admitted.CheckedValue], RetainedRowDecodeIssue] {
  // Dense import is not a NULL-filling adapter for conditional schemas.
  if !@schema.all_fields_required(schema) {
    return Err(InvalidShape)
  }
  decode_retained_presence_cells(
    schema,
    text,
    limits,
    reference_cells?,
    reference_issuer?,
  ).map(cells => cells.map(cell => cell.unwrap()))
}

///|
fn decode_retained_presence_cells(
  schema : @schema.Schema,
  text : String,
  limits : RetainedRowDecodeLimits,
  reference_cells? : Array[Array[@admitted.ReferenceValue]],
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[Array[@admitted.CheckedValue?], RetainedRowDecodeIssue] {
  if (reference_cells is Some(_) && reference_issuer is Some(_)) ||
    limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_depth < 0 ||
    limits.max_depth > 64 {
    return Err(InvalidLimits)
  }
  let bytes = match @scalar.admit_utf8_length(text, limits.max_bytes) {
    Ok(bytes) => bytes
    Err(_) => return Err(InputLimit)
  }
  if !preflight_retained_row(text, limits) {
    return Err(ShapeLimit)
  }
  let parsed = @json.parse(text) catch { _ => return Err(InvalidJson) }
  let span : @source.Span = {
    start_byte: 0,
    end_byte: bytes,
    start_line: 1,
    end_line: 1,
    start_column: 1,
    end_column: 1,
    source_path: "<retained-row>",
  }
  let cursor = match
    @decode.admit_raw_json(parsed, span, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_text_bytes,
      max_total_string_bytes: limits.max_text_bytes,
    }) {
    Ok(cursor) => cursor
    Err(issue) => return Err(Decode(issue))
  }
  decode_retained_presence_cells_at(
    schema,
    cursor,
    limits,
    reference_cells?,
    reference_issuer?,
  )
}

///|
fn decode_retained_presence_cells_at(
  schema : @schema.Schema,
  cursor : @decode.Cursor,
  limits : RetainedRowDecodeLimits,
  reference_cells? : Array[Array[@admitted.ReferenceValue]],
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[Array[@admitted.CheckedValue?], RetainedRowDecodeIssue] {
  let width = @schema.field_count(schema)
  if width > limits.max_nodes ||
    (reference_cells is Some(cells) && cells.length() != width) {
    return Err(InvalidShape)
  }
  let names = Array::makei(width, column => {
    @schema.reference_name(@schema.field_at(schema, column).unwrap().name)
  })
  let object = match @decode.closed_object(cursor, names) {
    Ok(object) => object
    Err(issue) => return Err(Decode(issue))
  }
  let values = []
  for column in 0..<width {
    // required() rejects explicit null; field presence and nullable admission
    // are separate obligations for retained typed rows.
    let cell = match @decode.lookup(object, names[column]) {
      Some(cell) => cell
      None => {
        if @schema.field_at(schema, column).unwrap().presence ==
          @schema.Required ||
          (reference_cells is Some(cells) && !cells[column].is_empty()) {
          return Err(InvalidShape)
        }
        values.push(None)
        continue
      }
    }
    let contract = @schema.field_at(schema, column).unwrap().contract
    let used = Ref(0)
    let references = match reference_cells {
      Some(cells) => cells[column]
      None => []
    }
    let admitted = match (reference_cells, reference_issuer) {
      (Some(_), _) => {
        let issuer = @admitted.bind_reference_reissuer((required, wire) => {
          guard references.get(used.val) is Some(reference) &&
            @admitted.reference_wire(reference) == wire &&
            @admitted.reference_compatible(reference, required) else {
            return None
          }
          used.val += 1
          Some(reference)
        })
        @admitted.admit_host(
          issuer,
          contract,
          cell,
          {
            max_nodes: limits.max_nodes,
            max_text_bytes: limits.max_text_bytes,
            max_depth: limits.max_depth,
          },
          {
            max_bytes: limits.max_bytes,
            max_nodes: limits.max_nodes,
            max_depth: limits.max_depth,
            max_text_units: limits.max_text_bytes,
          },
          wire=true,
        )
      }
      (None, Some(issuer)) =>
        @admitted.admit_host(
          issuer,
          contract,
          cell,
          {
            max_nodes: limits.max_nodes,
            max_text_bytes: limits.max_text_bytes,
            max_depth: limits.max_depth,
          },
          {
            max_bytes: limits.max_bytes,
            max_nodes: limits.max_nodes,
            max_depth: limits.max_depth,
            max_text_units: limits.max_text_bytes,
          },
          wire=true,
        )
      (None, None) =>
        @admitted.admit_wire(contract, cell, {
          max_nodes: limits.max_nodes,
          max_text_bytes: limits.max_text_bytes,
          max_depth: limits.max_depth,
        })
    }
    match admitted {
      Ok(value) => {
        if used.val != references.length() {
          return Err(
            Value(
              column,
              @admitted.ValueIssue(
                @admitted.InvalidReference,
                path=@decode.cursor_issue_path(cell),
                span=@decode.cursor_span(cell),
              ),
            ),
          )
        }
        values.push(Some(value))
      }
      Err(issue) => return Err(Value(column, issue))
    }
  }
  Ok(values)
}

///|
/// Reload presence-bearing rows through the existing retained typed-value
/// decoder. This is provisional data, never completion or read authority.
pub fn read_retained_relation_row(
  schema : @schema.Schema,
  text : String,
  decode_limits : RetainedRowDecodeLimits,
  value_limits : ValueLimits,
) -> Result[AdmittedRelationRow, RetainedRowDecodeIssue] {
  read_retained_relation_row_references(
    schema, text, decode_limits, value_limits,
  )
}

///|
fn read_retained_relation_row_references(
  schema : @schema.Schema,
  text : String,
  decode_limits : RetainedRowDecodeLimits,
  value_limits : ValueLimits,
  reference_cells? : Array[Array[@admitted.ReferenceValue]],
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[AdmittedRelationRow, RetainedRowDecodeIssue] {
  let cells = match
    decode_retained_presence_cells(
      schema,
      text,
      decode_limits,
      reference_cells?,
      reference_issuer?,
    ) {
    Ok(cells) => cells
    Err(issue) => return Err(issue)
  }
  admit_relation_row(schema, cells, value_limits).map_err(issue => {
    Presence(issue)
  })
}

///|
/// Decode one bounded canonical row against the exact checked output schema.
/// Provider code must still establish completion through its registered
/// evidence verifier after every row and physical integrity check succeeds.
pub fn append_admitted_output_wire(
  output : AdmittedOutput,
  text : String,
  limits : RetainedRowDecodeLimits,
) -> Result[Unit, AdmittedOutputWireIssue] {
  append_admitted_output_wire_references(output, text, limits)
}

///|
/// References are reissued only from the exact retained row's prior authority.
/// Presence decoding cannot invent a missing cell or reference capability.
fn append_admitted_output_wire_references(
  output : AdmittedOutput,
  text : String,
  limits : RetainedRowDecodeLimits,
  reference_cells? : Array[Array[@admitted.ReferenceValue]],
) -> Result[Unit, AdmittedOutputWireIssue] {
  if !output.buffer.open || output.buffer.reading {
    return Err(Admission(ClosedCapture))
  }
  append_decoded_retained_output(
    output,
    decode_retained_presence_cells(
      output.buffer.schema,
      text,
      limits,
      reference_cells?,
    ),
  )
}

///|
fn append_decoded_retained_output(
  output : AdmittedOutput,
  decoded : Result[Array[@admitted.CheckedValue?], RetainedRowDecodeIssue],
) -> Result[Unit, AdmittedOutputWireIssue] {
  let cells = match decoded {
    Ok(cells) => cells
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Wire(issue))
    }
  }
  if @schema.all_fields_required(output.buffer.schema) {
    return append_admitted_output(output, cells.map(cell => cell.unwrap())).map_err(issue => {
        Admission(issue)
      },
    )
  }
  let row = match
    admit_relation_row(output.buffer.schema, cells, output.buffer.budget.limits) {
    Ok(row) => row
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Wire(Presence(issue)))
    }
  }
  append_admitted_output_presence(output, row).map_err(issue => Admission(issue))
}

///|
/// Decode the existing full logical Relation representation under the
/// receiving checked output schema. The Host authenticates the exact Store
/// bytes and funds the parser, cursor and receiving material separately.
/// This only admits provisional rows. It cannot make a completed predecessor.
pub fn read_retained_logical_relation(
  owner : @lower.BoundPrepared,
  target : @pipeline.Target,
  document : @decode.Cursor,
  expected_rows : Int32,
  limits : RetainedRowDecodeLimits,
  values : ValueLimits,
  current : () -> Bool,
) -> Result[AdmittedOutputRows, AdmittedOutputWireIssue] {
  guard current() else { return Err(Admission(ClosedCapture)) }
  let usage = @decode.admission_usage(document)
  let span = @decode.cursor_span(document)
  if limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_depth < 0 ||
    limits.max_depth > 64 {
    return Err(Wire(InvalidLimits))
  }
  if span.start_byte < 0 ||
    span.end_byte < span.start_byte ||
    span.end_byte - span.start_byte > limits.max_bytes {
    return Err(Wire(InputLimit))
  }
  if usage.nodes > limits.max_nodes ||
    usage.depth > limits.max_depth ||
    usage.total_string_bytes > limits.max_text_bytes {
    return Err(Wire(ShapeLimit))
  }
  if @decode.object_length(document) != Some(2) {
    return Err(Wire(InvalidShape))
  }
  let envelope = match @decode.closed_object(document, ["sort", "value"]) {
    Ok(value) => value
    Err(issue) => return Err(Wire(Decode(issue)))
  }
  guard @decode.lookup(envelope, "sort") is Some(sort) &&
    @decode.text(sort) == Ok("relation") &&
    @decode.lookup(envelope, "value") is Some(rows) &&
    @decode.array_length(rows) == Some(expected_rows) else {
    return Err(Wire(InvalidShape))
  }
  let output = match
    prepare_admitted_output(owner, target, expected_rows, values) {
    Ok(value) => value
    Err(issue) => return Err(Admission(issue))
  }
  // On failure no partially admitted row or cursor retains read authority.
  defer cancel_admitted_output(output) |> ignore
  if !admitted_output_charge_control_work(output, usage.nodes) {
    return Err(Admission(CaptureLimit))
  }
  for index in 0..<expected_rows {
    guard current() else { return Err(Admission(ClosedCapture)) }
    let row = @decode.element_at(rows, index).unwrap()
    match
      append_decoded_retained_output(
        output,
        decode_retained_presence_cells_at(output.buffer.schema, row, limits),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if !current() {
    return Err(Admission(ClosedCapture))
  }
  finish_admitted_output(output).map_err(issue => Admission(issue))
}

///|
/// Stored-input readmission may supply an already authorized current reissuer.
/// This never replaces the original per-cell authority of a live export.
pub fn append_completed_output_import_wire(
  value : CompletedOutputImport,
  text : String,
  limits : RetainedRowDecodeLimits,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[Unit, CompletedImportIssue] {
  if !value.open || value.reading {
    return Err(Closed)
  }
  if !completed_output_available(value.source) {
    cancel_completed_output_import(value) |> ignore
    return Err(Unavailable)
  }
  let material = value.source.representation.unwrap()
  // A supplied current issuer cannot override a live export's exact reference
  // inventory. Stored-input readmission has no in-process export inventory.
  if reference_issuer is Some(_) && material.references is Some(_) {
    cancel_completed_output_import(value) |> ignore
    return Err(WireRow(InvalidShape))
  }
  let schema = material.receipt.schema
  let reference_cells = match material.references {
    None => None
    Some(references) => {
      let row = if @schema.all_fields_required(schema) {
        value.admitted.buffer.rows.length()
      } else {
        value.admitted.buffer.presence_rows.length()
      }
      guard completed_export_reference_row(references, row, limits.max_nodes)
        is Some(cells) else {
        cancel_completed_output_import(value) |> ignore
        return Err(WireRow(InvalidShape))
      }
      Some(cells)
    }
  }
  if !@schema.all_fields_required(schema) {
    return match
      read_retained_relation_row_references(
        schema,
        text,
        limits,
        value.admitted.buffer.budget.limits,
        reference_cells?,
        reference_issuer?,
      ) {
      Ok(row) => append_completed_output_import_presence(value, row)
      Err(issue) => {
        cancel_completed_output_import(value) |> ignore
        Err(WireRow(issue))
      }
    }
  }
  match
    decode_retained_row(
      schema,
      text,
      limits,
      reference_cells?,
      reference_issuer?,
    ) {
    Ok(values) => append_completed_output_import(value, values)
    Err(issue) => {
      cancel_completed_output_import(value) |> ignore
      Err(WireRow(issue))
    }
  }
}

///|
/// Decode against the receiving input's own schema and cumulative budget.
/// No completed producer or physical acquisition is issued by this step.
pub fn append_retained_input_row(
  input : AdmittedInput,
  row : @decode.Cursor,
  limits : RetainedRowDecodeLimits,
  issuer : @admitted.ReferenceIssuer,
) -> Result[Unit, AdmittedOutputWireIssue] {
  let buffer = input.buffer
  guard buffer.open && !buffer.reading else {
    return Err(Admission(ClosedCapture))
  }
  let cells = match
    decode_retained_presence_cells_at(
      buffer.schema,
      row,
      limits,
      reference_issuer=issuer,
    ) {
    Err(issue) => return Err(Wire(issue))
    Ok(value) => value
  }
  if @schema.all_fields_required(buffer.schema) {
    return append_admitted_input(input, cells.map(c => c.unwrap())).map_err(e => {
      Admission(e)
    })
  }
  let admitted = match
    admit_relation_row(buffer.schema, cells, buffer.budget.limits) {
    Ok(value) => value
    Err(e) => return Err(Wire(Presence(e)))
  }
  append_admitted_input_presence(input, admitted).map_err(e => Admission(e))
}
