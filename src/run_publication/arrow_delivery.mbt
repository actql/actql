///|
/// A projection over the same checked saved row shape used by Native result
/// readers. The pending value is at most one decoded row at a batch boundary.
struct ResultArrowDelivery {
  schema : ResultMaterialSchema
  fields : Array[@arrow.Field]
  prefix : Bytes
  max_bytes : Int32
  overhead : Int64
  mut pending : ResultMaterialRow?
}

///|
priv struct ResultArrowColumn {
  validity : Array[Byte]
  values : Array[Byte]
  offsets : Array[Byte]
  mut nulls : Int32
}

///|
pub fn prepare_result_arrow_delivery(
  schema_wire : String,
  fields : Array[String],
  schema_limits : CommittedPublicationLimits,
  row_limits : CommittedPublicationLimits,
  max_batch_bytes : Int32,
) -> Result[ResultArrowDelivery, DeliverySerializationIssue] {
  let schema = match
    prepare_result_material_schema(
      schema_wire,
      fields,
      schema_limits.wire_bytes,
      schema_limits.nodes,
      schema_limits.depth,
      fields.length(),
    ) {
    Ok(value) => value
    Err(_) => return Err(DeliverySerializationInvalidSchema)
  }
  let columns : Array[@arrow.Field] = []
  let mut name_bytes = 0L
  for index, contract in schema.contracts {
    let field = schema.fields[index]
    let kind : @arrow.FieldType = match contract.shape {
      Boolean => Boolean
      Signed64 => Signed64
      Number => Float64
      Text(_) => Utf8
      _ =>
        return Err(
          DeliverySerializationTypeMismatch(
            @contract.contract_type_name(contract),
          ),
        )
    }
    guard @scalar.admit_utf8_length(field, max_batch_bytes) is Ok(length) else {
      return Err(DeliverySerializationOutputLimit)
    }
    name_bytes += length.to_int64()
    if name_bytes + 64L * (columns.length() + 1).to_int64() + 128L >
      max_batch_bytes.to_int64() {
      return Err(DeliverySerializationOutputLimit)
    }
    columns.push({
      name: @utf8.encode(field),
      nullable: contract.nullable,
      kind,
    })
  }
  let prefix = @arrow.schema_message(columns[:])
  // FlatBuffers message framing, one node and at most three buffer entries
  // per field, plus each value buffer's alignment and the first Utf8 offset.
  let overhead = 128L + 96L * columns.length().to_int64()
  if prefix.length() > max_batch_bytes || overhead >= max_batch_bytes.to_int64() {
    return Err(DeliverySerializationOutputLimit)
  }
  Ok({
    schema: {
      ..schema,
      max_wire_bytes: row_limits.wire_bytes,
      max_nodes: row_limits.nodes,
      max_depth: row_limits.depth,
    },
    fields: columns,
    prefix,
    max_bytes: max_batch_bytes,
    overhead,
    pending: None,
  })
}

///|
pub fn ResultArrowDelivery::prefix(self : ResultArrowDelivery) -> Bytes {
  self.prefix
}

///|
pub fn ResultArrowDelivery::finish(
  self : ResultArrowDelivery,
) -> Result[Bytes, DeliverySerializationIssue] {
  if self.pending is Some(_) {
    Err(DeliverySerializationInvalidRow)
  } else {
    Ok(@arrow.end_message())
  }
}

///|
fn result_arrow_extent(
  row : ResultMaterialRow,
  fields : ArrayView[@arrow.Field],
  max_bytes : Int32,
) -> Result[Int64, DeliverySerializationIssue] {
  let mut size = 0L
  for index, field in fields {
    let extra = match (field.kind, row.cells[index].value) {
      (Boolean, Null | Boolean(_)) => 2L
      (Signed64, Null | Signed64(_)) | (Float64, Null | Number(_)) => 9L
      (Utf8, Null) => 5L
      (Utf8, Text(text)) =>
        match @scalar.admit_utf8_length(text, max_bytes) {
          Ok(length) => 5L + length.to_int64()
          Err(_) => return Err(DeliverySerializationOutputLimit)
        }
      _ => return Err(DeliverySerializationInvalidRow)
    }
    size += extra
  }
  Ok(size)
}

///|
fn append_arrow_bit(bits : Array[Byte], row : Int32, set : Bool) -> Unit {
  if row % 8 == 0 {
    bits.push(0)
  }
  if set {
    bits[row / 8] = bits[row / 8] | (1 << (row % 8)).to_byte()
  }
}

///|
fn append_result_arrow_cell(
  column : ResultArrowColumn,
  kind : @arrow.FieldType,
  row : Int32,
  cell : @admitted.Value,
) -> Unit {
  let valid = !(cell is Null)
  append_arrow_bit(column.validity, row, valid)
  if !valid {
    column.nulls += 1
  }
  match kind {
    Boolean => append_arrow_bit(column.values, row, cell is Boolean(true))
    Signed64 => {
      let bits = match cell {
        Signed64(value) => value.reinterpret_as_uint64()
        _ => 0UL
      }
      @arrow.append_bits64(column.values, bits)
    }
    Float64 => {
      let bits = match cell {
        Number(value) => value.reinterpret_as_uint64()
        _ => 0UL
      }
      @arrow.append_bits64(column.values, bits)
    }
    Utf8 => {
      if cell is Text(text) {
        for byte in @utf8.encode(text) {
          column.values.push(byte)
        }
      }
      @arrow.append_i32(column.offsets, column.values.length())
    }
  }
}

///|
fn append_result_arrow_buffer(
  body : Array[Byte],
  entries : Array[@arrow.Buffer],
  data : ArrayView[Byte],
) -> Unit {
  let offset = body.length()
  for byte in data {
    body.push(byte)
  }
  entries.push({ offset: offset.to_int64(), length: data.length().to_int64(), })
  for _ in 0..<((8 - body.length() % 8) % 8) {
    body.push(0)
  }
}

///|
/// Convert a bounded prefix of the original frame batch to one IPC message.
/// The driver retains the input batch until every row has been accounted for.
pub fn ResultArrowDelivery::batch(
  self : ResultArrowDelivery,
  rows : ArrayView[String],
) -> Result[(Bytes, Int32), DeliverySerializationIssue] {
  let columns : Array[ResultArrowColumn] = self.fields.map(field => {
    validity: [],
    values: [],
    offsets: if field.kind is Utf8 {
      [0, 0, 0, 0]
    } else {
      []
    },
    nulls: 0,
  })
  let mut encoded = 0
  let mut size = self.overhead
  for wire in rows {
    let row = match self.pending {
      Some(value) => value
      None =>
        match admit_result_material_row(self.schema, wire) {
          Ok(value) => value
          Err(_) => return Err(DeliverySerializationInvalidRow)
        }
    }
    let extent = match
      result_arrow_extent(row, self.fields[:], self.max_bytes) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if size + extent > self.max_bytes.to_int64() {
      self.pending = Some(row)
      break
    }
    self.pending = None
    for index, column in columns {
      append_result_arrow_cell(
        column,
        self.fields[index].kind,
        encoded,
        row.cells[index].value,
      )
    }
    size += extent
    encoded += 1
  }
  if encoded == 0 {
    return Err(DeliverySerializationOutputLimit)
  }
  let body : Array[Byte] = []
  let buffers : Array[@arrow.Buffer] = []
  for index, column in columns {
    append_result_arrow_buffer(
      body,
      buffers,
      if column.nulls == 0 {
        []
      } else {
        column.validity[:]
      },
    )
    if self.fields[index].kind is Utf8 {
      append_result_arrow_buffer(body, buffers, column.offsets[:])
    }
    append_result_arrow_buffer(body, buffers, column.values[:])
  }
  let header = @arrow.batch_message(
    encoded,
    columns.map(column => column.nulls)[:],
    buffers[:],
    body.length().to_int64(),
  )
  let length = header.length().to_int64() + body.length().to_int64()
  if length > self.max_bytes.to_int64() {
    return Err(DeliverySerializationOutputLimit)
  }
  let output = Buffer(capacity=length.to_int())
  output.write_bytesview(header[:])
  for byte in body {
    output.write_byte(byte)
  }
  Ok((output.to_bytes(), encoded))
}
