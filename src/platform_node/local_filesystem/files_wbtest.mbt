///|
extern "js" fn new_root() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   return fs.mkdtempSync(path.join(process.getBuiltinModule('node:os').tmpdir(), 'actql-local-root-'));
  #| }

///|
extern "js" fn remove_root(path : String) -> Unit =
  #| path => process.getBuiltinModule('node:fs').rmSync(path, { recursive: true })

///|
extern "js" fn set_root_mode(path : String, mode : Int32) -> Unit =
  #| (path, mode) => process.getBuiltinModule('node:fs').chmodSync(path, mode)

///|
test "Node bootstrap accepts a user-owned Project directory and keeps managed children private" {
  let path = new_root()
  defer remove_root(path)
  set_root_mode(path, 0o755)
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    primitives=node_local_filesystem(),
  ).unwrap()
  defer root.close().unwrap()
  let original = root.bootstrap_parent_ownership().unwrap()
  assert_true(root.private_ownership() is Err(GenerationMismatch))
  let child = root.create_directory("state").unwrap()
  let state = root.open_child("state").unwrap()
  assert_eq(state.private_ownership().unwrap(), child)
  state.close().unwrap()
  set_root_mode(path, 0o775)
  assert_true(root.bootstrap_parent_ownership() is Err(GenerationMismatch))
  set_root_mode(path, 0o755)
  assert_eq(root.bootstrap_parent_ownership().unwrap(), original)
}

///|
test "only the acknowledged append prefix may be reclaimed after a write failure" {
  for lost_reply in [false, true] {
    check_failed_result_append(lost_reply)
  }
}

///|
fn check_failed_result_append(lost_reply : Bool) -> Unit raise {
  let path = new_root()
  defer remove_root(path)
  let port = node_local_filesystem()
  let writes = Ref(0)
  let removals = Ref(0)
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives={
      ..port,
      write_at: (fd, position, bytes, offset, count) => {
        writes.val += 1
        if writes.val == 1 {
          return (port.write_at)(fd, position, bytes, offset, 1)
        }
        if !lost_reply {
          return Err(Write("second write refused"))
        }
        (port.write_at)(fd, position, bytes, offset, count).bind(_ => {
          Err(Write("acknowledgement lost"))
        })
      },
      unlink: name => {
        removals.val += 1
        (port.unlink)(name)
      },
    },
  ).unwrap()
  defer root.close().unwrap()
  let writer = root.create_writer("result-stage", 6L).unwrap()
  assert_true(writer.append(b"abc") is Err(Write(_)))
  assert_eq(writer.written(), 1L)
  let original = root.inspect_generation("result-stage").unwrap().unwrap()
  assert_true(writer.cleanup_pending())
  assert_true(writer.append(b"xyz") is Err(WriterClosed))
  assert_true(writer.seal("answer") is Err(WriterClosed))
  assert_true(writer.adopt_name(root, "answer") is Err(WriterClosed))
  assert_true(
    writer.link_staging_retaining_name(root, "answer") is Err(WriterClosed),
  )
  assert_eq(writes.val, 2)
  // Even a replacement containing exactly the acknowledged prefix cannot
  // stand in for the original writer when cleanup is retried.
  let stage = path + "/result-stage"
  let held = path + "/original"
  (port.rename)(stage, held).unwrap()
  let replacement = (port.create_exclusive)(stage, 0o600U).unwrap()
  assert_eq((port.write_at)(replacement, 0L, b"a", 0, 1).unwrap(), 1)
  (port.close)(replacement).unwrap()
  let other = root.inspect_generation("result-stage").unwrap().unwrap()
  assert_true(other.inode != original.inode)
  assert_eq(other.size, writer.written())
  assert_true(writer.cancel() is Err(GenerationMismatch))
  assert_true(writer.cleanup_pending())
  assert_eq(removals.val, 0)
  assert_eq(root.inspect_generation("result-stage").unwrap(), Some(other))
  assert_eq(root.inspect_generation("original").unwrap(), Some(original))
  (port.rename)(stage, path + "/other").unwrap()
  (port.rename)(held, stage).unwrap()
  defer assert_eq(root.inspect_generation("other").unwrap(), Some(other))
  if !lost_reply {
    assert_eq(original.size, 1L)
    writer.cancel().unwrap()
    writer.cancel().unwrap()
    assert_false(writer.cleanup_pending())
    assert_true(root.inspect_generation("result-stage") is Ok(None))
    assert_eq(removals.val, 1)
    return
  }
  assert_eq(original.size, 3L)
  for _ in 0..<2 {
    assert_true(writer.cancel() is Err(GenerationMismatch))
    assert_true(writer.cleanup_pending())
    assert_eq(root.inspect_generation("result-stage").unwrap(), Some(original))
    assert_true(root.inspect_generation("answer") is Ok(None))
    assert_eq(removals.val, 0)
  }
  let reader = root.open_reader("result-stage", original).unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"abc")
  reader.finish().unwrap()
}

///|
test "Local filesystem preserves owner identity, seal and cold read through Node primitives" {
  let path = new_root()
  defer remove_root(path)
  let primitives = node_local_filesystem()
  let open_root = () => {
    @filesystem.open_root_in_current_read_context_with_custody(
      path,
      128,
      private_root=true,
      primitives~,
    )
  }
  let root = open_root().unwrap()
  let directory = root.create_directory("results").unwrap()
  let results = root.open_child("results").unwrap()
  let writer = results.create_writer_with_custody("result-stage", 6L).unwrap()
  assert_true(results.create_writer("result-stage", 6L) is Err(Conflict))
  writer.append(b"42\n").unwrap()
  writer.append(b"41\n").unwrap()
  assert_true(writer.append(b"!") is Err(CapacityExceeded))
  let generation = writer.seal("payload").unwrap()
  assert_eq(generation.size, 6L)
  assert_true(results.inspect_generation("result-stage") is Ok(None))
  results.close().unwrap()
  root.close().unwrap()

  let root = open_root().unwrap()
  let results = root.open_child("results").unwrap()
  assert_eq(results.private_ownership().unwrap(), directory)
  let reader = results.open_reader("payload", generation).unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"42\n")
  assert_eq(reader.next(3).unwrap().bytes, b"41\n")
  assert_true(reader.next(3).unwrap().eof)
  reader.finish().unwrap()
  results.reclaim_generation("payload", generation).unwrap()
  results.close().unwrap()
  assert_true(root.remove_directory("results", directory).unwrap())
  root.close().unwrap()
}

///|
test "Local advisory lock returns the original when the physical port is installed" {
  let path = new_root()
  defer remove_root(path)
  let primitives = node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()
  if lock_platform() == "darwin" {
    let first = root
      .acquire_available_lock_with_custody("store.lock")
      .unwrap()
      .unwrap()
    assert_true(
      root.acquire_available_lock_with_custody("store.lock") is Err(_),
    )
    first.close_checked().unwrap()
    let successor = root
      .acquire_available_lock_with_custody("store.lock")
      .unwrap()
      .unwrap()
    successor.close_checked().unwrap()
  }
  let without_port = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives={ ..primitives, open_advisory_lock: None, },
  ).unwrap()
  defer without_port.close().unwrap()
  assert_true(
    without_port.acquire_available_lock_with_custody("store.lock") is Ok(None),
  )
  match without_port.acquire_available_lock_with_custody("../outside") {
    Err(failure) => assert_true(failure.issue() is InvalidName)
    Ok(_) => fail("Invalid advisory lock name was accepted")
  }
  let refused_calls = Ref(0)
  let refused_port = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives={
      ..primitives,
      open_advisory_lock: Some((_, _, _) => {
        refused_calls.val += 1
        Err(UnsupportedTarget)
      }),
    },
  ).unwrap()
  defer refused_port.close().unwrap()
  match refused_port.acquire_available_lock_with_custody("refused.lock") {
    Err(failure) => assert_true(failure.issue() is UnsupportedTarget)
    Ok(_) => fail("A physical lock refusal was accepted without a lock")
  }
  assert_eq(refused_calls.val, 1)
}

///|
test "Node restores private file generations and refuses a changed original descriptor" {
  let path = new_root()
  defer remove_root(path)
  let primitives = node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()
  let file = path + "/fixture-key"
  let writer = (primitives.create_exclusive)(file, 0o600U).unwrap()
  assert_eq((primitives.write_at)(writer, 0L, b"first", 0, 5).unwrap(), 5)
  (primitives.close)(writer).unwrap()
  let original = root
    .adopt_private_file_projection("fixture-key")
    .unwrap()
    .export_original()
    .unwrap()
  assert_true(
    @filesystem.private_file_projection_name_matches(original, "fixture-key"),
  )
  let restored = root.restore_private_file_projection(original).unwrap()
  let reader = restored.open_reader_with_custody().unwrap()
  assert_eq(reader.next(5).unwrap().bytes, b"first")
  restored.check_reader(reader).unwrap()
  reader.finish().unwrap()

  let raced = restored.open_reader_with_custody().unwrap()
  assert_eq(raced.next(5).unwrap().bytes, b"first")
  (primitives.unlink)(file).unwrap()
  let replacement = (primitives.create_exclusive)(file, 0o600U).unwrap()
  assert_eq((primitives.write_at)(replacement, 0L, b"other", 0, 5).unwrap(), 5)
  (primitives.close)(replacement).unwrap()
  assert_true(restored.check_reader(raced) is Err(GenerationMismatch))
  raced.close().unwrap()
  assert_true(
    root.restore_private_file_projection(original) is Err(GenerationMismatch),
  )
}

///|
test "Local replacement uses the live exclusive marker and retains the renamed file" {
  let path = new_root()
  defer remove_root(path)
  let primitives = node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()

  let initial = root.create_file_writer_with_custody("initial", 16L).unwrap()
  initial.append(b"original").unwrap()
  let original = initial.seal_file("target.json").unwrap()
  let observed = root.observe_file("target.json").unwrap()
  let marker = root
    .acquire_exclusive_lock_with_custody("target.json.actql-write.lock")
    .unwrap()
  assert_true(
    root.acquire_exclusive_lock_with_custody("target.json.actql-write.lock")
    is Err(_),
  )

  let wrong = root
    .acquire_exclusive_lock_with_custody("another.json.actql-write.lock")
    .unwrap()
  let staged = root.create_file_writer_with_custody("staged", 16L).unwrap()
  staged.append(b"replacement").unwrap()
  assert_true(
    staged.replace_observed_file(observed, wrong) is Err(GenerationMismatch),
  )
  wrong.close_checked().unwrap()
  assert_eq(
    root.observe_file("target.json").unwrap().generation().unwrap(),
    original,
  )

  let replacement = staged.replace_observed_file(observed, marker).unwrap()
  assert_true(
    staged.replace_observed_file(observed, marker) is Err(WriterClosed),
  )
  staged.cancel().unwrap()
  marker.close_checked().unwrap()
  assert_true(root.inspect_generation("staged") is Ok(None))
  assert_true(
    root.inspect_generation("target.json.actql-write.lock") is Ok(None),
  )
  let reader = root.open_reader("target.json", replacement).unwrap()
  assert_eq(reader.next(16).unwrap().bytes, b"replacement")
  reader.finish().unwrap()
}
