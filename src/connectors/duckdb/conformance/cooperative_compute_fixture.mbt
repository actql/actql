///|
#export_name("strategyFixtureCooperativeJoin")
pub fn strategy_fixture_cooperative_join(
  f : StrategyFixture,
  compute : @node_source.NodeCooperativeCompute,
) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    let dispatch = fixture_costed_standard_dispatch(f, 1L)
    let run = @native_source.open_native_standard_strategy_run(
      dispatch,
      {
        max_rows: 100,
        max_cells: 1000,
        max_parameters: 10,
        max_sql_bytes: 10000,
        max_batch_rows: 100,
      },
      100000L,
      134217728L,
    ).unwrap()
    let physical = @node_source.node_cooperative_compute(compute)
    let mut completed = 0
    let mut next = true
    while next {
      match
        @native_source.execute_next_cooperative_standard_strategy_task(
          run,
          physical,
          () => true,
        ) {
        Ok(Some(_)) => completed += 1
        Ok(None) => next = false
        Err(_) => {
          @native_source.close_native_standard_strategy_run(run) |> ignore
          return "null"
        }
      }
    }
    let joined = strategy_fixture_cid(f, 3)
    let counted = strategy_fixture_cid(f, 4)
    let closed = @native_source.close_native_standard_strategy_run(run)
      is Ok(true)
    let summary : Json = {
      "completed": Json::number(completed.to_double()),
      "joined": Json::string(joined),
      "counted": Json::string(counted),
      "closed": Json::boolean(closed),
    }
    summary.stringify()
  })
}
