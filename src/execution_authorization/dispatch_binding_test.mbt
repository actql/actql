///|
test "dispatch binding preserves denial and exact delegated context" {
  let configuration = delegating()
  let allowed = @execution_authorization.bind_dispatch_authorization(
    configuration,
    tuple("customers", "read"),
    Activation,
    cid("a"),
    cid("b"),
  ).unwrap()
  assert_eq(
    @execution_authorization.dispatch_authorization_action(allowed),
    @execution_authorization.runtime_action_for(
      @execution_authorization.evaluate_account(
        configuration,
        tuple("customers", "read"),
      ),
    ).unwrap(),
  )
  assert_true(
    @execution_authorization.dispatch_authorization_matches(
      allowed,
      configuration,
      tuple("customers", "read"),
      Activation,
      cid("a"),
      cid("b"),
    ),
  )
  assert_true(
    !@execution_authorization.dispatch_authorization_matches(
      allowed,
      configuration,
      tuple("payroll", "read"),
      Activation,
      cid("a"),
      cid("b"),
    ),
  )
  let request = @execution_authorization.prepare_decision_request(
    delegated_match("customers"),
    configuration_cid=configuration.configuration_cid(),
    boundary=Activation,
    subject_cid=cid("a"),
    context_cid=cid("b"),
    answering_authorities=["approver-a"],
  ).unwrap()
  let permit = @execution_authorization.admit_host_answer(
    request,
    Permit({ subject: request.subject(), authority: "approver-a", }, []),
  ).unwrap()
  let delegated = @execution_authorization.bind_dispatch_authorization(
    configuration,
    tuple("customers", "write"),
    Activation,
    cid("a"),
    cid("b"),
    delegated_action=Some(permit),
  ).unwrap()
  assert_eq(
    @execution_authorization.dispatch_authorization_action(delegated),
    permit,
  )
  assert_true(
    @execution_authorization.bind_dispatch_authorization(
      configuration,
      tuple("customers", "write"),
      Activation,
      cid("a"),
      cid("b"),
      delegated_action=Some(permit),
    )
    is Ok(_),
  )
  assert_true(
    @execution_authorization.bind_dispatch_authorization(
      configuration,
      tuple("payroll", "write"),
      Activation,
      cid("a"),
      cid("b"),
      delegated_action=Some(permit),
    )
    is Err(Denied),
  )
  assert_true(
    @execution_authorization.bind_dispatch_authorization(
      configuration,
      tuple("customers", "write"),
      Activation,
      cid("c"),
      cid("b"),
      delegated_action=Some(permit),
    )
    is Err(ForeignDecision),
  )
  assert_true(
    @execution_authorization.bind_dispatch_authorization(
      configuration,
      tuple("customers", "write"),
      Acquisition,
      cid("a"),
      cid("b"),
      delegated_action=Some(permit),
    )
    is Err(ForeignDecision),
  )
  assert_true(
    @execution_authorization.bind_dispatch_authorization(
      configuration,
      tuple("customers", "write"),
      Activation,
      cid("a"),
      cid("b"),
    )
    is Err(UnresolvedDelegation),
  )
}
