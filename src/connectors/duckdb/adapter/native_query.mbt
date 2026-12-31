///|
pub(all) enum NativeQueryIssue {
  InvalidLimits
  InputUnavailable
  Limit
  Planning(@planning.QueryPlanningIssue)
  UnsupportedShape
  UnsupportedPredicate
  UnsupportedField
  Pushdown(@environment.PushdownResidualReason)
  InvalidIdentifier
  Lowering(@lower.KernelIssue)
  Parameter(ValueIssue)
}

///|
pub(all) struct NativeQueryLimits {
  max_entries : Int32
  max_sql_bytes : Int32
  expressions : @lower.ExpressionLimits
}

///|
/// Compilation is not authority or completion. The exact checked owner stays
/// attached for runtime eligibility and completion validation by the Host.
struct NativeQuery {
  owner : @lower.BoundPrepared
  sql : String
  parameter : PhysicalParameter
  predicate_field : (String, @contract.Contract)?
  database_schema : String
  table : String
}

///|
priv struct SqlText {
  builder : StringBuilder
  mut remaining : Int32
}

///|
priv suberror SqlFailure {
  TextLimit
  BadIdentifier
}

///|
fn sql_text(output : SqlText, text : String) -> Unit raise SqlFailure {
  match @scalar.admit_utf8_length(text, output.remaining) {
    Err(_) => raise TextLimit
    Ok(bytes) => {
      output.remaining -= bytes
      output.builder.write_string(text)
    }
  }
}

///|
fn sql_identifier(output : SqlText, name : String) -> Unit raise SqlFailure {
  if name == "" {
    raise BadIdentifier
  }
  // Validate Unicode and charge all bytes before building the quoted spelling.
  let bytes = match @scalar.admit_utf8_length(name, output.remaining) {
    Ok(bytes) => bytes
    Err(_) => raise TextLimit
  }
  output.remaining -= bytes
  sql_text(output, "\"")
  for char in name.iter() {
    if char == '\u0000' {
      raise BadIdentifier
    }
    if char == '"' {
      sql_text(output, "\"")
    }
    output.builder.write_char(char)
  }
  sql_text(output, "\"")
}

///|
/// A physical table address supplied by trusted Host binding, not user SQL.
/// Only direct InputField comparisons against an already bound scalar compile.
/// Runtime admission checks metadata and the values returned by this query.
pub fn compile_native_filter_select(
  owner : @lower.BoundPrepared,
  database_schema : String,
  table : String,
  limits : NativeQueryLimits,
) -> Result[NativeQuery, NativeQueryIssue] {
  compile_native_filter_select_base(owner, database_schema, table, limits, None)
}

///|
/// Compile only an explicitly selected capture prefix, preserving its original
/// checked owner. Later Local operations never enter this acquisition SQL.
pub fn compile_native_filter_select_prefix(
  sequence : @lower.PreparedSequence,
  database_schema : String,
  table : String,
  limits : NativeQueryLimits,
  pushdown~ : (@sourcequery.SourceAcquisition, @environment.SourcePushdown?)? = None,
) -> Result[NativeQuery, NativeQueryIssue] {
  if @lower.sequence_count(sequence) != 2 {
    return Err(UnsupportedShape)
  }
  compile_native_filter_select_base(
    @lower.sequence_owner(sequence),
    database_schema,
    table,
    limits,
    None,
    owned_prefix=true,
    pushdown~,
  )
}

///|
fn compile_native_filter_select_base(
  owner : @lower.BoundPrepared,
  database_schema : String,
  table : String,
  limits : NativeQueryLimits,
  occurrence : (String, String)?,
  owned_prefix~ : Bool = false,
  pushdown~ : (@sourcequery.SourceAcquisition, @environment.SourcePushdown?)? = None,
) -> Result[NativeQuery, NativeQueryIssue] {
  if limits.max_entries < 0 || limits.max_sql_bytes < 0 {
    return Err(InvalidLimits)
  }
  let preparation = @lower.bound_preparation(owner)
  if @lower.preparation_input_count(preparation) != 1 ||
    (!owned_prefix && @lower.node_count(preparation) != 2) {
    return Err(UnsupportedShape)
  }
  // The selected receipt cannot prove SourceView key uniqueness or ranking
  // across the whole input. Those Sources require broad admission.
  if @lower.preparation_input_is_source_view(preparation, 0) &&
    (
      @lower.preparation_input_keys(preparation, 0) is Some(_) ||
      (
        @lower.preparation_input_ranking(preparation, 0) is Some(scores) &&
        @evidence.ranking_score_count(scores) > 0
      )
    ) {
    return Err(UnsupportedShape)
  }
  let filter = match
    @lower.prepare_kernel(
      owner,
      0,
      max_bindings=limits.max_entries,
      max_name_bytes=limits.max_sql_bytes,
      limits.expressions,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Lowering(issue))
  }
  let projection = match
    @lower.prepare_kernel(
      owner,
      1,
      max_bindings=limits.max_entries,
      max_name_bytes=limits.max_sql_bytes,
      limits.expressions,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Lowering(issue))
  }
  if @lower.kernel_view_entries(filter) > limits.max_entries ||
    @lower.kernel_view_entries(projection) >
    limits.max_entries - @lower.kernel_view_entries(filter) {
    return Err(Limit)
  }
  guard @lower.kernel_body(filter) is @lower.Filter(expression) else {
    return Err(UnsupportedShape)
  }
  guard @lower.kernel_body(projection) is @lower.Select(fields) else {
    return Err(UnsupportedShape)
  }
  guard @lower.node_at(preparation, 0) is Some(filter_node) else {
    return Err(UnsupportedShape)
  }
  if @lower.kernel_input(projection) != @lower.node_id(filter_node) ||
    Some(@lower.kernel_input(filter)) != @lower.input_id(preparation, 0) {
    return Err(UnsupportedShape)
  }
  let (comparison, parameter) = match @lower.expression_body(expression) {
    Literal(value) if owned_prefix &&
      pushdown is None &&
      value.value is @admitted.Boolean(true) =>
      match prepare_physical_parameter(value) {
        Ok(parameter) => (None, parameter)
        Err(issue) => return Err(Parameter(issue))
      }
    _ =>
      match native_query_comparison(expression) {
        Ok((name, contract, symbol, parameter)) =>
          (Some((name, contract, symbol)), parameter)
        Err(issue) => return Err(issue)
      }
  }
  // An explicitly empty operation list keeps the exact filter/select Query
  // proof for this prefix. A declared operation is admitted through the shared
  // assessment even when the Source supports the filter/select Query as well.
  if pushdown is Some((source, declaration)) &&
    !(declaration is Some(declared) &&
    @environment.pushdown_operation_count(declared.contract) == 0) {
    guard @lower.preparation_input_schema(preparation, 0) is Some(input_schema) else {
      return Err(UnsupportedShape)
    }
    let capability = native_filter_select_capability(
      declaration, input_schema, expression,
    )
    guard @planning.assess_checked_source_pushdown(
        WholeInputRoute(source),
        owner,
        Some(capability),
        {
          work: limits.expressions.max_work,
          bindings: limits.max_entries,
          name_bytes: limits.max_sql_bytes,
          expression: limits.expressions,
        },
      )
      is Ok(assessment) else {
      return Err(UnsupportedShape)
    }
    match @planning.checked_filter_select_receipt(assessment) {
      Ok(_) => ()
      Err(MissingFilterSelect) => return Err(UnsupportedShape)
      Err(FilterSelectResidual(reason)) => return Err(Pushdown(reason))
    }
  }
  // Imports and returned columns have different physical mappings. Only the
  // checked projection needs to fit the regular result receiver.
  let projected = @lower.kernel_output_schema(projection)
  for index in 0..<@schema.field_count(projected) {
    let field = @schema.field_at(projected, index).unwrap()
    if parameter_type(field.contract) is Err(issue) {
      return Err(Parameter(issue))
    }
  }
  let output = { builder: StringBuilder(), remaining: limits.max_sql_bytes, }
  try {
    sql_text(output, "SELECT ")
    if occurrence is Some((ordinal, occurrence_name)) {
      sql_text(output, "\"__actql_input\".")
      sql_identifier(output, ordinal)
      sql_text(output, " AS ")
      sql_identifier(output, occurrence_name)
      sql_text(output, ", ")
    }
    for i, field in fields {
      guard field.input is @schema.Unqualified(input) else {
        return Err(UnsupportedField)
      }
      guard field.output is @schema.Unqualified(result) else {
        return Err(UnsupportedField)
      }
      if i > 0 {
        sql_text(output, ", ")
      }
      if occurrence is Some(_) {
        sql_text(output, "\"__actql_input\".")
      }
      sql_identifier(output, input)
      sql_text(output, " AS ")
      sql_identifier(output, result)
    }
    sql_text(output, " FROM ")
    sql_identifier(output, database_schema)
    sql_text(output, ".")
    sql_identifier(output, table)
    if occurrence is Some(_) {
      sql_text(output, " AS \"__actql_input\"")
    }
    sql_text(output, " WHERE ")
    if comparison is Some((name, contract, symbol)) {
      let number = contract.shape is @contract.Number
      // Validated physical integers/floats must compare in the checked binary64
      // domain, not DuckDB's parameter-dependent integer comparison coercions.
      if number {
        sql_text(output, "CAST(")
      }
      if occurrence is Some(_) {
        sql_text(output, "\"__actql_input\".")
      }
      sql_identifier(output, name)
      if number {
        sql_text(output, " AS DOUBLE)")
      }
      sql_text(output, symbol)
    }
    sql_text(output, "?")
    if occurrence is Some((ordinal, _)) {
      sql_text(output, " ORDER BY \"__actql_input\".")
      sql_identifier(output, ordinal)
      sql_text(output, " ASC")
    }
    Ok({
      owner,
      sql: output.builder.to_string(),
      parameter,
      predicate_field: comparison.map(item => (item.0, item.1)),
      database_schema,
      table,
    })
  } catch {
    TextLimit => Err(Limit)
    BadIdentifier => Err(InvalidIdentifier)
  }
}

///|
fn native_query_comparison(
  expression : @lower.Expression,
) -> Result[
  (String, @contract.Contract, String, PhysicalParameter),
  NativeQueryIssue,
] {
  guard @lower.expression_body(expression)
    is @lower.Binary(operator, left, right) else {
    return Err(UnsupportedPredicate)
  }
  guard @lower.expression_body(left)
    is @lower.Field(_, @relation.InputField(@schema.Unqualified(name))) else {
    return Err(UnsupportedPredicate)
  }
  let contract = @lower.expression_contract(left)
  let number = contract.shape is @contract.Number
  let boolean = contract.shape is @contract.Boolean
  let symbol = match operator {
    Equal if number || boolean => " = "
    NotEqual if number => " <> "
    Less if number => " < "
    LessEqual if number => " <= "
    Greater if number => " > "
    GreaterEqual if number => " >= "
    _ => return Err(UnsupportedPredicate)
  }
  let parameter = match @lower.expression_body(right) {
    Literal(value) => {
      let valid = match value.value {
        @admitted.Null => true
        @admitted.Number(_) => number
        @admitted.Boolean(_) => boolean
        _ => false
      }
      if !valid {
        return Err(UnsupportedPredicate)
      }
      if value.value is @admitted.Null {
        {
          id: if number {
            "DOUBLE"
          } else {
            "BOOLEAN"
          },
          decimal: None,
          value: Admitted(value.value),
        }
      } else {
        match prepare_physical_parameter(value) {
          Ok(value) => value
          Err(issue) => return Err(Parameter(issue))
        }
      }
    }
    TypedNull =>
      {
        id: if number {
          "DOUBLE"
        } else {
          "BOOLEAN"
        },
        decimal: None,
        value: Null,
      }
    _ => return Err(UnsupportedPredicate)
  }
  Ok((name, contract, symbol, parameter))
}

///|
pub fn native_query_owner(query : NativeQuery) -> @lower.BoundPrepared {
  query.owner
}

///|
pub fn native_query_sql(query : NativeQuery) -> String {
  query.sql
}

///|
pub fn native_query_parameter(query : NativeQuery) -> PhysicalParameter {
  query.parameter
}
