///|
test "file writes report the confirmed prefix and retry only interruption at the same position" {
  let writes : Array[(Int32, Int32)] = []
  let result = @physical_operations.write_all_with_progress(
    5,
    b"!abcd?"[1:5],
    (_, _, offset, length) => {
      writes.push((offset, length))
      match writes.length() {
        1 => Err("EINTR")
        2 => Ok(2)
        3 => Err("EINTR")
        _ => Err("EIO")
      }
    },
    interrupted=Some(error => error == "EINTR"),
  )
  assert_eq(writes, [(1, 4), (1, 4), (3, 2), (3, 2)])
  assert_true(result is Err((2, System("EIO"))))
}

///|
test "zero progress ends a write with the confirmed byte count" {
  let writes : Array[(Int32, Int32)] = []
  let result : Result[
    Unit,
    (Int32, @physical_operations.FileWriteFailure[String]),
  ] = @physical_operations.write_all_with_progress(5, b"abc"[:], (
    _,
    _,
    offset,
    length,
  ) => {
    writes.push((offset, length))
    Ok(if offset == 0 { 1 } else { 0 })
  })
  assert_eq(writes, [(0, 3), (1, 2)])
  assert_true(result is Err((1, NoProgress)))
}
