///|
test "ordered receipt keeps provider completion before the first deferred projection" {
  for
    (sort, take, output, at_source) in [
      (0, 1, 1, Some(1)),
      (0, 1, 2, Some(1)),
      (0, 2, 2, Some(0)),
      (1, 2, 2, None),
    ] {
    let prefix = ordered_receipt_completed_prefix(sort, take, output)
    assert_eq(prefix.at_source, at_source)
    assert_eq(prefix.at_receipt, output)
  }
}
