///|
/// One public observation, including its internal revisions. Only the caller
/// holding the original operation can establish the current Account and scope.
struct LocalReadAdmission {
  memo : AccountDecisionMemo
  subject_cid : String
  context_cid : String
  tuples : Array[AccessTuple]
  requests : Array[DecisionRequest]
  mut answered : Int32
}

///|
/// Collect the actual tuples before any application callback. A scoped
/// installation may qualify for its separate original Result role, but a
/// missing named entry never becomes an explicit named permission.
pub fn AccountDecisionMemo::prepare_local_read(
  self : Self,
  principal : String,
  connection : String,
  subject_cid : String,
  context_cid : String,
  answering_authorities : Array[String],
  run~ : Bool,
  result_name~ : String?,
  installed_original_result~ : Bool = false,
) -> LocalReadAdmission? {
  if !valid_cid(subject_cid) ||
    !valid_cid(context_cid) ||
    (!run && result_name is None) ||
    result_name == Some("") {
    return None
  }
  let tuples = []
  let requests = []
  let resources = if run { ["run"] } else { [] }
  if result_name is Some(name) {
    resources.push("result/" + name)
  }
  for resource in resources {
    let tuple : AccessTuple = {
      principal,
      connection,
      resource,
      operation: "read",
    }
    match self.evaluate(tuple) {
      Allow(_) => ()
      Deny(NoMatch) if installed_original_result &&
        resource != "run" &&
        self.local_result_read_authority_resource(tuple, true) is Some(_) => ()
      Deny(_) => return None
      Delegate(matched) => {
        guard prepare_decision_request(
            matched,
            configuration_cid=self.account.configuration_cid,
            boundary=Transfer,
            subject_cid~,
            context_cid~,
            answering_authorities~,
          )
          is Ok(request) else {
          return None
        }
        requests.push(request)
      }
    }
    tuples.push(tuple)
  }
  Some({ memo: self, subject_cid, context_cid, tuples, requests, answered: 0, })
}

///|
pub fn LocalReadAdmission::matches(
  self : Self,
  account : AdmittedAccountConfiguration,
  subject_cid : String,
  context_cid : String,
) -> Bool {
  self.subject_cid == subject_cid &&
  self.context_cid == context_cid &&
  self.memo.account.account_id == account.account_id &&
  self.memo.account.configuration_cid == account.configuration_cid
}

///|
pub fn LocalReadAdmission::pending(self : Self) -> DecisionRequest? {
  self.requests.get(self.answered)
}

///|
/// A read can consume only an immediate permit. In particular a deferral
/// never creates a Checkpoint, a claim or a reusable dispatch permission.
pub fn LocalReadAdmission::receive(
  self : Self,
  current : AdmittedAccountConfiguration,
  answer : HostAnswer,
) -> Bool {
  guard self.pending() is Some(request) &&
    self.matches(current, self.subject_cid, self.context_cid) &&
    admit_host_answer(request, answer)
    is Ok(AuthorizedForDispatch(HostPermit(_, _, []))) else {
    self.answered = -1
    return false
  }
  self.answered += 1
  true
}

///|
pub fn LocalReadAdmission::permits(
  self : Self,
  current : AdmittedAccountConfiguration,
  tuple : AccessTuple,
  subject_cid : String,
  context_cid : String,
) -> Bool {
  self.answered == self.requests.length() &&
  self.matches(current, subject_cid, context_cid) &&
  self.tuples.contains(tuple) &&
  !(self.memo.evaluate(tuple) is Deny(_))
}

///|
/// Authorize one observation using either its original admission or the
/// current Account decision. An existing admission must match the exact
/// subject, context and tuple. Only reads without one evaluate the direct decision.
pub fn local_read_permitted(
  current : AdmittedAccountConfiguration,
  tuple : AccessTuple,
  admission : (LocalReadAdmission, String, String)?,
  evaluate~ : (AdmittedAccountConfiguration, AccessTuple) -> AccountOutcome = evaluate_account,
) -> Bool {
  match admission {
    Some((read, subject, context)) =>
      read.permits(current, tuple, subject, context)
    None => evaluate(current, tuple) is Allow(_)
  }
}

///|
/// Keep the original installed role independent from the named decision.
pub fn LocalReadAdmission::result_read_resource(
  self : Self,
  current : AdmittedAccountConfiguration,
  tuple : AccessTuple,
  subject_cid : String,
  context_cid : String,
  installed_original_result : Bool,
) -> String? {
  guard self.answered == self.requests.length() &&
    self.matches(current, subject_cid, context_cid) &&
    self.tuples.contains(tuple) else {
    return None
  }
  project_local_result_read_authority(
    current,
    tuple,
    installed_original_result,
    value => self.memo.evaluate(value),
    accepted=true,
  )
}

///|
pub fn LocalReadAdmission::complete(self : Self) -> Bool {
  self.answered == self.requests.length()
}
