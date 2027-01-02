///|
#cfg(target="js")
test "selected 512MiB collection preserves retention refusal and retires original cleanup" {
  let limits = client_local_preparation_initial_limits(
    client_local_resource_policy(),
    retained_bytes=Some(536870912L),
    execution_bytes=Some(536870912L),
  ).unwrap()
  let original : Ref[LocalValuesExecutionIssue?] = Ref(None)
  collection_request_publication_case(
    100000,
    false,
    source_free_max_work=Some(30000000),
    initial_limits=Some(limits),
    actual_request_profile=true,
    diagnostic_failure=Some(original),
    competition=Some(ComputeRetention),
  )
  guard original.val
    is Some(
      Driver(
        @local_driver.ExecutionCapacityRefusal(
          @resources.RetentionLimit,
          needed,
          available,
          policy,
        ),
      ),
    ) else {
    fail("expected the original typed collection retention refusal")
  }
  assert_true(needed > available && available >= 0L && policy >= available)
}

///|
#cfg(target="js")
test "selected 512MiB collection preserves snapshot reload execution refusal and retires original cleanup" {
  let limits = client_local_preparation_initial_limits(
    client_local_resource_policy(),
    retained_bytes=Some(536870912L),
    execution_bytes=Some(536870912L),
  ).unwrap()
  fn run_snapshot(available, observed, diagnostic_failure) raise {
    collection_request_publication_case(
      100000,
      false,
      source_free_max_work=Some(30000000),
      initial_limits=Some(limits),
      actual_request_profile=true,
      diagnostic_failure~,
      competition=Some(SnapshotReloadExecution(available~, observed~)),
    )
  }
  let baseline : Array[Int64] = []
  run_snapshot(None, baseline, None)
  assert_eq(baseline.length(), 1)
  let needed_at_reload = baseline[0]
  assert_true(needed_at_reload > 0L)

  let exact : Array[Int64] = []
  run_snapshot(Some(needed_at_reload), exact, None)
  assert_eq(exact, [needed_at_reload])

  let short : Array[Int64] = []
  let original : Ref[LocalValuesExecutionIssue?] = Ref(None)
  run_snapshot(Some(needed_at_reload - 1L), short, Some(original))
  assert_true(short.is_empty())
  guard original.val
    is Some(
      Driver(
        @local_driver.ExecutionCapacityRefusal(
          @resources.ExecutionLimit,
          needed,
          available,
          policy,
        ),
      ),
    ) else {
    fail("expected the original typed snapshot reload execution refusal")
  }
  assert_eq(policy, limits.execution_bytes)
  assert_eq(needed, needed_at_reload)
  assert_eq(available, needed_at_reload - 1L)
}
