///|
#external
pub type NodeConfiguredSourceDecision

///|
#external
priv type NodeHostDecisionValue

///|
extern "js" fn NodeConfiguredSourceDecision::supplied(self : Self) -> Bool = "port => typeof port?.invoke === 'function' && typeof port?.cancelled === 'function'"

///|
extern "js" fn NodeConfiguredSourceDecision::cancelled(self : Self) -> Bool = "port => port.cancelled()"

///|
extern "js" fn NodeConfiguredSourceDecision::invoke(
  self : Self,
  view : String,
  project : (NodeHostDecisionValue) -> @authorization.HostAnswer,
) -> @js_async.Promise[@authorization.HostAnswer] =
  #| async (port, wire, project) => {
  #|   const view = JSON.parse(wire);
  #|   Object.freeze(view.tuple);
  #|   Object.freeze(view.subject);
  #|   Object.freeze(view.answeringAuthorities);
  #|   Object.freeze(view.requiredClaims);
  #|   return project(await port.invoke(Object.freeze(view)));
  #| }

///|
extern "js" fn NodeHostDecisionValue::record(self : Self) -> Bool = "value => value !== null && typeof value === 'object'"

///|
extern "js" fn NodeHostDecisionValue::field(self : Self, name : String) -> Self = "(value, name) => value[name]"

///|
extern "js" fn NodeHostDecisionValue::text(self : Self) -> String? = "value => typeof value === 'string' ? value : undefined"

///|
extern "js" fn NodeHostDecisionValue::omitted(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeHostDecisionValue::nullish(self : Self) -> Bool = "value => value === null || value === undefined"

///|
extern "js" fn NodeHostDecisionValue::array(
  self : Self,
) -> FixedArray[NodeHostDecisionValue]? = "value => Array.isArray(value) ? value : undefined"

///|
extern "js" fn node_host_decision_failure(
  cause : @publication_js.JsDeliveryValue,
) -> String =
  #| cause => {
  #|   try { return String(cause?.code ?? cause?.message ?? 'adapter_error'); }
  #|   catch { return 'unavailable'; }
  #| }

///|
/// Preserve the existing callback CID's ECMAScript spelling for string leaves.
extern "js" fn quote_host_decision_text(value : String) -> String = "value => JSON.stringify(value)"

///|
let node_host_decision_subject_fields : FixedArray[String] = [
  "account_id", "configuration_cid", "entry_id", "principal", "connection", "resource",
  "operation", "boundary", "subject_cid", "context_cid",
]

///|
fn node_host_decision_subject_cid(
  subject : @authorization.DecisionSubject,
) -> String {
  guard authorization_subject_json(subject) is Object(original) else {
    abort("invalid original decision subject")
  }
  let keys = Array::from_fixed_array(node_host_decision_subject_fields)
  keys.sort_by(@canonical_value.compare_utf16)
  let fields = keys.map(name => {
    guard original.get(name) is Some(String(text)) else {
      abort("missing original decision subject field")
    }
    quote_host_decision_text(name) + ":" + quote_host_decision_text(text)
  })
  "sha256:" + @sha.hex(@utf8.encode("{" + fields.join(",") + "}"))
}

///|
fn node_host_decision_view(
  request : @authorization.DecisionRequest,
  binding : String,
) -> String {
  let subject = request.subject()
  let tuple = subject.tuple
  Json::object({
    "boundary": Json::string(authorization_boundary_token(subject.boundary)),
    "tuple": Json::object({
      "principal": Json::string(tuple.principal),
      "connection": Json::string(tuple.connection),
      "resource": Json::string(tuple.resource),
      "operation": Json::string(tuple.operation),
    }),
    "subject": authorization_subject_json(subject),
    "subjectArtifactCid": Json::string(subject.subject_cid),
    "decisionSubjectCid": Json::string(binding),
    "answeringAuthorities": authorization_strings(
      request.answering_authorities(),
    ),
    "requiredClaims": authorization_strings(request.required_claims()),
  }).stringify()
}

///|
fn node_host_answer_text(value : NodeHostDecisionValue) -> String? {
  guard value.text() is Some(text) && !text.is_empty() && text.length() <= 512 else {
    return None
  }
  Some(text)
}

///|
fn node_host_answer_subject(
  value : NodeHostDecisionValue,
) -> @authorization.DecisionSubject? {
  guard value.record() else { return None }
  let fields = []
  for name in node_host_decision_subject_fields {
    guard value.field(name).text() is Some(text) else { return None }
    fields.push(text)
  }
  authorization_subject_from(fields)
}

///|
fn node_host_answer_claims(value : NodeHostDecisionValue) -> Array[String]? {
  if value.nullish() {
    return Some([])
  }
  guard value.array() is Some(items) else { return None }
  let claims = []
  for item in items {
    guard node_host_answer_text(item) is Some(text) else { return None }
    claims.push(text)
  }
  Some(claims)
}

///|
fn read_node_host_answer(
  value : NodeHostDecisionValue,
  artifact_cid : String,
  decision_cid : String,
) -> @authorization.HostAnswer {
  let malformed : @authorization.HostAnswer = Failure(MalformedAnswer)
  guard value.record() && value.field("decision").text() is Some(kind) else {
    return malformed
  }
  match kind {
    "unavailable" => return Failure(Unavailable)
    "permit" | "reject" | "defer" => ()
    _ => return malformed
  }
  guard node_host_answer_subject(value.field("subject")) is Some(subject) else {
    return malformed
  }
  if kind == "defer" {
    return Defer(subject)
  }
  guard node_host_answer_text(value.field("authority")) is Some(authority) else {
    return malformed
  }
  let claims = value.field("claims")
  let claims = if kind == "permit" {
    guard node_host_answer_claims(claims) is Some(original) else {
      return malformed
    }
    original
  } else {
    []
  }
  let echoed_artifact = value.field("subjectArtifactCid")
  let echoed_decision = value.field("decisionSubjectCid")
  if (
      !echoed_artifact.omitted() && echoed_artifact.text() != Some(artifact_cid)
    ) ||
    (!echoed_decision.omitted() && echoed_decision.text() != Some(decision_cid)) {
    return malformed
  }
  let binding : @authorization.AnswerBinding = { subject, authority, }
  if kind == "permit" {
    Permit(binding, claims)
  } else {
    Reject(binding)
  }
}

///|
/// Evaluate the callback only for its original DecisionRequest. Cancellation
/// fences both entry and the returned answer before the Host admits it.
fn NodeConfiguredSourceDecision::host_answer(
  self : Self,
) -> @installed_host.NativeLocalSourceHostAnswer? {
  if !self.supplied() {
    return None
  }
  let answer : @installed_host.NativeLocalSourceHostAnswer = request => {
    let subject = request.subject()
    if self.cancelled() {
      return @authorization.Failure(Unavailable)
    }
    match subject.boundary {
      Acquisition | Activation | EffectCommit | Transfer => ()
      Preparation => return @authorization.Failure(Unavailable)
    }
    let binding = node_host_decision_subject_cid(subject)
    let view = node_host_decision_view(request, binding)
    let observed = @publication_js.observe_js_operation(() => {
      self.invoke(view, value => {
        read_node_host_answer(value, subject.subject_cid, binding)
      })
    })
    if self.cancelled() {
      return @authorization.Failure(Unavailable)
    }
    match observed {
      Ok(answer) => answer
      Err(cause) =>
        @authorization.Failure(
          match node_host_decision_failure(cause) {
            "timeout" => Timeout
            "unavailable" => Unavailable
            "malformed_answer" => MalformedAnswer
            detail => AdapterError(detail)
          },
        )
    }
  }
  Some(answer)
}
