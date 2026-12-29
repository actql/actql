///|
#cfg(target="js")
async test "installed project CSV answers the common acquisition cases" {
  let (path, opening, custody) = product_staging_test_roots(
    name="csv-conformance",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  root.create_directory("data").unwrap() |> ignore
  let data = root.open_child("data").unwrap()
  local_adoption_write(data, "records.csv", b"id,score\n3,4\n2,-2\n1,4\n").unwrap()
  |> ignore
  data.close().unwrap()
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64","score":"int64"},"key":["id"]}}}}}
  let catalog = @host.admit_client_project_connections(connections)
    .unwrap()
    .local_files(0, project_file_listing_limits.max_path_bytes, 32)
    .unwrap()
    .prepare_catalog_specification(path + "/data", project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  let view = catalog.declaration.views
    .iter()
    .find_first(v => v.resource == "records")
    .unwrap()
  let (journal, close, base) = open_conformance_journal(
    path, opening, root, "local", "records",
  )
  defer close()
  let (site, check) = journal
    .with_original_read(host => {
      let account = journal.configuration_in_original_read().unwrap()
      let check = @host.prepare_funded_client_project_local_file_check(
        base,
        [catalog],
        account,
        "operator",
        units => journal.fund_project_read_construction(units, true),
        _ => (),
      ).unwrap()
      (
        native_project_csv_sources(
          journal,
          {
            check,
            catalogs: [{ catalog, content_version: false, }],
            account,
            standard_account: None,
          },
          "operator",
          host.session.root_primitives,
        ),
        check,
      )
    })
    .unwrap()
  check_installed_acquisition(
    journal,
    site,
    view.source_ref,
    check.environment,
    check.prepared,
    "local.records",
    nullable=false,
  )
}
