///|
test "only confirmed Model completion reselects status under the original authorization" {
  let mut reads = 0
  let read = () => {
    reads += 1
    Ok(6)
  }
  let first : Result[Int32, InstalledLocalRuntimeIssue] = Ok(5)
  assert_true(
    @installed_host.reobserve_after_model_completion(first, Ok(false), read)
    is Ok(5),
  )
  for
    issue in [
      Adoption(CustodyLost),
      Adoption(Journal(AuthorizationDenied)),
      Adoption(TransactionUnknown),
      Adoption(OriginalResourceScopePending),
    ] {
    assert_true(
      @installed_host.reobserve_after_model_completion(first, Err(issue), read)
      is Err(actual) &&
      physical_equal(actual, issue),
    )
  }
  assert_eq(reads, 0)
  assert_true(
    @installed_host.reobserve_after_model_completion(first, Ok(true), read)
    is Ok(6),
  )
  assert_eq(reads, 1)
  assert_true(
    @installed_host.reobserve_after_model_completion(first, Ok(true), () => {
      reads += 1
      Err(Adoption(Journal(AuthorizationDenied)))
    })
    is Err(Adoption(Journal(AuthorizationDenied))),
  )
  assert_eq(reads, 2)
}
