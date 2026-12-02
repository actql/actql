///|
test "retained Run rows require the original key revision bytes and publication mode" {
  let record = [11]
  let original = client_journal_run_row_observation(
    "request",
    b"abc",
    3L,
    DeferPublicationWire,
    record,
  )
  let retained = Some(original)
  assert_true(
    select_client_journal_run_row(retained, "another request") is None,
  )
  assert_true(
    select_client_journal_run_row(retained, "request") is Some(row) &&
    physical_equal(row.record, record) &&
    row.revision == 3L,
  )
  assert_true(
    match_client_journal_run_row(retained, false, "request", b"abc", 3L) is None,
  )
  assert_true(
    match_client_journal_run_row(retained, true, "request", b"abc", 4L) is None,
  )
  assert_true(
    match_client_journal_run_row(retained, true, "request", b"abd", 3L) is None,
  )
  assert_true(
    match_client_journal_run_row(retained, true, "another request", b"abc", 3L)
    is None,
  )
  assert_true(
    match_client_journal_run_row(retained, true, "request", b"abc", 3L)
    is Some(row) &&
    physical_equal(row, original),
  )
  assert_true(original.requires_publication_validation(ValidatePublication))
  assert_false(original.requires_publication_validation(DeferPublicationWire))
  let validated = client_journal_run_row_observation(
    "request",
    b"abc",
    3L,
    ValidatePublication,
    record,
  )
  assert_false(validated.requires_publication_validation(ValidatePublication))
}
