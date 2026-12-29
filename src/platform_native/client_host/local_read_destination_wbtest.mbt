///|
fn unsupported_sink_wire() -> String {
  local_read_original_wire.replace_all(
    old="\"sink\":\"stdout\"",
    new="\"sink\":\"material\"",
  )
}

///|
fn[T, E] operator_fixture_ok(value : Result[T, E], phase : String) -> T raise {
  match value {
    Ok(value) => value
    Err(_) => fail("operator fixture: " + phase)
  }
}

///|
test "Native Read accepts stdout and File and rejects unknown or missing destinations" {
  assert_eq(
    admit_native_local_read_selection(local_read_original_wire).unwrap().sink(),
    Stdout,
  )
  let file = admit_native_local_read_selection(
    local_read_original_wire.replace_all(old="stdout", new="file"),
  ).unwrap()
  assert_true(file.sink is File)
  assert_true(
    admit_native_local_read_selection(unsupported_sink_wire())
    is Err(UnsupportedSink),
  )
  for
    spelling in [
      "Material", "table", "File", "client-material", "stdout material",
    ] {
    assert_true(
      admit_native_local_read_selection(
        local_read_original_wire.replace_all(old="stdout", new=spelling),
      )
      is Err(UnsupportedSink),
    )
  }
  for replacement in ["", "\"sink\":null,"] {
    assert_true(
      admit_native_local_read_selection(
        local_read_original_wire.replace_all(
          old="\"sink\":\"stdout\",",
          new=replacement,
        ),
      )
      is Err(InvalidOriginal),
    )
  }
}

///|
#cfg(target="native")
test "Native Read rejects an unsupported sink before evidence or capacity admission" {
  let name = "unsupported-sink-evidence"
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = operator_fixture_ok(@filesystem.open_private_root(root), "root")
  defer parent.close() |> ignore
  let file = name + ".read.json"
  let writer = operator_fixture_ok(
    parent.create_writer(name + ".read.stage", 65536L),
    "writer",
  )
  operator_fixture_ok(
    writer.append(@utf8.encode(unsupported_sink_wire())),
    "append",
  )
  operator_fixture_ok(writer.seal(file), "seal") |> ignore
  let host = policy_host_fixture(name, files=[file])
  defer host.close() |> ignore
  assert_true(
    host.bind_result_read_policy(epoch_test_crypto(), file, "operator", "cli")
    is Err(Selection(UnsupportedSink)),
  )
  let usage = operator_fixture_ok(
    host.database.capacity_usage("client_local_read_evidence"),
    "evidence.capacity",
  )
  assert_eq(usage.reserved_bytes, 0L)
  assert_eq(usage.reserved_objects, 0L)
  assert_true(
    host.database.scan_after("client_local_read_evidence", "")
    is Err(@sqlite.NotFound),
  )
  assert_eq(
    operator_fixture_ok(
      host.database.read("client_local_read_custody", "issued"),
      "evidence.issued",
    ).body,
    b"0",
  )
  operator_fixture_ok(host.close(), "host.close")
  operator_fixture_ok(parent.close(), "root.close")
}
