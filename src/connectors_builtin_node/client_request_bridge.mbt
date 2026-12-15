///|
/// Internal JS bridge for the physical Client request journal. A handle is never
/// serialized as a wire credential; retained fields are rechecked by MoonBit.
#export_name("clientRequestAdmitRecord")
pub fn client_request_admit_record(
  authority_scope_cid : String,
  caller_request_id : String,
  program_definition_cid : String,
  parameter_values_cid : String,
  caller_input_intent_cid : String,
  logical_request_scope_cid : String,
  intent_fingerprint_cid : String,
) -> @publication_host.ClientRequestIdentity? {
  match
    @publication_host.admit_client_request_identity_record(
      authority_scope_cid, caller_request_id, program_definition_cid, parameter_values_cid,
      caller_input_intent_cid, logical_request_scope_cid, intent_fingerprint_cid,
    ) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("clientRequestAuthorityScopeCid")
pub fn client_request_authority_scope_cid(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_authority_scope_cid(value)
}

///|
#export_name("clientRequestCallerId")
pub fn client_request_caller_id(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_caller_id(value)
}

///|
#export_name("clientNodeObservationRequestId")
pub fn client_node_observation_request_id(
  wire : String,
  authority_scope_cid : String,
) -> String? {
  guard @publication_host.admit_client_request_identity_record_wire(wire)
    is Ok(request) &&
    @publication_host.client_request_authority_scope_cid(request) ==
    authority_scope_cid else {
    return None
  }
  Some(@publication_host.client_request_caller_id(request))
}

///|
#export_name("clientNodeObservationRunId")
pub fn client_node_observation_run_id(
  wire : String,
  definition_cid : String,
  namespace_id : String,
) -> String? {
  guard @publication.admit_publication_contract(
      "run_definition", wire, 65536, 8192, 64,
    )
    is Ok(definition) &&
    @publication.publication_contract_identity(definition) == definition_cid &&
    @publication.publication_contract_run_definition_scope(definition) ==
    Some(namespace_id) &&
    @publication.run_definition_run_id(definition) is Ok(run_id) else {
    return None
  }
  Some(run_id)
}

///|
#export_name("clientRequestScopeCid")
pub fn client_request_scope_cid(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_scope_cid(value)
}

///|
#export_name("clientRequestLogicalScope")
pub fn client_request_logical_scope(
  value : @publication_host.ClientRequestIdentity,
) -> @effect.LogicalRequestScope {
  @publication_host.client_request_logical_scope(value)
}

///|
#export_name("clientProgramEffectRequestScope")
pub fn client_program_effect_request_scope(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> @effect.LogicalRequestScope? {
  match
    @publication_host.prepared_client_effect_request_scope(prepared, request) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("clientRequestIntentCid")
pub fn client_request_intent_cid(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_intent_cid(value)
}

///|
#export_name("clientRequestProgramCid")
pub fn client_request_program_cid(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_program_cid(value)
}

///|
#export_name("clientProgramMatchesRequestIdentity")
pub fn client_program_matches_request_identity(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Bool {
  let identity = @publication_host.prepared_client_identity(prepared)
  identity.program_definition_cid ==
  @publication_host.client_request_program_cid(request) &&
  identity.parameter_values_cid ==
  @publication_host.client_request_parameters_cid(request)
}

///|
#external
pub type NodeRestoredSourceRequests

///|
pub struct NodeRestoredSourceRequest {
  request_id : String
  requested : @publication_host.ClientRequestIdentity
}

///|
extern "js" fn new_node_restored_source_requests() -> NodeRestoredSourceRequests = "() => new WeakMap()"

///|
#export_name("clientOwnNodeRestoredSourceRequests")
pub fn client_own_node_restored_source_requests() -> NodeRestoredSourceRequests {
  new_node_restored_source_requests()
}

///|
extern "js" fn get_node_restored_source_request(
  owner : NodeRestoredSourceRequests,
  prepared : @publication_host.PreparedClientProgram,
  some : (NodeRestoredSourceRequest) -> NodeRestoredSourceRequest?,
  none : () -> NodeRestoredSourceRequest?,
) -> NodeRestoredSourceRequest? =
  #|(owner, prepared, some, none) => {
  #|  const original = owner.get(prepared);
  #|  return original === undefined ? none() : some(original);
  #|}

///|
#export_name("clientFindNodeRestoredSourceRequest")
pub fn client_find_node_restored_source_request(
  owner : NodeRestoredSourceRequests,
  prepared : @publication_host.PreparedClientProgram,
) -> NodeRestoredSourceRequest? {
  get_node_restored_source_request(owner, prepared, value => Some(value), () => {
    None
  })
}

///|
extern "js" fn remember_node_restored_source_request(
  owner : NodeRestoredSourceRequests,
  prepared : @publication_host.PreparedClientProgram,
  original : NodeRestoredSourceRequest,
) -> Unit = "(owner, prepared, original) => { owner.set(prepared, original); }"

///|
#export_name("clientRetainNodeRestoredSourceRequest")
pub fn client_retain_node_restored_source_request(
  owner : NodeRestoredSourceRequests,
  prepared : @publication_host.PreparedClientProgram,
  request_id : String,
  requested : @publication_host.ClientRequestIdentity?,
) -> @publication_host.ClientRequestIdentity {
  let original = client_find_node_restored_source_request(owner, prepared)
  guard requested is Some(requested) &&
    client_program_matches_request_identity(prepared, requested) else {
    @node_journal.abort_write(
      @node_journal.coded_error("ForeignInstalledComputeRun"),
    )
    panic()
  }
  match original {
    Some(retained) =>
      if retained.request_id != request_id ||
        !physical_equal(retained.requested, requested) {
        @node_journal.abort_write(
          @node_journal.coded_error("ForeignInstalledComputeRun"),
        )
      }
    None =>
      remember_node_restored_source_request(owner, prepared, {
        request_id,
        requested,
      })
  }
  requested
}

///|
#export_name("clientRequestParametersCid")
pub fn client_request_parameters_cid(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_parameters_cid(value)
}

///|
#export_name("clientRequestInputCid")
pub fn client_request_input_cid(
  value : @publication_host.ClientRequestIdentity,
) -> String {
  @publication_host.client_request_input_cid(value)
}

///|
/// The physical journal may branch only on this common semantic decision.
#export_name("clientRequestRelation")
pub fn client_request_relation(
  requested : @publication_host.ClientRequestIdentity,
  retained : @publication_host.ClientRequestIdentity,
) -> Int32 {
  match
    @publication_host.client_request_identity_relation(requested, retained) {
    DifferentRequest => 0
    SameRequest => 1
    ChangedIntent => 2
  }
}

///|
/// In-process decision for one durable Run start. The physical journal must
/// reserve dispatch atomically before opening the task; code 1 never starts
/// another Compute, including after response loss or process restart.
#export_name("clientRunStartAction")
pub fn client_run_start_action(
  requested : @publication_host.ClientRequestIdentity,
  retained : @publication_host.ClientRequestIdentity,
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  dispatch_reserved : Bool,
  current_authorization : Bool,
) -> Int32 {
  match
    @publication_host.prepare_client_run_start(
      requested, retained, run_definition, retained_run_definition_cid, dispatch_reserved,
      current_authorization,
    ) {
    Ok(ReserveDispatch) => 0
    Ok(ReconcileReservedDispatch) => 1
    Err(DifferentRequest) => 2
    Err(ChangedIntent) => 3
    Err(ForeignRunDefinition) => 4
    Err(AuthorizationDenied) => 5
  }
}

///|
/// Return 1 only when the shared owner permits a durable physical-start
/// claim for this exact request. Code 0 keeps an uncertain Run in reconcile.
#export_name("clientRunPhysicalStartAction")
pub fn client_run_physical_start_action(
  requested : @publication_host.ClientRequestIdentity,
  retained : @publication_host.ClientRequestIdentity,
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  dispatch_reserved : Bool,
  physically_unstarted : Bool,
  current_authorization : Bool,
) -> Int32 {
  match
    @publication_host.prepare_client_run_physical_start(
      requested, retained, run_definition, retained_run_definition_cid, dispatch_reserved,
      physically_unstarted, current_authorization,
    ) {
    Ok(true) => 1
    Ok(false) => 0
    Err(DifferentRequest) => 2
    Err(ChangedIntent) => 3
    Err(ForeignRunDefinition) => 4
    Err(AuthorizationDenied) => 5
  }
}

///|
/// Return 1 only when the shared owner permits a durable physical-start
/// claim for this exact request. Code 0 keeps an uncertain Run in reconcile.
#export_name("clientRunPhysicalStartWithCancellationAction")
pub fn client_run_physical_start_with_cancellation_action(
  requested : @publication_host.ClientRequestIdentity,
  retained : @publication_host.ClientRequestIdentity,
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  dispatch_reserved : Bool,
  physically_unstarted : Bool,
  current_authorization : Bool,
  cancellation_requested : Bool,
) -> Int32 {
  match
    @publication_host.prepare_client_run_physical_start(
      requested,
      retained,
      run_definition,
      retained_run_definition_cid,
      dispatch_reserved,
      physically_unstarted,
      current_authorization,
      cancellation_requested~,
    ) {
    Ok(true) => 1
    Ok(false) => 0
    Err(DifferentRequest) => 2
    Err(ChangedIntent) => 3
    Err(ForeignRunDefinition) => 4
    Err(AuthorizationDenied) => 5
  }
}

///|
#export_name("clientRunCancellationAction")
pub fn client_run_cancellation_action(
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  current_authorization : Bool,
  terminal_observed : Bool,
  cancellation_requested : Bool,
) -> Int32 {
  match
    @publication_host.prepare_client_run_cancellation(
      run_definition, retained_run_definition_cid, current_authorization, terminal_observed,
      cancellation_requested,
    ) {
    Ok(AcceptCancellation) => 0
    Ok(AlreadyRequested) => 1
    Ok(AlreadyTerminal) => 2
    Err(_) => -1
  }
}

///|
#export_name("clientRunCancellationConfirmed")
pub fn client_run_cancellation_confirmed(
  cancellation_requested : Bool,
  model_fence_required : Bool,
  model_fenced : Bool,
  unresolved_model_calls : Bool,
  unresolved_effects : Bool,
  reconciliation_required : Bool,
  publication_committed : Bool,
  physical_stop_confirmed : Bool,
  cleanup_confirmed : Bool,
  revision_unchanged : Bool,
) -> Bool {
  @publication_host.confirm_client_run_cancellation({
    cancellation_requested,
    model_fence_required,
    model_fenced,
    unresolved_model_calls,
    unresolved_effects,
    reconciliation_required,
    publication_committed,
    physical_stop_confirmed,
    cleanup_confirmed,
    revision_unchanged,
  })
}

///|
#export_name("clientCancellationAdmitRecord")
pub fn client_cancellation_admit_record(
  namespace_id : String,
  authority_scope_cid : String,
  cancel_id : String,
  run_definition : @publication.PublicationContract,
  expected_revision : Int32,
) -> @publication_host.ClientCancellationIdentity? {
  match
    @publication_host.prepare_client_cancellation_identity(
      namespace_id, authority_scope_cid, cancel_id, run_definition, expected_revision,
    ) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("clientCancellationIntentCid")
pub fn client_cancellation_intent_cid(
  value : @publication_host.ClientCancellationIdentity,
) -> String {
  @publication_host.client_cancellation_intent_cid(value)
}

///|
#export_name("clientCancellationReadRetainedLookup")
pub fn client_cancellation_read_retained_lookup(
  identity : @publication_host.ClientCancellationIdentity,
  intent_cid : String,
  outcome_wire : String?,
  outcome_cid : String?,
  current_revision : Int32,
  cancellation_requested : Bool,
) -> String? {
  @publication_host.read_retained_client_cancellation_lookup_wire(
    identity, intent_cid, outcome_wire, outcome_cid, current_revision, cancellation_requested,
  )
}

///|
#external
type NodeCancellationData

///|
extern "js" fn node_retained_cancellation_write(
  advance : Bool,
  receipt : () -> NodeCancellationData,
) -> NodeCancellationData = "(advance, receipt) => ({advance, receipt})"

///|
extern "js" fn node_retained_cancellation_receipt(
  wire : String,
  cid : String,
) -> NodeCancellationData = "(wire, cid) => ({wire, cid})"

///|
extern "js" fn fail_node_cancellation(code : String) -> NodeCancellationData = "(code) => { throw Object.assign(new Error(code), {code}); }"

///|
#export_name("clientCancellationPrepareRetainedWrite")
pub fn client_cancellation_prepare_retained_write(
  identity : @publication_host.ClientCancellationIdentity,
  run_definition : @publication.PublicationContract,
  current_revision : Int32,
  current_authorization : Bool,
  terminal_observed : Bool,
  cancellation_requested : Bool,
) -> NodeCancellationData {
  match
    @publication_host.prepare_client_retained_cancellation_write(
      identity, run_definition, current_revision, current_authorization, terminal_observed,
      cancellation_requested,
    ) {
    Ok(plan) =>
      node_retained_cancellation_write(
        @publication_host.client_retained_cancellation_write_advances(plan),
        () => {
          match
            @publication_host.encode_client_retained_cancellation_write(plan) {
            Some((wire, cid)) => node_retained_cancellation_receipt(wire, cid)
            None => fail_node_cancellation("ClientRequestJournalCorrupt")
          }
        },
      )
    Err(RevisionConflict) =>
      fail_node_cancellation("ClientCancellationRevisionConflict")
    Err(_) => fail_node_cancellation("ClientCancellationDenied")
  }
}

///|
extern "js" fn node_project_cancellation_attempt(
  kind : String,
  attempt_id : String,
  cancellation : NodeCancellationData,
  recorded : Bool,
) -> NodeCancellationData =
  #|(kind, attemptId, cancellation, recorded) => Object.freeze({kind,
  #|  attemptRef: Object.freeze({operation: 'cancel', attemptId}), cancellation, recorded})

///|
extern "js" fn node_project_cancellation_rejection(
  kind : String,
  attempt_id : String,
  reason : String,
  guarantee : String,
  cancel_ref : NodeCancellationData,
) -> NodeCancellationData =
  #|(kind, attemptId, reason, guarantee, cancelRef) => Object.freeze({kind,
  #|  attemptRef: Object.freeze({operation: 'cancel', attemptId}), reason,
  #|  ...(guarantee === '' ? {} : {guarantee}), ...(cancelRef === undefined ? {} : {cancelRef})})

///|
#export_name("clientCancellationProjectAttempt")
pub fn client_cancellation_project_attempt(
  attempt_id : String,
  outcome_kind : String,
  cancellation : NodeCancellationData,
  recorded : Bool,
) -> NodeCancellationData {
  guard @publication_host.parse_client_cancellation_receipt_kind(outcome_kind)
    is Some(action) else {
    return fail_node_cancellation("ClientRequestJournalCorrupt")
  }
  node_project_cancellation_attempt(
    @publication_host.client_cancellation_attempt_kind(action),
    attempt_id,
    cancellation,
    recorded,
  )
}

///|
#export_name("clientCancellationProjectRejection")
pub fn client_cancellation_project_rejection(
  attempt_id : String,
  reason : String,
  cancel_ref : NodeCancellationData,
) -> NodeCancellationData {
  guard @publication_host.client_cancellation_attempt_rejection_kind(reason)
    is Some(kind) else {
    return fail_node_cancellation("ClientRequestJournalCorrupt")
  }
  node_project_cancellation_rejection(
    kind,
    attempt_id,
    reason,
    if kind == "refused" {
      @publication_host.CLIENT_CANCELLATION_ATTEMPT_UNCONSUMED
    } else {
      ""
    },
    cancel_ref,
  )
}

///|
#export_name("clientCancellationOperationAction")
pub fn client_cancellation_operation_action(
  requested : @publication_host.ClientCancellationIdentity,
  retained : @publication_host.ClientCancellationIdentity,
  has_retained : Bool,
  run_definition : @publication.PublicationContract,
  current_revision : Int32,
  current_authorization : Bool,
  terminal_observed : Bool,
  cancellation_requested : Bool,
) -> Int32 {
  match
    @publication_host.prepare_client_cancellation_operation(
      requested,
      if has_retained {
        Some(retained)
      } else {
        None
      },
      run_definition,
      current_revision,
      current_authorization,
      terminal_observed,
      cancellation_requested,
    ) {
    Ok(RecordCancellation(AcceptCancellation)) => 0
    Ok(RecordCancellation(AlreadyRequested)) => 1
    Ok(RecordCancellation(AlreadyTerminal)) => 2
    Ok(ReplayOriginalCancellation) => 3
    Err(ChangedIntent) => 4
    Err(DifferentOperation) => 5
    Err(RevisionConflict) => 6
    Err(AuthorizationDenied) => 7
    Err(ForeignRunDefinition) => 8
  }
}
