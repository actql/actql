///|
fn fixture_filesystem() -> @filesystem.LocalRootPrimitives {
  new_filesystem(effective_user=42U, read_effective_account=_ => 0).unwrap()
}

///|
fn seed_file(
  ports : @filesystem.LocalRootPrimitives,
  path : String,
  body : Bytes,
) -> Unit raise {
  let held = (ports.create_exclusive)(path, 0o600U).unwrap()
  assert_eq(
    (ports.write_at)(held, 0L, body, 0, body.length()).unwrap(),
    body.length(),
  )
  (ports.close)(held).unwrap()
}

///|
fn open_root(
  ports : @filesystem.LocalRootPrimitives,
  path : String,
) -> @filesystem.Root {
  @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives=ports,
  ).unwrap()
}

///|
test "the original File is read and returned in the same Root Read" {
  let ports = fixture_filesystem()
  (ports.mkdir)("/retained", 0o700U).unwrap()
  seed_file(ports, "/retained/answer", b"original")
  let opened = Ref(None)
  let returned = []
  let root = open_root(
    {
      ..ports,
      open_read: path => {
        (ports.open_read)(path).map(descriptor => {
          opened.val = Some(descriptor)
          descriptor
        })
      },
      close: descriptor => {
        (ports.close)(descriptor).map(_ => returned.push(descriptor))
      },
    },
    "/retained",
  )
  let original = root.observe_file("answer").unwrap()
  let reader = original.open_reader_with_custody().unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"ori")
  assert_eq(reader.next(8).unwrap().bytes, b"ginal")
  original.check_reader(reader).unwrap()
  reader.finish().unwrap()
  let held = opened.val.unwrap()
  assert_eq(returned, [held])
  assert_true((ports.descriptor_info)(held) is Err(_))
  assert_true(reader.next(1) is Err(@filesystem.ReaderClosed))
  root.require_current_original_read().unwrap()
  root.close().unwrap()
  assert_true(
    root.require_current_original_read() is Err(@filesystem.GenerationMismatch),
  )
  let reopened = open_root(ports, "/retained")
  let reader = reopened
    .observe_file("answer")
    .unwrap()
    .open_reader_with_custody()
    .unwrap()
  assert_eq(reader.next(8).unwrap().bytes, b"original")
  reader.finish().unwrap()
  reopened.close().unwrap()
}

///|
test "another File and another Root cannot satisfy the original Read" {
  let first = fixture_filesystem()
  let second = fixture_filesystem()
  for ports in [first, second] {
    (ports.mkdir)("/retained", 0o700U).unwrap()
    seed_file(ports, "/retained/answer", b"original")
  }
  let root = open_root(first, "/retained")
  let original = root.observe_file("answer").unwrap()
  let generation = root.inspect_file_generation("answer").unwrap().unwrap()
  let sibling_read = open_root(first, "/retained")
  let sibling_reader = sibling_read
    .open_file_reader_with_custody("answer", generation)
    .unwrap()
  assert_true(
    original.check_reader(sibling_reader) is Err(@filesystem.GenerationMismatch),
  )
  sibling_reader.close().unwrap()
  sibling_read.close().unwrap()

  let foreign = open_root(second, "/retained")
  match foreign.open_file_reader_with_custody("answer", generation) {
    Ok(_) =>
      fail("a separate memory original accepted the first File generation")
    Err(failure) => {
      assert_true(failure.issue() is @filesystem.GenerationMismatch)
      failure.retry_cleanup().unwrap()
    }
  }
  foreign.close().unwrap()

  seed_file(first, "/retained/replacement", b"changed!")
  (first.rename)("/retained/replacement", "/retained/answer").unwrap()
  assert_true(original.check_current() is Err(@filesystem.GenerationMismatch))
  assert_true(original.open_reader_with_custody() is Err(_))
  let replacement = root
    .observe_file("answer")
    .unwrap()
    .open_reader_with_custody()
    .unwrap()
  assert_eq(replacement.next(8).unwrap().bytes, b"changed!")
  replacement.finish().unwrap()
  root.close().unwrap()
}

///|
test "memory private projection reopens only the original private Root and File" {
  let ports = fixture_filesystem()
  let foreign = fixture_filesystem()
  for fs in [ports, foreign] {
    (fs.mkdir)("/retained", 0o700U).unwrap()
    seed_file(fs, "/retained/key", b"key")
  }
  let root = open_root(ports, "/retained")
  let wire = root
    .adopt_private_file_projection("key")
    .unwrap()
    .export_original()
    .unwrap()
  assert_false(@filesystem.private_file_projection_name_matches(wire, "key"))
  seed_file(ports, "/retained/other", b"key")
  let other = root
    .adopt_private_file_projection("other")
    .unwrap()
    .export_original()
    .unwrap()
  assert_eq(
    @filesystem.private_file_projection_same_file(wire, wire),
    Some(true),
  )
  assert_eq(
    @filesystem.private_file_projection_same_file(wire, other),
    Some(false),
  )
  assert_eq(
    @filesystem.private_file_projection_same_root_and_file(wire, other),
    Some(false),
  )
  let native = Bytes::makei(wire.length(), i => {
    if i < 9 {
      b"AQLPFP01\x01"[i]
    } else {
      wire[i]
    }
  })
  assert_eq(
    @filesystem.private_file_projection_same_file(native, native),
    Some(true),
  )
  assert_eq(@filesystem.private_file_projection_same_file(wire, native), None)
  assert_eq(
    @filesystem.private_file_projection_same_root_and_file(wire, native),
    None,
  )
  root.close().unwrap()

  let sibling = open_root(foreign, "/retained")
  assert_true(
    sibling.restore_private_file_projection(wire)
    is Err(@filesystem.GenerationMismatch),
  )
  sibling.close().unwrap()

  let root = open_root(ports, "/retained")
  let restored = root.restore_private_file_projection(wire).unwrap()
  let reader = restored.open_reader_with_custody().unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"key")
  restored.check_reader(reader).unwrap()
  reader.close().unwrap()
  assert_true(reader.next(1) is Err(@filesystem.ReaderClosed))

  (ports.link_exclusive)("/retained/key", "/retained/alias").unwrap()
  assert_true(restored.export_original() is Err(@filesystem.GenerationMismatch))
  (ports.unlink)("/retained/alias").unwrap()
  seed_file(ports, "/retained/replacement", b"key")
  (ports.rename)("/retained/replacement", "/retained/key").unwrap()
  assert_true(
    root.restore_private_file_projection(wire)
    is Err(@filesystem.GenerationMismatch),
  )
  root.close().unwrap()
}

///|
test "recreated directory cannot replace a live Root" {
  let ports = fixture_filesystem()
  (ports.mkdir)("/retained", 0o700U).unwrap()
  let root = open_root(ports, "/retained")
  seed_file(ports, "/retained/key", b"key")
  (ports.unlink)("/retained/key").unwrap()
  assert_true((ports.rmdir)("/retained").unwrap())
  (ports.mkdir)("/retained", 0o700U).unwrap()
  seed_file(ports, "/retained/key", b"key")
  assert_true(
    root.require_current_original_read() is Err(@filesystem.GenerationMismatch),
  )
  assert_true(root.observe_file("key") is Err(@filesystem.GenerationMismatch))
  root.close().unwrap()
}

///|
test "the shared Writer seals and replaces only its owned memory File" {
  let ports = fixture_filesystem()
  (ports.mkdir)("/retained", 0o700U).unwrap()
  let root = open_root(ports, "/retained")
  let writer = root.create_writer("pending", 3L).unwrap()
  assert_true(root.create_writer("pending", 3L) is Err(@filesystem.Conflict))
  writer.append(b"ab").unwrap()
  assert_true(writer.append(b"no") is Err(@filesystem.CapacityExceeded))
  writer.append(b"c").unwrap()
  let generation = writer.seal("answer").unwrap()
  assert_eq(root.inspect_file_generation("answer").unwrap(), Some(generation))
  assert_eq(root.inspect_file_generation("pending").unwrap(), None)
  let named = (ports.name_info)("/retained/answer").unwrap().unwrap()
  assert_eq(named.links, 1UL)
  assert_eq(named.owner, 42U)
  assert_eq(named.mode, 0o100600U)

  let original = root.observe_file("answer").unwrap()
  let lock = root
    .acquire_exclusive_lock_with_custody("answer.actql-write.lock")
    .unwrap()
  let replacement = root.create_writer("new-answer", 3L).unwrap()
  replacement.append(b"new").unwrap()
  let replaced = replacement.replace_observed_file(original, lock).unwrap()
  lock.close_checked().unwrap()
  assert_false(generation == replaced)
  assert_true(original.check_current() is Err(@filesystem.GenerationMismatch))
  assert_eq(root.inspect_file_generation("answer").unwrap(), Some(replaced))
  let reader = root
    .observe_file("answer")
    .unwrap()
    .open_reader_with_custody()
    .unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"new")
  reader.finish().unwrap()
  assert_eq(
    root.inspect_file_generation("answer.actql-write.lock").unwrap(),
    None,
  )
  root.close().unwrap()
}

///|
test "memory advisory contention releases only the holder's descriptor" {
  let ports = fixture_filesystem()
  (ports.mkdir)("/retained", 0o700U).unwrap()
  let first = open_root(ports, "/retained")
  let second = open_root(ports, "/retained")
  let holder = first.acquire_lock("publication-lock").unwrap()
  assert_true(
    second.acquire_lock("publication-lock") is Err(@filesystem.AdvisoryLockHeld),
  )
  first.close().unwrap()
  assert_true(
    second.acquire_lock("publication-lock") is Err(@filesystem.AdvisoryLockHeld),
  )
  holder.close_checked().unwrap()
  let next = second.acquire_lock("publication-lock").unwrap()
  holder.close_checked().unwrap()
  assert_true(
    second.acquire_lock("publication-lock") is Err(@filesystem.AdvisoryLockHeld),
  )
  next.close_checked().unwrap()
  second.close().unwrap()
}

///|
test "unimplemented sparse writes leave the same memory File empty" {
  let ports = fixture_filesystem()
  (ports.mkdir)("/retained", 0o700U).unwrap()
  let id = (ports.create_exclusive)("/retained/answer", 0o600U).unwrap()
  assert_true(
    (ports.write_at)(id, 4096L, b"a", 0, 1)
    is Err(@filesystem.UnsupportedTarget),
  )
  let stat = (ports.descriptor_info)(id).unwrap()
  assert_eq(stat.size, 0L)
  assert_eq((ports.write_at)(id, 0L, b"a", 0, 1).unwrap(), 1)
  (ports.close)(id).unwrap()
  assert_eq(
    (ports.name_info)("/retained/answer").unwrap().unwrap().inode,
    stat.inode,
  )
}

///|
test "a changed memory directory ends the active scan and allows a new scan" {
  let ports = fixture_filesystem()
  (ports.mkdir)("/retained", 0o700U).unwrap()
  seed_file(ports, "/retained/answer", b"x")
  let root = open_root(ports, "/retained")
  let scanned : Result[Result[Unit, Unit], @filesystem.NativeFilesystemIssue] = root.scan_file_names(
    10L,
    _ => {
      ignore((ports.mkdir)("/retained/child", 0o700U))
      Ok(())
    },
  )
  assert_true(scanned is Err(@filesystem.GenerationMismatch))
  let seen = []
  let rescanned : Result[Result[Unit, Unit], @filesystem.NativeFilesystemIssue] = root.scan_file_names(
    10L,
    name => {
      seen.push(name)
      Ok(())
    },
  )
  assert_true(rescanned is Ok(Ok(_)))
  assert_eq(seen.length(), 2)
  assert_true(seen.contains("answer") && seen.contains("child"))
  root.close().unwrap()
}

///|
test "memory ownership survives publication allocation and distinguishes the same path in another table" {
  let cid = (digit : String) => "sha256:" + digit.repeat(64)
  let request = @payload.prepare_publication_payload_request(
    cid("1"),
    cid("2"),
    cid("3"),
    cid("4"),
    cid("5"),
    cid("6"),
    cid("7"),
    cid("8"),
    1024L,
    2L,
  ).unwrap()
  let name = @payload.prepare_publication_payload_allocation_name(request, 1L)
  let own = fn() raise {
    let fs = fixture_filesystem()
    (fs.mkdir)("/payload", 0o700U).unwrap()
    let stat = (fs.name_info)("/payload").unwrap().unwrap()
    let identity : @payload.PublicationPayloadOwnership = {
      device: stat.device,
      inode: stat.inode,
    }
    let body = @payload.encode_publication_payload_allocation(
      name,
      Some(identity),
    )
    let saved = @payload.admit_publication_payload_allocation(request, body).unwrap()
    assert_eq(
      @payload.publication_payload_allocation_ownership(saved),
      Some(identity),
    )
    identity
  }
  let first = own()
  let second = own()
  assert_true(first.device != second.device)
}

///|
test "only installation creates private home ancestors and leaves state to adoption" {
  fn install(home) {
    new_filesystem(
      effective_user=42U,
      read_effective_account=_ => 0,
      operator_home=home,
    )
  }
  for
    path in [
      "", "/", "relative", "//private", "/home/", "/home//name", "/home/.", "/home/../name",
      "/home/na\u0000me",
    ] {
    assert_true(install(path) is Err(InvalidName))
  }
  let ports = install("/home/worker").unwrap()
  let parent = (ports.name_info)("/home").unwrap().unwrap()
  let home = (ports.name_info)("/home/worker").unwrap().unwrap()
  for directory in [parent, home] {
    assert_eq(directory.owner, 42U)
    assert_eq(directory.mode, 0o040700U)
  }
  assert_true(parent.inode != home.inode)
  assert_true((ports.name_info)("/home/worker/state").unwrap() is None)
  assert_true((ports.mkdir)("/home/worker/state/child", 0o700U) is Err(_))
  assert_true((ports.mkdir)("/home/worker", 0o700U) is Err(Conflict))
  (ports.mkdir)("/home/worker/state", 0o700U).unwrap()
  let next = install("/home/worker").unwrap()
  assert_true((next.name_info)("/home/worker/state").unwrap() is None)
}

///|
test "installation prepares only declared file parents beneath its existing root" {
  let fs = new_filesystem(
    effective_user=42U,
    read_effective_account=_ => 0,
    operator_home="/home/worker",
  ).unwrap()
  let root = "/home/worker"
  let directory = root + "/sample-http"
  let original = directory + "/connector.json"
  let sibling = directory + "/checks/expected.json"
  prepare_installation_file_parent(fs, root, original).unwrap()
  let parent = (fs.name_info)(directory).unwrap().unwrap()
  assert_eq(parent.mode, 0o040700U)
  let fd = (fs.create_exclusive)(original, 0o600U).unwrap()
  (fs.close)(fd).unwrap()
  prepare_installation_file_parent(fs, root, sibling).unwrap()
  assert_eq((fs.name_info)(directory).unwrap().unwrap().inode, parent.inode)
  assert_true((fs.name_info)(sibling).unwrap() is None)
  assert_true((fs.create_exclusive)(original, 0o600U) is Err(Conflict))
  assert_true(
    prepare_installation_file_parent(fs, root, original + "/child") is Err(_),
  )
  for
    path in [
      "/home/worker-other/missing/source.json",
      root + "/missing/../source.json",
    ] {
    assert_true(
      prepare_installation_file_parent(fs, root, path) is Err(InvalidName),
    )
  }
  assert_true((fs.name_info)(root + "/missing").unwrap() is None)
  assert_true((fs.name_info)("/home/worker-other").unwrap() is None)
}
