///|
fn remove_fixture(
  observed : Result[(Bool, UInt64, UInt64), String],
  removed : Result[Unit, String],
  synced : Result[Unit, String],
  calls : Array[String],
) -> Result[Bool, @directory_removal.DirectoryRemovalFailure[String]] {
  @directory_removal.remove_exact_directory(
    (10UL, 20UL),
    () => {
      calls.push("inspect")
      observed
    },
    () => {
      calls.push("remove")
      removed
    },
    () => {
      calls.push("sync parent")
      synced
    },
    error => error == "ENOENT",
    error => error == "ENOTEMPTY" || error == "EEXIST",
  )
}

///|
test "directory removal requires the original kind, device, and inode" {
  for observed in [(false, 10UL, 20UL), (true, 11UL, 20UL), (true, 10UL, 21UL)] {
    let calls : Array[String] = []
    let result = remove_fixture(Ok(observed), Ok(()), Ok(()), calls)
    assert_true(result is Err(DirectoryChanged))
    assert_eq(calls, ["inspect"])
  }
}

///|
test "directory removal preserves the difference between absence at lookup and at removal" {
  let calls : Array[String] = []
  let absent = remove_fixture(Err("ENOENT"), Ok(()), Ok(()), calls)
  assert_true(absent is Ok(true))
  assert_eq(calls, ["inspect", "sync parent"])
  calls.clear()
  let raced = remove_fixture(
    Ok((true, 10UL, 20UL)),
    Err("ENOENT"),
    Ok(()),
    calls,
  )
  assert_true(raced is Ok(true))
  assert_eq(calls, ["inspect", "remove"])
}

///|
test "directory removal leaves nonempty directories alone" {
  for error in ["ENOTEMPTY", "EEXIST"] {
    let calls : Array[String] = []
    let result = remove_fixture(
      Ok((true, 10UL, 20UL)),
      Err(error),
      Ok(()),
      calls,
    )
    assert_true(result is Ok(false))
    assert_eq(calls, ["inspect", "remove"])
  }
}

///|
test "directory removal reports the exact failed operation and never repeats it" {
  let calls : Array[String] = []
  let refused = remove_fixture(Err("EIO"), Ok(()), Ok(()), calls)
  assert_true(refused is Err(InspectFailed("EIO")))
  assert_eq(calls, ["inspect"])
  calls.clear()
  let interrupted = remove_fixture(
    Ok((true, 10UL, 20UL)),
    Err("EINTR"),
    Ok(()),
    calls,
  )
  assert_true(interrupted is Err(RemoveFailed("EINTR")))
  assert_eq(calls, ["inspect", "remove"])
  calls.clear()
  let pending = remove_fixture(
    Ok((true, 10UL, 20UL)),
    Ok(()),
    Err("EIO"),
    calls,
  )
  assert_true(pending is Err(ParentSyncFailed("EIO")))
  assert_eq(calls, ["inspect", "remove", "sync parent"])
  calls.clear()
  let resumed = remove_fixture(Err("ENOENT"), Ok(()), Ok(()), calls)
  assert_true(resumed is Ok(true))
  assert_eq(calls, ["inspect", "sync parent"])
}
