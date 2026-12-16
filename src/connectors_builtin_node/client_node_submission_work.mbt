///|
#external
pub type NodeSubmissionRequest

///|
#external
pub type NodeSubmissionWorkPorts

///|
#external
pub type NodeSubmissionWorkIndex

///|
extern "js" fn node_submission_work_index() -> NodeSubmissionWorkIndex = "() => new WeakMap()"

///|
extern "js" fn node_submission_work_get(
  index : NodeSubmissionWorkIndex,
  key : NodeSubmissionRequest,
  some : (ClientNodeSubmissionWork) -> ClientNodeSubmissionWork?,
  none : () -> ClientNodeSubmissionWork?,
) -> ClientNodeSubmissionWork? =
  #|(index, key, some, none) => {
  #|  const work = index.get(key);
  #|  return work === undefined ? none() : some(work);
  #|}

///|
extern "js" fn node_submission_work_set(
  index : NodeSubmissionWorkIndex,
  key : NodeSubmissionRequest,
  work : ClientNodeSubmissionWork,
) -> Unit = "(index, key, work) => { index.set(key, work); }"

///|
extern "js" fn node_submission_has_attempt(
  request : NodeSubmissionRequest,
) -> Bool = "request => 'attemptRef' in request"

///|
extern "js" fn node_submission_operation_missing(
  operation : NodeRunRequestPromise,
) -> Bool = "operation => operation === undefined"

///|
extern "js" fn node_submission_after_operation(
  operation : NodeRunRequestPromise,
  release : () -> Unit,
) -> Unit = "(operation, release) => { void operation.then(release, release).catch(() => {}); }"

///|
pub struct ClientNodeSubmissionFunding {
  close : () -> Unit
  mut open : Bool
  decisions : Array[() -> Unit]
  mut operation : NodeRunRequestPromise?
  mut preparation_current : (() -> Unit)?
  priv mut values_admission : NodeValuesSubmissionAdmission
}

///|
priv enum NodeValuesSubmissionAdmission {
  LiveAccount
  ReuseWhenAdmitted
  AdmittedValues
  ValuesPublicationRefused
}

///|
pub struct ClientNodeSubmissionWork {
  request : NodeSubmissionRequest
  ports : NodeSubmissionWorkPorts
  funding : ClientNodeSubmissionFunding
}

///|
#export_name("clientNodeSubmissionWorkIndexOpen")
pub fn client_node_submission_work_index_open() -> NodeSubmissionWorkIndex {
  node_submission_work_index()
}

///|
#export_name("clientNodeSubmissionFundingOpen")
pub fn client_node_submission_funding_open(
  close : () -> Unit,
) -> ClientNodeSubmissionFunding {
  {
    close,
    open: true,
    decisions: [],
    operation: None,
    preparation_current: None,
    values_admission: LiveAccount,
  }
}

///|
#export_name("clientNodeSubmissionWorkRegister")
pub fn client_node_submission_work_register(
  index : NodeSubmissionWorkIndex,
  request : NodeSubmissionRequest,
  ports : NodeSubmissionWorkPorts,
  funding : ClientNodeSubmissionFunding,
) -> Unit {
  node_submission_work_set(index, request, { request, ports, funding, })
}

///|
fn NodeSubmissionWorkIndex::get(
  self : Self,
  key : NodeSubmissionRequest,
) -> ClientNodeSubmissionWork? {
  node_submission_work_get(self, key, work => Some(work), () => None)
}

///|
#export_name("clientNodeSubmissionWorkLookup")
pub fn client_node_submission_work_lookup(
  index : NodeSubmissionWorkIndex,
  request : NodeSubmissionRequest,
) -> ClientNodeSubmissionWork? {
  index.get(request)
}

///|
#export_name("clientNodeSubmissionWorkPorts")
pub fn client_node_submission_work_ports(
  work : ClientNodeSubmissionWork,
) -> NodeSubmissionWorkPorts {
  work.ports
}

///|
#export_name("clientNodeSubmissionWorkBind")
pub fn client_node_submission_work_bind(
  index : NodeSubmissionWorkIndex,
  work : ClientNodeSubmissionWork,
  derived : NodeSubmissionRequest,
  bind_source : () -> Unit,
) -> Bool {
  if node_submission_has_attempt(work.request) {
    bind_source()
  }
  if index.get(derived) is Some(previous) && !physical_equal(previous, work) {
    return false
  }
  node_submission_work_set(index, derived, work)
  true
}

///|
#export_name("clientNodeSubmissionWorkCurrent")
pub fn client_node_submission_work_current(
  work : ClientNodeSubmissionWork,
  check_account : () -> Bool,
) -> Bool {
  match work.funding.preparation_current {
    Some(check) => {
      check()
      true
    }
    None =>
      match work.funding.values_admission {
        AdmittedValues | ValuesPublicationRefused => true
        ReuseWhenAdmitted => {
          if !check_account() {
            return false
          }
          work.funding.values_admission = AdmittedValues
          true
        }
        LiveAccount =>
          !node_submission_has_attempt(work.request) || check_account()
      }
  }
}

///|
#export_name("clientNodeSubmissionWorkSelectValuesAdmission")
pub fn client_node_submission_work_select_values_admission(
  work : ClientNodeSubmissionWork,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  prepared : @publication_host.PreparedClientProgram,
  intent : @publication_host.ClientSubmittedIntent,
  retained : Bool,
  observed_account : Bool,
) -> Unit {
  if work.funding.values_admission is LiveAccount &&
    work.funding.preparation_current is None &&
    !retained &&
    node_submission_has_attempt(work.request) &&
    policy.can_reuse_values_submission() &&
    @publication_host.client_submitted_intent_execution_profile(intent)
    is Normal &&
    !@publication_host.client_submitted_intent_requests_read_only(intent) &&
    prepared.is_source_free_values_publication() {
    work.funding.values_admission = if observed_account {
      AdmittedValues
    } else {
      ReuseWhenAdmitted
    }
  }
}

///|
#export_name("clientNodeSubmissionWorkValuesAdmissionCommitted")
pub fn client_node_submission_work_values_admission_committed(
  work : ClientNodeSubmissionWork,
) -> Unit {
  // A grant observed before the admission Write cannot authorize its return
  // or the physical start. The next currentness check must read the Account.
  if work.funding.values_admission is AdmittedValues {
    work.funding.values_admission = ReuseWhenAdmitted
  }
}

///|
#export_name("clientNodeSubmissionWorkValuesAdmitted")
pub fn client_node_submission_work_values_admitted(
  work : ClientNodeSubmissionWork,
) -> Bool {
  work.funding.preparation_current is None &&
  work.funding.values_admission is (AdmittedValues | ValuesPublicationRefused)
}

///|
#export_name("clientNodeSubmissionWorkPublicationAccountCurrent")
pub fn client_node_submission_work_publication_account_current(
  work : ClientNodeSubmissionWork,
  check_account : () -> Bool,
) -> Bool {
  if !client_node_submission_work_values_admitted(work) {
    return true
  }
  if client_node_submission_work_publication_refused(work) {
    return false
  }
  if check_account() {
    return true
  }
  work.funding.values_admission = ValuesPublicationRefused
  false
}

///|
#export_name("clientNodeSubmissionWorkPublicationRefused")
pub fn client_node_submission_work_publication_refused(
  work : ClientNodeSubmissionWork,
) -> Bool {
  work.funding.values_admission is ValuesPublicationRefused
}

///|
#export_name("clientNodeSubmissionWorkRetainDecision")
pub fn client_node_submission_work_retain_decision(
  work : ClientNodeSubmissionWork,
  close : () -> Unit,
) -> Unit {
  work.funding.decisions.push(close)
}

///|
#export_name("clientNodeSubmissionWorkPreparationCurrent")
pub fn client_node_submission_work_preparation_current(
  work : ClientNodeSubmissionWork,
  check : () -> Unit,
) -> Unit {
  work.funding.preparation_current = Some(check)
}

///|
#export_name("clientNodeSubmissionWorkTrack")
pub fn client_node_submission_work_track(
  work : ClientNodeSubmissionWork,
  operation : NodeRunRequestPromise,
) -> Unit {
  work.funding.operation = if node_submission_operation_missing(operation) {
    None
  } else {
    Some(operation)
  }
}

///|
#export_name("clientNodeSubmissionWorkRelease")
pub fn client_node_submission_work_release(
  work : ClientNodeSubmissionWork,
  close : (() -> Unit, () -> Unit) -> Unit,
) -> Unit {
  work.funding.release(close)
}

///|
fn ClientNodeSubmissionFunding::release(
  self : Self,
  close : (() -> Unit, () -> Unit) -> Unit,
) -> Unit {
  if self.open {
    self.open = false
    close(
      () => {
        for decision in self.decisions {
          decision()
        }
      },
      self.close,
    )
  }
}

///|
#export_name("clientNodeSubmissionFundingReturn")
pub fn client_node_submission_funding_return(
  funding : ClientNodeSubmissionFunding,
  close : (() -> Unit, () -> Unit) -> Unit,
) -> Unit {
  match funding.operation {
    Some(operation) =>
      node_submission_after_operation(operation, () => funding.release(close))
    None => funding.release(close)
  }
}

///|
#external
pub type NodeSubmissionAuthorizationGate

///|
#external
pub type NodeSubmissionAuthorizationDecision

///|
#external
pub type NodeSubmissionAuthorizationProblem

///|
pub(all) struct NodeSubmissionAuthorizationPorts {
  supports_debug : () -> Bool
  work : () -> ClientNodeSubmissionWork
  prepared_kind : () -> String
  effect_original : () -> @publication_host.ClientRequestIdentity?
  values_original : () -> @publication_host.ClientRequestIdentity?
  open_gate : () -> @js_async.Promise[NodeSubmissionAuthorizationGate]
  subject : (@publication_host.ClientRequestIdentity) -> String
  authorize : (
    ClientNodeSubmissionWork,
    NodeSubmissionAuthorizationGate,
    String,
  ) -> @js_async.Promise[NodeSubmissionAuthorizationDecision]
  refusal_code : (NodeSubmissionAuthorizationDecision) -> NodeRunRequestValue
}

///|
extern "js" fn node_submission_authorization_dispatch(
  decision : NodeSubmissionAuthorizationDecision,
) -> Bool = "decision => decision.action === 'dispatch'"

///|
extern "js" fn node_submission_authorization_close(
  gate : NodeSubmissionAuthorizationGate,
) -> () -> Unit = "gate => gate.close"

///|
extern "js" fn node_submission_authorization_release_decisions(
  gate : NodeSubmissionAuthorizationGate,
) -> Unit = "gate => { gate.releaseSettledDecisions(); }"

///|
extern "js" fn node_submission_authorization_check_account(
  gate : NodeSubmissionAuthorizationGate,
  decision : NodeSubmissionAuthorizationDecision,
) -> Unit = "(gate, decision) => { gate.assertAccountCurrent(decision); }"

///|
extern "js" fn no_submission_authorization_problem() -> NodeSubmissionAuthorizationProblem = "() => undefined"

///|
extern "js" fn node_submission_authorization_problem(
  code : String,
) -> NodeSubmissionAuthorizationProblem = "code => ({code, classification: 'operation_failed'})"

///|
fn submission_authorization_code(value : NodeRunRequestValue) -> String = "%identity"

///|
extern "js" fn reject_submission_authorization(
  cause : @node_journal.HostError,
) -> NodeSubmissionAuthorizationProblem = "cause => Promise.reject(cause)"

///|
priv suberror NodeSubmissionAuthorizationFailure {
  NodeSubmissionAuthorizationHostFailure(@node_journal.HostError)
}

///|
fn[T] submission_authorization_step(
  action : () -> T,
) -> T raise NodeSubmissionAuthorizationFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeSubmissionAuthorizationHostFailure(cause)
  }
}

///|
#export_name("clientNodeAuthorizePreparedSubmission")
pub fn client_node_authorize_prepared_submission(
  intent : @publication_host.ClientSubmittedIntent,
  debug_enabled : Bool,
  has_decider : Bool,
  model_preparation_before_write : Bool,
  ports : NodeSubmissionAuthorizationPorts,
) -> @js_async.Promise[NodeSubmissionAuthorizationProblem] {
  @js_async.Promise::from_async(() => {
    try {
      if @publication_host.client_submitted_intent_execution_profile(intent)
        is @publication_host.Debug {
        if !debug_enabled {
          return node_submission_authorization_problem(
            "ClientExecutionProfileUnsupported",
          )
        }
        if !submission_authorization_step(ports.supports_debug) {
          return node_submission_authorization_problem(
            "ClientProgramUnsupported",
          )
        }
      }
      if !has_decider && !model_preparation_before_write {
        return no_submission_authorization_problem()
      }
      let work = submission_authorization_step(ports.work)
      let original = if submission_authorization_step(ports.prepared_kind) ==
        "effectful" {
        submission_authorization_step(ports.effect_original)
      } else {
        submission_authorization_step(ports.values_original)
      }
      guard original is Some(original) else {
        return reject_submission_authorization(
          @node_journal.coded_error("ClientProgramNeedsInputs"),
        )
      }
      let unavailable = @node_journal.coded_error(
        "ACTQL_E_DELEGATION_UNAVAILABLE",
      )
      let gate = match
        @node_journal.await_value(ports.open_gate, cause => cause, unavailable) {
        Ok(gate) => gate
        Err(cause) => return reject_submission_authorization(cause)
      }
      client_node_submission_work_retain_decision(
        work,
        node_submission_authorization_close(gate),
      )
      let subject = submission_authorization_step(() => {
        (ports.subject)(original)
      })
      let decision = @node_journal.await_value(
        () => (ports.authorize)(work, gate, subject),
        cause => cause,
        unavailable,
      )
      // Keep the original decision for live Account checks and release its
      // completed cache before returning either the permit or the refusal.
      submission_authorization_step(() => {
        node_submission_authorization_release_decisions(gate)
      })
      let decision = match decision {
        Ok(decision) => decision
        Err(cause) => return reject_submission_authorization(cause)
      }
      if !node_submission_authorization_dispatch(decision) {
        let code = submission_authorization_step(() => {
          (ports.refusal_code)(decision)
        })
        return node_submission_authorization_problem(
          if node_run_request_missing(code) {
            "ACTQL_E_DELEGATION_UNAVAILABLE"
          } else {
            submission_authorization_code(code)
          },
        )
      }
      client_node_submission_work_preparation_current(work, () => {
        node_submission_authorization_check_account(gate, decision)
      })
      no_submission_authorization_problem()
    } catch {
      NodeSubmissionAuthorizationHostFailure(cause) =>
        reject_submission_authorization(cause)
      _ =>
        reject_submission_authorization(
          @node_journal.coded_error("ACTQL_E_DELEGATION_UNAVAILABLE"),
        )
    }
  })
}
