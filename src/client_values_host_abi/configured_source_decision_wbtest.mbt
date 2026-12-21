///|
extern "js" fn source_decision_test_callback(
  invoke : (
    String,
    (String, FixedArray[String], String, FixedArray[String], String) -> Unit,
  ) -> @js_async.Promise[Bool],
) -> NodeConfiguredSourceDecision = "invoke => invoke"

///|
async test "configured Source callback transports the shared DecisionRequest and returns a typed answer" {
  let account = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"source","entries":[{"entry_id":"read","outcome":"delegate","principal":{"any_of":["operator"]},"connection":{"any_of":["remote"]},"resource":{"any_of":["connector://crm/main/r#v"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let tuple : @authorization.AccessTuple = {
    principal: "operator",
    connection: "remote",
    resource: "connector://crm/main/r#v",
    operation: "read",
  }
  guard @authorization.evaluate_account(account, tuple) is Delegate(matched) else {
    fail("expected original delegated Source read")
  }
  let request = @authorization.prepare_decision_request(
    matched,
    configuration_cid=account.configuration_cid(),
    boundary=Acquisition,
    subject_cid="sha256:" + "a".repeat(64),
    context_cid="sha256:" + "b".repeat(64),
    answering_authorities=["host-policy"],
  ).unwrap()
  let projected = Ref("")
  let port = source_decision_test_callback((wire, receive) => {
      projected.val = wire
      let fields = authorization_subject_json(request.subject())
      guard fields is Object(fields) else {
        abort("expected original decision subject")
      }
      let subject = [
        "account_id", "configuration_cid", "entry_id", "principal", "connection",
        "resource", "operation", "boundary", "subject_cid", "context_cid",
      ].map(field => {
        guard fields.get(field) is Some(String(value)) else {
          abort("missing decision subject")
        }
        value
      })
      receive("permit", FixedArray::from_array(subject), "host-policy", [], "")
      @js_async.Promise::from_async(() => true)
    })
    .host_answer()
    .unwrap()
  let answer = port(request)
  guard @json.parse(projected.val) is Object(view) else {
    fail("expected a decision view")
  }
  assert_eq(
    view.get("subject"),
    Some(authorization_subject_json(request.subject())),
  )
  assert_eq(
    view.get("answering_authorities"),
    Some(Json::array([Json::string("host-policy")])),
  )
  assert_true(
    @authorization.admit_host_answer(request, answer)
    is Ok(AuthorizedForDispatch(HostPermit(_, "host-policy", _))),
  )
  let empty = source_decision_test_callback((_, _) => {
      @js_async.Promise::from_async(() => true)
    })
    .host_answer()
    .unwrap()
  assert_true(empty(request) is Failure(MalformedAnswer))
}
