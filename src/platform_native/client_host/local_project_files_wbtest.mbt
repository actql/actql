///|
test "Project file Media Type uses the last path suffix" {
  let cases = [
    ("a.txt", "text/plain"),
    ("docs/readme.MD", "text/markdown"),
    ("a.csv", "text/csv"),
    ("a.json", "application/json"),
    ("rows.JSONL", "application/x-ndjson"),
    ("a.pdf", "application/pdf"),
    ("a.PNG", "image/png"),
    ("a.jpg", "image/jpeg"),
    ("photo.jpeg", "image/jpeg"),
    ("a.xml", "application/xml"),
    ("txt", "application/octet-stream"),
    ("directory.json/file", "application/octet-stream"),
    ("file.constructor", "application/octet-stream"),
    ("__proto__", "application/octet-stream"),
    ("file.", "application/octet-stream"),
    ("a.unknown", "application/octet-stream"),
  ]
  for case in cases {
    assert_eq(project_file_media_type(case.0), case.1)
  }
}

///|
test "a source-free Model claim retains the Project File declaration in its environment" {
  let authored =
    #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"../data","tables":{"events":{"format":"csv","path":"events.csv","key":["id"],"columns":{"id":"int64","name":"string"}}}}}}
  let catalog = @host.admit_client_project_connections(authored)
    .unwrap()
    .funded_local_files(
      0,
      project_file_listing_limits.max_path_bytes,
      32,
      _ => Ok(()),
      issue => issue,
    )
    .unwrap()
    .prepare_catalog_specification("/project/data", project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  let wire = @host.client_local_product_assets().environment
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Original Product Check Environment")
  }
  let base = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let account = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"numeric-operator","entries":[{"entry_id":"ph1-file","outcome":"allow","principal":{"any_of":["numeric-operator"]},"connection":{"any_of":["local"]},"resource":{"any_of":["files"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let declaration = () => {
    @host.prepare_funded_client_project_local_file_check(
      base,
      [catalog],
      account,
      "numeric-operator",
      _ => Ok(()),
      issue => issue,
    ).unwrap().environment
  }
  let binding = environment => {
    @host.client_checkpoint_installation_resume_binding({
      owner_principal: "numeric-operator",
      account_id: Some(account.account_id()),
      configuration_cid: Some(account.configuration_cid()),
      source_configuration_cid: None,
      effect_target: None,
      effect_targets: None,
      sources: None,
      site_key: "actql-remote-host",
      realization_key: "source-free-values",
      environment_cid: @checked.checking_environment_cid(environment),
      authority_scope_cid: "sha256:" + "a".repeat(64),
    }).unwrap()
  }
  let original = binding(declaration())
  let without_project = binding(base)
  assert_eq(
    original.authorization_context_cid,
    without_project.authorization_context_cid,
  )
  assert_not_eq(
    original.environment_binding_cid,
    without_project.environment_binding_cid,
  )
  let pending : @checkpoint.ResumeIntentView = {
    state: ResumePending,
    generation: 0L,
    claimant: "",
    lease_expires_ms: 0L,
  }
  let claim = current => {
    @checkpoint.decide_resume_claim(
      pending, "worker", 1000L, 500L, original, current,
    )
  }
  assert_true(claim(without_project) is Ok(ClaimInvalidated(1L)))
  assert_true(claim(binding(declaration())) is Ok(ClaimIntent(1L, 1500L)))
}

///|
#cfg(target="js")
test "source-free resume prepares the adopted Project File before any saved selection" {
  check_adopted_project_file_resume()
  check_automatic_project_copy_resume()
}

///|
#cfg(target="js")
fn check_adopted_project_file_resume() -> Unit raise {
  let (path, opening, custody) = product_staging_test_roots(
    name="project-resume-adopted-files",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[{"entry_id":"project-list","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["local"]},"resource":{"any_of":["files"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let project =
    #|{"version":"actql-config/0.1","connectors":"connectors.json"}
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data"}}}
  for
    (name, wire) in [
      ("account.json", account),
      ("actql.config.json", project),
      ("connectors.json", connections),
    ] {
    local_adoption_write(root, name, @utf8.encode(wire)).unwrap() |> ignore
  }
  root.create_directory("data").unwrap() |> ignore
  root.close().unwrap()
  let (capture, close) = open_fixed_account_test_journal(
    path,
    "account.json",
    @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap(),
    opening,
    configuration_files=["actql.config.json", "connectors.json"],
  )
  defer close()
  let wire = @host.client_local_product_assets().environment
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Original Product Check Environment")
  }
  let base = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  // A declaration-only listing can still be checked, but it cannot stand
  // in for a missing selection retained by a previous request or answer.
  let stale = NativeLocalProjectHttpSources::{
    originals: [],
    aliases: [],
    selection_cid: "sha256:" + "1".repeat(64),
  }
  let refused = capture
    .with_original_read(_ => {
      let expected = capture.project_source_selection_for_origin_in_original_read(
        Some(stale.selection_cid),
      )
      guard expected is Err(CustodyLost) else { return false }
      let selected = capture
        .project_source_selection_in_original_read()
        .unwrap()
      let request = NativeLocalFileRun::new()
      let owned = native_local_project_file_sources([], None)
      request.declarations = Some(owned)
      for conflict in [None, Some(native_local_project_file_sources([], None))] {
        guard request.prepare_adopted_source_context(
            capture,
            base,
            None,
            "operator",
            "local",
            "sha256:" + "a".repeat(64),
            None,
            None,
            None,
            CurrentAccount,
            conflict,
          )
          is Err(OriginalUnavailable) &&
          request.declared_sources() is Some(retained) &&
          physical_equal(owned, retained) else {
          return false
        }
      }
      for checking in [true, false] {
        for account in [CurrentAccount, SubjectAccount(None)] {
          guard NativeLocalFileRun::new().prepare_adopted_source_context(
              capture,
              base,
              None,
              "operator",
              "local",
              "sha256:" + "a".repeat(64),
              None,
              selected,
              Some(stale),
              account,
              None,
              checking~,
            )
            is Err(Authority(CustodyLost)) else {
            return false
          }
        }
      }
      true
    })
    .unwrap()
  assert_true(refused)
  let unused : Json = {
    "kind": "declared_file",
    "connections": "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"drive\":{\"connector\":\"local-file\"}}}",
    "catalog": "{\"connections\":{\"drive\":{}}}",
    "data_file": "/test/local/source/files.json",
  }
  let document : Json = {
    "version": "actql-config/0.1",
    "native": { "source": unused },
  }
  let installed = NativeLocalInstalledSources::empty()
  installed.originals.push(
    admit_native_local_source_installation("config.json", document.stringify()),
  )
  let (before, after, submitted, resumed) = capture
    .with_original_read(_ => {
      let before = capture.project_source_selection_in_original_read().unwrap()
      let submitted = NativeLocalFileRun::new()
        .prepare_project_directory(
          capture,
          base,
          "operator",
          "sha256:" + "a".repeat(64),
          (_, _, _, _) => abort("declaration must not open a Source directory"),
          expected_selection=None,
        )
        .unwrap()
        .unwrap().0
      let original = capture
        .prepare_project_files(before, base, "operator", None)
        .unwrap()
        .unwrap()
      let resumed = original.check.environment
      let cid = original.origin.cid()
      guard capture.project_source_selection_for_origin_in_original_read(
          Some(cid),
        )
        is Ok(None) &&
        original.origin.current_in_original_read(capture) is Ok(true) else {
        abort(
          "the adopted Project must reproduce its original CID without a selection row",
        )
      }
      let reopened = NativeLocalFileRun::new()
      defer reopened.retire_declarations()
      let restore = expected => {
        reopened.restore_model_project_in_original_read(
          capture,
          Some(expected),
          None,
          "operator",
          "sha256:" + "a".repeat(64),
          Some((_, _, _, _) => {
            abort("recovery preparation must not open the directory")
          }),
          0L,
          () => Ok(base),
        )
      }
      guard restore("sha256:" + "1".repeat(64))
        is Err(WholeModelAdoption(CustodyLost)) &&
        restore(cid) is Ok(_) &&
        reopened.selected_project_cid() == Some(cid) else {
        abort("recovery must bind only the saved adopted Project CID")
      }
      for checking in [true, false] {
        for principal in ["operator", "unlisted"] {
          let request = NativeLocalFileRun::new()
          defer request.retire_declarations()
          request.declarations = Some(
            native_local_project_file_sources([], None),
          )
          let ((environment, publication, _), included, _) = request
            .prepare_adopted_source_context(
              capture,
              base,
              Some(installed),
              principal,
              "local",
              "sha256:" + "a".repeat(64),
              Some((_, _, _, _) => abort("must not open either directory")),
              before,
              None,
              CurrentAccount,
              request.declared_sources(),
              checking~,
              static_request=checking,
            )
            .unwrap()
          let visible = principal == "operator"
          let lowered = @source_publication.lower_prepared_published_query(
            publication,
            environment,
            "FROM LIST_FILES(local) |> SELECT path",
            @frontend.Text,
            None,
          )
          guard included && request.selected_project_cid() == Some(cid) else {
            abort("the listing must use its adopted Project original")
          }
          guard (lowered is Ok(_)) == visible else {
            abort("LIST_FILES must resolve only for the authorized reader")
          }
          guard @checked.checking_environment_cid(environment) ==
            @checked.checking_environment_cid(resumed) else {
            abort("the declaration must match the recovered Environment")
          }
        }
      }
      let after = capture.project_source_selection_in_original_read().unwrap()
      (before, after, submitted, resumed)
    })
    .unwrap()
  assert_true(before is None && after is None)
  assert_not_eq(@checked.checking_environment_cid(submitted), cid)
  assert_eq(
    @checked.checking_environment_cid(resumed),
    @checked.checking_environment_cid(submitted),
  )
  let installed = @host.admit_client_project_connections(connections).unwrap()
  // An earlier SDK could sign a copy of the same installed Project files.
  capture
  .with_original_read(host => {
    capture.adopt_project_sources_in_original_read(
      host.session.source_path,
      installed,
      "operator",
    )
  })
  .unwrap()
  .unwrap()
  let (cid, retained) = capture
    .with_original_read(host => {
      let cid = host.adoption_cid
      let copied = capture.project_source_selection_in_original_read().unwrap()
      guard copied is Some(selection) && selection.selection_cid != cid else {
        abort(
          "the old SDK encoded the same files under a distinct selection CID",
        )
      }
      guard capture.project_source_selection_for_origin_in_original_read(
          Some(cid),
        )
        is Ok(None) &&
        capture.project_source_selection_for_origin_in_original_read(
          Some(selection.selection_cid),
        )
        is Ok(Some(_)) else {
        abort(
          "recovery must resolve each saved origin without changing its identity",
        )
      }
      let retained = capture
        .prepare_project_files(None, base, "operator", None)
        .unwrap()
        .unwrap()
      guard retained.origin.current_in_original_read(capture) is Ok(true) &&
        @checked.checking_environment_cid(retained.check.environment) ==
        @checked.checking_environment_cid(submitted) else {
        abort(
          "the duplicate must preserve the original authority and Check Environment",
        )
      }
      (cid, retained)
    })
    .unwrap()
  capture
  .with_original_read(host => {
    capture.adopt_project_sources_in_original_read(
      host.session.source_path + "/different",
      installed,
      "operator",
    )
  })
  .unwrap()
  .unwrap()
  capture
  .with_original_read(_ => {
    guard capture.project_source_selection_for_origin_in_original_read(
        Some(cid),
      )
      is Err(CustodyLost) &&
      retained.origin.current_in_original_read(capture) is Ok(false) else {
      abort("an actual change of directory must fence the earlier origin")
    }
  })
  .unwrap()
}

///|
#cfg(target="js")
fn check_automatic_project_copy_resume() -> Unit raise {
  let (path, opening, custody) = product_staging_test_roots(
    name="project-resume-automatic-account",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let account = @host.client_local_product_finite_originals(
      path,
      "/fixture/sqlite.dylib",
      "/fixture/crypto.dylib",
      "2026-10-12T00:00:00.000Z",
      @host.client_local_product_assets(),
    )
    .unwrap()
    .iter()
    .find_first(file => file.0 == "account.json")
    .unwrap().1
  let project =
    #|{"version":"actql-config/0.1","connectors":"connectors.json"}
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{"dock":{"connector":"harbor","definition":"./connector.json","credentials":{"token":{"env":"HARBOR_TOKEN"}}},"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64"},"key":["id"]}}}}}
  let definition =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"records":{"read":{"method":"GET","path":"/v1/records","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["records"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"key","type":"string","nullable":false},{"name":"id","type":"integer","nullable":false}],"uniqueKey":"key"}}}
  for
    (name, bytes) in [
      ("account.json", account),
      ("actql.config.json", @utf8.encode(project)),
      ("connectors.json", @utf8.encode(connections)),
      ("connector.json", @utf8.encode(definition)),
    ] {
    local_adoption_write(root, name, bytes).unwrap() |> ignore
  }
  root.create_directory("data").unwrap() |> ignore
  let data = root.open_child("data").unwrap()
  local_adoption_write(data, "records.csv", b"id\n7\n").unwrap() |> ignore
  data.close().unwrap()
  root.close().unwrap()
  let (principal, _) = @host.client_local_product_default_control()
  let (capture, close) = open_fixed_account_test_journal(
    path,
    "account.json",
    @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap(),
    opening,
    configuration_files=["actql.config.json", "connectors.json"],
    account_id=principal,
  )
  defer close()
  let write_copy = exact => {
    capture
    .with_original_read(host => {
      let original = capture.configuration_in_original_read().unwrap()
      guard @host.client_local_product_has_automatic_account(original) else {
        abort("the Project fixture must use the automatic Product Account")
      }
      let document = local_project_source_body(
        host.session.source_path,
        exact,
        standard_account=Some(original.configuration_cid()),
        definitions=Map([("dock", definition)]),
      )
      let written = Ref(false)
      capture.with_current_adoption_material_in_original_read(
        (host, _, operations) => {
          host.adopt_project_source_document(document, operations)
        },
        installation_written=Some(written),
      )
    })
    .unwrap()
    .unwrap()
  }
  write_copy(connections)
  let saved = capture
    .with_original_read(host => {
      let selected = capture
        .project_source_selection_in_original_read()
        .unwrap()
        .unwrap()
      guard selected.standard_account is Some(_) &&
        selected.definitions.get("dock") == Some(definition) &&
        selected.selection_cid != host.adoption_cid &&
        capture.project_source_selection_for_origin_in_original_read(
          Some(host.adoption_cid),
        )
        is Ok(None) else {
        abort(
          "the automatic Account and unused HTTP definition must preserve the saved CSV origin",
        )
      }
      host.adoption_cid
    })
    .unwrap()
  write_copy(connections.replace(old="./data", new="./different"))
  assert_true(
    capture
    .with_original_read(_ => {
      capture.project_source_selection_for_origin_in_original_read(Some(saved))
      is Err(CustodyLost)
    })
    .unwrap(),
  )
}

///|
test "a mixed Project Check publishes the File and HTTP aliases of the same environment" {
  let declaration = relation_snapshot_fixture_declaration()
  let view = declaration.views[0]
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let alias_entry = name => {
    NativeLocalSourceQueryAlias::{
      name,
      source_ref: view.source_ref,
      view_cid: view.view_cid,
      schema_cid: view.carrier_schema_cid,
    }.publication_member()
  }
  let publication = name => {
    native_local_source_publication_from_members(
      environment,
      [alias_entry(name)],
      None,
    )
  }
  let (file, file_wire) = publication("local.events").unwrap()
  let (http, http_wire) = publication("http.records").unwrap()
  let (mixed, _) = native_local_request_source_publication(
    environment,
    None,
    project=(environment, http, http_wire),
    project_file=Some((environment, file, file_wire)),
  ).unwrap()
  for query in ["SELECT id FROM local.events", "SELECT id FROM http.records"] {
    assert_true(
      @source_publication.lower_prepared_published_query(
        mixed,
        environment,
        query,
        @frontend.Sql,
        None,
      )
      is Ok(_),
    )
  }
  let (both, both_wire) = native_local_source_publication_from_members(
    environment,
    [alias_entry("LOCAL.events"), alias_entry("http.records")],
    None,
  ).unwrap()
  let (combined, wire) = native_local_request_source_publication(
    environment,
    None,
    project=(environment, both, both_wire),
    project_file=Some((environment, file, file_wire)),
  ).unwrap()
  let context = @source_publication.bind_published_query_context(
    environment,
    wire,
    None,
  ).unwrap()
  for
    (document, format, ambiguous) in [
      ("SELECT id FROM http.records", @frontend.Sql, false),
      ("SELECT id FROM local.events", @frontend.Sql, true),
      (
        "SELECT a.id FROM http.records a JOIN local.events b ON a.id = b.id",
        @frontend.Sql,
        true,
      ),
      (
        "FROM http.records |> NEAREST local.events USING id K 1 AS hit",
        @frontend.Text,
        true,
      ),
    ] {
    let bound = @frontend.lower(document, format, Some(context))
    let prepared = @source_publication.lower_prepared_published_query(
      combined,
      environment,
      document,
      format,
      None,
    )
    if ambiguous {
      assert_true(
        bound is Err(QueryLowering(@query.AmbiguousRelation)),
        msg=document,
      )
      assert_true(
        prepared is Err(Frontend(QueryLowering(@query.AmbiguousRelation))),
        msg=document,
      )
    } else {
      assert_true(bound is Ok(_) && prepared is Ok(_), msg=document)
    }
  }
  assert_true(
    native_local_request_source_publication(
      environment,
      None,
      project=(environment, http, http_wire),
      project_file=Some((environment, file, http_wire)),
    )
    is Err(Environment),
  )
}

///|
test "a Project Check retains the declared File aliases visible to the same reader" {
  let declaration = relation_snapshot_fixture_declaration()
  let view = declaration.views[0]
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let project_alias = NativeLocalSourceQueryAlias::{
    name: "project.records",
    source_ref: view.source_ref,
    view_cid: view.view_cid,
    schema_cid: view.carrier_schema_cid,
  }
  let (project, project_wire) = native_local_source_publication_from_members(
    environment,
    [project_alias.publication_member()],
    None,
  ).unwrap()
  let (rest, rest_wire) = native_local_source_publication_from_members(
    environment,
    [{ ..project_alias, name: "remote.records", }.publication_member()],
    None,
  ).unwrap()
  let declared = native_local_project_file_sources(
    [
      {
        installation: None,
        _retained_provider_namespace: "fixture",
        _retained_connection: "installed",
        _retained_entry: {
          "query_aliases": [
            { "name": "installed.records", "resource": "records" },
          ],
        },
        _retained_scope_cid: cid,
        _retained_declaration: declaration,
        _retained_files: [],
        _retained_rows: [],
        _retained_writes: [],
      },
    ],
    None,
  )
  assert_true(
    native_local_request_source_publication(
      environment,
      Some(declared),
      project=(environment, project, project_wire + "\n"),
    )
    is Err(Environment),
  )
  for visible in [true, false] {
    for with_rest in [false, true] {
      let observations = []
      let (prepared, _) = native_local_request_source_publication(
        environment,
        Some(declared),
        project?=if with_rest {
          Some((environment, rest, rest_wire))
        } else {
          None
        },
        project_file=Some((environment, project, project_wire)),
        https_visibility=Some((connection, resource) => {
          observations.push((connection, resource))
          visible
        }),
      ).unwrap()
      let check = query => {
        @source_publication.lower_prepared_published_query(
          prepared,
          environment,
          query,
          @frontend.Sql,
          None,
        )
      }
      assert_true(check("SELECT id FROM project.records") is Ok(_))
      assert_eq(check("SELECT id FROM installed.records") is Ok(_), visible)
      assert_eq(check("SELECT id FROM remote.records") is Ok(_), with_rest)
      assert_eq(observations, [("installed", "records")])
    }
  }
}

///|
#cfg(target="js")
test "an unselected adopted local source and destination publish only authorized tables and keep the CSV reader" {
  let (path, opening, custody) = product_staging_test_roots(
    name="project-adopted-local-table",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[{"entry_id":"declared-table-records","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["source"]},"resource":{"any_of":["records"]},"operation":{"any_of":["read"]},"exclusions":[]},{"entry_id":"read-destination-files","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["destination"]},"resource":{"any_of":["files"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let project =
    #|{"version":"actql-config/0.1","connectors":"connectors.json"}
  let connections =
    #|{"connections":{"destination":{"connector":"local","root":"../destination"},"source":{"connector":"local","root":"../source-data","tables":{"records":{"columns":{"id":"int64","note":"string"},"key":["note"],"path":"rows.csv"}}}},"version":"actql-connectors/0.1"}
  for
    (name, wire) in [
      ("account.json", account),
      ("actql.config.json", project),
      ("connectors.json", connections),
    ] {
    local_adoption_write(root, name, @utf8.encode(wire)).unwrap() |> ignore
  }
  root.close().unwrap()
  let (journal, close) = open_fixed_account_test_journal(
    path,
    "account.json",
    @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap(),
    opening,
    configuration_files=["actql.config.json", "connectors.json"],
  )
  defer close()
  let wire = @host.client_local_product_assets().environment
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("Original Product Check Environment")
  }
  let base = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let same = journal
    .with_original_read(_ => {
      let original = journal
        .prepare_project_files(None, base, "operator", None)
        .unwrap()
        .unwrap()
      let table = original.catalogs
        .iter()
        .flat_map(item => item.catalog.declaration.views.iter())
        .find_first(view => view.resource == "records")
        .unwrap()
      for installed in [None, Some(NativeLocalInstalledSources::empty())] {
        let file = NativeLocalFileRun::new()
        defer file.retire_declarations()
        let ((environment, prepared, _), _, _) = file
          .prepare_adopted_source_context(
            journal,
            base,
            installed,
            "operator",
            "local",
            "sha256:" + "a".repeat(64),
            Some((_, _, _, _) => abort("Check must not open either directory")),
            None,
            None,
            CurrentAccount,
            None,
            admit_mock_environment=Some(candidate => {
              guard @checked.checking_environment_matches_retained_base(
                  original.check.environment,
                  candidate,
                ) &&
                !@checked.checking_environment_matches_retained_base(
                  base, candidate,
                ) else {
                return Err(CustodyLost)
              }
              Ok(candidate)
            }),
            checking=true,
            static_request=true,
          )
          .unwrap()
        guard @checked.checking_environment_cid(environment) ==
          @checked.checking_environment_cid(original.check.environment) &&
          file.project_site is Some(site) &&
          site.checked_view(table.source_ref, table.view_cid) is Ok(Some(_)) else {
          return false
        }
        for
          (text, format, allowed) in [
            ("SELECT id, note FROM source.records", @frontend.Sql, true),
            (
              "FROM LIST_FILES(destination) |> SELECT path",
              @frontend.Text,
              true,
            ),
            ("FROM LIST_FILES(source) |> SELECT path", @frontend.Text, false),
          ] {
          guard (@source_publication.lower_prepared_published_query(
              prepared,
              environment,
              text,
              format,
              None,
            )
            is Ok(_)) ==
            allowed else {
            return false
          }
        }
      }
      journal.project_source_selection_in_original_read() is Ok(None)
    })
    .unwrap()
  assert_true(same)
}
