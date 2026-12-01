///|
test "original epoch operation selects only current custody and latches the first failure" {
  let outside : ClientJournalEpochOperation[String] = EpochOutside
  let current : ClientJournalEpochOperation[String] = EpochCurrent
  let observed = Some((b"original", 7.0, 3L))
  assert_true(outside.latch_failure("outside") is EpochOutside)
  assert_eq(client_journal_epoch_opening_observation(true, observed), observed)
  assert_true(client_journal_epoch_opening_observation(false, observed) is None)
  assert_eq(current.retained_watermark(observed, 7.0), observed)
  assert_true(current.retained_watermark(observed, 8.0) is None)
  assert_true(outside.retained_watermark(observed, 7.0) is None)
  let cache : Map[String, (Bytes, Bool)] = Map([])
  outside.remember_authentication(cache, "wire", b"original", true)
  assert_eq(cache.length(), 0)
  current.remember_authentication(cache, "wire", b"original", false)
  assert_true(
    current.retained_authentication(cache, "wire", b"original")
    is Some((_, false)),
  )
  assert_true(
    current.retained_authentication(cache, "wire", b"foreign!") is None,
  )
  assert_true(
    current.retained_authentication(cache, "foreign wire", b"original") is None,
  )
  let failed = current.latch_failure("first").latch_failure("later")
  assert_true(failed is EpochFailed("first"))
  assert_true(failed.is_entered())
  assert_false(failed.may_reuse())
  assert_true(failed.retained_watermark(observed, 7.0) is None)
  assert_true(
    failed.retained_authentication(cache, "wire", b"original") is None,
  )
  failed.remember_authentication(cache, "next", b"original", true)
  assert_eq(cache.length(), 1)
}
