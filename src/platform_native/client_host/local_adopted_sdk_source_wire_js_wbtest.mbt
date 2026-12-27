///|
#cfg(target="js")
test "the installed SDK reuses only the current adopted Source wire" {
  let name = "environment.json"
  let connector = "wide_fixture"
  let authored = large_catalog_environment_wire(
    @host.client_local_product_assets().environment,
    runtime_catalog_fixture_declaration(connector, 480),
    false,
    false,
  )
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("Expected the selected Environment CID")
  }
  let body = @utf8.encode(authored)
  assert_true(body.length() > local_runtime_environment_max_bytes)
  let (path, sources, _) = site_runtime_operator_fixture(
    authored, connector, "{}",
  )
  for fresh in [true, false] {
    with_funded_adoption_settings(path, sources, fresh, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, [(name, body)])
      let (original, wire, other_generation, rejected) = journal
        .with_original_read(host => {
          let original = host.session.settings.files
            .iter()
            .find_first(file => file.name == name)
            .unwrap()
          let other_file = host.session.settings.files
            .iter()
            .find_first(file => file.name == "site.json")
            .unwrap()
          let wire = journal
            .read_adopted_check_wire_in_original_read(name, evidence)
            .unwrap()
          let environment = @host.admit_local_relation_check_environment_from_wire(
            wire,
          ).unwrap()
          let rejected = journal.retain_adopted_sdk_site_check_wire_in_original_read(
              environment,
            )
            is Err(CustodyLost)
          (original, wire, other_file.generation, rejected)
        })
        .unwrap()
      assert_true(rejected)
      assert_true(journal.installed_source_check_wire is None)

      // The public SDK regression installs this exact original in its
      // HostInstallation Read. Exercise the later Read's lender here.
      journal.installed_source_check_wire = Some({
        file: original,
        wire,
        catalog: None,
      })
      let reused = journal
        .with_original_read(_ => {
          let borrowed = journal
            .read_adopted_check_wire_in_original_read(name, evidence)
            .unwrap()
          physical_equal(wire, borrowed) &&
          journal.read_adopted_check_wire_in_original_read(
            name,
            "sha256:" + "0".repeat(64),
          )
          is Err(CustodyLost)
        })
        .unwrap()
      assert_true(reused)

      journal.installed_source_check_wire = Some({
        file: { ..original, generation: other_generation, },
        wire,
        catalog: None,
      })
      let changed = journal
        .with_original_read(_ => {
          journal.read_adopted_check_wire_in_original_read(name, evidence)
          is Err(CustodyLost)
        })
        .unwrap()
      assert_true(changed)
    })
  }
}
