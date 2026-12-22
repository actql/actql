///|
test "Source terminal retention requires the running task's Compute failure" {
  let compute : @connector.FixedComputeIssue = Execution(InputSet)
  let issue : NativeClientSourceWorkIssue = LocalExecution(
    Driver(Configuration(compute)),
  )
  let recorded : (Int32, @strategy.RunIssue) = (1, Compute(compute))
  assert_true(original_source_compute_failed(issue, Some(recorded)))
  assert_false(original_source_compute_failed(issue, None))
  assert_false(original_source_compute_failed(issue, Some((1, Stopped))))
  assert_false(
    original_source_compute_failed(
      LocalExecution(Driver(Execution(Stopped))),
      Some(recorded),
    ),
  )
  assert_false(
    original_source_compute_failed(
      OriginalOperation(AuthorizationDenied),
      Some(recorded),
    ),
  )
}
