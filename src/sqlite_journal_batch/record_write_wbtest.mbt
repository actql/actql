///|
test "SQLite write contention classifies extended BUSY and LOCKED without issuing another step" {
  let write = ReplaceRecord(7L)
  for status in [5, 6, 261, 262, 517] {
    assert_true(sqlite_contention(status))
    assert_true(write.outcome(status, 10, 0L, true, false) is Err(MutationBusy))
    assert_true(
      write.outcome(101, status, 1L, true, false) is Err(MutationBusy),
    )
  }
  assert_false(sqlite_contention(2067))
  assert_true(
    write.outcome(2067, 10, 0L, true, false) is Err(MutationCollision),
  )
  assert_true(
    write.outcome(2067, 0, 0L, false, false) is Err(MutationSqlFailure),
  )
  assert_true(write.outcome(10, 5, 0L, true, false) is Err(MutationSqlFailure))
}

///|
test "SQLite DML keeps the original change count, finalization and lost reply rules" {
  assert_true(InsertRecord.outcome(101, 0, 1L, true, false) is Ok(0L))
  assert_true(
    InsertRecord.outcome(101, 5, 0L, true, false)
    is Err(MutationUnexpectedCount),
  )
  assert_true(
    InsertRecord.outcome(0, 0, 0L, false, true) is Err(MutationReplyLost),
  )
  assert_true(
    InsertRecord.outcome(101, 0, 1L, true, true) is Err(MutationReplyLost),
  )
  assert_true(InsertRecord.outcome(0, 5, 0L, false, true) is Err(MutationBusy))
  assert_true(
    ReplaceRecord(7L).outcome(101, 5, 0L, true, false) is Err(MutationCollision),
  )
  assert_true(ReplaceRecord(7L).outcome(101, 0, 1L, true, false) is Ok(8L))
  assert_true(
    RemoveRecord(7L).outcome(2067, 0, 0L, true, false)
    is Err(MutationSqlFailure),
  )
}
