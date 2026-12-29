///|
test "saved Model Project selection wins over an installed File source" {
  let project = "sha256:" + "1".repeat(64)
  let installed_reads = Ref(0)
  let selected : Result[String, NativeInstalledWholeModelResumeIssue] = select_native_recovered_model_source(
    Some(project),
    cid => Ok(cid),
    () => {
      installed_reads.val += 1
      Ok("installed-file")
    },
  )
  assert_true(selected is Ok(cid) && cid == project)
  assert_eq(installed_reads.val, 0)
}

///|
test "saved Model Project refusal cannot open an installed File source" {
  let installed_reads = Ref(0)
  fn read_installed() -> Result[String, NativeInstalledWholeModelResumeIssue] {
    installed_reads.val += 1
    Ok("installed-file")
  }
  let refused : Result[String, NativeInstalledWholeModelResumeIssue] = select_native_recovered_model_source(
    Some("sha256:" + "1".repeat(64)),
    _ => Err(WholeModelFile(RecoveredFilePreparation(Authority(CustodyLost)))),
    read_installed,
  )
  assert_true(
    refused
    is Err(WholeModelFile(RecoveredFilePreparation(Authority(CustodyLost)))),
  )
  assert_eq(installed_reads.val, 0)

  assert_true(
    select_native_recovered_model_source(
      None,
      _ => Ok("project"),
      read_installed,
    )
    is Ok("installed-file"),
  )
  assert_eq(installed_reads.val, 1)
}

///|
test "saved Effect Model Query holdings keep the original Run and occurrence" {
  let definition = "sha256:" + "1".repeat(64)
  let requirement = "sha256:" + "2".repeat(64)
  let body = (index, rows) => {
    @utf8.encode(
      (
        $|{"binding":"\{definition}/\{index}","completed_at":"2026-12-28T00:00:01.000Z","descriptor":"original descriptor","input_logical":"original logical","requirement_cid":"\{requirement}","rows":\{rows},"source_evidence":"original Source evidence","started_at":"2026-12-28T00:00:00.000Z","version":"actql-model-query-source-capture/0.1"}
      ),
    )
  }
  let first = body(
    0,
    (
      #|["first"]
    ),
  )
  let second = body(
    1,
    (
      #|["second"]
    ),
  )
  let fund = (bytes, nodes, depth) => bytes > 0 && nodes > 0 && depth == 2
  let left = read_waiting_effect_query_source(first, definition + "/0", 1, fund).unwrap()
  let right = read_waiting_effect_query_source(
    second,
    definition + "/1",
    1,
    fund,
  ).unwrap()
  assert_eq(left.binding, definition + "/0")
  assert_eq(left.requirement_cid, requirement)
  assert_eq(left.rows, ["first"])
  assert_eq(right.rows, ["second"])
  assert_eq(right.descriptor, "original descriptor")
  assert_eq(right.logical, "original logical")
  assert_eq(right.evidence, "original Source evidence")
  assert_eq(right.started, "2026-12-28T00:00:00.000Z")
  assert_eq(right.completed, "2026-12-28T00:00:01.000Z")
  assert_true(
    read_waiting_effect_query_source(second, definition + "/0", 1, fund)
    is Err(CustodyLost),
  )
  assert_true(
    read_waiting_effect_query_source(
      first,
      "sha256:" + "3".repeat(64) + "/0",
      1,
      fund,
    )
    is Err(CustodyLost),
  )
  assert_true(
    read_waiting_effect_query_source(first, definition + "/0", 1, (_, _, _) => {
      false
    })
    is Err(CapacityExceeded),
  )
  assert_true(
    read_waiting_effect_query_source(
      body(0, "[42]"),
      definition + "/0",
      1,
      fund,
    )
    is Err(CustodyLost),
  )
}

///|
#cfg(target="js")
test "saved Model borrows only the single HTTPS Site of the adopted operator Read" {
  let (path, sources, originals) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  let environment = source_policy_environment()
  let first = sources.originals[0]
  guard first.profile is SiteProfile(site) else { fail("expected Site") }
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    check_funded_adoption_settings_read(journal, issue, originals)
    let (admitted, duplicate, changed, pair_current, pair_changed) = journal
      .with_original_read(_ => {
        let operator = journal.adopted_operator_https_source_in_original_read(
          sources, "operator", environment,
        )
        let select = () => {
          journal.adopted_model_source_in_original_read("operator")
        }
        let admitted = journal.adopted_sdk_source_in_original_read() is Ok(None) &&
          operator
          is Ok(Some({ source: Some(original), https_sites: Some([_]), .. })) &&
          select() is Ok(Some(borrowed)) &&
          physical_equal(original, borrowed)
        sources.originals.push(first)
        // Keep the selected primary unchanged; only the second adopted
        // document differs. No continuation may borrow this pair.
        sources.originals[1] = NativeLocalSourceInstallation::from_site({
          ..site,
          name: "site.json",
          body: b"{}",
        })
        let pair_current = journal.read_adopted_source_material(
          sources, "operator", false,
        )
        sources.originals[1] = NativeLocalSourceInstallation::from_site({
          ..site,
          name: "site.json",
          body: b"{ }",
        })
        let pair_changed = journal.read_adopted_source_material(
          sources, "operator", false,
        )
        sources.originals[1] = first
        let duplicate = select()
        ignore(sources.originals.pop())
        sources.originals[0] = NativeLocalSourceInstallation::from_site({
          ..site,
          body: b"{}",
        })
        let changed = select()
        sources.originals[0] = first
        (admitted, duplicate, changed, pair_current, pair_changed)
      })
      .unwrap()
    assert_true(admitted)
    assert_true(pair_current is Ok(None))
    assert_true(pair_changed is Err(SourceChanged))
    assert_true(duplicate is Ok(None))
    assert_true(changed is Err(SourceChanged))
  })
}

///|
test "saved Model listing lends only its original Project View reference scope" {
  let original = @host.admit_client_project_connections(
      (
        #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data"}}}
      ),
    )
    .unwrap()
    .local_files(0, 100, 2)
    .unwrap()
  let issue = root => {
    original
    .prepare_catalog_specification(root, project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  }
  let catalog = issue("/project/data")
  let other = issue("/other-project/data")
  let same_cid_foreign_catalog = issue("/project/data")
  let expected_scope = "sha256:" + "2".repeat(64)
  let recovered : NativeRecoveredProjectListings = {
    selection: "sha256:" + "1".repeat(64),
    catalogs: [{ catalog, content_version: false, }],
  }
  let declaration = catalog.declaration
  let listing = declaration.views
    .iter()
    .find_first(view => view.resource == "files")
    .unwrap()
  let contents = declaration.views
    .iter()
    .find_first(view => view.resource == "contents")
    .unwrap()
  let selected = recovered
    .reference_scope(
      declaration,
      listing.source_ref,
      listing.view_cid,
      expected_scope,
    )
    .unwrap()
  assert_eq(selected.authority_scope_cid, expected_scope)
  assert_eq(selected.provider_identity_cid, catalog.scope_cid)
  assert_eq(selected.boundary_cid, catalog.scope_cid)
  assert_eq(selected.resource_kind, "file")
  assert_true(
    recovered.reference_scope(
      declaration,
      listing.source_ref,
      contents.view_cid,
      expected_scope,
    )
    is None,
  )
  assert_true(
    recovered.reference_scope(
      declaration,
      contents.source_ref,
      contents.view_cid,
      expected_scope,
    )
    is None,
  )
  for foreign in [other, same_cid_foreign_catalog] {
    assert_true(
      recovered.reference_scope(
        foreign.declaration,
        listing.source_ref,
        listing.view_cid,
        expected_scope,
      )
      is None,
    )
  }
}
