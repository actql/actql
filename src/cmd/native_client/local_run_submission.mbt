///|
fn local_issue_submission_epoch(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  scope : String,
) -> @local_host.NativeClientSubmissionEpoch raise ClientStop {
  match
    capture.issue_epoch_in_original_read(
      settings.principal,
      settings.connection,
      scope,
      @env.now().to_double(),
    ) {
    Ok(value) => value
    Err(issue) if issue.requires_transaction_reconciliation() =>
      stop("LocalSubmissionEpochUnknown")
    Err(@local_host.Epoch(Fenced)) => stop("LocalSubmissionEpochFenced")
    Err(@local_host.Epoch(AuthorizationDenied)) =>
      stop("LocalSubmissionAuthorizationDenied")
    Err(_) => stop("LocalSubmissionEpochUnavailable")
  }
}

///|
// Issue only a Submission reference under the already acquired original Read.
// No business preparation, Run, execution supply or initialization is selected.
// The existing Epoch Owner retains its clock, current Account and lost-COMMIT
// semantics; a failure never retries issuance or falls through to raw loading.
fn local_new_submission_reference(
  settings : LocalHostSettings,
  capture : @local_host.NativeLocalJournalCapture,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let scope = local_host_result(
    capture.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    ),
  )
  let epoch = local_issue_submission_epoch(capture, settings, scope)
  let reference = @local_host.prepare_native_client_submission_reference(
    epoch,
    required(child, "request-id"),
  ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
  // Issuance may advance the durable clock. Preserve the original current
  // boundary before disclosing this reference; it is never an execution grant.
  guard capture.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    )
    is Ok(current) &&
    current == scope &&
    capture.authorize_in_original_read({
      principal: settings.principal,
      connection: settings.connection,
      resource: "run",
      operation: "submit",
    })
    is Ok(Allow(_)) else {
    stop("LocalSubmissionAuthorizationDenied")
  }
  @local_host.native_client_submission_reference_wire(reference)
}

///|
// Invocation correlation only, not a Run, authorization or retry decision.
// An explicit original remains the caller's recovery selection. The public
// fresh spelling allocates once and never enters that branch again on error.
priv struct LocalRunSubmission {
  reference : @local_host.NativeClientSubmissionReference
  attempt : String
  fresh : Bool
}

///|
// Encoding only. The selected caller obtains these bytes from its actual
// captured Library, rather than importing another Library into the Read.
fn local_run_nonce_text(bytes : Bytes) -> String {
  let out = StringBuilder()
  out.write_string("cli-")
  for byte in bytes {
    let hex = byte.to_hex()
    if hex.length() == 1 {
      out.write_char('0')
    }
    out.write_string(hex)
  }
  out.to_string()
}

///|
// Explicit input was admitted before business preparation. Only a truly
// fresh invocation may issue an epoch and sample correlation values here.
fn LocalCommandBusinessPreparation::select_run_submission(
  self : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  child : @argparse.Matches,
) -> LocalRunSubmission raise ClientStop {
  native_timing_begin(22)
  defer native_timing_end(22)
  if self.submission is Some(selected) {
    if selected.fresh ||
      optional(child, "operation-attempt-id") != Some(selected.attempt) ||
      !local_submission_nonce_matches(
        selected.reference,
        optional(child, "request-id"),
      ) {
      stop("LocalSubmissionIdentityMismatch")
    }
    return selected
  }
  if optional(child, "submission-ref-file") is Some(_) ||
    optional(child, "operation-attempt-id") is Some(_) ||
    optional(child, "request-id") is Some(_) {
    stop("OriginalSubmissionReferenceRequired")
  }
  let current = () => self.current(self.host, settings, self.environment)
  if !current() {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let epoch = local_issue_submission_epoch(self.capture, settings, self.scope)
  let nonce = () => {
    local_run_nonce_text(
      local_host_result(
        self.capture.submission_nonce_in_original_read(
          settings.principal,
          settings.connection,
          self.scope,
        ),
      ),
    )
  }
  let reference = @local_host.prepare_native_client_submission_reference(
    epoch,
    nonce(),
  ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
  let attempt = nonce()
  if !current() {
    stop("LocalSubmissionAuthorizationDenied")
  }
  { reference, attempt, fresh: true, }
}

///|
// Preserve the original typed failure, including Unknown/cleanup pending.
// Public correlation lets a later authorized lookup reconcile this operation;
// it never declares a failure absent or grants permission to repeat a send.
fn local_run_submission_failure(
  selection : LocalRunSubmission,
  original : String,
  publication~ : @local_publication.NativeCapturedRunPublicationPreparationIssue? = None,
  primary~ : LocalCommandPreparationIssue? = None,
) -> String {
  if !selection.fresh {
    return original
  }
  let correlated = local_effect_proposal_failure_message(original, primary) +
    " originalSubmissionRequestId=" +
    @local_host.native_client_submission_request_id(selection.reference) +
    " originalOperationAttemptId=" +
    selection.attempt
  // The first wire pass refused before opening its payload, and preparation
  // already reclaimed any preceding payloads. PrepareCleanup still needs
  // reconciliation, as do failures without this original evidence.
  if publication is Some(Prepare(Output(_, ResultByteLimit(_)))) {
    return correlated
  }
  correlated + " (reconcile with lookup-request; do not resend this operation)"
}

///|
// Caller flow only. These cases grant no acceptance, new identity or attempt.
priv enum LocalRunSubmissionPreflight {
  FreshSubmissionInput
  ExplicitSubmissionInput(
    LocalRunSubmission,
    @run_host.ClientSubmittedIntent,
    String,
  )
  RetainedPreparation(String)
  RetainedSubmissionRun(
    @local_host.NativeClientSavedRunStateSelection,
    LocalInitialModelReplay?,
  )
}

///|
fn local_named_submission_policy(
  capture : @local_host.NativeLocalJournalCapture,
  namespace_id : String?,
) -> @local_host.NativeLocalRunPolicyBinding raise ClientStop {
  let policy = match
    capture.bind_adopted_sdk_run_policy_for_submission_in_original_read(
      local_source_answer=None,
    ) {
    Ok(policy) => policy
    Err(issue) => {
      local_report_submission_failure(issue)
      match issue {
        CustodyLost => stop("LocalNamedSubmissionPolicyUnavailable")
        _ => stop(local_named_submission_issue(issue))
      }
    }
  }
  guard policy.sdk_publication_store() is Some(store) &&
    Some(store.namespace_id) == namespace_id else {
    stop("LocalNamedSubmissionPolicyUnavailable")
  }
  policy
}

///|
fn local_named_submission_issue(
  issue : @local_host.NativeLocalAdoptionIssue,
) -> String {
  match issue {
    Journal(ChangedIntent) => "LocalSubmissionIntentConflict"
    Journal(AuthorizationDenied) => "LocalSubmissionAuthorizationDenied"
    Journal(SubmissionReferenceUsed) => "LocalSubmissionReferenceUsed"
    Journal(CapacityExceeded) => "LocalSubmittedIntentCapacityExceeded"
    Journal(NamedSubmission(InvalidName)) => "InvalidLocalSubmissionName"
    Journal(NamedSubmission(CapacityExceeded)) =>
      "LocalSubmittedIntentCapacityExceeded"
    Journal(NamedSubmission(OriginalUnavailable)) =>
      "LocalSubmissionAcceptanceUnknown"
    issue if issue.requires_transaction_reconciliation() =>
      "LocalSubmissionAcceptanceUnknown"
    _ => local_host_issue(issue)
  }
}

///|
fn observe_local_submission_candidate(
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
  connection : String,
  scope : String,
  intent : @run_host.ClientSubmittedIntent,
  reference : @local_host.NativeClientSubmissionReference?,
  namespace_id : String?,
  name : (@local_host.NativeLocalRunPolicyBinding, String)?,
) -> @local_host.NativeClientSubmittedIntentRecord? raise ClientStop {
  match name {
    Some((policy, name)) =>
      match
        capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          intent,
          None,
          scope,
          @env.now().to_double(),
        ) {
        Ok(UnresolvedName) => None
        Ok(UnresolvedNamedSubmissionHistory) =>
          stop("LocalSubmissionAcceptanceUnknown")
        Ok(NamedSubmission(_, record)) => Some(record)
        Err(issue) => {
          local_report_submission_failure(issue)
          stop(local_named_submission_issue(issue))
        }
      }
    None => {
      guard reference is Some(reference) else { return None }
      match
        local_host_result(
          capture.lookup_submitted_intent_in_original_read(
            principal,
            connection,
            scope,
            reference,
            @env.now().to_double(),
            namespace_id~,
          ),
        ) {
        UnresolvedSubmissionHistory => None
        Submitted(record) => Some(record)
      }
    }
  }
}

///|
fn local_read_preparation_refusal(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  scope : String,
  record : @local_host.NativeClientSubmittedIntentRecord,
) -> @local_host.NativeLocalSavedPreparationRefusal raise ClientStop {
  guard capture.read_saved_preparation_refusal_in_original_read(
      record,
      scope,
      settings.principal,
      settings.connection,
      None,
    )
    is Ok(refusal) else {
    stop("LocalSubmissionAuthorizationDenied")
  }
  refusal
}

///|
fn[T] local_stop_saved_preparation_refusal(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  scope : String,
  record : @local_host.NativeClientSubmittedIntentRecord,
) -> T raise ClientStop {
  let refusal = local_read_preparation_refusal(capture, settings, scope, record)
  local_stop_recorded_preparation_refusal(refusal.problem.0, refusal.problem.1)
}

///|
// Read the supplied original once before business preparation. An admitted
// Run returns its saved state without checking/compiling the current Program.
// A preparing intent retains its exact original input for the existing first
// completion/CAS path; unresolved history never proves nonacceptance.
fn LocalCommandPreparationOriginal::local_explicit_submission_preflight(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  crypto : @local_crypto.Library,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> LocalRunSubmissionPreflight raise ClientStop {
  let settings = configuration.settings
  let (file, attempt) = match
    (
      optional(child, "submission-ref-file"),
      optional(child, "operation-attempt-id"),
    ) {
    (None, None) => return FreshSubmissionInput
    (Some(file), Some(attempt)) => (file, attempt)
    _ => stop("OriginalSubmissionReferenceRequired")
  }
  let scope = local_host_result(
    capture.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    ),
  )
  if !local_run_operation_allowed(
      host,
      settings,
      crypto,
      scope,
      "submit",
      capture=Some(capture),
    ) {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let reference = @local_host.admit_native_client_submission_reference(
    text_file(input_root, file, 4096L),
  ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
  if !local_submission_nonce_matches(reference, optional(child, "request-id")) {
    stop("LocalSubmissionIdentityMismatch")
  }
  if attempt.is_empty() || attempt.length() > 128 {
    stop("InvalidOperationAttemptReference")
  }
  let selection : LocalRunSubmission = { reference, attempt, fresh: false, }
  let intent = self.construct_replayed_business_intent(
    input_root, operation, child,
  )
  self.select_explicit_submission(
    host,
    capture,
    configuration,
    crypto,
    selection,
    intent,
    scope,
    optional(child, "request-name"),
  )
}

///|
// Select the original without reopening the caller's reference or Program.
// After obtaining the Store writer this same election sees any intervening
// committed intent, and the original scope must still allow submission.
fn LocalCommandPreparationOriginal::select_explicit_submission(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  crypto : @local_crypto.Library,
  selection : LocalRunSubmission,
  intent : @run_host.ClientSubmittedIntent,
  scope : String,
  name : String?,
) -> LocalRunSubmissionPreflight raise ClientStop {
  let settings = configuration.settings
  let namespace_id = configuration.submission_namespace(capture)
  let observed = observe_local_submission_candidate(
    capture,
    settings.principal,
    settings.connection,
    scope,
    intent,
    Some(selection.reference),
    namespace_id,
    name.map(name => {
      (local_named_submission_policy(capture, namespace_id), name)
    }),
  )
  match observed {
    None => ExplicitSubmissionInput(selection, intent, scope)
    Some(record) => {
      let original_intent = @local_host.native_client_submitted_intent(record)
      if name is None &&
        @run_host.client_submitted_intent_wire(original_intent) !=
        @run_host.client_submitted_intent_wire(intent) {
        stop("LocalSubmissionIntentConflict")
      }
      let retained = @local_host.native_client_submitted_intent_reference(
        record,
      )
      let same_candidate = name is None ||
        @local_host.native_client_submission_reference_wire(retained) ==
        @local_host.native_client_submission_reference_wire(selection.reference)
      if same_candidate &&
        local_host_result(
          capture.resume_retained_submission_in_original_read(
            record,
            scope,
            settings.principal,
            settings.connection,
          ),
        ) {
        return ExplicitSubmissionInput(selection, original_intent, scope)
      }
      match @local_host.native_local_submission_record_phase(record) {
        PreparationRefused =>
          local_stop_saved_preparation_refusal(capture, settings, scope, record)
        AwaitingAdmission if name is Some(_) =>
          stop("LocalSubmissionAcceptanceUnknown")
        AwaitingAdmission =>
          ExplicitSubmissionInput(selection, original_intent, scope)
        HeldPreparation | AlreadyAdmitted(_) =>
          self.observe_retained_submission_record(
            host, capture, settings, crypto, record,
          )
      }
    }
  }
}

///|
fn LocalCommandPreparationOriginal::observe_retained_submission_record(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  record : @local_host.NativeClientSubmittedIntentRecord,
) -> LocalRunSubmissionPreflight raise ClientStop {
  match @local_host.native_local_submission_record_phase(record) {
    HeldPreparation =>
      RetainedPreparation(self.local_held_request_reply(host, record))
    AlreadyAdmitted(admission) => {
      let retained = @local_host.native_client_submitted_intent_reference(
        record,
      )
      let model_recovery = local_host_result(
        capture.has_initial_model_recovery_in_original_read(admission, retained),
      )
      RetainedSubmissionRun(
        local_public_run_state_selection(
          host,
          settings,
          crypto,
          retained,
          capture=Some(capture),
        ),
        if model_recovery {
          Some({
            admission,
            intent: @local_host.native_client_submitted_intent(record),
          })
        } else {
          None
        },
      )
    }
    _ => stop("LocalSubmissionAcceptanceUnknown")
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_initial_business_submission(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  crypto : @local_crypto.Library,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
  preflight : LocalRunSubmissionPreflight,
) -> (LocalRunSubmissionPreflight, LocalCommandBusinessPreparation?) raise ClientStop {
  let original = match preflight {
    RetainedPreparation(_) | RetainedSubmissionRun(_, _) =>
      return (preflight, None)
    ExplicitSubmissionInput(selection, intent, _) => Some((selection, intent))
    FreshSubmissionInput => None
  }
  match
    self.prepare_business_submission(
      host,
      capture,
      configuration,
      runtime,
      input_root,
      operation,
      child,
      original_input=original,
    ) {
    Ok(prepared) => (preflight, Some(prepared))
    Err(record) =>
      (
        self.observe_retained_submission_record(
          host,
          capture,
          configuration.settings,
          crypto,
          record,
        ),
        None,
      )
  }
}
