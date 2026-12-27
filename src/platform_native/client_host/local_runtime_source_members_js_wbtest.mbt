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
