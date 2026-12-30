///|
test "read limits reject the first excess without spending a refused transfer" {
  let budget = @operation.ReadBudget::new({
    max_columns: 2L,
    max_rows: 3L,
    max_cells: Some(5L),
    max_transport_bytes: Some(2560L),
    max_container_bytes: Some(2560L),
    max_native_vector_rows: Some(2048L),
  })
  assert_true(budget.observe_columns(2L) is Ok(_))
  assert_true(budget.observe_columns(3L) is Err(Columns))
  assert_true(budget.observe_rows(2049L, 2L) is Err(NativeChunkRows))
  assert_true(budget.observe_rows(2L, 2L) is Ok(_))
  assert_true(budget.observe_rows(1L, 2L) is Err(Cells))
  assert_true(budget.observe_rows(1L, 1L) is Ok(_))
  assert_true(budget.observe_rows(1L, 1L) is Err(Rows))
  assert_true(budget.check_containers(2L, 0L, 2L, 2L) is Ok(_))
  assert_true(budget.check_containers(2L, 1L, 2L, 2L) is Err(ContainerCapacity))
  assert_true(
    budget.check_containers(2L, 0L, 9223372036854775807L, 2L)
    is Err(ContainerCapacity),
  )
  let applied = Ref(0L)
  assert_true(
    budget.charge(2561L, bytes => applied.val += bytes) is Err(TransportBytes),
  )
  assert_eq(applied.val, 0L)
  assert_true(budget.charge(2560L, bytes => applied.val += bytes) is Ok(_))
  assert_eq(budget.usage(), (3L, 5L, 2560L))
}

///|
test "cancellation interrupts a pending physical operation without turning close into cancellation" {
  let session = @operation.SessionProgress::new(false)
  assert_true(session.current() is Ok(_))
  session.begin()
  session.physical_pending(true)
  assert_true(session.cancel())
  assert_true(session.current() is Err(Cancelled))
  session.physical_pending(false)
  assert_false(session.close())
  assert_false(session.cancel())
  let wait = @operation.CancellationWait::new()
  assert_true(wait.arm())
  assert_false(wait.arm())
  assert_true(wait.pending())
  wait.settle()
  assert_false(wait.pending())
  assert_false(wait.arm())
}

///|
async test "session return waits for owned handles and does not repeat a confirmed rollback" {
  let session = @operation.SessionProgress::new(false)
  session.transaction_started()
  let steps = []
  let mut statement_closed = false
  let operations : @operation.SessionReturnOperations = {
    close_statement: () => {
      steps.push("statement")
      statement_closed
    },
    rollback: () => {
      steps.push("rollback")
      true
    },
    close_connection: () => {
      steps.push("connection")
      true
    },
    close_database: () => steps.push("database"),
    observe_settlement: () => steps.push("observe"),
  }
  assert_true(session.return_owned(operations))
  assert_eq(steps, ["statement", "rollback", "observe"])
  steps.clear()
  statement_closed = true
  assert_true(session.return_owned(operations))
  assert_eq(steps, ["statement", "connection", "database", "observe"])
}

///|
test "a refused append flush does not enter the dependent operation" {
  let batch = @operation.AppendBatch::new(2L, Some(100L))
  assert_false(batch.needs_flush(50L))
  batch.staged(50L)
  assert_false(batch.needs_flush(50L))
  assert_true(batch.needs_flush(51L))
  batch.staged(50L)
  assert_true(batch.needs_flush(0L))
  let mut completed = false
  assert_true(
    @operation.flush_then(() => Err("primary failure"), () => {
      completed = true
      Ok(())
    })
    is Err("primary failure"),
  )
  assert_false(completed)
  assert_eq(batch.rows(), 2L)
  batch.flushed()
  assert_eq(batch.rows(), 0L)
  assert_false(batch.needs_flush(100L))
}

///|
test "a fetch error cannot be admitted as an empty result" {
  assert_true(
    @operation.classify_fetch(false, -1L, true, false, false) is ReadFailed,
  )
  assert_true(
    @operation.classify_fetch(false, -1L, false, false, false) is EndOfResult,
  )
  assert_true(
    @operation.classify_fetch(true, 0L, false, false, false) is EmptyChunk,
  )
  assert_true(
    @operation.classify_fetch(true, 1L, false, false, false) is ResultRows,
  )
  assert_true(
    @operation.classify_fetch(true, 1L, false, true, false) is ReadClosed,
  )
  assert_true(
    @operation.classify_fetch(true, 1L, false, false, true) is ReadCapacity,
  )
}

///|
test "receiver and configured frame bounds intersect without changing cumulative limits" {
  assert_eq(
    @operation.transport_window(
      20L,
      40L,
      Some(2L),
      Some(8L),
      Some(22L),
      4L,
      16L,
    ),
    Ok(Some((2L, 8L, Some(16L)))),
  )
  assert_eq(
    @operation.transport_window(0L, 40L, None, None, None, 0L, 0L),
    Ok(None),
  )
  assert_eq(
    @operation.transport_window(1L, 40L, None, None, None, 1L, 0L),
    Err(()),
  )
  assert_true(
    @operation.valid_frame_limits(20L, Some(1L), Some(8L), Some(1L), Some(20L)),
  )
  assert_false(
    @operation.valid_frame_limits(20L, Some(1L), Some(8L), Some(1L), Some(21L)),
  )
  assert_false(
    @operation.valid_frame_limits(20L, Some(1L), Some(8L), None, Some(8L)),
  )
}
