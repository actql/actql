///|
test "reclamation removes the original generation before syncing the parent" {
  let calls : Array[String] = []
  let reclaimed : Result[Unit, String] = @file_reclamation.reclaim_file(
    () => {
      calls.push("inspect")
      Ok(true)
    },
    () => {
      calls.push("unlink")
      Ok(())
    },
    () => {
      calls.push("sync")
      Ok(())
    },
  )
  assert_true(reclaimed is Ok(_))
  assert_eq(calls, ["inspect", "unlink", "sync"])
}

///|
test "reclamation stops on an inspection failure or generation mismatch" {
  for issue in ["inspect:EIO", "generation mismatch"] {
    let calls : Array[String] = []
    let reclaimed = @file_reclamation.reclaim_file(
      () => {
        calls.push("inspect")
        Err(issue)
      },
      () => {
        calls.push("unlink")
        Ok(())
      },
      () => {
        calls.push("sync")
        Ok(())
      },
    )
    assert_eq(reclaimed, Err(issue))
    assert_eq(calls, ["inspect"])
  }
}

///|
test "reclamation propagates unlink failures without retrying or syncing" {
  for issue in ["unlink:ENOENT", "unlink:EINTR", "unlink:EIO"] {
    let calls : Array[String] = []
    let reclaimed = @file_reclamation.reclaim_file(
      () => {
        calls.push("inspect")
        Ok(true)
      },
      () => {
        calls.push("unlink")
        Err(issue)
      },
      () => {
        calls.push("sync")
        Ok(())
      },
    )
    assert_eq(reclaimed, Err(issue))
    assert_eq(calls, ["inspect", "unlink"])
  }
}

///|
test "reclamation retries a failed parent sync through the absent path" {
  let calls : Array[String] = []
  let mut present = true
  let inspect = () => {
    calls.push("inspect")
    Ok(present)
  }
  let unlink = () => {
    calls.push("unlink")
    present = false
    Ok(())
  }
  let first = @file_reclamation.reclaim_file(inspect, unlink, () => {
    calls.push("sync")
    Err("sync:EIO")
  })
  assert_eq(first, Err("sync:EIO"))
  assert_eq(calls, ["inspect", "unlink", "sync"])
  let second = @file_reclamation.reclaim_file(inspect, unlink, () => {
    calls.push("sync")
    Ok(())
  })
  assert_true(second is Ok(_))
  assert_eq(calls, ["inspect", "unlink", "sync", "inspect", "sync"])
}
