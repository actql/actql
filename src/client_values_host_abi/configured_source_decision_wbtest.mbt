///|
extern "js" fn source_decision_test_callback(
  invoke : (String) -> @js_async.Promise[NodeHostDecisionValue],
  cancelled : () -> Bool,
) -> NodeConfiguredSourceDecision =
  #| (invoke, cancelled) => ({
  #|   invoke(view) {
  #|     if (!Object.isFrozen(view) || !Object.isFrozen(view.subject) ||
  #|         !Object.isFrozen(view.tuple) ||
  #|         !Object.isFrozen(view.answeringAuthorities) ||
  #|         !Object.isFrozen(view.requiredClaims)) throw new Error('mutable decision view');
  #|     return invoke(JSON.stringify(view));
  #|   },
  #|   cancelled
  #| })

///|
extern "js" fn source_decision_test_value(
  wire : String,
) -> NodeHostDecisionValue = "wire => JSON.parse(wire)"

///|
extern "js" fn source_decision_test_refusal() -> @js_async.Promise[
  NodeHostDecisionValue,
] = "() => Promise.reject(Object.assign(new Error('decision failed'), {code: 'DecisionUnavailable'}))"

///|
extern "js" fn source_decision_test_legacy_cid(
  view : String,
) -> @js_async.Promise[String] =
  #| async wire => {
  #|   const subject = JSON.parse(wire).subject;
  #|   const body = '{' + Object.keys(subject).sort().map(key =>
  #|     JSON.stringify(key) + ':' + JSON.stringify(subject[key])).join(',') + '}';
  #|   const {createHash} = await import('node:crypto');
  #|   return 'sha256:' + createHash('sha256').update(body).digest('hex');
  #| }

///|
fn source_decision_test_request(
  boundary~ : @authorization.DecisionBoundary = Acquisition,
) -> @authorization.DecisionRequest raise Error {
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
  @authorization.prepare_decision_request(
    matched,
    configuration_cid=account.configuration_cid(),
    boundary~,
    subject_cid="sha256:" + "a".repeat(64),
    context_cid="sha256:" + "b".repeat(64),
    answering_authorities=["host-policy"],
  ).unwrap()
}

///|
fn source_decision_test_permit(
  request : @authorization.DecisionRequest,
  artifact_override~ : String? = None,
) -> NodeHostDecisionValue {
  source_decision_test_value(
    Json::object({
      "decision": Json::string("permit"),
      "subject": authorization_subject_json(request.subject()),
      "authority": Json::string("host-policy"),
      "subjectArtifactCid": Json::string(
        artifact_override.unwrap_or(request.subject().subject_cid),
      ),
      "decisionSubjectCid": Json::string(
        node_host_decision_subject_cid(request.subject()),
      ),
    }).stringify(),
  )
}

///|
async test "configured Source lends the original decision view and admits a typed callback answer" {
  let request = source_decision_test_request()
  let projected = Ref("")
  let port = source_decision_test_callback(
      wire => {
        projected.val = wire
        @js_async.Promise::from_async(() => source_decision_test_permit(request))
      },
      () => false,
    )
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
    view.get("decisionSubjectCid"),
    Some(Json::string(source_decision_test_legacy_cid(projected.val).wait())),
  )
  assert_eq(
    view.get("tuple"),
    Some(
      Json::object({
        "principal": Json::string("operator"),
        "connection": Json::string("remote"),
        "resource": Json::string("connector://crm/main/r#v"),
        "operation": Json::string("read"),
      }),
    ),
  )
  assert_eq(
    view.get("subjectArtifactCid"),
    Some(Json::string(request.subject().subject_cid)),
  )
  assert_eq(
    view.get("answeringAuthorities"),
    Some(Json::array([Json::string("host-policy")])),
  )
  assert_true(
    @authorization.admit_host_answer(request, answer)
    is Ok(AuthorizedForDispatch(HostPermit(_, "host-policy", _))),
  )
  assert_true(
    @authorization.admit_host_answer(
      source_decision_test_request(boundary=Activation),
      answer,
    )
    is Err(SubjectMismatch),
  )
  let empty = source_decision_test_callback(
      _ => {
        @js_async.Promise::from_async(() => source_decision_test_value("null"))
      },
      () => false,
    )
    .host_answer()
    .unwrap()
  assert_true(empty(request) is Failure(MalformedAnswer))
}

///|
async test "configured Source rejects a foreign artifact and discards a late decision" {
  let request = source_decision_test_request()
  let foreign = source_decision_test_callback(
      _ => {
        @js_async.Promise::from_async(() => {
          source_decision_test_permit(
            request,
            artifact_override=Some("sha256:" + "d".repeat(64)),
          )
        })
      },
      () => false,
    )
    .host_answer()
    .unwrap()
  assert_eq(foreign(request), @authorization.Failure(MalformedAnswer))
  let cancelled = Ref(false)
  let calls = Ref(0)
  let late = source_decision_test_callback(
      _ => {
        calls.val += 1
        cancelled.val = true
        @js_async.Promise::from_async(() => source_decision_test_permit(request))
      },
      () => cancelled.val,
    )
    .host_answer()
    .unwrap()
  assert_true(late(request) is Failure(Unavailable))
  assert_true(late(request) is Failure(Unavailable))
  assert_eq(calls.val, 1)
}

///|
async test "configured Source keeps technical callback failures and excludes unsupported boundaries" {
  let calls = Ref(0)
  let refusing = source_decision_test_callback(
      _ => {
        calls.val += 1
        source_decision_test_refusal()
      },
      () => false,
    )
    .host_answer()
    .unwrap()
  assert_true(
    refusing(source_decision_test_request())
    is Failure(AdapterError("DecisionUnavailable")),
  )
  assert_true(
    refusing(source_decision_test_request(boundary=Preparation))
    is Failure(Unavailable),
  )
  assert_eq(calls.val, 1)
}

///|
async test "the configured callback binds each transfer to its own read tuple" {
  guard @authorization.admit_account_configuration_json(
      (
        #|{"version":"actql-execution-account-config/0.1","account_id":"owner","entries":[{"entry_id":"read","outcome":"delegate","principal":{"any_of":["reader"]},"connection":{"any_of":["local"]},"resource":{"any_of":["result/main","run"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
      ),
    )
    is Ok(account) else {
    fail("invalid delegated read fixture")
  }
  let definition = "sha256:" + "c".repeat(64)
  let context = "sha256:" + "d".repeat(64)
  let read = @authorization.AccountDecisionMemo::new(account)
    .prepare_local_read(
      "reader",
      "local",
      definition,
      context,
      ["host-policy"],
      run=true,
      result_name=Some("main"),
    )
    .unwrap()
  let calls = []
  for resource in ["run", "result/main"] {
    let request = read.pending().unwrap()
    let port = source_decision_test_callback(
        wire => {
          calls.push(wire)
          @js_async.Promise::from_async(() => {
            source_decision_test_permit(request)
          })
        },
        () => false,
      )
      .host_answer()
      .unwrap()
    let answer = port(request)
    guard @json.parse(calls.last().unwrap()) is Object(view) else {
      fail("missing decision")
    }
    assert_eq(view["boundary"], Json::string("transfer"))
    assert_eq(view["subject"], authorization_subject_json(request.subject()))
    assert_eq(view["requiredClaims"], Json::array([]))
    assert_eq(request.subject().tuple.resource, resource)
    assert_true(read.receive(account, answer))
  }
  assert_true(read.complete())
  assert_eq(calls.length(), 2)
}
