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

///|
test "file reads retry only interruption at the same byte range" {
  let calls : Array[(Int32, Int32, Int32)] = []
  let actual = @physical_operations.read_exact(
    5,
    Bytes::make(4, b'\x00'),
    (fd, _, offset, length) => {
      calls.push((fd, offset, length))
      match calls.length() {
        1 => Err("EINTR")
        2 => Ok(2)
        3 => Err("EINTR")
        _ => Err("EIO")
      }
    },
    failure => failure == "EINTR",
  )
  assert_eq(calls, [(5, 0, 4), (5, 0, 4), (5, 2, 2), (5, 2, 2)])
  assert_true(actual is Err(ReadSystem("EIO")))
}

///|
test "file reads keep early end of input distinct from a system failure" {
  let calls = Ref(0)
  let actual = @physical_operations.read_exact(
    5,
    Bytes::make(4, b'\x00'),
    (_, _, _, _) => {
      calls.val += 1
      Ok(if calls.val == 1 { 2 } else { 0 })
    },
    (_ : String) => false,
  )
  assert_eq(calls.val, 2)
  assert_true(actual is Err(ShortRead))
}

///|
test "file and directory sync keep the same handle and stop at a final observation" {
  let attempts : Array[Int32] = []
  let file = @physical_operations.sync_handle(
    12,
    fd => {
      attempts.push(fd)
      if attempts.length() == 1 {
        Err("EINTR")
      } else {
        Ok(())
      }
    },
    error => error == "EINTR",
  )
  let directory = @physical_operations.sync_handle(
    24,
    fd => {
      attempts.push(fd)
      Err("EIO")
    },
    error => error == "EINTR",
  )
  assert_true(file is Ok(_))
  assert_true(directory is Err("EIO"))
  assert_eq(attempts, [12, 12, 24])
}

///|
test "a physical read advances only within the original generation" {
  assert_eq(@physical_operations.advance_file_read_offset(1L, 3L, 2), Some(3L))
  assert_eq(@physical_operations.advance_file_read_offset(1L, 3L, 3), None)
  assert_eq(@physical_operations.advance_file_read_offset(3L, 3L, 1), None)
  assert_eq(@physical_operations.advance_file_read_offset(4L, 3L, 1), None)
  let limit = 9223372036854775807L
  assert_eq(
    @physical_operations.advance_file_read_offset(limit - 1L, limit, 1),
    Some(limit),
  )
  assert_eq(
    @physical_operations.advance_file_read_offset(limit - 1L, limit, 2),
    None,
  )
}
