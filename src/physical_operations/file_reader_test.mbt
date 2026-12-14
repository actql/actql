///|
test "exact reopen observes one descriptor and refuses each generation difference" {
  let expected : @physical_operations.FileReaderGeneration[UInt64, Int64] = {
    device: 1UL,
    inode: 2UL,
    size: 3L,
  }
  for
    (observation, accepted) in [
      (Some(expected), true),
      (Some({ ..expected, device: 2UL, }), false),
      (Some({ ..expected, inode: 3UL, }), false),
      (Some({ ..expected, size: 4L, }), false),
      (None, false),
    ] {
    let calls : Array[String] = []
    let result = @physical_operations.reopen_exact_file(
      expected,
      () => {
        calls.push("open")
        Ok(17)
      },
      handle => {
        calls.push("stat " + handle.to_string())
        Ok((observation, "metadata"))
      },
      handle => {
        calls.push("refuse " + handle.to_string())
        "changed"
      },
    )
    if accepted {
      assert_eq(result, Ok("metadata"))
      assert_eq(calls, ["open", "stat 17"])
    } else {
      assert_eq(result, Err("changed"))
      assert_eq(calls, ["open", "stat 17", "refuse 17"])
    }
  }
  let result : Result[Unit, String] = @physical_operations.reopen_exact_file(
    expected,
    () => Err("open failed"),
    (_ : Unit) => abort("cannot stat after a failed open"),
    _ => abort("cannot refuse a generation without an open"),
  )
  assert_eq(result, Err("open failed"))
}
