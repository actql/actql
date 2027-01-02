///|
test "Infer item capacity retains actual Program proofs and Contract ceilings" {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let checked = @strategy.graph_program(prepared.graph)
  let item_limit = @checked.prepare_infer_item_limit(
    checked,
    occurrence.stage,
    occurrence.step,
    1000000,
    1000000,
    100000,
    100,
  )
  assert_true(
    @checked.infer_item_limit_matches(
      item_limit,
      checked,
      occurrence.stage,
      occurrence.step,
    ),
  )
  assert_false(
    @checked.infer_item_limit_matches(
      item_limit,
      checked,
      occurrence.stage,
      occurrence.step - 1,
    ),
  )
  assert_false(
    @checked.infer_item_limit_matches(
      item_limit,
      @strategy.graph_program(client_infer_prefix_test_program().graph),
      occurrence.stage,
      occurrence.step,
    ),
  )
  // The normal Values/assert_rows prefix proves one input row. This is an
  // independent source bound, not the runtime count or the ModelTask ceiling.
  assert_eq(@checked.infer_item_limit_maximum(item_limit), 1L)
  assert_true(@checked.infer_item_limit_proof_count(item_limit) > 0)
  let mut host = false
  let mut task = false
  let mut input = false
  for index in 0..<@checked.infer_item_limit_witness_count(item_limit) {
    let witness = @checked.infer_item_limit_witness_at(item_limit, index).unwrap()
    match @capacity_law.name(@capacity.law(witness)) {
      "actql.host.infer-items" => {
        assert_eq(@capacity.value(witness), 1000L)
        host = true
      }
      "actql.contract.model-task-items" => {
        assert_eq(@capacity.value(witness), 2L)
        task = true
      }
      "actql.bound.infer-distinct-keys" => {
        assert_eq(@capacity.value(witness), 1L)
        input = true
      }
      _ => ()
    }
  }
  assert_true(host && task && input)
}

///|
test "Infer item capacity retains authored guard and rejects foreign steps" {
  let prepared = client_infer_prefix_test_program(
    host_items=2,
    item_guard="\"max_items\":1,",
  )
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let checked = @strategy.graph_program(prepared.graph)
  let limit = @checked.prepare_infer_item_limit(
    checked,
    occurrence.stage,
    occurrence.step,
    1000000,
    1000000,
    100000,
    100,
  )
  assert_eq(@checked.infer_item_limit_maximum(limit), 1L)
  let mut guard_found = false
  for index in 0..<@checked.infer_item_limit_witness_count(limit) {
    let witness = @checked.infer_item_limit_witness_at(limit, index).unwrap()
    if @capacity_law.name(@capacity.law(witness)) == "actql.guard.infer-items" {
      assert_eq(@capacity.value(witness), 1L)
      guard_found = true
    }
  }
  assert_true(guard_found)
  for step in [-1, 0, occurrence.step - 1, occurrence.step + 1] {
    let rejected = Ok(
      @checked.prepare_infer_item_limit(
        checked,
        occurrence.stage,
        step,
        1000000,
        1000000,
        100000,
        100,
      ),
    ) catch {
      issue => Err(issue)
    }
    assert_true(rejected is Err(@checked.UnitBuildFailure::ForeignOwner))
  }
  let short_work = Ok(
    @checked.prepare_infer_item_limit(
      checked,
      occurrence.stage,
      occurrence.step,
      0,
      1000000,
      100000,
      100,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(short_work is Err(@checked.UnitBuildFailure::BudgetExceeded))
}

///|
test "Infer item capacity derives each minimum without runtime count feedback" {
  let three =
    #|[{"id":"a","text":"hello"},{"id":"b","text":"hello"},{"id":"c","text":"hello"}]
  for
    (prepared, expected) in [
      (client_infer_prefix_test_program(input_rows=three), 2L),
      (client_infer_prefix_test_program(input_rows=three, host_items=1), 1L),
      (client_infer_prefix_test_program(input_rows="[]"), 0L),
    ] {
    let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
    let limit = @checked.prepare_infer_item_limit(
      @strategy.graph_program(prepared.graph),
      occurrence.stage,
      occurrence.step,
      1000000,
      1000000,
      100000,
      100,
    )
    assert_eq(@checked.infer_item_limit_maximum(limit), expected)
  }
  let supplied = @decode.admit(
    @source.parse_json("{\"limit\":1}", {
      max_input_bytes: 100,
      max_nodes: 10,
      max_depth: 10,
    }).unwrap(),
    {
      max_nodes: 10,
      max_depth: 10,
      max_string_bytes: 100,
      max_total_string_bytes: 100,
    },
  ).unwrap()
  let prepared = client_infer_prefix_test_program(
    input_rows=three,
    item_guard="\"max_items\":{\"$param\":\"limit\"},",
    parameters="\"params\":{\"limit\":{\"type\":\"number\",\"nullable\":false}},",
    supplied=Some(supplied),
  )
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let limit = @checked.prepare_infer_item_limit(
    @strategy.graph_program(prepared.graph),
    occurrence.stage,
    occurrence.step,
    1000000,
    1000000,
    100000,
    100,
  )
  assert_eq(@checked.infer_item_limit_maximum(limit), 1L)
  let mut guard_found = false
  for index in 0..<@checked.infer_item_limit_witness_count(limit) {
    let witness = @checked.infer_item_limit_witness_at(limit, index).unwrap()
    if @capacity_law.name(@capacity.law(witness)) == "actql.guard.infer-items" {
      assert_eq(@capacity.value(witness), 1L)
      guard_found = true
    }
  }
  assert_true(guard_found)
}
