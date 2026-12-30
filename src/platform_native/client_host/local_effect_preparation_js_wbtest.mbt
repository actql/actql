///|
#cfg(target="js")
test "Effect preparation stores confirmed compilation and Plan refusals on the same submission" {
  let (intent, _, prepared) = source_policy_preparation()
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
          intent,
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
