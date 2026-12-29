///|
test "row memory refusal keeps both byte axes distinct from transfer and state" {
  for dimension in [@resources.RetentionLimit, @resources.ExecutionLimit] {
    assert_true(RowHostIssue::Physical(dimension).is_memory_limit())
    let refusal : @resources.PublicationByteRefusal = {
      dimension,
      requested: 101L,
      available: 100L,
      limit: 120L,
    }
    let issue = RowHostIssue::PhysicalCapacity(refusal)
    assert_true(issue.is_memory_limit())
    guard issue is PhysicalCapacity(observed) else { fail("lost balance") }
    assert_eq(observed, refusal)
  }
  assert_false(RowHostIssue::Physical(TransferLimit).is_memory_limit())
  assert_false(RowHostIssue::Physical(InvalidCharge).is_memory_limit())
  assert_false(RowHostIssue::InvalidState.is_memory_limit())
}
