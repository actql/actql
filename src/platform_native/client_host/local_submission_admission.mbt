///|
pub(all) enum NativeLocalSubmissionRecordIssue {
  JournalCapacity(@host.ClientJournalEncodingIssue)
  Authority
  Journal(NativeLocalAdoptionIssue)
}

///|
pub(all) enum NativeLocalSubmissionRecordPhase {
  PreparationRefused
  AlreadyAdmitted(NativeClientSubmittedRunAdmission)
  HeldPreparation
  AwaitingAdmission
}

///|
/// A retained preparation problem takes precedence over admission reporting.
pub fn native_local_submission_record_phase(
  original : NativeClientSubmittedIntentRecord,
) -> NativeLocalSubmissionRecordPhase {
  if original.preparation_checkpoint_cid is Some(_) {
    return HeldPreparation
  }
  if native_client_submitted_preparation_problem(original) is Some(_) {
    return PreparationRefused
  }
  match native_client_submitted_run_admission(original) {
    Some(admission) => AlreadyAdmitted(admission)
    None => AwaitingAdmission
  }
}

///|
/// An exact admitted intent can enter preparation again only with live RunRead.
pub fn NativeLocalJournalCapture::resume_retained_submission_in_original_read(
  self : Self,
  original : NativeClientSubmittedIntentRecord,
  scope : String,
  principal : String,
  connection : String,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  match native_local_submission_record_phase(original) {
    AlreadyAdmitted(_) if original.unstarted_run_replay ||
      original.needs_cancelled_save_recovery =>
      self
      .admit_submitted_run_read_in_original_read(
        scope, principal, connection, https_write,
      )
      .map(_ => true)
    _ => Ok(false)
  }
}

///|
fn supports_unstarted_computation_replay(
  preparation : NativeClientSubmittedPreparation,
) -> Bool {
  native_client_submitted_preparation(preparation) is Computation(prepared) &&
  @host.prepared_client_composed_infer_count(prepared) is Some(_) &&
  @host.prepared_client_serialization_occurrences(prepared).is_empty()
}

///|
pub(all) struct NativeLocalSubmissionOptions {
  name : String?
  restart : (NativeClientSubmissionReference, String)?
}

///|
pub(all) enum NativeLocalSubmissionPreparationRefusal {
  InitialInput(NativeLocalRunPolicyBinding, (String, String))
  PreparedInput(NativeLocalRunPolicyBinding, (String, String))
}

///|
pub(all) enum NativeLocalSubmissionAuthority {
  SelectedSubjects(String, String, () -> Bool)
  AdoptedPolicy(NativeLocalRunPolicyBinding, NativeLocalSubmissionOptions)
}

///|
pub(all) struct NativeLocalPreparedSubmission {
  authority : NativeLocalSubmissionAuthority
  scope : String
  reference : NativeClientSubmissionReference
  preparation : NativeClientSubmittedPreparation
  intent : @host.ClientSubmittedIntent
  preparing_attempt : (String, String)
}

///|
pub(all) struct NativeLocalCancelledSaveRecovery[Failure] {
  clock : () -> String
  bind_publisher : (
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  ) -> Result[NativeLocalPublisherBinding, Failure]
  read_error : (NativeLocalAdoptionIssue) -> Failure
  save_error : (NativeLocalAdoptionIssue) -> Failure
}

///|
pub(all) enum NativeLocalPreparedSubmissionOutcome {
  PrepareRun(NativeClientSubmittedIntentRecord)
  ExistingPreparation(NativeClientSubmittedIntentRecord)
  ExistingRun(
    NativeClientSubmittedRunAdmission,
    NativeClientSubmissionReference,
    NativeClientSavedRunState?,
  )
  RefusedPreparation(NativeClientSubmittedIntentRecord, Bool)
  ExistingName(NativeClientNamedSubmissionLookup)
}

///|
pub(all) enum NativeLocalPreparedSubmissionIssue[Failure] {
  Recording(NativeLocalSubmissionRecordIssue)
  Refusal(NativeLocalAdoptionIssue)
  Recovery(Failure)
}

///|
/// Record the admitted input once. Only a previously accepted Run can
/// recover a cancelled Save, and only a preparing intent can become a Run.
pub fn[Failure] NativeLocalJournalCapture::begin_prepared_local_submission(
  self : Self,
  input : NativeLocalPreparedSubmission,
  clock : () -> Double,
  recovery : NativeLocalCancelledSaveRecovery[Failure],
  preparation_refusal~ : NativeLocalSubmissionPreparationRefusal? = None,
  approved_preparation~ : NativeLocalApprovedPreparation? = None,
) -> Result[
  NativeLocalPreparedSubmissionOutcome,
  NativeLocalPreparedSubmissionIssue[Failure],
] {
  if input.authority is AdoptedPolicy(binding, _) &&
    binding.debug_resume is Some(debug) {
    guard approved_preparation is None &&
      preparation_refusal is None &&
      debug.matches_submission(input) else {
      return Err(Recording(Authority))
    }
    return Ok(PrepareRun(debug.submitted))
  }
  if approved_preparation is Some(approved) {
    guard preparation_refusal is None && approved.matches(input) else {
      return Err(Recording(Authority))
    }
    return Ok(PrepareRun(approved.submitted))
  }
  let { authority, scope, reference, preparation, intent, preparing_attempt, } = input
  let initial_problem : @host.ClientNodeSubmissionInitialProblem? = match
    preparation_refusal {
    Some(InitialInput(_, problem)) =>
      Some({
        namespace_id: preparing_attempt.0,
        attempt_id: preparing_attempt.1,
        problem,
      })
    _ => None
  }
  let (principal, connection, https_write, recorded) = match authority {
    SelectedSubjects(principal, connection, current) =>
      (
        principal,
        connection,
        None,
        self
        .record_checked_local_submission(
          principal,
          connection,
          scope,
          reference,
          preparation,
          intent,
          clock,
          selection_current=Some(current),
          initial_problem~,
          preparing_attempt~,
        )
        .map(record => (record, false)),
      )
    AdoptedPolicy(policy, options) => {
      let (principal, connection) = policy.subjects()
      let recorded = match options.name {
        Some(name) =>
          match
            self.record_checked_named_local_submission(
              policy,
              name,
              scope,
              reference,
              preparation,
              intent,
              clock(),
              preparing_attempt.1,
            ) {
            Ok(NamedSubmission(fresh, original)) => Ok((original, !fresh))
            Ok(existing) => return Ok(ExistingName(existing))
            Err(issue) => Err(issue)
          }
        None =>
          self
          .record_checked_local_submission(
            principal,
            connection,
            scope,
            reference,
            preparation,
            intent,
            clock,
            https_write=policy.https_write,
            restart=options.restart,
            initial_problem~,
            preparing_attempt~,
          )
          .map(record => (record, false))
      }
      (principal, connection, policy.https_write, recorded)
    }
  }
  let (original, existing_name) = match recorded {
    Ok(record) => record
    Err(issue) => return Err(Recording(issue))
  }
  let replay_unstarted = original.unstarted_run_replay &&
    supports_unstarted_computation_replay(preparation)
  match native_local_submission_record_phase(original) {
    // A definite refusal can only finish an unadmitted intent. In a race,
    // return the winning admission without entering unstarted or Save recovery.
    AlreadyAdmitted(existing) if preparation_refusal is Some(_) =>
      Ok(ExistingRun(existing, original.reference, None))
    AlreadyAdmitted(existing) if replay_unstarted ||
      original.needs_cancelled_save_recovery => {
      let read = match
        self.admit_submitted_run_read_in_original_read(
          scope, principal, connection, https_write,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Recording(Journal(issue)))
      }
      if replay_unstarted &&
        native_client_submitted_preparation(preparation)
        is Computation(prepared) {
        let selection_current = match authority {
          SelectedSubjects(_, _, current) => current
          AdoptedPolicy(_, _) => () => true
        }
        return self
          .recover_delegated_source_pre_dispatch_refusal(
            read,
            original.reference,
            existing,
            prepared,
            recovery.clock,
            selection_current,
            https_write,
          )
          .map(retained => {
            if retained {
              ExistingRun(existing, original.reference, None)
            } else {
              PrepareRun(original)
            }
          })
          .map_err(issue => Recording(Journal(issue)))
      }
      self
      .recover_cancelled_local_submission(
        read,
        original.reference,
        existing,
        preparation,
        recovery.clock,
        recovery.bind_publisher,
        recovery.read_error,
        recovery.save_error,
      )
      .map(saved => ExistingRun(existing, original.reference, saved))
      .map_err(issue => Recovery(issue))
    }
    _ if existing_name => Ok(ExistingName(NamedSubmission(false, original)))
    HeldPreparation => Ok(ExistingPreparation(original))
    PreparationRefused =>
      Ok(RefusedPreparation(original, original.recorded_initial_refusal()))
    AlreadyAdmitted(existing) =>
      Ok(ExistingRun(existing, original.reference, None))
    AwaitingAdmission => {
      if preparation_refusal
        is Some(InitialInput(policy, problem) | PreparedInput(policy, problem)) {
        return self
          .record_local_preparation_refusal_in_original_read(
            policy,
            original,
            problem,
            clock,
            unclaimed=None,
          )
          .map(refused => RefusedPreparation(refused, true))
          .map_err(issue => Refusal(issue))
      }
      // The intent COMMIT can return to the Host before the first Run write.
      // Recheck its Local Account here even within one retained Read.
      if authority is AdoptedPolicy(binding, _) && https_write is None {
        guard self.opening is JournalAcquired(host) &&
          physical_equal(host, binding.host) else {
          return Err(Recording(Authority))
        }
        if self.check_original_submission_account_in_original_read()
          is Err(issue) {
          return Err(Recording(Journal(issue)))
        }
      }
      Ok(PrepareRun(original))
    }
  }
}

///|
/// Confirm the same physical Account and sealed configuration after acquiring
/// a writer or returning from the intent COMMIT. The caller still must check
/// the submission tuple under this Read. Observing the Account grants no work.
pub fn NativeLocalJournalCapture::check_original_submission_account_in_original_read(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    self.original_resources is Some(resources) else {
    return Err(CustodyLost)
  }
  let construction = Some(value => resources.prepare_account_construction(value))
  self
  .check_original_read_lifetime()
  .bind(_ => host.session.check_account_source_original(construction))
  .bind(_ => {
    host.session.stage_configuration_after_read_custody(
      require_existing=true,
      construction~,
    )
  })
}

///|
fn NativeLocalJournalCapture::record_checked_named_local_submission(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  name : String,
  scope : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  intent : @host.ClientSubmittedIntent,
  now : Double,
  attempt_id : String,
) -> Result[NativeClientNamedSubmissionLookup, NativeLocalSubmissionRecordIssue] {
  let checked = check_native_client_submission_journal_capacity(
    native_client_submitted_preparation(preparation),
    reference,
    intent,
    self.max_retained_intent_bytes,
  )
  checked
  .map_err(issue => NativeLocalSubmissionRecordIssue::JournalCapacity(issue))
  .bind(_ => {
    self
    .resolve_local_submission_name_in_original_read(
      policy,
      name,
      intent,
      Some(reference),
      scope,
      now,
      attempt_id=Some(attempt_id),
    )
    .map_err(issue => NativeLocalSubmissionRecordIssue::Journal(issue))
  })
}

///|
/// Check the encoded journal budget before recording the original intent.
/// The CLI may still need its original physical selection around that Write.
fn NativeLocalJournalCapture::record_checked_local_submission(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  intent : @host.ClientSubmittedIntent,
  now : () -> Double,
  selection_current~ : (() -> Bool)? = None,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
  restart~ : (NativeClientSubmissionReference, String)? = None,
  initial_problem~ : @host.ClientNodeSubmissionInitialProblem? = None,
  preparing_attempt~ : (String, String),
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalSubmissionRecordIssue] {
  let current = () => selection_current.map(check => check()).unwrap_or(true)
  match
    check_native_client_submission_journal_capacity(
      native_client_submitted_preparation(preparation),
      reference,
      intent,
      self.max_retained_intent_bytes,
    ) {
    Ok(_) => ()
    Err(@host.CapacityExceeded) if !current() => return Err(Authority)
    Err(issue) => return Err(JournalCapacity(issue))
  }
  if !current() {
    return Err(Authority)
  }
  let record = match
    self.record_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      reference,
      intent,
      now(),
      https_write~,
      restart~,
      initial_problem~,
      preparing_attempt=Some(preparing_attempt),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if !current() {
    return Err(Authority)
  }
  Ok(record)
}

///|
fn native_local_query_input_problem(
  environment : NativeLocalAdoptedRequestEnvironment,
) -> (String, String) {
  let code = if environment.source is None {
    @host.client_authored_query_input_problem
  } else {
    "ClientProgramInvalidInput"
  }
  (code, "invalid_input")
}

///|
/// A checked Plan may refuse before an execution or Submission exists.
pub fn NativeClientSubmittedPreparationIssue::checked_plan_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    RequestPreparation(CheckedPlanUnsupported) => unsupported_source_plan()
    Request(Preparation(ProgramCheck(EffectCompilation(Static(issue))))) =>
      checked_effect_plan_refusal(issue)
    _ => None
  }
}

///|
fn checked_effect_plan_refusal(
  issue : @stage_results.EffectStaticCandidateIssue,
) -> (String, String)? {
  if issue is MappingRules(rule) &&
    @stage_results.effect_mapping_rule_issue_kind(rule)
    is Permission(NoMatchingRule) {
    unsupported_source_plan()
  } else {
    None
  }
}

///|
/// Preserve a confirmed authored refusal on the original Submission.
/// No Source or Run has been acquired at this point.
fn NativeClientSubmittedPreparationIssue::problem_from_checked_input(
  self : NativeClientSubmittedPreparationIssue,
  environment : NativeLocalAdoptedRequestEnvironment,
  checked_input_visible~ : () -> Bool = () => false,
) -> (String, String)? {
  match self {
    _ if self.checked_plan_refusal() is Some(problem) => Some(problem)
    ReadOnlyEffect => Some(("ACTQL_E_READ_ONLY_EFFECT", "operation_failed"))
    Request(Preparation(ProgramJson(Syntax(issue))))
    | StructuralRefusal({ issue: Preparation(ProgramJson(Syntax(issue))), .. }) if @checked.diagnostic_category(
        @checked.program_input_diagnostic(issue),
      )
      is InvalidInput =>
      Some((@host.client_authored_program_structure_problem, "invalid_input"))
    Request(Preparation(ProgramCheck(EffectCompilation(Static(issue))))) if @stage_results.effect_static_input_invalid(
        issue,
      ) => Some(("ClientProgramRejected", "operation_failed"))
    Request(
      Preparation(ParameterDeclarations(ParameterIssue(EmptyDeclarations, ..))),
    ) => Some(("ClientParametersInvalid", "invalid_input"))
    Request(Preparation(ProgramCheck(Compilation(ValuesProfileUnsupported)))) =>
      Some(("ClientProgramUnsupported", "implementation_limit"))
    // The checked Source profile conclusively rejects direct nested arrays.
    // Keep the public refusal generic and leave opaque array limits unclassified.
    Request(
      Preparation(
        SourceInput(
          Source(
            ArrayProfile(
              UnsupportedNestedArray(_, _, _)
              | UnsupportedNestedArrayColumn(_, _, _),
            ),
          ),
        ),
      ),
    ) => Some(("ClientProgramRejected", "operation_failed"))
    Request(
      QueryLowering(
        Publication(
          Frontend(
            QueryLowering(
              UnresolvedRelation(_)
              | FileListing(
                MissingProfile
                | InvalidSelector
                | UnsupportedSelector,
              ),
            ),
          ),
        ),
      ),
    ) => Some(native_local_query_input_problem(environment))
    Request(
      QueryLowering(
        Publication(
          Frontend(
            QueryLowering(
              BindingPreparationSource(
                SourceProgram(Program(Pipeline(_, { kind, .. }))),
                _,
              ),
            ),
          ),
        ),
      ),
    ) if environment.source is None &&
      @checked.pipeline_diagnostic_category(kind) is InvalidInput =>
      Some((@host.client_authored_query_input_problem, "invalid_input"))
    Request(
      QueryLowering(
        Publication(
          Frontend(
            QueryLowering(
              InvalidQuery
              | UnknownRelation
              | UnknownColumn
              | ExpressionTyping({ kind: UnknownField(_), .. }),
            ),
          ),
        ),
      ),
    ) if environment.source is None =>
      Some((@host.client_authored_query_input_problem, "invalid_input"))
    Request(CheckOutcome(Rejected(diagnostic))) if @local_input.client_is_authored_timestamp_pattern_failure(
        diagnostic,
      ) =>
      Some(
        (
          @host.client_authored_query_refusal_code(
            "ClientProgramTimestampPatternInvalid",
          ),
          "invalid_input",
        ),
      )
    // The original declaration owns this missing value. No installed
    // Source, column visibility or Host policy is evidence of a parameter.
    Request(CheckOutcome(NeedsInputs(requests))) if @checked.input_request_at(
        requests, 0,
      )
      is Some({ kind: ParameterValue(_), .. }) =>
      Some(("ClientProgramNeedsInputs", "requirements"))
    Request(CheckOutcome(Rejected(diagnostic))) if environment.source.bind(source => {
        source.resident()
      })
      is Some(_) &&
      @checked.diagnostic_category(diagnostic) is InvalidInput &&
      @checked.diagnostic_cause(diagnostic)
      is Source(SourceView(Binding(Binding(BindingInput(Supplied, _))))) =>
      Some(("ClientParametersInvalid", "invalid_input"))
    Request(CheckOutcome(Rejected(diagnostic))) if @checked.diagnostic_undeclared_parameter(
        diagnostic,
      )
      is Some(_) =>
      Some((@host.client_authored_query_parameter_problem, "invalid_input"))
    Request(CheckOutcome(Rejected(diagnostic))) if environment.source is None &&
      @checked.diagnostic_supplied_parameter_undeclared(diagnostic) =>
      Some(
        (
          @host.client_authored_query_refusal_code(
            "ClientSuppliedParameterUndeclared",
          ),
          "invalid_input",
        ),
      )
    Request(CheckOutcome(Rejected(diagnostic))) =>
      match @checked.diagnostic_cause(diagnostic) {
        Source(
          SourceView(
            Program(
              Program(Pipeline(_, { kind: Operation(PresenceRequired(_)), .. })),
            ),
          ),
        ) if environment.source is None =>
          Some((@host.client_authored_field_presence_problem, "invalid_input"))
        // A task outside the admitted Check Environment is a terminal Check
        // refusal. Retain the generic public decision before any Run exists.
        Source(
          SourceView(
            Program(
              Program(
                Pipeline(_, { kind: Infer(Task(UnknownSelector(_))), .. }),
              ),
            ),
          ),
        ) => Some(("ClientProgramRejected", "operation_failed"))
        _ if @checked.diagnostic_category(diagnostic) is InvalidInput =>
          if environment.source is None || checked_input_visible() {
            Some((@host.client_authored_query_input_problem, "invalid_input"))
          } else {
            Some(native_local_query_input_problem(environment))
          }
        _ => None
      }
    Request(QueryLowering(Request(SourceInput(Source(Frontend(issue)))))) if environment.source.bind(source => {
          source.resident()
        },
      )
      is Some(_) &&
      @local_input.client_query_frontend_submission_problem(issue) ==
      Some(("ClientProgramInvalidInput", "invalid_input")) =>
      // The caller must still prove current alias visibility and project the
      // retained original diagnostic before making this category public.
      Some(("ClientProgramInvalidInput", "invalid_input"))
    Request(
      QuerySyntax(Frontend(issue))
      | QueryLowering(Publication(Frontend(issue))),
    ) =>
      match @local_input.client_query_frontend_submission_problem(issue) {
        Some(("ClientProgramInvalidInput", "invalid_input")) if issue
          is QueryLowering(ExpressionTyping({ kind: UnknownParameter(_), .. })) =>
          Some((@host.client_authored_query_parameter_problem, "invalid_input"))
        Some(("ClientProgramInvalidInput", "invalid_input")) if environment.source
          is None ||
          issue
          is (QuerySyntax(_)
          | WrongQueryForm
          | QueryLowering(InvalidAnalyticFrame)) =>
          Some((@host.client_authored_query_input_problem, "invalid_input"))
        Some((code, classification)) if environment.source is None =>
          Some((@host.client_authored_query_refusal_code(code), classification))
        original => original
      }
    _ => None
  }
}

///|
pub(all) struct NativeLocalPreparationProblemEvidence {
  checked_input_visible : (Bool) -> Bool
  structural_report : (@local.ClientRequestStructuralRefusal) -> Json?
  authored_report : (@local.ClientRequestTerminalIssue, String, Bool) -> Json?
  original_file_input_visible : (@local.ClientRequestTerminalIssue, String) -> Bool
  current_order_visible : () -> Bool
  current_source_aliases_visible : () -> Bool
}

///|
/// Select the saved problem and the first reply from the rejected original.
/// Reports used to prove Source visibility never become public diagnostics.
/// The returned projection must run after the caller restores the same Read.
pub fn NativeClientSubmittedPreparationIssue::confirmed_problem(
  self : Self,
  environment : NativeLocalAdoptedRequestEnvironment,
  evidence : NativeLocalPreparationProblemEvidence,
) -> (() -> ((String, String), Json?))? {
  if self is Request(CheckOutcome(Rejected(_))) &&
    (evidence.checked_input_visible)(true) {
    return Some(() => {
      let problem = if (evidence.current_order_visible)() {
        (
          @host.client_authored_query_refusal_code(
            "ClientProgramOrderUnresolved",
          ),
          "operation_failed",
        )
      } else {
        ("ClientProgramRejected", "operation_failed")
      }
      (problem, None)
    })
  }
  guard self.problem_from_checked_input(environment, checked_input_visible=() => {
      (evidence.checked_input_visible)(false)
    })
    is Some((code, _) as problem) else {
    return None
  }
  if self is StructuralRefusal(structure) &&
    code == @host.client_authored_program_structure_problem {
    let report = (evidence.structural_report)(structure)
    return Some(() => (problem, report))
  }
  guard self is Request(terminal) &&
    code != @host.client_authored_program_structure_problem &&
    !(@host.client_submission_problem_evidence(code) is NoneRequired) else {
    return Some(() => (problem, None))
  }
  if environment.source is None {
    let report = (evidence.authored_report)(terminal, code, true)
    return Some(() => (problem, report))
  }
  if code == "ClientProgramInvalidInput" &&
    (evidence.original_file_input_visible)(terminal, code) {
    return Some(() => {
      ((@host.client_authored_query_input_problem, "invalid_input"), None)
    })
  }
  if environment.source.bind(source => source.resident()) is Some(_) &&
    @host.client_submission_problem_after_source_visibility(problem)
    is Some(disclosed) &&
    (evidence.authored_report)(terminal, code, false) is Some(_) {
    return Some(() => {
      (
        if (evidence.current_source_aliases_visible)() {
          disclosed
        } else {
          problem
        },
        None,
      )
    })
  }
  Some(() => (problem, None))
}

///|
/// Record the original intent and its ingress attempt when preparation
/// confirmed a refusal before a Plan exists.
pub fn NativeLocalJournalCapture::record_rejected_local_submission_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  scope : String,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  attempt : String,
  problem : (String, String),
  now : Double,
  name~ : String? = None,
  restart~ : (NativeClientSubmissionReference, String)? = None,
) -> Result[(NativeClientSubmittedIntentRecord, Bool), NativeLocalAdoptionIssue] {
  guard policy.sdk_publication_store() is Some(installation) else {
    return Err(InvalidInput)
  }
  let (principal, connection) = policy.subjects()
  let record = match name {
    Some(name) =>
      self
      .resolve_local_submission_name_in_original_read(
        policy,
        name,
        intent,
        Some(reference),
        scope,
        now,
      )
      .bind(selected => {
        match selected {
          NamedSubmission(_, original) => Ok(original)
          _ => Err(Journal(CustodyLost))
        }
      })
    None =>
      self.record_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        intent,
        now,
        https_write=policy.https_write,
        restart~,
        initial_problem=Some({
          namespace_id: installation.namespace_id,
          attempt_id: attempt,
          problem,
        }),
      )
  }
  record.bind(original => {
    match native_local_submission_record_phase(original) {
      AwaitingAdmission =>
        self
        .record_local_preparation_refusal_in_original_read(
          policy,
          original,
          problem,
          () => now,
          unclaimed=None,
        )
        .map(record => (record, true))
      _ => Ok((original, original.recorded_initial_refusal()))
    }
  })
}

///|
/// Authorization for the exact signed preparation revision that still owns
/// the attempt. A claimed attempt uses its own fence, not claim availability.
priv struct NativePreparationRefusalApproval {
  original : NativeLocalPreparationSigningOriginal
  record : @host.ClientPreparationCheckpoint
  current : (Int64) -> Bool
}

///|
/// Persist a confirmed diagnostic on the original Submission. A returned
/// Write error, including an unknown acknowledgement, remains an error.
pub fn NativeLocalJournalCapture::record_local_preparation_refusal_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  expected : NativeClientSubmittedIntentRecord,
  problem : (String, String),
  clock : () -> Double,
  unclaimed~ : (NativeLocalApprovedPreparation, @publication_store.Store)?,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  let approval : NativePreparationRefusalApproval? = match
    (
      native_local_submission_record_phase(expected),
      policy.preparation_claim,
      unclaimed,
    ) {
    (AwaitingAdmission, None, None) => None
    (HeldPreparation, Some(claim), None) =>
      Some({
        original: claim.original,
        record: claim.lease.record,
        current: now => claim.lease.current(now),
      })
    (HeldPreparation, None, Some((approved, store))) => {
      guard approved.submitted.reference.original.wire ==
        expected.reference.original.wire &&
        approved.submitted.revision == expected.revision else {
        return Err(Journal(CustodyLost))
      }
      let original = match
        self.preparation_signing_original(policy, approved.selection, store) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      Some({
        original,
        record: original.record,
        current: now => preparation_resume_available(original.record, now),
      })
    }
    _ => return Err(Journal(CustodyLost))
  }
  if approval is Some(approved) {
    let original = approved.original
    guard expected.preparation_checkpoint == Some(original.record) &&
      expected.reference.original.wire ==
      original.selection.reference.original.wire &&
      @host.client_submitted_intent_wire(expected.intent) ==
      @host.client_submitted_intent_wire(original.context.intent) &&
      !original.cancelled &&
      (approved.current)(clock().to_int64()) else {
      return Err(Journal(Checkpoint(StaleRevision)))
    }
    match original.verified_answer(policy, true) {
      Ok(verified) if verified.decision == @checkpoint.Approved => ()
      Ok(_) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
  }
  self.record_confirmed_preparation_refusal(
    policy, expected, approval, problem, clock,
  )
}

///|
fn NativeLocalJournalCapture::record_confirmed_preparation_refusal(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  expected : NativeClientSubmittedIntentRecord,
  approval : NativePreparationRefusalApproval?,
  problem : (String, String),
  clock : () -> Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    guard physical_equal(host, policy.host) else { return Err(CustodyLost) }
    let (principal, connection) = policy.subjects()
    let reference = expected.reference
    let scope = reference.epoch.authority_scope_cid
    let allowed = () => {
      self.original_submit_allowed(
        host,
        material,
        principal,
        connection,
        scope,
        https_write=policy.https_write,
      )
    }
    match allowed() {
      Ok(true) => ()
      Ok(false) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
    // Reuse the current epoch clock of the original Submission operation.
    match
      host.epoch.verify_epoch_with_operations(
        reference.epoch,
        scope,
        true,
        clock(),
        operations~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Epoch(issue))
    }
    host.journal
    .record_local_preparation_refusal_with_operations(
      host.epoch,
      expected,
      problem,
      () => {
        guard allowed() is Ok(true) else { return false }
        match approval {
          Some(original) =>
            original.original.current(policy, true) &&
            (original.current)(clock().to_int64())
          None => true
        }
      },
      operations,
      approval~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
fn NativeClientRunJournal::record_local_preparation_refusal_with_operations(
  self : Self,
  epoch : NativeClientEpochAuthority,
  expected : NativeClientSubmittedIntentRecord,
  problem : (String, String),
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  approval~ : NativePreparationRefusalApproval?,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let reference = expected.reference
  self.transaction_with_reads(
    () => {
      match
        self.verify_submission_locked(
          epoch,
          reference,
          reference.epoch.authority_scope_cid,
          current(),
          reads~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      match
        client_journal_issuance_anchor(
          self.database,
          "client_submitted_intent_custody",
          self.max_records,
          reads~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let original = match
        self.read_saved_submission_snapshot(reference, reads, Ref(None)) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let row = @host.client_saved_submission_row(original)
      if row.revision != expected.revision {
        return Err(CustodyLost)
      }
      if approval is Some(approved) {
        let selected = approved.original.selection
        match
          self.read_preparation_original_locked(
            selected.namespace_id,
            reference.epoch.authority_scope_cid,
            selected.checkpoint_id,
            reads,
          ) {
          Ok(Some(current)) if !current.cancelled &&
            selected.matches(current) &&
            current.record == approved.record => ()
          Err(issue) => return Err(issue)
          _ => return Err(Checkpoint(StaleRevision))
        }
      }
      match
        self.submitted_request_cancellation(reference, expected.intent, reads) {
        Ok(false) => ()
        Ok(true) => return Err(RequestCancelled)
        Err(issue) => return Err(issue)
      }
      let body = match
        @host.client_saved_submission_preparation_failure_body(
          original,
          expected.intent,
          problem,
          approved_checkpoint=approval.map(approved => {
            approved.original.selection.checkpoint_cid
          }),
          before_construction=submitted_encode_construction(
            self.database,
            operations,
          ),
        ) {
        Ok(value) => value
        Err(_) => return Err(CustodyLost)
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      self.invalidate_operation_submission()
      match
        compare_exchange_client_journal_value(
          self.database,
          "client_submitted_intents",
          row.key,
          row.revision,
          body,
          operations,
        ) {
        Ok(revision) if current() =>
          Ok({
            ..expected,
            revision,
            preparation_checkpoint_cid: None,
            preparation_checkpoint: None,
            preparation_problem: Some(problem),
          })
        Ok(_) => Err(AuthorizationDenied)
        Err(issue) => Err(Physical(issue))
      }
    },
    reads~,
  )
}

///|
pub fn prepare_native_local_values_submission_identity(
  prepared : @host.PreparedClientProgram,
  scope : String,
  reference : NativeClientSubmissionReference,
) -> Result[@host.ClientRequestIdentity, @host.ClientRequestIdentityIssue] {
  @host.prepare_source_free_client_request_identity(
    prepared,
    scope,
    native_client_submission_request_id(reference),
  )
}
