///|
pub struct OrderedSourceSql {
  projection : @environment.OrderedSqlProjection
  validation_statement : String
  count : Int64
  offset : Int64
  max_output_rows : Int32
}

///|
let ordered_sql_probe = "__actql_order_probe"

///|
let ordered_sql_position = "__actql_order_position"

///|
let ordered_sql_full = "__actql_order_full"

///|
let ordered_sql_invalid = "__actql_order_invalid"

///|
let ordered_sql_multiplicity = "__actql_order_multiplicity"

///|
/// Map the checked output fields to the physically validated original fields.
pub fn ordered_source_output_columns(
  owner : @lower.BoundPrepared,
  output_step : Int32,
  columns : Array[String],
) -> Array[Int32]? {
  let prepared = @lower.bound_preparation(owner)
  let target = @pipeline.Step(output_step)
  guard @lower.preparation_output_target(prepared) == Some(target) &&
    @lower.preparation_schema_at(prepared, target) is Some(schema) &&
    @schema.all_fields_required(schema) &&
    @schema.field_count(schema) > 0 else {
    return None
  }
  let positions : Map[String, Int32] = Map([])
  for index, column in columns {
    positions[column] = index
  }
  let selected = []
  for index in 0..<@schema.field_count(schema) {
    guard @schema.field_at(schema, index)
      is Some({ name: @schema.Unqualified(name), .. }) &&
      positions.get(name) is Some(position) else {
      return None
    }
    selected.push(position)
  }
  Some(selected)
}

///|
pub(all) enum OrderedSourceSqlIssue {
  Ineligible(@environment.PushdownResidualReason)
  OrderPlanning(QueryPlanningIssue)
}

///|
/// One physical statement reads the selected relation once. A single
/// synthetic row carries the report when there is no admissible slice. Other
/// replies carry the report alongside the selected rows, within the same Take.
pub fn render_checked_ordered_source_sql(
  take : CheckedOrderedSourceTake,
  owner : @lower.BoundPrepared,
  projection : String,
  columns : Array[String],
  dialect : @environment.OrderedSqlDialect,
  limits : SourcePushdownLimits,
  max_output_rows : Int32,
  max_bytes : Int32,
) -> Result[OrderedSourceSql, OrderedSourceSqlIssue] {
  let order = take.order
  let prepared = @lower.bound_preparation(owner)
  guard physical_equal(
      @pipeline.sort_order_pipeline(order),
      @lower.pipeline(prepared),
    ) &&
    @lower.preparation_input_schema(prepared, 0) is Some(schema) &&
    @schema.all_fields_required(schema) &&
    @schema.field_count(schema) == columns.length() &&
    !columns.is_empty() &&
    columns.length() <= limits.bindings &&
    max_output_rows > 0 &&
    @pipeline.sort_order_strategy(order) is CandidateKey(completion) else {
    return Err(Ineligible(SemanticMismatch))
  }
  let kernel = match
    prepare_checked_pushdown_kernel(
      owner,
      @pipeline.sort_order_step(order),
      limits,
    ) {
    Ok(Some(kernel)) if @lower.kernel_is_sort(kernel) => kernel
    Ok(_) => return Err(Ineligible(SemanticMismatch))
    Err(issue) => return Err(OrderPlanning(issue))
  }
  // The checked Source field set is distinct. Match it to the selected
  // provider projection before assembling any statement or synthetic field.
  let selected : Map[String, String] = Map([])
  let invalid = []
  let quoted = []
  let projected = []
  for name in columns {
    guard !name.to_lower().has_prefix("__actql_order_") &&
      !selected.contains(name) &&
      @schema.lookup(schema, @schema.Unqualified(name)) is Some(contract) else {
      return Err(Ineligible(SemanticMismatch))
    }
    let identifier = (dialect.identifier)(name)
    guard (dialect.field_projection)(identifier, contract)
      is Ok((violation, output)) else {
      return Err(Ineligible(SemanticMismatch))
    }
    if !contract.nullable {
      invalid.push(identifier + " IS NULL")
    }
    if violation is Some(predicate) {
      invalid.push(predicate)
    }
    selected[name] = identifier
    quoted.push(identifier)
    projected.push(output)
  }
  let key = @pipeline.sort_completion_key(completion)
  let keys = []
  for i in 0..<@evidence.key_field_count(key) {
    guard @evidence.key_field_at(key, i)
      is Some({ name: @schema.Unqualified(name), .. }) &&
      selected.get(name) is Some(column) &&
      (dialect.comparable)(name) else {
      return Err(Ineligible(SemanticMismatch))
    }
    keys.push(column)
  }
  let terms = []
  for i in 0..<@lower.kernel_sort_term_count(kernel) {
    guard @lower.kernel_sort_term_at(kernel, i)
      is Some((@schema.Unqualified(name), descending, nulls_first)) &&
      selected.get(name) is Some(column) &&
      (dialect.comparable)(name) else {
      return Err(Ineligible(SemanticMismatch))
    }
    // The CASE fixes NULL ordering independently of direction and session
    // options, including dialects that restrict NULLS in analytic ordering.
    let null_rank = if nulls_first { "0 ELSE 1" } else { "1 ELSE 0" }
    terms.push("CASE WHEN " + column + " IS NULL THEN " + null_rank + " END")
    terms.push(column + (if descending { " DESC" } else { " ASC" }))
  }
  guard !keys.is_empty() && !terms.is_empty() else {
    return Err(Ineligible(SemanticMismatch))
  }
  let fields = quoted.join(", ")
  let probe = ordered_sql_probe
  let position = ordered_sql_position
  let full = ordered_sql_full
  let multiplicity = ordered_sql_multiplicity
  let bad = ordered_sql_invalid
  let nulls = columns.map(_ => "NULL").join(", ")
  let violations = invalid.join(" OR ")
  let validation = "WITH __actql_order_seed AS (SELECT " +
    fields +
    ", FALSE AS " +
    probe +
    " FROM (" +
    projection +
    ") AS __actql_order_original UNION ALL SELECT " +
    nulls +
    ", TRUE), " +
    "__actql_order_numbered AS (SELECT " +
    fields +
    ", " +
    probe +
    ", COUNT(*) OVER (PARTITION BY " +
    probe +
    ", " +
    keys.join(", ") +
    ") AS " +
    multiplicity +
    ", COUNT(CASE WHEN NOT " +
    probe +
    " THEN 1 END) OVER () AS " +
    full +
    ", CASE WHEN " +
    probe +
    " THEN 0 ELSE ROW_NUMBER() OVER (PARTITION BY " +
    probe +
    " ORDER BY " +
    terms.join(", ") +
    ") END AS " +
    position +
    " FROM __actql_order_seed), __actql_order_checked AS (SELECT " +
    fields +
    ", " +
    probe +
    ", " +
    full +
    ", " +
    position +
    ", MAX(CASE WHEN NOT " +
    probe +
    " AND " +
    multiplicity +
    " <> 1 THEN 2 ELSE 0 END) OVER () + MAX(CASE WHEN NOT " +
    probe +
    " AND (" +
    violations +
    ") THEN 1 ELSE 0 END) OVER () AS " +
    bad +
    " FROM __actql_order_numbered)"
  let offset = take.offset.to_string()
  // The COUNT witnesses the entire relation even when only a few rows
  // fit in the Host. Report overflow only for the requested slice.
  let remaining = full + " - " + offset
  let (exceeds_output, fits_output) = if take.count > max_output_rows.to_int64() {
    let maximum = max_output_rows.to_string()
    (
      " OR " + remaining + " > " + maximum,
      " AND " + remaining + " <= " + maximum,
    )
  } else {
    ("", "")
  }
  let statement = validation +
    " SELECT " +
    projected.join(", ") +
    ", " +
    [probe, full, bad, position]
    .mapi((index, name) => (dialect.witness_projection)(name, index != 0))
    .join(", ") +
    " FROM __actql_order_checked WHERE (" +
    probe +
    " AND (" +
    bad +
    " <> 0 OR " +
    full +
    " <= " +
    offset +
    exceeds_output +
    ")) OR (NOT " +
    probe +
    " AND " +
    bad +
    " = 0" +
    fits_output +
    " AND " +
    position +
    " > " +
    offset +
    " AND " +
    position +
    " - " +
    offset +
    " <= " +
    take.count.to_string() +
    ") ORDER BY " +
    position +
    " LIMIT " +
    take.count.to_string()
  guard @scalar.admit_utf8_length(statement, max_bytes) is Ok(_) else {
    return Err(Ineligible(ImplementationUnavailable))
  }
  Ok({
    projection: { original_statement: projection, statement, },
    validation_statement: validation,
    count: take.count,
    offset: take.offset,
    max_output_rows,
  })
}
