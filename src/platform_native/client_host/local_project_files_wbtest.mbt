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
    .local_files(0, project_file_listing_limits.max_path_bytes, 32)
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
      let expected = capture.current_model_project_selection(
        stale.selection_cid,
      )
      guard expected is Err(ModelAuthorizationAdoption(CustodyLost)) else {
        return false
      }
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
        )
        .unwrap()
        .unwrap().0
      let resumed = capture
        .prepare_current_project_file_environment_in_original_read(
          base, "operator",
        )
        .unwrap()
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
  let publication = name => {
    let source_alias = NativeLocalSourceQueryAlias::{
      name,
      source_ref: view.source_ref,
      view_cid: view.view_cid,
      schema_cid: view.carrier_schema_cid,
    }
    native_local_source_publication_from_members(
      environment,
      [source_alias.publication_member()],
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
