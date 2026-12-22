///|
/// A durable request may reserve one physical dispatch. A reservation is not
/// evidence that the task started or completed; after a lost dispatch outcome
/// the Host must inspect the same Run rather than start another Compute.
#derive(Eq, Debug)
pub(all) enum ClientRunStartAction {
  ReserveDispatch
  ReconcileReservedDispatch
}

///|
#derive(Eq, Debug)
pub(all) enum ClientRunStartIssue {
  DifferentRequest
  ChangedIntent
  ForeignRunDefinition
  AuthorizationDenied
}

///|
fn decide_client_run_reservation(
  definition_cid : String,
  reserved_definition : String?,
) -> Result[ClientRunStartAction, ClientRunStartIssue] {
  match reserved_definition {
    None => Ok(ReserveDispatch)
    Some(original) if original == definition_cid =>
      Ok(ReconcileReservedDispatch)
    Some(_) => Err(ForeignRunDefinition)
  }
}

///|
fn client_reserved_run_can_start(
  action : ClientRunStartAction,
  physically_unstarted : Bool,
  cancellation_requested : Bool,
  pre_start_failure_confirmed : Bool,
) -> Bool {
  action is ReconcileReservedDispatch &&
  physically_unstarted &&
  !cancellation_requested &&
  !pre_start_failure_confirmed
}

///|
/// Invoke the same start policy for an already admitted Run whose hosting
/// owner lives only for one invocation. A charged open may consume the
/// reservation even when setup fails. This issues no Run or authorization.
struct ClientInProcessRunStart {
  mut phase : ClientInProcessRunStartPhase
}

///|
priv enum ClientInProcessRunStartPhase {
  Unreserved
  Reserved(String)
  Started(String)
}

///|
pub fn client_in_process_run_start() -> ClientInProcessRunStart {
  { phase: Unreserved, }
}

///|
pub fn ClientInProcessRunStart::reserve(
  self : Self,
  definition_cid : String,
) -> Result[ClientRunStartAction, ClientRunStartIssue] {
  if definition_cid.is_empty() {
    return Err(ForeignRunDefinition)
  }
  let original = match self.phase {
    Unreserved => None
    Reserved(cid) | Started(cid) => Some(cid)
  }
  let action = decide_client_run_reservation(definition_cid, original)
  if action is Ok(ReserveDispatch) {
    self.phase = Reserved(definition_cid)
  }
  action
}

///|
pub fn ClientInProcessRunStart::claim(self : Self) -> Bool {
  let action = if self.phase is Unreserved {
    ReserveDispatch
  } else {
    ReconcileReservedDispatch
  }
  let unstarted = self.phase is Reserved(_)
  guard client_reserved_run_can_start(action, unstarted, false, false) &&
    self.phase is Reserved(cid) else {
    return false
  }
  self.phase = Started(cid)
  true
}

///|
/// Decide the start boundary from the exact retained request and Run. The
/// adapter atomically persists ReserveDispatch before physical work. An
/// existing reservation can only be reconciled, even when the caller resends
/// the same Program and request ID.
pub fn prepare_client_run_start(
  requested : ClientRequestIdentity,
  retained : ClientRequestIdentity,
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  dispatch_reserved : Bool,
  current_authorization : Bool,
) -> Result[ClientRunStartAction, ClientRunStartIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  match client_request_identity_relation(requested, retained) {
    DifferentRequest => return Err(DifferentRequest)
    ChangedIntent => return Err(ChangedIntent)
    SameRequest => ()
  }
  if @publication.publication_contract_name(run_definition) != "run_definition" ||
    @publication.publication_contract_identity(run_definition) !=
    retained_run_definition_cid {
    return Err(ForeignRunDefinition)
  }
  decide_client_run_reservation(
    retained_run_definition_cid,
    if dispatch_reserved {
      Some(retained_run_definition_cid)
    } else {
      None
    },
  )
}

///|
/// A retained reservation may be resumed only when the Host durably proves
/// that no physical start claim was made. A missing or legacy observation
/// cannot authorize another Compute. The ordinary start decision still binds
/// exact request intent, Run Definition and current authorization. A retained
/// Debug park must be consumed by its original control transition first.
pub fn prepare_client_run_physical_start(
  requested : ClientRequestIdentity,
  retained : ClientRequestIdentity,
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  dispatch_reserved : Bool,
  physically_unstarted : Bool,
  current_authorization : Bool,
  cancellation_requested~ : Bool = false,
  pre_start_failure_confirmed~ : Bool = false,
  debug_park~ : ClientDebugPark? = None,
) -> Result[Bool, ClientRunStartIssue] {
  match
    prepare_client_run_start(
      requested, retained, run_definition, retained_run_definition_cid, dispatch_reserved,
      current_authorization,
    ) {
    Ok(action) =>
      Ok(
        debug_park is None &&
        client_reserved_run_can_start(
          action, physically_unstarted, cancellation_requested, pre_start_failure_confirmed,
        ),
      )
    Err(issue) => Err(issue)
  }
}

///|
/// A known denial can settle only a reserved Run with durable proof that no
/// physical start claim exists. Missing policy observations are not denials.
/// Persist the returned failure in the same CAS domain as physical start.
pub fn prepare_client_run_pre_start_failure(
  requested : ClientRequestIdentity,
  retained : ClientRequestIdentity,
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  dispatch_reserved : Bool,
  physically_unstarted : Bool,
  admission_denied : Bool,
  cancellation_requested : Bool,
) -> Result[Bool, ClientRunStartIssue] {
  match
    prepare_client_run_start(
      requested, retained, run_definition, retained_run_definition_cid, dispatch_reserved,
      true,
    ) {
    Ok(ReconcileReservedDispatch) =>
      Ok(physically_unstarted && admission_denied && !cancellation_requested)
    Ok(ReserveDispatch) => Ok(false)
    Err(issue) => Err(issue)
  }
}

///|
#derive(Eq, Debug)
pub(all) enum ClientRunCancellationAction {
  AcceptCancellation
  AlreadyRequested
  AlreadyTerminal
}

///|
/// Cancellation records intent independently of physical stop. A terminal
/// observation wins over a late request. The adapter persists acceptance in
/// the same transaction that excludes subsequent physical start claims.
pub fn prepare_client_run_cancellation(
  run_definition : @publication.PublicationContract,
  retained_run_definition_cid : String,
  current_authorization : Bool,
  terminal_observed : Bool,
  cancellation_requested : Bool,
) -> Result[ClientRunCancellationAction, ClientRunStartIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if @publication.publication_contract_name(run_definition) != "run_definition" ||
    @publication.publication_contract_identity(run_definition) !=
    retained_run_definition_cid {
    return Err(ForeignRunDefinition)
  }
  if terminal_observed {
    Ok(AlreadyTerminal)
  } else if cancellation_requested {
    Ok(AlreadyRequested)
  } else {
    Ok(AcceptCancellation)
  }
}

///|
/// Observations of the exact admitted Run, collected after physical stop.
/// Intent, send fencing, stop and reclamation are independent facts. Neither
/// an abort signal nor an empty process-local worker map supplies these facts.
pub(all) struct ClientRunCancellationFacts {
  cancellation_requested : Bool
  model_fence_required : Bool
  model_fenced : Bool
  unresolved_model_calls : Bool
  unresolved_effects : Bool
  reconciliation_required : Bool
  publication_committed : Bool
  physical_stop_confirmed : Bool
  cleanup_confirmed : Bool
  revision_unchanged : Bool
}

///|
/// Shared terminal eligibility for live and restored physical owners. This
/// does not accept a cancellation, observe physical stop, or discard evidence.
pub fn confirm_client_run_cancellation(
  facts : ClientRunCancellationFacts,
) -> Bool {
  facts.cancellation_requested &&
  (!facts.model_fence_required || facts.model_fenced) &&
  !facts.unresolved_model_calls &&
  !facts.unresolved_effects &&
  !facts.reconciliation_required &&
  !facts.publication_committed &&
  facts.physical_stop_confirmed &&
  facts.cleanup_confirmed &&
  facts.revision_unchanged
}
