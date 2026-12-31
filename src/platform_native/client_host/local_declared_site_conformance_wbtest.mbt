///|
#cfg(target="js")
fn conformance_declared_records(
  path : String,
  provider : String,
  classification~ : String = "internal",
) -> LocalProjectMockSourceDeclaration {
  let wire =
    #|{"views":[{"resource":"records","resource_kind":"record","data_classification":"internal","schema":{"key":{"type":"string","nullable":false},"id":{"type":"int64","nullable":false},"score":{"type":"int64","nullable":true}},"facts":{"relation_keys":{"candidate_keys":[["key"]]}}}],"query_aliases":[{"name":"fixture.records","resource":"records"}],"data":[{"resource":"records","items_path":["rows"],"key_path":["key"],"primary_identity":"key"}]}
  let wire = wire.replace(
    old="\"internal\"",
    new=Json::string(classification).stringify(),
  )
  let catalog = "{\"connections\":{\"fixture\":" + wire + "}}"
  prepare_local_project_file_declaration(
    "fixture",
    provider,
    catalog,
    wire,
    path + "/records.json",
  ).unwrap()
}

///|
#cfg(target="js")
test "reused File declaration keeps its original reader and adopted Model binding" {
  let (path, _, _) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  let seed = conformance_declared_records(path, "local-file")
  let installation = model_conformance_file_installation(
    seed,
    "declared.json",
    "fixture",
    path + "/records.json",
  )
  let original = installation.declared_file().unwrap()
  let (connections, catalog, data) = original.material
  let root = open_private_host_test_root(path~)
  local_adoption_write(root, original.name, original.body).unwrap() |> ignore
  root.close().unwrap()
  let adopted : NativeLocalInstalledSources = {
    originals: [installation],
    row_read_bindings: None,
  }
  let declarations = []
  prepare_native_local_mock_project_sources(
    connections, catalog, data, declarations,
  ).unwrap()
  let files = native_local_project_file_sources(declarations, None)
  let declaration = declarations[0]
  let view = declaration._retained_declaration.views[0]
  let select = () => {
    NativeLocalFileRun::new()
    .input_catalog(Some(files), None, Some(adopted))
    .resolve(view.source_ref, view.view_cid)
  }
  with_funded_adoption_settings(
    path,
    adopted,
    true,
    (journal, issue) => {
      assert_true(issue is None)
      let (before, locator, changed, after_refusal, admitted, selection) = journal
        .with_original_read(_ => {
          let before = select()
          let locator = journal.bind_reused_file_source_in_original_read(
            original,
            (connections, catalog, data + "-foreign"),
            files,
          )
          let changed = journal.bind_reused_file_source_in_original_read(
            { ..original, body: b"{}", },
            original.material,
            files,
          )
          let after_refusal = select()
          let admitted = journal.bind_reused_file_source_in_original_read(
            original,
            original.material,
            files,
          )
          (before, locator, changed, after_refusal, admitted, select())
        })
        .unwrap()
      assert_true(before is Some({ position: MissingOriginal, .. }))
      assert_false(locator)
      assert_false(changed)
      assert_true(after_refusal is Some({ position: MissingOriginal, .. }))
      assert_true(admitted)
      guard selection is Some({ position: Selected(0, selected), .. }) else {
        fail("expected the adopted configuration at the original position")
      }
      assert_eq(
        selected.original_configuration(),
        (original.name, original.body),
      )
      assert_true(physical_equal(files.declarations[0], declaration))
    },
    additional_names=[original.name],
  )
}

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
  let declared = conformance_declared_records(path, provider)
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

///|
#cfg(target="js")
async test "declared ordered Whole and Query share the retained document and physical transfer bound" {
  for count in [1, 4, 101, 4097] {
    check_ordered_document_size(count)
  }
}

///|
#cfg(target="js")
async fn check_ordered_document_size(count : Int32) -> Unit {
  let (path, opening, custody) = product_staging_test_roots(
    name="ordered-rows-" + count.to_string(),
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let records = Array::makei(count, i => {
    (
      $|{"key":"same","id":"\{i}","score":"\{i}"}
    )
  })
  let data = @utf8.encode(
    "{\"key\":[\"key\",\"id\"],\"rows\":[" + records.join(",") + "]}",
  )
  local_adoption_write(root, "records.json", data).unwrap() |> ignore
  let wire =
    #|{"views":[{"resource":"records","resource_kind":"record","data_classification":"internal","schema":{"key":{"type":"string","nullable":false},"id":{"type":"int64","nullable":false},"score":{"type":"int64","nullable":true}},"facts":{"relation_keys":{"candidate_keys":[["key","id"]]}}}],"query_aliases":[{"name":"fixture.records","resource":"records"}],"data":[{"resource":"records","items_path":["rows"],"key_path":["key"],"primary_identity":{"kind":"tuple","fields":["key","id"]}}]}
  let declared = prepare_local_project_file_declaration(
    "fixture",
    "local-file",
    "{\"connections\":{\"fixture\":" + wire + "}}",
    wire,
    path + "/records.json",
    fund_ordered=Some(_ => true),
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
  let site = files.site_rows()
  let sql = "SELECT score FROM fixture.records"
  let filtered = sql + " WHERE score >= 0"
  for index, query in [filtered, sql] {
    let short = installed_acquisition_rows(
      journal,
      site,
      environment,
      publication,
      query,
      index,
      transfer=Some(data.length().to_int64() - 1L),
      whole=index == 1,
    )
    assert_true(
      short is Err((SiteReadFailure(FileReadLimit(TransferLimit)), _)),
    )
    let rows = installed_acquisition_rows(
      journal,
      site,
      environment,
      publication,
      query,
      index + 2,
      whole=index == 1,
    ).unwrap()
    assert_eq(rows.length(), count)
    for i, row in rows {
      assert_eq(row, "{\"score\":\"" + i.to_string() + "\"}")
    }
  }
}

///|
#cfg(target="js")
async test "declared File checks cancellation and authority before the next chunk and retains filesystem failure" {
  let (path, opening, custody) = product_staging_test_roots(name="file-chunk")
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let name = "records.json"
  let data = @utf8.encode(
    "{\"key\":[\"key\"],\"rows\":[{\"key\":\"a\",\"score\":\"1\"}]}" +
    " ".repeat(25000),
  )
  local_adoption_write(root, name, data).unwrap() |> ignore
  let wire =
    #|{"views":[{"resource":"records","resource_kind":"record","data_classification":"internal","schema":{"key":{"type":"string","nullable":false},"score":{"type":"int64","nullable":false}},"facts":{"relation_keys":{"candidate_keys":[["key"]]}}}],"query_aliases":[{"name":"fixture.records","resource":"records"}],"data":[{"resource":"records","items_path":["rows"],"key_path":["key"],"primary_identity":"key"}]}
  let declared = prepare_local_project_file_declaration(
    "fixture",
    "local-file",
    "{\"connections\":{\"fixture\":" + wire + "}}",
    wire,
    path + "/" + name,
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
  let site = files.site_rows()
  let other = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  defer other.close().unwrap()
  for index, mode in ["cancel", "revoked", "replaced", "replaced-revoked"] {
    let checks = Ref(0)
    let interrupted = {
      ..site,
      describe: source => {
        (site.describe)(source).map(profile => {
          let file = profile.file_geometry.unwrap()
          {
            ..profile,
            installation: None,
            http_reader: None,
            file_geometry: Some({
              ..file,
              read: async fn(input) noraise {
                (file.read)({
                  ..input,
                  live: () => {
                    checks.val += 1
                    if checks.val == 2 &&
                      (mode == "replaced" || mode == "replaced-revoked") {
                      let generation = other
                        .inspect_file_generation(name)
                        .unwrap()
                        .unwrap()
                      other.reclaim_file_generation(name, generation).unwrap()
                      local_adoption_write(other, name, data).unwrap() |> ignore
                    }
                    (input.live)() && !(mode == "cancel" && checks.val >= 2)
                  },
                  current: () => {
                    (input.current)() &&
                    !((mode == "revoked" || mode == "replaced-revoked") &&
                    checks.val >= 2)
                  },
                })
              },
            }),
          }
        })
      },
    }
    let result = installed_acquisition_rows(
      journal, interrupted, environment, publication, "SELECT score FROM fixture.records WHERE score > 0",
      index,
    )
    assert_true(checks.val >= 2)
    if mode == "replaced" {
      assert_true(result is Err((_, Some(FileFilesystem(GenerationMismatch)))))
    } else {
      assert_true(result is Err((_, Some(SourceUnavailable))))
      assert_eq(checks.val, 3)
    }
  }
}
