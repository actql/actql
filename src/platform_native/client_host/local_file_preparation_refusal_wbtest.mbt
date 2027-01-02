///|
test "compiled preparation shares confirmed source refusals before acquisition and at handoff" {
  let unsupported = Some(("ClientProgramUnsupported", "implementation_limit"))
  let limit = Some(("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"))
  let check = (issue : NativeLocalFilePreparationIssue) => {
    issue.submission_refusal()
  }
  assert_eq(
    check(AcquisitionDeferred),
    Some(("ClientProgramRejected", "operation_failed")),
  )
  assert_eq(check(AcquisitionUnsupported), unsupported)
  let model : NativeLocalFileModelPreparationIssue = ModelFileSource(
    AcquisitionUnsupported,
  )
  assert_eq(model.submission_refusal(), unsupported)
  assert_eq(check(WholeCapacity(Unsupported)), unsupported)
  assert_eq(
    check(WholeCapacity(SourceRoute(QueryShape(UnsupportedShape)))),
    unsupported,
  )
  assert_eq(check(ResidentInstallationCapacity(AttemptLimit)), limit)
  assert_eq(check(AcquisitionRow(Physical(ExecutionLimit))), limit)
  let handoff = (issue : NativeLocalComputationRequestIssue) => {
    issue.submission_refusal()
  }
  assert_eq(handoff(ComputationValuesRequest(Run(Unsupported))), unsupported)
  assert_eq(
    handoff(ComputationValuesRequest(Run(Ledger(RetentionLimit)))),
    limit,
  )
}

///|
test "compiled preparation never records an unverified original, return or resource outcome" {
  let issues : Array[NativeLocalFilePreparationIssue] = [
    Authority(CustodyLost),
    Authority(ForeignAccount),
    OriginalUnavailable,
    InputOriginalUnavailable,
    Selection,
    SelectionRow(ForeignDeclaration),
    AcquisitionRow(Physical(ClosedReservation)),
    ResidentInstallationCapacity(ResourceParked),
    WholeCapacity(CleanupPending),
    WholeCapacity(Resource(Unknown)),
    WholeCapacity(ForeignOriginal),
    WholeCapacity(Retired),
  ]
  for issue in issues {
    assert_eq(issue.submission_refusal(), None)
  }
  let model_issues : Array[NativeLocalFileModelPreparationIssue] = [
    ModelFileSource(Authority(ForeignAccount)),
    ModelFileSource(Selection),
    ModelFileSource(AcquisitionDeferred),
    ModelFileSource(MissingQueryContracts),
    ModelFileInstallationCapacity(AttemptLimit),
  ]
  for issue in model_issues {
    assert_eq(issue.submission_refusal(), None)
  }
  let terminal : NativeLocalComputationRequestIssue = ComputationTerminalRequest(
    TerminalRequestBodyReturn(ForeignOriginal),
  )
  assert_eq(terminal.submission_refusal(), None)
}

///|
test "checked compiler refusals exclude unknown replies and lost ownership" {
  let pure = NativeLocalModelPlanningIssue::PlanTransport(ExecutionNotSelected)
  let serialization = NativeLocalEffectCompilationIssue::Compilation(
    Serialization(UnsupportedGraph),
  )
  let problem = Some(("ClientProgramUnsupported", "implementation_limit"))
  assert_eq(pure.submission_refusal(), problem)
  assert_eq(serialization.submission_refusal(), problem)
  assert_eq(
    NativeClientSubmittedPreparationIssue::RequestPreparation(
      CheckedPlanUnsupported,
    ).checked_plan_refusal(),
    problem,
  )
  for
    issue in [
      @local.ClientRequestPreparationIssue::Policy,
      WrongPhase,
      ForeignOriginal,
    ] {
    assert_eq(
      NativeClientSubmittedPreparationIssue::RequestPreparation(issue).checked_plan_refusal(),
      None,
    )
  }

  for
    issue in [
      NativeLocalModelPlanningIssue::PlanGraph(GraphCapacity),
      PlanTransport(ForeignOriginal),
      PlanTransport(Original(TransactionUnknown)),
    ] {
    assert_eq(issue.submission_refusal(), None)
  }
  let mismatch = Some(("ACTQL_E_PREPARATION_FAILED", "operation_failed"))
  assert_eq(
    NativeLocalEffectCompilationIssue::Compilation(Graph(ContractMismatch)).submission_refusal(),
    mismatch,
  )
  assert_eq(
    checked_source_policy_compilation_mismatch().submission_refusal(),
    mismatch,
  )
  assert_eq(checked_task_graph_preparation_refusal(ContractMismatch), mismatch)
  for
    issue in [
      NativeLocalEffectCompilationIssue::Compilation(ForeignInferOwner),
      CompilationUnavailable,
    ] {
    assert_eq(issue.submission_refusal(), None)
  }
}

///|
test "a checked Effect keeps definite Mapping refusals separate from capacity failures" {
  let document =
    #|{"version":"actql/0.1","id":"missing-effect-permission","stages":[{"id":"source","inputs":{},"steps":[{"as":"selected","values":{"rows":[{"value":"original"}],"schema":{"value":{"nullable":false,"type":"string"}}}}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"update":{"from":{"result":"out"},"mapping":"mapping:crm.account.v1","target":"connector://crm/account","id":"value","set":{"Name":{"literal":"next"}}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  for
    (input, expected_issue, expected_problem) in [
      (
        document,
        @stage_results.EffectMappingRuleIssueKind::Permission(NoMatchingRule),
        ("ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH", "operation_failed"),
      ),
      (
        document.replace(old="\"Name\"", new="\"Nope\""),
        Permission(InvalidRequest),
        ("ClientProgramUnsupported", "implementation_limit"),
      ),
      (
        document.replace(
          old="\"Name\":{\"literal\":\"next\"}",
          new="\"Nope\":{\"field\":\"value\"}",
        ),
        UnknownTargetField("Nope"),
        ("ClientProgramUnsupported", "implementation_limit"),
      ),
    ] {
    let intent = @host.prepare_client_submitted_intent(
      "{\"kind\":\"program\",\"input\":" + input + ",\"parameters\":null}",
      65536,
      8192,
      64,
    ).unwrap()
    let issue = prepare_native_client_submitted_program(
      intent,
      native_client_effect_fixture_environment(),
      None,
      [],
      @host.client_standard_effect_computation_limits(),
    ).unwrap_err()
    guard issue
      is Preparation(EffectComputation(Static(MappingRules(original)))) else {
      fail("expected a checked Mapping refusal")
    }
    assert_eq(
      @stage_results.effect_mapping_rule_issue_kind(original),
      expected_issue,
    )
    assert_eq(issue.checked_plan_refusal(), Some(expected_problem))
  }
  for
    issue in [
      @stage_results.EffectStaticCandidateIssue::InvalidLimits,
      MemberLimit,
      ForeignEnvironment,
      WorkLimit,
      IncompleteInventory,
    ] {
    assert_eq(
      NativeClientSubmittedPreparationIssue::Preparation(
        EffectComputation(Static(issue)),
      ).checked_plan_refusal(),
      None,
    )
  }
}

///|
test "write target refusals expose the same decision for unresolved and ambiguous originals" {
  let problem = Some(("ClientProgramRejected", "operation_failed"))
  for
    issue in [
      @query.UpdateTargetIssue::UnresolvedTarget,
      UnresolvedMapping,
      AmbiguousTarget,
      AmbiguousMapping,
      InvalidPublication,
      WorkLimit,
    ] {
    let refusal = NativeClientSubmittedPreparationIssue::Preparation(
      Frontend(QueryLowering(UpdateTargetBinding(issue))),
    )
    match issue {
      UnresolvedTarget
      | UnresolvedMapping
      | AmbiguousTarget
      | AmbiguousMapping => assert_eq(refusal.checked_plan_refusal(), problem)
      InvalidPublication | WorkLimit =>
        assert_eq(refusal.checked_plan_refusal(), None)
    }
  }
}

///|
test "confirmed submission refusal keeps read-only policy separate from missing authority" {
  let site_visible = Ref(None)
  let evidence : NativeLocalPreparationProblemEvidence = {
    checked_input_visible: _ => {
      abort("Read-only refusal must not inspect input visibility")
    },
    structural_report: _ => {
      abort("Read-only refusal must not prepare a structural report")
    },
    authored_report: (_, _, _) => {
      abort("Read-only refusal must not inspect authored content")
    },
    original_file_input_visible: (_, _) => {
      abort("Read-only refusal must not inspect File visibility")
    },
    current_site_visible: () => site_visible.val.unwrap(),
    current_source_aliases_visible: () => {
      abort("Read-only refusal must not inspect Source aliases")
    },
  }
  let read_only = NativeClientSubmittedPreparationIssue::ReadOnlyEffect
  let project = read_only
    .confirmed_problem_from_evidence(None, evidence)
    .unwrap()
  let (problem, report) = project().unwrap()
  assert_eq(problem, ("ACTQL_E_READ_ONLY_EFFECT", "operation_failed"))
  assert_true(report is None)
  let unconfirmed = NativeClientSubmittedPreparationIssue::RequestPreparation(
    ForeignOriginal,
  )
  assert_true(
    unconfirmed.confirmed_problem_from_evidence(None, evidence) is None,
  )
  let unavailable = NativeClientSubmittedPreparationIssue::RequestPreparation(
    CheckedSourcePlanUnsupported,
  )
  let project = unavailable
    .confirmed_problem_from_evidence(None, evidence)
    .unwrap()
  site_visible.val = Some(false)
  assert_true(project() is None)
  site_visible.val = Some(true)
  assert_eq(
    project().unwrap().0,
    ("ClientProgramUnsupported", "implementation_limit"),
  )
}

///|
fn checked_source_policy_compilation_mismatch() -> NativeLocalEffectCompilationIssue raise {
  let (_, _, prepared) = source_policy_preparation()
  let program = @strategy.graph_program(@host.prepared_client_graph(prepared))
  // The occurrence belongs to a checked Select, so it cannot supply the
  // Source policy for a Serialization barrier.
  let _ = @checked.prepare_serialization_output_source_policy(
    program, 0, 0, 8192, 65536, 8192, 64,
  ) catch {
    @checked.ForeignOwner as issue =>
      return Compilation(Serialization(Generation(SourcePolicy(issue))))
    issue => raise issue
  }
  fail(
    "a non-Serialization occurrence cannot supply a Serialization Source policy",
  )
}

///|
#cfg(target="js")
test "compiled refusal is retained independently of RunRead before any Run" {
  let file = NativeLocalFilePreparationIssue::WholeCapacity(Unsupported)
  let model = NativeLocalFileModelPreparationIssue::ModelFileSource(
    AcquisitionUnsupported,
  )
  let graph = NativeLocalModelPlanningIssue::PlanTransport(ExecutionNotSelected)
  let effect = NativeLocalEffectCompilationIssue::Compilation(
    Serialization(UnsupportedGraph),
  )
  let graph_mismatch = NativeLocalEffectCompilationIssue::Compilation(
    Graph(ContractMismatch),
  )
  let policy_mismatch = checked_source_policy_compilation_mismatch()
  let output_limit = Some(("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"))
  for
    refusal in [
      file.submission_refusal(),
      model.submission_refusal(),
      graph.submission_refusal(),
      effect.submission_refusal(),
      graph_mismatch.submission_refusal(),
      policy_mismatch.submission_refusal(),
      output_limit,
    ] {
    for deny_run_read in [false, true] {
      check_compiled_preparation_refusal(refusal.unwrap(), deny_run_read)
    }
  }
}

///|
#cfg(target="js")
fn check_compiled_preparation_refusal(
  problem : (String, String),
  deny_run_read : Bool,
) -> Unit raise {
  let (intent, preparation, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let account = @utf8.encode(wire)
  let denied = @utf8.encode(
    wire.replace(
      old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
      new="\"entry_id\":\"read-run\",\"outcome\":\"deny\"",
    ),
  )
  let account_now = Ref(account)
  let write_in_read = () => {
    capture
    .admit_configured_https_write_in_original_read(
      "operator",
      () => Some(account_now.val),
      "selected-realization",
    )
    .unwrap()
  }
  let compilation = source_policy_compilation(prepared, scope)
  let decision_record : Ref[
    (
      Int64,
      NativeClientSubmittedIntentRecord,
      Result[NativeLocalSavedPreparationRefusal, NativeLocalAdoptionIssue],
    )?,
  ] = Ref(None)
  let reference = capture
    .with_original_read(_ => {
      let (_, epoch) = capture
        .issue_configured_https_epoch_in_original_read(
          "operator", account, 1000.0,
        )
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "compiled-source-refusal",
      ).unwrap()
      if deny_run_read {
        account_now.val = denied
      }
      let write = write_in_read()
      let original = capture
        .record_submitted_intent_in_original_read(
          "operator",
          "actql-remote-host",
          scope,
          reference,
          intent,
          1001.0,
          https_write=Some(write),
          preparing_attempt=Some(("local", "compiled-refusal-first")),
        )
        .unwrap()
      let policy = capture
        .bind_configured_https_write_policy_in_original_read(write)
        .unwrap()
      let request = prepare_native_local_values_submission_identity(
        prepared, scope, reference,
      ).unwrap()
      for mode in 0..<3 {
        let ports : NativeLocalCompiledRunPorts[NativeLocalCompiledRunIssue] = {
          issue_time: "1970-01-01T00:00:01.002Z",
          clock: () => 1002.0,
          compile: _ => Ok(compilation.compilation),
          adopt: _ => {
            if mode == 0 {
              Err(CallbackFailed(CompiledRunUnavailable))
            } else {
              Err(AcquisitionRefused(problem))
            }
          },
          model_http_installations: [][:],
          selection_current: Some(() => mode == 2),
          refuse: issue => issue,
        }
        let decision = capture.prepare_original_compiled_admission(
          policy,
          prepared,
          {
            original,
            preparation,
            request,
            namespace_id: "local",
            result_policy: Source,
          },
          ports,
          (_, _, _, _) => abort("unexpected preparation hold"),
          false,
        )
        match (mode, decision) {
          (0, Err(CompiledRunUnavailable)) | (1, Err(SourceRefusalAuthority)) =>
            ()
          (2, Err(SourcePreparationRefused(saved))) =>
            decision_record.val = Some(
              (
                original.revision,
                saved,
                capture.read_policy_preparation_refusal_in_original_read(
                  policy, scope, saved,
                ),
              ),
            )
          _ => abort("unexpected compiled refusal outcome")
        }
      }
      reference
    })
    .unwrap()
  guard decision_record.val is Some((before, refused, disclosed)) else {
    fail("missing compiled refusal")
  }
  assert_eq(refused.reference.wire, reference.wire)
  assert_eq(refused.revision, before + 1L)
  assert_true(refused.run_admission is None)
  if deny_run_read {
    assert_true(disclosed is Err(Journal(AuthorizationDenied)))
  } else {
    let authorized = disclosed.unwrap()
    assert_eq(authorized.problem, problem)
    assert_eq(authorized.phase, "preparation_failed")
  }
  account_now.val = account
  let observed = capture
    .with_original_read(_ => {
      capture.lookup_submitted_intent_in_original_read(
        "operator",
        "actql-remote-host",
        scope,
        reference,
        1003.0,
        https_write=Some(write_in_read()),
        namespace_id=Some("local"),
      )
    })
    .unwrap()
  guard observed is Ok(Submitted(saved)) else {
    fail("missing original refusal")
  }
  assert_eq(saved.reference.wire, reference.wire)
  assert_eq(
    @host.client_submitted_intent_wire(saved.intent),
    @host.client_submitted_intent_wire(intent),
  )
  assert_true(saved.run_admission is None)
  assert_eq(saved.preparation_problem, Some(problem))
}
