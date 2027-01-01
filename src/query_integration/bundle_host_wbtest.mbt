///|
test "Compute-only bundle executes a shared captured DAG through common Host dispatch" {
  let (run, _) = captured_graph_fixture()
  let generated = dispatch_test_generated(run)
  let limits = dispatch_test_limits()
  let driver = @host_driver.open_dispatch_driver(run)
  let implementation : Ref[@local_driver.LocalDispatchModule?] = Ref(None)
  let manifest : Array[
    @connector.CapabilityBundle[
      Unit,
      (Unit, Int32, @strategy.StrategyRevision, @connector.FixedComputeRequest) -> Result[
        @host_driver.DispatchWork,
        @local_driver.LocalDispatchIssue,
      ],
      Unit,
    ],
  ] = [
    {
      name: "installed-compute",
      acquisition: None,
      fixed_compute: Some(fn(registry, registration) {
        let installed = @local_driver.prepare_local_dispatch_module(
          driver,
          registry,
          registration,
          generated,
          limits.local_execution,
          limits.guards,
          limits.candidate_work,
        ).unwrap()
        implementation.val = Some(installed)
        fn(_context, task, revision, request) {
          @local_driver.prepare_local_dispatch(
            installed, task, revision, request,
          )
        }
      }),
      effect: None,
    },
  ]
  let installed = @connector.install_bundles(manifest, 1, 100).unwrap()
  manifest.clear()
  let registry = @connector.installed_bundle_registry(installed)
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let implementations = @connector.installed_compute_implementations(installed)
  @strategy.configure_strategy_search(run, {
    max_offers: 3,
    max_strategies: 1,
    max_work: 1000,
    max_revisions: 1,
  }).unwrap()
  let offers = [1, 2, 3].map(task => {
    @strategy.prepare_task_offer(
      run,
      task,
      registration,
      1,
      [{ work_slots: [0], milliseconds: Some(1L), }],
      {
        transfer_bytes: 0L,
        retained_bytes: 8000000L,
        execution_bytes: 64000000L,
      },
      100,
    ).unwrap()
  })
  assert_true(
    @strategy.revise_strategy(run, offers, registry, None) is Ok(Selected(_)),
  )
  let host = @host_driver.open_dispatch_host(
    driver,
    implementations,
    limits.capacity,
    100,
    10000,
  ).unwrap()
  let implementation = implementation.val.unwrap()
  for expected in [1, 2, 3] {
    let task = @host_driver.prepare_next_installed_task(host, ())
      .unwrap()
      .unwrap()
    assert_eq(@host_driver.prepared_task_index(task), expected)
    @local_driver.execute_local_dispatch(implementation, host, task).unwrap()
  }
  assert_true(
    @host_driver.prepare_next_installed_task(host, ()).unwrap() is None,
  )
  assert_eq(
    @execution.completed_row_count(
      @strategy.captured_task_output(run, 3, Step(1)).unwrap(),
    ),
    1,
  )
}
