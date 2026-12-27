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
fn local_cancellation_unknown(reference : String) -> String {
  "LocalCancellationUnknown cancel-ref=" +
  reference +
  " lookup=lookup-cancellation"
}

///|
// Open the selected CLI Store with the existing original root receiver.
fn LocalCommandPreparationOriginal::open_cancellation_store(
  owner : Self,
  host : @local_host.NativeLocalHostConnection,
  original : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  namespace_id : String,
) -> (String, Int64) raise ClientStop {
  let (run, managed) = owner.select_captured_reference_store(
    host, original, configuration, namespace_id,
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
  (run.store_authority_cid, run.store_record_bytes)
}

///|
fn local_cancellation_operation(
  owner : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  original : @local_host.NativeLocalJournalCapture,
  record : Bool,
  open_store : (String) -> Result[(String, Int64), String],
  configuration? : LocalCommandConfiguration,
) -> String raise ClientStop {
  let now = @env.now().to_double()
  let (locator, request) = match optional(child, "run") {
    Some(id) =>
      match
        original.prepare_retained_run_id_cancellation_in_original_read(
          settings.principal,
          settings.connection,
          id,
          now,
        ) {
        Ok(value) => value
        Err(issue) => stop(local_cancellation_issue(issue, record))
      }
    None => {
      let submission = @local_host.admit_native_client_submission_reference(
        text_file(input_root, required(child, "submission-ref-file"), 4096L),
      ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
      let supplied = json_file(input_root, required(child, "ref-file"), 4096L)
      guard wire_run_ref_shape(supplied) && supplied is Object(fields) else {
        stop("LocalOriginalRunReferenceMismatch")
      }
      let scope = local_host_result(
        original.authority_scope_cid_in_original_read(
          settings.principal,
          settings.connection,
        ),
      )
      if json_text(fields, "authorityScopeCid") != Some(scope) {
        stop("LocalOriginalRunReferenceMismatch")
      }
      (
        @local_host.SubmittedCancellationRun(submission, now),
        @local_host.NativeRetainedCancellationRequest::{
          namespace_id: json_text(fields, "namespaceId").unwrap(),
          scope,
          definition_cid: json_text(fields, "runDefinitionCid").unwrap(),
          cancel_id: required(child, "cancel-id"),
          expected_revision: cancellation_revision(
            required(child, "expected-revision"),
          ),
          attempt_id: if record {
            Some(required(child, "operation-attempt-id"))
          } else {
            None
          },
        },
      )
    }
  }
  let retirement = Ref(None)
  let result = original.retained_cancellation_in_original_read(
    (settings.principal, settings.connection),
    locator,
    request,
    () => open_store(request.namespace_id),
    identity => {
      let (_, reference) = @run_host.client_cancellation_references(identity)
      try {
        let wire = encode_request_json(reference, 4096)
        command_preparation_result(
          owner.retain_cancellation_recovery(original, wire),
        )
        Ok(())
      } catch {
        ClientStop(message) => Err(message)
      }
    },
    (identity, observed) => {
      let observed = match observed {
        Ok(UnresolvedCancellationHistory) => None
        Ok(OriginalCancellation(value)) => Some(value)
        Err(issue) => return Err(local_cancellation_issue(issue, record))
      }
      if record &&
        !local_run_operation_allowed(
          host,
          settings,
          crypto,
          request.scope,
          "cancel",
          capture=Some(original),
        ) {
        return Err("LocalCancellationAuthorizationDenied")
      }
      let (reference, cancel_ref) = @run_host.client_cancellation_references(
        identity,
      )
      let kind = if record {
        "local_cancellation_operation"
      } else {
        "local_cancellation_lookup"
      }
      let fields = @run_host.client_cancellation_observation_fields(
        reference, cancel_ref, kind, observed,
      )
      if request.attempt_id is Some(attempt) {
        fields["invocationRef"] = Json::object(
          Map([
            ("operation", Json::string("cancel")),
            ("attemptId", Json::string(attempt)),
          ]),
        )
      }
      Ok(encode_request_json(Json::object(fields), 4096)) catch {
        ClientStop(message) => Err(message)
      }
    },
    issue => local_cancellation_issue(issue, record),
    retirement~,
  )
  match result {
    Ok(value) => {
      if configuration is Some(configuration) &&
        retirement.val is Some(review) &&
        review.has_model_sources() {
        // The original cancellation receipt is already durable. A refused
        // cleanup must not replace it or issue another cancellation attempt.
        try {
          let (run, managed) = owner.select_captured_reference_store(
            host,
            original,
            configuration,
            request.namespace_id,
          )
          guard owner.run_observation is Some(observation) &&
            observation.selected_namespace == Some(run.namespace_id) &&
            observation.root_bridge is Some(bridge) &&
            observation.root is Some(root) else {
            stop("LocalRunObservationOriginalUnavailable")
          }
          let combined = command_preparation_result(
            observation.operation
            .combined_journal_original()
            .map_err(issue => CommandStoreOperation(issue)),
          )
          let store = owner.open_run_observation_store_from_root(
            observation, bridge, combined, managed, run, root,
          )
          ignore(review.retire_in_original_read(original, store))
        } catch {
          ClientStop(_) => ()
        }
      }
      value
    }
    Err(message) => stop(message)
  }
}

///|
fn local_cancellation_issue(
  issue : @local_host.NativeLocalAdoptionIssue,
  record : Bool,
) -> String {
  match issue {
    InvalidInput => "InvalidOperationAttemptReference"
    Journal(CancellationIdentity(_)) => "InvalidCancellationRef"
    Journal(ForeignRun) => "LocalOriginalRunReferenceMismatch"
    Journal(AuthorizationDenied) => "LocalCancellationAuthorizationDenied"
    Journal(CancellationOperation(RevisionConflict)) if record =>
      "LocalCancellationControlRevisionConflict"
    Journal(CancellationOperation(_)) | Journal(ChangedIntent) =>
      "LocalCancellationIntentConflict"
    _ if record => "LocalCancellationRecordUnconfirmed"
    _ => "LocalCancellationLookupUnavailable"
  }
}
