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
  let terminal : NativeLocalComputationRequestIssue = ComputationTerminalRequest(
    TerminalRequestBodyReturn(ForeignOriginal),
  )
  assert_eq(terminal.submission_refusal(), None)
}

///|
#cfg(target="js")
test "compiled refusal closes only the current HTTPS preparing intent before any Run" {
  let (intent, preparation, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let account = @utf8.encode(wire)
  let write_in_read = () => {
    capture
    .admit_configured_https_write_in_original_read(
      "operator",
      () => Some(account),
      "selected-realization",
    )
    .unwrap()
  }
  let compilation = source_policy_compilation(prepared, scope)
  let problem = NativeLocalFilePreparationIssue::WholeCapacity(Unsupported)
    .submission_refusal()
    .unwrap()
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
          (2, Err(SourcePreparationRefused(saved))) if saved == problem => ()
          _ => abort("unexpected compiled refusal outcome")
        }
      }
      reference
    })
    .unwrap()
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
