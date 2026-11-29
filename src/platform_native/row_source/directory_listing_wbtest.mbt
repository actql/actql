///|
test "directory listing uses exact terminal and continuation extents for a physical file row" {
  let root = @files.open_root(
    @env.get_env_var("ACTQL_TEST_NATIVE_FILE_OBSERVATION_ROOT").unwrap() +
    "/ordinary",
  ).unwrap()
  let path = "input π.jsonl"
  let file = root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file(path)
    .unwrap()
  let original = file.metadata().unwrap()
  assert_eq(original.size, 3L)
  assert_eq(original.modified_nanoseconds, 125000000)
  let checked = file_listing_test_resource("first", Ref(true))
  guard checked.value is @admitted.Reference(resource) else {
    fail("original resource did not issue")
  }
  let item : NativeDirectoryListingItem = {
    file,
    path,
    resource,
    version: "v1",
    media_type: "application/x-ndjson",
    metadata: (
      original.size,
      @admitted.epoch_parts_timestamp(
        original.modified_seconds,
        original.modified_nanoseconds,
      ).unwrap(),
    ),
  }
  let measure = @encode.measuring_writer(4096, 128, 16)
  emit_native_directory_listing_item(measure, item)
  let (row_bytes, row_nodes, _) = @encode.finish_measurement_usage(measure)
  let (terminal_bytes, terminal_nodes) = native_directory_listing_envelope_extent(
    Some("p9"),
    None,
  )
  let (continued_bytes, continued_nodes) = native_directory_listing_envelope_extent(
    Some("p9"),
    Some("p10"),
  )
  assert_eq(continued_bytes, terminal_bytes + 1)
  assert_eq(continued_nodes, terminal_nodes)
  for next in [None, Some("p10")] {
    let (bytes, nodes) = native_directory_listing_envelope_extent(
      Some("p9"),
      next,
    )
    let output = fn(limit : Int) raise {
      let writer = @encode.writer(limit, nodes + row_nodes, 16)
      @rows.begin_row_file_listing_envelope(writer)
      emit_native_directory_listing_item(writer, item)
      @rows.end_row_file_listing_envelope(writer, Some("p9"), next)
      @encode.finish(writer)
    }
    let wire = output(bytes + row_bytes)
    assert_eq(@utf8.encode(wire).length(), bytes + row_bytes)
    assert_true(wire.contains("\"modified_time\":\"2024-01-01T00:00:00.125Z\""))
    let refusal = try output(bytes + row_bytes - 1) catch {
      @encode.OutputLimit => true
      _ => false
    } noraise {
      _ => false
    }
    assert_true(refusal)
  }
  file.check_current().unwrap()
  root.close().unwrap()
  assert_true(file.check_current() is Err(@files.GenerationMismatch))
}
