///|
#cfg(target="native")
test "the first Model retention read refuses a noncanonical original without repairing or replacing it" {
  let name = "model-retention-originals"
  let bad = name + "-changed.json"
  let good = name + "-retained.json"
  let files = [bad, good]
  let changed = b"{\"version\":\"actql-installed-local-policy/0.1\",\"name\":\"local-result-retention\"}"
  let wire = "{\"name\":\"local-result-retention\",\"version\":\"actql-installed-local-policy/0.1\"}"
  let root = @filesystem.open_private_root(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap(),
  ).unwrap()
  for i, bytes in [changed, @utf8.encode(wire)] {
    let writer = root.create_writer(files[i] + ".stage", 256L).unwrap()
    writer.append(bytes).unwrap()
    writer.seal(files[i]).unwrap() |> ignore
  }
  root.close().unwrap()
  let limits : @environment.Limits = {
    max_bytes: 8192,
    max_nodes: 128,
    max_depth: 8,
    max_members: 64,
  }
  for existing in [false, true] {
    let host = policy_host_fixture(name, existing~, files~)
    let operations = standalone_journal_access(host.database)
    let reads = {
      ..operations.reads,
      before_metadata_construction: Some((_, _, _) => Ok(())),
    }
    let select = file => {
      read_native_model_http_policy_body(
        host.session.settings,
        None,
        file,
        "retention_contract",
        limits,
        { ..operations, reads, },
      )
    }
    assert_true(select(bad) is Err(CustodyLost))
    assert_true(select("unselected.json") is Err(CustodyLost))
    let selected = select(good).unwrap()
    assert_eq(@publication.captured_effect_dependency_body_json(selected), wire)
    // Independent canonical UTF-8 vector from the retention dependency tests.
    assert_eq(
      @publication.captured_effect_dependency_body_cid(selected),
      "sha256:a8fb82bdb39b1eb3e6871a55d63f3cb554dcc1953e06501bb686fd8ca8f9646a",
    )
    assert_eq(host.selected_configuration(bad).unwrap(), changed)
    host.close().unwrap()
    assert_true(host.selected_configuration(good) is Err(Closed))
  }
}
