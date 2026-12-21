///|
#external
pub type NodeConfiguredSourceDecision

///|
extern "js" fn NodeConfiguredSourceDecision::supplied(self : Self) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn NodeConfiguredSourceDecision::invoke(
  self : Self,
  request : String,
  receive : (String, FixedArray[String], String, FixedArray[String], String) -> Unit,
) -> @js_async.Promise[Bool] = "(decide, request, receive) => decide(request, receive)"

///|
// The submitted callback transports plain answers. Only the shared Host can
// admit one against its original scoped DecisionRequest and current Account.
fn NodeConfiguredSourceDecision::host_answer(
  self : Self,
) -> @installed_host.NativeLocalSourceHostAnswer? {
  if !self.supplied() {
    return None
  }
  let answer : @installed_host.NativeLocalSourceHostAnswer = request => {
    let wire = execution_authorization_request_json({
      request: Some(request),
      issue: "",
    })
    let answer : Ref[@authorization.HostAnswer?] = Ref(None)
    let receive = (kind, subject, authority, claims, failure) => {
      if answer.val is None {
        answer.val = Some(
          authorization_host_answer(
            kind,
            Array::from_fixed_array(subject),
            authority,
            Array::from_fixed_array(claims),
            failure,
          ),
        )
      } else {
        answer.val = Some(@authorization.Failure(MalformedAnswer))
      }
    }
    match
      @publication_js.observe_js_operation(() => self.invoke(wire, receive)) {
      Ok(true) => answer.val.unwrap_or(@authorization.Failure(MalformedAnswer))
      _ => @authorization.Failure(Unavailable)
    }
  }
  Some(answer)
}
