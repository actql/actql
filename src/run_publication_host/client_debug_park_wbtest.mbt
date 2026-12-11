///|
fn debug_park_from_wire(wire : String) -> ClientDebugPark? {
  let node = @source.parse_json(wire, {
    max_input_bytes: 131072,
    max_nodes: 32,
    max_depth: 4,
  }).unwrap()
  let cursor = @decode.admit(node, {
    max_nodes: 32,
    max_depth: 4,
    max_string_bytes: 131072,
    max_total_string_bytes: 131072,
  }).unwrap()
  decode_client_debug_park(cursor)
}

///|
test "Debug park has the approved entry and task byte sizes under the existing row limits" {
  let entry : ClientDebugPark = {
    paused_at: "2099-12-31T23:59:59.998Z",
    expires_at: "2099-12-31T23:59:59.999Z",
    step_id: Some("sha256:" + "a".repeat(64)),
    logical_map_cid: Some("sha256:" + "b".repeat(64)),
    task: None,
  }
  let task : ClientDebugTaskPark = {
    start_revision: 2147483644,
    control_revision: 2147483644,
    committed_generation: 2147483647,
    next_step_id: Some("sha256:" + "c".repeat(64)),
  }
  let run = journal_encoding_original()
  let unparked = client_run_journal_row_body(run).unwrap()
  assert_eq(
    client_run_journal_row_body({ ..run, debug_park: None, }).unwrap(),
    unparked,
  )
  for
    (park, member_bytes) in [
      (entry, 270),
      ({ ..entry, step_id: None, logical_map_cid: None, }, 132),
      ({ ..entry, task: Some(task), }, 460),
      ({ ..entry, task: Some({ ..task, next_step_id: None, }), }, 391),
    ] {
    assert_true(park.valid())
    let writer = @encode.writer(131072, 32, 4)
    write_client_debug_park(writer, park)
    let wire = @encode.finish(writer)
    assert_eq(
      @utf8.encode(wire).length() + ",\"debug_park\":".length(),
      member_bytes,
    )
    assert_true(debug_park_from_wire(wire) == Some(park))
    let body = client_run_journal_row_body({ ..run, debug_park: Some(park), }).unwrap()
    assert_eq(body.length() - unparked.length(), member_bytes)
    let retained = decode_client_run_journal_row(body).unwrap()
    assert_true(retained.debug_park == Some(park))
    assert_eq(
      client_run_journal_row_body({ ..retained, debug_park: None, }).unwrap(),
      unparked,
    )
  }
}

///|
test "Debug park refuses mismatched map and step, reversed times and extra fields" {
  assert_true(
    debug_park_from_wire(
      "{\"expires_at\":\"2099-12-31T23:59:59.999Z\",\"logical_map_cid\":null,\"paused_at\":\"2099-12-31T23:59:59.998Z\",\"step_id\":\"sha256:" +
      "a".repeat(64) +
      "\"}",
    )
    is None,
  )
  assert_true(
    debug_park_from_wire(
      "{\"expires_at\":\"2099-12-31T23:59:59.998Z\",\"logical_map_cid\":null,\"paused_at\":\"2099-12-31T23:59:59.999Z\",\"step_id\":null}",
    )
    is None,
  )
  assert_true(
    debug_park_from_wire(
      "{\"expires_at\":\"2099-12-31T23:59:59.999Z\",\"logical_map_cid\":null,\"paused_at\":\"2099-12-31T23:59:59.998Z\",\"step_id\":null,\"unknown\":null}",
    )
    is None,
  )
}
