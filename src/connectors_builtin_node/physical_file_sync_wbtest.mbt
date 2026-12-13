///|
test "Node syncs the file and its parent and preserves the original descriptor error" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let path = node_content_path(root, "durable-file")
  let fd = node_content_open(path, "wx", 0o600)
  assert_true(node_write_file_once(fd, b"abcd", 0, 4) is Ok(4))
  node_content_sync(fd)
  node_content_sync_directory(root)
  assert_eq(node_content_mark_at(path).size(), 4L)
  node_content_close(fd)
  guard @node_journal.attempt(() => node_content_sync(fd)) is Err(error) else {
    fail("sync accepted a closed file descriptor")
  }
  assert_eq(node_content_file_error_code(error), Some("EBADF"))
}
