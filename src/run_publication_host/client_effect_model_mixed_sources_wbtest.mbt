///|
// Real checked mixed ports and original captures. Synthetic observation DATA
// and explicit read ports do not establish a Host, Model call or Store ACK.
fn mixed_model_source_fixture(
  following~ : Bool = false,
  live~ : Ref[Bool]? = None,
  reversed~ : Bool = false,
  inline_amount~ : Int32 = 7,
) -> (
  PreparedClientEffectComputation,
  ClientInferOccurrence,
  Array[
    (
      @query.CapturedInputSource,
      @query.CapturedSourceRelationIdentity,
      @acquisition.SourceAcquisition,
      @publication.RunEvidenceValue,
      @publication.RunEvidenceValue,
    ),
  ],
) raise {
  let prepared = prepare_model_source_fixture(following, false, reversed~)
  let occurrence = prepared_client_effect_infer_occurrences(prepared).unwrap()[0]
  let imported = combined_unit_whole_capture(
    prepared,
    live.unwrap_or(Ref(true)),
    0,
  )
  let inline = combined_unit_whole_capture(
    prepared,
    live.unwrap_or(Ref(true)),
    0,
    stage=1,
    amount=inline_amount,
  )
  let originals = infer_scope_expected_sources(occurrence)
    .unwrap()
    .map(port => if port.0 == "rows" { imported } else { inline })
  (prepared, occurrence, originals)
}

///|
fn prepare_model_source_fixture(
  following : Bool,
  direct : Bool,
  reversed~ : Bool = false,
) -> PreparedClientEffectComputation raise {
  let base = admit_client_check_environment(
    bound_effect_source_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let environment = client_composed_effect_test_environment(base)
  let document =
    #|{"version":"actql/0.1","id":"mixed-model-ports","stages":[{"id":"source","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"from":"remote","steps":[{"select":["id","amount"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","amount"]}}},{"id":"model","inputs":{"rows":{"result":{"stage":"source","result":"out"}},"inline":{"connector":"crm/right","resource":"r"}},"from":"rows","steps":[{"join":{"with":"inline","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"value":"left.id"}},"as":"joined"},{"derive":{"text":{"literal":"hello"},"model_key":{"literal":"original-key"}},"as":"derived"},{"assert_rows":{"unique_by":["model_key"]},"as":"keyed"},{"infer":{"contract":"model-task:risk-score.v1","key":"model_key","input":{"text":{"field":"text"}}},"as":"inferred"},{"join":{"with":"keyed","kind":"inner","on":[{"left":"model_key","right":"model_key"}],"max_output_rows":4,"select":{"value":"right.value","outcome":"left.outcome"}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value","outcome"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"model","result":"out"}}}}
  let document = if reversed {
    guard @json.parse(document) is Object(program) &&
      program["stages"] is Array(stages) &&
      stages[1] is Object(model) &&
      model["steps"] is Array(steps) &&
      steps[0] is Object(first) &&
      first["join"] is Object(join) else {
      fail("original mixed JOIN")
    }
    model["from"] = Json::string("inline")
    join["with"] = Json::string("rows")
    join["select"] = @json.parse("{\"value\":\"right.id\"}")
    Json::object(program).stringify()
  } else {
    document
  }
  let document = if following {
    guard @json.parse(document) is Object(program) &&
      program["stages"] is Array(stages) &&
      stages[1] is Object(first) else {
      fail("original mixed Program")
    }
    let effects = first["effects"]
    first.remove("effects") |> ignore
    let next = @json.parse(
      "{\"id\":\"following\",\"inputs\":{\"rows\":{\"result\":{\"stage\":\"model\",\"result\":\"out\"}}},\"steps\":[{\"derive\":{\"text\":{\"literal\":\"later\"},\"model_key\":{\"literal\":\"later-key\"}},\"as\":\"derived\"},{\"assert_rows\":{\"unique_by\":[\"model_key\"]},\"as\":\"keyed\"},{\"infer\":{\"contract\":\"model-task:risk-score.v1\",\"key\":\"model_key\",\"input\":{\"text\":{\"field\":\"text\"}}},\"as\":\"inferred\"},{\"join\":{\"with\":\"keyed\",\"kind\":\"inner\",\"on\":[{\"left\":\"model_key\",\"right\":\"model_key\"}],\"max_output_rows\":4,\"select\":{\"value\":\"right.value\",\"outcome\":\"left.outcome\"}},\"as\":\"selected\"}],\"results\":{\"out\":{\"from\":\"selected\",\"fields\":[\"value\",\"outcome\"]}}}",
    )
    guard next is Object(next_fields) else { fail("next original Model") }
    next_fields["effects"] = effects
    stages.push(next)
    program["results"] = @json.parse(
      "{\"published\":{\"from\":{\"stage\":\"following\",\"result\":\"out\"}}}",
    )
    Json::object(program).stringify()
  } else {
    document
  }
  let document = if direct {
    guard @json.parse(document) is Object(program) &&
      program["stages"] is Array(stages) &&
      stages[0] is Object(source) &&
      stages[1] is Object(model) &&
      model["steps"] is Array(steps) else {
      fail("original Source and Model stages")
    }
    model["inputs"] = source["inputs"]
    model["from"] = Json::string("remote")
    let projection =
      #|{"derive":{"value":"id"},"as":"joined"}
    steps[0] = @json.parse(projection)
    program["stages"] = Json::array(stages[1:].to_owned())
    Json::object(program).stringify()
  } else {
    document
  }
  match
    prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      client_standard_effect_computation_limits(),
    ) {
    Ok(value) => value
    Err(Syntax(issue)) =>
      fail("mixed fixture syntax: " + @debug.to_string(issue))
    Err(Candidate(@checked.Computation(issue))) => {
      let diagnostic = @checked.construction_failure_diagnostic(issue)
      fail(
        "mixed fixture computation " +
        (match issue {
          @checked.LocalConstructionFailure::Source(_) => "Source"
          @checked.LocalConstructionFailure::Closure(_) => "Closure"
          @checked.LocalConstructionFailure::Units(_) => "Units"
          _ => "Other"
        }) +
        " " +
        @debug.to_string(@checked.diagnostic_category(diagnostic)) +
        " " +
        @checked.diagnostic_location(diagnostic)
        .map(@checked.diagnostic_location_source_path)
        .unwrap_or("no-location") +
        " " +
        @debug.to_string(
          @checked.diagnostic_location(diagnostic).bind(
            @checked.diagnostic_location_path,
          ),
        ),
      )
    }
    Err(Candidate(_)) => fail("mixed fixture other Candidate")
    Err(Static(issue)) => {
      let label = match issue {
        @stage_results.Results(_) => "Results"
        @stage_results.MappingShapes(_) => "MappingShapes"
        @stage_results.MappingRules(_) => "MappingRules"
        @stage_results.MappingLiterals(_) => "MappingLiterals"
        _ => "Other"
      }
      fail("mixed fixture Static " + label)
    }
    Err(Graph(issue)) => fail("mixed fixture Graph: " + @debug.to_string(issue))
    Err(_) => fail("mixed fixture other preparation")
  }
}

///|
// Exercise the inventory projection on real issued Relation bodies. The
// imported producer is held fixed while a checked inline read changes. The
// selected Direct keeps its acquisition ordinal even when issued on its own.
fn assert_mixed_model_acquisition_relations(
  imported : ClientEffectModelAcquiredEvidence,
) -> Unit raise {
  let inherited = effect_model_acquired_relation_cids(imported.unit).unwrap()
  assert_eq(inherited.length(), 1)
  for reversed in [false, true] {
    let snapshots = []
    for inline_amount in [7, 8] {
      let (prepared, occurrence, originals) = mixed_model_source_fixture(
        reversed~,
        inline_amount~,
      )
      let sources = test_admit_client_infer_composed_whole_sources(
        occurrence,
        originals.map(value => value.0),
        originals.map(value => value.1),
        originals.map(value => value.2),
        originals.map(value => value.4),
        originals.map(value => value.3),
        "sha256:" + "a".repeat(64),
        "2026-11-11T00:00:01.000Z",
        "2026-11-11T00:00:02.000Z",
      ).unwrap()
      let inline_slot = sources.ports
        .iter()
        .find_first(port => port.1 == "inline")
        .unwrap().0
      let inline = sources.inputs[inline_slot]
      let program = @checked.effect_program_static_checked_computation(
        prepared.candidate,
      )
      let ancestor_slot = sources.ports
        .iter()
        .find_first(port => port.1 == "rows")
        .unwrap().0
      let ancestor = sources.inputs[ancestor_slot]
      let unit = occurrence.stage
      let calls = Ref(0)
      let selected = saved_model_direct_source_inputs(program, unit, sources, input => {
        calls.val += 1
        physical_equal(input, ancestor)
      }).unwrap()
      assert_eq(calls.val, 1)
      assert_eq(selected.length(), 1)
      if !reversed {
        assert_true(inline_slot > 0)
      }
      assert_true(physical_equal(selected[0], inline))
      assert_true(
        saved_model_direct_source_inputs(program, unit, sources, input => {
          physical_equal(input, inline)
        })
        is Err(Invocation(ForeignResultImport)),
      )
      let missing_inline = {
        ..sources,
        inputs: Map([(ancestor_slot, ancestor)]),
      }
      assert_true(
        saved_model_direct_source_inputs(program, unit, missing_inline, input => {
          physical_equal(input, ancestor)
        })
        is Err(Invocation(ForeignSourceObservation)),
      )
      let source = @publication.model_source_observation_originals(
          inline.observation,
        ).0
      let invocation = issue_client_local_unit_invocation(
        prepared,
        unit,
        @checked.unit_definition_cid(program, unit).unwrap(),
        @checked.unit_used_values_cid(program, unit).unwrap(),
        @checked.unit_contracts_cid(program, unit).unwrap(),
        @checked.checked_local_policy_cid(program),
        [@publication.run_evidence_value_identity(source)],
        100000,
        10000,
        100,
      ).unwrap()
      let build_direct = before_body => {
        build_model_effect_direct_sources(
          invocation,
          selected
          .iter()
          .map(input => ClientEffectModelDirectInput::{ sources, input, }),
          imported.unit.retention,
          100000,
          10000,
          100,
          before_body~,
        )
      }
      let backed_kinds : Array[String] = []
      let direct = build_direct(
        Some((kind, shape, _) => {
          backed_kinds.push(kind)
          shape.bytes > 0 && shape.nodes > 0
        }),
      ).unwrap()
      assert_eq(direct.length(), 1)
      assert_true(physical_equal(direct[0].identity, inline.identity))
      for kind in ["request_values", "ordering_evidence"] {
        let position = backed_kinds.search(kind).unwrap()
        let entered : Array[String] = []
        let refused = build_direct(
          Some((actual, _, _) => {
            entered.push(actual)
            actual != kind
          }),
        )
        assert_true(refused is Err(Invocation(Encoding)))
        assert_eq(entered, backed_kinds[:position + 1].to_owned())
      }
      let direct_cid = @publication.publication_contract_identity(
        direct[0].relation,
      )
      let expected = [inherited[0], direct_cid]
      expected.sort_by(@canonical_value.compare_utf16)
      for scope_imports in [imported.unit.scope_imports, []] {
        let acquired = { ..imported.unit, direct, scope_imports, }
        assert_eq(effect_model_acquired_relations(acquired).unwrap().count(), 2)
        assert_eq(
          effect_model_acquired_relation_cids(acquired).unwrap(),
          expected,
        )
      }
      snapshots.push(direct_cid)
    }
    assert_not_eq(snapshots[0], snapshots[1])
  }
}

///|
test "one original Result import and one inline Source retain both Model source ports" {
  let (_, occurrence, originals) = mixed_model_source_fixture()
  let direct = select_client_direct_acquisition_occurrences(
    occurrence.owner,
    1000000,
  ).unwrap()
  let decided = test_bound_source_receivers(direct, slot => {
    originals.get(slot).map(original => Whole(original.2))
  })
  let admit = fn(
    values : Array[
      (
        @query.CapturedInputSource,
        @query.CapturedSourceRelationIdentity,
        @acquisition.SourceAcquisition,
        @publication.RunEvidenceValue,
        @publication.RunEvidenceValue,
      ),
    ],
  ) {
    admit_client_infer_composed_whole_sources(
      occurrence,
      decided,
      values.map(value => value.0),
      values.map(value => value.1),
      values.map(value => value.2),
      values.map(value => value.4),
      values.map(value => value.3),
      "sha256:" + "a".repeat(64),
      "2026-11-11T00:00:01.000Z",
      "2026-11-11T00:00:02.000Z",
    )
  }
  assert_eq(
    infer_scope_expected_sources(occurrence).unwrap().map(value => value.0),
    ["rows", "inline"],
  )
  let accepted = admit(originals)
  assert_true(accepted is Ok(_))
  assert_eq(
    client_infer_composed_source_observations(accepted.unwrap()).length(),
    2,
  )
  assert_true(admit([originals[1], originals[0]]) is Err(_))
  assert_true(admit([originals[0], originals[0]]) is Err(_))
  let (_, _, foreign) = mixed_model_source_fixture()
  assert_true(admit([originals[0], foreign[1]]) is Err(_))
}

///|
test "inline Source and original import closure survives the following Model boundary" {
  let (_, occurrence, originals) = mixed_model_source_fixture(following=true)
  let accepted = test_admit_client_infer_composed_whole_sources(
    occurrence,
    originals.map(value => value.0),
    originals.map(value => value.1),
    originals.map(value => value.2),
    originals.map(value => value.4),
    originals.map(value => value.3),
    "sha256:" + "a".repeat(64),
    "2026-11-11T00:00:01.000Z",
    "2026-11-11T00:00:02.000Z",
  ).unwrap()
  let second = prepared_client_composed_infer_occurrences(occurrence.owner).unwrap()[1]
  assert_true(
    occurrence.stage < second.stage,
    msg="checked Model stages: " +
      @debug.to_string(
        (
          client_infer_occurrence_coordinates(occurrence),
          client_infer_occurrence_coordinates(second),
        ),
      ),
  )
  let program = @strategy.graph_program(occurrence.owner.graph)
  assert_true(
    @checked.unit_result_import_count(program, second.stage) == Some(1),
    msg="checked second Model imports: " +
      @debug.to_string(
        (
          @checked.unit_count(program),
          @checked.unit_result_import_count(program, second.stage),
        ),
      ),
  )
  guard client_infer_composed_source_origin(occurrence) is Some(first_origin) &&
    client_infer_composed_source_origin(second) is Some(second_origin) else {
    fail("both Models must retain their original source boundary")
  }
  let coordinates = client_infer_occurrence_coordinates(occurrence)
  assert_eq(client_infer_occurrence_coordinates(first_origin), coordinates)
  assert_eq(client_infer_occurrence_coordinates(second_origin), coordinates)
  assert_true(client_infer_composed_sources_matches(accepted, second))
  assert_eq(
    infer_scope_expected_sources(second).unwrap().map(value => value.0),
    ["rows", "inline"],
  )
}

///|
test "publication origin projection retains checked inheritance without another Source current observation" {
  let live = Ref(true)
  let (_, first, originals) = mixed_model_source_fixture(
    following=true,
    live=Some(live),
  )
  let sources = test_admit_client_infer_composed_whole_sources(
    first,
    originals.map(value => value.0),
    originals.map(value => value.1),
    originals.map(value => value.2),
    originals.map(value => value.4),
    originals.map(value => value.3),
    "sha256:" + "a".repeat(64),
    "2026-11-11T00:00:01.000Z",
    "2026-11-11T00:00:02.000Z",
  ).unwrap()
  let second = prepared_client_composed_infer_occurrences(first.owner).unwrap()[1]
  assert_true(
    client_infer_composed_source_origin_matches(sources.occurrence, first),
  )
  assert_true(
    client_infer_composed_source_origin_matches(sources.occurrence, second),
  )
  assert_false(client_infer_composed_source_origin_matches(second, first))
  let (_, foreign, _) = mixed_model_source_fixture(following=true)
  assert_false(client_infer_composed_source_origin_matches(foreign, second))
  assert_false(client_infer_composed_source_origin_matches(first, foreign))
  // The live boundary still refuses a retired Source. The publication metadata
  // projection does not descend to that callback or turn its answer into Allow.
  live.val = false
  assert_false(client_infer_composed_sources_matches(sources, second))
  assert_true(
    client_infer_composed_source_origin_matches(sources.occurrence, second),
  )
}

///|
test "inherited keyed observation rejects a foreign or released original response holding" {
  let (compiled, definition, plan) = client_model_read_test_run(
    "retained-keyed",
  )
  let limits : @resources.LedgerLimits = {
    planning_work: 3,
    attempts: 2,
    holdings: 3,
    transfer_bytes: 11L,
    retained_bytes: 10L,
    execution_bytes: 7L,
  }
  let ledger = @resources.create_ledger(limits).unwrap()
  let foreign = @resources.create_ledger(limits).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
  let scope = begin_client_model_read_scope(
    compiled, definition, plan, ledger, bootstrap, 2, 1, 0,
  ).unwrap()
  let reservation = @resources.reserve_attempt(ledger, 0L, 0L, 0L).unwrap()
  let holding = @resources.retain_allocation(ledger, reservation, 0L).unwrap()
  let other_reservation = @resources.reserve_attempt(foreign, 0L, 0L, 0L).unwrap()
  let other_holding = @resources.retain_allocation(
    foreign, other_reservation, 0L,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    client_composed_keyed_retained_scope_current(
      scope, compiled, definition, plan, ledger, holding,
    ),
  )
  assert_false(
    client_composed_keyed_retained_scope_current(
      scope, compiled, definition, plan, ledger, other_holding,
    ),
  )
  assert_false(
    client_composed_keyed_retained_scope_current(
      scope, compiled, definition, plan, foreign, other_holding,
    ),
  )
  let (other, other_definition, other_plan) = client_model_read_test_run(
    "foreign-retained-keyed",
  )
  assert_false(
    client_composed_keyed_retained_scope_current(
      scope, other, other_definition, other_plan, ledger, holding,
    ),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  @resources.release_allocation(ledger, holding).unwrap()
  assert_false(
    client_composed_keyed_retained_scope_current(
      scope, compiled, definition, plan, ledger, holding,
    ),
  )
  @resources.settle_reservation(ledger, reservation).unwrap()
  @resources.release_allocation(foreign, other_holding).unwrap()
  @resources.settle_reservation(foreign, other_reservation).unwrap()
  assert_true(
    finish_client_model_read_scope(scope, compiled, definition, plan, true).unwrap(),
  )
  assert_false(
    client_composed_keyed_retained_scope_current(
      scope, compiled, definition, plan, ledger, holding,
    ),
  )
}

///|
test "Effect plans retain a same-stage Source before either a successor Model or final publication" {
  for following in [false, true] {
    for direct in [true, false] {
      let prepared = prepare_model_source_fixture(following, direct)
      let plans = prepared_client_effect_infer_occurrences(prepared).unwrap()
      assert_eq(plans.length(), if following { 2 } else { 1 })
      let first = plans[0]
      assert_true(client_infer_occurrence_has_checked_sources(first))
      let program = @strategy.graph_program(first.owner.graph)
      assert_eq(
        @checked.unit_result_import_count(program, first.stage),
        Some(if direct { 0 } else { 1 }),
      )
      assert_eq(first.stage, if direct { 0 } else { 1 })
      if direct {
        let direct_inputs = select_client_effect_direct_acquisition_occurrences(
          prepared,
          client_standard_effect_computation_limits().effects.max_work,
        ).unwrap()
        assert_eq(client_direct_acquisition_occurrence_count(direct_inputs), 1)
        assert_eq(
          client_direct_acquisition_occurrence_subject(direct_inputs, 0).unwrap().stage,
          first.stage,
        )
      }
      if following {
        assert_eq(client_infer_occurrence_result_import_bound(plans[1]), 1)
      }
    }
  }
}

///|
// Real checked Source and Model occurrence, explicit semantic Model observation.
// A saved owner may lend the original Source but cannot invent a Result import.
test "a restored inline Source retains the live Model evidence before and after a successor boundary" {
  for following in [false, true] {
    let prepared = prepare_model_source_fixture(following, true)
    let (allowed, definition) = combined_unit_model_compilation(prepared, true)
    let compiled = client_effect_allowed_component_run(allowed, None)
    let plan = allowed.compilation.compiled.infers[0]
    let occurrence = plan.occurrence
    let (input, identity, acquisition, observation, original) = combined_unit_whole_capture(
      prepared,
      Ref(true),
      0,
      original_catalog=true,
    )
    let sources = test_admit_client_infer_composed_whole_sources(
      occurrence,
      [input],
      [identity],
      [acquisition],
      [original],
      [observation],
      "sha256:" + "a".repeat(64),
      "2026-11-11T00:00:01.000Z",
      "2026-11-11T00:00:02.000Z",
    ).unwrap()
    let (_, base, model) = model_local_invocation_for(
      compiled, plan, occurrence,
    )
    let scope = {
      ..base,
      sources: client_infer_composed_source_observations(sources),
      named_sources: client_infer_composed_named_source_observations(sources),
    }
    let current = Ref(true)
    let saved : ClientInferSavedCallScope = {
      compiled,
      definition,
      occurrence,
      plan,
      artifact: scope.artifact,
      effective: scope.effective,
      named_sources: scope.named_sources.to_owned(),
      result_inputs: [],
      available: () => current.val,
    }
    let retention = product_expiry_original_retention(product_test_originals())
    let live = issue_single_model_client_effect_acquired_evidence(
      compiled, scope, model, sources, retention, 100000, 10000, 100,
    ).unwrap()
    let restored = { ..scope, saved_origin: Some(saved), }
    let resumed = issue_single_model_client_effect_acquired_evidence(
      compiled,
      restored,
      model,
      sources,
      retention,
      100000,
      10000,
      100,
      saved_scope=Some(saved),
    ).unwrap()
    assert_eq(resumed.unit.invocation.wire, live.unit.invocation.wire)
    let catalog = client_effect_acquired_catalog_bodies(
      live.unit.direct[0],
      100000,
      10000,
      100,
    ).unwrap()
    assert_false(catalog.is_empty())
    for acquired in [live, resumed] {
      let originals = client_effect_model_acquired_direct_sources(acquired)
      assert_eq(originals.length(), 1)
      let source = originals[0]
      assert_true(physical_equal(source.identity, identity))
      assert_true(physical_equal(source.invocation, acquired.unit.invocation))
      assert_eq(
        client_effect_acquired_dependency_bodies(source),
        client_effect_acquired_dependency_bodies(live.unit.direct[0]),
      )
      assert_eq(
        client_effect_acquired_catalog_bodies(source, 100000, 10000, 100).unwrap(),
        catalog,
      )
      originals.clear()
      assert_eq(
        client_effect_model_acquired_direct_sources(acquired).length(),
        1,
      )
    }
    assert_eq(
      @publication.publication_contract_json(resumed.unit.scope),
      @publication.publication_contract_json(live.unit.scope),
    )
    let other = { ..saved, named_sources: saved.named_sources.copy(), }
    for owner in [None, Some(other)] {
      assert_true(
        issue_single_model_client_effect_acquired_evidence(
          compiled,
          restored,
          model,
          sources,
          retention,
          100000,
          10000,
          100,
          saved_scope=owner,
        )
        is Err(Invocation(ForeignCapturedInput)),
      )
    }
    assert_true(
      issue_single_model_client_effect_acquired_evidence(
        compiled,
        restored,
        model,
        sources,
        retention,
        100000,
        10000,
        100,
        saved_scope=Some(saved),
        before_body=Some((kind, _, _) => {
          if kind == "acquisition_scope" {
            current.val = false
          }
          true
        }),
      )
      is Err(Invocation(ForeignCapturedInput)),
    )
    assert_false(current.val)
  }
}
