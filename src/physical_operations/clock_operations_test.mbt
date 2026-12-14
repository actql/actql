///|
test "the first completion owns a wait after timer and cancellation race" {
  let wait = @physical_operations.WaitCompletion::new()
  assert_false(wait.finished())
  assert_true(wait.finish())
  assert_false(wait.finish())
  assert_true(wait.finished())
}

///|
test "interrupted sleep uses the remaining duration until its owner stops" {
  let submitted = []
  let outcome = @physical_operations.wait_with_remaining(
    { seconds: 1L, nanoseconds: 0, },
    duration => {
      submitted.push(duration.seconds)
      {
        remaining: Some({ seconds: 0L, nanoseconds: 1, }),
        error: Some("EINTR"),
      }
    },
    error => error == "EINTR",
    () => submitted.length() == 2,
  )
  assert_eq(submitted, [1L, 0L])
  assert_true(outcome.error is Some("EINTR"))
}

///|
test "partial signal registration keeps both original actions until restoration" {
  let watch = @physical_operations.SignalPair::new()
  let calls = []
  let install = () => {
    watch.install(
      term => {
        calls.push(if term { "save TERM" } else { "save INT" })
        true
      },
      () => calls.push("reset"),
      term => {
        calls.push(if term { "install TERM" } else { "install INT" })
        !term
      },
    )
  }
  assert_false(install())
  assert_false(install())
  assert_false(
    watch.restore(term => {
      calls.push(if term { "restore TERM" } else { "restore INT" })
      term
    }),
  )
  assert_false(install())
  assert_true(
    watch.restore(term => {
      calls.push(if term { "restore TERM" } else { "restore INT" })
      true
    }),
  )
  assert_eq(calls, [
    "save INT", "save TERM", "reset", "install INT", "install TERM", "restore INT",
    "restore TERM", "restore INT", "restore TERM",
  ])
}
