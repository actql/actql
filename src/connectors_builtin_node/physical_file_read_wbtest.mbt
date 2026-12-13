///|
test "Node Model evidence reads the exact saved file and reports short reads" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let path = node_content_path(root, "physical-read")
  let writer = node_content_open(path, "wx", 0o600)
  defer node_content_close(writer)
  assert_true(node_write_file_once(writer, b"abcd", 0, 4) is Ok(4))
  let reader = node_open_model_evidence_file(path)
  defer node_content_close(reader)
  assert_eq(
    read_model_evidence_file_exact(
      reader,
      4,
      node_model_evidence_file_failure(),
    ),
    b"abcd",
  )

  let short_reader = node_open_model_evidence_file(path)
  defer node_content_close(short_reader)
  let contents = Bytes::make(10, b'\x00')
  assert_true(
    node_read_model_evidence_once(short_reader, contents, 0, 2) is Ok(2),
  )
  assert_true(
    node_read_model_evidence_once(short_reader, contents, 2, 8) is Ok(2),
  )
  assert_true(
    node_read_model_evidence_once(short_reader, contents, 4, 2) is Ok(0),
  )
  assert_eq(contents[:4].to_owned(), b"abcd")
}
