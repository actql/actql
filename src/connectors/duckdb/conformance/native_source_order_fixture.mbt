///|
#export_name("nativeSourceOrderSql")
pub fn native_source_order_sql(
  environment_json : String,
  environment_cid : String,
  program_json : String,
) -> FixedArray[String] {
  let fixture = native_source_order_fixture(
    environment_json, environment_cid, program_json,
  ) catch {
    issue => abort("ordered Source fixture: " + issue.to_string())
  }
  match fixture {
    Some(value) => [value.query.validation_sql, value.query.result_sql]
    None => []
  }
}

///|
struct OrderedSourceFixture {
  program : @context.ProgramSourceIdentity
  source : @acquisition.SourceAcquisition
  owner : @lower.BoundPrepared
  query : @duckdb.NativeSourceOrder
}

///|
fn native_source_order_fixture(
  environment_json : String,
  environment_cid : String,
  program_json : String,
) -> OrderedSourceFixture? raise {
  let checked = issued_fixture_checked(
    environment_json,
    environment_cid,
    source_override=Some(program_json),
  )
  let identity = @program_check.source_identity(checked)
  let requests = @context.program_identity_stage_requests(identity, 0).unwrap()
  let source = @acquisition.derive_source_acquisition(requests, 0, 10000).unwrap()
  let pipeline = @acquisition.source_acquisition_pipeline(source)
  let owner = @lower.bind_parameters(
    @lower.prepare(pipeline, {
      max_nodes: 100,
      max_references: 100,
      max_work: 10000,
      max_identifier_bytes: 1000,
    }).unwrap(),
    Some(
      @acquisition.request_parameter_values(
        @acquisition.pipeline_requests_parameters(requests),
      ),
    ),
    max_parameters=100,
    max_name_bytes=1000,
  ).unwrap()
  let declaration = @context.program_identity_source_pushdown(
    identity,
    @acquisition.selected_contract(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(source)),
    ),
  )
  let limits : @duckdb.NativeQueryLimits = {
    max_entries: 100,
    max_sql_bytes: 10000,
    expressions: {
      max_nodes: 100,
      max_work: 10000,
      max_depth: 100,
      max_literal_nodes: 100,
      max_literal_text_bytes: 1000,
    },
  }
  let assessment = @planning.assess_checked_source_pushdown(
    WholeInputRoute(source),
    owner,
    Some({
      declaration,
      assess: requirement => {
        match requirement {
          OrderKeys(_) => Exact
          LimitRows(count~, ..) if count > 0L => Exact
          _ => Residual(SemanticMismatch)
        }
      },
    }),
    {
      work: limits.expressions.max_work,
      bindings: limits.max_entries,
      name_bytes: limits.max_sql_bytes,
      expression: limits.expressions,
    },
  ).unwrap()
  guard @planning.checked_ordered_source_take(assessment) is Some(take) else {
    return None
  }
  match
    @duckdb.prepare_checked_native_source_order(
      source,
      owner,
      take,
      @planning.checked_source_pushdown_steps(assessment)[:],
      limits,
    ).bind(order => order.render("main", "records")) {
    Ok(query) => Some({ program: identity, source, owner, query, })
    Err(@duckdb.UnsupportedShape) => None
    Err(_) => fail("ordered Source SQL fixture failed")
  }
}

///|
#export_name("nativeSourceOrderPrepare")
pub fn native_source_order_prepare(
  environment_json : String,
  environment_cid : String,
  program_json : String,
) -> OrderedSourceFixture {
  native_source_order_fixture(environment_json, environment_cid, program_json).unwrap() catch {
    issue => abort("ordered Source preparation fixture: " + issue.to_string())
  }
}

///|
#export_name("nativeSourceOrderStatements")
pub fn native_source_order_statements(
  fixture : OrderedSourceFixture,
) -> FixedArray[String] {
  let plan = @duckdb.prepare_ordered_validation(
    fixture.query,
    100,
    10000,
    10000,
    10000,
  ).unwrap()
  [
    fixture.query.validation_sql,
    fixture.query.result_sql,
    plan.fields_sql,
    plan.counts_sql,
  ]
}

///|
#export_name("nativeSourceOrderReceive")
pub fn native_source_order_receive(
  fixture : OrderedSourceFixture,
  registry_json : String,
  values_json : String,
  fragment_json : String,
  full_rows : FixedArray[String],
  slice_rows : FixedArray[String],
) -> Int32 {
  native_source_order_receive_checked(
    fixture, registry_json, values_json, fragment_json, full_rows, slice_rows,
  ) catch {
    issue => abort("ordered Source receipt fixture: " + issue.to_string())
  }
}

///|
fn native_source_order_receive_checked(
  fixture : OrderedSourceFixture,
  registry_json : String,
  values_json : String,
  fragment_json : String,
  full_rows : FixedArray[String],
  slice_rows : FixedArray[String],
) -> Int32 raise {
  let live = Ref(true)
  let input_index = match
    @acquisition.source_acquisition_input(fixture.source) {
    @pipeline.Input(index) => index
    _ => fail("expected direct Source input")
  }
  let values : @execution.ValueLimits = {
    max_nodes: 1000,
    max_text_bytes: 10000,
    max_depth: 20,
    max_work: 10000,
  }
  let rows = @execution.capture_input(
    fixture.owner,
    input_index,
    Array::makei(full_rows.length(), index => cursor(full_rows[index])),
    max_rows=100,
    values,
  ).unwrap()
  let input = @execution.prepare_supplied_relation_read(
    fixture.owner,
    input_index,
    rows,
    () => live.val,
  ).unwrap()
  let key = @execution.start_supplied_key_validation(
      @bounded.control(),
      input,
      10000,
      1000,
      1000,
    )
    .unwrap()
    .unwrap()
  let key_valid = for cursor = @execution.advance_supplied_key_validation(
                          key, 64,
                        ).unwrap() {
    match cursor {
      @bounded.ContinueWith(_, ..) =>
        continue @execution.advance_supplied_key_validation(key, 64).unwrap()
      @bounded.Completed(_, ..) => break true
      _ => break false
    }
  }
  while !@execution.cleanup_supplied_key_validation(key).unwrap() {

  }
  if !key_valid {
    return -1
  }
  let target = @pipeline.Step(fixture.query.take_step)
  let output = @execution.prepare_admitted_output(
    fixture.owner,
    target,
    100,
    values,
  ).unwrap()
  let wire : @execution.RetainedRowDecodeLimits = {
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 20,
    max_text_bytes: 10000,
  }
  for row in slice_rows {
    @execution.append_admitted_output_wire(output, row, wire).unwrap()
  }
  let completed = @execution.finish_admitted_output(output).unwrap()
  let generated = fixture_generated(
    fixture.owner,
    registry_json,
    values_json,
    fragment_json,
    false,
  )
  let capture = match
    @duckdb_query.capture_duckdb_ordered_source(
      fixture.source,
      fixture.program,
      @execution.generated_completion_preparation(generated),
      fixture.query,
      input,
      completed,
      {
        max_columns: 100,
        max_order_work: 10000,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 20,
      },
      10000,
      100,
      10000,
      () => live.val,
      registration=Some("fixture-duckdb"),
    ) {
    Ok(value) => value
    Err(_) => return -1
  }
  let decisions = @query.captured_ordered_source_pushdown(capture).unwrap()
  assert_true(decisions.registration == "fixture-duckdb")
  assert_true(decisions.steps.length() == 2)
  assert_true(decisions.steps[0] is { operation: OrderBy, decision: Exact, .. })
  assert_true(decisions.steps[1] is { operation: Limit, decision: Exact, .. })
  assert_true(decisions.steps[1].step == fixture.query.take_step)
  let result = @query.bind_captured_ordered_source_task(capture, input).unwrap()
  let count = @execution.completed_row_count(result)
  let validation = @duckdb.prepare_ordered_validation(
    fixture.query,
    100,
    10000,
    10000,
    10000,
  ).unwrap()
  let reader = fn() { live.val }
  let (ordered, identity) = @duckdb_query.capture_validated_duckdb_query(
    validation,
    fixture.program,
    @execution.generated_completion_preparation(generated),
    completed,
    full_rows.length(),
    {
      max_columns: 100,
      max_order_work: 10000,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 20,
    },
    10000,
    "fixture-duckdb",
    reader,
  ).unwrap()
  let receipt = fn(current, offset) {
    @query.ordered_query_receipt_matches(
      ordered,
      identity,
      full_rows.length().to_int64(),
      fixture.query.count,
      offset,
      current,
    )
  }
  assert_true(receipt(reader, fixture.query.offset))
  assert_false(receipt(fn() { live.val }, fixture.query.offset))
  assert_false(receipt(reader, fixture.query.offset + 1L))
  assert_true(@query.captured_source_original_input_read(ordered) is None)
  assert_false(
    @query.captured_source_matches_input_acquisition(ordered, fixture.source),
  )
  assert_true(
    @query.captured_source_matches_selected_acquisition(ordered, fixture.source),
  )
  assert_true(@query.bind_captured_ordered_source_task(ordered, input) is None)
  assert_true(
    @query.bind_captured_ordered_query_task(ordered, input_index + 1) is None,
  )
  let take = @query.bind_captured_ordered_query_task(ordered, input_index).unwrap()
  assert_eq(@execution.completed_row_count(take), count)
  assert_eq(
    @execution.row_wire_cid(identity),
    @execution.row_wire_cid(
      @execution.identify_completed_rows(result, {
        max_columns: 100,
        max_order_work: 10000,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 20,
      }).unwrap(),
    ),
  )
  live.val = false
  assert_false(receipt(reader, fixture.query.offset))
  assert_true(
    @query.bind_captured_ordered_query_task(ordered, input_index) is None,
  )
  assert_false(@execution.completed_output_available(take))
  assert_true(@query.captured_ordered_source_pushdown(capture) is None)
  assert_true(@query.bind_captured_ordered_source_task(capture, input) is None)
  count
}
