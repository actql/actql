///|
pub(all) enum NativeLocalSubmissionRecordIssue {
  JournalCapacity(@host.ClientJournalEncodingIssue)
  Authority
  Journal(NativeLocalAdoptionIssue)
}

///|
pub(all) enum NativeLocalSubmissionRecordPhase {
  PreparationRefused(String, String)
  AlreadyAdmitted(NativeClientSubmittedRunAdmission)
  AwaitingAdmission
}

///|
/// A retained preparation problem takes precedence over admission reporting.
pub fn native_local_submission_record_phase(
  original : NativeClientSubmittedIntentRecord,
) -> NativeLocalSubmissionRecordPhase {
  if native_client_submitted_preparation_problem(original)
    is Some((code, classification)) {
    return PreparationRefused(code, classification)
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
) -> Result[
  NativeLocalPreparedSubmissionOutcome,
  NativeLocalPreparedSubmissionIssue[Failure],
] {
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
    PreparationRefused(_, _) =>
      Ok(RefusedPreparation(original, original.recorded_initial_refusal()))
    AlreadyAdmitted(existing) =>
      Ok(ExistingRun(existing, original.reference, None))
    AwaitingAdmission => {
      if preparation_refusal
        is Some(InitialInput(policy, problem) | PreparedInput(policy, problem)) {
        return self
          .record_local_preparation_refusal_in_original_read(
            policy, original, problem, clock,
          )
          .map(refused => RefusedPreparation(refused, true))
          .map_err(issue => Refusal(issue))
      }
      Ok(PrepareRun(original))
    }
  }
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
/// Preserve a confirmed authored refusal on the original Submission.
/// No Source or Run has been acquired at this point.
pub fn NativeClientSubmittedPreparationIssue::confirmed_problem(
  self : NativeClientSubmittedPreparationIssue,
  environment : NativeLocalAdoptedRequestEnvironment,
) -> (String, String)? {
  match self {
    Request(Preparation(ProgramJson(Syntax(issue))))
    | StructuralRefusal({ issue: Preparation(ProgramJson(Syntax(issue))), .. }) if @checked.diagnostic_category(
        @checked.program_input_diagnostic(issue),
      )
      is InvalidInput =>
      Some((@host.client_authored_program_structure_problem, "invalid_input"))
    Request(Preparation(ProgramCheck(EffectCompilation(Static(issue))))) if @stage_results.effect_static_mapping_input_invalid(
        issue,
      ) => Some(("ClientProgramRejected", "operation_failed"))
    Request(
      Preparation(ParameterDeclarations(ParameterIssue(EmptyDeclarations, ..))),
    ) => Some(("ClientParametersInvalid", "invalid_input"))
    Request(Preparation(ProgramCheck(Compilation(ValuesProfileUnsupported)))) =>
      Some(("ClientProgramUnsupported", "implementation_limit"))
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
              | ExpressionTyping({ kind: UnknownField(_), .. })
              | BindingPreparationSource(
                SourceProgram(
                  Program(
                    Pipeline(
                      _,
                      {
                        kind: GraphMatch(
                          Structure(InvalidBody | InvalidCount)
                          | UnknownField(_),
                        )
                        | Graph(InvalidWeight),
                        ..
                      },
                    ),
                  ),
                ),
                _,
              ),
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
    // A declared parameter is caller input even when a resident Source
    // appears in the Program. Host-owned requirements remain unresolved.
    Request(CheckOutcome(NeedsInputs(requests))) if (
        environment.source is None ||
        environment.source.bind(source => source.resident()) is Some(_)
      ) &&
      @checked.input_request_at(requests, 0)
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
        // These SQL regex checks use only literals or bound parameters.
        Source(
          Checks(
            Patterns(
              Regex(
                SqlReplacement(_, InvalidReplacement(_) | InvalidUnicode(_))
                | SqlReplacementCapture(_)
                | MultipleCaptures(_),
              ),
            ),
          ),
        ) => Some((@host.client_authored_query_input_problem, "invalid_input"))
        Closure(Operations(Scalars(InvalidValue(_, _)))) =>
          Some((@host.client_authored_query_input_problem, "invalid_input"))
        Source(
          SourceView(
            Program(Program(Pipeline(_, { kind: Operation(InvalidFrame), .. }))),
          ),
        ) => Some((@host.client_authored_query_input_problem, "invalid_input"))
        Source(
          SourceView(Program(Program(Pipeline(_, { kind: Vector(_), .. })))),
        ) if @checked.diagnostic_category(diagnostic) is InvalidInput =>
          Some(native_local_query_input_problem(environment))
        Source(
          SourceView(
            Program(
              Program(
                Pipeline(
                  _,
                  {
                    kind: Operation(
                      InvalidAggregateArgument("string pivot column"),
                    ),
                    ..
                  },
                ),
              ),
            ),
          ),
        ) => Some(native_local_query_input_problem(environment))
        Source(
          SourceView(
            Program(
              Program(
                Pipeline(
                  _,
                  { kind: Operation(Expression(TypeMismatch(_))), .. },
                ),
              ),
            ),
          ),
        ) =>
          match environment.source {
            None =>
              Some((@host.client_authored_query_input_problem, "invalid_input"))
            Some(source) if source.declared_file() is Some(_) ||
              source.resident() is Some(_) =>
              Some(("ClientProgramInvalidInput", "invalid_input"))
            _ => None
          }
        Source(
          SourceView(
            Program(
              Program(Pipeline(_, { kind: Operation(PresenceRequired(_)), .. })),
            ),
          ),
        ) => {
          let code = if environment.source is None {
            @host.client_authored_field_presence_problem
          } else {
            "ClientProgramInvalidInput"
          }
          Some((code, "invalid_input"))
        }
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
        _ if environment.source is None &&
          @checked.diagnostic_category(diagnostic) is InvalidInput =>
          Some((@host.client_authored_query_input_problem, "invalid_input"))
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
        )
        .map(record => (record, true))
      _ => Ok((original, original.recorded_initial_refusal()))
    }
  })
}

///|
/// Persist a confirmed preparation refusal for the same recorded intent.
/// Recheck the exact preparing revision after the caller has returned its
/// preparation loan. A lost Write acknowledgement stays unresolved.
pub fn NativeLocalJournalCapture::record_local_preparation_refusal_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  expected : NativeClientSubmittedIntentRecord,
  problem : (String, String),
  clock : () -> Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  guard native_local_submission_record_phase(expected) is AwaitingAdmission else {
    return Err(Journal(CustodyLost))
  }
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
      () => allowed() is Ok(true),
      operations,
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
          Ok({ ..expected, revision, preparation_problem: Some(problem), })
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
