///|
fn relation_chain_budget_observation(
  sequence : @execution.GeneratedSequence,
  read : @execution.ProducerRead,
  max_work : Int32,
) -> (Bool, Int32, Int64) raise {
  let limits = { ..chain_lifetime_limits(), max_work, }
  let measurement = chain_lifetime_measurement()
  let children = prepare_relation_children(sequence, limits, measurement, [])
    .unwrap()
    .unwrap()
  let successor = children[1]
  let original = successor.provider
  guard original.start_extension is Some(Numeric(start)) else {
    fail("expected the registered numeric successor")
  }
  let successor_limits = []
  children[1] = {
    ..successor,
    provider: {
      ..original,
      start_extension: Some(
        Numeric(fn(selected, inputs, rows, bytes, execution, numeric) {
          successor_limits.push(execution.max_work)
          start(selected, inputs, rows, bytes, execution, numeric)
        }),
      ),
    },
  }
  let (active, state) = selected_relation_chain_execution_state(
    sequence,
    [managed_provider_relation_input(read)],
    limits,
    measurement,
    10000,
    None,
    children,
  ).unwrap()
  let mut work = 0L
  for _ in 0..<10000 {
    match advance_managed_provider(active, 7).unwrap() {
      Continue(work=delta, ..) => work += delta
      Complete(output, work=delta, ..) => {
        work += delta
        assert_eq(@execution.completed_row_count(output), 3)
        assert_eq(managed_provider_cumulative_work(active), Ok(work))
        assert_true(cleanup_managed_provider(active).unwrap())
        // Handoff work reduces the chain's poll budget, while the selected
        // successor starts with the original per-operation constructor limit.
        assert_eq(successor_limits, [max_work])
        return (true, state.position, work)
      }
      Failed(_, work=delta, ..) => {
        work += delta
        assert_true(managed_provider_stopped(active))
        assert_true(state.completed[state.position] is None)
        assert_true(state.completed[2] is None)
        assert_eq(managed_provider_cumulative_work(active), Ok(work))
        assert_true(cleanup_managed_provider(active).unwrap())
        return (false, state.position, work)
      }
      _ => fail("expected a bounded Relation operation poll")
    }
  }
  fail("expected a terminal Relation operation poll")
}

///|
test "chain evidence one-short work stops at the expensive operation" {
  let body =
    #|[{"from":"source","filter":"true","as":"filtered"},{"from":"filtered","derive":{"wide":"id + id + id + id + id + id + id + id + id + id"},"as":"derived"},{"from":"derived","select":["id"]}]
  let (sequence, read, _) = chain_lifetime_fixture(body)
  let mut short = 0
  let mut exact = 10000
  let (complete, final_operation, reference_work) = relation_chain_budget_observation(
    sequence, read, exact,
  )
  assert_true(complete)
  assert_eq(final_operation, 2)
  while exact - short > 1 {
    let middle = short + (exact - short) / 2
    if relation_chain_budget_observation(sequence, read, middle).0 {
      exact = middle
    } else {
      short = middle
    }
  }
  assert_eq(
    relation_chain_budget_observation(sequence, read, exact),
    (true, 2, reference_work),
  )
  let (short_complete, failed_operation, _) = relation_chain_budget_observation(
    sequence,
    read,
    exact - 1,
  )
  assert_false(short_complete)
  assert_eq(failed_operation, 1)
  assert_true(@execution.producer_read_available(read))
}
