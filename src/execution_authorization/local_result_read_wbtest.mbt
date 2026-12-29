///|
test "original Result read requires the exact installed role and preserves named refusals" {
  let named : AccessTuple = {
    principal: "local-cli",
    connection: "local",
    resource: "result/before_change",
    operation: "read",
  }
  let role : RawAccountEntry = {
    entry_id: local_original_result_read_entry_id,
    outcome: Allow,
    scope: {
      principal: AnyOf(["local-cli"]),
      connection: AnyOf(["local"]),
      resource: AnyOf(["result"]),
      operation: AnyOf(["read"]),
    },
    exclusions: [],
  }
  let admitted = entries => {
    admit_account_configuration({
      account_id: "local-cli",
      entries,
      bootstrap: None,
    }).unwrap()
  }
  let installed = admitted([role])
  assert_eq(
    local_result_read_authority_resource(installed, named, true),
    Some("result"),
  )
  assert_eq(local_result_read_authority_resource(installed, named, false), None)
  assert_eq(
    local_result_read_authority_resource(
      admitted([{ ..role, scope: { ..role.scope, resource: All, }, }]),
      named,
      true,
    ),
    None,
  )
  let explicit = {
    ..role,
    entry_id: "named",
    scope: { ..role.scope, resource: AnyOf([named.resource]), },
  }
  let named_account = admitted([explicit])
  assert_eq(
    local_result_read_authority_resource(named_account, named, false),
    Some(named.resource),
  )
  for
    foreign in [
      { ..named, principal: "foreign-user", },
      { ..named, connection: "foreign-connection", },
      { ..named, resource: "result/foreign", },
    ] {
    assert_eq(
      local_result_read_authority_resource(named_account, foreign, false),
      None,
    )
  }
  for outcome in [ConfiguredOutcome::Deny, ConfiguredOutcome::Delegate] {
    assert_eq(
      local_result_read_authority_resource(
        admitted([role, { ..explicit, outcome, }]),
        named,
        true,
      ),
      None,
    )
  }
}

///|
test "installed File Result read uses its exact disjoint control connection" {
  let (control, wire) = local_standard_file_account_configuration_prepared(
      [("local", "small"), ("actql-local-control-0", "other")],
      _ => true,
    )
    .unwrap()
    .unwrap()
  assert_eq(control, "actql-local-control-1")
  let account = admit_account_configuration_json(wire).unwrap()
  let tuple : AccessTuple = {
    principal: "local-cli",
    connection: control,
    resource: "result/main",
    operation: "read",
  }
  assert_eq(
    local_result_read_authority_resource(account, tuple, true),
    Some("result"),
  )
  assert_eq(local_result_read_authority_resource(account, tuple, false), None)
  for connection in ["local", "actql-local-control-0", "actql-local-control-2"] {
    assert_eq(
      local_result_read_authority_resource(
        account,
        { ..tuple, connection, },
        true,
      ),
      None,
    )
  }
  assert_eq(
    local_result_read_authority_resource(
      { ..account, bootstrap: None, },
      tuple,
      true,
    ),
    None,
  )
}

///|
test "read Transfer rejects missing, stale, foreign and non-immediate answers" {
  let account = outcome => {
    admit_account_configuration({
      account_id: "owner",
      bootstrap: None,
      entries: [
        {
          entry_id: "run-observation",
          outcome,
          exclusions: [],
          scope: {
            principal: AnyOf(["p"]),
            connection: AnyOf(["c"]),
            resource: AnyOf(["run"]),
            operation: AnyOf(["read"]),
          },
        },
      ],
    }).unwrap()
  }
  let original = account(Delegate)
  let memo = AccountDecisionMemo::new(original)
  let tuple : AccessTuple = {
    principal: "p",
    connection: "c",
    resource: "run",
    operation: "read",
  }
  let run = "sha256:" + "a".repeat(64)
  let scope = "sha256:" + "b".repeat(64)
  let prepare = authorities => {
    memo.prepare_local_read(
      "p",
      "c",
      run,
      scope,
      authorities,
      run=true,
      result_name=None,
    )
  }
  assert_true(prepare([]) is None)
  assert_true(
    memo.prepare_local_read(
      "p",
      "c",
      run,
      scope,
      ["reader"],
      run=true,
      result_name=Some("other"),
    )
    is None,
  )
  let subject = prepare(["reader"]).unwrap().pending().unwrap().subject()
  let binding : AnswerBinding = { subject, authority: "reader", }
  for
    response in [
      HostAnswer::Failure(Unavailable),
      Defer(subject),
      Reject(binding),
      Permit({ ..binding, authority: "another", }, []),
      Permit(binding, ["other"]),
      Permit({ ..binding, subject: { ..subject, subject_cid: scope, }, }, []),
    ] {
    let read = prepare(["reader"]).unwrap()
    assert_false(read.receive(original, response))
    assert_false(read.permits(original, tuple, run, scope))
    assert_true(read.pending() is None)
  }
  let changed = account(Allow)
  let evaluations = Ref(0)
  let evaluate = (current, tuple) => {
    evaluations.val += 1
    evaluate_account(current, tuple)
  }
  assert_false(local_read_permitted(original, tuple, None, evaluate~))
  assert_true(local_read_permitted(changed, tuple, None, evaluate~))
  assert_false(local_read_permitted(account(Deny), tuple, None, evaluate~))
  let stale = prepare(["reader"]).unwrap()
  assert_false(stale.receive(changed, Permit(binding, [])))
  let admitted = prepare(["reader"]).unwrap()
  assert_true(admitted.receive(original, Permit(binding, [])))
  for
    read in [
      (admitted, scope, scope),
      (admitted, run, run),
      (stale, run, scope),
    ] {
    assert_false(local_read_permitted(original, tuple, Some(read), evaluate~))
  }
  let original_read = Some((admitted, run, scope))
  assert_false(local_read_permitted(changed, tuple, original_read, evaluate~))
  assert_false(
    local_read_permitted(
      original,
      { ..tuple, resource: "result/other", },
      original_read,
      evaluate~,
    ),
  )
  assert_true(
    local_read_permitted(account(Delegate), tuple, original_read, evaluate~),
  )
  assert_eq(evaluations.val, 3)
  assert_eq(memo.evaluation_count(), 2)
}
