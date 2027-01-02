///|
fn command_diagnostic_fixture(
  supplied : String?,
) -> Result[
  @local_host.NativeClientPreparation,
  @local_host.NativeClientPreparationIssue,
] raise ClientStop {
  let environment = explain_fixture_environment()
  let declarations = @parameters.read_declarations(
    Some(
      local_input_cursor("{\"id\":{\"type\":\"number\",\"nullable\":false}}"),
    ),
    { max_parameters: 16, max_nodes: 256, max_depth: 16, max_text_bytes: 4096, },
  ).unwrap()
  let context = @frontend.bind_query_context(
    [],
    @checked.checking_environment_cid(environment),
    parameter_declarations=Some(declarations),
  ).unwrap()
  let supplied = match supplied {
    Some(text) => Some(local_input_cursor(text))
    None => None
  }
  @local_host.prepare_native_client_program(
    Unsubmitted,
    "SELECT @id AS id",
    @frontend.Sql,
    environment,
    supplied,
    Some(context),
    [],
    @run_host.client_standard_effect_computation_limits(),
  )
}

///|
test "Preparation stage tags retain the same original failure across Read return" {
  let cases : Array[(@local_host.NativeClientSubmittedPreparationIssue, String)] = [
    (
      Preparation(Computation(EffectNotSupported("PRIVATE_SOURCE"))),
      "Preparation:Computation",
    ),
    (
      Preparation(EffectComputation(RequestValuePolicyConstruction)),
      "Preparation:EffectComputation",
    ),
    (RequestPreparation(WrongPhase), "RequestPreparation"),
  ]
  for (original, tag) in cases {
    local_command_diagnostic_reset()
    let stopped = try {
      local_stop_submitted_preparation(original)
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    let returned = command_preparation_read_return_issue(
      Some(Err(stopped)),
      CommandAdoption(@local_host.OriginalResourceScopePending),
    )
    guard returned is CommandApplication(retained) else {
      fail(
        "the failed return must preserve the same primary application failure",
      )
    }
    assert_eq(retained, stopped)
    let (code, message) = local_command_primary_diagnostic(retained)
    assert_eq(code, "ACTQL_E_PREPARATION_FAILED")
    assert_eq(
      message,
      "The original preparation could not be completed. [" + tag + "]",
    )
    assert_true(message.length() < 160)
    let wire = local_command_failure_text(retained, true)
    guard @json.parse(wire) is Object(fields) else {
      fail("the original public diagnostic must remain an object")
    }
    assert_eq(fields.length(), 2)
    assert_eq(fields.get("code"), Some(Json::string(code)))
    assert_eq(fields.get("message"), Some(Json::string(message)))
    assert_false(wire.contains("PRIVATE_SOURCE"))
    assert_false(wire.contains("OriginalResourceScopePending"))
  }
  local_command_diagnostic_reset()
}

///|
test "Unadopted static Source retains its Frontend refusal without disclosing its alias" {
  let environment = explain_fixture_environment()
  let (publication, _) = @local_host.native_local_request_source_publication(
    environment,
    None,
  ).unwrap()
  let document = "SELECT id FROM private_fixture.records"
  let facility = native_mock_readme_request_facility()
  facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
  let bytes = document.length().to_int64() + 32L
  @local_values.reserve_request_snapshot(
    facility.parent,
    facility.input,
    bytes,
    bytes,
  ).unwrap()
  let checked = Ok(
    @local_values.prepare_request_static_document(
      facility.parent,
      facility.input,
      document,
      @frontend.Sql,
      None,
      None,
      environment,
      publication,
    ),
  ) catch {
    issue => Err(issue)
  }
  guard checked is Err(StaticDocumentCheck(issue)) &&
    issue is QueryLowering(Publication(Frontend(QueryLowering(_)))) else {
    fail("the original Source must remain unresolved in the Frontend")
  }
  assert_eq(
    @local_values.request_preparation_work_calls(facility.parent),
    (1L, 1L, 0L, 0L),
  )
  facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
  facility.arena.close_domain_retained_execution(facility.physical).unwrap()
  @local_values.abort_request_preparation_after_cleanup(facility.parent).unwrap()
  facility.arena.close_domain_after_owner_ack(facility.domain).unwrap()
  facility.arena.try_close().unwrap()
  local_command_diagnostic_reset()
  defer local_command_diagnostic_reset()
  let failure = try {
    local_stop_submitted_preparation(Request(issue))
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(
    local_command_primary_diagnostic(failure),
    (
      "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Frontend]",
    ),
  )
  assert_false(
    local_command_failure_text(failure, true).contains("private_fixture"),
  )
}

///|
test "Recorded implementation refusal preserves the public code without guessing a Values cause" {
  local_command_diagnostic_reset()
  defer local_command_diagnostic_reset()
  let (code, classification) = @local_values.ClientLocalInitialRequirementsRefusal::ValuesLimit.problem()
  let stopped = try {
    local_stop_recorded_preparation_refusal(code, classification)
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(stopped, "ClientProgramUnsupported")
  assert_eq(
    @json.parse(local_command_failure_text(stopped, true)),
    Json::object(
      Map([
        ("code", Json::string("ClientProgramUnsupported")),
        (
          "message",
          Json::string(
            "The original input could not be prepared with the installed implementation limits.",
          ),
        ),
      ]),
    ),
  )
}

///|
test "A recorded input refusal uses its projected code in JSON and preserves the plain reply" {
  local_command_diagnostic_reset()
  defer local_command_diagnostic_reset()
  for json_reply in [false, true] {
    local_command_diagnostic_reset()
    command_diagnostic_json.val = json_reply
    let stopped = try {
      local_stop_recorded_preparation_refusal(
        @run_host.client_authored_query_input_problem, "invalid_input",
      )
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    let reply = local_command_failure_text(stopped, json_reply)
    if json_reply {
      guard @json.parse(reply) is Object(fields) else {
        fail("the saved refusal must have a structured reply")
      }
      assert_eq(
        fields.get("code"),
        Some(Json::string("ClientProgramInvalidInput")),
      )
      assert_eq(
        fields.get("message"),
        Some(Json::string("The original input could not be prepared.")),
      )
    } else {
      assert_eq(reply, "actql-native-client: ClientProgramInvalidInput")
    }
  }
}

///|
test "Fresh recorded Source refusals share the replay JSON diagnostic and keep the plain reply" {
  defer local_command_diagnostic_reset()
  for code in ["ACTQL_E_EXECUTION_LIMIT", "ClientProgramUnsupported"] {
    local_command_diagnostic_reset()
    let ClientStop(plain) = local_preparation_problem_stop(
      code,
      "implementation_limit",
      describe_plain=false,
    )
    assert_eq(
      local_command_failure_text(plain, false),
      "actql-native-client: " + code,
    )
    command_diagnostic_json.val = true
    let ClientStop(first) = local_preparation_problem_stop(
      code,
      "implementation_limit",
      describe_plain=false,
    )
    let first_json = @json.parse(local_command_failure_text(first, true))
    assert_eq(first_json, {
      "code": Json::string(code),
      "message": Json::string(
        "The original input could not be prepared with the installed implementation limits.",
      ),
    })
    local_command_diagnostic_reset()
    command_diagnostic_json.val = true
    let replay = try {
      local_stop_recorded_preparation_refusal(code, "implementation_limit")
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(first_json, @json.parse(local_command_failure_text(replay, true)))
  }
}

///|
// This independently bounds every selected nullary presentation variant. It
// does not fabricate read-only Request, normalization or authoring errors.
test "Closed preparation stages fit the unchanged diagnostic writer envelope" {
  for
    kind in [
      PreparationFailed,
      PreparationFailedFrontend,
      PreparationFailedCheck,
      PreparationFailedComputation,
      PreparationFailedEffectComputation,
      PreparationFailedRequest,
      PreparationFailedRequestPreparation,
      PreparationFailedNormalizationPreparation,
      PreparationFailedNormalization,
      PreparationFailedAuthoringPreparation,
      PreparationFailedAuthoring,
    ] {
    local_command_diagnostic_reset()
    command_preparation_diagnostic.val = kind
    let (code, message) = local_command_primary_diagnostic("PRIVATE_IGNORED")
    assert_eq(code, "ACTQL_E_PREPARATION_FAILED")
    assert_true(
      message.has_prefix("The original preparation could not be completed."),
    )
    assert_true(message.length() < 160)
    let wire = local_command_failure_text("PRIVATE_IGNORED", true)
    assert_true(@utf8.encode(wire).length() < 4096)
    assert_false(wire.contains("PRIVATE_IGNORED"))
    assert_false(wire.contains("…"))
    guard @json.parse(wire) is Object(fields) else {
      fail("the unchanged writer must retain the complete fixed message")
    }
    assert_eq(fields.length(), 2)
    assert_eq(fields.get("message"), Some(Json::string(message)))
  }
  local_command_diagnostic_reset()
}

///|
test "runtime requirements diagnostics preserve actual phase and proven dimension" {
  let cases : Array[
    (@local_values.ClientLocalRequirementsIssue, String, String),
  ] = [
    (
      SequencePreparation(Sequence(SequenceLimit)),
      "ACTQL_E_PREPARATION_LIMIT",
      "step bound",
    ),
    (
      SequencePreparation(Sequence(InvalidSequenceLimits)),
      "ACTQL_E_CONFIGURATION_INVALID",
      "selected limits",
    ),
    (
      SequencePreparation(Unsupported),
      "ACTQL_E_PREPARATION_FAILED",
      "Runtime sequence",
    ),
    (MissingDataEdge, "ACTQL_E_PREPARATION_FAILED", "input-port inventory"),
    (
      ModelOccurrencesUnavailable,
      "ACTQL_E_PREPARATION_FAILED",
      "input-port inventory",
    ),
    (InputPortCountLimit, "ACTQL_E_PREPARATION_LIMIT", "input-port count"),
    (
      CapacityQuoteUnavailable,
      "ACTQL_E_PREPARATION_FAILED",
      "no budget dimension",
    ),
  ]
  for (issue, expected_code, expected_dimension) in cases {
    local_command_diagnostic_reset()
    let stopped = try {
      local_stop_runtime_requirements(issue)
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(stopped, "LocalPreparationNotReady")
    let (code, message) = local_command_primary_diagnostic(stopped)
    assert_eq(code, expected_code)
    assert_true(message.contains(expected_dimension))
    let wire = local_command_diagnostic_text(code, message, true)
    guard @json.parse(wire) is Object(fields) else {
      fail("closed diagnostic required")
    }
    assert_eq(fields.length(), 2)
    assert_false(wire.contains("SequencePreparation"))
    assert_false(wire.contains("run_id"))
  }
  local_command_diagnostic_reset()
}

///|
test "Pre-Run diagnostic preserves original wrong-type parameter classification without its value" {
  local_command_diagnostic_reset()
  let original = match
    command_diagnostic_fixture(Some("{\"id\":\"private-value\"}")) {
    Ok(_) => fail("a string must not be admitted by the declared number type")
    Err(issue) => issue
  }
  let reason = try {
    local_stop_submitted_preparation(Preparation(original))
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(reason, "LocalPreparationNotReady")
  let (code, message) = local_command_primary_diagnostic(reason)
  assert_eq(code, "ACTQL_E_PARAMETER_INVALID")
  assert_false(message.contains("private-value"))
  let wire = local_command_diagnostic_text(code, message, true)
  guard @json.parse(wire) is Object(fields) else {
    fail("the original rejection must have one diagnostic object")
  }
  assert_eq(fields.length(), 2)
  assert_eq(fields.get("code"), Some(Json::string(code)))
  assert_eq(fields.get("message"), Some(Json::string(message)))
  assert_false(wire.contains("run_id"))
  local_command_diagnostic_reset()
}

///|
test "Pre-Run missing parameters use original input requests and valid binding stays valid" {
  for supplied in [None, Some("{}")] {
    local_command_diagnostic_reset()
    let original = match command_diagnostic_fixture(supplied) {
      Ok(_) => fail("a required original parameter is missing")
      Err(issue) => issue
    }
    let reason = try {
      local_stop_submitted_preparation(Preparation(original))
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(reason, "LocalPreparationNotReady")
    assert_eq(
      local_command_primary_diagnostic(reason).0,
      "ACTQL_E_PARAMETER_MISSING",
    )
  }
  local_command_diagnostic_reset()
  assert_true(command_diagnostic_fixture(Some("{\"id\":7}")) is Ok(_))
  assert_eq(
    local_command_primary_diagnostic("original unrelated failure"),
    ("ACTQL_E_COMMAND_FAILED", "original unrelated failure"),
  )
}

///|
test "Diagnostic mode follows accepted Matches without reinterpreting option values" {
  for
    arguments in [
      ["run", "query.aql", "--json"],
      ["run", "--json", "query.aql"],
    ] {
    let parsed = command().parse(argv=arguments[:], env=Map([]))
    assert_true(local_command_json_selected(parsed))
  }
  let parsed = command().parse(argv=["run", "--", "--json"], env=Map([]))
  assert_false(local_command_json_selected(parsed))
  let rejected = try {
    ignore(
      parse_native_initial_arguments(
        ["original", "run", "--json", "--unknown"],
        false,
      ),
    )
    false
  } catch {
    NativeCommandArgumentStop(_) => true
    _ => fail("the original parser error must retain the argument boundary")
  }
  assert_true(rejected)
  assert_true(command_diagnostic_json.val)
  assert_false(
    local_command_argument_diagnostic_json(["original", "run", "--", "--json"]),
  )
  assert_false(
    local_command_argument_diagnostic_json([
      "original", "run", "--params=--json",
    ]),
  )
  assert_true(command_preparation_invocation.val is None)
  local_command_diagnostic_reset()
}

///|
test "A pending return cannot erase the typed primary and cleanup is a separate bounded diagnostic" {
  local_command_diagnostic_reset()
  let original = match command_diagnostic_fixture(Some("{\"id\":\"wrong\"}")) {
    Ok(_) => fail("the original typed rejection is required")
    Err(issue) => issue
  }
  local_stop_submitted_preparation(Preparation(original)) catch {
    ClientStop(_) => ()
  }
  // The physical carrier may report a distinct failed return. This is a
  // presentation counter only; it does not pretend to acquire or close it.
  let primary = local_command_primary_diagnostic(
    "LocalCommandPreparationUnavailable:original-return",
  )
  assert_eq(primary.0, "ACTQL_E_PARAMETER_INVALID")
  let cleanup = local_command_diagnostic_text(
    "ACTQL_E_CLEANUP_PENDING", "original return remains pending", true,
  )
  assert_true(cleanup.contains("ACTQL_E_CLEANUP_PENDING"))
  assert_eq(local_command_primary_diagnostic("return pending"), primary)
  let message = StringBuilder()
  for _ in 0..<2000 {
    message.write_string("\u{001b}\n\"日本語")
  }
  let bounded = local_command_diagnostic_text(
    "ACTQL_E_COMMAND_FAILED",
    message.to_string(),
    true,
  )
  assert_true(@utf8.encode(bounded).length() < 4096)
  assert_true(@json.parse(bounded) is Object(_))
  let human = local_command_diagnostic_text(primary.0, "\u{001b}\n", false)
  assert_true(human.contains(primary.0))
  assert_false(human.contains("\u{001b}"))
  assert_false(human.contains("\n"))
  local_command_diagnostic_reset()
}

///|
test "Pre-Run presentation never reinterprets or truncates a legacy recovery carrier" {
  local_command_diagnostic_reset()
  let original = StringBuilder()
  original.write_string("original Unknown metadata: ")
  for _ in 0..<1000 {
    original.write_string("run-ref/ACTQL_E_PARAMETER_INVALID/\"preserve\"\n")
  }
  let original = original.to_string()
  for json in [false, true] {
    assert_eq(
      local_command_failure_text(original, json),
      "actql-native-client: " + original,
    )
  }
}

///|
test "Query syntax diagnostics keep the code and omit private parser text" {
  local_command_diagnostic_reset()
  let private_text = "synthetic-token=DO_NOT_DISCLOSE\u{001b}"
  let issue : @frontend.Issue = QuerySyntax({
    issue: Syntax(private_text),
    span: None,
  })
  let original : @local_host.NativeClientPreparationIssue = Frontend(issue)
  local_stop_submitted_preparation(Preparation(original)) catch {
    ClientStop(_) => ()
  }
  let (code, message) = local_command_primary_diagnostic(
    "LocalPreparationNotReady",
  )
  assert_eq(code, "ACTQL_E_PROGRAM_INVALID")
  assert_true(message.contains("query syntax"))
  assert_true(message.contains("actql check"))
  for json in [false, true] {
    let rendered = local_command_failure_text("LocalPreparationNotReady", json)
    assert_true(rendered.contains(code))
    assert_true(rendered.contains("query syntax"))
    assert_false(rendered.contains("DO_NOT_DISCLOSE"))
    assert_false(rendered.contains("\u{001b}"))
  }
  command_preparation_diagnostic.val = local_frontend_diagnostic_kind(
    @frontend.QuerySyntax({ issue: Lexical(UnterminatedComment), span: None, }),
  )
  assert_eq(local_command_primary_diagnostic("ignored").0, code)
  assert_true(
    local_command_primary_diagnostic("ignored").1.contains("query syntax"),
  )
  // The parser also reports budget/configuration failures in this carrier.
  // They must not acquire syntax-specific advice merely by sharing its type.
  for
    issue in [
      @frontend.QuerySyntax({ issue: InvalidLimits, span: None, }),
      @frontend.QuerySyntax({ issue: Source(InvalidRange), span: None, }),
      @frontend.InvalidFormat,
      @frontend.WrongQueryForm,
    ] {
    command_preparation_diagnostic.val = local_frontend_diagnostic_kind(issue)
    assert_eq(local_command_primary_diagnostic("ignored").0, code)
    assert_false(
      local_command_primary_diagnostic("ignored").1.contains("query syntax"),
    )
  }
  local_command_diagnostic_reset()
}

///|
test "Query parser resource refusals are not classified as invalid syntax" {
  for
    text in [
      "SELECT " + Array::make(4200, "1").join(","),
      "SELECT " + " ".repeat(65536) + "1 AS value",
    ] {
    guard @frontend.parse_query(text, @frontend.Text) is Err(issue) else {
      fail("the query must exceed the fixed parser resource budget")
    }
    guard issue is QuerySyntax({ issue: Limit(_) | Source(InputLimit), .. }) else {
      fail("the original parser must retain its typed resource cause")
    }
    local_command_diagnostic_reset()
    let original : @local_host.NativeClientPreparationIssue = Frontend(issue)
    local_stop_submitted_preparation(Preparation(original)) catch {
      ClientStop(_) => ()
    }
    let (code, message) = local_command_primary_diagnostic("private source")
    assert_eq(code, "ACTQL_E_PREPARATION_LIMIT")
    assert_true(message.contains("limit"))
    assert_false(message.contains("invalid"))
    for json in [false, true] {
      let rendered = local_command_failure_text("private source", json)
      assert_true(rendered.contains(code))
      assert_false(rendered.contains("private source"))
    }
  }
  assert_true(
    @frontend.parse_query("SELECT 1 AS value", @frontend.Text) is Ok(_),
  )
  local_command_diagnostic_reset()
}

///|
test "Primary file diagnostics disclose closed causes without replacing custody or cleanup families" {
  let prefix = "LocalCommandPreparationUnavailable:configuration-read:filesystem"
  let cases : Array[(@files.NativeBoundedTextIssue, String?)] = [
    (Missing, Some("input file is missing")),
    (CapacityExceeded, Some("configured read limit")),
    (InvalidUtf8, Some("not valid UTF-8")),
    (InvalidLimit, None),
    (Filesystem(Read("SYNTHETIC_OS_SECRET")), None),
    (
      Cleanup(Read("SYNTHETIC_OS_SECRET"), Cleanup("SYNTHETIC_CLEANUP_SECRET")),
      None,
    ),
  ]
  for (issue, hint) in cases {
    local_command_diagnostic_reset()
    let failure : Result[Unit, LocalCommandPreparationIssue] = Err(
      CommandFilesystem(issue),
    )
    let message = try {
      command_preparation_result(failure, stage=Some("configuration-read"))
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_true(message.has_prefix(prefix))
    match hint {
      Some(hint) => assert_true(message.contains(hint))
      None => assert_eq(message, prefix)
    }
    assert_false(message.contains("SYNTHETIC_OS_SECRET"))
    assert_false(message.contains("SYNTHETIC_CLEANUP_SECRET"))
    assert_eq(
      command_preparation_cleanup_kind(CommandFilesystem(issue)),
      "filesystem",
    )
  }
  local_command_diagnostic_reset()
}

///|
test "File Work primary keeps the actual closed reserve cause across cleanup" {
  let primary : @local_host.NativeClientSourceWorkIssue = FileWorkPreparedCapacity(
    @initial_resources.Resource(@initial_resources.RetentionLimit),
  )
  assert_eq(
    local_file_work_preparation_message(primary),
    "LocalSourceWorkEntryUnavailable:prepared-retention",
  )
  assert_eq(
    local_file_work_preparation_message(
      FileWorkPreparedCapacity(@initial_resources.Unavailable),
    ),
    "LocalSourceWorkEntryUnavailable:prepared-unavailable",
  )
  assert_eq(
    local_file_work_preparation_message(Configuration),
    "LocalSourceWorkEntryUnavailable",
  )
  let primary : @local_host.NativeClientSourceWorkIssue? = Some(
    Preparation(
      PublicationInvocation(
        @publication.RunEvidenceReferenceMismatch("SYNTHETIC_PRIVATE_SOURCE"),
      ),
    ),
  )
  let cases : Array[(@local_host.NativeClientSourceWorkIssue?, String)] = [
    (None, "LocalSourcePublicationEvidenceUnavailable"),
    (
      Some(InputLogical(ForeignPrepared)),
      "LocalSourcePublicationEvidenceUnavailable:logical-foreign-prepared",
    ),
    (
      Some(
        Preparation(
          PublicationInvocation(
            @publication.RunEvidenceReferenceMismatch("source_coverage"),
          ),
        ),
      ),
      "LocalSourcePublicationEvidenceUnavailable:preparation-source-coverage",
    ),
    (
      Some(
        InstalledRun(
          Resource(
            @initial_resources.Resource(@initial_resources.InvalidLimits),
          ),
        ),
      ),
      "LocalSourcePublicationEvidenceUnavailable:body-invalid-limits",
    ),
    (primary, "LocalSourcePublicationEvidenceUnavailable:preparation-reference"),
  ]
  for (original, expected) in cases {
    let message = local_file_publication_failure_message(original)
    assert_eq(message, expected)
    assert_false(message.contains("SYNTHETIC_PRIVATE_SOURCE"))
    assert_eq(local_file_publication_failure_message(original), message)
  }
  assert_true(
    primary
    is Some(
      Preparation(
        PublicationInvocation(
          @publication.RunEvidenceReferenceMismatch(original),
        ),
      ),
    ) &&
    original == "SYNTHETIC_PRIVATE_SOURCE",
  )
  let open_cases : Array[(@local_host.NativeClientSourceWorkIssue, String)] = [
    (Configuration, "LocalOriginalSourceWorkUnavailable:configuration"),
    (OriginalRunNotCurrent, "LocalOriginalSourceWorkUnavailable:current"),
    (
      LocalExecution(UnsupportedGraph),
      "LocalOriginalSourceWorkUnavailable:compute-unsupported-graph",
    ),
    (
      LocalExecution(Driver(Configuration(ForeignPreparation))),
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-foreign-preparation",
    ),
    (
      LocalExecution(Driver(Configuration(ForeignRequest(987654321)))),
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-foreign-request",
    ),
    (
      LocalExecution(
        Driver(Configuration(Guard(Execution(Rows(987654321, RowLimit))))),
      ),
      "ACTQL_E_EXECUTION_LIMIT",
    ),
    (
      LocalExecution(
        Driver(
          ExecutionCapacityRefusal(
            @initial_resources.RetentionLimit,
            987654321L,
            987654321L,
            987654321L,
          ),
        ),
      ),
      "ACTQL_E_EXECUTION_LIMIT: Run ended before publication: cause=resource.retention_limit.",
    ),
    (
      LocalExecution(
        Driver(
          ExecutionCapacityRefusal(
            @initial_resources.RetentionLimit,
            31L,
            30L,
            100L,
          ),
        ),
      ),
      "ACTQL_E_EXECUTION_LIMIT: Budget exceeded: phase=local_managed_advance; dimension=retained_bytes; requested_delta=31; remaining=30; policy=100; unit=logical_bytes; setting=native.run.request_memory.retained_bytes. Logical quota, not process RSS.",
    ),
    (
      LocalExecution(
        Driver(
          Configuration(Execution(Rows(987654321, Comparison(InvalidOperand)))),
        ),
      ),
      "LocalOriginalSourceWorkUnavailable:compute-driver-scalar-invalid-operand",
    ),
    (
      LocalExecution(
        Driver(
          Configuration(
            Execution(Rows(987654321, Aggregation(ArithmeticFailure))),
          ),
        ),
      ),
      "LocalOriginalSourceWorkUnavailable:compute-driver-scalar-arithmetic-failure",
    ),
    (
      RelationFile(Resource(@initial_resources.RetentionLimit)),
      "LocalOriginalSourceWorkUnavailable:source-retention",
    ),
    (
      Preparation(
        PublicationInvocation(
          @publication.RunEvidenceReferenceMismatch("SYNTHETIC_PRIVATE_SOURCE"),
        ),
      ),
      "LocalOriginalSourceWorkUnavailable",
    ),
  ]
  for (original, expected) in open_cases {
    let message = local_file_open_failure_message(original)
    assert_eq(message, expected)
    assert_false(message.contains("SYNTHETIC_PRIVATE_SOURCE"))
    assert_false(message.contains("987654321"))
    assert_eq(local_file_open_failure_message(original), message)
    assert_eq(
      command_preparation_cleanup_cause(CommandBusinessEffectStart(original)),
      message,
    )
  }
  let evaluation_cases : Array[(@execution.EvalIssueKind, String)] = [
    (
      MissingValue,
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-missing-value",
    ),
    (
      QueryEvaluationTimeUnavailable,
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-query-time-unavailable",
    ),
    (
      Scalar(ComparisonDomainNotImplemented),
      "LocalOriginalSourceWorkUnavailable:compute-driver-scalar-comparison-domain-unimplemented",
    ),
  ]
  for (kind, expected) in evaluation_cases {
    let message = local_file_evaluation_kind_failure_message(kind)
    assert_eq(message, expected)
    assert_false(message.contains("SYNTHETIC_PRIVATE_SOURCE"))
    assert_false(message.contains("987654321"))
  }
}

///|
test "File Work prepared Resource diagnostics retain distinct original ledger refusals" {
  let cases : Array[(@initial_resources.LedgerIssue, String)] = [
    (
      @initial_resources.InvalidLimits,
      "LocalSourceWorkEntryUnavailable:prepared-resource-invalid-limits",
    ),
    (
      @initial_resources.PlanningLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-planning-limit",
    ),
    (
      @initial_resources.AttemptLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-attempt-limit",
    ),
    (
      @initial_resources.HoldingLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-holding-limit",
    ),
    (
      @initial_resources.TransferLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-transfer-limit",
    ),
    (
      @initial_resources.RetentionLimit,
      "LocalSourceWorkEntryUnavailable:prepared-retention",
    ),
    (
      @initial_resources.ExecutionLimit,
      "LocalSourceWorkEntryUnavailable:prepared-execution",
    ),
    (
      @initial_resources.ForeignOwner,
      "LocalSourceWorkEntryUnavailable:prepared-resource-foreign-owner",
    ),
    (
      @initial_resources.ClosedReservation,
      "LocalSourceWorkEntryUnavailable:prepared-resource-closed-reservation",
    ),
    (
      @initial_resources.ClosedHolding,
      "LocalSourceWorkEntryUnavailable:prepared-resource-closed-holding",
    ),
    (
      @initial_resources.InvalidCharge,
      "LocalSourceWorkEntryUnavailable:prepared-resource-invalid-charge",
    ),
    (
      @initial_resources.IdentityOverflow,
      "LocalSourceWorkEntryUnavailable:prepared-resource-identity-overflow",
    ),
    (
      @initial_resources.TokenLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-token-limit",
    ),
    (
      @initial_resources.CostLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-cost-limit",
    ),
    (
      @initial_resources.DurationLimit,
      "LocalSourceWorkEntryUnavailable:prepared-resource-duration-limit",
    ),
    (
      @initial_resources.ResourceParked,
      "LocalSourceWorkEntryUnavailable:prepared-resource-parked",
    ),
    (
      @initial_resources.ChildFundingUnavailable,
      "LocalSourceWorkEntryUnavailable:prepared-resource-child-funding-unavailable",
    ),
  ]
  for (original, expected) in cases {
    assert_eq(
      local_file_work_preparation_message(
        FileWorkPreparedCapacity(@initial_resources.Resource(original)),
      ),
      expected,
    )
  }
}

///|
test "Checkpoint failure presentation borrows the first closed cause without private payloads" {
  local_command_diagnostic_reset()
  let cases : Array[(LocalCommandPreparationIssue, String)] = [
    (
      CommandAdoption(Journal(CapacityExceeded)),
      "Adoption:Journal(CapacityExceeded)",
    ),
    (
      CommandAdoption(Physical(Physical("PRIVATE_SQL_PATH"))),
      "Adoption:Physical(Physical)",
    ),
    (
      CommandSavedResolution(
        SavedResolutionSigning(OriginalSigningJournal(ChangedIntent)),
      ),
      "SavedResolutionSigning:Journal:ChangedIntent",
    ),
    (
      CommandSavedResolution(
        SavedResolutionSigning(OriginalSigningProof(ProofOriginal(CustodyLost))),
      ),
      "SavedResolutionSigning:ProofJournal:CustodyLost",
    ),
    (
      CommandSavedResolution(
        SavedResolutionSigning(OriginalSigningPhysical(Signing("PRIVATE_KEY"))),
      ),
      "SavedResolutionSigning:Physical",
    ),
    (
      CommandBusinessEffectAcceptance(
        Materials(Input(MaterialsEvidence("PRIVATE_BODY"))),
      ),
      "EffectAcceptanceMaterials:Input",
    ),
  ]
  for (original, cause) in cases {
    for
      prefix in [
        "LocalCheckpointOriginalUnavailable", "LocalCheckpointResolutionUnavailable",
      ] {
      for json in [false, true] {
        let text = local_command_failure_text(
          prefix,
          json,
          primary=Some(original),
        )
        assert_eq(text, "actql-native-client: " + prefix + ":" + cause)
        assert_true(text.length() < 256)
        assert_false(text.contains("PRIVATE_"))
      }
      assert_eq(
        local_command_failure_text(prefix, true),
        "actql-native-client: " + prefix,
      )
    }
    assert_eq(
      local_command_failure_text(
        "OriginalUnknown ref=preserve",
        true,
        primary=Some(original),
      ),
      "actql-native-client: OriginalUnknown ref=preserve",
    )
  }
  guard cases[4].0
    is CommandSavedResolution(
      SavedResolutionSigning(OriginalSigningPhysical(Signing(payload))),
    ) else {
    fail("the original physical failure must remain retained")
  }
  assert_eq(payload, "PRIVATE_KEY")
  local_command_diagnostic_reset()
}

///|
test "Effect proposal stderr distinguishes only the retained execution cause" {
  local_command_diagnostic_reset()
  let code = "LocalOriginalEffectProposalsUnavailable"
  let legacy = "actql-native-client: " + code
  let compute = CommandBusinessEffectProposals(
    HostExecution(Compute(Failure("PRIVATE_VALUE PRIVATE_BODY /private/path"))),
  )
  let fenced = CommandBusinessEffectProposals(HostExecution(Fenced))
  let other = CommandBusinessEffectProposals(ImportObservation(ForeignInput))
  for json in [false, true] {
    assert_eq(
      local_command_failure_text(code, json, primary=Some(compute)),
      legacy + ":EffectHostCompute",
    )
    assert_eq(
      local_command_failure_text(code, json, primary=Some(fenced)),
      legacy + ":EffectHostFenced",
    )
    assert_eq(local_command_failure_text(code, json), legacy)
    assert_eq(
      local_command_failure_text(code, json, primary=Some(other)),
      legacy,
    )
    assert_eq(
      local_command_failure_text(
        "LocalOriginalModelWorkUnavailable",
        json,
        primary=Some(compute),
      ),
      "actql-native-client: LocalOriginalModelWorkUnavailable",
    )
  }
}

///|
test "Effect refusal preserves its typed Preview cause and closed diagnostic" {
  let encoding = @local_host.NativeLocalEffectPreviewIssue::EncodingUnavailable
  assert_true(
    local_file_effect_failure(encoding)
    is Some(
      (
        "LocalOriginalEffectPreviewEncodingUnavailable",
        CommandBusinessEffectProposals(Preview(EncodingUnavailable)),
      ),
    ),
  )
  let stage = @local_host.NativeLocalEffectPreviewIssue::Stage(
    Growth,
    Some(Managed(Ledger(RetentionLimit))),
  )
  assert_true(
    local_file_effect_failure(stage)
    is Some(
      (
        "LocalOriginalEffectPreviewUnavailable",
        CommandBusinessEffectProposals(
          Preview(Stage(Growth, Some(Managed(Ledger(RetentionLimit))))),
        ),
      ),
    ),
  )
  assert_true(
    local_file_effect_failure(
      @local_host.NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable,
    )
    is Some(
      (
        "LocalOriginalEffectDependencyInventoryUnavailable",
        CommandBusinessEffectProposals(Preview(DependencyInventoryUnavailable)),
      ),
    ),
  )
  let prepared = @local_host.NativeLocalEffectPreviewIssue::DependencyInventoryPreparation(
    DependencyInventory(UnusedDependency),
  )
  assert_true(
    local_file_effect_failure(prepared)
    is Some(
      (
        "LocalOriginalEffectDependencyInventoryUnavailable:Managed(DependencyInventory(UnusedDependency))",
        CommandBusinessEffectProposals(
          Preview(
            DependencyInventoryPreparation(
              DependencyInventory(UnusedDependency),
            ),
          ),
        ),
      ),
    ),
  )
}

///|
test "Effect Mapping rule refusal describes the exact-set fix without retaining values" {
  local_command_diagnostic_reset()
  defer local_command_diagnostic_reset()
  let ClientStop(code) = local_preparation_problem_stop(
    "ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH",
    "operation_failed",
    describe_plain=true,
  )
  assert_eq(code, "ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH")
  let wire = local_command_failure_text("PRIVATE_MAPPING_PAYLOAD", true)
  assert_true(wire.contains("ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH"))
  assert_true(wire.contains("match SET to update_fields"))
  assert_true(wire.contains("writable_fields"))
  assert_false(wire.contains("PRIVATE_MAPPING_PAYLOAD"))
}

///|
test "Model HTTP preparation retains closed stage and cause without provider text" {
  assert_eq(
    local_model_http_installation_refusal(
      "Installation",
      @local_host.Egress(UnknownClassification),
    ),
    "LocalModelHttpInstallationRefused:Installation:ModelHttpEgressUnknownClassification",
  )
  assert_eq(
    local_model_http_installation_refusal(
      "Configuration",
      @local_host.Original(CustodyLost),
    ),
    "LocalModelHttpInstallationRefused:Configuration:Original:CustodyLost",
  )
  assert_eq(
    local_model_http_installation_refusal(
      "Installation",
      @local_host.Library(Load(LibraryLoad("private provider diagnostic"))),
    ),
    "LocalModelHttpInstallationRefused:Installation:ModelHttpLibraryLoad",
  )
}

///|
test "saved Effect application reports its original closed Run Read refusal" {
  let original : @local_host.NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerResume(
    HostAttestationOriginal(
      OriginalResources(Read(Read(Resource(ExecutionLimit)))),
    ),
  )
  let error = local_saved_effect_answer_issue(original)
  let stopped = command_preparation_result(Err(error)) catch {
    ClientStop(message) => message
  }
  assert_eq(stopped, "EffectApplicationReadExecutionLimit")
  assert_eq(
    @json.parse(local_command_failure_text(stopped, true)),
    @json.parse(
      (
        #|{"code":"EffectApplicationReadExecutionLimit","message":"EffectApplicationReadExecutionLimit"}
      ),
    ),
  )
  assert_true(
    local_saved_effect_answer_issue(
      SavedEffectAnswerResume(HostAttestationJournal(AuthorizationDenied)),
    )
    is CommandSavedFileResume(HostAttestationJournal(AuthorizationDenied)),
  )
}

///|
test "Model Effect failures preserve the original stage and flag an unrecorded failure" {
  let failure = @local_host.NativeLocalFileEffectModelIssue::Step(
    "LocalOriginalModelExecutionUnavailable",
    NotOpened,
  )
  assert_true(
    local_file_effect_failure(failure)
    is Some(
      ("LocalOriginalModelExecutionUnavailable", CommandBusinessModel(NotOpened)
      ),
    ),
  )
  assert_true(
    local_file_effect_failure(
      @local_host.NativeLocalFileEffectModelIssue::Store(
        StoreOperationUnavailable,
      ),
    )
    is Some(
      (
        "LocalBusinessScopeUnavailable",
        CommandStoreOperation(StoreOperationUnavailable),
      ),
    ),
  )
  let unrecorded = @local_host.NativeLocalFileEffectUnrecordedFailure(
    failure,
    Journal(TransactionUnknown),
  )
  let display = fn(issue : Error) -> String {
    project_file_effect_failure(issue, cause => {
      guard local_file_effect_failure(cause) is Some((code, _)) else {
        return "missing cause"
      }
      stop(code)
    }) catch {
      ClientStop(message) => message
    }
  }
  assert_eq(display(failure), "LocalOriginalModelExecutionUnavailable")
  assert_eq(
    display(unrecorded),
    "LocalOriginalModelExecutionUnavailable (the Run failure could not be recorded)",
  )
}

///|
test "Effect review retention preserves adoption details apart from a missing computation result" {
  assert_true(
    local_file_effect_failure(
      @local_host.NativeLocalFileEffectModelIssue::Retention(CustodyLost),
    )
    is Some(("LocalHostCustodyLost", CommandAdoption(CustodyLost))),
  )
  assert_true(
    local_file_effect_failure(
      @local_host.NativeLocalFileEffectModelIssue::Retention(TransactionUnknown),
    )
    is Some(("LocalAdoptionUnknown", CommandAdoption(TransactionUnknown))),
  )
  assert_true(
    local_file_effect_failure(
      @local_host.NativeLocalEffectComputationIssue::ResultUnavailable,
    )
    is Some(
      (
        "LocalOriginalEffectComputationResultUnavailable",
        CommandApplication("LocalOriginalEffectComputationResultUnavailable"),
      ),
    ),
  )
  assert_true(
    local_file_effect_failure(
      @local_host.NativeLocalEffectProposalStop::ResultUnavailable,
    )
    is None,
  )
}
