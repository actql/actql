///|
extern "js" fn explorer_submit_rejection(
  kind : String,
  reason : String,
) -> ExplorerHostValue = "(kind, reason) => ({kind, reason})"

///|
extern "js" fn explorer_submit_attempt_ref(
  request : ExplorerHostValue,
) -> ExplorerHostValue = "request => ({operation:'submit', attemptId:request.attemptRef.attemptId})"

///|
extern "js" fn explorer_submit_put(
  value : ExplorerHostValue,
  key : String,
  entry : ExplorerHostValue,
) -> Unit = "(value, key, entry) => {value[key] = entry}"

///|
extern "js" fn explorer_submit_guarantee(value : ExplorerHostValue) -> Unit = "value => {value.guarantee = 'attempt_uncommitted_unconsumed'}"

///|
extern "js" fn explorer_submit_attempt(
  request : ExplorerHostValue,
  kind : String,
  outcome : ExplorerHostValue,
) -> ExplorerHostValue = "(request, kind, outcome) => ({kind, attemptRef: request.attemptRef, outcome})"

///|
#export_name("clientValuesProjectSubmitAttempt")
pub fn client_values_project_submit_attempt(
  request : ExplorerHostValue,
  kind : String,
  outcome : ExplorerHostValue,
) -> ExplorerHostValue {
  explorer_submit_attempt(request, kind, outcome)
}

///|
#export_name("clientValuesProjectSubmitRefusal")
pub fn client_values_project_submit_refusal(
  request : ExplorerHostValue,
  reason : String,
) -> ExplorerHostValue {
  let conflict = reason == "intent" || reason == "model_provider_selection"
  let result = explorer_submit_rejection(
    if conflict {
      "conflict"
    } else {
      "refused"
    },
    reason,
  )
  explorer_submit_put(
    result,
    "attemptRef",
    explorer_submit_attempt_ref(request),
  )
  if !conflict {
    explorer_submit_guarantee(result)
  }
  if reason != "authorization" {
    explorer_submit_put(
      result,
      "submissionRef",
      explorer_field(request, "submissionRef"),
    )
    explorer_submit_put(
      result,
      "intentCid",
      explorer_field(request, "intentCid"),
    )
  }
  result
}

///|
#export_name("clientValuesProjectNamedSubmitAttempt")
pub fn client_values_project_named_submit_attempt(
  request : ExplorerHostValue,
  kind : String,
  reason : String,
  outcome : ExplorerHostValue,
) -> ExplorerHostValue {
  let result = if kind == "observed" {
    explorer_submit_attempt(request, kind, outcome)
  } else {
    let result = explorer_submit_rejection(kind, reason)
    explorer_submit_put(
      result,
      "attemptRef",
      explorer_field(request, "attemptRef"),
    )
    if kind == "refused" {
      explorer_submit_guarantee(result)
    }
    result
  }
  explorer_submit_put(
    result,
    "requestName",
    explorer_field(request, "requestName"),
  )
  explorer_submit_put(result, "intentCid", explorer_field(request, "intentCid"))
  result
}

///|
extern "js" fn explorer_submit_preparing(
  request : ExplorerHostValue,
) -> ExplorerHostValue =
  #|({intentCid, submissionRef}) => ({kind:'preparing', intentCid, submissionRef})

///|
#export_name("clientValuesProjectNamedPreparing")
pub fn client_values_project_named_preparing(
  request : ExplorerHostValue,
) -> ExplorerHostValue {
  explorer_submit_preparing(request)
}

///|
extern "js" fn explorer_submit_same_failure(
  left : ExplorerHostValue,
  right : ExplorerHostValue,
) -> Bool = "(left, right) => Object.is(left, right)"

///|
extern "js" fn explorer_submit_equal(
  left : ExplorerHostValue,
  right : ExplorerHostValue,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn explorer_submit_cleanup_pending(
  failure : ExplorerHostValue,
) -> Bool = "cause => cause?.cleanupPending === true"

///|
extern "js" fn explorer_submit_cleanup_handle(
  failure : ExplorerHostValue,
) -> Bool = "cause => cause?.cleanupHandle !== undefined"

///|
#export_name("clientValuesCanRecordUnadmittedFailure")
pub fn client_values_can_record_unadmitted_failure(
  current : ExplorerHostValue,
  expected : ExplorerHostValue,
  unadmitted : ExplorerHostValue,
  primary : ExplorerHostValue,
  recognized : () -> Bool,
) -> Bool {
  explorer_is(explorer_field(current, "phase"), "preparing") &&
  explorer_missing(explorer_field(current, "internallyAccepted")) &&
  explorer_submit_equal(
    explorer_field(current, "outerRevision"),
    explorer_field(expected, "outerRevision"),
  ) &&
  explorer_submit_equal(
    explorer_field(current, "intentCid"),
    explorer_field(expected, "intentCid"),
  ) &&
  !explorer_missing(unadmitted) &&
  explorer_submit_same_failure(explorer_field(unadmitted, "error"), primary) &&
  recognized() &&
  !explorer_submit_cleanup_pending(primary) &&
  !explorer_submit_cleanup_handle(primary)
}

///|
#export_name("clientValuesCheckEffectSubmitAdmission")
pub fn client_values_check_effect_submit_admission(
  recorded : ExplorerHostValue,
  reply : ExplorerHostValue,
) -> Unit {
  if !explorer_submit_equal(
      explorer_field(recorded, "revision"),
      explorer_field(reply, "revision"),
    ) ||
    !explorer_submit_equal(
      explorer_field(explorer_field(recorded, "ref"), "runDefinitionCid"),
      explorer_field(explorer_field(reply, "ref"), "runDefinitionCid"),
    ) {
    explorer_read_throw(
      @node_journal.coded_error("InvalidClientHostSubmissionOutcome"),
    )
  }
}

///|
#external
pub type NodeExplorerSubmitFlights

///|
extern "js" fn explorer_submit_flights(
  run : (
    String,
    Bool,
    String,
    () -> @js_async.Promise[Unit],
    () -> ExplorerHostValue,
    (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
    () -> ExplorerHostValue,
    () -> @js_async.Promise[ExplorerHostValue],
    () -> Unit,
  ) -> @js_async.Promise[@node_journal.HostOperationOutcome],
) -> NodeExplorerSubmitFlights = "run => ({run})"

///|
extern "js" fn explorer_flight_node_data(
  value : ExplorerHostValue,
) -> NodeValuesSubmitData = "value => value"

///|
async fn drive_explorer_submit_flight(
  flights : Map[String, @js_async.Promise[ExplorerHostValue]],
  request_key : String,
  originally_retained : Bool,
  intent : String,
  authorize : () -> @js_async.Promise[Unit],
  check : () -> ExplorerHostValue,
  observed : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  capacity : () -> ExplorerHostValue,
  begin : () -> @js_async.Promise[ExplorerHostValue],
  release : () -> Unit,
) -> ExplorerHostValue raise ExplorerOperationFailure {
  while flights.get(request_key) is Some(active) {
    let reply = explorer_require(
      explorer_await(() => active, "ClientSubmissionOutcomeUnavailable"),
    )
    explorer_require(explorer_await(authorize, "ClientConnectionDenied"))
    let current = explorer_require(@node_journal.attempt(check))
    if !explorer_is(explorer_field(current, "kind"), "checked") {
      return current
    }
    let retained = explorer_field(current, "retained")
    if !explorer_missing(retained) {
      return explorer_require(
        explorer_await(
          () => observed(retained),
          "ClientSubmissionOutcomeUnavailable",
        ),
      )
    }
    let no_capacity = explorer_require(
      @node_journal.attempt(() => {
        client_values_submit_after_unused_flight(
          originally_retained,
          explorer_flight_node_data(reply),
          intent,
        )
      }),
    )
    if no_capacity {
      return explorer_require(@node_journal.attempt(capacity))
    }
  }
  let active = explorer_require(@node_journal.attempt(begin))
  flights[request_key] = active
  let result = explorer_await(
    () => active,
    "ClientSubmissionOutcomeUnavailable",
  )
  explorer_require(@node_journal.attempt(release))
  // Only the flight that installed the entry can remove it.
  flights.remove(request_key)
  explorer_require(result)
}

///|
#export_name("clientValuesSubmitFlightControl")
pub fn client_values_submit_flight_control() -> NodeExplorerSubmitFlights {
  let flights : Map[String, @js_async.Promise[ExplorerHostValue]] = Map([])
  explorer_submit_flights((
    request_key,
    retained,
    intent,
    authorize,
    check,
    observed,
    capacity,
    begin,
    release,
  ) => {
    @js_async.Promise::from_async(() => {
      explorer_host_success(
        drive_explorer_submit_flight(
          flights, request_key, retained, intent, authorize, check, observed, capacity,
          begin, release,
        ),
      ) catch {
        ExplorerOperationFailure(cause) =>
          @node_journal.operation_failure(cause)
      }
    })
  })
}

///|
extern "js" fn explorer_submit_outcome(
  request : ExplorerHostValue,
  kind : String,
  intent : String,
  history : ExplorerHostValue,
) -> ExplorerHostValue =
  #|(request, kind, intentCid, unresolvedHistory) => ({kind, submissionRef:request.submissionRef, intentCid, ...(unresolvedHistory === undefined ? {} : {unresolvedHistory})})

///|
#export_name("clientValuesProjectReadySubmission")
pub fn client_values_project_ready_submission(
  request : ExplorerHostValue,
  intent : String,
  admission : ExplorerHostValue,
  history : ExplorerHostValue,
) -> ExplorerHostValue {
  let outcome = explorer_submit_outcome(request, "ready", intent, history)
  explorer_submit_put(outcome, "admission", admission)
  outcome
}

///|
extern "js" fn explorer_submit_run_ref(
  scope : ExplorerHostValue,
  definition : ExplorerHostValue,
) -> ExplorerHostValue =
  #|({namespaceId, authorityScopeCid}, runDefinitionCid) => Object.freeze({namespaceId, authorityScopeCid, runDefinitionCid})

///|
extern "js" fn explorer_submit_note(
  value : ExplorerHostValue,
  key : String,
) -> ExplorerHostValue = "(value, key) => value?.[key]"

///|
fn explorer_submit_same_run(
  left : ExplorerHostValue,
  right : ExplorerHostValue,
) -> Bool {
  explorer_submit_equal(
    explorer_field(left, "namespaceId"),
    explorer_field(right, "namespaceId"),
  ) &&
  explorer_submit_equal(
    explorer_field(left, "authorityScopeCid"),
    explorer_field(right, "authorityScopeCid"),
  ) &&
  explorer_submit_equal(
    explorer_field(left, "runDefinitionCid"),
    explorer_field(right, "runDefinitionCid"),
  )
}

///|
async fn drive_explorer_submission_observation(
  request : ExplorerHostValue,
  scope : ExplorerHostValue,
  retained : ExplorerHostValue,
  authorize : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  assert_scope : () -> @js_async.Promise[Unit],
  observe : () -> ExplorerHostValue,
  unresolved : () -> ExplorerHostValue,
  project_ready : (ExplorerHostValue) -> ExplorerHostValue,
  publish : (ExplorerHostValue, ExplorerHostValue) -> ExplorerHostValue,
  problem : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
) -> ExplorerHostValue raise ExplorerOperationFailure {
  let phase = explorer_text(explorer_field(retained, "phase"))
  let intent = explorer_text(explorer_field(retained, "intentCid"))
  let history = explorer_field(retained, "unresolvedHistory")
  if phase == "not_accepted" || phase == "preparation_failed" {
    let outcome = explorer_submit_outcome(request, phase, intent, history)
    explorer_submit_put(outcome, "problem", explorer_field(retained, "problem"))
    return explorer_require(
      explorer_await(
        () => problem(outcome),
        "InvalidClientHostSubmissionOutcome",
      ),
    )
  }
  let original = explorer_field(retained, "internallyAccepted")
  if explorer_missing(original) {
    if phase == "preparing" {
      return explorer_submit_outcome(request, "preparing", intent, history)
    }
    return explorer_require(@node_journal.attempt(unresolved))
  }
  let definition = explorer_field(original, "definitionCid")
  let run_ref = explorer_submit_run_ref(scope, definition)
  let allowed = explorer_require(
    explorer_await(() => authorize(run_ref), "ClientRequestLookupDenied"),
  )
  guard @node_journal.is_true(allowed) else {
    return explorer_require(@node_journal.attempt(unresolved))
  }
  explorer_require(explorer_await(assert_scope, "ClientRequestLookupDenied"))
  let current = explorer_require(@node_journal.attempt(observe))
  guard !explorer_missing(current) &&
    explorer_submit_equal(
      explorer_field(current, "intentCid"),
      explorer_field(retained, "intentCid"),
    ) &&
    explorer_submit_equal(
      explorer_submit_note(
        explorer_field(current, "internallyAccepted"),
        "definitionCid",
      ),
      definition,
    ) else {
    return explorer_require(@node_journal.attempt(unresolved))
  }
  if !explorer_missing(explorer_field(current, "admissionWire")) {
    let outcome = explorer_require(
      @node_journal.attempt(() => project_ready(current)),
    )
    let actual_ref = explorer_field(explorer_field(outcome, "admission"), "ref")
    if explorer_submit_same_run(actual_ref, run_ref) {
      return outcome
    }
    return explorer_require(@node_journal.attempt(unresolved))
  }
  guard phase == "preparing" &&
    explorer_is(explorer_field(current, "phase"), "preparing") else {
    return explorer_require(@node_journal.attempt(unresolved))
  }
  explorer_require(
    @node_journal.attempt(() => {
      publish(definition, explorer_field(original, "revision"))
    }),
  )
}

///|
#export_name("clientValuesObserveSubmission")
pub fn client_values_observe_submission(
  request : ExplorerHostValue,
  scope : ExplorerHostValue,
  retained : ExplorerHostValue,
  authorize : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  assert_scope : () -> @js_async.Promise[Unit],
  observe : () -> ExplorerHostValue,
  unresolved : () -> ExplorerHostValue,
  project_ready : (ExplorerHostValue) -> ExplorerHostValue,
  publish : (ExplorerHostValue, ExplorerHostValue) -> ExplorerHostValue,
  problem : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    explorer_host_success(
      drive_explorer_submission_observation(
        request, scope, retained, authorize, assert_scope, observe, unresolved, project_ready,
        publish, problem,
      ),
    ) catch {
      ExplorerOperationFailure(cause) => @node_journal.operation_failure(cause)
    }
  })
}

///|
#external
pub type NodeExplorerSubmitClock

///|
extern "js" fn explorer_submit_clock(
  retain : (String, String) -> () -> Unit,
  observe : (String) -> String?,
) -> NodeExplorerSubmitClock = "(retain, observe) => ({retain, observe})"

///|
#export_name("clientValuesSubmissionClock")
pub fn client_values_submission_clock() -> NodeExplorerSubmitClock {
  let times : Map[String, String] = Map([])
  explorer_submit_clock(
    (key, observed_at) => {
      times[key] = observed_at
      () => times.remove(key)
    },
    key => times.get(key),
  )
}

///|
priv enum SubmitProblemEvidence {
  NoneRequired
  InvalidInput
  AnalysisBudget
  ImplementationLimit
}

///|
fn submit_problem_evidence(code : String) -> SubmitProblemEvidence {
  match code {
    "ClientProgramInvalidInput"
    | "ClientProgramParameterUndeclared"
    | "ClientProgramTimestampPatternInvalid"
    | "ClientProgramAggregateOrderRequired"
    | "ClientProgramOrderUnresolved"
    | "ClientSuppliedParameterUndeclared" => InvalidInput
    "ClientProgramAnalysisLimit" => AnalysisBudget
    "ClientProgramImplementationLimit" => ImplementationLimit
    _ => NoneRequired
  }
}

///|
extern "js" fn explorer_submit_report(
  value : ExplorerHostValue,
) -> ExplorerHostValue = "value => value?.report ?? value?.partial_report"

///|
extern "js" fn explorer_submit_array_length(value : ExplorerHostValue) -> Int32 = "value => value?.length ?? 0"

///|
extern "js" fn explorer_submit_mask_problem(
  outcome : ExplorerHostValue,
) -> ExplorerHostValue =
  #|outcome => ({...outcome, problem:{code:"ClientProgramRejected", classification:"operation_failed"}})

///|
#export_name("clientValuesSupportsSubmittedCheck")
pub fn client_values_supports_submitted_check(
  intent : ExplorerHostValue,
) -> Bool {
  let kind = explorer_text(explorer_field(intent, "kind"))
  kind == "program" ||
  (
    kind == "aql" &&
    (match
      explorer_text(explorer_field(explorer_field(intent, "input"), "format")) {
      "sql" | "aql" | "aql-text" => true
      _ => false
    })
  )
}

///|
fn explorer_submit_report_disclosable(
  intent : ExplorerHostValue,
  evidence : SubmitProblemEvidence,
  report : ExplorerHostValue,
  observed : ExplorerHostValue,
  valid_report : (ExplorerHostValue) -> Bool,
) -> Bool {
  guard !(evidence is NoneRequired) else { return true }
  guard valid_report(report) &&
    explorer_is(
      explorer_submit_note(explorer_submit_note(observed, "scope"), "kind"),
      "bound_input",
    ) else {
    return false
  }
  let coverage = explorer_field(observed, "coverage")
  if explorer_is(explorer_field(intent, "kind"), "program") &&
    explorer_submit_array_length(explorer_field(coverage, "unresolved")) > 0 {
    return false
  }
  match evidence {
    InvalidInput => explorer_is(explorer_field(observed, "verdict"), "invalid")
    AnalysisBudget | ImplementationLimit => {
      let expected = if evidence is AnalysisBudget {
        "analysis_budget_exhausted"
      } else {
        "implementation_limit"
      }
      owner_array(explorer_field(coverage, "limits"))
      .iter()
      .any(limit => explorer_is(explorer_field(limit, "code"), expected))
    }
    NoneRequired => true
  }
}

///|
async fn drive_submit_problem_disclosure(
  outcome : ExplorerHostValue,
  original : ExplorerHostValue,
  read_intent : () -> ExplorerHostValue,
  check : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  valid_report : (ExplorerHostValue) -> Bool,
  assert_scope : () -> @js_async.Promise[Unit],
  freeze : (ExplorerHostValue) -> ExplorerHostValue,
) -> ExplorerHostValue raise ExplorerOperationFailure {
  let kind = explorer_text(explorer_field(outcome, "kind"))
  guard kind == "not_accepted" || kind == "preparation_failed" else {
    return outcome
  }
  let evidence = submit_problem_evidence(
    explorer_text(explorer_field(explorer_field(outcome, "problem"), "code")),
  )
  let has_original = !explorer_missing(original)
  if evidence is NoneRequired && !has_original {
    return outcome
  }
  let intent = explorer_require(@node_journal.attempt(read_intent))
  if !client_values_supports_submitted_check(intent) {
    if has_original {
      explorer_require(
        explorer_await(assert_scope, "ClientRequestLookupDenied"),
      )
    }
    return outcome
  }
  // A transient original (including null) never permits a new check.
  // A retained lookup can use the current audience's check-only port.
  let report = if has_original {
    Ok(original)
  } else {
    explorer_await(() => check(intent), "ClientRequestLookupDenied")
  }
  let disclosable = match report {
    Ok(report) =>
      @node_journal.attempt(() => {
        explorer_submit_report_disclosable(
          intent,
          evidence,
          report,
          explorer_submit_report(report),
          valid_report,
        )
      }).unwrap_or(evidence is NoneRequired)
    Err(_) => evidence is NoneRequired
  }
  explorer_require(explorer_await(assert_scope, "ClientRequestLookupDenied"))
  explorer_require(
    @node_journal.attempt(() => {
      freeze(
        if disclosable {
          outcome
        } else {
          explorer_submit_mask_problem(outcome)
        },
      )
    }),
  )
}

///|
#export_name("clientValuesDiscloseSubmitProblem")
pub fn client_values_disclose_submit_problem(
  outcome : ExplorerHostValue,
  original : ExplorerHostValue,
  read_intent : () -> ExplorerHostValue,
  check : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  valid_report : (ExplorerHostValue) -> Bool,
  assert_scope : () -> @js_async.Promise[Unit],
  freeze : (ExplorerHostValue) -> ExplorerHostValue,
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    explorer_host_success(
      drive_submit_problem_disclosure(
        outcome, original, read_intent, check, valid_report, assert_scope, freeze,
      ),
    ) catch {
      ExplorerOperationFailure(cause) => @node_journal.operation_failure(cause)
    }
  })
}

///|
#export_name("clientValuesClassifySubmitProblem")
pub fn client_values_classify_submit_problem(code : String) -> String {
  match code {
    "ClientProgramInvalidInput" | "ClientParametersInvalid" => "invalid_input"
    "ClientProgramNeedsInputs" => "requirements"
    "ClientProgramUnsupported"
    | "ClientParametersTooLarge"
    | "ClientProgramAnalysisLimit"
    | "ClientProgramImplementationLimit" => "implementation_limit"
    _ => "operation_failed"
  }
}

///|
extern "js" fn explorer_submit_problem(
  code : ExplorerHostValue,
  classification : String,
) -> ExplorerHostValue = "(code, classification) => ({code, classification})"

///|
#export_name("clientValuesProjectPreparationProblem")
pub fn client_values_project_preparation_problem(
  original_code : ExplorerHostValue,
  original_refusal : ExplorerHostValue,
  request : ExplorerHostValue,
  check : ExplorerHostValue,
) -> ExplorerHostValue {
  let selected = original_refusal
  let normalized = if explorer_is(selected, "ClientProgramRejected") &&
    explorer_is(explorer_field(request, "kind"), "aql") &&
    explorer_is(explorer_submit_note(check, "outcome"), "completed") &&
    explorer_is(
      explorer_field(
        explorer_field(explorer_field(check, "report"), "scope"),
        "kind",
      ),
      "bound_input",
    ) &&
    explorer_is(
      explorer_field(explorer_field(check, "report"), "verdict"),
      "invalid",
    ) {
    "ClientProgramInvalidInput"
  } else {
    explorer_text(selected)
  }
  let has_original = !explorer_missing(original_code)
  let classification = client_values_classify_submit_problem(
    if has_original {
      explorer_text(original_refusal)
    } else {
      normalized
    },
  )
  let code = if has_original {
    original_code
  } else if normalized == "ClientProgramInvalidInput" {
    explorer_submit_value(normalized)
  } else {
    selected
  }
  explorer_submit_problem(code, classification)
}

///|
extern "js" fn explorer_submit_value(text : String) -> ExplorerHostValue = "text => text"
