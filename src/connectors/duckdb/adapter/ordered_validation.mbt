///|
/// Compiled only for a terminal, exclusive Sort and Take. The first statement
/// returns the actual field descriptors even when the table is empty.
pub struct OrderedValidation {
  query : NativeSourceOrder
  priv max_rows : Int32
  fields_sql : String
  counts_sql : String
  schema : @schema.Schema
}

///|
pub fn prepare_ordered_validation(
  query : NativeSourceOrder,
  max_rows : Int32,
  max_sql_bytes : Int32,
  max_value_bytes : Int32,
  max_work : Int32,
) -> OrderedValidation? {
  let prepared = @lower.bound_preparation(query.owner)
  let input = @sourcequery.source_acquisition_input(query.source)
  guard max_rows >= 0 &&
    max_sql_bytes > 0 &&
    max_value_bytes >= @encode.canonical_number_wire_byte_bound() &&
    @lower.preparation_input_count(prepared) == 1 &&
    input is @pipeline.Input(index) &&
    @sourcequery.source_acquisition_unary_steps(query.source, max_work)
    is Ok(steps) &&
    steps.length() == query.output_step + 1 &&
    @lower.preparation_input_keys(prepared, index) is Some(keys) &&
    @evidence.key_witness_count(keys) == 1 &&
    @evidence.key_witness_at(keys, 0) is Some(key) &&
    @evidence.key_field_count(key) == 1 &&
    @evidence.key_field_at(key, 0) is Some(field) &&
    field.name is @schema.Unqualified(name) &&
    @lower.preparation_input_schema(prepared, index) is Some(schema) &&
    @schema.all_fields_required(schema) &&
    @schema.field_count(schema) <= max_work &&
    @schema.lookup(schema, field.name) is Some(column) &&
    !column.nullable &&
    column.shape is @contract.Number else {
    return None
  }
  let header = { builder: StringBuilder(), remaining: max_sql_bytes, }
  try {
    sql_text(header, query.validation_sql)
    sql_text(header, " WHERE FALSE")
    let counts_sql = ordered_validation_sql(
      schema,
      name,
      query.validation_sql,
      max_sql_bytes,
      max_rows,
      relation=Some((query.database_schema, query.table)),
    )
    Some({
      query,
      max_rows,
      schema,
      fields_sql: header.builder.to_string(),
      counts_sql,
    })
  } catch {
    _ => None
  }
}

///|
fn ordered_validation_sql(
  schema : @schema.Schema,
  key : String,
  scan : String,
  max_bytes : Int32,
  max_rows : Int32,
  relation~ : (String, String)? = None,
) -> String raise SqlFailure {
  let output = { builder: StringBuilder(), remaining: max_bytes, }
  sql_text(output, "SELECT count(*) AS n, count(DISTINCT ")
  sql_identifier(output, key)
  sql_text(output, ") AS k, count(*) FILTER (WHERE FALSE")
  for i in 0..<@schema.field_count(schema) {
    let field = @schema.field_at(schema, i).unwrap()
    guard field.name is @schema.Unqualified(name) else { raise BadIdentifier }
    let column = @schema.field_contract(field)
    if !column.nullable {
      sql_text(output, " OR ")
      sql_identifier(output, name)
      sql_text(output, " IS NULL")
    }
    match column.shape {
      @contract.Boolean => ()
      @contract.Number => {
        // The ordinary numeric decoder also rejects negative zero.
        sql_text(output, " OR NOT isfinite(")
        sql_identifier(output, name)
        sql_text(output, ") OR (")
        sql_identifier(output, name)
        sql_text(output, " = 0 AND signbit(")
        sql_identifier(output, name)
        sql_text(output, "))")
      }
      _ => raise BadIdentifier
    }
  }
  sql_text(output, ") AS invalid FROM (")
  sql_text(output, scan)
  // Bound the input of DISTINCT, not its one-row aggregate. The extra
  // row only signals overflow and cannot authorize the ordered statement.
  sql_text(output, " LIMIT ")
  sql_text(output, (max_rows.to_int64() + 1L).to_string())
  sql_text(output, ") AS checked_input")
  // A view or generated expression need not yield the same values twice.
  // A missing catalog match yields no witness, never a zero-row receipt.
  if relation is Some((database_schema, table)) {
    sql_text(
      output, " HAVING EXISTS (SELECT 1 FROM duckdb_tables() WHERE database_name = current_database() AND schema_name = '",
    )
    sql_text(output, database_schema.replace_all(old="'", new="''"))
    sql_text(output, "' AND table_name = '")
    sql_text(output, table.replace_all(old="'", new="''"))
    sql_text(
      output, "' AND NOT temporary AND NOT EXISTS (SELECT 1 FROM duckdb_columns() AS c WHERE c.table_oid = duckdb_tables.table_oid AND c.column_default IS NOT NULL))",
    )
  }
  output.builder.to_string()
}

///|
/// Other numeric storage classes require the ordinary per-value decoder.
pub fn OrderedValidation::matches_fields(
  self : Self,
  fields : Array[(String, PhysicalType)],
) -> Bool {
  if fields.length() != @schema.field_count(self.schema) {
    return false
  }
  for i, (name, physical) in fields {
    let field = @schema.field_at(self.schema, i).unwrap()
    if name != @schema.reference_name(field.name) {
      return false
    }
    match (@schema.field_contract(field).shape, physical) {
      (@contract.Number, Float64) | (@contract.Boolean, Boolean) => ()
      _ => return false
    }
  }
  true
}

///|
#derive(Eq, Debug)
pub(all) enum OrderedValidationIssue {
  InvalidWitness
  InvalidInput
  InputRowLimit
}

///|
fn ordered_validation_counts(
  fields : Array[(String, PhysicalType)],
  columns : Array[@decode.Cursor],
  max_rows : Int32,
  max_cells : Int32,
  width : Int32,
) -> Result[Int32, OrderedValidationIssue] {
  guard fields.length() == 3 &&
    columns.length() == 3 &&
    width > 0 &&
    max_rows >= 0 &&
    max_cells >= 0 else {
    return Err(InvalidWitness)
  }
  let expected = ["n", "k", "invalid"]
  let mut rows = 0L
  let mut valid = true
  for i, column in columns {
    guard fields[i] == (expected[i], Integer(bits=64, signed=true)) &&
      @decode.array_length(column) == Some(1) &&
      @decode.element_at(column, 0) is Some(cell) &&
      @decode.text(cell) is Ok(text) else {
      return Err(InvalidWitness)
    }
    let count = @string.parse_int64(text) catch {
      _ => return Err(InvalidWitness)
    }
    guard count >= 0L && count.to_string() == text else {
      return Err(InvalidWitness)
    }
    if i > 0 && count > rows {
      return Err(InvalidWitness)
    }
    match i {
      0 => rows = count
      1 => if count != rows { valid = false }
      _ => if count != 0L { valid = false }
    }
  }
  if rows == max_rows.to_int64() + 1L {
    return Err(InputRowLimit)
  }
  guard rows <= max_rows.to_int64() && rows <= (max_cells / width).to_int64() else {
    return Err(InvalidWitness)
  }
  if !valid {
    return Err(InvalidInput)
  }
  Ok(rows.to_int())
}

///|
pub fn OrderedValidation::validated_rows(
  self : Self,
  fields : Array[(String, PhysicalType)],
  columns : Array[@decode.Cursor],
  max_cells : Int32,
) -> Result[Int32, OrderedValidationIssue] {
  ordered_validation_counts(
    fields,
    columns,
    self.max_rows,
    max_cells,
    @schema.field_count(self.schema),
  )
}
