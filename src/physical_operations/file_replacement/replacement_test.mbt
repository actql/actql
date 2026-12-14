///|
let captured_file : @file_replacement.ObservedFile = {
  regular: true,
  info: {
    device: 10UL,
    inode: 20UL,
    mode: 0o100600U,
    owner: 50U,
    group: 60U,
    links: 1UL,
    size: 9L,
    modified: { seconds: 1L, nanoseconds: 2, },
    changed: { seconds: 3L, nanoseconds: 4, },
  },
}

///|
test "original replacement observation includes kind, links, mode, and nanoseconds" {
  let observed = captured_file
  let info = observed.info
  assert_true(observed.same_file(observed))
  assert_false(observed.same_file({ ..observed, regular: false, }))
  for
    changed in [
      { ..info, device: 11UL, },
      { ..info, inode: 21UL, },
      { ..info, mode: 0o100640U, },
      { ..info, owner: 51U, },
      { ..info, group: 61U, },
      { ..info, links: 0UL, },
      { ..info, links: 2UL, },
      { ..info, size: 8L, },
      { ..info, modified: { ..info.modified, nanoseconds: 3, }, },
      { ..info, changed: { ..info.changed, nanoseconds: 5, }, },
    ] {
    assert_false(observed.same_file({ ..observed, info: changed, }))
  }
}

///|
fn replacement_steps(
  calls : Array[String],
  failure : String,
) -> @file_replacement.FileReplacementSteps[String] {
  let step = name => {
    calls.push(name)
    if name == failure {
      Err(failure)
    } else {
      Ok(())
    }
  }
  {
    prepare_staging: () => step("prepare"),
    close_staging: () => step("close"),
    recheck_originals: () => step("recheck originals"),
    rename_once: () => step("rename"),
    record_rename: () => calls.push("record rename"),
    sync_parent_once: () => step("sync parent"),
    check_replacement: () => step("check replacement"),
  }
}

///|
test "replacement rechecks before rename and records the rename before parent sync" {
  let calls : Array[String] = []
  let result = @file_replacement.replace_admitted_file(
    replacement_steps(calls, ""),
  )
  assert_true(result is Ok(_))
  assert_eq(calls, [
    "prepare", "close", "recheck originals", "rename", "record rename", "sync parent",
    "check replacement",
  ])
}

///|
test "replacement stops at the first failure and never repeats rename" {
  let order = [
    "prepare", "close", "recheck originals", "rename", "record rename", "sync parent",
    "check replacement",
  ]
  for index, failure in order {
    if failure == "record rename" {
      continue
    }
    let calls : Array[String] = []
    let result = @file_replacement.replace_admitted_file(
      replacement_steps(calls, failure),
    )
    assert_eq(result, Err(failure))
    assert_eq(calls, order[:index + 1].to_owned())
  }
}
