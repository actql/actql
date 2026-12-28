///|
pub(all) struct PhysicalResultLimits {
  max_rows : Int32
  max_cells : Int32
  max_nodes : Int32
  max_text_bytes : Int32
}

///|
pub(all) enum PhysicalResultIssue {
  InvalidLimits
  MetadataLimit
  SchemaMismatch
  ShapeMismatch
  RowLimit
  CellLimit
  Terminal
  FieldType(Int32, ValueIssue)
  Cell(Int32, Int32, ValueIssue)
}

///|
/// Physical input validation only: neither native semantics nor completion
/// evidence. The owner must retain this exact receiver across all result chunks.
struct PhysicalResult {
  schema : @schema.Schema
  mappings : Array[(Int32, ValueMapping)]
  limits : PhysicalResultLimits
  mut rows : Int32
  mut cells : Int32
  mut nodes : Int32
  mut text_bytes : Int32
  mut terminal : Bool
}

///|
struct PhysicalBatch {
  owner : PhysicalResult
  rows : Int32
  values : Array[@admitted.CheckedValue]
}

///|
pub fn prepare_physical_result(
  schema : @schema.Schema,
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
) -> Result[PhysicalResult, PhysicalResultIssue] {
  let expected = Array::makei(@schema.field_count(schema), index => {
    @schema.reference_name(@schema.field_at(schema, index).unwrap().name)
  })
  prepare_physical_result_named(
    schema, expected, fields, limits, max_metadata_work,
  )
}

///|
/// Admit a physical result whose collision-free transport names are owned by
/// the compiled query. Logical result names remain those of the checked schema.
fn prepare_physical_result_named(
  schema : @schema.Schema,
  expected_names : Array[String],
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
  signed_sum_columns~ : Array[Bool] = [],
) -> Result[PhysicalResult, PhysicalResultIssue] {
  if limits.max_rows < 0 ||
    limits.max_cells < 0 ||
    limits.max_nodes < 0 ||
    limits.max_text_bytes < 0 ||
    max_metadata_work < 0 {
    return Err(InvalidLimits)
  }
  let count = @schema.field_count(schema)
  if count != fields.length() || count != expected_names.length() {
    return Err(SchemaMismatch)
  }
  if count > max_metadata_work {
    return Err(MetadataLimit)
  }
  let mut work = max_metadata_work - count
  let mappings = []
  for column in 0..<count {
    let field = @schema.field_at(schema, column).unwrap()
    let expected = expected_names[column]
    let mut matched = None
    for index, (name, physical) in fields {
      if work == 0 {
        return Err(MetadataLimit)
      }
      work -= 1
      for text in [expected, name] {
        match @scalar.admit_utf8_length(text, work) {
          Ok(bytes) => work -= bytes
          Err(_) => return Err(MetadataLimit)
        }
      }
      if name == expected {
        if matched is Some(_) {
          return Err(SchemaMismatch)
        }
        let selected = if signed_sum_columns.get(column) == Some(true) {
          // This conversion belongs only to a compiled signed SUM output.
          if physical is Decimal(precision=38, scale=0) &&
            field.contract.shape is @contract.Signed64 {
            Ok({ physical, contract: field.contract, })
          } else {
            Err(TypeMismatch)
          }
        } else {
          prepare_value_mapping(physical, field.contract)
        }
        let mapping = match selected {
          Ok(value) => value
          Err(issue) => return Err(FieldType(column, issue))
        }
        matched = Some((index, mapping))
      }
    }
    guard matched is Some(mapping) else { return Err(SchemaMismatch) }
    mappings.push(mapping)
  }
  Ok({
    schema,
    mappings,
    limits,
    rows: 0,
    cells: 0,
    nodes: 0,
    text_bytes: 0,
    terminal: false,
  })
}

///|
/// Columns are bounded decoded transport arrays in the prepared field order.
/// A rejected chunk makes this receiving attempt terminal, even if caught.
/// Successful batches remain provisional and cannot alone issue completion.
pub fn admit_physical_chunk(
  result : PhysicalResult,
  row_count : Int32,
  columns : Array[@decode.Cursor],
) -> Result[PhysicalBatch, PhysicalResultIssue] {
  if result.terminal {
    return Err(Terminal)
  }
  result.terminal = true
  let count = result.mappings.length()
  if row_count < 0 || columns.length() != count {
    return Err(ShapeMismatch)
  }
  if row_count > result.limits.max_rows - result.rows {
    return Err(RowLimit)
  }
  if count > 0 && row_count > (result.limits.max_cells - result.cells) / count {
    return Err(CellLimit)
  }
  for column in columns {
    if @decode.array_length(column) != Some(row_count) {
      return Err(ShapeMismatch)
    }
  }
  let values = []
  for row in 0..<row_count {
    for column, (source, mapping) in result.mappings {
      let payload = @decode.element_at(columns[source], row).unwrap()
      let (value, nodes, bytes) = match
        admit_physical_usage(mapping, payload, {
          max_nodes: result.limits.max_nodes - result.nodes,
          max_text_bytes: result.limits.max_text_bytes - result.text_bytes,
          max_depth: 0,
        }) {
        Ok(value) => value
        Err(issue) => return Err(Cell(result.rows + row, column, issue))
      }
      result.nodes += nodes
      result.text_bytes += bytes
      values.push(value)
    }
  }
  result.rows += row_count
  result.cells += row_count * count
  result.terminal = false
  Ok({ owner: result, rows: row_count, values, })
}

///|
pub fn physical_batch_cell(
  batch : PhysicalBatch,
  row : Int32,
  column : Int32,
) -> @admitted.CheckedValue? {
  let count = batch.owner.mappings.length()
  if row < 0 || row >= batch.rows || column < 0 || column >= count {
    return None
  }
  batch.values.get(row * count + column)
}

///|
pub fn physical_batch_rows(batch : PhysicalBatch) -> Int32 {
  batch.rows
}

///|
pub fn physical_batch_owner(batch : PhysicalBatch) -> PhysicalResult {
  batch.owner
}

///|
pub fn physical_result_schema(result : PhysicalResult) -> @schema.Schema {
  result.schema
}

///|
/// Physical source column for each logical schema column. This is bounded
/// metadata established from exact field names and contracts, not value
/// admission or execution evidence.
pub fn physical_result_source_columns(
  result : PhysicalResult,
) -> FixedArray[Int32] {
  FixedArray::makei(result.mappings.length(), column => {
    result.mappings[column].0
  })
}

///|
pub fn physical_result_usage(
  result : PhysicalResult,
) -> (Int32, Int32, Int32, Int32) {
  (result.rows, result.cells, result.nodes, result.text_bytes)
}

///|
pub fn cancel_physical_result(result : PhysicalResult) -> Unit {
  result.terminal = true
}
