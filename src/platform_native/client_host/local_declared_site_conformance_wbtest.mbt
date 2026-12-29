///|
#cfg(target="js")
async fn check_declared_acquisition(provider : String) -> Unit {
  let (path, opening, custody) = product_staging_test_roots(
    name=provider + "-conformance",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let data =
    #|{"key":["key"],"rows":[{"id":"3","score":"4","key":"c"},{"id":"2","score":"-2","key":"b"},{"id":"1","score":"4","key":"a"},{"id":"4","score":null,"key":"d"}]}
  local_adoption_write(root, "records.json", @utf8.encode(data)).unwrap()
  |> ignore
  let wire =
    #|{"views":[{"resource":"records","resource_kind":"record","data_classification":"internal","schema":{"key":{"type":"string","nullable":false},"id":{"type":"int64","nullable":false},"score":{"type":"int64","nullable":true}},"facts":{"relation_keys":{"candidate_keys":[["key"]]}}}],"query_aliases":[{"name":"fixture.records","resource":"records"}],"data":[{"resource":"records","items_path":["rows"],"key_path":["key"],"primary_identity":"key"}]}
  let catalog = "{\"connections\":{\"fixture\":" + wire + "}}"
  let declared = prepare_local_project_file_declaration(
    "fixture",
    provider,
    catalog,
    wire,
    path + "/records.json",
  ).unwrap()
  let files = native_local_project_file_sources([declared], None)
  defer files.retire()
  let (journal, close, base) = open_conformance_journal(
    path, opening, root, "fixture", "records",
  )
  defer close()
  let environment = files.prepare_check_environment(base).unwrap()
  let (publication, _) = native_local_request_source_publication(
    environment,
    Some(files),
  ).unwrap()
  check_installed_acquisition(
    journal,
    files.site_rows(),
    declared._retained_declaration.views[0].source_ref,
    environment,
    publication,
    "fixture.records",
  )
}

///|
#cfg(target="js")
async test "installed declared JSON answers the common acquisition cases" {
  check_declared_acquisition("local-file")
}

///|
#cfg(target="js")
async test "installed Mock answers the common acquisition cases" {
  check_declared_acquisition("mock")
}
