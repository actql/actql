///|
fn relation_chain_budget_observation(
  sequence : @execution.GeneratedSequence,
  read : @execution.ProducerRead,
  max_work : Int32,
) -> (Bool, Int32, Int64) raise {
  let (active, state) = bounded_relation_chain_execution_state(
    sequence,
    [managed_provider_relation_input(read)],
    { ..chain_lifetime_limits(), max_work, },
    chain_lifetime_measurement(),
    10000,
    None,
    [],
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
