///|
/// These are the original request's references, not published policy bodies or
/// a current authorization. The request preimage binds both external CIDs.
#derive(Eq, Debug)
pub(all) struct PublicationRequestContext {
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
  publication_policy_cid : String
  publication_target_cid : String
  publication_request_cid : String
}

///|
#derive(Eq, Debug)
pub(all) enum PublicationPublisherStage {
  Request
  Commit
  ReturnCommitted
}

///|
/// The same six facts as the existing Native publication authority callback.
/// Policy and target remain bound by publication_request_cid, not extra facts.
#derive(Eq, Debug)
pub(all) struct PublicationPublisherAuthorization {
  stage : String
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
  publication_request_cid : String
  public_index_entry_cid : String?
}

///|
/// Local publication only permits its installed namespace. The publisher port
/// still checks the original request, attempt, store and current Account.
pub fn authorize_local_publication_namespace(
  fact : PublicationPublisherAuthorization,
) -> Bool {
  fact.namespace_id == "local"
}

///|
#derive(Eq, Debug)
pub(all) enum PublicationPublisherIssue {
  WrongContract
  ReferenceMismatch
  ForeignRequest
  InvalidStore
  NotCurrent
  AccessDenied
}

///|
/// Result of the existing physical Store call. The surrounding Journal must
/// still confirm return to its own scope before presenting an ACK.
pub(all) enum PublicationPublisherPhysicalCommit[T, E] {
  Committed(T)
  DefiniteIndexConflict(E)
  Refused(E)
  Unknown(E)
}

///|
/// A lost response can be acknowledged only by inspecting the same attempt.
/// Retain the original failure if that inspection cannot confirm it. A
/// physical store can also report failure to return the inspection's loan.
pub fn[T, E] confirm_publication_store_commit(
  result : PublicationPublisherPhysicalCommit[T, E],
  confirm_attempt~ : (() -> Result[T, E])? = None,
  retain_failure~ : (E, E) -> E = (primary, _) => primary,
) -> Result[T, E] {
  match result {
    Committed(value) => Ok(value)
    Unknown(issue) =>
      match confirm_attempt {
        Some(confirm) =>
          confirm().map_err(observation => retain_failure(issue, observation))
        None => Err(issue)
      }
    Refused(issue) | DefiniteIndexConflict(issue) => Err(issue)
  }
}

///|
/// Some Hosts need to await fresh authority before borrowing the original for
/// reconciliation. Other outcomes need no observation.
pub async fn[T, E] confirm_publication_store_commit_async(
  result : PublicationPublisherPhysicalCommit[T, E],
  confirm_attempt : async () -> Result[T, E],
) -> Result[T, E] {
  let confirm = if result is Unknown(_) {
    let observed = confirm_attempt()
    Some(() => observed)
  } else {
    None
  }
  confirm_publication_store_commit(result, confirm_attempt=confirm)
}

///|
/// A trusted Host callback port, not a new authorization or publication Owner.
/// Installation must use the Host's independent publisher authority; neither
/// SDK booleans nor Run/Source access implement authorize.
struct PublicationPublisherPort {
  request : PublicationContract
  attempt : PublicationContract
  store_authority_cid : String
  require_current : () -> Bool
  authorize : (PublicationPublisherAuthorization) -> Bool
  retains_effect_capture : Bool
}

///|
pub fn project_publication_request_context(
  request : PublicationContract,
) -> Result[PublicationRequestContext, PublicationPublisherIssue] {
  if request.name != "publication_request" {
    return Err(WrongContract)
  }
  guard contract_string(request, "namespace_id") is Some(namespace_id) &&
    contract_string(request, "authority_scope_cid") is Some(authority_scope_cid) &&
    contract_string(request, "run_definition_cid") is Some(run_definition_cid) &&
    contract_string(request, "publication_policy_cid")
    is Some(publication_policy_cid) &&
    contract_string(request, "publication_target_cid")
    is Some(publication_target_cid) else {
    return Err(ReferenceMismatch)
  }
  Ok({
    namespace_id,
    authority_scope_cid,
    run_definition_cid,
    publication_policy_cid,
    publication_target_cid,
    publication_request_cid: request.identity,
  })
}

///|
/// Original request timestamp for re-observing a committed occurrence.
pub fn publication_request_requested_at(
  request : PublicationContract,
) -> String? {
  if request.name != "publication_request" {
    return None
  }
  contract_string(request, "requested_at")
}

///|
pub fn install_publication_publisher_port(
  request : PublicationContract,
  attempt : PublicationContract,
  store_authority_cid : String,
  require_current : () -> Bool,
  authorize : (PublicationPublisherAuthorization) -> Bool,
) -> Result[PublicationPublisherPort, PublicationPublisherIssue] {
  let context = match project_publication_request_context(request) {
    Ok(context) => context
    Err(issue) => return Err(issue)
  }
  match check_publication_publisher_attempt(context, attempt) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !valid_contract_cid(store_authority_cid) {
    return Err(InvalidStore)
  }
  if !require_current() {
    return Err(NotCurrent)
  }
  Ok({
    request,
    attempt,
    store_authority_cid,
    require_current,
    authorize,
    retains_effect_capture: false,
  })
}

///|
/// Capturing Results for an Effect keeps private inputs across reopen, before
/// an Effect outcome can authorize publication of a public index.
pub fn PublicationPublisherPort::for_retained_effect_capture(
  self : Self,
) -> Self {
  { ..self, retains_effect_capture: true, }
}

///|
pub fn PublicationPublisherPort::reclaims_unpublished_results(
  self : Self,
) -> Bool {
  !self.retains_effect_capture
}

///|
fn check_publication_publisher_attempt(
  context : PublicationRequestContext,
  attempt : PublicationContract,
) -> Result[Unit, PublicationPublisherIssue] {
  if attempt.name != "publication_attempt" {
    return Err(WrongContract)
  }
  if contract_string(attempt, "publication_request_cid") !=
    Some(context.publication_request_cid) ||
    contract_string(attempt, "run_definition_cid") !=
    Some(context.run_definition_cid) {
    return Err(ReferenceMismatch)
  }
  Ok(())
}

///|
/// Authorize the original Request before reading its existing publication.
/// The observer supplies the admitted index and its actual stored Attempt
/// only after full chain validation. Failure or an uncertain read does not
/// enter the fresh attempt continuation.
pub fn[T, E] drive_publication_publisher_request(
  request : PublicationContract,
  store_authority_cid : String,
  require_current : () -> Bool,
  authorize : (PublicationPublisherAuthorization) -> Bool,
  denied : (PublicationPublisherIssue) -> E,
  observe_committed : () -> Result[
    (PublicationContract, PublicationContract, T)?,
    E,
  ],
  issue_attempt : () -> Result[PublicationContract, E],
  commit : (PublicationPublisherPort, PublicationContract) -> Result[T, E],
) -> Result[T, E] {
  if !valid_contract_cid(store_authority_cid) {
    return Err(denied(InvalidStore))
  }
  let authorized = publication_publisher_fact(request, Request, None).bind(fact => {
    authorize_publication_publisher_fact(require_current, authorize, fact)
  })
  match authorized {
    Err(issue) => return Err(denied(issue))
    Ok(_) => ()
  }
  match observe_committed() {
    Err(issue) => Err(issue)
    Ok(Some((attempt, index, completed))) => {
      if contract_string(index, "publication_attempt_cid") !=
        Some(attempt.identity) {
        return Err(denied(ReferenceMismatch))
      }
      let port = match
        install_publication_publisher_port(
          request, attempt, store_authority_cid, require_current, authorize,
        ) {
        Err(issue) => return Err(denied(issue))
        Ok(port) => port
      }
      port
      .check(
        request,
        attempt,
        store_authority_cid,
        ReturnCommitted,
        Some(index),
      )
      .map(_ => completed)
      .map_err(denied)
    }
    Ok(None) => {
      if !require_current() {
        return Err(denied(NotCurrent))
      }
      let attempt = match issue_attempt() {
        Ok(attempt) => attempt
        Err(issue) => return Err(issue)
      }
      let port = match
        install_publication_publisher_port(
          request, attempt, store_authority_cid, require_current, authorize,
        ) {
        Err(issue) => return Err(denied(issue))
        Ok(port) => port
      }
      commit(port, attempt)
    }
  }
}

///|
/// Inspect only scope before invoking the authority. Full-chain validation,
/// physical payload verification and Store commit still belong to their Owners.
fn publication_publisher_fact(
  request : PublicationContract,
  stage : PublicationPublisherStage,
  index : PublicationContract?,
) -> Result[PublicationPublisherAuthorization, PublicationPublisherIssue] {
  let context = match project_publication_request_context(request) {
    Ok(context) => context
    Err(issue) => return Err(issue)
  }
  let (stage_name, index_cid) = match (stage, index) {
    (Request, None) => ("request", None)
    (Commit, Some(index)) | (ReturnCommitted, Some(index)) => {
      if index.name != "public_index_entry" {
        return Err(WrongContract)
      }
      if contract_string(index, "namespace_id") != Some(context.namespace_id) ||
        contract_string(index, "authority_scope_cid") !=
        Some(context.authority_scope_cid) ||
        contract_string(index, "run_definition_cid") !=
        Some(context.run_definition_cid) ||
        contract_string(index, "publication_request_cid") !=
        Some(request.identity) {
        return Err(ReferenceMismatch)
      }
      (
        if stage == Commit {
          "commit"
        } else {
          "return_committed"
        },
        Some(index.identity),
      )
    }
    _ => return Err(ReferenceMismatch)
  }
  Ok({
    stage: stage_name,
    namespace_id: context.namespace_id,
    authority_scope_cid: context.authority_scope_cid,
    run_definition_cid: context.run_definition_cid,
    publication_request_cid: request.identity,
    public_index_entry_cid: index_cid,
  })
}

///|
fn PublicationPublisherPort::check_original(
  self : PublicationPublisherPort,
  request : PublicationContract,
  attempt : PublicationContract,
  store_authority_cid : String,
) -> Result[Unit, PublicationPublisherIssue] {
  if !physical_equal(self.request, request) ||
    !physical_equal(self.attempt, attempt) {
    return Err(ForeignRequest)
  }
  if self.store_authority_cid != store_authority_cid {
    return Err(InvalidStore)
  }
  Ok(())
}

///|
/// Re-evaluate every stage. A successful earlier callback never caches a grant.
/// Failure leaves the original attempt, Result and payload responsibility intact.
pub fn PublicationPublisherPort::check(
  self : PublicationPublisherPort,
  request : PublicationContract,
  attempt : PublicationContract,
  store_authority_cid : String,
  stage : PublicationPublisherStage,
  index : PublicationContract?,
) -> Result[Unit, PublicationPublisherIssue] {
  match self.check_original(request, attempt, store_authority_cid) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let fact = match publication_publisher_fact(request, stage, index) {
    Ok(fact) => fact
    Err(issue) => return Err(issue)
  }
  if stage == Commit {
    guard index is Some(index) &&
      contract_string(index, "publication_attempt_cid") ==
      Some(attempt.identity) else {
      return Err(ReferenceMismatch)
    }
  }
  authorize_publication_publisher_fact(
    self.require_current,
    self.authorize,
    fact,
  )
}

///|
fn authorize_publication_publisher_fact(
  require_current : () -> Bool,
  authorize : (PublicationPublisherAuthorization) -> Bool,
  fact : PublicationPublisherAuthorization,
) -> Result[Unit, PublicationPublisherIssue] {
  if !require_current() {
    return Err(NotCurrent)
  }
  let allowed = authorize(fact)
  if !require_current() {
    return Err(NotCurrent)
  }
  if allowed {
    Ok(())
  } else {
    Err(AccessDenied)
  }
}

///|
/// Authorize the actual stored occurrence after its full chain was checked.
/// A prior stored Attempt may differ from the currently proposed Attempt.
pub fn PublicationPublisherPort::check_observed_commit(
  self : Self,
  request : PublicationContract,
  attempt : PublicationContract,
  store_authority_cid : String,
  stored_attempt : PublicationContract,
  index : PublicationContract,
) -> Result[Unit, PublicationPublisherIssue] {
  if contract_string(index, "publication_attempt_cid") !=
    Some(stored_attempt.identity) {
    return Err(ReferenceMismatch)
  }
  let context = match project_publication_request_context(request) {
    Ok(context) => context
    Err(issue) => return Err(issue)
  }
  match check_publication_publisher_attempt(context, stored_attempt) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.check(
    request,
    attempt,
    store_authority_cid,
    ReturnCommitted,
    Some(index),
  )
}

///|
/// Admit the retained result of the original physical call. Only a definite
/// index conflict allows the caller to enter its existing bounded lookup.
/// This check does not acknowledge a commit or replace ReturnCommitted
/// authorization on the actual stored Attempt and Index.
pub fn[T, E] PublicationPublisherPort::admit_physical_commit_result(
  self : Self,
  request : PublicationContract,
  attempt : PublicationContract,
  store_authority_cid : String,
  result : PublicationPublisherPhysicalCommit[T, E],
) -> Result[PublicationPublisherPhysicalCommit[T, E], PublicationPublisherIssue] {
  match self.check_original(request, attempt, store_authority_cid) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if result is DefiniteIndexConflict(_) && !(self.require_current)() {
    return Err(NotCurrent)
  }
  Ok(result)
}

///|
/// Drive one Store commit inside the original Journal fence. Only a definite
/// physical index conflict enters one retained observation. Other failures
/// retain their original physical cause and custody.
pub fn[T, E] PublicationPublisherPort::drive_commit(
  self : Self,
  request : PublicationContract,
  attempt : PublicationContract,
  store_authority_cid : String,
  index : PublicationContract,
  denied : (PublicationPublisherIssue) -> E,
  commit : () -> PublicationPublisherPhysicalCommit[T, E],
  observe_committed : () -> Result[
    (PublicationContract, PublicationContract, T)?,
    E,
  ],
) -> Result[T, E] {
  match self.check(request, attempt, store_authority_cid, Commit, Some(index)) {
    Ok(_) => ()
    Err(issue) => return Err(denied(issue))
  }
  let result = match
    self.admit_physical_commit_result(
      request,
      attempt,
      store_authority_cid,
      commit(),
    ) {
    Ok(result) => result
    Err(issue) => return Err(denied(issue))
  }
  guard result is DefiniteIndexConflict(conflict) else {
    return confirm_publication_store_commit(result)
  }
  match observe_committed() {
    Err(issue) => Err(issue)
    Ok(None) => Err(conflict)
    Ok(Some((stored_attempt, confirmed, result))) =>
      self
      .check_observed_commit(
        request, attempt, store_authority_cid, stored_attempt, confirmed,
      )
      .map(_ => result)
      .map_err(denied)
  }
}
