///|
#cfg(target="js")
test "Checked Site construction borrows the adopted Runtime Catalog only on its current Read" {
  let connector = "checked_catalog"
  let packaged = @host.client_local_product_assets()
  let authored = large_catalog_environment_wire(
    packaged.environment,
    runtime_catalog_fixture_declaration(connector, 480),
    false,
    false,
  )
  guard @json.parse(authored) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("Expected the fixture Environment identity")
  }
  let wire = @host.admit_client_check_environment_wire(authored, evidence).unwrap()
  let environment = @host.admit_local_relation_check_environment_from_wire(wire).unwrap()
  guard @json.parse(packaged.environment) is Object(packaged_fields) &&
    packaged_fields.get("evidence_bundle_cid")
    is Some(String(packaged_evidence)) else {
    fail("Expected the packaged Environment identity")
  }
  let other_wire = @host.admit_client_check_environment_wire(
    packaged.environment,
    packaged_evidence,
  ).unwrap()
  let other = @host.admit_local_relation_check_environment_from_wire(other_wire).unwrap()
  let declaration = relation_snapshot_fixture_declaration()
  let mapping = linked_effect_fixture_mapping(declaration)
  let mutation = native_local_file_check_environment(environment, [], None, linked=[
    (declaration, [mapping.body]),
  ]).unwrap()
  assert_not_eq(
    @environment.cid(@checked.checking_environment_wire(mutation)),
    evidence,
  )
  let name = "environment.json"
  let body = @utf8.encode(authored)
  let (path, sources, generation) = site_runtime_operator_fixture(
    authored, connector, "{}",
  )
  for fresh in [true, false] {
    with_funded_adoption_settings(path, sources, fresh, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, [(name, body)])
      let runtime = local_runtime_empty(None)
      runtime.ready = true
      defer runtime.close().unwrap()
      let result = journal
        .with_original_read(host => {
          let file = host.session.settings.files
            .iter()
            .find_first(file => file.name == name)
            .unwrap()
          let principal = "operator"
          let connection = "actql-remote-host"
          let scope = journal
            .authority_scope_cid_in_original_read(principal, connection)
            .unwrap()
          let current : NativeLocalRuntimeBinding = {
            current: runtime,
            installed_assets: (
              packaged,
              native_values_work_test_installed_contracts(),
            ),
            files: [file],
            pair: None,
            principal,
            connection,
            scope,
          }
          let check = empty_registered_effect_check(
            environment,
            mutation,
            journal
            .effect_site_read_owner()
            .map(owner => (owner, NoPublishedSites)),
          )
          let source : NativeLocalAdoptedRequestEnvironment = {
            source: Some(sources),
            environment,
            https_sites: None,
            registered_effect: None,
          }
          let projected = { ..source, environment: mutation, }
          let request = { ..projected, registered_effect: Some(check), }
          let same = [source, projected, request].all(context => {
            check.source_for_catalog(context) is Ok(bound) &&
            physical_equal(bound, environment)
          })
          let different = check.source_for_catalog({ ..request, environment, })
            is Err(CustodyLost)
          let missing = journal.adopted_relation_catalog_in_original_read(
              environment,
              Some(current),
            )
            is Err(Journal(AuthorizationDenied))
          host.packaged_runtime = Some(current)
          let recovery = journal.recovered_model_site_descriptions(request)
          let altered = journal.recovered_model_site_descriptions({
            ..request,
            environment: other,
          })
          let bound = check.source_for_catalog(request).unwrap()
          let original = recovery is Ok(None) &&
            journal.selected_catalog_runtime(mutation, Checked(check)) is None &&
            journal.adopted_relation_catalog_in_original_read(
              mutation,
              Some(current),
            )
            is Err(Journal(RuntimeBinding(EnvironmentMismatch))) &&
            altered is Err(CustodyLost) &&
            same &&
            different &&
            journal.adopted_relation_catalog_in_original_read(
              bound,
              journal.selected_catalog_runtime(bound, Checked(check)),
            )
            is Ok(Some(_))
          let mismatched = journal.adopted_relation_catalog_in_original_read(
              other,
              Some(current),
            )
            is Err(Journal(RuntimeBinding(EnvironmentMismatch)))
          let unselected = journal.selected_catalog_runtime(
              other,
              Checked(check),
            )
            is None &&
            journal.adopted_relation_catalog_in_original_read(environment, None)
            is Ok(None)
          let other_scope = { ..current, scope: "foreign-scope", }
          host.packaged_runtime = Some(other_scope)
          let unauthorized = journal.adopted_relation_catalog_in_original_read(
              environment,
              host.packaged_runtime,
            )
            is Err(Journal(AuthorizationDenied))
          host.packaged_runtime = Some({
            ..current,
            files: [
              {
                ..file,
                generation: { ..generation, inode: generation.inode + 1UL, },
              },
            ],
          })
          let replaced = journal.adopted_relation_catalog_in_original_read(
              environment,
              host.packaged_runtime,
            )
            is Err(Journal(AuthorizationDenied))
          host.packaged_runtime = None
          (original, missing, mismatched, unselected, unauthorized, replaced)
        })
        .unwrap()
      assert_eq(result, (true, true, true, true, true, true))
    })
  }
}

///|
#cfg(target="js")
test "published Effect without a Source Site checks the selected Runtime before binding and rejects a replacement" {
  let (path, sources, originals) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  with_funded_adoption_settings(path, { ..sources, originals: [], }, true, (
    journal,
    issue,
  ) => {
    check_funded_adoption_settings_read(journal, issue, originals)
    let assets = @host.client_local_product_assets()
    let contracts = native_values_work_test_installed_contracts()
    let open = () => {
      let runtime = local_runtime_empty(None)
      runtime.assets = Some(assets)
      runtime.installed_contracts = Some(contracts)
      runtime.ready = true
      runtime
    }
    let selected = open()
    defer selected.close().unwrap()
    let other = open()
    defer other.close().unwrap()
    let result = journal
      .with_original_read(host => {
        let select = runtime => {
          host.checked_publication_sites(runtime, None, 1L, (_, _) => false, (
            _,
            _,
          ) => true)
        }
        let check = host.packaged_runtime is None &&
          select(selected) is Ok((NoPublishedSites, _))
        let principal = "operator"
        let connection = "actql-remote-host"
        let scope = journal
          .authority_scope_cid_in_original_read(principal, connection)
          .unwrap()
        host.packaged_runtime = Some({
          current: selected,
          installed_assets: (assets, contracts),
          files: host.session.settings.files,
          pair: None,
          principal,
          connection,
          scope,
        })
        let start = select(selected) is Ok((NoPublishedSites, _))
        let changed = select(other) is Err(CustodyLost)
        host.packaged_runtime = None
        (check, start, changed)
      })
      .unwrap()
    assert_eq(result, (true, true, true))
  })
}
