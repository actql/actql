///|
test "Run decode quotes outer rows separately from bounded cold identities" {
  let small = journal_run_decode_working(@host.RunJournalParse(65536)).unwrap()
  let large = journal_run_decode_working(@host.RunJournalParse(1900000)).unwrap()
  let canonical = journal_run_decode_working(
    @host.RunJournalCanonical(1900000, 3800000L, 14, 1),
  ).unwrap()
  assert_true(large.0 > small.0)
  assert_true(large.1 > small.1)
  assert_true(large.2 >= small.2)
  assert_true(canonical.1 > large.1)
  assert_true(canonical.1 > canonical.0)
  assert_true(canonical.2 >= large.2)
  let canonical_other_shape = journal_run_decode_working(
    @host.RunJournalCanonical(1900000, 3800000L, 32, 4),
  ).unwrap()
  // The cold identity refusal profile cannot shrink with outer measured nodes.
  assert_eq(canonical, canonical_other_shape)
  let submitted = journal_submitted_decode_working(
    @host.SubmittedJournalIntent(1900000, 1900000, 65536, 64),
  ).unwrap()
  // No full65536-node Submitted intent parser is charged against the large row.
  assert_true(large.1 < submitted.1)
}

///|
test "Run handoff retains output fields without the temporary whole-row String" {
  for bytes in [1024, 65536, 1900000] {
    let canonical = journal_run_decode_working(
      @host.RunJournalCanonical(bytes, 2L * bytes.to_int64(), 14, 1),
    ).unwrap()
    let retained = journal_run_decode_working(
      @host.RunJournalRetained(bytes, 2L * bytes.to_int64(), 14, 1),
    ).unwrap()
    // One whole-input UTF16 domain retires at return: two logical bytes per
    // unit. The field text, raw body and identity bounds remain retained.
    assert_eq(canonical.0 - retained.0, 2L * bytes.to_int64())
    assert_true(retained.0 > bytes.to_int64())
    assert_eq(retained.1, canonical.1)
    assert_eq(retained.2, canonical.2)
  }
}

///|
test "Run decode construction refuses impossible measured geometry" {
  for
    stage in [
      @host.RunJournalParse(0),
      @host.RunJournalParse(2147483519),
      @host.RunJournalCanonical(1024, 2049L, 12, 1),
      @host.RunJournalCanonical(1024, -1L, 12, 1),
      @host.RunJournalCanonical(1024, 1024L, 33, 1),
      @host.RunJournalCanonical(1024, 1024L, 12, 5),
      @host.RunJournalCanonical(1024, 1024L, 0, 1),
      @host.RunJournalRetained(0, 0L, 14, 1),
      @host.RunJournalRetained(1024, 2049L, 14, 1),
      @host.RunJournalDefinition(1024, 1025, 71, 11, 1),
      @host.RunJournalDefinition(1024, 676, 677, 11, 1),
      @host.RunJournalDefinition(1024, 676, 71, 4097, 1),
      @host.RunJournalDefinition(1024, 676, 71, 11, 65),
    ] {
    assert_true(journal_run_decode_working(stage) is None)
  }
  assert_true(journal_run_decode_working(@host.RunJournalParse(1)) is Some(_))
  assert_true(
    journal_run_decode_working(@host.RunJournalCanonical(1, 2L, 1, 1))
    is Some(_),
  )
}

///|
test "Native Run Definition raw backing follows the admitted inner shape" {
  let row = 15454
  let scan = journal_run_decode_working(
    @host.RunJournalCanonical(row, 30908L, 12, 1),
  ).unwrap()
  let shaped = journal_run_decode_working(
    @host.RunJournalDefinition(row, 676, 71, 11, 1),
  ).unwrap()
  let more_key_text = journal_run_decode_working(
    @host.RunJournalDefinition(row, 4096, 4096, 11, 1),
  ).unwrap()
  assert_eq(shaped.0, scan.0)
  assert_true(shaped.1 > scan.1)
  if @resources.has_managed_allocator_placement() {
    assert_true(shaped.2 > scan.2)
    assert_true(more_key_text.2 > shaped.2)
  } else {
    assert_eq((scan.2, shaped.2, more_key_text.2), (0L, 0L, 0L))
  }
}
