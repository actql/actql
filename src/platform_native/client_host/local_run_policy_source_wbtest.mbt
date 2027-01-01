///|
// Original checked row Source inputs. Declaration generation only supplies
// fixture evidence; no Source I/O, execution permission or capacity is issued.
fn source_policy_declaration() -> @rows.RowDeclaration {
  @rows.generate_row_declaration(
    "policy-source",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        fields: [{ name: "id", value_type: "number", nullable: false, }],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 1,
    },
  ).unwrap()
}

///|
fn source_policy_environment(
  declaration~ : @rows.RowDeclaration = source_policy_declaration(),
) -> @checked.CheckEnvironment raise {
  let original =
    #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"evidence_bundle_cid":"sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
  let parsed = @json.parse(original)
  guard parsed is Object(base) else { fail("fixture Environment") }
  base.remove("evidence_bundle_cid")
  let (schemas, capabilities) = @rows.row_declaration_evidence_members(
    declaration,
  )
  base["connector_catalogs"] = source_policy_members([declaration.catalog])
  base["contract_registry"] = source_policy_members(declaration.contracts)
  base["source_views"] = source_policy_members(declaration.view_bodies)
  base["schema_snapshots"] = source_policy_members(schemas)
  base["connector_capabilities"] = source_policy_members(capabilities)
  let manifest : Json = {
    "version": Json::string("actql-connectors/0.1"),
    "connectors": source_policy_members([declaration.manifest_entry]),
  }
  base["connector_manifest"] = manifest
  let body = @canonical.stringify_value(
    @canonical.from_json(parsed, 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  let evidence = "sha256:" + @sha.hex(@utf8.encode(body))
  base["evidence_bundle_cid"] = Json::string(evidence)
  let wire = @canonical.stringify_value(
    @canonical.from_json(parsed, 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  @host.admit_client_check_environment(
    wire,
    evidence,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
}

///|
fn source_policy_members(bodies : Array[String]) -> Json raise {
  let ordered = bodies.map(body => {
    let wire = @canonical.stringify_value(
      @canonical.from_json(@json.parse(body), 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    (@sha.hex(@utf8.encode(wire)), wire)
  })
  ordered.sort_by((left, right) => left.0.compare(right.0))
  @json.parse("[" + ordered.map(value => value.1).join(",") + "]")
}

///|
fn source_policy_preparation(
  declaration~ : @rows.RowDeclaration = source_policy_declaration(),
) -> (
  @host.ClientSubmittedIntent,
  NativeClientSubmittedPreparation,
  @host.PreparedClientProgram,
) raise {
  let document =
    $|{"version":"actql/0.1","id":"policy-source","stages":[{"id":"read","inputs":{"remote":{"connector":\{Json::string(declaration.connector_id).stringify()},"resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"read","result":"out"}}}}
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" + document + ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = prepare_native_client_submitted_program(
    intent,
    source_policy_environment(declaration~),
    None,
    [],
    @host.client_standard_effect_computation_limits(),
  ).unwrap()
  guard preparation.preparation is Computation(prepared) else {
    fail("checked Pure Source required")
  }
  assert_eq(@host.prepared_client_captured_prefix_count(prepared), 1)
  (intent, preparation, prepared)
}

///|
fn source_policy_subject(
  prepared : @host.PreparedClientProgram,
) -> @checked.SourceExecutionSubject {
  @checked.source_execution_subject(
    @checked.source_execution_at(
      @strategy.graph_program(@host.prepared_client_graph(prepared)),
      0,
    ).unwrap(),
  )
}

///|
test "Model Source selection borrows the same classified Site View" {
  let schema = "{\"id\":{\"nullable\":false,\"type\":\"number\"}}"
  let view : @rows.RowRelationViewSpec = {
    resource: "records",
    resource_kind: "record",
    schema_wire: schema,
    schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema)),
    request_schema_wire: None,
    facts_wire: None,
    acquisition_wire: None,
  }
  let make_declaration = classification => {
    @rows.generate_relation_row_declaration(
      "policy-source",
      "fixture",
      "fixture/0.1",
      [view],
      {
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
        max_views: 1,
        max_fields: 1,
      },
      classifications=Some([classification]),
    ).unwrap()
  }
  let original = make_declaration(@environment.Internal)
  let other = make_declaration(@environment.Public)
  let (_, _, prepared) = source_policy_preparation(declaration=original)
  let physical_calls = Ref(0)
  let describe = declaration => {
    fn(reference) {
      @rows.row_declaration_view(declaration, reference).map(_ => NativeLocalSiteProfile::{
        connection: "policy-source",
        account: None,
        standard_account: None,
        declaration,
        provider: None,
        installation: None,
        http_reader: None,
        file_geometry: None,
        listing_report: None,
        input_limits: @local.installed_row_input_policy(1, 1000, 100, 8, 1),
        transfer_bytes: 1000L,
        execution_bytes: 1000L,
      })
    }
  }
  let site : NativeLocalSiteSources = {
    collections: [],
    describe: describe(original),
    read: _ => {
      physical_calls.val += 1
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
    read_keyed: _ => {
      physical_calls.val += 1
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
  let different_policy = { ..site, describe: describe(other), }
  let view = original.views[0]
  let recovered_project_source = selection_test_project(Some(site))
    .input_catalog(None, None, None)
    .recovered_model_inputs(prepared)
    .unwrap()
  let recovered_project = fixture_received_model_readers(
    recovered_project_source, prepared,
  )
  assert_true(
    selection_test_project(Some(different_policy))
    .input_catalog(None, None, None)
    .recovered_model_inputs(prepared)
    is Err(WholeModelFile(RecoveredFileSelection)),
  )
  let unused = native_local_project_file_sources([], None)
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(
      Some(unused),
      combine_native_local_site_sources([site]),
      None,
    )
    .model_inputs(prepared)
    is Some({ site: Some(_), declarations: None, resident: None, .. }),
  )
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(
      Some(unused),
      combine_native_local_site_sources([different_policy]),
      None,
    )
    .model_inputs(prepared)
    is None,
  )
  let restored_source = NativeLocalFileRun::new()
    .input_catalog(
      Some(unused),
      combine_native_local_site_sources([site]),
      None,
    )
    .recovered_model_inputs(prepared)
    .unwrap()
  let restored = fixture_received_model_readers(restored_source, prepared)
  let live = selection_test_project(Some(different_policy))
    .input_catalog(
      Some(unused),
      combine_native_local_site_sources([site]),
      None,
    )
    .model_inputs(prepared)
    .unwrap()
    .readers(None, AcquireInputs(_ => abort("unexpected Engine")))
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(
      Some(unused),
      combine_native_local_site_sources([different_policy]),
      None,
    )
    .recovered_model_inputs(prepared)
    is Err(WholeModelFile(RecoveredFileSelection)),
  )
  let subject = source_policy_subject(prepared)
  let (_, _, other_program) = source_policy_preparation(declaration=original)
  let foreign = source_policy_subject(other_program)
  let same_facts = @planning.selected_source_evidence_facts(foreign.source).unwrap()
  assert_eq(same_facts.source_ref, view.source_ref)
  assert_eq(same_facts.source_contract_cid, view.view_cid)
  for ports in [live, restored, recovered_project] {
    let selected = ports.selected.unwrap()
    assert_true(
      selected.requirement_for(subject, same_facts) is Some(@local.CheckedRoute),
    )
    assert_true(selected.requirement_for(foreign, same_facts) is None)
    assert_true(
      ports.select_original_input(foreign, view.source_ref, view.view_cid)
      is None,
    )
    guard ports.select_original_input(subject, view.source_ref, view.view_cid)
      is Some(input) &&
      selected.input(subject, view.source_ref, view.view_cid) is Some(bound) else {
      fail("missing bound original")
    }
    assert_true(physical_equal(input, bound.selected))
    let refused = try {
      ignore(ports.select(foreign, view.source_ref, view.view_cid))
      false
    } catch {
      FilePreparationStop(Selection) => true
      _ => false
    }
    assert_true(refused)
    let resolved = Some(ports.select(subject, view.source_ref, view.view_cid)) catch {
      FilePreparationStop(_) => None
    }
    assert_true(resolved is Some({ scratch_bytes: 1000L, .. }))
    let changed = try {
      ignore(ports.select(subject, view.source_ref, "sha256:" + "0".repeat(64)))
      false
    } catch {
      FilePreparationStop(Selection) => true
      _ => false
    }
    assert_true(changed)
  }
  let engine = model_conformance_original(view.source_ref, view.view_cid)
  let selected = (
    rows : NativeLocalSiteSources?,
    project : NativeLocalSiteSources?,
    installed,
  ) => {
    NativeLocalInputCatalog::{
      project_listings: None,
      project_selection: None,
      project_http: None,
      installed_environment: None,
      files: None,
      declared: rows.bind(port => combine_native_local_site_sources([port])),
      project: selection_test_project(project).project_site,
      site: installed,
      adopted: Some(engine),
    }.direct_engine(prepared)
    is Some(_)
  }
  assert_true(selected(None, None, None))
  assert_true(selected(Some(different_policy), None, None))
  assert_false(selected(Some(site), None, None))
  assert_false(selected(None, Some(site), None))
  assert_false(selected(None, None, combine_native_local_site_sources([site])))
  for
    candidates in [
      [different_policy, site],
      [site, different_policy],
      [site, site],
    ] {
    let sites = combine_native_local_site_sources(candidates)
    let inputs = NativeLocalFileRun::new().input_catalog(
      None,
      sites,
      Some(engine),
    )
    let initial = NativeLocalFileRun::new()
      .input_catalog(None, sites, Some(engine))
      .model_inputs(prepared)
    let cold = NativeLocalFileRun::new()
      .input_catalog(None, sites, Some(engine))
      .recovered_model_inputs(prepared)
    let effect = inputs.resolve(view.source_ref, view.view_cid)
    assert_true(inputs.direct_engine(prepared) is None)
    if physical_equal(candidates[0], candidates[1]) {
      assert_true(initial is None)
      assert_true(cold is Err(WholeModelFile(RecoveredFileSelection)))
      assert_true(effect is None)
    } else {
      assert_true(initial is Some({ site: Some(_), resident: None, .. }))
      assert_true(cold is Ok(_))
      guard effect is Some({ view: Some({ port: Some(port), .. }), .. }) else {
        fail("missing checked view")
      }
      assert_true(physical_equal(port, site))
    }
  }
  assert_eq(physical_calls.val, 0)
}

///|
// Execute the exact pure projection used by pending Policy preparation. This
// case never selects the legacy-library Host fixture or its physical supplier.
test "pending Policy identity retains the checked Pure Source original" {
  let (_, preparation, prepared) = source_policy_preparation()
  let actual = native_local_run_policy_preparation_identity(preparation)
  guard actual is Ok(identity) else {
    let kind = match actual {
      Err(issue) => selected_policy_journal_issue(issue)
      Ok(_) => "Unavailable"
    }
    fail("pending Source identity: " + kind)
  }
  assert_eq(identity, @host.prepared_client_identity(prepared))
}

///|
// A valid Source compilation is still insufficient for the legacy entrance.
// Only the actual captured-Read caller can pass its retained managed original.
test "Source Policy acceptance refuses an absent managed Plan despite original compilation" {
  let (_, _, prepared) = source_policy_preparation()
  let manifests = @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let tasks = @host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @host.prepared_client_values_sequence_limits(prepared),
    1000,
    1000,
    65536,
    8192,
    64,
  ).unwrap()
  let compiled = @host.issue_client_task_compiled_run(
    prepared,
    tasks,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "source-policy-no-managed-plan",
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    compiled,
    "local",
    @host.client_request_caller_id(request),
    "1970-01-01T00:00:01.002Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(@host.client_compiled_run_matches(compiled, prepared))
  assert_true(
    !native_local_run_policy_compilation_original(
      prepared,
      request,
      compiled,
      None,
      definition,
    ),
  )
}

///|
fn mixed_source_policy_program() -> @host.PreparedClientProgram raise {
  let document =
    #|{"version":"actql/0.1","id":"mixed-policy-source","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"name":{"type":"string","nullable":false},"id":{"type":"number","nullable":false}},"rows":[{"name":"first","id":1}]},"as":"original"}],"results":{"rows":{"from":"original","fields":["id","name"]}}},{"id":"read","inputs":{"remote":{"connector":"policy-source","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}},{"id":"join","inputs":{"left_rows":{"result":{"stage":"seed","result":"rows"}},"right_rows":{"result":{"stage":"read","result":"out"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","select":{"name":"left.name","id":"right.id"},"cardinality":"one_to_one","on":[{"left":"id","right":"id"}]},"as":"joined"}],"results":{"out":{"from":"joined","fields":["name","id"]}}}],"results":{"out":{"from":{"stage":"join","result":"out"}}}}
  @host.prepare_effect_free_client_program(
    document,
    Json,
    source_policy_environment(),
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
test "a later checked Source cannot use the Values-only original Run fence" {
  let prepared = mixed_source_policy_program()
  let authority = "sha256:" + "a".repeat(64)
  let compiled = source_policy_compilation(prepared, authority)
  let request = @host.prepare_source_free_client_request_identity(
    prepared, authority, "mixed-policy-original",
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    compiled,
    "local",
    @host.client_request_caller_id(request),
    "1970-01-01T00:00:01.002Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let foreign = @host.prepare_source_free_client_request_identity(
    prepared, authority, "mixed-policy-foreign",
  ).unwrap()
  assert_eq(@host.prepared_client_captured_prefix_count(prepared), 0)
  assert_true(@host.prepared_client_has_checked_sources(prepared))
  for offered in [request, foreign] {
    assert_false(
      native_local_run_policy_compilation_original(
        prepared,
        offered,
        compiled,
        None,
        definition,
      ),
    )
  }
}

///|
#cfg(target="js")
test "a later checked Source still requires current read authority before publication" {
  let prepared = mixed_source_policy_program()
  assert_eq(@host.prepared_client_captured_prefix_count(prepared), 0)
  let (capture, close, _, wire) = open_source_policy_https_test(prepared)
  defer close()
  let allowed = wire.replace(old="delegate", new="allow")
  let revoked = wire.replace(old="delegate", new="deny")
  for (effective, expected) in [(allowed, true), (revoked, false)] {
    let result = capture
      .with_original_read(_ => {
        let write = capture
          .admit_configured_https_write_in_original_read(
            "operator",
            () => Some(@utf8.encode(effective)),
            "selected-realization",
          )
          .unwrap()
        let policy = capture
          .bind_configured_https_write_policy_in_original_read(write)
          .unwrap()
        capture.source_refs_allowed_before_selection(policy, prepared)
      })
      .unwrap()
    assert_eq(result.unwrap(), expected)
  }
}

///|
fn source_policy_compilation(
  prepared : @host.PreparedClientProgram,
  scope : String,
) -> @host.ClientCompiledRun {
  let manifests = @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let tasks = @host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @host.prepared_client_values_sequence_limits(prepared),
    1000,
    1000,
    65536,
    8192,
    64,
  ).unwrap()
  @host.issue_client_task_compiled_run(
    prepared,
    tasks,
    scope,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
}

///|
fn source_policy_delegation_account(
  prepared : @host.PreparedClientProgram,
  connection : String,
  read~ : (String, String)? = None,
) -> String {
  let selected = @host.client_direct_acquisition_occurrence_subject(
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap(),
    0,
  ).unwrap()
  let source = @planning.selected_source_evidence_facts(selected.source).unwrap()
  let (read_connection, resource) = read.unwrap_or(
    (connection, source.source_ref),
  )
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"read","outcome":"delegate","principal":{"any_of":["operator"]},"connection":{"any_of":["SELECTED"]},"resource":{"any_of":["SOURCE"]},"operation":{"any_of":["read"]},"exclusions":[]},{"entry_id":"read-run","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["CONNECTION"]},"resource":{"any_of":["run"]},"operation":{"any_of":["read"]},"exclusions":[]},{"entry_id":"write","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["CONNECTION"]},"resource":{"any_of":["selected-realization"]},"operation":{"any_of":["write"]},"exclusions":[]}]}
  wire
  .replace_all(old="CONNECTION", new=connection)
  .replace(old="\"SELECTED\"", new=Json::string(read_connection).stringify())
  .replace(old="\"SOURCE\"", new=Json::string(resource).stringify())
}

///|
fn source_policy_decision_request(
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  account : @authorization.AdmittedAccountConfiguration,
  connection : String,
) -> (@host.ClientSourceAcquisitionOriginal, @authorization.DecisionRequest) raise {
  let principal = "operator"
  let occurrences = @host.select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let selected = @host.client_direct_acquisition_occurrence_subject(
    occurrences, 0,
  ).unwrap()
  let facts = @planning.selected_source_evidence_facts(selected.source).unwrap()
  let tuple : @authorization.AccessTuple = {
    principal,
    connection,
    resource: facts.source_ref,
    operation: "read",
  }
  let source : @host.ClientSourceAcquisitionOriginal = {
    coordinates: [0, 0, 0],
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    source_view_contract_cid: facts.source_view_contract_cid,
    whole_input: false,
    selection_cids: [
      "sha256:" + "c".repeat(64),
      "sha256:" + "d".repeat(64),
      "sha256:" + "e".repeat(64),
    ],
    read_tuple_cid: @host.client_source_acquisition_read_tuple_cid(tuple).unwrap(),
    physical_binding_cid: "sha256:" + "1".repeat(64),
    connector_id: "policy-source",
    connector_registration: "fixture",
    connector_revision: "fixture",
    binding_cid: "sha256:" + "2".repeat(64),
  }
  guard @authorization.evaluate_account(account, tuple) is Delegate(matched) else {
    fail("Source Account did not delegate the checked read")
  }
  let subject_cid = @host.client_source_acquisition_subject_cid(source).unwrap()
  let context_cid = @host.client_request_scope_cid(request)
  let decision = @authorization.prepare_decision_request(
    matched,
    configuration_cid=account.configuration_cid(),
    boundary=Acquisition,
    subject_cid~,
    context_cid~,
    answering_authorities=["host-policy"],
  ).unwrap()
  (source, decision)
}

///|
fn source_policy_delegation(
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  account : @authorization.AdmittedAccountConfiguration,
  connection : String,
) -> @host.ClientSourceDelegationOriginal raise {
  let (source, decision) = source_policy_decision_request(
    prepared, request, account, connection,
  )
  let subject = decision.subject()
  let tuple = subject.tuple
  let subject_cid = subject.subject_cid
  let context_cid = subject.context_cid
  let answer = @authorization.admit_host_answer(
    decision,
    Permit({ subject: decision.subject(), authority: "host-policy", }, []),
  ).unwrap()
  let accepted = @authorization.bind_dispatch_authorization(
    account,
    tuple,
    Acquisition,
    subject_cid,
    context_cid,
    delegated_action=Some(answer),
  ).unwrap()
  @host.prepare_client_source_delegation_original(
    prepared,
    request,
    definition,
    {
      environment_cid: @host.prepared_client_check_environment_cid(prepared),
      acquisitions: [source],
    },
    [Some(accepted)],
    tuple.principal,
    [tuple],
    (_, _, _) => Ok(()),
  ).unwrap()
}

///|
test "Source delegation commits with the Run and cold reads preserve its unstarted claim" {
  let name = "source-delegation-admission-original"
  let (database, journal, epoch, reference) = submitted_test_setup(name)
  let (intent, _, prepared) = source_policy_preparation()
  let scope = "sha256:" + "a".repeat(64)
  let request = prepare_native_local_values_submission_identity(
    prepared, scope, reference,
  ).unwrap()
  let compiled = source_policy_compilation(prepared, scope)
  let definition = @host.issue_client_compiled_run_definition(
    compiled,
    "local",
    reference.request_id,
    "1970-01-01T00:00:01.002Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let account = @authorization.admit_account_configuration_json(
    source_policy_delegation_account(prepared, "cli"),
  ).unwrap()
  let original = source_policy_delegation(
    prepared, request, definition, account, "cli",
  )
  let mutation = original.mutation_for(request, definition).unwrap()
  journal
  .record_submitted_intent(epoch, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let accept = current => {
    journal.accept_original_submitted_run(
      epoch,
      reference,
      @host.client_submitted_intent_cid(intent),
      request,
      definition,
      scope,
      true,
      request_observed_at=Some(1002.0),
      source_delegation=Some(original),
      current_fence=Some(current),
      operations=standalone_journal_access(database),
    )
  }
  let fences = Ref(0)
  assert_true(
    accept(() => {
      fences.val += 1
      fences.val == 1
    })
    is Err(AuthorizationDenied),
  )
  assert_true(journal.retained(request).unwrap() is None)
  assert_true(
    database.read(mutation.target.namespace_name, mutation.target.key)
    is Err(@sqlite.NotFound),
  )
  assert_true(accept(() => true).unwrap().run_admission is Some(_))
  assert_true(accept(() => true).unwrap().run_admission is Some(_))
  journal
  .reserve_dispatch_with_operations(
    request,
    true,
    operations=standalone_journal_access(database),
  )
  .unwrap()
  |> ignore
  database.close_checked().unwrap()
  let restored = epoch_test_database(name)
  let cold = open_native_client_run_journal(restored, 8).unwrap()
  defer restored.close_checked().unwrap() |> ignore
  let before = cold.retained(request).unwrap().unwrap()
  assert_true(before.dispatch_reserved)
  assert_false(before.physical_start_claimed)
  let reads = Ref(0)
  assert_true(
    @host.read_client_source_delegation_original(
      request,
      before.definition,
      (table, key, limit) => {
        reads.val += 1
        restored
        .read_with_body_limit(table, key, limit)
        .map(row => Some({ key, revision: row.revision, body: row.body, }))
      },
      (_, _, _) => true,
      @sqlite.Collision,
    )
    is Ok(Some(_)),
  )
  assert_eq(reads.val, 1)
  let after = cold.retained(request).unwrap().unwrap()
  assert_eq(after.revision, before.revision)
  assert_false(after.physical_start_claimed)
}

///|
#cfg(target="js")
fn open_source_policy_https_test(
  prepared : @host.PreparedClientProgram,
  read~ : (String, String)? = None,
  filesystem~ : @filesystem.LocalRootPrimitives = @node_filesystem.node_local_filesystem(),
  read_retained_limit? : Int64,
) -> (NativeLocalJournalCapture, () -> Unit, String, String) {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/delegated-source"
  let principal = "operator"
  let connection = "actql-remote-host"
  let scope = @host.client_configured_host_scope_cid(
    path,
    principal,
    None,
    None,
  )
  let wire = source_policy_delegation_account(prepared, connection, read~)
  let resources = open_fixed_test_read_resources(read_retained_limit?)
  let (host, read, pair) = resources.originals().unwrap()
  let opening = prepare_native_local_retained_product_opening(
    path,
    4096,
    host,
    pair,
    read,
    epoch_test_crypto(),
    0L,
    journal_open=@local_journal.open_configured_https_host_journal,
    root_primitives=filesystem,
    shared=true,
  )
  let adopted = Ref(None)
  let (capture, _) = opening
    .open_initial_configured_https_journal(
      parent,
      "delegated-source",
      principal,
      connection,
      scope,
      @utf8.encode(wire),
      "1970-01-01T00:00:01.000Z",
      604800000.0,
      1000,
      67108864L,
      67108864L,
      filesystem.read_effective_account,
      original => adopted.val = Some(original),
    )
    .unwrap()
  (
    capture,
    () => {
      close_original_local_host(
        () => (Some(opening), adopted.val),
        () => None,
        Some(resources),
        issue => issue,
      ).unwrap()
    },
    scope,
    wire,
  )
}

///|
#cfg(target="js")
test "adopted HTTPS settles only an exact delegated Source reservation without a physical claim" {
  let (intent, preparation, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let principal = "operator"
  let connection = "actql-remote-host"
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let current_account = @utf8.encode(wire)
  let compiled = source_policy_compilation(prepared, scope)
  let (_, epoch) = capture
    .with_original_read(_ => {
      capture
      .issue_configured_https_epoch_in_original_read(
        principal, current_account, 1000.0,
      )
      .unwrap()
    })
    .unwrap()
  for name in ["reserved", "claimed", "unreserved", "no-decision"] {
    let reference = prepare_native_client_submission_reference(epoch, name).unwrap()
    let request = prepare_native_local_values_submission_identity(
      prepared, scope, reference,
    ).unwrap()
    let definition = @host.issue_client_compiled_run_definition(
      compiled,
      "local",
      reference.request_id,
      "1970-01-01T00:00:01.002Z",
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let delegated = if name == "no-decision" {
      None
    } else {
      Some(
        source_policy_delegation(
          prepared, request, definition, account, connection,
        ),
      )
    }
    let original = capture
      .with_original_read(_ => {
        let write = capture
          .admit_configured_https_write_in_original_read(
            principal,
            () => Some(current_account),
            "selected-realization",
          )
          .unwrap()
        capture
        .record_submitted_intent_in_original_read(
          principal,
          connection,
          scope,
          reference,
          intent,
          1001.0,
          https_write=Some(write),
          preparing_attempt=Some(("local", name)),
        )
        .unwrap()
        |> ignore
        let original = capture
          .with_original_journal_queries((owner, queries) => {
            let operations = queries.operation_access()
            owner.journal
            .accept_original_submitted_run(
              owner.epoch,
              reference,
              @host.client_submitted_intent_cid(intent),
              request,
              definition,
              scope,
              true,
              request_observed_at=Some(1002.0),
              source_delegation=delegated,
              run_observation_originals=Some(
                @host.capture_client_run_observation_originals(
                  compiled, definition,
                ).unwrap(),
              ),
              current_fence=Some(() => {
                write.current(capture, principal, connection, scope) &&
                delegated
                .map(decision => decision.current_account(account))
                .unwrap_or(true)
              }),
              operations~,
            )
            .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
            .map(accepted => accepted.run_admission.unwrap())
          })
          .unwrap()
        if name != "unreserved" {
          capture
          .with_original_journal_queries((owner, queries) => {
            owner.journal
            .reserve_dispatch_with_operations(
              request,
              true,
              operations=queries.operation_access(),
            )
            .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          })
          .unwrap()
          |> ignore
        }
        original
      })
      .unwrap()
    let observed = capture
      .with_original_read(_ => {
        capture
        .with_original_journal_queries((owner, queries) => {
          owner.journal
          .retained(request, reads=Some(queries.access()))
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        })
        .unwrap()
        .unwrap()
      })
      .unwrap()
    if name == "claimed" {
      // The original claimant wins after the retry has seen an unstarted Run.
      let (claimed, recovered) = capture
        .with_original_read(_ => {
          let write = capture
            .admit_configured_https_write_in_original_read(
              principal,
              () => Some(current_account),
              "selected-realization",
            )
            .unwrap()
          let read = capture
            .admit_submitted_run_read_in_original_read(
              scope,
              principal,
              connection,
              Some(write),
            )
            .unwrap()
          let claimed = capture
            .with_original_journal_queries((owner, queries) => {
              owner.journal
              .claim_physical_start_with_operations(
                request,
                true,
                operations=queries.operation_access(),
              )
              .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
            })
            .unwrap()
          let recovered = capture.recover_delegated_source_pre_dispatch_refusal(
            read,
            reference,
            original,
            prepared,
            () => "1970-01-01T00:00:01.004Z",
            () => true,
            Some(write),
          )
          (claimed, recovered)
        })
        .unwrap()
      assert_true(claimed)
      assert_true(recovered is Ok(true))
    }
    if name == "reserved" {
      let live_account = Ref(current_account)
      let recover = selection_current => {
        capture
        .with_original_read(_ => {
          let write = capture
            .admit_configured_https_write_in_original_read(
              principal,
              () => Some(live_account.val),
              "selected-realization",
            )
            .unwrap()
          let read = capture
            .admit_submitted_run_read_in_original_read(
              scope,
              principal,
              connection,
              Some(write),
            )
            .unwrap()
          capture.recover_delegated_source_pre_dispatch_refusal(
            read,
            reference,
            original,
            prepared,
            () => "1970-01-01T00:00:01.004Z",
            selection_current,
            Some(write),
          )
        })
        .unwrap()
      }
      let fences = Ref(0)
      let refused = recover(() => {
        fences.val += 1
        fences.val == 1
      })
      assert_eq(fences.val, 2)
      assert_true(refused is Err(Journal(AuthorizationDenied)))
      let denied_write = @utf8.encode(
        wire.replace(
          old="\"entry_id\":\"write\",\"outcome\":\"allow\"",
          new="\"entry_id\":\"write\",\"outcome\":\"deny\"",
        ),
      )
      fences.val = 0
      let revoked = recover(() => {
        fences.val += 1
        if fences.val == 2 {
          live_account.val = denied_write
        }
        true
      })
      assert_eq(fences.val, 2)
      assert_true(revoked is Err(Journal(AuthorizationDenied)))
      let (unchanged, state) = capture
        .with_original_read(_ => {
          capture.with_original_journal_queries((owner, queries) => {
            owner.journal
            .saved_run_state_locked(
              reference,
              request,
              reads=Some(queries.access()),
            )
            .map(pair => (pair.1, pair.0.run_state_original))
            .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          })
        })
        .unwrap()
        .unwrap()
      assert_eq(unchanged.revision, observed.revision)
      assert_false(unchanged.physical_start_claimed)
      assert_true(state is None)
    }
    let retry = () => {
      capture
      .with_original_read(_ => {
        let write = capture
          .admit_configured_https_write_in_original_read(
            principal,
            () => Some(current_account),
            "selected-realization",
          )
          .unwrap()
        let policy = capture
          .bind_configured_https_write_policy_in_original_read(write)
          .unwrap()
        capture.begin_prepared_local_submission(
          {
            authority: AdoptedPolicy(policy, { name: None, restart: None, }),
            scope,
            reference,
            preparation,
            intent,
            preparing_attempt: ("local", name),
          },
          () => 1004.0,
          {
            clock: () => "1970-01-01T00:00:01.004Z",
            bind_publisher: (_, _) => {
              abort("a Source retry must not open its publisher")
            },
            read_error: issue => issue,
            save_error: issue => issue,
          },
        )
      })
      .unwrap()
    }
    for _ in 0..<2 {
      match retry() {
        Ok(PrepareRun(_)) if name == "no-decision" => ()
        Ok(ExistingRun(admission, retained, None)) if name != "no-decision" => {
          assert_eq(retained.wire, reference.wire)
          assert_eq(admission.run_definition_cid, original.run_definition_cid)
          assert_eq(admission.revision, original.revision)
        }
        Err(Recording(Journal(Journal(AuthorizationDenied)))) =>
          fail("Retry lost write or RunRead authority: " + name)
        Err(Recording(Journal(Journal(CapacityExceeded)))) =>
          fail("Retry could not fund the original refusal: " + name)
        Err(Recording(Journal(Journal(CustodyLost)))) =>
          fail("Retry lost exact Journal custody: " + name)
        Ok(PrepareRun(_)) => fail("Retry attempted a new preparation: " + name)
        _ =>
          fail("Retry did not preserve the original Source admission: " + name)
      }
    }
    let (record, run, claimed_after) = capture
      .with_original_read(_ => {
        capture
        .with_original_journal_queries((owner, queries) => {
          let reads = Some(queries.access())
          owner.journal
          .saved_run_state_locked(reference, request, reads~)
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          .map(pair => {
            let claimed = if name == "reserved" {
              Some(
                owner.journal
                .claim_physical_start_with_operations(
                  request,
                  true,
                  operations=queries.operation_access(),
                )
                .unwrap(),
              )
            } else if name == "no-decision" {
              let operations = queries.operation_access()
              let original_reads = operations.reads
              let ordinary = {
                ..operations,
                reads: {
                  ..original_reads,
                  read: (table, key) => {
                    if table == "client_submitted_intents" {
                      abort(
                        "ordinary physical start must not read a Submission",
                      )
                    }
                    (original_reads.read)(table, key)
                  },
                  read_bounded: (table, key, limit) => {
                    if table == "client_submitted_intents" {
                      abort(
                        "ordinary physical start must not read a Submission",
                      )
                    }
                    (original_reads.read_bounded)(table, key, limit)
                  },
                  before_submitted_decode: Some(_ => {
                    abort(
                      "ordinary physical start must not decode a Submission",
                    )
                  }),
                },
              }
              let first = owner.journal
                .claim_physical_start_with_operations(
                  request,
                  true,
                  operations=ordinary,
                )
                .unwrap()
              if owner.journal
                .claim_physical_start_with_operations(
                  request,
                  true,
                  operations=ordinary,
                )
                .unwrap() {
                abort("ordinary physical start must claim only once")
              }
              Some(first)
            } else {
              None
            }
            (pair.0, pair.1, claimed)
          })
        })
        .unwrap()
      })
      .unwrap()
    assert_eq(run.dispatch_reserved, observed.dispatch_reserved)
    assert_eq(
      run.revision,
      observed.revision +
      (if name == "reserved" || name == "claimed" { 1L } else { 0L }),
    )
    assert_eq(run.physical_start_claimed, name == "claimed")
    if name == "reserved" {
      guard capture.opening is JournalAcquired(host) else {
        fail("missing original Journal")
      }
      let (saved, _) = restore_native_saved_run_state(
        record,
        run,
        standalone_journal_access(host.database).reads,
      ).unwrap()
      let wire = saved.unwrap().wire()
      guard @json.parse(wire) is Object(fields) &&
        fields.get("control") is Some(Object(control)) else {
        fail("Expected the original confirmed Source control")
      }
      assert_eq(fields.get("status"), Some(Json::string("failed")))
      guard fields.get("result_availability") is Some(Object(results)) else {
        fail("Expected availability for the checked Source result")
      }
      assert_eq(results.length(), 1)
      assert_true(results.get("out") is Some(_))
      assert_eq(control.get("physical_stop"), Some(Json::string("confirmed")))
      assert_eq(saved.unwrap().control_revision(), run.revision)
      assert_eq(claimed_after, Some(false))
    } else {
      assert_true(record.run_state_original is None)
      if name == "no-decision" {
        assert_eq(claimed_after, Some(true))
      }
    }
  }
}

///|
#cfg(target="js")
async test "adopted Source answer binds the original acquisition and rechecks the configured Account" {
  let (_, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let current = Ref(@utf8.encode(wire))
  let (_, epoch) = capture
    .with_original_read(_ => {
      capture
      .issue_configured_https_epoch_in_original_read(
        "operator",
        current.val,
        1000.0,
      )
      .unwrap()
    })
    .unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "source-decision",
  ).unwrap()
  let request = prepare_native_local_values_submission_identity(
    prepared, scope, reference,
  ).unwrap()
  let changed = prepare_native_local_values_submission_identity(
    prepared,
    scope,
    prepare_native_client_submission_reference(epoch, "other").unwrap(),
  ).unwrap()
  let (source, decision) = source_policy_decision_request(
    prepared, request, account, "actql-remote-host",
  )
  let calls = Ref(0)
  let port : NativeLocalSourceHostAnswer = offered => {
    calls.val += 1
    Permit({ subject: offered.subject(), authority: "host-policy", }, [])
  }
  let (invoke, admit, wrong_request, wrong_source, before_selection) = capture
    .with_original_read(_ => {
      let write = capture
        .admit_configured_https_write_in_original_read(
          "operator",
          () => Some(current.val),
          "selected-realization",
          source_answer=Some(port),
        )
        .unwrap()
      let policy = capture
        .bind_configured_https_write_policy_in_original_read(write)
        .unwrap()
      let before_selection = capture.source_refs_allowed_before_selection(
        policy, prepared,
      )
      let source_decision = write.source_decision().unwrap()
      let (invoke, admit) = source_decision
        .prepare_source_decision(request, source, decision)
        .unwrap()
      (
        invoke,
        admit,
        source_decision.prepare_source_decision(changed, source, decision),
        source_decision.prepare_source_decision(
          request,
          { ..source, physical_binding_cid: "sha256:" + "f".repeat(64), },
          decision,
        ),
        before_selection,
      )
    })
    .unwrap()
  assert_true(before_selection is Ok(false))
  assert_true(wrong_request is None)
  assert_true(wrong_source is None)
  assert_eq(calls.val, 0)
  let answer = invoke()
  assert_eq(calls.val, 1)
  let (accepted, foreign) = capture
    .with_original_read(_ => {
      (
        admit(answer),
        admit(
          Permit({ subject: decision.subject(), authority: "unregistered", }, []),
        ),
      )
    })
    .unwrap()
  guard accepted is Some(permit) &&
    @authorization.dispatch_authorization_basis(permit)
    is HostPermit(subject, "host-policy", _) else {
    fail("The scoped Host answer did not admit the original Source")
  }
  assert_eq(subject.context_cid, @host.client_request_scope_cid(request))
  assert_true(foreign is None)
  current.val = @utf8.encode(
    wire.replace(old="\"entry_id\":\"read\"", new="\"entry_id\":\"read-new\""),
  )
  assert_true(capture.with_original_read(_ => admit(answer)).unwrap() is None)
  assert_eq(calls.val, 1)
}

///|
fn selection_test_project(port : NativeLocalSiteSources?) -> NativeLocalFileRun {
  let file = NativeLocalFileRun::new()
  file.project_site = port.bind(site => {
    combine_native_local_site_sources([site])
  })
  file
}

///|
fn fixture_model_source_progress(
  prepared : @host.PreparedClientProgram,
  pending : @strategy_view.SourceOccurrenceAddress?,
) -> @host.ClientRunSourceProgress {
  let graph = @host.prepared_client_graph(prepared)
  let rows = graph
    .source_occurrence_addresses()
    .map(address => {
      let (stage, input, lookup) = match address {
        @strategy_view.DirectInput(stage~, input~) => (stage, input, "null")
        @strategy_view.LookupInput(stage~, input~, step~) =>
          (stage, input, step.to_string())
      }
      let position = if pending == Some(address) {
        "\"not_started\""
      } else {
        "\"received\",\"sha256:" + "a".repeat(64) + "\",\"2\""
      }
      "[" +
      stage.to_string() +
      "," +
      input.to_string() +
      "," +
      lookup +
      "," +
      position +
      "]"
    })
    .collect()
  @host.read_client_run_source_progress_from_graph(
    "[" + rows.join(",") + "]",
    graph,
    65536,
    8192,
    (_, _, _) => true,
  ).unwrap()
}

///|
fn fixture_received_model_readers(
  binding : NativeLocalModelSource,
  prepared : @host.PreparedClientProgram,
) -> NativeLocalRequestSourceReaders {
  binding.recovery_readers(
    fixture_model_source_progress(prepared, None),
    Ok(None),
  )
}
