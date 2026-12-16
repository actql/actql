///|
/// The catalog check and the selected native query refer to one owned table.
/// The Host owns permission and the transaction used for both commands.
struct NativeScan {
  query : NativeQuery
  output_schema : @schema.Schema
}

///|
pub fn prepare_native_scan(
  query : NativeQuery,
  max_columns : Int32,
  max_sql_bytes : Int32,
) -> Result[NativeScan, NativeQueryIssue] {
  if max_columns < 0 || max_sql_bytes < 0 {
    return Err(InvalidLimits)
  }
  let prepared = @lower.bound_preparation(query.owner)
  guard @lower.preparation_schema_at(prepared, @pipeline.Step(1))
    is Some(output_schema) else {
    return Err(UnsupportedShape)
  }
  if @schema.field_count(output_schema) > max_columns ||
    native_query_sql(query).length() > max_sql_bytes {
    return Err(Limit)
  }
  Ok({ query, output_schema, })
}

///|
fn compile_scan_sql(
  schema : @schema.Schema,
  database_schema : String,
  table : String,
  max_columns : Int32,
  max_sql_bytes : Int32,
) -> Result[String, NativeQueryIssue] {
  if max_columns < 0 || max_sql_bytes < 0 {
    return Err(InvalidLimits)
  }
  let count = @schema.field_count(schema)
  if count > max_columns {
    return Err(Limit)
  }
  if count == 0 {
    return Err(UnsupportedShape)
  }
  let output = { builder: StringBuilder(), remaining: max_sql_bytes, }
  try {
    sql_text(output, "SELECT ")
    for i in 0..<count {
      let field = @schema.field_at(schema, i).unwrap()
      guard field.name is @schema.Unqualified(name) else {
        return Err(UnsupportedField)
      }
      if i > 0 {
        sql_text(output, ", ")
      }
      sql_identifier(output, name)
    }
    sql_text(output, " FROM ")
    sql_identifier(output, database_schema)
    sql_text(output, ".")
    sql_identifier(output, table)
    Ok(output.builder.to_string())
  } catch {
    TextLimit => Err(Limit)
    BadIdentifier => Err(InvalidIdentifier)
  }
}

///|
pub fn native_scan_query(scan : NativeScan) -> NativeQuery {
  scan.query
}

///|
/// Catalog-only verification command; it does not export source rows.
pub fn native_scan_metadata_sql(_scan : NativeScan) -> String {
  source_table_metadata_sql()
}

///|
pub fn native_scan_metadata_parameter(
  scan : NativeScan,
  index : Int32,
) -> PhysicalParameter? {
  let value = match index {
    0 => scan.query.database_schema
    1 => scan.query.table
    _ => return None
  }
  // Physical catalog names are Host identifiers, not ActQL scalar literals.
  Some({ id: "VARCHAR", decimal: None, value: ScalarText(value), })
}

///|
pub fn prepare_scan_output_receiver(
  scan : NativeScan,
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
) -> Result[PhysicalResult, PhysicalResultIssue] {
  prepare_physical_result(scan.output_schema, fields, limits, max_metadata_work)
}
