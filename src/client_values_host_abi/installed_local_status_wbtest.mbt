///|
test "only confirmed Model completion reselects status under the original authorization" {
  let mut reads = 0
  let read = () => {
    reads += 1
    Ok(6)
  }
  let first : Result[Int32, String] = Ok(5)
  assert_eq(status_after_model_completion(first, Ok(false), read), first)
  for issue in ["commit unknown", "cleanup pending", "access denied"] {
    assert_eq(
      status_after_model_completion(first, Err(issue), read),
      Err(issue),
    )
  }
  assert_eq(reads, 0)
  assert_eq(status_after_model_completion(first, Ok(true), read), Ok(6))
  assert_eq(reads, 1)
  assert_eq(
    status_after_model_completion(first, Ok(true), () => {
      reads += 1
      Err("revoked")
    }),
    Err("revoked"),
  )
  assert_eq(reads, 2)
}
