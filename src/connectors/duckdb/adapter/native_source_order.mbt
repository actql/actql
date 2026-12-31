///|
/// A SQL candidate for a whole Source followed by Sort and Take. The two
/// statements must use the same authorized read view. The full scan still
/// needs normal Source admission, including key validation, and provides the
/// count before the slice. The sliced result cannot prove that count.
pub struct NativeSourceOrder {
  priv database_schema : String
  priv table : String
  validation_sql : String
  result_sql : String
  count : Int64
  offset : Int64
  take_step : Int32
  output_step : Int32
  output_columns : ArrayView[Int32]
  pushdown_steps : ArrayView[@environment.SourcePushdownStepDecision]
  source : @sourcequery.SourceAcquisition
  owner : @lower.BoundPrepared
}

///|
/// The same checked assessment can bind the Source decision and render its
/// request. An assessment has no physical connection or completed receipt.
pub struct PreparedNativeSourceOrder {
  assessment : @planning.CheckedSourcePushdown
  take : @planning.CheckedOrderedSourceTake
  priv source : @sourcequery.SourceAcquisition
  priv owner : @lower.BoundPrepared
  priv schema : @schema.Schema
  priv kernel : @lower.PreparedKernel
  priv output_columns : ArrayView[Int32]
  priv limits : NativeQueryLimits
}

///|
pub fn prepare_native_source_order(
  source : @sourcequery.SourceAcquisition,
  owner : @lower.BoundPrepared,
  declaration : @environment.SourcePushdown?,
  limits : NativeQueryLimits,
) -> Result[PreparedNativeSourceOrder, NativeQueryIssue] {
  let input = @sourcequery.source_acquisition_input(source)
  guard input is @pipeline.Input(index) &&
    @lower.preparation_input_schema(@lower.bound_preparation(owner), index)
    is Some(schema) else {
    return Err(UnsupportedShape)
  }
  let pushdown_limits : @planning.SourcePushdownLimits = {
    work: limits.expressions.max_work,
    bindings: limits.max_entries,
    name_bytes: limits.max_sql_bytes,
    expression: limits.expressions,
  }
  let ordered_kernel = Ref(Ok(None))
  let assess = fn(
    requirement : @planning.PushdownRequirement,
  ) -> @environment.PushdownDecision {
    match requirement {
      OrderKeys(order) => {
        let selected = source_numeric_order(
          schema, owner, order, pushdown_limits,
        )
        ordered_kernel.val = selected
        match selected {
          Ok(Some(_)) => Exact
          _ => Residual(SemanticMismatch)
        }
      }
      // The paired whole-input scan makes independent match counting
      // available. The shared receipt still requires its actual validation.
      LimitRows(count~, ..) if count > 0L => Exact
      _ => Residual(SemanticMismatch)
    }
  }
  let assessment = match
    @planning.assess_checked_source_pushdown(
      WholeInputRoute(source),
      owner,
      Some({ declaration, assess, }),
      pushdown_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Planning(issue))
  }
  let kernel = match ordered_kernel.val {
    Ok(Some(value)) => value
    Ok(None) => return Err(UnsupportedShape)
    Err(issue) => return Err(Planning(issue))
  }
  guard @planning.checked_ordered_source_take(assessment) is Some(take) else {
    return Err(UnsupportedShape)
  }
  let columns = Array::makei(@schema.field_count(schema), index => {
    @schema.reference_name(@schema.field_at(schema, index).unwrap().name)
  })
  guard @planning.ordered_source_output_columns(
      owner,
      take.output_step,
      columns,
    )
    is Some(output_columns) else {
    return Err(UnsupportedShape)
  }
  Ok({
    assessment,
    take,
    source,
    owner,
    schema,
    kernel,
    output_columns: output_columns[:],
    limits,
  })
}

///|
pub fn PreparedNativeSourceOrder::render(
  self : Self,
  database_schema : String,
  table : String,
) -> Result[NativeSourceOrder, NativeQueryIssue] {
  let {
    assessment,
    take,
    source,
    owner,
    schema,
    kernel,
    output_columns,
    limits,
  } = self
  let { count, offset, take_step, output_step, .. } = take
  let terms = @lower.kernel_sort_term_count(kernel)
  if terms > limits.max_entries {
    return Err(Limit)
  }
  let validation_sql = match
    compile_scan_sql(
      schema,
      database_schema,
      table,
      limits.max_entries,
      limits.max_sql_bytes,
    ) {
    Ok(sql) => sql
    Err(issue) => return Err(issue)
  }
  let output = { builder: StringBuilder(), remaining: limits.max_sql_bytes, }
  try {
    sql_text(output, validation_sql)
    sql_text(output, " ORDER BY ")
    for index in 0..<terms {
      let (field, descending, nulls_first) = @lower.kernel_sort_term_at(
        kernel, index,
      ).unwrap()
      if index > 0 {
        sql_text(output, ", ")
      }
      sql_source_numeric_order(output, field)
      sql_text(output, if descending { " DESC" } else { " ASC" })
      sql_text(output, if nulls_first { " NULLS FIRST" } else { " NULLS LAST" })
    }
    sql_take(output, count, offset)
  } catch {
    TextLimit => return Err(Limit)
    BadIdentifier => return Err(InvalidIdentifier)
  }
  Ok({
    database_schema,
    table,
    validation_sql,
    result_sql: output.builder.to_string(),
    count,
    offset,
    take_step,
    output_step,
    output_columns,
    pushdown_steps: @planning.checked_source_pushdown_steps(assessment)[:],
    source,
    owner,
  })
}

///|
pub fn native_source_order_matches(
  query : NativeSourceOrder,
  source : @sourcequery.SourceAcquisition,
  owner : @lower.BoundPrepared,
) -> Bool {
  physical_equal(query.source, source) && physical_equal(query.owner, owner)
}

///|
fn source_numeric_order(
  schema : @schema.Schema,
  owner : @lower.BoundPrepared,
  order : @pipeline.SortOrder,
  limits : @planning.SourcePushdownLimits,
) -> Result[@lower.PreparedKernel?, @planning.QueryPlanningIssue] {
  guard @pipeline.sort_order_strategy(order) is CandidateKey(completion) else {
    return Ok(None)
  }
  let key = @pipeline.sort_completion_key(completion)
  // Start with a single non-null numeric key whose equality is checked by the
  // Source validator. Text requires a separate collation proof.
  guard @evidence.key_field_count(key) == 1 &&
    @evidence.key_field_at(key, 0) is Some(key_field) &&
    @schema.lookup(schema, key_field.name) is Some(key_column) &&
    key_column.shape is @contract.Number &&
    !key_column.nullable else {
    return Ok(None)
  }
  let kernel = match
    @planning.prepare_checked_pushdown_kernel(
      owner,
      @pipeline.sort_order_step(order),
      limits,
    ) {
    Ok(Some(kernel)) if @lower.kernel_is_sort(kernel) => kernel
    Ok(_) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  for index in 0..<@lower.kernel_sort_term_count(kernel) {
    guard @lower.kernel_sort_term_at(kernel, index) is Some((field, _, _)) &&
      field is @schema.Unqualified(_) &&
      @schema.lookup(schema, field) is Some(column) &&
      column.shape is @contract.Number else {
      return Ok(None)
    }
  }
  Ok(Some(kernel))
}

///|
fn sql_source_numeric_order(
  output : SqlText,
  field : @schema.FieldName,
) -> Unit raise SqlFailure {
  guard field is @schema.Unqualified(name) else { raise BadIdentifier }
  sql_text(output, "CAST(")
  sql_identifier(output, name)
  sql_text(output, " AS DOUBLE)")
}

///|
fn sql_take(
  output : SqlText,
  count : Int64,
  offset : Int64,
) -> Unit raise SqlFailure {
  sql_text(output, " LIMIT ")
  sql_text(output, count.to_string())
  sql_text(output, " OFFSET ")
  sql_text(output, offset.to_string())
}
