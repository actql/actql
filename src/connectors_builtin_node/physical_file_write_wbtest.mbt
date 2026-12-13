///|
extern "js" fn physical_write_test_errno(
  error : @node_journal.HostError,
) -> Int32 = "error => error.errno"

///|
test "Node file write reports the count and raw OS failure" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let path = node_content_path(root, "physical-write")
  let writer = node_content_open(path, "wx", 0o600)
  defer node_content_close(writer)
  assert_true(node_write_file_once(writer, b"!abc?", 1, 3) is Ok(3))
  let reader = node_content_open(path, "r", 0)
  defer node_content_close(reader)
  let contents = Bytes::make(8, b'\x00')
  assert_true(node_read_model_evidence_once(reader, contents, 0, 8) is Ok(3))
  assert_eq(contents[:3].to_owned(), b"abc")
  guard node_write_file_once(reader, b"!abc?", 1, 3) is Err(cause) else {
    fail("a read-only descriptor accepted a write")
  }
  // Node reports the original libuv errno, which is negative on POSIX.
  assert_eq(physical_write_test_errno(cause), -9)
}
