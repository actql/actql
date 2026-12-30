///|
#cfg(target="js")
fn checked_single_effect_binding_refusal() -> (
  @host.ClientSubmittedIntent,
  @local.ClientInstalledManagedRunIssue,
) raise {
  let declared = @rows.generate_row_declaration(
    "crm",
    "crm",
    "crm/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        fields: [{ name: "value", value_type: "string", nullable: false, }],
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
  let original = @json.parse(native_client_effect_fixture_environment_wire)
  guard original is Object(environment) &&
    environment["mapping_contracts"] is Array([Object(mapping)]) else {
    fail("expected a checked Environment fixture")
  }
  let manifest_cid = "sha256:db3e82a913e1616d9106cea9d3a534537dc20829c214866ebb03e04c315b8081"
  assert_eq(declared.manifest_entry_cid, manifest_cid)
  environment["connector_manifest"] = {
    "version": "actql-connectors/0.1",
    "connectors": [@json.parse(declared.manifest_entry)],
  }
  // The existing CREATE Mapping is unchanged except for the connector
  // version. Both fixture CIDs were calculated from canonical JSON.
  mapping["connector_manifest_cid"] = Json::string(manifest_cid)
  mapping["mapping_contract_cid"] = Json::string(
    "sha256:0be07ba4872e382b5ea198f3e969c44b4e2634eda37914eb97063df0fc9ab4f8",
  )
  let (schemas, capabilities) = @rows.row_declaration_evidence_members(declared)
  environment["connector_catalogs"] = source_policy_members([declared.catalog])
  environment["contract_registry"] = source_policy_members(declared.contracts)
  environment["source_views"] = source_policy_members(declared.view_bodies)
  environment["schema_snapshots"] = source_policy_members(schemas)
  environment["connector_capabilities"] = source_policy_members(capabilities)
  let wire = runtime_operator_fixture(original.stringify())
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("expected the Effect environment evidence identity")
  }
  let checked = @host.admit_client_check_environment(
    wire,
    evidence,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  guard checked is Some(checked) else {
    let bytes = @utf8.encode(wire)
    if @environment.read(
        bytes,
        evidence,
        @host.client_check_environment_wire_limits(bytes.length()),
      )
      is Err(issue) {
      fail(@debug.to_string(issue))
    }
    fail("could not admit the Effect environment")
  }
  let document =
    #|{"version":"actql/0.1","id":"missing-bound-effect-input","stages":[{"id":"source","inputs":{"input":{"connector":"crm","resource":"records"}},"steps":[{"select":["value"],"as":"selected"}],"effects":{"save":{"create":{"from":{"result":"out"},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}},"results":{"out":{"from":"selected","fields":["value"]}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" + document + ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = prepare_native_client_submitted_program(
    intent,
    checked,
    None,
    [],
    @host.client_standard_effect_computation_limits(),
  ).unwrap()
  guard preparation.preparation is EffectComputation(prepared) else {
    fail("expected an Effect with one checked acquisition")
  }
  let selection = select_native_local_registered_effect_inputs(prepared).unwrap()
  assert_true(selection.empty_inputs() is None)
  let readers = NativeLocalFileRun::new().request_source_readers(
    None,
    None,
    declarations=None,
  )
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  guard selection.bind_readers(readers, None, contracts)
    is Err(SourceInputUnavailable(0, 0) as issue) else {
    fail("the checked occurrence must refuse its unavailable reader")
  }
  (intent, issue)
}

///|
#cfg(target="js")
test "Effect preparation stores confirmed compilation and Plan refusals on the same submission" {
  let (intent, _, prepared) = source_policy_preparation()
  let (binding_intent, binding_refusal) = checked_single_effect_binding_refusal()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let account = @utf8.encode(wire)
  let compilation_problem = ("ACTQL_E_PREPARATION_FAILED", "operation_failed")
  let unsupported = ("ClientProgramUnsupported", "implementation_limit")
  let problems : Array[(NativeLocalEffectPreparationIssue, (String, String))] = [
    (Compilation(Compilation(Graph(ContractMismatch))), compilation_problem),
    (SourceSelection(SourceOccurrence(UnsupportedShape)), compilation_problem),
    (Construction(Managed(Unsupported)), unsupported),
    (RegisteredPlan(Unsupported), unsupported),
    (SourceBinding(binding_refusal), unsupported),
    (ImplementationUnavailable, unsupported),
  ]
  let observations = []
  capture
  .with_original_read(_ => {
    let (_, epoch) = capture
      .issue_configured_https_epoch_in_original_read(
        "operator", account, 1000.0,
      )
      .unwrap()
    let write = capture
      .admit_configured_https_write_in_original_read(
        "operator",
        () => Some(account),
        "selected-realization",
      )
      .unwrap()
    let policy = capture
      .bind_configured_https_write_policy_in_original_read(write)
      .unwrap()
    for index, item in problems {
      let (issue, problem) = item
      let nonce = "effect-preparation-phase-" + index.to_string()
      let reference = prepare_native_client_submission_reference(epoch, nonce).unwrap()
      let original = capture
        .record_submitted_intent_in_original_read(
          "operator",
          "actql-remote-host",
          scope,
          reference,
          if issue is SourceBinding(_) {
            binding_intent
          } else {
            intent
          },
          1001.0,
          https_write=Some(write),
          preparing_attempt=Some(("local", nonce)),
        )
        .unwrap()
      guard capture.record_effect_preparation_refusal(
          policy,
          RetainedEffectRun,
          issue,
          () => 1002.0,
        )
        is Ok(None) else {
        abort("Unexpected refusal for an already started Run")
      }
      for
        uncertain in [
          NativeLocalEffectPreparationIssue::SourceSelection(
            SourceOccurrence(ForeignRequest),
          ),
          SourceSelection(OriginalProtocols),
          RegisteredPlan(ForeignOriginal),
          SourceBinding(ForeignOriginal),
          SourceBinding(CleanupPending),
          Construction(Managed(CleanupPending)),
          Adoption(Body(BorrowReturned)),
          Adoption(Plan(Unsupported)),
        ] {
        guard capture.record_effect_preparation_refusal(
            policy,
            OriginalEffectSubmission(original),
            uncertain,
            () => 1002.0,
          )
          is Ok(None) else {
          abort("Unexpected refusal for an unconfirmed preparation outcome")
        }
      }
      let saved = capture
        .record_effect_preparation_refusal(
          policy,
          OriginalEffectSubmission(original),
          issue,
          () => 1002.0,
        )
        .unwrap()
        .unwrap()
      let disclosed = capture
        .read_policy_preparation_refusal_in_original_read(policy, scope, saved)
        .unwrap()
      observations.push(
        (reference, original.revision, saved, disclosed, problem),
      )
    }
  })
  .unwrap()
  assert_eq(observations.length(), problems.length())
  for (reference, before, saved, disclosed, problem) in observations {
    assert_eq(saved.reference.wire, reference.wire)
    assert_eq(saved.revision, before + 1L)
    assert_true(saved.run_admission is None)
    assert_eq(disclosed.phase, "preparation_failed")
    assert_eq(disclosed.problem, problem)
  }
  let reopened = capture
    .with_original_read(_ => {
      let write = capture
        .admit_configured_https_write_in_original_read(
          "operator",
          () => Some(account),
          "selected-realization",
        )
        .unwrap()
      observations.map(observation => {
        let (reference, _, saved, _, problem) = observation
        let observed = capture
          .lookup_submitted_intent_in_original_read(
            "operator",
            "actql-remote-host",
            scope,
            reference,
            1003.0,
            https_write=Some(write),
            namespace_id=Some("local"),
          )
          .unwrap()
        guard observed is Submitted(original) else {
          abort("Expected the same stored refusal")
        }
        (saved, original, problem)
      })
    })
    .unwrap()
  for (saved, original, problem) in reopened {
    assert_eq(original.reference.wire, saved.reference.wire)
    assert_eq(original.revision, saved.revision)
    assert_eq(original.preparation_problem, Some(problem))
    assert_true(original.run_admission is None)
  }
}

///|
#cfg(target="js")
test "registered Effect preparation borrows Runtime assets before yielding its original Read" {
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let runtime = local_runtime_empty(
    Some((host, read)),
    original_resources=Some(pair),
  )
  let assets = @host.client_local_product_assets()
  runtime.assets = Some(assets)
  runtime.installed_contracts = Some(
    @local.prepare_installed_sequence_contracts(
      assets.registry,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap(),
  )
  runtime.ready = true
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    native_client_effect_fixture_document +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = native_client_effect_fixture_preparation(intent)
  guard preparation.preparation is EffectComputation(prepared) else {
    fail("expected the original checked Effect")
  }
  let plan : NativeRegisteredEffectPlan = { members: [], }
  let selection = select_native_local_registered_effect_inputs(prepared).unwrap()
  let inputs = selection.empty_inputs().unwrap()
  let readers = NativeLocalFileRun::new().request_source_readers(
    None,
    None,
    declarations=None,
  )
  let recovered = selection
    .bind_readers(readers, None, runtime.installed_contracts.unwrap())
    .unwrap()
  for original in [inputs, recovered] {
    assert_true(physical_equal(original.prepared, prepared))
    assert_true(original.ordered.is_empty())
    assert_true(original.direct is None && original.protocols is None)
    assert_true(original.project_selection is None && original.sites is None)
    assert_true(original.installed_environment is None)
  }
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let route = runtime
    .registered_file_effect_route_in_original_read(plan, inputs)
    .unwrap()
  assert_true(
    host.observe_local_host_consuming_read_scope(pair, read) is Ok(ReadEntered),
  )
  host.leave_local_host_phase(pair).unwrap()
  assert_true(
    route is RegisteredFileEffect(original) &&
    physical_equal(original.plan, plan) &&
    physical_equal(original.inputs, inputs),
  )
  runtime.close().unwrap()
  assert_true(
    runtime.registered_file_effect_route_in_original_read(plan, inputs)
    is Err(Runtime),
  )
  resources.close().unwrap()
}
