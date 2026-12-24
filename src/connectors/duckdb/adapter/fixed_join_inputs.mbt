///|
/// Owned fixed imports and bounded deferred join preflight. This is preparation, not
/// authority to publish output or skip transport/output-capacity verification.
struct FixedJoinInputs {
  query : NativeInnerJoin
  inputs : Array[@execution.FixedRelationRead]
  imports : Array[FixedImport]
  validation_limits : @execution.FixedJoinValidationLimits
}

///|
pub(all) enum FixedJoinInputIssue {
  Validation(@execution.RowIssue)
  Import(NativeQueryIssue)
}

///|
pub fn prepare_fixed_join_inputs(
  query : NativeInnerJoin,
  inputs : Array[@execution.ProducerRead],
  validation_limits : @execution.FixedJoinValidationLimits,
  max_columns : Int32,
  max_sql_bytes : Int32,
) -> Result[FixedJoinInputs, FixedJoinInputIssue] {
  prepare_fixed_relation_join_inputs(
    query,
    inputs.map(@execution.fixed_completed_relation_read),
    validation_limits,
    max_columns,
    max_sql_bytes,
  )
}

///|
pub fn prepare_fixed_relation_join_inputs(
  query : NativeInnerJoin,
  inputs : Array[@execution.FixedRelationRead],
  validation_limits : @execution.FixedJoinValidationLimits,
  max_columns : Int32,
  max_sql_bytes : Int32,
) -> Result[FixedJoinInputs, FixedJoinInputIssue] {
  if max_columns < 0 ||
    max_sql_bytes < 0 ||
    validation_limits.max_rows < 0 ||
    validation_limits.max_work < 0 ||
    validation_limits.max_entries < 0 {
    return Err(Import(InvalidLimits))
  }
  if inputs.length() != query.tables.length() {
    return Err(Validation(InputMismatch))
  }
  for port in 0..<inputs.length() {
    if !@execution.fixed_relation_read_matches_input(
        inputs[port],
        query.owner,
        port,
      ) {
      return Err(Validation(InputMismatch))
    }
  }
  let mut columns = max_columns
  let mut bytes = max_sql_bytes
  let imports = []
  for port in 0..<inputs.length() {
    let imported = match
      prepare_fixed_relation_import(
        inputs[port],
        query.tables[port],
        columns,
        bytes,
        ordinal=true,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Import(issue))
    }
    columns -= imported.logical_columns
    for text in [imported.create_sql, imported.insert_sql] {
      match @scalar.admit_utf8_length(text, bytes) {
        Ok(size) => bytes -= size
        Err(_) => return Err(Import(Limit))
      }
    }
    imports.push(imported)
  }
  Ok({ query, inputs: inputs.copy(), imports, validation_limits, })
}

///|
pub fn fixed_join_inputs_available(value : FixedJoinInputs) -> Bool {
  value.inputs.all(input => @execution.fixed_relation_read_available(input))
}

///|
pub fn fixed_join_inputs_query(value : FixedJoinInputs) -> NativeInnerJoin {
  value.query
}

///|
pub fn fixed_join_import_count(value : FixedJoinInputs) -> Int32 {
  value.imports.length()
}

///|
pub fn fixed_join_import_at(
  value : FixedJoinInputs,
  port : Int32,
) -> FixedImport? {
  value.imports.get(port)
}

///|
pub fn validate_fixed_join_preflight(
  value : FixedJoinInputs,
) -> Result[@execution.FixedJoinValidation, @execution.RowIssue] {
  @execution.validate_fixed_relation_join_inputs(
    value.query.owner,
    value.query.profile,
    value.inputs,
    value.validation_limits,
  )
}
