///|
/// A SQL candidate for a whole Source followed by Sort and Take. The two
/// statements must use the same authorized read view. The full scan still
/// needs normal Source admission, including key validation, and provides the
/// count before the slice. The sliced result cannot prove that count.
pub struct NativeSourceOrder {
  validation_sql : String
  result_sql : String
  count : Int64
  offset : Int64
  take_step : Int32
  source : @sourcequery.SourceAcquisition
  owner : @lower.BoundPrepared
}

///|
pub fn compile_native_source_order(
  source : @sourcequery.SourceAcquisition,
  owner : @lower.BoundPrepared,
  declaration : @environment.SourcePushdown?,
  database_schema : String,
  table : String,
  limits : NativeQueryLimits,
) -> Result[NativeSourceOrder, NativeQueryIssue] {
  let input = @sourcequery.source_acquisition_input(source)
  let pipeline = @sourcequery.source_acquisition_pipeline(source)
  guard @pipeline.schema_at(pipeline, input) is Some(schema) else {
    return Err(UnsupportedShape)
  }
  let assess = fn(
    requirement : @planning.PushdownRequirement,
  ) -> @environment.PushdownDecision {
    match requirement {
      OrderKeys(order) if @pipeline.sort_order_input(order) == input &&
        source_numeric_order(schema, order) is Some(_) => Exact
      // Choosing a source and qualifying a receipt are separate. This compiler
      // exposes the statements to test their semantics before the Host has a
      // receipt that proves the full count.
      LimitRows(..) => Residual(ImplementationUnavailable)
      _ => Residual(SemanticMismatch)
    }
  }
  guard @planning.assess_checked_source_pushdown(
      source,
      owner,
      Some({ declaration, assess, }),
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
  guard assessment.operations.get(0)
    is Some(
      {
        requirement: Some(OrderKeys(order)),
        decision: Exact,
        step: sort_step,
        ..
      },
    ) &&
    assessment.operations.get(1)
    is Some(
      {
        requirement: Some(LimitRows(count~, offset~, order=limit_order)),
        decision: Residual(ImplementationUnavailable),
        step: take_step,
        ..
      },
    ) &&
    @pipeline.order_predecessor(limit_order) == Some(@pipeline.Step(sort_step)) &&
    source_numeric_order(schema, order) is Some((operation, completion)) else {
    return Err(UnsupportedShape)
  }
  let terms = @relation.sort_term_count(operation)
  let extra = @pipeline.sort_completion_count(completion)
  if terms > limits.max_entries || extra > limits.max_entries - terms {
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
      let term = @relation.sort_term_at(operation, index).unwrap()
      if index > 0 {
        sql_text(output, ", ")
      }
      sql_source_numeric_order(output, term.field)
      sql_text(output, if term.direction is Desc { " DESC" } else { " ASC" })
      sql_text(
        output,
        if term.nulls is First {
          " NULLS FIRST"
        } else {
          " NULLS LAST"
        },
      )
    }
    for index in 0..<extra {
      sql_text(output, ", ")
      sql_source_numeric_order(
        output,
        @pipeline.sort_completion_field(completion, index).unwrap(),
      )
      sql_text(output, " ASC NULLS LAST")
    }
    sql_take(output, count, offset)
  } catch {
    TextLimit => return Err(Limit)
    BadIdentifier => return Err(InvalidIdentifier)
  }
  Ok({
    validation_sql,
    result_sql: output.builder.to_string(),
    count,
    offset,
    take_step,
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
  order : @pipeline.SortOrder,
) -> (@relation.CheckedOperation, @pipeline.SortCompletion)? {
  guard @pipeline.sort_order_strategy(order) is CandidateKey(completion) &&
    @pipeline.sort_order_consumer(order).operation is @pipeline.Unary(operation) else {
    return None
  }
  let key = @pipeline.sort_completion_key(completion)
  // Start with a single non-null numeric key whose equality is checked by the
  // Source validator. Text requires a separate collation proof.
  guard @evidence.key_field_count(key) == 1 &&
    @evidence.key_field_at(key, 0) is Some(key_field) &&
    @schema.lookup(schema, key_field.name) is Some(key_column) &&
    key_column.shape is @contract.Number &&
    !key_column.nullable else {
    return None
  }
  for index in 0..<@relation.sort_term_count(operation) {
    let term = @relation.sort_term_at(operation, index).unwrap()
    guard term.field is @schema.Unqualified(_) &&
      @schema.lookup(schema, term.field) is Some(column) &&
      column.shape is @contract.Number else {
      return None
    }
  }
  Some((operation, completion))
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
