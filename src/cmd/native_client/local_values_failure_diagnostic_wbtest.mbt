///|
test "Values keeps the original incremental execution request and selected limit visible" {
  let prefix = "LocalOriginalValuesWorkUnavailable"
  let issue : @local_host.NativeClientValuesWorkIssue = Execution(
    Driver(ExecutionCapacityRefusal(ExecutionLimit, 1048L, 402L, 536870912L)),
  )
  assert_eq(
    local_values_capacity_message(prefix, issue),
    prefix +
    ": execution_bytes limit (requested 1048 additional bytes, 402 bytes available, limit 536870912 bytes)",
  )
  assert_eq(local_values_capacity_message(prefix, Execution(Fenced)), prefix)
}

///|
test "Effect proposal stderr preserves the shared Driver diagnosis and proven byte refusal" {
  local_command_diagnostic_reset()
  let code = "LocalOriginalEffectProposalsUnavailable"
  let prefix = "actql-native-client: " + code + ":EffectHostDriver:"
  let attempt : LocalRunSubmission = {
    reference: cli_nonce_reference("driver-refusal"),
    attempt: "original-attempt",
    fresh: true,
  }
  let correlation = " originalSubmissionRequestId=" +
    @local_host.native_client_submission_request_id(attempt.reference) +
    " originalOperationAttemptId=original-attempt" +
    " (reconcile with lookup-request; do not resend this operation)"
  let execution_bytes = ": execution_bytes limit (requested 1048 additional bytes, 402 bytes available, limit 536870912 bytes)"
  let retained_bytes = ": retained_bytes limit (requested 31 additional bytes, 30 bytes available, limit 100 bytes)"
  let cases : Array[(@local_driver.LocalDispatchIssue, String, String)] = [
    (Configuration(ForeignRequest(123)), "Configuration:ForeignRequest", ""),
    (
      Configuration(Execution(InputExecutionEvidencePending(123))),
      "Configuration:Execution:InputExecutionEvidencePending",
      "",
    ),
    (Configuration(ComputeUnsupported), "Configuration:ComputeUnsupported", ""),
    (Configuration(Execution(InputSet)), "Configuration:Execution:InputSet", ""),
    (
      Configuration(Execution(Rows(123, RowLimit))),
      "Configuration:Execution",
      "",
    ),
    (Preparation(NotSelected), "Preparation", ""),
    (Dispatch(PendingTask), "Dispatch", ""),
    (
      Execution(
        Implementation(Failure("PRIVATE_VALUE PRIVATE_BODY /private/path")),
      ),
      "Execution:execution.implementation",
      "",
    ),
    (
      Execution(Physical(ExecutionLimit)),
      "Execution:resource.execution_limit",
      "",
    ),
    (Search(MissingTask(123)), "Search", ""),
    (ManagedValues(Closed), "ManagedValues", ""),
    (ManagedCopy(Unavailable), "ManagedCopy", ""),
    (ManagedRetention(ForeignReceipt), "ManagedRetention", ""),
    (ManagedCompletion(ForeignOutput), "ManagedCompletion", ""),
    (IdentityExport(ForeignMaterial), "IdentityExport", ""),
    (
      CarrierSnapshot(SnapshotFamilyFailure("PRIVATE_BODY /private/path")),
      "CarrierSnapshot",
      "",
    ),
    (ControlWorkLimit(123), "ControlWorkLimit", ""),
    (LogicalWorkLimit(1, 123L, Unspecified), "LogicalWorkLimit", ""),
    (CaptureWorkRefusal(1, 123, 3, Unspecified), "CaptureWorkRefusal", ""),
    (
      ExecutionCapacityRefusal(ForeignOwner, 1048L, 402L, 536870912L),
      "ExecutionCapacityRefusal",
      "",
    ),
    (
      ExecutionCapacityRefusal(ExecutionLimit, 1048L, 402L, 536870912L),
      "ExecutionCapacityRefusal",
      execution_bytes,
    ),
    (
      ExecutionCapacityRefusal(RetentionLimit, 31L, 30L, 100L),
      "ExecutionCapacityRefusal",
      retained_bytes,
    ),
  ]
  for (issue, name, budget) in cases {
    let primary = Some(
      CommandBusinessEffectProposals(HostExecution(Driver(issue))),
    )
    let automatic = local_run_submission_failure(attempt, code, primary~)
    for json in [false, true] {
      assert_eq(
        local_command_failure_text(code, json, primary~),
        prefix + name + budget,
      )
      assert_eq(
        local_command_failure_text(automatic, json, primary~),
        prefix + name + budget + correlation,
      )
    }
    assert_eq(
      local_values_capacity_message("Values", Execution(Driver(issue))),
      "Values" + budget,
    )
  }
}

///|
test "Native Result publication reports the original balance refusal through cleanup" {
  let budget : @initial_resources.PublicationByteRefusal = {
    dimension: RetentionLimit,
    requested: 31L,
    available: 30L,
    limit: 100L,
  }
  let issue : @local_values.ClientClosedValuesPreparationIssue = PublicationCapacityExceeded(
    budget,
  )
  let primary : @local_publication.NativeCapturedRunPublicationPrimaryIssue = Output(
    0,
    Preparation(issue),
  )
  let failure : @local_publication.NativeCapturedRunPublicationPreparationIssue = PrepareCleanup(
    primary,
    [{ result: 0, issue: Closed, return_writer: None, }],
  )
  let prefix = "LocalResultPublicationNotReady"
  let expected = prefix +
    ": retained_bytes limit (requested 31 additional bytes, 30 bytes available, limit 100 bytes)"
  assert_eq(
    local_values_publication_failure_message(Preparation(issue)),
    expected,
  )
  assert_eq(
    local_values_publication_failure_message(Publication(failure)),
    expected,
  )
  assert_eq(
    local_file_result_publication_failure_message(Work(Preparation(issue))),
    expected,
  )
  assert_eq(
    local_file_result_publication_failure_message(CapturedPublication(failure)),
    expected,
  )
  assert_eq(
    local_captured_publication_failure_message(prefix, failure),
    expected,
  )
  assert_eq(local_values_publication_failure_message(BindingMismatch), prefix)
  assert_eq(
    local_values_publication_failure_message(
      Preparation(Capacity(Resource(RetentionLimit))),
    ),
    prefix,
  )
}

///|
test "Values command projects only the original typed row execution limit" {
  local_command_diagnostic_reset()
  local_values_command_diagnostic(
    @local_host.Execution(Driver(Configuration(Execution(Rows(7, RowLimit))))),
  )
  let (code, message) = local_command_primary_diagnostic(
    "private supplied query",
  )
  assert_eq(code, "ACTQL_E_EXECUTION_LIMIT")
  assert_eq(
    message, "Local row execution exceeded its admitted row or workspace limit.",
  )
  for json in [false, true] {
    let rendered = local_command_failure_text("private supplied query", json)
    assert_true(rendered.contains(code))
    assert_false(rendered.contains("private supplied query"))
  }
  local_command_diagnostic_reset()
  local_values_command_diagnostic(
    @local_host.Execution(
      Driver(Execution(Compute(Execution(Rows(7, LogicalRows(InputRowLimit)))))),
    ),
  )
  assert_eq(
    local_command_primary_diagnostic("private supplied query"),
    (code, message),
  )
  let other : Array[@local_host.NativeClientValuesWorkIssue] = [
    @local_host.AuthorizationDenied,
    @local_host.Configuration,
    @local_host.Execution(Fenced),
    @local_host.Execution(
      Driver(
        Configuration(Execution(Rows(7, LogicalRows(FailedLogicalBudget)))),
      ),
    ),
    @local_host.Execution(UnsupportedGraph),
    @local_host.Journal(test_original_routed_commit_issue()),
  ]
  for issue in other {
    local_command_diagnostic_reset()
    local_values_command_diagnostic(issue)
    assert_eq(
      local_command_primary_diagnostic("original primary"),
      ("ACTQL_E_COMMAND_FAILED", "original primary"),
    )
    command_preparation_diagnostic.val = ParameterMissing
    local_values_command_diagnostic(issue)
    assert_eq(
      local_command_primary_diagnostic("original primary").0,
      "ACTQL_E_PARAMETER_MISSING",
    )
  }
  local_command_diagnostic_reset()
}

///|
test "Native Result wire byte refusal uses the established public execution limit" {
  local_command_diagnostic_reset()
  let refusal : @encode.OutputByteRefusal = {
    requested: 2,
    available: 1,
    limit: 65536,
  }
  let failure : @local_publication.NativeCapturedRunPublicationPreparationIssue = PrepareCleanup(
    Output(0, ResultByteLimit(refusal)),
    [{ result: 0, issue: Closed, return_writer: None, }],
  )
  local_captured_publication_command_diagnostic(failure)
  let detail = local_values_publication_failure_message(Publication(failure))
  assert_eq(
    local_command_primary_diagnostic(detail),
    (
      "ACTQL_E_EXECUTION_LIMIT", "LocalResultPublicationNotReady: result_wire_bytes limit (requested 2 additional bytes, 1 bytes available, limit 65536 bytes)",
    ),
  )
  local_command_diagnostic_reset()
}

///|
test "Values command returns the byte refusal and both original lookup IDs" {
  local_command_diagnostic_reset()
  let issue : @local_host.NativeClientValuesWorkIssue = Execution(
    Driver(
      ExecutionCapacityRefusal(ExecutionLimit, 2157376L, 1841643L, 536870912L),
    ),
  )
  local_values_command_diagnostic(issue)
  let detail = local_values_capacity_message(
    "LocalOriginalValuesWorkUnavailable", issue,
  )
  let request = "sha256:" + "a".repeat(64)
  let attempt = "cli-" + "b".repeat(64)
  let message = detail +
    " originalSubmissionRequestId=" +
    request +
    " originalOperationAttemptId=" +
    attempt +
    " (reconcile with lookup-request; do not resend this operation)"
  let expected = ("ACTQL_E_EXECUTION_LIMIT", message)
  assert_eq(local_command_primary_diagnostic(message), expected)
  let wire = local_command_failure_text(message, true)
  assert_true(wire.contains(expected.0))
  assert_true(
    wire.contains(
      "2157376 additional bytes, 1841643 bytes available, limit 536870912 bytes",
    ),
  )
  assert_true(wire.contains(attempt))
  assert_true(wire.contains(request))
  assert_true(wire.contains("do not resend this operation"))
  local_command_diagnostic_reset()
}

///|
test "Values failure diagnostics distinguish normalization budget from graph and current" {
  let fields : Map[Int32, Int64] = Map([])
  let emit = (tag, value) => fields[tag] = value
  local_values_failure_tags(
    @local_host.Normalization(CommonInventory(BudgetExceeded)),
    emit,
  )
  assert_eq(fields.get(10), Some(9L))
  assert_eq(fields.get(11), Some(7006L))
  assert_eq(fields.get(12), Some(102L))
  fields.clear()
  local_values_failure_tags(@local_host.Execution(Fenced), emit)
  assert_eq(fields.get(11), Some(7007L))
  assert_eq(fields.get(12), Some(2L))
  assert_eq(fields.get(15), None)
  fields.clear()
  local_values_failure_tags(@local_host.Export(Selection(MissingResult)), emit)
  assert_eq(fields.get(11), Some(7008L))
  assert_eq(fields.get(12), Some(6L))
}

///|
test "Values failure diagnostics preserve configuration and physical transaction uncertainty" {
  let fields : Map[Int32, Int64] = Map([])
  let emit = (tag, value) => fields[tag] = value
  local_values_failure_tags(@local_host.Configuration, emit)
  assert_eq(fields.get(11), Some(7003L))
  assert_eq(fields.length(), 2)
  fields.clear()
  local_values_failure_tags(
    @local_host.Journal(test_original_routed_commit_issue()),
    emit,
  )
  assert_eq(fields.get(11), Some(7004L))
  assert_eq(fields.get(12), Some(4L))
  fields.clear()
  local_values_failure_tags(@local_host.Journal(Physical(BodyTooLarge)), emit)
  assert_eq(fields.get(12), Some(5L))
  assert_eq(fields.get(15), Some(10L))
}

///|
test "Resumed Model diagnostics distinguish Content Work and observation failure" {
  let fields : Map[Int32, Int64] = Map([])
  let emit = (tag, value) => fields[tag] = value
  local_values_failure_tags(
    @local_host.Start(ModelContent(TerminalContentCurrent)),
    emit,
  )
  assert_eq(fields.get(10), Some(9L))
  assert_eq(fields.get(11), Some(7011L))
  assert_eq(fields.get(12), Some(1L))
  fields.clear()
  local_model_observation_failure_tags(@local_host.Model(InvalidAdvance), emit)
  assert_eq(fields.get(10), Some(12L))
  assert_eq(fields.get(11), Some(4L))
  assert_eq(fields.get(12), Some(2L))
}
