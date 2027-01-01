///|
test "static native Request checks raw large JSON once and compiles only for explain" {
  let (environment, publication) = request_query_publication_fixture()
  let document = " ".repeat(70000) + native_driver_program
  let parameters = " ".repeat(70000) + "{\"n\":9}"
  let (owner, input) = native_driver_parent(document + parameters)
  prepare_request_native_document_check(
    owner,
    input,
    document,
    @frontend.Json,
    Some(parameters),
    None,
    environment,
    publication,
  )
  assert_true(owner.submitted_intent is None && owner.compiled_program is None)
  assert_true(
    owner.program_check.unwrap().check_outcome is Some(@checked.Checked(_)),
  )
  let program = owner.held_program.unwrap()
  let outcome = owner.program_check.unwrap().check_outcome.unwrap()
  let report = project_request_completed_check_outcome(
      owner,
      input,
      "{\"environmentCid\":\"" +
      @checked.checking_environment_cid(environment) +
      "\",\"aliases\":[]}",
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      document.length(),
      None,
      0,
      Some("rev:" + "c".repeat(64)),
      parameters.length(),
      "corr:" + "d".repeat(32),
      None,
      original_parameters=Some(parameters),
      installed_keyed_sources=_ => true,
    )
    .unwrap()
    .unwrap()
  assert_true(report.contains("\"verdict\":\"verified\""), msg=report)
  assert_true(
    physical_equal(owner.program_check.unwrap().check_outcome.unwrap(), outcome),
  )
  let plan = {
    finish_request_checked_computation(owner, input, environment, publication)
    |> ignore
    static_plan_test_wire(
      owner,
      input,
      request_program_module_manifests(),
      false,
      {
        limits: (65536, 8192, 64),
        max_work: 10000,
        model_content_policy_wire: None,
        infers: [],
        debug_entry_installed: false,
        sources: StaticSourcesUnavailable,
      },
    )
  }
  assert_true(plan.contains("actql-plan-view/0.1"), msg=plan)
  assert_true(physical_equal(owner.held_program.unwrap(), program))
  assert_true(
    owner.program_source_free is None && !owner.program_body_attempted,
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "completed static native Check discloses an omitted Source View only for the original visible selection" {
  let (environment, visible, publication) = resident_source_regression_publication()
  let document =
    #|{"version":"actql/0.1","id":"static-default-source-view","stages":[{"id":"capture","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"remote","select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"capture","result":"rows"}}}}
  let (owner, input) = native_driver_parent(document)
  prepare_request_native_document_check(
    owner,
    input,
    document,
    @frontend.Json,
    None,
    None,
    environment,
    publication,
  )
  let project = fn(wire) {
    project_request_completed_check_outcome(
      owner,
      input,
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
      original_document=Some(document),
      installed_keyed_sources=_ => true,
    )
    .unwrap()
    .unwrap()
  }
  let report = project(visible)
  assert_true(report.contains("\"verdict\":\"verified\""), msg=report)
  assert_false(report.contains("unresolved_protected"), msg=report)
  let hidden = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let foreign = visible.replace(
    old="sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
    new="sha256:" + "0".repeat(64),
  )
  for wire in [hidden, foreign] {
    let report = project(wire)
    assert_true(report.contains("\"verdict\":\"undetermined\""), msg=report)
    assert_true(report.contains("unresolved_protected"), msg=report)
  }
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "static native Request preserves Parameters-first malformed input and same typed refusal" {
  let (environment, publication) = request_query_publication_fixture()
  let (owner, input) = native_driver_parent("{ malformed input")
  let result = Ok(
    prepare_request_native_document_check(
      owner,
      input,
      "{ malformed input",
      @frontend.Json,
      Some("{ malformed Parameters"),
      None,
      environment,
      publication,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    result is Err(Preparation(Parameters(@local_preparation.SuppliedSyntax(_)))),
  )
  assert_true(owner.program_json is None && owner.program_check is None)
  assert_true(owner.query_syntax is None && owner.submitted_intent is None)
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "static Native query preserves independent findings at the supplied-value analysis limit" {
  let (environment, publication) = request_query_publication_fixture()
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let parameters = "{\"x\":[" + "1,".repeat(8999) + "1]}"
  for
    (document, unresolved, invalid) in [
      ("SELECT id FROM never_configured", true, false),
      ("SELECT 1 AS id", false, false),
      ("SELECT ", false, true),
    ] {
    let (owner, input) = native_driver_parent(document + parameters)
    let checked = Ok(
      prepare_request_native_document_check(
        owner,
        input,
        document,
        @frontend.Sql,
        Some(parameters),
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
    let report = project_local_bound_check(
      owner,
      input,
      checked,
      document,
      @frontend.Sql,
      Some(parameters),
      None,
      {
        publication_wire: wire,
        reference: "ctx:" + "a".repeat(64),
        revision: "rev:" + "b".repeat(64),
        declarations_revision: None,
        parameters_revision: Some("rev:" + "c".repeat(64)),
        correlation: "corr:" + "d".repeat(32),
        source_namespace: None,
        selector_namespace: None,
        registered_mappings: @local_preparation.RegisteredEffectCheckMappings::empty(),
      },
      installed_keyed_sources=_ => true,
    ).unwrap()
    guard @json.parse(report) is Object(response) &&
      response.get("report") is Some(Object(view)) &&
      view.get("coverage") is Some(Object(coverage)) else {
      fail(report)
    }
    assert_eq(
      view.get("verdict"),
      Some(Json::string(if invalid { "invalid" } else { "undetermined" })),
    )
    assert_eq(
      coverage.get("limits"),
      Some(Json::array([{ "code": Json::string("analysis_budget_exhausted") }])),
    )
    assert_eq(
      coverage.get("unresolved"),
      Some(
        Json::array(
          if unresolved {
            [
              {
                "boundary": Json::string("source_resolution"),
                "reason": Json::string("unresolved_protected"),
              },
            ]
          } else {
            []
          },
        ),
      ),
    )
    if invalid {
      assert_true(report.contains("query_syntax_invalid"), msg=report)
    } else {
      assert_eq(view.get("reasons"), Some(Json::array([])))
    }
    assert_eq(owner._observed_query_parse_calls, 1L)
    assert_eq(owner._observed_query_lower_calls, if invalid { 0L } else { 1L })
    assert_true(owner.program_check is None && owner.submitted_intent is None)
    abort_request_preparation_after_cleanup(owner).unwrap()
    assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  }
}

///|
test "static Native Request keeps SQL and Pipe originals with the public main Result" {
  let (environment, publication) = request_query_publication_fixture()
  for
    (document, format) in [
      ("SELECT @n AS id", @frontend.Sql),
      ("WITH seed AS (SELECT @n AS id) FROM seed |> SELECT id", @frontend.Text),
    ] {
    let (owner, input) = native_driver_parent(document)
    let checked = Ok(
      prepare_request_native_document_check(
        owner,
        input,
        document,
        format,
        Some("{\"n\":7}"),
        Some("{\"n\":{\"type\":\"number\"}}"),
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
    match checked {
      Err(QuerySyntax(Frontend(@frontend.QuerySyntax(issue)))) =>
        fail(@debug.to_string(issue))
      Err(issue) => {
        let original : Error = issue
        fail(@debug.to_string(original))
      }
      Ok(_) => ()
    }
    checked.unwrap()
    let syntax = owner.query_syntax.unwrap().query.unwrap().unwrap()
    assert_true(owner.native_query_declarations is Some(_))
    let plan = {
      finish_request_checked_computation(owner, input, environment, publication)
      |> ignore
      static_plan_test_wire(
        owner,
        input,
        request_program_module_manifests(),
        false,
        {
          limits: (65536, 8192, 64),
          max_work: 10000,
          model_content_policy_wire: None,
          infers: [],
          debug_entry_installed: false,
          sources: StaticSourcesUnavailable,
        },
      )
    }
    assert_true(plan.contains("actql-plan-view/0.1"), msg=plan)
    let graph = @publication_host.prepared_client_graph(
      owner.compiled_program.unwrap(),
    )
    assert_eq(@strategy.graph_result_count(graph), 1)
    assert_eq(@strategy.graph_result_name(graph, 0), Some("main"))
    assert_true(
      physical_equal(
        owner.query_syntax.unwrap().query.unwrap().unwrap(),
        syntax,
      ),
    )
    assert_true(owner.submitted_intent is None && !owner.program_body_attempted)
    abort_request_preparation_after_cleanup(owner).unwrap()
  }
}

///|
test "static native Request foreign input refuses before parser and capacity changes" {
  let (environment, publication) = request_query_publication_fixture()
  let (owner, input) = native_driver_parent("SELECT 2 AS id")
  let before = @resources.ledger_usage(owner.ledger)
  assert_true(
    (Ok(
      prepare_request_native_document_check(
        owner,
        [1],
        "SELECT 2 AS id",
        @frontend.Sql,
        None,
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), before)
  assert_true(owner.query_syntax is None && owner.program_json is None)
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_true(
    (Ok(
      prepare_request_native_document_check(
        owner,
        input,
        "SELECT 2 AS id",
        @frontend.Sql,
        None,
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(WrongPhase)),
  )
}

///|
test "static native Request retains explicit root NULL as an invalid supplied original" {
  let (environment, publication) = request_query_publication_fixture()
  let (owner, input) = native_driver_parent(native_driver_program)
  let result = Ok(
    prepare_request_native_document_check(
      owner,
      input,
      native_driver_program,
      @frontend.Json,
      Some("null"),
      None,
      environment,
      publication,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    owner.native_parameters is Some(original) && @decode.is_null(original),
  )
  assert_true(result is Err(CheckOutcome(@checked.Rejected(_))))
  assert_true(owner.compiled_program is None && owner.submitted_intent is None)
  abort_request_preparation_after_cleanup(owner).unwrap()
}

///|
test "static native Request preserves original private Source and authored Effect reports" {
  let (environment, publication) = request_query_publication_fixture()
  let protected_document = "{\"version\":\"actql/0.1\",\"id\":\"static-private-source\",\"stages\":[{\"id\":\"s\",\"inputs\":{\"rows\":{\"connector\":\"private\",\"resource\":\"missing\",\"view\":\"v\"}},\"steps\":[{\"from\":\"rows\",\"select\":[\"id\"],\"as\":\"r\"}],\"results\":{\"out\":{\"from\":\"r\",\"fields\":[\"id\"]}}}],\"results\":{\"answer\":{\"from\":{\"stage\":\"s\",\"result\":\"out\"}}}}"
  let effect = native_driver_program.replace(
    old="\"results\":{\"rows\":",
    new="\"effects\":{\"save\":{\"create\":{\"target\":\"connector://private/missing\",\"mapping\":\"mapping:missing.v1\",\"from\":{\"result\":\"rows\"}}}},\"results\":{\"rows\":",
  )
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let context = "ctx:" + "a".repeat(64)
  let revision = "rev:" + "b".repeat(64)
  let correlation = "corr:" + "c".repeat(32)
  for document in [protected_document, effect] {
    let expected = @local_preparation.client_program_check_program(
      document,
      environment,
      wire,
      None,
      context,
      revision,
      None,
      correlation,
      "bound_input",
      None,
    )
    let (owner, input) = native_driver_parent(document)
    let checked = Ok(
      prepare_request_native_document_check(
        owner,
        input,
        document,
        @frontend.Json,
        None,
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
    let actual = match checked {
      Ok(_) =>
        project_request_completed_check_outcome(
          owner,
          input,
          wire,
          context,
          "program",
          revision,
          @utf8.encode(document).length(),
          Some(revision),
          0,
          None,
          0,
          correlation,
          None,
          original_document=Some(document),
          installed_keyed_sources=_ => true,
        )
        .unwrap()
        .unwrap()
      Err(issue) =>
        project_request_check_outcome(
          owner,
          input,
          issue,
          wire,
          context,
          "program",
          revision,
          @utf8.encode(document).length(),
          Some(revision),
          0,
          None,
          0,
          correlation,
          None,
          original_document=Some(document),
          installed_keyed_sources=_ => true,
        )
        .unwrap()
        .unwrap()
    }
    assert_eq(actual, expected)
    assert_false(actual.contains("private"))
    assert_false(actual.contains("mapping:missing.v1"))
    if document == effect {
      assert_true(actual.contains("\"code\":\"query_invalid\""), msg=actual)
    } else {
      assert_true(actual.contains("unresolved_protected"), msg=actual)
    }
    assert_true(
      owner.compiled_program is None && owner.submitted_intent is None,
    )
    abort_request_preparation_after_cleanup(owner).unwrap()
  }
}

///|
fn static_native_effect_publication(
  environment : @checked.CheckEnvironment,
) -> (@source_publication.PreparedPublishedQueryEnvironment, String) {
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[],\"updateTargets\":[{\"name\":\"crm.Account\",\"targetRef\":\"connector://crm/account\",\"installationBindingCid\":\"sha256:" +
    "d".repeat(64) +
    "\",\"installationOwnerCid\":\"sha256:" +
    "e".repeat(64) +
    "\"}]}"
  (
    @source_publication.prepare_published_query_environment(environment, wire).unwrap(),
    wire,
  )
}

///|
test "static Native DELETE verifies only the visible original scalar Mapping" {
  // These canonical fixture CIDs cover the substituted DELETE permission.
  let evidence = "sha256:847397a2328ccb582145da3d58067115b5233bc1841dc1bf386597331eab0c92"
  let original_rule =
    #|{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}
  let delete_rule =
    #|{"effect_kind":"delete","permissions":["scope:delete"],"selector_class":"id","write_fields":[]}
  let environment_wire = source_query_original_environment
    .replace(old=original_rule, new=delete_rule)
    .replace(
      old="sha256:6b7f55c5a13eb57ce8c6b54d8b77abd5854b47ec29c461530bd0ad4274d097d8",
      new="sha256:1c7f03bddf94aaade98b9ff160424151de9475877a79294d4f2d1b671cb2afa8",
    )
    .replace(
      old="sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
      new=evidence,
    )
  let environment = @publication_host.admit_client_check_environment(
    environment_wire,
    evidence,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (publication, wire) = static_native_effect_publication(environment)
  let hidden_wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let document = "SELECT 1 AS id |> RESULT out |> EFFECT DELETE crm.Account FROM RESULT out ID id"
  for retention in [true, false] {
    let (parent, input) = native_driver_parent(document)
    prepare_request_native_document_check(
      parent,
      input,
      document,
      @frontend.Text,
      None,
      None,
      environment,
      publication,
    )
    let child = parent.program_check.unwrap()
    let original = child.static_effect_check.unwrap()
    assert_true(original.result is Some(Ok(_)))
    let project = fn(publication_wire) {
      project_request_completed_check_outcome(
        parent,
        input,
        publication_wire,
        "ctx:" + "a".repeat(64),
        "text",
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
    let foreign_wire = wire.replace(
      old="connector://crm/account",
      new="connector://crm/foreign",
    )
    for undisclosed in [hidden_wire, foreign_wire] {
      let report = project(undisclosed).unwrap().unwrap()
      assert_true(report.contains("\"verdict\":\"undetermined\""), msg=report)
      assert_true(!report.contains("mapping:crm.account.v1"), msg=report)
    }

    let bytes = 448L +
      request_check_observation_inventory_bytes(wire, 6L, 0L).unwrap() +
      request_normalization_audit_extent_cost(child.check_data.unwrap(), 0L).unwrap()
    let (r, e) = @resources.preparation_capacity_working_extents(
      parent.capacity,
      input,
    ).unwrap()
    let limits = @resources.ledger_limits(parent.ledger)
    let blocker = fn(short) {
      @resources.reserve_capacity(
        parent.ledger,
        if retention {
          limits.retained_bytes - r - bytes + short
        } else {
          0L
        },
        if retention {
          0L
        } else {
          limits.execution_bytes - e - bytes + short
        },
      ).unwrap()
    }
    let one_short = blocker(1L)
    let refused = project(wire)
    assert_true(
      if retention {
        refused is Err(Capacity(Resource(RetentionLimit)))
      } else {
        refused is Err(Capacity(Resource(ExecutionLimit)))
      },
    )
    assert_eq(
      @resources.preparation_capacity_working_extents(parent.capacity, input),
      Ok((r, e)),
    )
    @resources.settle_capacity(parent.ledger, one_short).unwrap()
    let exact = blocker(0L)
    let report = project(wire).unwrap().unwrap()
    assert_eq(
      @resources.preparation_capacity_working_extents(parent.capacity, input),
      Ok((r + bytes, e + bytes)),
    )
    @resources.settle_capacity(parent.ledger, exact).unwrap()
    assert_true(report.contains("\"verdict\":\"verified\""), msg=report)
    assert_true(
      report.contains("\"runnable\":{\"reasons\":[],\"verdict\":\"yes\"}"),
      msg=report,
    )
    assert_eq(parent._observed_query_parse_calls, 1L)
    assert_eq(parent._observed_query_lower_calls, 1L)
    assert_eq(child._observed_semantic_check_calls, 1L)
    assert_eq(child._observed_program_compile_calls, 0L)
    assert_true(
      parent.submitted_intent is None && parent.compiled_effect is None,
    )
    assert_true(physical_equal(child.static_effect_check.unwrap(), original))
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "static Native UPDATE keeps one original semantic check and never compiles or constructs a Run" {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (publication, wire) = static_native_effect_publication(environment)
  for (assignment, valid) in [("amount", true), ("'wrong-type'", false)] {
    let document = "SELECT 1 AS id, 2 AS amount |> RESULT out |> EFFECT UPDATE crm.Account FROM RESULT out ID id SET (Name = " +
      assignment +
      ")"
    let (parent, input) = native_driver_parent(document)
    let outcome = Ok(
      prepare_request_native_document_check(
        parent,
        input,
        document,
        @frontend.Text,
        None,
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
    let child = parent.program_check.unwrap()
    let original = child.static_effect_check.unwrap()
    let result = original.result.unwrap()
    let report = if valid {
      outcome.unwrap()
      assert_true(result is Ok(_))
      project_request_completed_check_outcome(
        parent,
        input,
        wire,
        "ctx:" + "a".repeat(64),
        "text",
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
    } else {
      guard outcome is Err(issue) &&
        issue
        is Preparation(
          ProgramCheck(EffectCompilation(Static(MappingLiterals(_)))),
        ) else {
        fail("retain the actual static Mapping type error")
      }
      project_request_check_outcome(
        parent,
        input,
        issue,
        wire,
        "ctx:" + "a".repeat(64),
        "text",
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
    }
    assert_true(
      report.contains(
        if valid {
          "\"verdict\":\"verified\""
        } else {
          "\"verdict\":\"invalid\""
        },
      ),
      msg=report,
    )
    assert_eq(parent._observed_query_parse_calls, 1L)
    assert_eq(parent._observed_query_lower_calls, 1L)
    assert_eq(child._observed_semantic_check_calls, 1L)
    assert_eq(child._observed_program_compile_calls, 0L)
    assert_true(
      child.compiled_effect is None &&
      parent.compiled_effect is None &&
      parent.compiled_program is None &&
      parent.submitted_intent is None &&
      !parent.program_body_attempted,
    )
    assert_true(physical_equal(child.static_effect_check.unwrap(), original))
    assert_true(
      physical_equal(child.static_effect_check.unwrap().result.unwrap(), result),
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_true(child.static_effect_check is None)
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "static Native unresolved UPDATE preserves independent prefix type failure and original cleanup" {
  let (environment, publication) = request_query_publication_fixture()
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  for (operand, invalid) in [("2", false), ("'text'", true)] {
    let document = "WITH unused AS (SELECT 1 + " +
      operand +
      " AS value) SELECT 1 AS id |> RESULT out |> EFFECT UPDATE hidden.Account FROM RESULT out ID id SET (Name = 1)"
    let (parent, input) = native_driver_parent(document)
    let outcome = Ok(
      prepare_request_native_document_check(
        parent,
        input,
        document,
        @frontend.Text,
        None,
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
    guard outcome is Err(issue) else {
      fail("an unresolved target cannot issue a complete static check")
    }
    let report = project_request_check_outcome(
        parent,
        input,
        issue,
        wire,
        "ctx:" + "a".repeat(64),
        "text",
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
    if invalid {
      assert_true(report.contains("\"verdict\":\"invalid\""), msg=report)
      assert_true(report.contains("expression_domain_mismatch"), msg=report)
    } else {
      assert_true(report.contains("\"verdict\":\"undetermined\""), msg=report)
      assert_true(report.contains("unresolved_protected"), msg=report)
    }
    assert_true(!report.contains("check_internal"), msg=report)
    assert_eq(parent._observed_query_parse_calls, 1L)
    assert_eq(parent._observed_query_lower_calls, 1L)
    assert_true(parent.program_check is None && parent.compiled_program is None)
    assert_true(
      parent.compiled_effect is None && parent.submitted_intent is None,
    )
    assert_true(!parent.program_body_attempted)
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "static write Check rejects projection and order completion on the original before admission" {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (publication, wire) = static_native_effect_publication(environment)
  let prefix =
    #|{"version":"actql/0.1","id":"write-profile","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"amount":{"type":"number","nullable":false},"scratch":{"type":"number","nullable":false}},"rows":[{"id":1,"amount":2,"scratch":3}]},"as":"seed"}
  let suffix =
    #|],"results":{"out":{"from":"selected","fields":["id","amount"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"},"id":"id","set":{"Name":{"field":"amount"}}}}}}],"results":{"answer":{"from":{"stage":"main","result":"out"}}}}
  let drop =
    #|,{"from":"seed","drop":["scratch"],"as":"selected"}
  let rename =
    #|,{"from":"seed","rename":{"scratch":"unused"},"as":"selected"}
  let order_completion =
    #|,{"assert_rows":{"unique_by":["id"]},"as":"keyed"},{"sort":[{"amount":"asc"}],"as":"selected"}
  let yes =
    #|"runnable":{"reasons":[],"verdict":"yes"}
  let no =
    #|"runnable":{"reasons":[{"code":"implementation_limit"}],"verdict":"no"}
  for
    (document, expected) in [
      (prefix.replace(old="seed", new="selected") + suffix, yes),
      (prefix + drop + suffix, no),
      (prefix + rename + suffix, no),
      (prefix + order_completion + suffix, no),
    ] {
    let (parent, input) = native_driver_parent(document)
    prepare_request_native_document_check(
      parent,
      input,
      document,
      @frontend.Json,
      None,
      None,
      environment,
      publication,
    )
    let child = parent.program_check.unwrap()
    assert_true(child.static_effect_check.unwrap().result is Some(Ok(_)))
    let report = project_request_completed_check_outcome(
        parent,
        input,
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
      .unwrap()
      .unwrap()
    assert_true(report.contains(expected), msg=report)
    assert_eq(child._observed_program_compile_calls, 0L)
    assert_true(
      parent.submitted_intent is None && parent.compiled_effect is None,
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "static Native UPDATE quote keeps its original before exact or one-short Mapping construction" {
  for short in [false, true] {
    for retention in [true, false] {
      let (parent, child, input, _) = request_effect_fixture(automatic=true)
      finish_request_computation_check(parent, input)
      let candidate = child.effect_candidate.unwrap()
      let checked = @checked.effect_computation_checked_program(candidate)
      let environment = child.arguments.unwrap().environment
      let (publication, _) = static_native_effect_publication(environment)
      let program = @checked.checked_source_program(checked)
      let census = @syntax.program_preparation_data(program)
      let (retained_topology, construction_topology) = serialization_topology_capacity(
        census,
        @syntax.stage_count(program),
        child.effect_limits.unwrap().program.max_graph_work,
      ).unwrap()
      let bytes = program_check_data_extent_cost(child.check_data.unwrap()).unwrap() +
        sequence_demand_scalar_delta_bytes +
        program_effect_selection_extent_cost(census.effect_members).unwrap()
      let (r, e) = @resources.preparation_capacity_working_extents(
        child.capacity,
        input,
      ).unwrap()
      let expected = (
        r + bytes + retained_topology,
        e + bytes + construction_topology,
      )
      let limits = @resources.ledger_limits(parent.ledger)
      let blocker = @resources.reserve_capacity(
        parent.ledger,
        if retention {
          limits.retained_bytes - expected.0 + (if short { 1L } else { 0L })
        } else {
          0L
        },
        if retention {
          0L
        } else {
          limits.execution_bytes - expected.1 + (if short { 1L } else { 0L })
        },
      ).unwrap()
      let result = Ok(
        prepare_request_static_effect_check(parent, input, publication),
      ) catch {
        issue => Err(issue)
      }
      let original = child.static_effect_check.unwrap()
      assert_true(physical_equal(original.publication, publication))
      assert_eq(child.compilation_quote, Some(expected))
      assert_eq(child._observed_program_compile_calls, 0L)
      assert_true(child.compiled_effect is None && child.work is None)
      if short {
        assert_true(
          if retention {
            result
            is Err(
              Preparation(ProgramCheck(Capacity(Resource(RetentionLimit)))),
            )
          } else {
            result
            is Err(
              Preparation(ProgramCheck(Capacity(Resource(ExecutionLimit)))),
            )
          },
        )
        assert_true(original.result is None)
      } else {
        result.unwrap()
        assert_true(original.result is Some(Ok(_)))
      }
      @resources.settle_capacity(parent.ledger, blocker).unwrap()
      if short {
        prepare_request_static_effect_check(parent, input, publication)
      }
      assert_true(physical_equal(child.static_effect_check.unwrap(), original))
      assert_true(physical_equal(child.effect_candidate.unwrap(), candidate))
      assert_eq(
        @resources.preparation_capacity_working_extents(child.capacity, input),
        Ok(expected),
      )
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    }
  }
}

///|
test "static Effect report admits both findings per header before its exact original writer" {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (publication, wire) = static_native_effect_publication(environment)
  let document = "SELECT 1 AS id, 2 AS amount |> RESULT out |> EFFECT UPDATE crm.Account FROM RESULT out ID id SET (Name = amount)"
  for short in [false, true] {
    for retention in [true, false] {
      let (parent, input) = native_driver_parent(document)
      prepare_request_native_document_check(
        parent,
        input,
        document,
        @frontend.Text,
        None,
        None,
        environment,
        publication,
      )
      let child = parent.program_check.unwrap()
      let selected = child.static_effect_check.unwrap()
      let result = selected.result.unwrap()
      // One authored header can add BOTH resolution-budget and protected
      // findings; four additional fixed findings cover the final result.
      // Header controls12H16R16W are448 bytes, independently pinned here.
      let bytes = 448L +
        request_check_observation_inventory_bytes(wire, 6L, 0L).unwrap() +
        request_normalization_audit_extent_cost(child.check_data.unwrap(), 0L).unwrap()
      let (r, e) = @resources.preparation_capacity_working_extents(
        parent.capacity,
        input,
      ).unwrap()
      let limits = @resources.ledger_limits(parent.ledger)
      let blocker = @resources.reserve_capacity(
        parent.ledger,
        if retention {
          limits.retained_bytes - r - bytes + (if short { 1L } else { 0L })
        } else {
          0L
        },
        if retention {
          0L
        } else {
          limits.execution_bytes - e - bytes + (if short { 1L } else { 0L })
        },
      ).unwrap()
      let project = () => {
        project_request_completed_check_outcome(
          parent,
          input,
          wire,
          "ctx:" + "a".repeat(64),
          "text",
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
      let projected = project()
      if short {
        assert_true(
          if retention {
            projected is Err(Capacity(Resource(RetentionLimit)))
          } else {
            projected is Err(Capacity(Resource(ExecutionLimit)))
          },
        )
        assert_eq(
          @resources.preparation_capacity_working_extents(
            parent.capacity,
            input,
          ),
          Ok((r, e)),
        )
      } else {
        assert_true(
          projected.unwrap().unwrap().contains("\"verdict\":\"verified\""),
        )
        assert_eq(
          @resources.preparation_capacity_working_extents(
            parent.capacity,
            input,
          ),
          Ok((r + bytes, e + bytes)),
        )
      }
      assert_true(physical_equal(child.static_effect_check.unwrap(), selected))
      assert_true(physical_equal(selected.result.unwrap(), result))
      assert_true(!child.busy && parent.phase == ProgramCheck)
      @resources.settle_capacity(parent.ledger, blocker).unwrap()
      if short {
        assert_true(
          project().unwrap().unwrap().contains("\"verdict\":\"verified\""),
        )
      }
      assert_eq(child._observed_semantic_check_calls, 1L)
      assert_eq(child._observed_program_compile_calls, 0L)
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    }
  }
}

///|
test "bound Check needs the selected Model runtime even with an original task declaration" {
  let (environment, _) = effect_model_plan_source()
  let publication_wire = (
    {
      "environmentCid": @checked.checking_environment_cid(environment),
      "aliases": [],
    } : Json).stringify()
  let publication = @source_publication.prepare_published_query_environment(
    environment, publication_wire,
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"model-capability","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":1,"text":"hello"}]},"as":"seed"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  for model_installed in [true, false] {
    let (owner, input) = native_driver_parent(document)
    let checked = Ok(
      prepare_request_native_document_check(
        owner,
        input,
        document,
        @frontend.Json,
        None,
        None,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
    assert_true(checked is Ok(_))
    let outcome = project_local_bound_check(
      owner,
      input,
      checked,
      document,
      @frontend.Json,
      None,
      None,
      {
        publication_wire,
        reference: "ctx:" + "a".repeat(64),
        revision: "rev:" + "b".repeat(64),
        declarations_revision: None,
        parameters_revision: None,
        correlation: "corr:" + "c".repeat(32),
        source_namespace: None,
        selector_namespace: None,
        registered_mappings: @local_preparation.RegisteredEffectCheckMappings::empty(),
      },
      model_installed~,
      installed_keyed_sources=_ => true,
    ).unwrap()
    guard @json.parse(outcome) is Object(reply) &&
      reply.get("report") is Some(Object(report)) else {
      fail(outcome)
    }
    assert_eq(report["verdict"], "verified")
    let expected : Json = if model_installed {
      { "reasons": [], "verdict": "yes" }
    } else {
      { "reasons": [{ "code": "implementation_limit" }], "verdict": "no" }
    }
    assert_eq(report["runnable"], expected)
    assert_true(
      owner.compiled_program is None &&
      owner.submitted_intent is None &&
      !owner.program_body_attempted,
    )
    abort_request_preparation_after_cleanup(owner).unwrap()
    assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  }
}
