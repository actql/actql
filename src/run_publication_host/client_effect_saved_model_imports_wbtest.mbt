///|
// Seal the same Model invocation with its checked empty Source inventory.
fn issue_source_free_model_client_effect_evidence(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  saved_scope~ : ClientInferSavedCallScope? = None,
  before_body~ : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)? = None,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  guard same_model_test_saved_scope(call_scope.saved_origin, saved_scope) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  issue_single_model_member_for_test(
    compiled,
    { scope: call_scope, sources: None, inputs: Captured(None), },
    model,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    before_body,
  )
}

///|
// The existing actual compiler/Values fixture supplies explicit semantic Scope
// DATA. These checks establish original-context identity/currentness only;
// they are not Source/Model execution, funding or an imported-evidence success.
fn saved_model_imported_scope_test_fixture(
  available : () -> Bool,
) -> (ClientCompiledRun, ClientInferCallScope, ClientInferSavedCallScope) raise {
  let (compiled, scope, _) = model_local_invocation_fixture()
  let definition = issue_client_compiled_run_definition(
    compiled, "saved-model-imports", "same-original-run", "2026-10-15T00:00:00.000Z",
    "2026-10-16T00:00:00.000Z",
  ).unwrap()
  let saved : ClientInferSavedCallScope = {
    compiled,
    definition,
    occurrence: scope.plan.occurrence,
    plan: scope.plan,
    artifact: scope.artifact,
    effective: scope.effective,
    named_sources: scope.named_sources.to_owned(),
    result_inputs: [],
    available,
  }
  (compiled, scope, saved)
}

///|
test "saved Model imported context keeps original Scope and refuses foreign equal-looking owners" {
  let calls = Ref(0)
  let (compiled, scope, saved) = saved_model_imported_scope_test_fixture(() => {
    calls.val += 1
    true
  })
  assert_true(saved_model_imported_scope_matches(compiled, scope, saved))
  assert_eq(calls.val, 1)
  let (foreign, foreign_scope, foreign_saved) = saved_model_imported_scope_test_fixture(() => {
      abort("foreign original must refuse before its custody callback")
    },
  )
  assert_false(saved_model_imported_scope_matches(foreign, scope, saved))
  assert_false(
    saved_model_imported_scope_matches(compiled, foreign_scope, saved),
  )
  assert_false(
    saved_model_imported_scope_matches(compiled, scope, foreign_saved),
  )
  // Equal admitted wire is not the retained nominal evidence original.
  let replacement = @publication.admit_run_evidence_value(
    @publication.run_evidence_value_name(saved.artifact),
    @publication.run_evidence_value_json(saved.artifact),
    10000,
    1000,
    20,
  ).unwrap()
  assert_false(
    saved_model_imported_scope_matches(
      compiled,
      { ..scope, artifact: replacement, },
      saved,
    ),
  )
  assert_eq(calls.val, 1)
}

///|
test "saved Model imported context rechecks original custody and never grants after its retirement" {
  let current = Ref(true)
  let calls = Ref(0)
  let (compiled, scope, saved) = saved_model_imported_scope_test_fixture(() => {
    calls.val += 1
    current.val
  })
  assert_true(saved_model_imported_scope_matches(compiled, scope, saved))
  current.val = false
  assert_false(saved_model_imported_scope_matches(compiled, scope, saved))
  assert_eq(calls.val, 2)
}

///|
test "saved Model imported context refuses a foreign occurrence with otherwise identical originals" {
  let calls = Ref(0)
  let (compiled, scope, saved) = saved_model_imported_scope_test_fixture(() => {
    calls.val += 1
    true
  })
  let (_, _, foreign) = saved_model_imported_scope_test_fixture(() => false)
  assert_false(
    saved_model_imported_scope_matches(compiled, scope, {
      ..saved,
      occurrence: foreign.occurrence,
    }),
  )
  assert_eq(calls.val, 0)
}

///|
test "restored source-free Model evidence keeps the original empty acquisition and saved custody" {
  let (_, allowed, definition, _) = selected_infer_original_fixture()
  let policy = serialization_plan_test_policy()
  let compiled = client_effect_allowed_infer_run_with_policy_body(
    allowed,
    Some(@publication.captured_effect_dependency_body_cid(policy)),
    Some(@publication.captured_effect_dependency_body_json(policy)),
    10000,
    1000,
    20,
  ).unwrap()
  let (plan, occurrence) = client_effect_compilation_infer_original(
    allowed.compilation,
  ).unwrap()
  let (_, scope, model) = model_local_invocation_for(compiled, plan, occurrence)
  let live = Ref(true)
  let saved : ClientInferSavedCallScope = {
    compiled,
    definition,
    occurrence,
    plan,
    artifact: scope.artifact,
    effective: scope.effective,
    named_sources: [],
    result_inputs: [],
    available: () => live.val,
  }
  let restored = { ..scope, saved_origin: Some(saved), }
  let retention = product_expiry_original_retention(product_test_originals())
  let initial = issue_source_free_model_client_effect_evidence(
    compiled, scope, model, retention, 10000, 1000, 20,
  ).unwrap()
  let acquired = issue_source_free_model_client_effect_evidence(
    compiled,
    restored,
    model,
    retention,
    10000,
    1000,
    20,
    saved_scope=Some(saved),
  ).unwrap()
  assert_eq(acquired.unit.invocation.wire, initial.unit.invocation.wire)
  assert_eq(
    @publication.publication_contract_json(acquired.unit.scope),
    @publication.publication_contract_json(initial.unit.scope),
  )
  assert_true(acquired.unit.direct.is_empty())
  let substituted = { ..saved, available: () => true, }
  assert_true(
    issue_source_free_model_client_effect_evidence(
      compiled,
      restored,
      model,
      retention,
      10000,
      1000,
      20,
      saved_scope=Some(substituted),
    )
    is Err(Invocation(ForeignCapturedInput)),
  )
  assert_true(
    issue_source_free_model_client_effect_evidence(
      compiled,
      restored,
      model,
      retention,
      10000,
      1000,
      20,
      saved_scope=Some(saved),
      before_body=Some((kind, _, _) => {
        if kind == "acquisition_scope" {
          live.val = false
        }
        true
      }),
    )
    is Err(Invocation(ForeignCapturedInput)),
  )
  assert_false(live.val)
}

///|
test "saved Model imported Source join rejects another actual capture with equal logical rows" {
  // Reuse the existing actual Whole-capture fixture, with its explicit Source
  // metadata ports. This is a capture/semantic join control, not normal IO.
  let document =
    #|{"version":"actql/0.1","id":"saved-source-join","stages":[{"id":"joined","inputs":{"left_rows":{"connector":"crm/main","resource":"r"},"right_rows":{"connector":"crm/right","resource":"r"}},"from":"left_rows","steps":[{"join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"value":"left.id"}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"joined":{"from":{"stage":"joined","result":"out"}}}}
  let environment = admit_client_check_environment(
    bound_effect_source_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    client_standard_effect_computation_limits(),
  ).unwrap()
  let left = combined_unit_whole_capture(prepared, Ref(true), 0)
  let right = combined_unit_whole_capture(prepared, Ref(true), 1)
  assert_eq(
    @query.captured_source_relation_logical_cid(left.1),
    @query.captured_source_relation_logical_cid(right.1),
  )
  assert_false(
    @query.captured_source_relation_identity_matches_source(left.1, right.0),
  )
  let facts = @planning.source_acquisition_evidence_facts(left.2).unwrap()
  let saved = @publication.admit_model_source_observation(
    left.3,
    left.4,
    facts.source_ref,
    facts.source_contract_cid,
    "sha256:" + "a".repeat(64),
    facts.source_data_policy_cid,
    "2026-11-11T00:00:01.000Z",
    "2026-11-11T00:00:01.000Z",
  ).unwrap()
  assert_true(saved_model_imported_observation_matches(saved, left.4, left.3))
  assert_false(
    saved_model_imported_observation_matches(saved, right.4, right.3),
  )
  assert_false(saved_model_imported_observation_matches(saved, left.4, right.3))
}

///|
test "saved Model Scope reads only the direct Result name from two Unit imports" {
  let document =
    #|{"version":"actql/0.1","id":"saved-direct-result","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"seed_rows"},{"from":"seed_rows","assert_rows":{"unique_by":["id"]},"as":"checked"}],"results":{"rows":{"from":"checked","fields":["id","text"]}}},{"id":"classify","inputs":{"ancestor_rows":{"result":{"stage":"seed","result":"rows"}},"direct_rows":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"ancestor_rows","select":["id"],"as":"side"},{"from":"direct_rows","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"from":"inferred","join":{"with":"side","kind":"inner","max_output_rows":2,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","outcome":"left.outcome","value":"left.value"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"classify","result":"rows"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(document))
  let graph = prepared_client_graph(prepared)
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_eq(client_infer_occurrence_result_import_bound(occurrence), 2)
  assert_eq(client_infer_occurrence_result_import_count(occurrence), 1)
  let provenance = occurrence.input.provenance
  assert_true(
    effect_model_result_receiver(provenance, occurrence.task, 0)
    is OtherUnitInput,
  )
  assert_true(
    effect_model_result_receiver(provenance, occurrence.task, 1) is ModelPort,
  )
  // The first declaration belongs to the neighboring Task.
  assert_true(client_infer_direct_result_interface(occurrence, 0) is None)
  assert_eq(
    client_infer_direct_result_interface(occurrence, 1).map(port => {
      port.input_name
    }),
    Some("direct_rows"),
  )
  let side_task = @strategy.graph_stage_operation_task(
    graph,
    occurrence.stage,
    0,
  ).unwrap()
  assert_true(
    client_graph_unit_result_import_edge(graph, side_task, 0) is Some(_),
  )
  let result_cid = "sha256:" + "b".repeat(64)
  let manifest_cid = "sha256:" + "c".repeat(64)
  let entry =
    $|{"name":"direct_rows","result_artifact_cid":"\{result_cid}","producer_local_manifest_cid":"\{manifest_cid}"}
  let read = body => {
    read_saved_infer_scope_result_inputs(
      occurrence,
      parse_plan_identity_value(body, 10000, 1000, 20),
    )
  }
  let (saved, names) = read("[" + entry + "]").unwrap()
  assert_eq(saved, [("direct_rows", result_cid, manifest_cid)])
  assert_eq(names.length(), 1)
  assert_true(names.contains("direct_rows"))
  assert_true(
    read_saved_infer_scope_result_inputs(occurrence, None) is Err(ForeignInput),
  )
  assert_true(read("[]") is Err(ForeignInput))
  let side = entry.replace(old="direct_rows", new="ancestor_rows")
  assert_true(read("[" + side + "]") is Err(ForeignInput))
  assert_true(read("[" + entry + "," + side + "]") is Err(ForeignInput))
  assert_true(read("[" + entry + "," + entry + "]") is Err(ForeignInput))
}

///|
test "saved Model Scope keeps the checked Result through an intervening Compute task" {
  let document =
    #|{"version":"actql/0.1","id":"saved-inherited-result","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"seed_rows"},{"from":"seed_rows","assert_rows":{"unique_by":["id"]},"as":"checked"}],"results":{"rows":{"from":"checked","fields":["id","text"]}}},{"id":"classify","inputs":{"incoming":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"incoming","select":["id","text"],"as":"filtered"},{"from":"filtered","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"}],"results":{"rows":{"from":"inferred","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"classify","result":"rows"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(document))
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_eq(client_infer_occurrence_result_import_count(occurrence), 0)
  let provenance = occurrence.input.provenance
  assert_eq(provenance.result_import_ordinals().to_owned(), [0])
  assert_true(
    effect_model_result_receiver(provenance, occurrence.task, 0)
    is CommittedPredecessor,
  )
  let original = provenance.result_imports()[0]
  assert_true(original.receiver.consumer < occurrence.task)
  assert_eq(original.interface.input_name, "incoming")
  let (ordinary_values, names) = read_saved_infer_scope_result_inputs(
    occurrence,
    None,
  ).unwrap()
  assert_true(ordinary_values.is_empty())
  assert_true(names.is_empty())
  let artifact = "sha256:" + "a".repeat(64)
  let manifest = "sha256:" + "b".repeat(64)
  let entry =
    $|{"name":"incoming","result_artifact_cid":"\{artifact}","producer_local_manifest_cid":"\{manifest}"}
  let read = body => {
    read_saved_infer_scope_result_inputs(
      occurrence,
      parse_plan_identity_value(body, 10000, 1000, 20),
    )
  }
  assert_eq(read("[" + entry + "]").unwrap().0, [
    ("incoming", artifact, manifest),
  ])
  assert_true(
    read("[" + entry.replace(old="incoming", new="rows") + "]")
    is Err(ForeignInput),
  )
  assert_true(read("[" + entry + "," + entry + "]") is Err(ForeignInput))
}

///|
test "one Model Unit selects direct and predecessor Result imports by their original ordinals" {
  let document =
    #|{"version":"actql/0.1","id":"mixed-receiving-result","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"seed_rows"},{"from":"seed_rows","assert_rows":{"unique_by":["id"]},"as":"checked"}],"results":{"rows":{"from":"checked","fields":["id","text"]}}},{"id":"classify","inputs":{"ancestor_rows":{"result":{"stage":"seed","result":"rows"}},"direct_rows":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"ancestor_rows","select":["id","text"],"as":"side"},{"from":"direct_rows","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"direct"},{"from":"side","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inherited"}],"results":{"first":{"from":"direct","fields":["id","outcome"]},"second":{"from":"inherited","fields":["id","outcome"]}}}],"results":{"first":{"from":{"stage":"classify","result":"first"}},"second":{"from":{"stage":"classify","result":"second"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(document))
  guard prepared_client_composed_infer_occurrences(prepared).unwrap()
    is [direct, inherited] else {
    fail("expected both original Model occurrences")
  }
  assert_eq(direct.stage, inherited.stage)
  assert_true(direct.task < inherited.task)
  let direct_ports = direct.input.provenance
  let inherited_ports = inherited.input.provenance
  assert_true(
    effect_model_result_receiver(direct_ports, direct.task, 1) is ModelPort,
  )
  assert_true(
    effect_model_result_receiver(direct_ports, direct.task, 0) is OtherUnitInput,
  )
  assert_true(
    effect_model_result_receiver(inherited_ports, inherited.task, 0)
    is CommittedPredecessor,
  )
  assert_true(
    effect_model_result_receiver(inherited_ports, inherited.task, 1)
    is OtherUnitInput,
  )
}

///|
// Both producers retain the same checked rows and manifest across a second
// decode. Each restored port belongs only to the Read that issued it.
fn check_restored_result_port_owner(
  saved : ClientInferSavedCallScope,
  snapshot : String,
  authority : String,
  receipt : @execution.CompletedRelationExportReceipt,
  sources : ClientInferComposedSources?,
  live : ClientInferResultArtifactInput,
  restored : ClientInferResultArtifactInput,
) -> Unit raise {
  let other = read_client_infer_saved_call_scope(
    saved.compiled,
    saved.definition,
    saved.occurrence,
    saved.plan,
    snapshot,
    authority,
    saved.available,
  ).unwrap()
  assert_false(physical_equal(other, saved))
  assert_eq(other.result_inputs, saved.result_inputs)
  assert_true(physical_equal(live.input, restored.input))
  assert_eq(
    client_infer_result_artifact_original_cids(live),
    client_infer_result_artifact_original_cids(restored),
  )
  for pair in [(other, restored), (saved, live)] {
    let (owner, port) = pair
    assert_true(
      restore_client_infer_call_scope(
        owner,
        restored.input,
        receipt,
        sources~,
        result_inputs=[port],
      )
      is Err(ForeignInput),
    )
  }
}
