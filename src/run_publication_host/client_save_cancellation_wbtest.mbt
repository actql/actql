///|
test "save cancellation observes after 32 advances even without writes" {
  let cadence = client_save_cancellation_cadence()
  for _ in 0..<31 {
    assert_false(cadence.record(0, 1))
  }
  assert_true(cadence.record(0, 1))
  cadence.observed()
  assert_false(cadence.record(0, 1))
}

///|
test "save cancellation bounds cumulative bytes within one observation interval" {
  let cadence = client_save_cancellation_cadence()
  assert_false(cadence.record(65535, 2))
  inspect(cadence.remaining_write_bytes(), content="1")
  assert_true(cadence.record(1, 0))
  inspect(cadence.remaining_write_bytes(), content="0")
  cadence.observed()
  inspect(cadence.remaining_write_bytes(), content="65536")
}

///|
test "Native result cadence uses 1024 completed rows or bounded unfinished work and retains the byte fence" {
  let cadence = client_save_cancellation_cadence(advance_limit=1024)
  assert_false(cadence.record(0, 1023))
  assert_eq(cadence.remaining_advances(), 1)
  assert_true(cadence.record(0, 1))
  cadence.observed()
  for _ in 0..<31 {
    assert_false(cadence.record(0, 0, incomplete_work=32))
  }
  assert_true(cadence.record(0, 0, incomplete_work=32))
  cadence.observed()
  assert_false(cadence.record(65535, 17))
  assert_true(cadence.record(1, 0))
}
