///|
test "ordered receipt keeps provider completion before the first deferred projection" {
  for
    (sort, take, output, at_source) in [
      (0, 1, 1, Some(1)),
      (0, 1, 2, Some(1)),
      (0, 2, 2, Some(0)),
      (1, 2, 2, None),
    ] {
    let prefix = ordered_receipt_completed_prefix(sort, take, output).unwrap()
    assert_eq(prefix.at_source, at_source)
    assert_eq(prefix.at_receipt, output)
  }
}

///|
test "source completion refuses empty and reversed operation boundaries" {
  assert_true(checked_completed_prefix(None, None) is None)
  assert_true(checked_completed_prefix(Some(2), Some(1)) is None)
  assert_true(checked_completed_prefix(Some(-1), Some(0)) is None)
  assert_true(checked_completed_prefix(None, Some(-1)) is None)
  let provider_only = checked_completed_prefix(Some(0), None).unwrap()
  assert_eq(provider_only.at_source, Some(0))
  assert_eq(provider_only.at_receipt, 0)
}
