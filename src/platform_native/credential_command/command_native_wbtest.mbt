///|
async test "credential child captures only bounded stdout and passes arguments literally" {
  let result = run("printf", ["%s", "one two; three"][:], Map([]), 14, 2000)
  assert_true(result is Ok(b"one two; three"))
  let oversized = run("printf", ["%s", "one two; three"][:], Map([]), 13, 2000)
  assert_true(oversized is Err(OutputLimit))
  let failed = run("/bin/false", [], Map([]), 64, 2000)
  assert_true(failed is Err(Unavailable))
}

///|
async test "credential child is returned when its bounded wait expires" {
  let result = run("/bin/sleep", ["5"][:], Map([]), 64, 50)
  assert_true(result is Err(DeadlineExpired))
}
