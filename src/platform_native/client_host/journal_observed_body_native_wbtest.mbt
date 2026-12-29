///|
test "observed submitted codec keeps finite full overlap and exact Native constructor geometry" {
  let bytes = 1900000
  let parse = journal_submitted_decode_working(
    @host.SubmittedJournalParse(bytes),
  ).unwrap()
  let canonical = journal_submitted_decode_working(
    @host.SubmittedJournalCanonical(bytes, 1500000L, 8, 2),
  ).unwrap()
  let intent = journal_submitted_decode_working(
    @host.SubmittedJournalIntent(bytes, 1500000, 8, 2),
  ).unwrap()
  let full_intent = journal_submitted_decode_working(
    @host.SubmittedJournalIntent(bytes, bytes, 65536, 64),
  ).unwrap()
  let structured = journal_submitted_decode_working(
    @host.SubmittedJournalIntent(bytes, 1289220, 200029, 9),
  ).unwrap()
  assert_true(parse.0 > bytes.to_int64())
  assert_true(parse.0 < 2L * bytes.to_int64())
  assert_true(canonical.0 > 4L * 1048576L)
  assert_true(canonical.0 < 7L * 1048576L)
  assert_true(full_intent.1 > canonical.1)
  assert_true(full_intent.1 < 96L * 1048576L)
  assert_true(intent.1 < full_intent.1)
  assert_true(structured.1 > full_intent.1)
  assert_true(structured.2 >= full_intent.2)
  assert_true(parse.1 < full_intent.1)
  assert_true(parse.1 < 96L * 1048576L)
  assert_true(canonical.1 > canonical.0)
  assert_true(parse.2 >= canonical.2)
  assert_true(intent.2 >= parse.2)
  assert_true(
    journal_submitted_decode_working(@host.SubmittedJournalParse(0)) is None,
  )
  assert_true(
    journal_submitted_decode_working(
      @host.SubmittedJournalCanonical(bytes, 1500000L, bytes + 1, 2),
    )
    is None,
  )
  assert_true(
    journal_submitted_decode_working(
      @host.SubmittedJournalCanonical(bytes, 1500000L, 8, 65),
    )
    is None,
  )
}
