///|
fn request_observation_fixture(
  current~ : () -> Bool = () => true,
) -> (
  ClientRequestPreparation[Array[Int32]],
  ClientProgramCheckPreparation[Array[Int32], Unit],
  Array[Int32],
  ClientRequestTerminalIssue,
) raise {
  let program = @publication_host.client_standard_program_preparation_limits()
  let (parent, child, _, input) = registration_parent_fixture(
    current~,
    text=request_check_wire.replace(old="\"take\":1", new="\"take\":-1"),
    computation_limits=Some(
      (program, @publication_host.client_standard_effect_computation_limits()),
    ),
  )
  let completion = Ok(finish_request_computation_check(parent, input)) catch {
    issue => Err(issue)
  }
  let terminal = match completion {
    Err(issue) => issue
    Ok(_) => fail("the original negative Take must reject")
  }
  (parent, child, input, terminal)
}

///|
fn request_observation_publication(
  child : ClientProgramCheckPreparation[Array[Int32], Unit],
) -> String {
  "{\"environmentCid\":\"" +
  @checked.checking_environment_cid(child.arguments.unwrap().environment) +
  "\",\"aliases\":[]}"
}

///|
fn request_observation_project(
  parent : ClientRequestPreparation[Array[Int32]],
  input : Array[Int32],
  terminal : ClientRequestTerminalIssue,
  publication : String,
) -> Result[String?, ClientRequestPreparationIssue] {
  project_request_check_outcome(
    parent,
    input,
    terminal,
    publication,
    "ctx:" + "a".repeat(64),
    "program",
    "rev:" + "b".repeat(64),
    request_check_wire.length(),
    None,
    0,
    None,
    0,
    "corr:" + "c".repeat(32),
    None,
    installed_keyed_sources=_ => true,
  )
}

///|
test "live Request projection keeps the same refused checker and prevents reentrant prepare or retirement" {
  let action : Ref[(() -> Unit)?] = Ref(None)
  let calls = Ref(0)
  let (parent, child, input, terminal) = request_observation_fixture(current=() => {
    calls.val += 1
    if action.val is Some(run) {
      run()
    }
    true
  })
  let outcome = child.check_outcome.unwrap()
  let registry = child.check_registry.unwrap()
  let publication = request_observation_publication(child)
  let flags = Ref(0)
  action.val = Some(() => {
    if abort_request_preparation_after_cleanup(parent) is Err(WrongPhase) {
      flags.val += 1
    }
    let result = Ok(finish_request_computation_check(parent, input)) catch {
      issue => Err(issue)
    }
    if result is Err(Preparation(WrongPhase)) {
      flags.val += 2
    }
    if request_observation_project(parent, input, terminal, publication)
      is Err(WrongPhase) {
      flags.val += 4
    }
    if (Ok(clear_program_check_preparation(child)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase) {
      flags.val += 8
    }
  })
  let before = @resources.ledger_usage(parent.ledger)
  let previous_calls = calls.val
  let report = request_observation_project(parent, input, terminal, publication)
    .unwrap()
    .unwrap()
  action.val = None
  assert_eq(flags.val, 15)
  assert_eq(calls.val - previous_calls, 1)
  assert_true(report.contains("\"outcome\":\"completed\""))
  assert_true(report.contains("\"verdict\":\"invalid\""))
  assert_true(report.contains("\"context_ref\":\"ctx:" + "a".repeat(64)))
  assert_true(physical_equal(child.check_outcome.unwrap(), outcome))
  assert_true(
    parent.phase == ProgramCheck &&
    child.phase == SemanticCheckRejected &&
    !child.busy,
  )
  assert_true(
    @checked.parsed_check_registry_remaining_work(registry)
    is Err(AlreadyConsumed),
  )
  let after = @resources.ledger_usage(parent.ledger)
  assert_eq(after.planning_work, before.planning_work)
  assert_true(after.reserved_retention_bytes > before.reserved_retention_bytes)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "live Request projection refuses foreign originals and never recreates a retired observation" {
  let (parent, child, input, terminal) = request_observation_fixture()
  let (other, _, foreign_input, foreign_terminal) = request_observation_fixture()
  let publication = request_observation_publication(child)
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    request_observation_project(parent, foreign_input, terminal, publication)
    is Err(ForeignOriginal),
  )
  assert_true(
    request_observation_project(parent, input, foreign_terminal, publication)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  abort_request_preparation_after_cleanup(other).unwrap()
  clear_program_check_preparation(child)
  assert_true(
    request_observation_project(parent, input, terminal, publication)
    is Ok(None),
  )
  // Dropping this controller's DATA is not settlement of the original parent.
  assert_eq(
    @resources.ledger_usage(parent.ledger).live_reservations,
    before.live_reservations,
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(child.check_outcome is None && child.arguments is None)
  assert_true(
    request_observation_project(parent, input, terminal, publication)
    is Ok(None),
  )
}

///|
test "live Request projection backs output before publication decoding and retains original refusal across declined admission" {
  let (parent, child, input, terminal) = request_observation_fixture()
  let arguments = child.arguments.unwrap()
  let source = arguments.source_preparation.unwrap()
  let outcome = child.check_outcome.unwrap()
  let publication = request_observation_publication(child)
  let bytes = request_check_observation_bytes(
    child,
    source,
    outcome,
    publication,
    0L,
    None,
  ).unwrap()
  let (retained, _) = @resources.preparation_capacity_working_extents(
    parent.capacity,
    input,
  ).unwrap()
  let limits = @resources.ledger_limits(parent.ledger)
  let blocker = @resources.reserve_capacity(
    parent.ledger,
    limits.retained_bytes - retained - bytes + 1L,
    0L,
  ).unwrap()
  // A same-length malformed publication would produce a context-failed report
  // if decoding ran first. Capacity refusal must precede that constructor.
  let malformed = "!".repeat(publication.length())
  assert_true(
    request_observation_project(parent, input, terminal, malformed)
    is Err(Capacity(_)),
  )
  assert_true(physical_equal(child.check_outcome.unwrap(), outcome))
  assert_true(parent.phase == ProgramCheck && !child.busy)
  @resources.settle_capacity(parent.ledger, blocker).unwrap()
  let report = request_observation_project(parent, input, terminal, publication)
    .unwrap()
    .unwrap()
  assert_true(report.contains("\"verdict\":\"invalid\""))
  assert_true(physical_equal(child.check_outcome.unwrap(), outcome))
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "completed Request check projects original success before compiler and keeps one current boundary" {
  let calls = Ref(0)
  let action : Ref[(() -> Unit)?] = Ref(None)
  let program = @publication_host.client_standard_program_preparation_limits()
  let (parent, child, _, input) = registration_parent_fixture(
    current=() => {
      calls.val += 1
      if action.val is Some(run) {
        run()
      }
      true
    },
    computation_limits=Some(
      (program, @publication_host.client_standard_effect_computation_limits()),
    ),
  )
  finish_request_computation_check(parent, input)
  let original = child.check_outcome.unwrap()
  assert_true(original is @checked.Checked(_))
  assert_true(parent.compiled_program is None && parent.compiled_effect is None)
  let publication = request_observation_publication(child)
  let blocked = Ref(0)
  action.val = Some(() => {
    if abort_request_preparation_after_cleanup(parent) is Err(WrongPhase) {
      blocked.val += 1
    }
    if (Ok(clear_program_check_preparation(child)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase) {
      blocked.val += 1
    }
  })
  let before = calls.val
  let report = project_request_completed_check_outcome(
      parent,
      input,
      publication,
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      request_check_wire.length(),
      None,
      0,
      None,
      0,
      "corr:" + "c".repeat(32),
      None,
      installed_keyed_sources=_ => true,
    )
    .unwrap()
    .unwrap()
  action.val = None
  assert_eq(calls.val - before, 1)
  assert_eq(blocked.val, 2)
  assert_true(report.contains("\"verdict\":\"verified\""))
  guard @json.parse(report) is Object(root) &&
    root.get("report") is Some(Object(facts)) &&
    facts.get("runnable") is Some(Object(runnable)) else {
    fail("Expected the original typed check report")
  }
  assert_true(runnable.get("verdict") is Some(String("yes")))
  assert_true(parent.compiled_program is None && parent.compiled_effect is None)
  assert_true(physical_equal(child.check_outcome.unwrap(), original))
  assert_true(
    parent.phase == ProgramCheck && child.phase == SemanticCheckComplete,
  )
  let before_usage = @resources.ledger_usage(parent.ledger)
  assert_true(
    project_request_completed_check_outcome(
      parent,
      [999],
      publication,
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      request_check_wire.length(),
      None,
      0,
      None,
      0,
      "corr:" + "c".repeat(32),
      None,
      installed_keyed_sources=_ => true,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before_usage)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(
    project_request_completed_check_outcome(
      parent,
      input,
      publication,
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      request_check_wire.length(),
      None,
      0,
      None,
      0,
      "corr:" + "c".repeat(32),
      None,
      installed_keyed_sources=_ => true,
    )
    is Ok(None),
  )
}

///|
test "bound Model Check reports the installed Content input refusal from the original checked graph" {
  let (environment, _) = effect_model_plan_source()
  let program = @publication_host.client_standard_program_preparation_limits()
  let effect = @publication_host.client_standard_effect_computation_limits()
  let content =
    #|{"version":"actql/0.1","id":"model-content-check","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":7}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":128}},"as":"attachment"},{"assert_rows":{"unique_by":["name"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"text":{"field":"name"}}},"as":"classified"}],"results":{"answer":{"from":"classified","fields":["name","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let values =
    #|{"version":"actql/0.1","id":"model-values-check","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":7,"text":"example"}]},"as":"seed"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"answer":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  for (text, available) in [(content, false), (values, true)] {
    let (parent, child, _, input) = registration_parent_fixture(
      text~,
      environment=Some(environment),
      computation_limits=Some((program, effect)),
    )
    finish_request_computation_check(parent, input)
    let original = child.check_outcome.unwrap()
    prepare_request_static_pure_model_inputs(parent, input)
    let prepared = child.compiled_program.unwrap()
    let occurrences = @publication_host.prepared_client_composed_infer_occurrences(
      prepared,
    ).unwrap()
    assert_eq(occurrences.length(), 1)
    assert_eq(
      installed_checked_models_without_content_supported(
        Pure(prepared),
        occurrences,
      ),
      available,
    )
    assert_eq(
      request_checked_model_tasks_available(parent, input, (_, _) => true),
      available,
    )
    let wire = project_request_completed_check_outcome(
        parent,
        input,
        request_observation_publication(child),
        "ctx:" + "a".repeat(64),
        "program",
        "rev:" + "b".repeat(64),
        text.length(),
        None,
        0,
        None,
        0,
        "corr:" + "c".repeat(32),
        None,
        model_installed=available,
        installed_keyed_sources=_ => true,
      )
      .unwrap()
      .unwrap()
    guard @json.parse(wire) is Object(root) &&
      root.get("report") is Some(Object(report)) &&
      report.get("runnable") is Some(Object(runnable)) else {
      fail("the original Check report must retain the runnable outcome")
    }
    assert_true(report.get("verdict") is Some(String("verified")))
    if available {
      assert_true(runnable.get("verdict") is Some(String("yes")))
      assert_true(runnable.get("reasons") is Some(Array([])))
    } else {
      assert_true(runnable.get("verdict") is Some(String("no")))
      guard runnable.get("reasons") is Some(Array([Object(reason)])) else {
        fail("the installed capability has one public refusal")
      }
      assert_true(reason.get("code") is Some(String("implementation_limit")))
    }
    assert_eq(child._observed_program_compile_calls, 1L)
    assert_true(physical_equal(child.check_outcome.unwrap(), original))
    assert_true(
      parent.compiled_program is None && parent.program_compilation is None,
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "structural Request projection keeps the current fence and rejects callback reentry" {
  let action : Ref[(() -> Unit)?] = Ref(None)
  let calls = Ref(0)
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input, current=() => {
      calls.val += 1
      if action.val is Some(run) {
        run()
      }
      true
    }),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let document = "{\"version\":\"actql/0.1\",\"id\":\"original\"}"
  reserve_request_snapshot(parent, input, 1000L, 1000L).unwrap()
  let (environment, publication) = request_query_publication_fixture()
  let terminal = match
    (Ok(
      prepare_request_native_computation(
        parent,
        input,
        request_native_test_value(document),
        native_json_reader,
        environment,
        publication,
        [],
        @publication_host.client_standard_program_preparation_limits(),
        @publication_host.client_standard_effect_computation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    }) {
    Err(issue) => issue
    Ok(_) => fail("the original malformed Program must reject")
  }
  let child = parent.program_json.unwrap()
  let original = child.structural_issue.unwrap()
  let indexed = child.indexed.unwrap()
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let project = () => {
    project_request_check_outcome(
      parent,
      input,
      terminal,
      wire,
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      document.length(),
      None,
      0,
      None,
      0,
      "corr:" + "c".repeat(32),
      None,
      installed_keyed_sources=_ => true,
    )
  }
  let flags = Ref(0)
  action.val = Some(() => {
    if abort_request_preparation_after_cleanup(parent) is Err(WrongPhase) {
      flags.val += 1
    }
    if clear_program_json_preparation(child) is Err(WrongPhase) {
      flags.val += 2
    }
    if project() is Err(WrongPhase) {
      flags.val += 4
    }
  })
  let before = @resources.ledger_usage(parent.ledger)
  let previous_calls = calls.val
  let report = project().unwrap().unwrap()
  action.val = None
  assert_eq(flags.val, 7)
  assert_eq(calls.val - previous_calls, 1)
  assert_true(report.contains("\"issue\":\"missing_field\""))
  assert_true(report.contains("\"pointer\":\"\""))
  assert_true(physical_equal(child.structural_issue.unwrap(), original))
  assert_true(physical_equal(child.indexed.unwrap(), indexed))
  assert_true(
    parent.phase == ProgramJson && child.phase == Failed && !child.busy,
  )
  let after = @resources.ledger_usage(parent.ledger)
  assert_eq(after.planning_work, before.planning_work)
  assert_true(after.reserved_retention_bytes > before.reserved_retention_bytes)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(child.structural_issue is None && child.indexed is None)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "structural Request report workspace excludes unrelated Program string values" {
  let deltas : Array[Int64] = []
  for size in [1, 8192] {
    let input = [size]
    let parent = begin_request_preparation(
      request_parent_fixture(input),
      input,
      client_local_resource_policy(),
    ).unwrap()
    let document = "{\"version\":\"actql/0.1\",\"id\":\"original\",\"unused\":\"" +
      "x".repeat(size) +
      "\"}"
    reserve_request_snapshot(parent, input, 100000L, 100000L).unwrap()
    let (environment, publication) = request_query_publication_fixture()
    let terminal = match
      (Ok(
        prepare_request_native_computation(
          parent,
          input,
          request_native_test_value(document),
          native_json_reader,
          environment,
          publication,
          [],
          @publication_host.client_standard_program_preparation_limits(),
          @publication_host.client_standard_effect_computation_limits(),
        ),
      ) catch {
        issue => Err(issue)
      }) {
      Err(issue) => issue
      Ok(_) => fail("the same missing stages must reject")
    }
    let before = @resources.ledger_usage(parent.ledger).reserved_retention_bytes
    let report = project_request_check_outcome(
        parent,
        input,
        terminal,
        "{\"environmentCid\":\"" +
        @checked.checking_environment_cid(environment) +
        "\",\"aliases\":[]}",
        "ctx:" + "a".repeat(64),
        "program",
        "rev:" + "b".repeat(64),
        document.length(),
        None,
        0,
        None,
        0,
        "corr:" + "c".repeat(32),
        None,
        installed_keyed_sources=_ => true,
      )
      .unwrap()
      .unwrap()
    assert_true(report.contains("program_structure_invalid"))
    deltas.push(
      @resources.ledger_usage(parent.ledger).reserved_retention_bytes - before,
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
  assert_eq(deltas[0], deltas[1])
}

///|
test "original selector absence uses the same prepared publication Catalog without another resolution" {
  let (environment, wire, publication) = funded_request_source_environment()
  let range = @local_preparation.client_program_check_prepared_source_selector_range(
    environment,
    publication,
    [environment],
  ).unwrap()
  let proof = @local_preparation.client_program_check_source_selector_namespace(
    range,
    "registrations",
    "sha256:" + "d".repeat(64),
    "ctx:" + "a".repeat(64),
    "rev:" + "b".repeat(64),
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"original-selector","stages":[{"id":"main","inputs":{"rows":{"connector":"missing","resource":"r","view":"records"}},"steps":[{"from":"rows","select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"main","result":"out"}}}}
  let (parent, input) = native_driver_parent(document)
  let terminal = match
    (Ok(
      prepare_request_native_computation(
        parent,
        input,
        request_native_test_value(document),
        native_json_reader,
        environment,
        publication,
        [],
        @publication_host.client_standard_program_preparation_limits(),
        @publication_host.client_standard_effect_computation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    }) {
    Err(issue) => issue
    Ok(_) => fail("an unknown Source must reject")
  }
  let project = (proof, receipt) => {
    project_request_check_outcome(
      parent,
      receipt,
      terminal,
      wire,
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      document.length(),
      None,
      0,
      None,
      0,
      "corr:" + "c".repeat(32),
      proof,
      installed_keyed_sources=_ => true,
    )
  }
  let original = project(Some(proof), input).unwrap().unwrap()
  assert_true(original.contains("\"verdict\":\"invalid\""))
  assert_true(original.contains("\"code\":\"source_selector_unregistered\""))
  assert_true(original.contains("\"namespace\":\"registrations\""))
  assert_true(original.contains("\"connector\":\"missing\""))
  assert_true(!original.contains("\"location\""))
  assert_true(project(Some(proof), [1]) is Err(_))
  // Equal complete coverage from a separately parsed Catalog cannot stand
  // in for the actual resolver owner, even with the same Environment/CIDs.
  let independent = @local_preparation.client_program_check_source_selector_namespace(
    @local_preparation.client_program_check_source_selector_range(environment, [
      environment,
    ]).unwrap(),
    "registrations",
    "sha256:" + "d".repeat(64),
    "ctx:" + "a".repeat(64),
    "rev:" + "b".repeat(64),
  ).unwrap()
  let separate = project(Some(independent), input).unwrap().unwrap()
  assert_true(separate.contains("\"verdict\":\"undetermined\""))
  assert_true(!separate.contains("source_selector_unregistered"))
  let hidden = project(None, input).unwrap().unwrap()
  assert_true(hidden.contains("\"verdict\":\"undetermined\""))
  assert_true(!hidden.contains("source_selector_unregistered"))
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(project(Some(proof), input).unwrap() is None)
}

///|
test "prepared selector range rejects foreign originals incomplete coverage and registration budget" {
  let (environment, _, publication) = funded_request_source_environment()
  let (other, _, foreign) = funded_request_source_environment()
  assert_eq(
    @checked.checking_environment_cid(environment),
    @checked.checking_environment_cid(other),
  )
  assert_true(
    @local_preparation.client_program_check_prepared_source_selector_range(
      environment,
      publication,
      [environment],
    )
    is Some(_),
  )
  assert_true(
    @local_preparation.client_program_check_prepared_source_selector_range(
      other,
      publication,
      [other],
    )
    is None,
  )
  assert_true(
    @local_preparation.client_program_check_prepared_source_selector_range(
      environment,
      foreign,
      [environment],
    )
    is None,
  )
  assert_true(
    @local_preparation.client_program_check_prepared_source_selector_range(
      environment,
      publication,
      [],
    )
    is None,
  )
  assert_true(
    @local_preparation.client_program_check_prepared_source_selector_range(
      environment,
      publication,
      Array::make(129, environment),
    )
    is None,
  )
  assert_true(
    @local_preparation.client_program_check_source_selector_range(
      environment,
      Array::make(129, environment),
    )
    is None,
  )
}
