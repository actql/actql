///|
#cfg(target="js")
async test "Project Model start and recovery keep File and HTTP originals beside an installed Engine" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"dock":{"connector":"harbor","definition":"./connector.json","credentials":{"token":{"env":"HARBOR_TOKEN"}}},"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64"},"key":["id"]}}}}}
  let definition =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"records":{"read":{"method":"GET","path":"/v1/records","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["records"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"key","type":"string","nullable":false},{"name":"id","type":"integer","nullable":false}],"uniqueKey":"key"}}}
  let (path, opening, custody) = product_staging_test_roots(
    name="project-directory-recovery",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  root.create_directory("data").unwrap() |> ignore
  let data = root.open_child("data").unwrap()
  local_adoption_write(data, "records.csv", b"id\n7\n").unwrap() |> ignore
  data.close().unwrap()
  // Standard Local derives the same principal for both Project read surfaces.
  let principal = "local-cli"
  let (journal, close, base) = open_conformance_journal(
    path,
    opening,
    root,
    "local",
    "records",
    principal~,
  )
  defer close()
  let connections = @host.admit_client_project_connections(document).unwrap()
  journal
  .with_original_read(_ => {
    let account = journal.configuration_in_original_read().unwrap()
    journal.adopt_project_sources_in_original_read(
      path,
      connections,
      principal,
      standard_account=Some(account.configuration_cid()),
      read_definition=requested => {
        if requested == path + "/connector.json" {
          Some(definition)
        } else {
          None
        }
      },
    )
  })
  .unwrap()
  .unwrap()

  let unused = source_policy_declaration().views[0]
  let engine = Some(
    model_conformance_original(unused.source_ref, unused.view_cid),
  )
  let no_open : NativeLocalProjectFiles = (_, _, _, _) => {
    abort("preparation must not open the Project data root")
  }
  let normal = NativeLocalFileRun::new()
  let start = NativeLocalFileRun::new()
  let static_original = NativeLocalFileRun::new()
  let restored = NativeLocalFileRun::new()
  defer normal.retire_declarations()
  defer start.retire_declarations()
  defer static_original.retire_declarations()
  defer restored.retire_declarations()
  let (cid, scope, normal_check, mixed_check, static_check) = journal
    .with_original_read(_ => {
      let selection = journal
        .project_source_selection_in_original_read()
        .unwrap()
        .unwrap()
      let selected = Some(selection)
      let http = journal
        .project_http_originals_in_original_read(selected, principal)
        .unwrap()
      let scope = journal
        .authority_scope_cid_in_original_read(principal, "cli")
        .unwrap()
      let (normal_check, normal_file, _) = normal
        .prepare_adopted_source_context(
          journal,
          base,
          None,
          principal,
          "cli",
          scope,
          Some(no_open),
          selected,
          http,
          CurrentAccount,
          None,
        )
        .unwrap()
      guard normal_file else { abort("expected the admitted File catalog") }
      let (mixed_check, mixed_file, _) = start
        .prepare_adopted_source_context(
          journal,
          base,
          engine,
          principal,
          "cli",
          scope,
          Some(no_open),
          selected,
          http,
          CurrentAccount,
          None,
        )
        .unwrap()
      guard mixed_file else { abort("missing File catalog in submission") }
      let (static_check, static_file, _) = static_original
        .prepare_adopted_source_context(
          journal,
          base,
          engine,
          principal,
          "cli",
          scope,
          Some(no_open),
          selected,
          http,
          CurrentAccount,
          None,
          static_request=true,
        )
        .unwrap()
      guard static_file else { abort("missing File catalog in Check") }
      (selection.selection_cid, scope, normal_check, mixed_check, static_check)
    })
    .unwrap()
  let http_query = "SELECT id FROM dock.records WHERE id > 0"
  let directory_query = "SELECT id FROM local.records"
  fn prepare(
    check : (
      @checked.CheckEnvironment,
      @source_publication.PreparedPublishedQueryEnvironment,
      String,
    ),
    sql : String,
  ) -> Result[
    NativeClientSubmittedPreparation,
    NativeClientSubmittedPreparationIssue,
  ] {
    let (environment, _, publication) = check
    let context = @source_publication.bind_published_query_context(
      environment,
      publication,
      None,
    ).unwrap()
    let text = Json::string(sql).stringify()
    let submitted =
      $|{"kind":"aql","input":{"text":\{text},"format":"sql"},"parameters":null}
    let intent = @host.prepare_client_submitted_intent(
      submitted, 65536, 8192, 64,
    ).unwrap()
    prepare_native_client_submitted_program(
      intent,
      environment,
      Some(context),
      [],
      @host.client_standard_effect_computation_limits(),
    )
  }
  guard prepare(normal_check, directory_query)
    is Ok({ preparation: Computation(directory_owner), .. }) else {
    fail("expected the File program to bind with the directory available")
  }
  guard prepare(mixed_check, http_query)
    is Ok({ preparation: Computation(http_owner), .. }) else {
    fail("expected the REST program to bind independently")
  }
  assert_true(start.project_site is Some(_))
  assert_eq(
    @checked.checking_environment_cid(static_check.0),
    @checked.checking_environment_cid(mixed_check.0),
  )
  for check in [mixed_check, static_check] {
    guard prepare(check, directory_query) is Ok(_) else {
      fail("the File input must remain visible beside an installed Engine")
    }
  }
  let live = start.input_catalog(
    None,
    start.recovered_request_sites(None),
    engine,
  )
  let input = live.model_inputs(http_owner).unwrap()
  assert_eq(start.selected_project_model_source(Some(input)), Some(cid))
  assert_eq(
    start.selected_project_model_source(live.model_inputs(directory_owner)),
    Some(cid),
  )
  let static_catalog = static_original.input_catalog(
    None,
    static_original.recovered_request_sites(None),
    engine,
  )
  let csv = @planning.selected_source_evidence_facts(
    source_policy_subject(directory_owner).source,
  ).unwrap()
  guard live.resolve(csv.source_ref, csv.source_contract_cid)
    is Some({ view: Some({ owner: Project, profile: live_csv, .. }), .. }) &&
    static_catalog.resolve(csv.source_ref, csv.source_contract_cid)
    is Some({ view: Some({ owner: Project, profile: static_csv, .. }), .. }) else {
    fail("static and live requests must borrow the same admitted CSV View")
  }
  assert_eq(live_csv.input_limits.max_rows, static_csv.input_limits.max_rows)
  assert_eq(
    live_csv.account.map(account => account.configuration_cid()),
    static_csv.account.map(account => account.configuration_cid()),
  )
  assert_eq(static_original.selected_project_cid(), Some(cid))
  guard static_catalog.resolve(csv.source_ref, "sha256:" + "f".repeat(64))
    is Some({ view: None, position: MissingOriginal, .. }) else {
    fail("a different CSV View CID must not borrow the selected reader")
  }

  let (binding, directory) = journal
    .with_original_read(_ => {
      restored
      .restore_model_project_in_original_read(
        journal,
        Some(cid),
        None,
        principal,
        scope,
        Some(no_open),
        0L,
        () => Ok(base),
      )
      .unwrap()
      let recovered = restored.input_catalog(
        None,
        restored.recovered_request_sites(None),
        engine,
      )
      (
        recovered.recovered_model_inputs(http_owner).unwrap(),
        recovered.recovered_model_inputs(directory_owner),
      )
    })
    .unwrap()
  let readers = fixture_received_model_readers(binding, http_owner)
  let subject = source_policy_subject(http_owner)
  let facts = @planning.selected_source_evidence_facts(subject.source).unwrap()
  assert_true(
    binding.requirement_for(subject, facts) is Some(@local.CheckedRoute),
  )
  let source = @host.prepare_client_source_acquisition(http_owner, 0, 0).unwrap()
  let reader = readers.select(
    subject,
    facts.source_ref,
    facts.source_contract_cid,
  ) catch {
    _ => fail("the bound snapshot must retain its original description")
  }
  let contracts = native_values_work_test_installed_contracts()
  let direct = @host.select_client_direct_acquisition_occurrences(
    http_owner, 1000000,
  ).unwrap()
  assert_eq(
    @host.client_direct_acquisition_binding_at(direct, 0),
    Some(CaptureTask(0)),
  )
  assert_eq(
    @host.client_direct_acquisition_occurrence_at(direct, 0),
    Some((subject.stage, subject.input, 0)),
  )
  let query = @host.prepare_client_query_acquisition(
    http_owner,
    subject.stage,
    subject.input,
  ).unwrap()
  let (values, fragment, ordered) = @local.installed_sequence_bodies(contracts)
  let requirement = @local.prepare_selected_local_query_occurrence_requirement(
    http_owner,
    direct,
    0,
    query,
    contracts,
    values,
    fragment,
    ordered,
    Some({ source_ref: facts.source_ref, max_rows: reader.max_rows, }),
  ).unwrap()
  let bodies = (
    relation_snapshot_fixture_query_contract, relation_snapshot_fixture_evidence_contract,
  )
  let protocols = @rows.admit_row_acquisition_contracts(bodies.0, bodies.1).unwrap()
  let query = (reader.query)(0, requirement, protocols, bodies, fragment)
  guard query is PlannedRowQuery(row, _, _, _) else {
    fail("the saved HTTP Query must borrow its row decision")
  }
  guard row.input is ReadRows({ site: None, acquisition, source_ref, .. }) else {
    fail("the saved Query receiver must keep no physical Site")
  }
  assert_eq(source_ref, facts.source_ref)
  assert_true(
    physical_equal(@rows.row_acquisition_requirement(acquisition), requirement),
  )
  let snapshot = (reader.whole)(http_owner, source, contracts, None, true) catch {
    _ => fail("the saved input must retain the original Whole capacity")
  }
  guard snapshot is PlannedRowWhole(row_snapshot, _, _) else {
    fail("the saved Whole source must borrow its row decision")
  }
  assert_true(row_snapshot.read is None)
  assert_eq(row_snapshot.source_ref, facts.source_ref)
  assert_eq(row_snapshot.contract_cid, facts.source_contract_cid)
  let unavailable = try {
    ignore((reader.whole)(http_owner, source, contracts, None, false))
    false
  } catch {
    FilePreparationStop(Selection) => true
    _ => false
  }
  assert_true(unavailable)
  let live_only = input.readers(
    engine,
    AcquireInputs(_ => abort("unused Engine")),
  )
  for
    (ports, contract) in [
      (live_only, facts.source_contract_cid),
      (readers, unused.view_cid),
    ] {
    let refused = try {
      ignore(ports.select(subject, facts.source_ref, contract))
      false
    } catch {
      FilePreparationStop(Selection) => true
      _ => false
    }
    assert_true(refused)
  }
  assert_true(restored.project_site is Some(_))
  assert_eq(restored.selected_project_model_source(Some(binding)), Some(cid))
  assert_true(directory is Ok(_))
}
