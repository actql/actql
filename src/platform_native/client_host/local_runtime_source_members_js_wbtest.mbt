///|
#cfg(target="js")
test "Runtime Source comparison borrows declarations and rejects the same missing Site on cold replay" {
  let packaged = @host.client_local_product_assets().environment
  let view =
    #|{"connector_id":"runtime-source","contract_cid":"view-original","view_id":"orders"}
  let snapshot =
    #|{"source_ref":"connector://runtime-source/rows#orders","source_contract_cid":"source-original","source_view_contract_cid":"view-original","read_mode":"snapshot"}
  let catalog = "{\"connector_id\":\"runtime-source\",\"connector_version\":\"fixture/0.1\",\"commands\":[],\"source_views\":[" +
    view +
    "],\"contracts\":[]}"
  let manifest =
    #|"connector_manifest":{"version":"actql-connectors/0.1","connectors":[{"connector":"fixture","connector_id":"runtime-source","connector_version":"fixture/0.1"}]}
  let authored = runtime_operator_fixture(
    "{" +
    manifest +
    "," +
    packaged
    .exact_view(start=1)
    .to_owned()
    .replace(
      old="\"schema_snapshots\":[]",
      new="\"schema_snapshots\":[" + snapshot + "]",
    )
    .replace(
      old="\"connector_capabilities\":[]",
      new="\"connector_capabilities\":[" + snapshot + "]",
    )
    .replace(old="\"source_views\":[]", new="\"source_views\":[" + view + "]")
    .replace(
      old="\"connector_catalogs\":[]",
      new="\"connector_catalogs\":[" + catalog + "]",
    ),
  )
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Expected original evidence")
  }
  let wire = @host.admit_client_check_environment_wire(authored, cid).unwrap()
  let bytes = @utf8.encode(authored).length()
  let (path, sources, _) = funded_adoption_settings_fixture()
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    assert_true(issue is None)
    for admitted in [Some(wire), None] {
      let result = journal
        .with_original_read(_ => {
          journal.with_original_journal_queries((_, queries) => {
            let operations = queries.operation_access()
            let positive = local_runtime_configured_site_projection(
              authored,
              bytes,
              admitted,
              packaged,
              operations,
              None,
              false,
              [],
              ["runtime-source"],
            )
            let refused = local_runtime_configured_site_projection(
              authored,
              bytes,
              admitted,
              packaged,
              operations,
              None,
              false,
              [],
              ["foreign-source"],
            )
            Ok((positive is Ok(true), refused is Ok(false)))
          })
        })
        .bind(result => result)
      assert_true(result is Ok((true, true)))
    }
  })
}

///|
#cfg(target="js")
test "adopted Check Environment geometry uses the original input instead of a fixed inventory ceiling" {
  let original = "{\"items\":[" +
    "0,".repeat(400001) +
    "0],\"padding\":\"" +
    "x".repeat(3200000) +
    "\"}"
  let bytes = @utf8.encode(original)
  let limits = @host.client_check_environment_wire_limits(bytes.length())
  assert_true(bytes.length() > 4000000)
  guard local_runtime_source_wire_read_geometry(bytes, original)
    is Some(geometry) else {
    fail("The selected original must provide the wire geometry")
  }
  assert_eq(geometry.bytes, limits.max_bytes)
  assert_true(geometry.nodes > 400000 && geometry.nodes <= limits.max_nodes)
}

///|
#cfg(target="js")
test "borrowed and replayed Runtime Source members ask for the same additional reservation" {
  let packaged = @host.client_local_product_assets().environment
  guard @json.parse(packaged) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(packaged_cid)) else {
    fail("Expected packaged evidence")
  }
  let evidence = "\"evidence_bundle_cid\":\""
  let old_identity = evidence + packaged_cid + "\","
  let snapshot_prefix = "{\"source_ref\":\"original\",\"values\":"
  let byte_padding = (
      local_runtime_environment_max_bytes - snapshot_prefix.length() - 3
    ) /
    2
  let byte_boundary = snapshot_prefix +
    "\"" +
    "é".repeat(byte_padding) +
    "x".repeat(
      (local_runtime_environment_max_bytes - snapshot_prefix.length() - 3) % 2,
    )
  let node_values = local_runtime_environment_max_nodes - 4
  for
    (original_member, fits) in [
      (byte_boundary + "\"}", true),
      (byte_boundary + "x\"}", false),
      (snapshot_prefix + "[" + "0,".repeat(node_values) + "0]}", true),
      (snapshot_prefix + "[" + "0,".repeat(node_values + 1) + "0]}", false),
    ] {
    let body = packaged
      .replace(old=old_identity, new="")
      .replace(
        old="\"schema_snapshots\":[]",
        new="\"schema_snapshots\":[" + original_member + "]",
      )
    let cid = "sha256:" + @sha.hex(@utf8.encode(body))
    let authored = body.replace(
      old="\"host_policy_profile\":",
      new=evidence + cid + "\",\"host_policy_profile\":",
    )
    let wire = @host.admit_client_check_environment_wire(authored, cid).unwrap()
    let borrow_quote : Ref[(Int32, Int32)?] = Ref(None)
    let replay_quote : Ref[(Int32, Int32)?] = Ref(None)
    let borrowed = local_runtime_source_wire_members(wire, "schema_snapshots", limits => {
      borrow_quote.val = Some((limits.max_bytes, limits.max_nodes))
      true
    }).unwrap()
    assert_eq(borrowed.length(), 1)
    let limits = local_runtime_source_wire_limits(
      @utf8.encode(authored).length(),
    )
    let projection = local_runtime_source_replay_projection(
      authored,
      PreserveModels,
      false,
      limits,
      limits => {
        replay_quote.val = Some((limits.max_bytes, limits.max_nodes))
        true
      },
    )
    let replayed = (projection.entries)("schema_snapshots").unwrap()
    assert_eq(
      replayed.map(entry => entry.identity),
      borrowed.map(entry => entry.identity),
    )
    assert_eq(borrow_quote.val, replay_quote.val)
    assert_eq(borrow_quote.val is None, fits)
  }
}
