///|
extern "js" fn snapshot_test_root() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const os = process.getBuiltinModule('node:os');
  #|   return fs.mkdtempSync(path.join(os.tmpdir(), 'actql-snapshot-reader-'));
  #| }

///|
extern "js" fn remove_snapshot_test_root(path : String) -> Unit =
  #| path => process.getBuiltinModule('node:fs').rmSync(path, { recursive: true })

///|
test "rejected snapshot read cannot release a file with an unreturned descriptor" {
  let path = snapshot_test_root()
  defer remove_snapshot_test_root(path)
  let physical = @local_filesystem.node_local_filesystem()
  let descriptor = Ref(None)
  let close_attempts = Ref(0)
  defer (if descriptor.val is Some(opened) {
    (physical.close)(opened).unwrap()
  })
  let primitives : @filesystem.LocalRootPrimitives = {
    ..physical,
    open_read: name => {
      (physical.open_read)(name).map(opened => {
        descriptor.val = Some(opened)
        opened
      })
    },
    descriptor_info: opened => {
      if descriptor.val == Some(opened) {
        Err(GenerationMismatch)
      } else {
        (physical.descriptor_info)(opened)
      }
    },
    close: opened => {
      if descriptor.val == Some(opened) {
        close_attempts.val += 1
        Err(Cleanup("unconfirmed snapshot Reader close"))
      } else {
        (physical.close)(opened)
      }
    },
  }
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  let file = begin_native_retained_task_file_in_root(root, "graph", 3L).unwrap()
  file.append("abc").unwrap()
  file.seal("sha256:" + @sha256.hex(b"abc"), 3).unwrap()
  let generation = file.sealed_generation().unwrap()
  let refused = file.open_reader()
  assert_true(descriptor.val is Some(_))
  assert_eq(close_attempts.val, 1)
  assert_true(file.reclaim_readers() is Err(Filesystem(@filesystem.Cleanup(_))))
  assert_true(file.release() is Err(Filesystem(@filesystem.Cleanup(_))))
  assert_false(file.release_confirmed())
  assert_true(root.verify_generation("output-graph", generation))
  assert_true(refused is Err(Filesystem(@filesystem.GenerationMismatch)))
  root.close().unwrap()
}

///|
test "retained output reads and reclaims only the original file after replacement" {
  let path = snapshot_test_root()
  defer remove_snapshot_test_root(path)
  let primitives = @local_filesystem.node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()
  let rows = "[[2,\"猫\"],[1,null],[2,\"猫\"]]"
  let bytes = @utf8.encode(rows)
  let count = bytes.length()
  let file = begin_native_retained_task_file_in_root(
    root,
    "rows",
    count.to_int64(),
  ).unwrap()
  file.append(rows).unwrap()
  file.seal("sha256:" + @sha256.hex(bytes), count).unwrap()
  let original = file.sealed_generation().unwrap()
  let name = path + "/" + file.name
  let held = path + "/held"
  let first = file.open_reader().unwrap()
  (primitives.rename)(name, held).unwrap()
  let replacement = root.create_writer("other", count.to_int64()).unwrap()
  replacement.append(bytes).unwrap()
  let other = replacement.seal(file.name).unwrap()
  assert_true(original.inode != other.inode)
  assert_false(file.available())
  assert_true(file.open_reader() is Err(InvalidState))
  assert_true(file.release() is Err(InvalidState))
  assert_eq(first.next(count).unwrap().bytes, bytes)
  assert_true(first.next(1).unwrap().eof)
  first.finish().unwrap()
  assert_true(file.release() is Err(Filesystem(@filesystem.GenerationMismatch)))
  assert_false(file.release_confirmed())
  assert_true(root.verify_generation(file.name, other))
  assert_true(root.verify_generation("held", original))
  (primitives.rename)(name, path + "/foreign").unwrap()
  (primitives.rename)(held, name).unwrap()
  let fresh = file.open_reader().unwrap()
  assert_eq(fresh.next(count).unwrap().bytes, bytes)
  assert_true(fresh.next(1).unwrap().eof)
  fresh.finish().unwrap()
  file.stop_use()
  file.release().unwrap()
  assert_true(file.release_confirmed())
  assert_true(root.inspect_generation(file.name) is Ok(None))
  assert_true(root.verify_generation("foreign", other))
  (primitives.rename)(path + "/foreign", name).unwrap()
  replacement.cancel().unwrap()
}

///|
test "unreported retained output returns only the stopped writer's original stage" {
  let path = snapshot_test_root()
  defer remove_snapshot_test_root(path)
  let primitives = @local_filesystem.node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()
  let file = begin_native_retained_task_file_in_root(root, "copy", 3L).unwrap()
  file.append("abc").unwrap()
  let stage = "stage-copy"
  let original = root.inspect_generation(stage).unwrap().unwrap()
  file.stop_use()
  assert_true(file.open_reader() is Err(InvalidState))
  assert_true(file.sealed_content() is None)
  (primitives.rename)(path + "/" + stage, path + "/held").unwrap()
  let replacement = root.create_writer("other", 3L).unwrap()
  replacement.append(b"abc").unwrap()
  let other = replacement.seal(stage).unwrap()
  assert_true(original.inode != other.inode)
  assert_true(file.release() is Err(Filesystem(@filesystem.GenerationMismatch)))
  assert_false(file.release_confirmed())
  assert_true(root.verify_generation(stage, other))
  assert_true(root.verify_generation("held", original))
  replacement.cancel().unwrap()
  (primitives.rename)(path + "/held", path + "/" + stage).unwrap()
  file.release().unwrap()
  file.release().unwrap()
  assert_true(file.release_confirmed())
  assert_true(root.inspect_generation(stage) is Ok(None))
  assert_true(root.inspect_generation(file.name) is Ok(None))
}
