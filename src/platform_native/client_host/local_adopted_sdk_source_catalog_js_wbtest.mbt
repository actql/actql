///|
#cfg(target="js")
test "the installed Source publication borrows only its current adopted Catalog" {
  let name = "environment.json"
  let connector = "wide_fixture"
  let authored = large_catalog_environment_wire(
    @host.client_local_product_assets().environment,
    runtime_catalog_fixture_declaration(connector, 480),
    false,
    false,
  )
  let environment = adopted_store_registry_fixture_environment(authored)
  let wire = @checked.checking_environment_wire(environment)
  let body = @utf8.encode(authored)
  let limits = @source_publication.publication_catalog_contents_limits
  let registry = @environment.check_contract_registry(wire, limits).unwrap()
  let catalog = @environment.check_catalog_contents(registry, limits).unwrap()
  let (path, sources, _) = site_runtime_operator_fixture(
    authored, connector, "{}",
  )
  let settings = row_source_policy_settings(
    "connector://wide_fixture/records", "operator",
  )
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    check_funded_adoption_settings_read(journal, issue, [(name, body)])
    journal.session.operator_settings = Some(
      (settings, name, @environment.cid(wire)),
    )
    let foreign = adopted_store_registry_fixture_environment(authored)
    let (matched, separate, substituted) = journal
      .with_original_read(host => {
        let file = host.session.settings.files
          .iter()
          .find_first(file => file.name == name)
          .unwrap()
        journal.installed_source_check_wire = Some({
          file,
          wire,
          catalog: Some(catalog),
        })
        let received = journal
          .installed_source_catalog_in_original_read(environment)
          .unwrap()
          .unwrap()
        let (prepared, publication) = native_local_request_source_publication(
          environment,
          None,
          installed=Some(sources),
          journal=Some(journal),
        ).unwrap()
        let matched = physical_equal(catalog, received) &&
          @source_publication.prepared_published_query_environment_publication_matches(
            prepared, environment, publication,
          )
        let separate = journal.installed_source_catalog_in_original_read(
            foreign,
          )
          is Ok(None) &&
          @source_publication.prepare_published_query_environment_with_original_catalog(
            foreign, publication, catalog,
          )
          is Err(Publication)
        journal.installed_source_check_wire = Some({
          file: { ..file, content_cid: "sha256:" + "0".repeat(64), },
          wire,
          catalog: Some(catalog),
        })
        let substituted = native_local_request_source_publication(
            environment,
            None,
            installed=Some(sources),
            journal=Some(journal),
          )
          is Err(Authority(CustodyLost))
        (matched, separate, substituted)
      })
      .unwrap()
    assert_true(matched)
    assert_true(separate)
    assert_true(substituted)
  })
}
