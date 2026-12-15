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
    compete_for_retention=true,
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
  let original : Ref[LocalValuesExecutionIssue?] = Ref(None)
  collection_request_publication_case(
    100000,
    false,
    source_free_max_work=Some(30000000),
    initial_limits=Some(limits),
    actual_request_profile=true,
    diagnostic_failure=Some(original),
  )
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
  assert_true(needed > available && available >= 0L && policy >= available)
}
