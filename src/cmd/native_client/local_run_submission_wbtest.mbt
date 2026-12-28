///|
fn public_run_arguments(
  extra~ : ArrayView[String] = [],
) -> @argparse.Matches raise {
  let args = ["--mode", "local", "run", "literal.sql", "--format", "sql"]
  for value in extra {
    args.push(value)
  }
  let parsed = command().parse(argv=args[:], env=Map([]))
  normalize_native_program_arguments(parsed)
  parsed
}

///|
test "public Native run accepts a Program without private correlation files" {
  let parsed = public_run_arguments()
  let child = parsed.subcommand.unwrap().1
  assert_eq(required(child, "program-file"), "literal.sql")
  assert_eq(required(child, "format"), "sql")
  assert_eq(optional(child, "submission-ref-file"), None)
  assert_eq(optional(child, "operation-attempt-id"), None)
  assert_eq(optional(child, "request-id"), None)
  // An explicitly referenced start requires the complete original pair.
  for operation in ["start"] {
    let original = [operation, "--program-file", "literal.sql"]
    let complete = original.copy()
    for
      value in [
        "--submission-ref-file", "original.json", "--operation-attempt-id", "original-attempt",
      ] {
      complete.push(value)
    }
    ignore(command().parse(argv=complete[:], env=Map([])))
    assert_true(
      try {
        command().parse(argv=original[:], env=Map([])) |> ignore
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "public Native run never fills an incomplete original or reinterprets a nonce assertion" {
  for
    args in [
      ["--submission-ref-file", "original.json"],
      ["--operation-attempt-id", "original-attempt"],
      ["--request-id", "original-nonce"],
    ] {
    assert_true(
      try {
        public_run_arguments(extra=args[:]) |> ignore
        false
      } catch {
        _ => true
      },
    )
  }
  let child = public_run_arguments(extra=[
      "--submission-ref-file", "original.json", "--operation-attempt-id", "original-attempt",
      "--request-id", "original-nonce",
    ]).subcommand.unwrap().1
  assert_eq(required(child, "submission-ref-file"), "original.json")
  assert_eq(required(child, "operation-attempt-id"), "original-attempt")
  assert_eq(optional(child, "request-id"), Some("original-nonce"))
}

///|
test "public run failure correlation preserves Unknown cleanup responsibility and explicit original bytes" {
  let reference = cli_nonce_reference("original-nonce")
  let explicit : LocalRunSubmission = {
    reference,
    attempt: "original-attempt",
    fresh: false,
  }
  let fresh : LocalRunSubmission = { ..explicit, fresh: true, }
  for
    message in [
      "SubmissionUnknown", "LocalSourceCleanupPending", "LocalResultStoreCleanupPending",
    ] {
    assert_eq(local_run_submission_failure(explicit, message), message)
    let correlated = local_run_submission_failure(fresh, message)
    assert_true(
      correlated.has_prefix(message + " originalSubmissionRequestId="),
    )
    assert_true(
      correlated.contains(
        @local_host.native_client_submission_request_id(reference),
      ),
    )
    assert_true(
      correlated.contains("originalOperationAttemptId=original-attempt"),
    )
    assert_true(correlated.contains("do not resend this operation"))
    assert_false(correlated.contains("succeeded"))
  }
}

///|
test "Effect proposal execution label precedes fresh submission correlation" {
  local_command_diagnostic_reset()
  let reference = cli_nonce_reference("original-nonce")
  let explicit : LocalRunSubmission = {
    reference,
    attempt: "original-attempt",
    fresh: false,
  }
  let fresh = { ..explicit, fresh: true, }
  let original = "LocalOriginalEffectProposalsUnavailable"
  let labelled = original + ":EffectHostCompute"
  let correlation = " originalSubmissionRequestId=" +
    @local_host.native_client_submission_request_id(reference) +
    " originalOperationAttemptId=original-attempt" +
    " (reconcile with lookup-request; do not resend this operation)"
  let cases : Array[(String, LocalCommandPreparationIssue, String)] = [
    (
      original,
      CommandBusinessEffectProposals(
        HostExecution(
          Compute(Failure("PRIVATE_VALUE PRIVATE_BODY /private/path")),
        ),
      ),
      labelled,
    ),
    (
      original,
      CommandBusinessEffectProposals(ImportObservation(ForeignInput)),
      original,
    ),
    (
      original + " (the Run failure could not be recorded)",
      CommandBusinessEffectProposals(HostExecution(Fenced)),
      original + " (the Run failure could not be recorded)",
    ),
  ]
  for (code, primary, expected) in cases {
    assert_eq(
      local_run_submission_failure(explicit, code, primary=Some(primary)),
      code,
    )
    let correlated = local_run_submission_failure(
      fresh,
      code,
      primary=Some(primary),
    )
    assert_eq(correlated, expected + correlation)
    for json in [false, true] {
      assert_eq(
        local_command_failure_text(code, json, primary=Some(primary)),
        "actql-native-client: " + expected,
      )
      assert_eq(
        local_command_failure_text(correlated, json, primary=Some(primary)),
        "actql-native-client: " + expected + correlation,
      )
    }
  }
}

///|
test "Native Result byte refusal omits lookup guidance only with confirmed reclamation" {
  let reference = cli_nonce_reference("original-nonce")
  let fresh : LocalRunSubmission = {
    reference,
    attempt: "original-attempt",
    fresh: true,
  }
  let primary : @local_publication.NativeCapturedRunPublicationPrimaryIssue = Output(
    1,
    ResultByteLimit({ requested: 2, available: 1, limit: 65536, }),
  )
  let original = "LocalResultPublicationNotReady"
  let correlated = original +
    " originalSubmissionRequestId=" +
    @local_host.native_client_submission_request_id(reference) +
    " originalOperationAttemptId=original-attempt"
  assert_eq(
    local_run_submission_failure(
      fresh,
      original,
      publication=Some(Prepare(primary)),
    ),
    correlated,
  )
  let pending : @local_publication.NativeCapturedRunPublicationPreparationIssue = PrepareCleanup(
    primary,
    [{ result: 0, issue: Closed, return_writer: None, }],
  )
  assert_eq(
    local_run_submission_failure(fresh, original, publication=Some(pending)),
    correlated +
    " (reconcile with lookup-request; do not resend this operation)",
  )
}

///|
fn local_intent_wire(
  root : String,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let intent = construct_local_business_intent(
    operation,
    child,
    (file, json) => {
      let text = local_input_text_file(root, file, 65536L)
      if json {
        ignore(json_file_text(text, file, 65536L))
      }
      text
    },
    _ => (),
  )
  @run_host.client_submitted_intent_wire(intent)
}
