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
