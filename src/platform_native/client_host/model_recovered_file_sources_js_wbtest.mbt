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
