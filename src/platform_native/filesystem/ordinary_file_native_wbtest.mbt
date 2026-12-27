///|
fn ordinary_file_fixture() -> String raise {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_ORDINARY_FILE_ROOT") is Some(path) else {
    fail("selected ordinary File cases require their own original Root")
  }
  path
}

///|
test "ordinary publication keeps the winner and returns only each original staging file" {
  let path = ordinary_file_fixture()
  let root = open_root(path).unwrap()
  let directory = root.observe_directory().unwrap()
  directory.lock_for_file_store().unwrap()
  let winner = root
    .create_file_writer_with_custody("store-winner-stage", 3L)
    .unwrap()
  let competitor = root
    .create_file_writer_with_custody("store-competitor-stage", 3L)
    .unwrap()
  winner.append(b"one").unwrap()
  competitor.append(b"two").unwrap()
  let foreign = open_root(path).unwrap()
  assert_true(
    foreign.observe_directory().unwrap().lock_for_file_store() is Err(Lock(_)),
  )
  assert_true(
    competitor.publish_ordinary_file(
      foreign.observe_directory().unwrap(),
      "store-race.txt",
      false,
      () => true,
    )
    is Err(GenerationMismatch),
  )
  foreign.close().unwrap()
  let verified = winner.observe_ordinary_staging().unwrap()
  assert_eq(winner.read_ordinary_staging(0, 2).unwrap(), b"on")
  assert_eq(winner.read_ordinary_staging(2, 1).unwrap(), b"e")
  let generation = winner
    .publish_ordinary_file(
      directory,
      "store-race.txt",
      false,
      () => true,
      verified_staging=Some(verified),
    )
    .unwrap()
  assert_true(
    competitor.publish_ordinary_file(directory, "store-race.txt", false, () => {
      true
    })
    is Err(Conflict),
  )
  assert_true(
    competitor.publish_ordinary_file(directory, "store-race.txt", true, () => {
      true
    })
    is Err(WriterClosed),
  )
  winner.cancel().unwrap()
  competitor.cancel().unwrap()
  competitor.cancel().unwrap()
  assert_eq(root.inspect_file_generation("store-winner-stage").unwrap(), None)
  assert_eq(
    root.inspect_file_generation("store-competitor-stage").unwrap(),
    None,
  )
  let denied = root
    .create_file_writer_with_custody("store-denied-stage", 3L)
    .unwrap()
  denied.append(b"bad").unwrap()
  let mut checks = 0
  assert_true(
    denied.publish_ordinary_file(directory, "store-race.txt", true, () => {
      checks += 1
      checks == 1
    })
    is Err(GenerationMismatch),
  )
  assert_eq(checks, 2)
  denied.cancel().unwrap()
  let changed = root
    .create_file_writer_with_custody("store-changed-stage", 3L)
    .unwrap()
  changed.append(b"tw").unwrap()
  let before_change = changed.observe_ordinary_staging().unwrap()
  assert_eq(changed.read_ordinary_staging(0, 2).unwrap(), b"tw")
  changed.append(b"o").unwrap()
  assert_true(
    changed.publish_ordinary_file(
      directory,
      "store-new.txt",
      false,
      () => true,
      verified_staging=Some(before_change),
    )
    is Err(GenerationMismatch),
  )
  changed.cancel().unwrap()
  assert_eq(root.inspect_file_generation("store-new.txt").unwrap(), None)
  let empty = root
    .create_file_writer_with_custody("store-empty-stage", 0L)
    .unwrap()
  let empty_original = empty.observe_ordinary_staging().unwrap()
  assert_eq(empty.read_ordinary_staging(0, 0).unwrap(), b"")
  let empty_generation = empty
    .publish_ordinary_file(
      directory,
      "store-empty.txt",
      false,
      () => true,
      verified_staging=Some(empty_original),
    )
    .unwrap()
  assert_eq(empty_generation.size, 0L)
  assert_eq(
    root.inspect_file_generation("store-empty.txt").unwrap(),
    Some(empty_generation),
  )
  empty.cancel().unwrap()
  let reader = root
    .open_file_reader_with_custody("store-race.txt", generation)
    .unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"one")
  reader.finish().unwrap()
  reader.close().unwrap()
  root.close().unwrap()
  let fresh = open_root(path).unwrap()
  fresh.observe_directory().unwrap().lock_for_file_store().unwrap()
  fresh.close().unwrap()
}

///|
test "Mock replacement keeps the new target through original writer cleanup" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let initial = root.create_writer("mock-original-stage", 3L).unwrap()
  initial.append(b"old").unwrap()
  ignore(initial.seal_file("mock-target.json").unwrap())
  initial.close_retaining_files().unwrap()
  let observed = root.observe_file("mock-target.json").unwrap()
  let lock = root
    .acquire_exclusive_lock_with_custody("mock-target.json.actql-write.lock")
    .unwrap()
  let writer = root.create_writer("mock-replacement-stage", 3L).unwrap()
  writer.append(b"new").unwrap()
  let generation = writer.replace_observed_file(observed, lock).unwrap()
  assert_true(observed.check_current() is Err(GenerationMismatch))
  assert_true(writer.replace_observed_file(observed, lock) is Err(WriterClosed))
  writer.cancel().unwrap()
  writer.cancel().unwrap()
  assert_false(writer.cleanup_pending())
  assert_eq(
    root.inspect_file_generation("mock-target.json").unwrap(),
    Some(generation),
  )
  let reader = root
    .open_file_reader_with_custody("mock-target.json", generation)
    .unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"new")
  reader.finish().unwrap()
  reader.close().unwrap()
  lock.close_checked().unwrap()
  root.close().unwrap()
}

///|
test "Mock replacement refuses stale observations and a foreign or retired lock" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let initial = root.create_writer("mock-fence-original", 1L).unwrap()
  initial.append(b"a").unwrap()
  ignore(initial.seal_file("mock-fence.json").unwrap())
  initial.close_retaining_files().unwrap()
  let observed = root.observe_file("mock-fence.json").unwrap()
  let other = open_root(ordinary_file_fixture()).unwrap()
  let foreign = other
    .acquire_exclusive_lock_with_custody("mock-fence.json.actql-write.lock")
    .unwrap()
  let first = root.create_writer("mock-fence-first", 1L).unwrap()
  first.append(b"b").unwrap()
  assert_true(
    first.replace_observed_file(observed, foreign) is Err(GenerationMismatch),
  )
  foreign.close_checked().unwrap()
  other.close().unwrap()
  let retired = root
    .acquire_exclusive_lock_with_custody("mock-fence.json.actql-write.lock")
    .unwrap()
  retired.close_checked().unwrap()
  assert_true(
    first.replace_observed_file(observed, retired) is Err(GenerationMismatch),
  )
  let unrelated = root.acquire_lock("unrelated.lock").unwrap()
  assert_true(
    first.replace_observed_file(observed, unrelated) is Err(GenerationMismatch),
  )
  unrelated.close_checked().unwrap()
  let lock = root
    .acquire_exclusive_lock_with_custody("mock-fence.json.actql-write.lock")
    .unwrap()
  let original = first.replace_observed_file(observed, lock).unwrap()
  first.cancel().unwrap()
  let second = root.create_writer("mock-fence-second", 1L).unwrap()
  second.append(b"c").unwrap()
  assert_true(
    second.replace_observed_file(observed, lock) is Err(GenerationMismatch),
  )
  second.cancel().unwrap()
  assert_true(root.verify_file_generation("mock-fence.json", original))
  lock.close_checked().unwrap()
  root.close().unwrap()
}

///|
test "Mock replacement sync failure never replays or removes the replaced target" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let initial = root.create_writer("mock-sync-original", 1L).unwrap()
  initial.append(b"a").unwrap()
  ignore(initial.seal_file("mock-sync.json").unwrap())
  initial.close_retaining_files().unwrap()
  let observed = root.observe_file("mock-sync.json").unwrap()
  let lock = root
    .acquire_exclusive_lock_with_custody("mock-sync.json.actql-write.lock")
    .unwrap()
  let writer = root.create_writer("mock-sync-replacement", 1L).unwrap()
  writer.append(b"b").unwrap()
  test_fail_root_sync(root, 1)
  assert_true(writer.replace_observed_file(observed, lock) is Err(Write(_)))
  assert_false(writer.is_sealed())
  assert_true(writer.replace_observed_file(observed, lock) is Err(WriterClosed))
  writer.cancel().unwrap()
  assert_false(writer.cleanup_pending())
  let generation = root
    .inspect_file_generation("mock-sync.json")
    .unwrap()
    .unwrap()
  let reader = root
    .open_file_reader_with_custody("mock-sync.json", generation)
    .unwrap()
  assert_eq(reader.next(1).unwrap().bytes, b"b")
  reader.finish().unwrap()
  reader.close().unwrap()
  lock.close_checked().unwrap()
  root.close().unwrap()
}

///|
test "ordinary File keeps exact names beyond the internal object domain" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let names = [
    "answer with spaces.json", "結果😀.json", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.json",
  ]
  for index = 0; index < names.length(); index = index + 1 {
    let name = names[index]
    assert_true(root.inspect_generation(name) is Err(InvalidName))
    assert_eq(root.inspect_file_generation(name).unwrap(), None)
    let writer = root
      .create_writer("ordinary-stage-" + index.to_string(), 3L)
      .unwrap()
    writer.append(b"abc").unwrap()
    assert_true(writer.seal(name) is Err(InvalidName))
    let generation = writer.seal_file(name).unwrap()
    assert_eq(writer.seal_file(name).unwrap(), generation)
    assert_eq(root.inspect_file_generation(name).unwrap(), Some(generation))
    assert_true(root.verify_file_generation(name, generation))
    assert_false(root.verify_generation(name, generation))
    let wrong = { ..generation, size: 2L, }
    assert_false(root.verify_file_generation(name, wrong))
    guard root.open_file_reader_with_custody(name, wrong) is Err(failure) else {
      fail("ordinary Reader accepted a different original generation")
    }
    assert_true(failure.issue() is GenerationMismatch)
    failure.retry_cleanup().unwrap()
    failure.retry_cleanup().unwrap()
    let reader = root.open_file_reader_with_custody(name, generation).unwrap()
    writer.close_retaining_files().unwrap()
    assert_eq(reader.next(3).unwrap().bytes, b"abc")
    reader.finish().unwrap()
    reader.close().unwrap()
    assert_true(reader.next(1) is Err(ReaderClosed))
    assert_true(root.verify_file_generation(name, generation))
  }
  root.close().unwrap()
  root.close().unwrap()
}

///|
test "ordinary File refuses traversal NUL conflicts and symlinks" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let writer = root.create_writer("ordinary-invalid-stage", 1L).unwrap()
  writer.append(b"x").unwrap()
  let ownership = writer.ownership()
  let generation : NativeFileGeneration = {
    device: ownership.device,
    inode: ownership.inode,
    size: 1L,
  }
  for name in ["", ".", "..", "a/b", "/absolute", "a\u{0}b"] {
    assert_true(root.inspect_file_generation(name) is Err(InvalidName))
    assert_false(root.verify_file_generation(name, generation))
    assert_true(writer.seal_file(name) is Err(InvalidName))
    guard root.open_file_reader_with_custody(name, generation) is Err(failure) else {
      fail("ordinary Reader accepted an invalid basename")
    }
    assert_true(failure.issue() is InvalidName)
    failure.retry_cleanup().unwrap()
  }
  writer.cancel().unwrap()
  let first = root.create_writer("ordinary-conflict-first", 1L).unwrap()
  first.append(b"a").unwrap()
  let original = first.seal_file("conflict result.json").unwrap()
  first.close_retaining_files().unwrap()
  let second = root.create_writer("ordinary-conflict-second", 1L).unwrap()
  second.append(b"b").unwrap()
  assert_true(second.seal_file("conflict result.json") is Err(Conflict))
  assert_true(root.verify_file_generation("conflict result.json", original))
  second.cancel().unwrap()
  let reader = root
    .open_file_reader_with_custody("conflict result.json", original)
    .unwrap()
  assert_eq(reader.next(1).unwrap().bytes, b"a")
  reader.finish().unwrap()
  reader.close().unwrap()
  // The fresh fixture supplies a foreign symlink to an unchanged sentinel.
  assert_true(root.inspect_file_generation("foreign link.json") is Err(_))
  assert_false(root.verify_file_generation("foreign link.json", original))
  guard root.open_file_reader_with_custody("foreign link.json", original)
    is Err(failure) else {
    fail("ordinary Reader followed a foreign symlink")
  }
  failure.retry_cleanup().unwrap()
  let third = root.create_writer("ordinary-conflict-link", 1L).unwrap()
  third.append(b"c").unwrap()
  assert_true(third.seal_file("foreign link.json") is Err(Conflict))
  third.cancel().unwrap()
  root.close().unwrap()
}

///|
test "Mock replacement refuses same-inode writes after its original observation" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let initial = root.create_writer("mock-inplace-original", 3L).unwrap()
  initial.append(b"abc").unwrap()
  ignore(initial.seal_file("mock-inplace.json").unwrap())
  initial.close_retaining_files().unwrap()
  let observed = root.observe_file("mock-inplace.json").unwrap()
  let generation = observed.generation().unwrap()
  let name = @utf8.encode("mock-inplace.json")
  assert_true(stream_test_mutate(root, name, name.length(), 2))
  // The device/inode/size DATA still matches; full observation must refuse.
  assert_true(root.verify_file_generation("mock-inplace.json", generation))
  let writer = root.create_writer("mock-inplace-replacement", 3L).unwrap()
  writer.append(b"new").unwrap()
  let lock = root
    .acquire_exclusive_lock_with_custody("mock-inplace.json.actql-write.lock")
    .unwrap()
  assert_true(
    writer.replace_observed_file(observed, lock) is Err(GenerationMismatch),
  )
  writer.cancel().unwrap()
  lock.close_checked().unwrap()
  root.close().unwrap()
}

///|
test "exclusive file lock refuses another owner and removes only its original marker" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let other = open_root(ordinary_file_fixture()).unwrap()
  let name = "exclusive-success.actql-write.lock"
  let first = root.acquire_exclusive_lock_with_custody(name).unwrap()
  let rejected = match other.acquire_exclusive_lock_with_custody(name) {
    Ok(_) => fail("another exclusive owner was admitted")
    Err(failure) => failure
  }
  assert_true(rejected.issue() is Lock(_))
  rejected.retry_cleanup().unwrap()
  assert_true(root.inspect_file_generation(name).unwrap() is Some(_))
  let still_refused = match other.acquire_exclusive_lock_with_custody(name) {
    Ok(_) => fail("rejected cleanup released the first owner")
    Err(failure) => failure
  }
  still_refused.retry_cleanup().unwrap()
  first.close_checked().unwrap()
  first.close_checked().unwrap()
  assert_eq(root.inspect_file_generation(name).unwrap(), None)
  let successor = other.acquire_exclusive_lock_with_custody(name).unwrap()
  successor.close_checked().unwrap()
  assert_eq(other.inspect_file_generation(name).unwrap(), None)
  other.close().unwrap()
  root.close().unwrap()
}

///|
test "exclusive file lock never unlinks a replacement inode after its FD closes" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let name = "exclusive-foreign.actql-write.lock"
  let original = root.acquire_exclusive_lock_with_custody(name).unwrap()
  let observed = root.observe_file(name).unwrap()
  // Deliberately replace this OWN fixture marker under a distinct original
  // filesystem lock. This is adversarial test mutation, not a Host grant.
  let replacing = root
    .acquire_exclusive_lock_with_custody(name + ".actql-write.lock")
    .unwrap()
  let writer = root.create_writer("exclusive-foreign-stage", 7L).unwrap()
  writer.append(b"foreign").unwrap()
  let foreign = writer.replace_observed_file(observed, replacing).unwrap()
  writer.cancel().unwrap()
  replacing.close_checked().unwrap()
  assert_true(original.close_checked() is Err(Cleanup(_)))
  assert_true(original.close_checked() is Err(Cleanup(_)))
  assert_eq(root.inspect_file_generation(name).unwrap(), Some(foreign))
  // Root::close acknowledges only its own directory FD. The failed Lock
  // cleanup and foreign marker remain unacknowledged and are never removed.
  root.close().unwrap()
}

///|
test "exclusive file lock keeps its marker on unknown close and never recloses a reused FD" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  let name = "exclusive-close-unknown.actql-write.lock"
  let original = root.acquire_exclusive_lock_with_custody(name).unwrap()
  assert_true(mark_lock_retirement_unknown(original))
  let writer = root.create_writer("exclusive-close-reuse", 1L).unwrap()
  assert_true(original.close_checked() is Err(Cleanup(_)))
  assert_true(original.close_checked() is Err(Cleanup(_)))
  writer.append(b"x").unwrap()
  writer.cancel().unwrap()
  assert_true(root.inspect_file_generation(name).unwrap() is Some(_))
  let refused = match root.acquire_exclusive_lock_with_custody(name) {
    Ok(_) => fail("unknown close marker was bypassed")
    Err(failure) => failure
  }
  refused.retry_cleanup().unwrap()
  assert_true(root.inspect_file_generation(name).unwrap() is Some(_))
  // Deliberately retain the original Unknown marker; no whole cleanup ACK.
  root.close().unwrap()
}

///|
test "ordinary file validates once immediately before rename for one or several stages" {
  let root = open_root(ordinary_file_fixture()).unwrap()
  defer root.close().unwrap()
  let directory = root.observe_directory().unwrap()
  directory.lock_for_file_store().unwrap()
  for
    (name, chunks, allowed) in [
      ("boundary-one", [b"onetwo"], true),
      ("boundary-many", [b"one", b"two"], true),
      ("boundary-revoked", [b"one", b"two"], false),
    ] {
    let stage = name + "-stage"
    let writer = root.create_file_writer_with_custody(stage, 6L).unwrap()
    let before_rename = Ref(0)
    for chunk in chunks {
      writer.append(chunk).unwrap()
    }
    let staged = writer.observe_ordinary_staging().unwrap()
    let mut offset = 0
    for chunk in chunks {
      assert_eq(
        writer.read_ordinary_staging(offset, chunk.length()).unwrap(),
        chunk,
      )
      offset += chunk.length()
    }
    let published = writer.publish_ordinary_file(
      directory,
      name,
      false,
      () => true,
      verified_staging=Some(staged),
      before_rename=() => {
        before_rename.val += 1
        allowed
      },
    )
    assert_eq(before_rename.val, 1)
    if allowed {
      let generation = published.unwrap()
      assert_eq(root.inspect_file_generation(name).unwrap(), Some(generation))
      assert_eq(generation.size, 6L)
    } else {
      assert_true(published is Err(GenerationMismatch))
      assert_eq(root.inspect_file_generation(name).unwrap(), None)
    }
    writer.cancel().unwrap()
    assert_eq(root.inspect_file_generation(stage).unwrap(), None)
  }
}
