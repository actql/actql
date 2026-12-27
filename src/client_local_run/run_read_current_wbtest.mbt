///|
fn run_read_account(
  read : @authorization.ConfiguredOutcome,
  principal~ : String = "local-user",
  connection~ : String = "python.local",
) -> @authorization.AdmittedAccountConfiguration {
  let original_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"local-account","entries":[{"entry_id":"publication","outcome":"allow","principal":{"any_of":["local-user"]},"connection":{"any_of":["python.local"]},"resource":{"any_of":["run"]},"operation":{"any_of":["publish"]},"exclusions":[]},{"entry_id":"submission","outcome":"allow","principal":{"all":true},"connection":{"any_of":["python.local"]},"resource":{"any_of":["runs"]},"operation":{"any_of":["submit"]},"exclusions":[]}]}
  let config = @authorization.decode_account_configuration_json(original_wire).unwrap()
  let entries = config.entries
  entries.push({
    entry_id: "read",
    outcome: read,
    scope: {
      principal: AnyOf([principal]),
      connection: AnyOf([connection]),
      resource: AnyOf(["run"]),
      operation: AnyOf(["read"]),
    },
    exclusions: [],
  })
  @authorization.admit_account_configuration({ ..config, entries, }).unwrap()
}

///|
test "original Local Run observation requires independent current Account read" {
  let original = run_read_account(Allow)
  let (host, preflight) = account_publisher_preflight(original)
  validate_local_preflight_run_read_current(preflight, original).unwrap()
  for
    current in [
      publisher_account(Allow),
      run_read_account(Deny),
      run_read_account(Allow, principal="another-user"),
      run_read_account(Allow, connection="another-connection"),
    ] {
    assert_true(
      validate_local_preflight_run_read_current(preflight, current)
      is Err(AuthorizationMismatch),
    )
  }
  assert_false(@strategy.captured_task_completed(local_compute_run(host), 0))
  assert_eq(
    @resources.ledger_usage(
      @strategy.captured_dag_ledger(local_compute_run(host)),
    ).attempts,
    0,
  )
  close_account_publisher_fixture(host)
}

///|
test "live and saved Local reads consume distinct Transfer permits on the same Run" {
  let entry = (id, resources, operations, outcome) => {
    (
      {
        entry_id: id,
        outcome,
        exclusions: [],
        scope: {
          principal: AnyOf(["local-cli"]),
          connection: AnyOf(["local"]),
          resource: AnyOf(resources),
          operation: AnyOf(operations),
        },
      } : @authorization.RawAccountEntry)
  }
  let account_with_read = outcome => {
    @authorization.admit_account_configuration({
      account_id: "local-cli",
      bootstrap: None,
      entries: [
        entry("submission", ["run"], ["submit", "publish"], Allow),
        entry("originals", ["run", "result/answer"], ["read"], outcome),
        entry("local-result-original-read", ["result"], ["read"], Allow),
      ],
    }).unwrap()
  }
  let account = account_with_read(Delegate)
  let fixture = sdk_read_fixture(bound_scope=true, read_account=Some(account))
  defer (fixture.cleanup)()
  let plan = fixture.preflight.intent.plan
  let memo = @authorization.AccountDecisionMemo::new(account)
  let scope = @host.client_request_authority_scope_cid(plan.request)
  let run = local_run_definition_cid(plan)
  let admitted = memo
    .prepare_local_read(
      "local-cli",
      "local",
      run,
      scope,
      ["reader"],
      run=true,
      result_name=Some("answer"),
      installed_original_result=true,
    )
    .unwrap()
  let admission = Some(admitted)
  for resource in ["run", "result/answer"] {
    assert_true(
      sdk_saved_source(fixture, admission~)
      is Err(Preflight(AuthorizationMismatch)),
    )
    let request = admitted.pending().unwrap()
    let subject = request.subject()
    assert_eq(subject.tuple.resource, resource)
    assert_true(subject.boundary is Transfer)
    assert_eq(subject.context_cid, scope)
    assert_eq(subject.subject_cid, run)
    assert_true(request.required_claims().is_empty())
    assert_true(
      admitted.receive(account, Permit({ subject, authority: "reader", }, [])),
    )
  }
  assert_true(admitted.pending() is None)
  let live = local_sdk_read_source(
    fixture.preflight,
    selection=fixture.selection,
    admission~,
  )
  let saved = sdk_saved_source(fixture, admission~).unwrap()
  for original in [live, saved] {
    assert_eq(original.validate_current(account, "answer").unwrap(), "result")
    assert_true(original.validate_current(account, "other") is Err(_))
    assert_true(
      original.validate_current(run_read_account(Allow), "answer") is Err(_),
    )
  }
  assert_eq(memo.evaluation_count(), 3)
  assert_true(
    sdk_saved_source(fixture) is Err(Preflight(AuthorizationMismatch)),
  )
  let (_, _, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fixture.selection,
  )
  let read_originals = current => {
    prepare_local_sdk_read_originals_for_source(
      saved,
      current,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      format,
      "same-current-account-read",
      "2026-10-13T00:00:03.000Z",
      16,
    )
  }
  let original = read_originals(account).unwrap()
  let replacement = account_with_read(Deny)
  assert_eq(replacement.account_id(), account.account_id())
  assert_true(replacement.configuration_cid() != account.configuration_cid())
  let run_read : @authorization.AccessTuple = {
    principal: "local-cli",
    connection: "local",
    resource: "run",
    operation: "read",
  }
  assert_true(@authorization.evaluate_account(replacement, run_read) is Deny(_))
  assert_true(read_originals(replacement) is Err(InvalidOriginal))
  let restored = read_originals(account).unwrap()
  assert_eq(
    local_sdk_read_evidence_packet(restored).unwrap(),
    local_sdk_read_evidence_packet(original).unwrap(),
  )
}
