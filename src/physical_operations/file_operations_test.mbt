///|
test "a failed file write never retries the rest of the buffer" {
  let writes : Array[(Int32, Bytes, Int32, Int32)] = []
  let payload = b"!abc?"
  let result = @physical_operations.write_all(5, payload[1:4], (
    file,
    bytes,
    offset,
    length,
  ) => {
    writes.push((file, bytes, offset, length))
    if offset == 1 {
      Ok(1)
    } else {
      Err(9)
    }
  })
  assert_eq(writes, [(5, payload, 1, 3), (5, payload, 2, 2)])
  assert_true(result is Err(System(9)))
}
