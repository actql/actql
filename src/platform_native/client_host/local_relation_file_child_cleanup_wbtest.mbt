///|
#cfg(target="js")
test "managed File Work sweeps the newest failed acquisition before its siblings" {
  let directory = create_epoch_test_directory()
  let primitives = @node_filesystem.node_local_filesystem()
  let name = "shared-source.json"
  assert_true(create_epoch_test_database_file(directory + "/" + name))
  let opens = Ref(0)
  let closes = Ref(0)
  let filesystem : @filesystem.LocalRootPrimitives = {
    ..primitives,
    open_read: path => {
      (primitives.open_read)(path).map(fd => {
        opens.val += 1
        fd
      })
    },
    close: fd => (primitives.close)(fd).map(_ => closes.val += 1),
  }
  let open = () => {
    let root = @filesystem.open_root_in_current_read_context_with_custody(
      directory,
      128,
      primitives=filesystem,
    ).unwrap()
    let generation = root.inspect_file_generation(name).unwrap().unwrap()
    let reader = root.open_file_reader_with_custody(name, generation).unwrap()
    (root, reader)
  }
  let (left_root, left) = open()
  let (right_root, right) = open()
  let (failed_root, failed) = open()
  let attempts : Array[String] = []
  let permit_right = Ref(false)
  let permit_failed = Ref(false)
  let held : Array[() -> Bool] = [
    () => {
      attempts.push("left")
      left.close() is Ok(_) && left_root.close() is Ok(_)
    },
    () => {
      attempts.push("right")
      permit_right.val && right.close() is Ok(_) && right_root.close() is Ok(_)
    },
    () => {
      attempts.push("failed")
      // The newest acquisition kept its original Reader after failing.
      permit_failed.val &&
      failed.close() is Ok(_) &&
      failed_root.close() is Ok(_)
    },
  ]
  assert_eq(opens.val, 3)
  assert_false(close_managed_file_children(held))
  assert_eq(attempts, ["failed", "right", "left"])
  assert_eq(closes.val, 1)
  assert_true(left_root.require_current_original_read() is Err(_))
  assert_true(right_root.require_current_original_read() is Ok(_))
  assert_true(failed_root.require_current_original_read() is Ok(_))
  assert_eq(held.length(), 2)

  permit_failed.val = true
  assert_false(close_managed_file_children(held))
  assert_eq(attempts, ["failed", "right", "left", "failed", "right"])
  assert_eq(closes.val, 2)
  assert_true(failed_root.require_current_original_read() is Err(_))
  assert_true(right_root.require_current_original_read() is Ok(_))

  permit_right.val = true
  assert_true(close_managed_file_children(held))
  assert_true(close_managed_file_children(held))
  assert_eq(attempts, ["failed", "right", "left", "failed", "right", "right"])
  assert_eq(opens.val, 3)
  assert_eq(closes.val, 3)
  assert_true(right_root.require_current_original_read() is Err(_))
}
