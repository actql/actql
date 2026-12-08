///|
// Resolve only the immutable original admission and retained Run. Both public
// submission lookup and operation lookup use this binding; neither prepares,
// claims physical execution or derives a Run from current installation settings.
fn local_resolve_admitted_run(
  journal : @local_host.NativeClientRunJournal,
  admission : @local_host.NativeClientSubmittedRunAdmission,
  scope : String,
  current : () -> Bool,
) -> (@run_host.ClientRequestIdentity, @local_host.NativeClientRunRecord) raise ClientStop {
  if !current() {
    stop("LocalOriginalRunAuthorizationDenied")
  }
  let request = @local_host.native_client_submitted_run_request(admission)
  if @run_host.client_request_authority_scope_cid(request) != scope {
    stop("LocalOriginalRunScopeMismatch")
  }
  let run = match journal.lookup(request, current()) {
    Ok(Retained(run)) => run
    _ => stop("LocalOriginalRunUnavailable")
  }
  if @publication.publication_contract_identity(
      @local_host.native_client_run_definition(run),
    ) !=
    @local_host.native_client_submitted_run_definition_cid(admission) {
    stop("LocalOriginalRunUnavailable")
  }
  if !current() {
    stop("LocalOriginalRunAuthorizationDenied")
  }
  (request, run)
}

///|
priv struct LocalOriginalRunSelection {
  request : @run_host.ClientRequestIdentity
  submission : @local_host.NativeClientSubmissionReference
  reference : Json
  namespace_id : String
  run_definition_cid : String
}

///|
// Resolve an authenticated original Submission and exact public Run reference.
// The operation's current authority callback supplies its own permission.
fn local_original_run_selection(
  host : @local_host.NativeLocalHostConnection,
  input_root : String,
  child : @argparse.Matches,
  scope : String,
  current : () -> Bool,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
  selected_settings~ : LocalHostSettings? = None,
) -> LocalOriginalRunSelection raise ClientStop {
  if !current() {
    stop("LocalOriginalRunAuthorizationDenied")
  }
  let submission = @local_host.admit_native_client_submission_reference(
    text_file(input_root, required(child, "submission-ref-file"), 4096L),
  ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
  let (request, run) = match capture {
    Some(original) => {
      let selected_settings = selected_settings.unwrap_or_else(() => {
        stop("LocalOriginalRunUnavailable")
      })
      let (admission, run) = local_host_result(
        original.lookup_submitted_run_for_cancellation_in_original_read(
          selected_settings.principal,
          selected_settings.connection,
          scope,
          submission,
          @env.now().to_double(),
        ),
      )
      (@local_host.native_client_submitted_run_request(admission), run)
    }
    None => {
      let journal = local_host_result(host.run_journal())
      let epoch = local_host_result(host.epoch_authority())
      let admission = match
        journal.lookup_submitted_intent(
          epoch,
          submission,
          scope,
          current(),
          @env.now().to_double(),
        ) {
        Ok(Submitted(original)) =>
          @local_host.native_client_submitted_run_admission(original).unwrap_or_else(() => {
              stop("LocalOriginalRunUnavailable")
            },
          )
        _ => stop("LocalOriginalRunUnavailable")
      }
      let (request, run) = local_resolve_admitted_run(
        journal, admission, scope, current,
      )
      (request, run)
    }
  }
  let reference = local_original_run_reference(
    @local_host.native_client_run_definition(run),
    scope,
  )
  let original = local_require_same_run_reference(input_root, child, reference)
  {
    request,
    submission,
    reference,
    namespace_id: json_text(original, "namespaceId").unwrap(),
    run_definition_cid: json_text(original, "runDefinitionCid").unwrap(),
  }
}

///|
// Read authorization stays with the current caller. Only the already
// adopted original Submission and matching Run reference enter this route.
fn local_captured_read_run_selection(
  owner : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  input_root : String,
  child : @argparse.Matches,
  scope : String,
  current : () -> Bool,
  authority~ : @local_host.NativeLocalPolicyAuthority? = None,
) -> LocalOriginalRunSelection raise ClientStop {
  local_captured_read_run_with_original(
    owner,
    settings,
    input_root,
    child,
    scope,
    current,
    (selection, _) => selection,
    authority~,
  )
}

///|
fn[T] local_captured_read_run_with_original(
  owner : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  input_root : String,
  child : @argparse.Matches,
  scope : String,
  current : () -> Bool,
  consume : (
    LocalOriginalRunSelection,
    @local_host.NativeClientOriginalRunSelection,
  ) -> T raise ClientStop,
  authority~ : @local_host.NativeLocalPolicyAuthority? = None,
) -> T raise ClientStop {
  if !current() {
    stop("LocalOriginalRunAuthorizationDenied")
  }
  let submission = @local_host.admit_native_client_submission_reference(
    text_file(input_root, required(child, "submission-ref-file"), 4096L),
  ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
  let selected = match authority {
    Some(admitted) => {
      local_host_result(owner.check_current_in_original_read()) |> ignore
      owner.select_saved_run_original_in_original_read(
        admitted,
        @local_host.ReadSubmissionReference(submission),
      )
    }
    None =>
      owner.lookup_submitted_run_original_by_reference_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        submission,
      )
  }
  let selected = match selected {
    Ok(Ok(value)) => value
    Ok(Err(_)) => stop("LocalOriginalRunUnavailable")
    Err(issue) => stop(local_host_issue(issue))
  }
  let reference = local_original_run_reference(selected.definition(), scope)
  let verified = local_require_same_run_reference(input_root, child, reference)
  consume(
    {
      request: selected.request(),
      submission: selected.reference(),
      reference,
      namespace_id: json_text(verified, "namespaceId").unwrap(),
      run_definition_cid: json_text(verified, "runDefinitionCid").unwrap(),
    },
    selected,
  )
}

///|
fn local_require_same_run_reference(
  input_root : String,
  child : @argparse.Matches,
  reference : Json,
) -> Map[String, Json] raise ClientStop {
  guard reference is Object(original) else {
    stop("LocalOriginalRunUnavailable")
  }
  let supplied = json_file(input_root, required(child, "ref-file"), 4096L)
  guard wire_run_ref_shape(supplied) &&
    supplied is Object(supplied) &&
    same_cancellation_target(supplied, original) else {
    stop("LocalOriginalRunReferenceMismatch")
  }
  original
}

///|
priv struct LocalCancellationSelection {
  request : @run_host.ClientRequestIdentity
  submission : @local_host.NativeClientSubmissionReference
  reference : Json
  cancel_ref : Json
  scope : String
  namespace_id : String
  cancel_id : String
  revision : Int32
}

///|
// This is Host glue around the original admission and cancellation Owner.
// A selection is neither a new execution nor an authorization capability.
fn local_cancellation_selection(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> LocalCancellationSelection raise ClientStop {
  let scope = local_host_result(
    match capture {
      None =>
        host.authority_scope_cid(
          settings.principal,
          settings.connection,
          crypto,
        )
      Some(original) =>
        original.authority_scope_cid_in_original_read(
          settings.principal,
          settings.connection,
        )
    },
  )
  let current = () => {
    local_run_operation_allowed(
      host,
      settings,
      crypto,
      scope,
      "cancel",
      capture~,
    )
  }
  if !current() {
    stop("LocalCancellationAuthorizationDenied")
  }
  let selected = local_original_run_selection(
    host,
    input_root,
    child,
    scope,
    current,
    capture~,
    selected_settings=Some(settings),
  )
  guard selected.reference is Object(original) else {
    stop("LocalOriginalRunUnavailable")
  }
  let cancel_id = required(child, "cancel-id")
  let revision = cancellation_revision(required(child, "expected-revision"))
  let cancel_fields : Map[String, Json] = Map([])
  for key, value in original {
    cancel_fields[key] = value
  }
  cancel_fields["cancelId"] = Json::string(cancel_id)
  cancel_fields["expectedRevision"] = Json::number(revision.to_double())
  let cancel_ref = Json::object(cancel_fields)
  if !wire_cancellation_ref_shape(cancel_ref) {
    stop("InvalidCancellationRef")
  }
  {
    request: selected.request,
    submission: selected.submission,
    reference: selected.reference,
    cancel_ref,
    scope,
    namespace_id: selected.namespace_id,
    cancel_id,
    revision,
  }
}

///|
fn local_cancellation_record_fields(
  selection : LocalCancellationSelection,
  kind : String,
  observed : @local_host.NativeClientCancellationRecord?,
) -> Map[String, Json] {
  let fields : Map[String, Json] = Map([
    ("kind", Json::string(kind)),
    ("ref", selection.reference),
    ("cancelRef", selection.cancel_ref),
  ])
  match observed {
    None => fields["history"] = Json::string("unresolved")
    Some(record) => {
      fields["history"] = Json::string("retained")
      fields["action"] = Json::string(
        match @local_host.native_client_cancellation_action(record) {
          AcceptCancellation => "accepted"
          AlreadyRequested => "already_requested"
          AlreadyTerminal => "already_terminal"
        },
      )
      // The immutable original observation is not a newly sampled Run control
      // revision or an atomic multi-Owner snapshot.
      fields["recordedControlRevision"] = Json::string(
        @local_host.native_client_cancellation_revision(record).to_string(),
      )
    }
  }
  fields
}

///|
// Lookup observes only original operation custody. It never opens the Store,
// sends cancellation, refreshes the control revision or replays any Provider.
fn local_cancellation_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  let selected = local_cancellation_selection(
    host,
    settings,
    crypto,
    input_root,
    child,
    capture~,
  )
  let current = () => {
    local_run_operation_allowed(
      host,
      settings,
      crypto,
      selected.scope,
      "cancel",
      capture~,
    )
  }
  let result = match capture {
    Some(original) =>
      match
        original.lookup_cancellation_in_original_read(
          settings.principal,
          settings.connection,
          selected.scope,
          selected.request,
          selected.namespace_id,
          selected.cancel_id,
          selected.revision,
        ) {
        Ok(value) => Ok(value)
        Err(@local_host.Journal(issue)) => Err(issue)
        Err(_) => stop("LocalCancellationLookupUnavailable")
      }
    None => {
      let journal = local_host_result(host.run_journal())
      journal.lookup_cancellation(
        selected.request,
        selected.namespace_id,
        selected.cancel_id,
        selected.revision,
        current,
      )
    }
  }
  let observed = match result {
    Ok(UnresolvedCancellationHistory) => None
    Ok(OriginalCancellation(value)) => Some(value)
    Err(CancellationOperation(_)) => stop("LocalCancellationIntentConflict")
    Err(AuthorizationDenied) => stop("LocalCancellationAuthorizationDenied")
    _ => stop("LocalCancellationLookupUnavailable")
  }
  if capture is None && !current() {
    stop("LocalCancellationAuthorizationDenied")
  }
  encode_request_json(
    Json::object(
      local_cancellation_record_fields(
        selected, "local_cancellation_lookup", observed,
      ),
    ),
    4096,
  )
}

///|
fn local_cancellation_unknown(reference : String) -> String {
  "LocalCancellationUnknown cancel-ref=" +
  reference +
  " lookup=lookup-cancellation"
}

///|
// Open the original Store descriptors and use its adopted Journal only.
// Missing formats or a changed installation cannot initialize state.
fn local_cancellation_operation(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  prepared~ : (
    LocalCommandPreparationOriginal,
    LocalCommandConfiguration,
    @local_host.NativeLocalJournalCapture,
  ),
) -> String raise ClientStop {
  let (owner, configuration, original) = prepared
  let capture = Some(original)
  let selected = local_cancellation_selection(
    host,
    settings,
    crypto,
    input_root,
    child,
    capture~,
  )
  let invocation = Json::object(
    Map([
      ("operation", Json::string("cancel")),
      ("attemptId", Json::string(required(child, "operation-attempt-id"))),
    ]),
  )
  if !wire_operation_attempt_ref_shape(invocation) {
    stop("InvalidOperationAttemptReference")
  }
  let current = () => {
    local_run_operation_allowed(
      host,
      settings,
      crypto,
      selected.scope,
      "cancel",
      capture~,
    )
  }
  if !current() {
    stop("LocalCancellationAuthorizationDenied")
  }
  let (run, managed) = owner.select_captured_reference_store(
    host,
    original,
    configuration,
    selected.namespace_id,
  )
  guard owner.run_observation is Some(observation) &&
    !observation.attempted &&
    owner.canonical_publication_parent(run.store_name) is Some(parent) else {
    stop("LocalPublicationBindingUnavailable")
  }
  observation.attempted = true
  observation.selected_namespace = Some(run.namespace_id)
  command_preparation_result(
    observation.operation
    .activate()
    .map_err(issue => CommandStoreOperation(issue)),
  )
  observation.root_bridge = Some(
    observation.operation
    .sqlite_original()
    .unwrap_or_else(() => stop("LocalRunObservationOriginalUnavailable")),
  )
  command_preparation_result(
    observation.operation
    .combined_journal_original()
    .map_err(issue => CommandStoreOperation(issue)),
  )
  |> ignore
  let root = owner.open_run_observation_root(
    observation,
    managed,
    run.store_name,
    Some(parent),
  )
  guard root.private_ownership() is Ok(_) &&
    @local_store.require_combined_publication_layout(
      root,
      managed + "/" + run.store_name,
    )
    is Ok(_) else {
    stop("LocalOriginalStoreUnavailable")
  }
  let reply = {
    let publication = local_host_result(
      original.combined_cancellation_publication(
        selected.submission,
        run.store_authority_cid,
        selected.namespace_id,
        run.store_record_bytes,
      ),
    )
    // Keep the exact submitted operation key before the transaction. If its
    // outcome or a later close is lost, recovery observes this same key only.
    let reference_wire = encode_request_json(selected.cancel_ref, 4096)
    command_preparation_result(
      owner.retain_cancellation_recovery(original, reference_wire),
    )
    let result = match
      original.cancel_operation_in_original_read(
        settings.principal,
        settings.connection,
        selected.scope,
        selected.request,
        selected.namespace_id,
        selected.cancel_id,
        selected.revision,
        publication,
      ) {
      Ok(value) => Ok(value)
      Err(@local_host.Journal(issue)) => Err(issue)
      Err(_) => stop("LocalCancellationRecordUnconfirmed")
    }
    let recorded = match result {
      Ok(value) => value
      Err(CancellationOperation(RevisionConflict)) =>
        stop("LocalCancellationControlRevisionConflict")
      Err(CancellationOperation(ChangedIntent)) | Err(ChangedIntent) =>
        stop("LocalCancellationIntentConflict")
      Err(AuthorizationDenied) => stop("LocalCancellationAuthorizationDenied")
      _ => stop("LocalCancellationRecordUnconfirmed")
    }
    if !current() {
      stop("LocalCancellationAuthorizationDenied")
    }
    let fields = local_cancellation_record_fields(
      selected,
      "local_cancellation_operation",
      Some(recorded),
    )
    // Correlation only: the original-operation record is durable. This field
    // does not claim an independent durable invocation refusal certificate.
    fields["invocationRef"] = invocation
    encode_request_json(Json::object(fields), 4096)
  }
  if !current() {
    stop("LocalCancellationAuthorizationDenied")
  }
  reply
}
