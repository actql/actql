///|
/// Portable owner of the three canonical Result delivery formats. The
/// environment adapter supplies one already bounded canonical row at a time;
/// it never decides field order, scalar spelling, or CSV quoting.
struct ResultDeliverySerializer {
  format : DeliverySerializationFormat
  schema : @json.CanonicalValue
  fields : Array[String]
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  mut state : DeliverySerializationState
}

///|
priv enum DeliverySerializationFormat {
  JsonDocument
  JsonLines
  Csv
}

///|
priv enum DeliverySerializationState {
  BeforeDelivery
  FirstDeliveryRow
  AdditionalDeliveryRow
  DeliveryFinished
}

///|
#derive(Eq, Debug)
pub(all) enum DeliverySerializationIssue {
  DeliverySerializationUnsupportedFormat(String)
  DeliverySerializationInvalidLimits
  DeliverySerializationInvalidSchema
  DeliverySerializationInvalidFields
  DeliverySerializationInvalidRow
  DeliverySerializationTypeMismatch(String)
  DeliverySerializationNul
  DeliverySerializationOutputLimit
  DeliverySerializationClosed
}

///|
fn bounded_delivery_bytes(
  text : String,
  max_wire_bytes : Int32,
) -> Result[Bytes, DeliverySerializationIssue] {
  let bytes = @utf8.encode(text)
  if bytes.length() > max_wire_bytes {
    Err(DeliverySerializationOutputLimit)
  } else {
    Ok(bytes)
  }
}

///|
fn bounded_delivery_text(
  text : String,
  max_wire_bytes : Int32,
) -> Result[String, DeliverySerializationIssue] {
  match @scalar.admit_utf8_length(text, max_wire_bytes) {
    Ok(_) => Ok(text)
    Err(_) => Err(DeliverySerializationOutputLimit)
  }
}

///|
fn delivery_value_has_nul(value : @json.CanonicalValue) -> Bool {
  match value {
    @json.String(text) => text.contains("\u{0}")
    @json.Array(items) => @json.array_values(items).any(delivery_value_has_nul)
    @json.Object(_) =>
      @json.object_fields(value)
      .unwrap()
      .any(entry => entry.0.contains("\u{0}") || delivery_value_has_nul(entry.1))
    _ => false
  }
}

///|
fn delivery_schema_type(
  schema : @json.CanonicalValue,
  field : String,
) -> (String, Bool)? {
  guard @json.object_field(schema, field) is Some(contract) else { return None }
  guard optional_string(@json.object_field(contract, "type")) is Some(kind) else {
    return None
  }
  guard @json.object_field(contract, "nullable") is Some(@json.Bool(nullable)) else {
    return None
  }
  Some((kind, nullable))
}

///|
let csv_delivery_quote_quantum = 64

///|
fn csv_quote(text : String) -> Result[String, DeliverySerializationIssue] {
  // Preserve the existing always-quoted Result wire. Content generation will
  // drive the same escape cursor with its separately checked framing policy.
  let cursor = match start_csv_quoted_text(text, 2147483647) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let output = StringBuilder()
  while true {
    let (piece, complete, _) = match
      advance_csv_quoted_text(cursor, csv_delivery_quote_quantum) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    output.write_string(piece)
    if complete {
      return Ok(output.to_string())
    }
  } nobreak {
    Err(DeliverySerializationClosed)
  }
}

///|
fn canonical_delivery_value(
  value : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, DeliverySerializationIssue] {
  if delivery_value_has_nul(value) {
    return Err(DeliverySerializationNul)
  }
  Ok(@json.stringify_value(value, max_wire_bytes, max_nodes, max_depth)) catch {
    _ => Err(DeliverySerializationOutputLimit)
  }
}

///|
fn csv_delivery_value(
  value : @json.CanonicalValue,
  kind : String,
  nullable : Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, DeliverySerializationIssue] {
  if value is @json.Null {
    if nullable {
      return Ok("\\N")
    }
    return Err(DeliverySerializationTypeMismatch(kind))
  }
  match kind {
    "string" | "timestamp" | "date" =>
      match value {
        @json.String(text) => csv_quote(text)
        _ => Err(DeliverySerializationTypeMismatch(kind))
      }
    "number" =>
      match value {
        @json.Number(_) =>
          canonical_delivery_value(value, max_wire_bytes, max_nodes, max_depth)
        _ => Err(DeliverySerializationTypeMismatch(kind))
      }
    "integer" =>
      match value {
        @json.Number(number) =>
          match @scalar.read_safe_integer(number) {
            Some(_) =>
              canonical_delivery_value(
                value, max_wire_bytes, max_nodes, max_depth,
              )
            None => Err(DeliverySerializationTypeMismatch(kind))
          }
        _ => Err(DeliverySerializationTypeMismatch(kind))
      }
    "int64" =>
      match value {
        @json.String(text) if @admitted.parse_canonical_signed64(text)
          is Some(_) => Ok(text)
        _ => Err(DeliverySerializationTypeMismatch(kind))
      }
    "decimal" =>
      match value {
        @json.String(text) =>
          if text.contains("\u{0}") {
            Err(DeliverySerializationNul)
          } else {
            Ok(text)
          }
        _ => Err(DeliverySerializationTypeMismatch(kind))
      }
    "boolean" =>
      match value {
        @json.Bool(flag) => Ok(if flag { "true" } else { "false" })
        _ => Err(DeliverySerializationTypeMismatch(kind))
      }
    "array" | "object" | "vector" | "json" | "resource_ref" | "content_ref" => {
      let text = match
        canonical_delivery_value(value, max_wire_bytes, max_nodes, max_depth) {
        Ok(text) => text
        Err(issue) => return Err(issue)
      }
      csv_quote(text)
    }
    _ => Err(DeliverySerializationTypeMismatch(kind))
  }
}

///|
fn validate_delivery_fields(
  schema : @json.CanonicalValue,
  fields : ArrayView[String],
) -> Bool {
  guard @json.object_fields(schema) is Some(schema_fields) else { return false }
  if schema_fields.length() != fields.length() {
    return false
  }
  let seen : Map[String, Unit] = Map([])
  for field in fields {
    if field.is_empty() ||
      field.contains("\u{0}") ||
      seen.contains(field) ||
      delivery_schema_type(schema, field) is None {
      return false
    }
    seen[field] = ()
  }
  true
}

///|
pub fn prepare_result_delivery_serializer(
  format : String,
  schema_wire : String,
  fields : Array[String],
  schema_limits : CommittedPublicationLimits,
  row_limits : CommittedPublicationLimits,
) -> Result[ResultDeliverySerializer, DeliverySerializationIssue] {
  prepare_result_delivery_serializer_from_view(
    format,
    schema_wire,
    fields[:],
    schema_limits,
    row_limits,
  )
}

///|
pub fn prepare_result_delivery_serializer_from_view(
  format : String,
  schema_wire : String,
  fields : ArrayView[String],
  schema_limits : CommittedPublicationLimits,
  row_limits : CommittedPublicationLimits,
) -> Result[ResultDeliverySerializer, DeliverySerializationIssue] {
  let format = match format {
    "json" => JsonDocument
    "jsonl" => JsonLines
    "csv" => Csv
    _ => return Err(DeliverySerializationUnsupportedFormat(format))
  }
  if schema_limits.wire_bytes < 1 ||
    schema_limits.nodes < 1 ||
    schema_limits.depth < 1 ||
    row_limits.wire_bytes < 1 ||
    row_limits.nodes < 1 ||
    row_limits.depth < 1 {
    return Err(DeliverySerializationInvalidLimits)
  }
  let schema = match
    parse_contract_wire(
      schema_wire,
      schema_limits.wire_bytes,
      schema_limits.nodes,
      schema_limits.depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(DeliverySerializationInvalidSchema)
  }
  if !validate_delivery_fields(schema, fields) {
    return Err(DeliverySerializationInvalidFields)
  }
  Ok({
    format,
    schema,
    fields: fields.to_owned(),
    max_wire_bytes: row_limits.wire_bytes,
    max_nodes: row_limits.nodes,
    max_depth: row_limits.depth,
    state: BeforeDelivery,
  })
}

///|
pub fn ResultDeliverySerializer::csv_quoting_quantum(self : Self) -> Int32? {
  if self.format is Csv {
    Some(csv_delivery_quote_quantum)
  } else {
    None
  }
}

///|
pub fn begin_result_delivery(
  serializer : ResultDeliverySerializer,
) -> Result[String, DeliverySerializationIssue] {
  begin_delivery_text(serializer).bind(text => {
    bounded_delivery_text(text, serializer.max_wire_bytes)
  })
}

///|
pub fn begin_result_delivery_bytes(
  serializer : ResultDeliverySerializer,
) -> Result[Bytes, DeliverySerializationIssue] {
  begin_delivery_text(serializer).bind(text => {
    bounded_delivery_bytes(text, serializer.max_wire_bytes)
  })
}

///|
fn begin_delivery_text(
  serializer : ResultDeliverySerializer,
) -> Result[String, DeliverySerializationIssue] {
  guard serializer.state is BeforeDelivery else {
    return Err(DeliverySerializationClosed)
  }
  serializer.state = FirstDeliveryRow
  let text = match serializer.format {
    JsonDocument => "["
    JsonLines => ""
    Csv => {
      let output = StringBuilder()
      for index, field in serializer.fields {
        if index > 0 {
          output.write_char(',')
        }
        let quoted = match csv_quote(field) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        output.write_string(quoted)
      }
      output.write_char('\n')
      output.to_string()
    }
  }
  Ok(text)
}

///|
fn exact_delivery_row(
  serializer : ResultDeliverySerializer,
  row_wire : String,
) -> Result[@json.CanonicalValue, DeliverySerializationIssue] {
  let row = match
    parse_contract_wire(
      row_wire,
      serializer.max_wire_bytes,
      serializer.max_nodes,
      serializer.max_depth,
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(DeliverySerializationInvalidRow)
  }
  guard @json.object_fields(row) is Some(row_fields) else {
    return Err(DeliverySerializationInvalidRow)
  }
  if row_fields.length() != serializer.fields.length() {
    return Err(DeliverySerializationInvalidRow)
  }
  for field in serializer.fields {
    if @json.object_field(row, field) is None {
      return Err(DeliverySerializationInvalidRow)
    }
  }
  Ok(row)
}

///|
fn ordered_json_delivery_row(
  serializer : ResultDeliverySerializer,
  row : @json.CanonicalValue,
) -> Result[String, DeliverySerializationIssue] {
  let writer = @encode.writer(
    serializer.max_wire_bytes,
    serializer.max_nodes,
    serializer.max_depth,
  ) catch {
    _ => return Err(DeliverySerializationOutputLimit)
  }
  try {
    @encode.begin_object(writer)
    for field in serializer.fields {
      @encode.key(writer, field)
      @json.emit_value(@json.object_field(row, field).unwrap(), writer)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(DeliverySerializationOutputLimit)
  }
}

///|
fn csv_delivery_row(
  serializer : ResultDeliverySerializer,
  row : @json.CanonicalValue,
) -> Result[String, DeliverySerializationIssue] {
  let output = StringBuilder()
  for index, field in serializer.fields {
    if index > 0 {
      output.write_char(',')
    }
    guard delivery_schema_type(serializer.schema, field)
      is Some((kind, nullable)) else {
      return Err(DeliverySerializationInvalidSchema)
    }
    let cell = match
      csv_delivery_value(
        @json.object_field(row, field).unwrap(),
        kind,
        nullable,
        serializer.max_wire_bytes,
        serializer.max_nodes,
        serializer.max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    output.write_string(cell)
  }
  output.write_char('\n')
  Ok(output.to_string())
}

///|
pub fn next_result_delivery_row(
  serializer : ResultDeliverySerializer,
  row_wire : String,
) -> Result[String, DeliverySerializationIssue] {
  next_delivery_text(serializer, row_wire).bind(text => {
    bounded_delivery_text(text, serializer.max_wire_bytes)
  })
}

///|
pub fn next_result_delivery_row_bytes(
  serializer : ResultDeliverySerializer,
  row_wire : String,
) -> Result[Bytes, DeliverySerializationIssue] {
  next_delivery_text(serializer, row_wire).bind(text => {
    bounded_delivery_bytes(text, serializer.max_wire_bytes)
  })
}

///|
fn next_delivery_text(
  serializer : ResultDeliverySerializer,
  row_wire : String,
) -> Result[String, DeliverySerializationIssue] {
  let separator = match serializer.state {
    FirstDeliveryRow => ""
    AdditionalDeliveryRow => ","
    BeforeDelivery | DeliveryFinished => return Err(DeliverySerializationClosed)
  }
  let row = match exact_delivery_row(serializer, row_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let output = match serializer.format {
    Csv => csv_delivery_row(serializer, row)
    JsonDocument =>
      ordered_json_delivery_row(serializer, row).map(text => separator + text)
    JsonLines =>
      ordered_json_delivery_row(serializer, row).map(text => text + "\n")
  }
  match output {
    Ok(text) => {
      serializer.state = AdditionalDeliveryRow
      Ok(text)
    }
    Err(issue) => Err(issue)
  }
}

///|
pub fn finish_result_delivery(
  serializer : ResultDeliverySerializer,
) -> Result[String, DeliverySerializationIssue] {
  match serializer.state {
    FirstDeliveryRow | AdditionalDeliveryRow =>
      serializer.state = DeliveryFinished
    BeforeDelivery | DeliveryFinished => return Err(DeliverySerializationClosed)
  }
  match serializer.format {
    JsonDocument => Ok("]")
    JsonLines | Csv => Ok("")
  }
}

///|
pub fn finish_result_delivery_bytes(
  serializer : ResultDeliverySerializer,
) -> Result[Bytes, DeliverySerializationIssue] {
  finish_result_delivery(serializer).map(text => @utf8.encode(text))
}
