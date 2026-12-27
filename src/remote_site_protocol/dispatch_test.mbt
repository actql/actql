///|
fn cid(fill : String) -> String {
  "sha256:" + fill
}

///|
fn request(
  dispatch_id : String,
  attempt : Int32,
  generation : Int32,
  bundle : String,
) -> @remote_site_protocol.DispatchRequest {
  @remote_site_protocol.prepare_dispatch_request(
    "coordinator-a",
    cid("0000000000000000000000000000000000000000000000000000000000000000"),
    "task-a",
    attempt,
    dispatch_id,
    "site-a",
    generation,
    bundle,
    "local",
    "local/1",
    "strategy/1",
    cid("1111111111111111111111111111111111111111111111111111111111111111"),
    cid("2222222222222222222222222222222222222222222222222222222222222222"),
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
  ).unwrap()
}

///|
fn journal() -> @remote_site_protocol.SiteDispatchJournal {
  let site = @site.create_site(
    "site-a",
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  @remote_site_protocol.create_site_dispatch_journal(
    site, "actql-remote-site/0.1",
  ).unwrap()
}

///|
fn issuer(
  state : @remote_site_protocol.SiteDispatchJournal,
) -> @remote_site_protocol.RemoteEvidenceIssuer {
  ignore(state)
  let site = @site.create_site(
    "site-a",
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  @remote_site_protocol.register_remote_evidence_issuer(
    site,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    "local",
    "local/1",
    "strategy/1",
    "actql.remote.physical-output/0.1",
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
  ).unwrap()
}

///|
fn managed_output_issuer() -> @remote_site_protocol.RemoteEvidenceIssuer {
  let site = @site.create_site(
    "site-a",
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  @remote_site_protocol.register_remote_evidence_issuer(
    site,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    "local",
    "local/1",
    "strategy/1",
    @remote_site_protocol.remote_managed_output_evidence_kind(),
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
  ).unwrap()
}

///|
fn managed_output_measurement() -> @remote_site_protocol.RemoteManagedOutputMeasurement {
  @remote_site_protocol.prepare_remote_managed_output_measurement(
    2,
    0,
    0,
    0,
    [2],
    [2],
    [2],
    [1],
    [0],
    [10],
  ).unwrap()
}

///|
fn managed_holding(
  dispatch : @remote_site_protocol.DispatchRequest,
  material_generation : String,
  retained_bytes : Int64,
) -> String {
  @remote_site_protocol.remote_output_holding_evidence_cid(
    dispatch, material_generation, retained_bytes,
  ).unwrap()
}

///|
fn execution_capability() -> @remote_site_protocol.RemoteExecutionCapability {
  let site = @site.create_site(
    "site-a",
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  @remote_site_protocol.register_remote_execution_capability(
    site,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    "local",
    "local/1",
    "strategy/1",
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
  ).unwrap()
}

///|
test "managed output measurement is canonical bounded and independently admitted" {
  let measurement = managed_output_measurement()
  let body = @remote_site_protocol.remote_managed_output_measurement_json(
    measurement,
  ).unwrap()
  assert_eq(
    body, "{\"admission_nodes\":0,\"admission_text_bytes\":0,\"admission_work\":0,\"columns\":[{\"admitted_depth\":10,\"bytes\":2,\"max_value_bytes\":1,\"nodes\":2,\"null_rows\":0,\"rows\":2}],\"row_count\":2,\"version\":\"actql-remote-managed-output-measurement/0.1\"}",
  )
  let projection = @remote_site_protocol.remote_managed_output_measurement_projection(
    measurement,
  )
  assert_eq(projection, [[2, 0, 0, 0], [2], [2], [2], [1], [0], [10]])
  assert_true(
    @remote_site_protocol.admit_remote_managed_output_measurement(
      2,
      0,
      0,
      0,
      [2],
      [2],
      [2],
      [1],
      [0],
      [10],
      @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
    )
    is Ok(_),
  )
  assert_true(
    @remote_site_protocol.prepare_remote_managed_output_measurement(
      2,
      0,
      0,
      0,
      [1],
      [2],
      [2],
      [1],
      [0],
      [10],
    )
    is Err(InvalidDispatch),
  )
}

///|
fn replacement_site(generation : Int32, bundle : String) -> @site.ExecutionSite {
  @site.create_site("site-a", generation, bundle, 4, 4, 1048576L, 1048576L).unwrap()
}

///|
fn accept(
  state : @remote_site_protocol.SiteDispatchJournal,
  dispatch : @remote_site_protocol.DispatchRequest,
) -> (
  @remote_site_protocol.DispatchAcceptance,
  @remote_site_protocol.DispatchRecord,
) {
  let admission = @remote_site_protocol.prepare_dispatch_acceptance(
    state, dispatch,
  ).unwrap()
  @remote_site_protocol.commit_dispatch_acceptance(admission, true).unwrap()
}

///|
fn provision(record : @remote_site_protocol.DispatchRecord) -> Unit {
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_begin_provisioning(
      record,
      execution_capability(),
    ).unwrap(),
    true,
  ).unwrap()
}

///|
fn execute(record : @remote_site_protocol.DispatchRecord) -> Unit {
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_begin_remote_execution(record).unwrap(),
    true,
  ).unwrap()
}

///|
fn settle(record : @remote_site_protocol.DispatchRecord) -> Unit {
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_confirm_native_settled(record).unwrap(),
    true,
  ).unwrap()
}

///|
fn restart(
  state : @remote_site_protocol.SiteDispatchJournal,
  replacement : @site.ExecutionSite,
) -> Int32 {
  @remote_site_protocol.commit_site_generation_restart(
    @remote_site_protocol.prepare_site_generation_restart(state, replacement).unwrap(),
    true,
  ).unwrap()
}

///|
test "dispatch budget has exact portable capacity identity" {
  let budget = @remote_site_protocol.prepare_remote_dispatch_budget(7L, 3L).unwrap()
  assert_eq(
    @remote_site_protocol.remote_dispatch_budget_cid(budget),
    "sha256:0ce75ae8786ca7a9136f6a4e7158ea77a5b67b948d9b2540502936dd7115215b",
  )
  assert_eq(
    @remote_site_protocol.remote_dispatch_budget_json(budget).unwrap(),
    "{\"execution_bytes\":\"3\",\"retained_bytes\":\"7\",\"version\":\"actql-remote-dispatch-budget/0.1\"}",
  )
  assert_eq(
    @remote_site_protocol.remote_dispatch_budget_capacity(budget),
    (7L, 3L),
  )
  assert_true(
    @remote_site_protocol.prepare_remote_dispatch_budget(-1L, 0L)
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_dispatch_budget(
      7L,
      4L,
      @remote_site_protocol.remote_dispatch_budget_cid(budget),
    )
    is Err(DispatchIdentityMismatch),
  )
}

///|
test "dispatch retransmission reconciles without admitting another attempt" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let first = request("dispatch-a", 1, 1, bundle)
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(first),
    "sha256:3dd78060f4a610d0b1dbb10afaa65b653ca3f8b964e503cc6a2eb6e4783c21b1",
  )
  let admission = @remote_site_protocol.prepare_dispatch_acceptance(
    state, first,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.dispatch_admission_kind(admission),
    NewDispatch,
  )
  assert_true(
    @remote_site_protocol.commit_dispatch_acceptance(admission, false)
    is Err(DurabilityUnconfirmed),
  )
  let (accepted, record) = @remote_site_protocol.commit_dispatch_acceptance(
    admission, true,
  ).unwrap()
  assert_eq(accepted, NewDispatch)
  let retry = @remote_site_protocol.prepare_dispatch_acceptance(state, first).unwrap()
  assert_eq(
    @remote_site_protocol.dispatch_admission_request_json(retry).unwrap(),
    @remote_site_protocol.dispatch_request_json(first).unwrap(),
  )
  let (reconciled, same) = @remote_site_protocol.commit_dispatch_acceptance(
    retry, true,
  ).unwrap()
  assert_eq(reconciled, ExistingDispatch)
  assert_true(physical_equal(record, same))
  let collision = @remote_site_protocol.admit_dispatch_request(
    "coordinator-a",
    cid("0000000000000000000000000000000000000000000000000000000000000000"),
    "task-a",
    1,
    "dispatch-a",
    cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
    "site-a",
    1,
    bundle,
    "local",
    "local/1",
    "strategy/1",
    cid("1111111111111111111111111111111111111111111111111111111111111111"),
    cid("2222222222222222222222222222222222222222222222222222222222222222"),
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
  )
  assert_true(collision is Err(DispatchIdentityMismatch))
  let different = @remote_site_protocol.prepare_dispatch_request(
    "coordinator-a",
    cid("0000000000000000000000000000000000000000000000000000000000000000"),
    "task-a",
    1,
    "dispatch-a",
    "site-a",
    1,
    bundle,
    "local",
    "local/2",
    "strategy/1",
    cid("1111111111111111111111111111111111111111111111111111111111111111"),
    cid("2222222222222222222222222222222222222222222222222222222222222222"),
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
  ).unwrap()
  assert_true(
    @remote_site_protocol.prepare_dispatch_acceptance(state, different)
    is Err(DispatchCollision),
  )
  let duplicate_attempt = request("dispatch-b", 1, 1, bundle)
  assert_true(
    @remote_site_protocol.prepare_dispatch_acceptance(state, duplicate_attempt)
    is Err(AttemptAlreadyDispatched),
  )
}

///|
test "execution evidence and cleanup advance independently" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-a", 1, 1, bundle))
  provision(record)
  execute(record)
  settle(record)
  assert_false(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_retain_remote_output(
      record,
      "material-generation-a",
      cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
    ).unwrap(),
    true,
  ).unwrap()
  assert_false(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_durable_execution_evidence(
      record,
      @remote_site_protocol.issue_remote_execution_evidence(
        issuer(state),
        record,
        cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
      ).unwrap(),
    ).unwrap(),
    true,
  ).unwrap()
  assert_true(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_begin_remote_release(record).unwrap(),
    true,
  ).unwrap()
  assert_true(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_confirm_remote_release(record).unwrap(),
    true,
  ).unwrap()
  assert_false(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
}

///|
test "unknown execution is reconciled only after cleanup confirmation" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, failed) = accept(state, request("dispatch-a", 1, 1, bundle))
  provision(failed)
  execute(failed)
  assert_true(
    @remote_site_protocol.prepare_reconcile_failed_execution(failed)
    is Err(InvalidTransition),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_mark_execution_unknown(failed).unwrap(),
    true,
  ).unwrap()
  assert_true(
    @remote_site_protocol.prepare_begin_remote_release(failed)
    is Err(InvalidTransition),
  )
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_remote_runtime_cleanup(
        failed, false, false, false,
      ).unwrap(),
    ),
    0,
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_reconcile_failed_execution(failed).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_remote_runtime_cleanup(
        failed, false, false, false,
      ).unwrap(),
    ),
    0,
  )
  let (failed_execution, _, failed_cleanup, _, _) = @remote_site_protocol.dispatch_record_state(
    failed,
  )
  assert_eq(failed_execution, ExecutionFailed)
  assert_eq(failed_cleanup, CleanupUnknown)
  let (_, cancelled) = accept(state, request("dispatch-b", 2, 1, bundle))
  provision(cancelled)
  execute(cancelled)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_mark_execution_unknown(cancelled).unwrap(),
    true,
  ).unwrap()
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_reconcile_cancelled_execution(cancelled).unwrap(),
    true,
  ).unwrap()
  let (cancelled_execution, _, cancelled_cleanup, _, _) = @remote_site_protocol.dispatch_record_state(
    cancelled,
  )
  assert_eq(cancelled_execution, ExecutionCancelled)
  assert_eq(cancelled_cleanup, CleanupUnknown)
}

///|
test "registered issuer binds evidence to exact dispatch and material" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-a", 1, 1, bundle))
  let wrong_issuer = @remote_site_protocol.register_remote_evidence_issuer(
    replacement_site(1, bundle),
    bundle,
    "local",
    "local/1",
    "strategy/1",
    @remote_site_protocol.remote_managed_output_evidence_kind(),
    cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
  ).unwrap()
  assert_true(
    @remote_site_protocol.prepare_begin_managed_provisioning(
      record,
      execution_capability(),
      wrong_issuer,
    )
    is Err(InvalidDispatch),
  )
  provision(record)
  execute(record)
  settle(record)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_retain_remote_output(
      record,
      "material-generation-a",
      cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
    ).unwrap(),
    true,
  ).unwrap()
  let evidence = @remote_site_protocol.issue_remote_execution_evidence(
    issuer(state),
    record,
    cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_execution_evidence_cid(evidence),
    "sha256:87aee5c85b8b9cdc90baccb52c6b3f0c005eeb2cbd672817e21d851695c6a1fa",
  )
  assert_eq(
    @remote_site_protocol.remote_execution_evidence_json(evidence).unwrap(),
    "{\"connector_registration\":\"local\",\"connector_revision\":\"local/1\",\"dispatch_request_cid\":\"sha256:3dd78060f4a610d0b1dbb10afaa65b653ca3f8b964e503cc6a2eb6e4783c21b1\",\"evidence_kind\":\"actql.remote.physical-output/0.1\",\"evidence_subject_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"holding_evidence_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"issuer_capability_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"material_generation\":\"material-generation-a\",\"obligations_cid\":\"sha256:2222222222222222222222222222222222222222222222222222222222222222\",\"runtime_bundle_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"site_generation\":1,\"site_key\":\"site-a\",\"strategy_revision\":\"strategy/1\",\"version\":\"actql-remote-execution-evidence/0.1\"}",
  )
  let foreign_site = replacement_site(1, bundle)
  let wrong = @remote_site_protocol.register_remote_evidence_issuer(
    foreign_site,
    bundle,
    "local",
    "local/2",
    "strategy/1",
    "actql.remote.physical-output/0.1",
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
  ).unwrap()
  assert_true(
    @remote_site_protocol.issue_remote_execution_evidence(
      wrong,
      record,
      cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
    )
    is Err(InvalidDispatch),
  )
}

///|
test "managed output subject has an independent canonical identity" {
  let dispatch = request(
    "dispatch-a",
    1,
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  let measurement = managed_output_measurement()
  let holding = managed_holding(dispatch, "material-generation-a", 8L)
  let subject = @remote_site_protocol.prepare_remote_managed_output_subject(
    @remote_site_protocol.dispatch_request_identity(dispatch),
    "material-generation-a",
    holding,
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
    cid("5555555555555555555555555555555555555555555555555555555555555555"),
    cid("6666666666666666666666666666666666666666666666666666666666666666"),
    cid("7777777777777777777777777777777777777777777777777777777777777777"),
    @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
    2,
    8L,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_managed_output_subject_json(subject).unwrap(),
    "{\"dispatch_request_cid\":\"sha256:3dd78060f4a610d0b1dbb10afaa65b653ca3f8b964e503cc6a2eb6e4783c21b1\",\"holding_evidence_cid\":\"sha256:0d53447b5b3e1a626b9bee01eca67067dd5465f4900e4b2a2573dc40336d331a\",\"logical_view_cid\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"managed_profile_cid\":\"sha256:3333333333333333333333333333333333333333333333333333333333333333\",\"material_generation\":\"material-generation-a\",\"measurement_evidence_cid\":\"sha256:eecf2bab4ef5dc77dc89eee5b6bcc3c5d75d457d9d28d58fac85d5c0a6306a51\",\"physical_manifest_cid\":\"sha256:7777777777777777777777777777777777777777777777777777777777777777\",\"representation_codec_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"result_schema_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"retained_bytes\":\"8\",\"row_count\":2,\"version\":\"actql-remote-managed-output-subject/0.1\"}",
  )
  assert_eq(
    @remote_site_protocol.remote_managed_output_subject_cid(subject),
    "sha256:2831143cda2a560c07ede897807dcd160716d096f5a7a586410c6c8b705fe287",
  )
  assert_true(
    @remote_site_protocol.remote_managed_output_subject_matches_dispatch(
      subject, dispatch,
    ),
  )
  let unbound = @remote_site_protocol.prepare_remote_managed_output_subject(
    @remote_site_protocol.dispatch_request_identity(dispatch),
    "material-generation-a",
    cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
    cid("5555555555555555555555555555555555555555555555555555555555555555"),
    cid("6666666666666666666666666666666666666666666666666666666666666666"),
    cid("7777777777777777777777777777777777777777777777777777777777777777"),
    @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
    2,
    8L,
  ).unwrap()
  assert_false(
    @remote_site_protocol.remote_managed_output_subject_matches_dispatch(
      unbound, dispatch,
    ),
  )
  let smaller_holding = @remote_site_protocol.remote_output_holding_evidence_cid(
    dispatch, "material-generation-a", 7L,
  ).unwrap()
  assert_true(smaller_holding != holding)
  assert_true(
    @remote_site_protocol.admit_remote_managed_output_subject(
      @remote_site_protocol.dispatch_request_identity(dispatch),
      "material-generation-a",
      holding,
      cid("3333333333333333333333333333333333333333333333333333333333333333"),
      cid("4444444444444444444444444444444444444444444444444444444444444444"),
      cid("5555555555555555555555555555555555555555555555555555555555555555"),
      cid("6666666666666666666666666666666666666666666666666666666666666666"),
      cid("7777777777777777777777777777777777777777777777777777777777777777"),
      @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
      3,
      8L,
      @remote_site_protocol.remote_managed_output_subject_cid(subject),
    )
    is Err(DispatchIdentityMismatch),
  )
}

///|
test "managed output evidence accepts only its typed retained subject" {
  let state = journal()
  let dispatch = request(
    "dispatch-a",
    1,
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
  )
  let (_, record) = accept(state, dispatch)
  provision(record)
  execute(record)
  settle(record)
  let holding = managed_holding(dispatch, "material-generation-a", 8L)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_retain_remote_output(
      record, "material-generation-a", holding,
    ).unwrap(),
    true,
  ).unwrap()
  let measurement = managed_output_measurement()
  let subject = @remote_site_protocol.prepare_remote_managed_output_subject(
    @remote_site_protocol.dispatch_request_identity(dispatch),
    "material-generation-a",
    holding,
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
    cid("5555555555555555555555555555555555555555555555555555555555555555"),
    cid("6666666666666666666666666666666666666666666666666666666666666666"),
    cid("7777777777777777777777777777777777777777777777777777777777777777"),
    @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
    2,
    8L,
  ).unwrap()
  let evidence = @remote_site_protocol.issue_remote_managed_output_evidence(
    managed_output_issuer(),
    record,
    subject,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_execution_evidence_cid(evidence),
    "sha256:51d34fd90fd4828a8a9eb8128aadd3284c862de11ff6d77f1ba78fc567d903ef",
  )
  assert_true(
    @remote_site_protocol.remote_managed_output_subject_matches_evidence(
      subject, evidence, dispatch,
    ),
  )
  assert_true(
    @remote_site_protocol.remote_managed_output_subject_matches_measurement(
      subject, measurement,
    ),
  )
  let foreign = @remote_site_protocol.prepare_remote_managed_output_subject(
    @remote_site_protocol.dispatch_request_identity(dispatch),
    "material-generation-b",
    managed_holding(dispatch, "material-generation-b", 8L),
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
    cid("5555555555555555555555555555555555555555555555555555555555555555"),
    cid("6666666666666666666666666666666666666666666666666666666666666666"),
    cid("7777777777777777777777777777777777777777777777777777777777777777"),
    @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
    2,
    8L,
  ).unwrap()
  assert_false(
    @remote_site_protocol.remote_managed_output_subject_matches_evidence(
      foreign, evidence, dispatch,
    ),
  )
  assert_true(
    @remote_site_protocol.issue_remote_managed_output_evidence(
      managed_output_issuer(),
      record,
      foreign,
    )
    is Err(InvalidDispatch),
  )
}

///|
test "execution transition requires durable exact CAS" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let dispatch = request("dispatch-a", 1, 1, bundle)
  let admission = @remote_site_protocol.prepare_dispatch_acceptance(
    state, dispatch,
  ).unwrap()
  let original_wire = @remote_site_protocol.dispatch_admission_durable_json(
    admission,
  ).unwrap()
  assert_true(
    @remote_site_protocol.commit_dispatch_acceptance(admission, false)
    is Err(DurabilityUnconfirmed),
  )
  let (acceptance, record) = @remote_site_protocol.commit_dispatch_acceptance(
    admission, true,
  ).unwrap()
  assert_true(acceptance is NewDispatch)
  assert_eq(
    @remote_site_protocol.dispatch_record_durable_json(record),
    Ok(original_wire),
  )
  let initial = @remote_site_protocol.admit_durable_dispatch_record(
    @utf8.encode(original_wire),
  ).unwrap()
  assert_eq(@remote_site_protocol.durable_dispatch_record_revision(initial), 0)
  assert_eq(
    @remote_site_protocol.durable_dispatch_record_request_identity(initial),
    @remote_site_protocol.dispatch_request_identity(dispatch),
  )
  assert_eq(
    @remote_site_protocol.durable_dispatch_record_json(initial),
    original_wire,
  )
  let first = @remote_site_protocol.prepare_begin_provisioning(
    record,
    execution_capability(),
  ).unwrap()
  assert_eq(@remote_site_protocol.dispatch_record_revision(record), 0)
  assert_eq(
    @remote_site_protocol.dispatch_transition_expected_revision(first),
    0,
  )
  let planned = @remote_site_protocol.dispatch_transition_durable_json(first).unwrap()
  assert_eq(@remote_site_protocol.dispatch_transition_projection(first), [
    "0", "0", "0", "0", "0", "0", "", "", "", "1", "1", "0", "0", "0", "0", "", "",
    "",
  ])
  assert_eq(
    @remote_site_protocol.commit_dispatch_transition(first, false),
    Err(DurabilityUnconfirmed),
  )
  assert_eq(
    @remote_site_protocol.dispatch_record_durable_json(record),
    Ok(original_wire),
  )
  let competing = @remote_site_protocol.prepare_begin_provisioning(
    record,
    execution_capability(),
  ).unwrap()
  @remote_site_protocol.commit_dispatch_transition(first, true).unwrap()
  assert_eq(@remote_site_protocol.dispatch_record_revision(record), 1)
  assert_eq(
    @remote_site_protocol.commit_dispatch_transition(competing, true),
    Err(StateCollision),
  )
  assert_eq(
    @remote_site_protocol.commit_dispatch_transition(first, true),
    Err(InvalidTransition),
  )
  assert_eq(
    @remote_site_protocol.dispatch_record_durable_json(record),
    Ok(planned),
  )
  assert_true(
    @remote_site_protocol.restore_durable_dispatch_record(state, initial)
    is Err(StateCollision),
  )
  assert_eq(
    @remote_site_protocol.dispatch_record_durable_json(record),
    Ok(planned),
  )
}

///|
test "restart changes generation without reviving old authority" {
  let state = journal()
  let old_bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-a", 1, 1, old_bundle))
  provision(record)
  execute(record)
  assert_eq(
    restart(
      state,
      replacement_site(
        2,
        cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
      ),
    ),
    1,
  )
  let (execution, _, cleanup, available, _) = @remote_site_protocol.dispatch_record_state(
    record,
  )
  assert_eq(execution, ExecutionUnknown)
  assert_eq(cleanup, CleanupUnknown)
  assert_false(available)
  assert_true(
    @remote_site_protocol.prepare_dispatch_acceptance(
      state,
      request("dispatch-old", 2, 1, old_bundle),
    )
    is Err(StaleSiteGeneration),
  )
}

///|
test "restart preserves settled history but requires current availability" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-a", 1, 1, bundle))
  provision(record)
  execute(record)
  settle(record)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_retain_remote_output(
      record,
      "material-generation-a",
      cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
    ).unwrap(),
    true,
  ).unwrap()
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_durable_execution_evidence(
      record,
      @remote_site_protocol.issue_remote_execution_evidence(
        issuer(state),
        record,
        cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
      ).unwrap(),
    ).unwrap(),
    true,
  ).unwrap()
  ignore(
    restart(
      state,
      replacement_site(
        2,
        cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
      ),
    ),
  )
  let (execution, evidence, cleanup, available, _) = @remote_site_protocol.dispatch_record_state(
    record,
  )
  assert_eq(execution, NativeSettled)
  assert_true(evidence is EvidenceDurable(_, _, _))
  assert_eq(cleanup, CleanupUnknown)
  assert_false(available)
  assert_false(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
}

///|
test "dispatch admission validates every bound identity" {
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let invalid = @remote_site_protocol.prepare_dispatch_request(
    "coordinator-a",
    "not-a-cid",
    "task-a",
    1,
    "dispatch-a",
    "site-a",
    1,
    bundle,
    "local",
    "local/1",
    "strategy/1",
    cid("1111111111111111111111111111111111111111111111111111111111111111"),
    cid("2222222222222222222222222222222222222222222222222222222222222222"),
    cid("3333333333333333333333333333333333333333333333333333333333333333"),
    cid("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),
    cid("4444444444444444444444444444444444444444444444444444444444444444"),
  )
  assert_true(invalid is Err(InvalidDispatch))
  let site = replacement_site(1, bundle)
  assert_true(
    @remote_site_protocol.create_site_dispatch_journal(site, "remote-site/1")
    is Err(InvalidJournal),
  )
}

///|
test "force loss quarantines capacity until exact late cleanup" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-a", 1, 1, bundle))
  assert_true(
    @remote_site_protocol.prepare_force_loss(state, record, false)
    is Err(UnauthorizedForceLoss),
  )
  @remote_site_protocol.commit_force_loss(
    @remote_site_protocol.prepare_force_loss(state, record, true).unwrap(),
    true,
  ).unwrap()
  let (execution, _, cleanup, available, quarantined) = @remote_site_protocol.dispatch_record_state(
    record,
  )
  assert_eq(execution, ExecutionUnknown)
  assert_eq(cleanup, CleanupForceLost)
  assert_false(available)
  assert_true(quarantined)
  assert_true(
    @remote_site_protocol.prepare_site_generation_restart(
      state,
      replacement_site(
        2,
        cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
      ),
    )
    is Err(QuarantinedCapacity),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_reconcile_cleanup_after_loss(record).unwrap(),
    true,
  ).unwrap()
  let (_, _, reconciled, restored, still_quarantined) = @remote_site_protocol.dispatch_record_state(
    record,
  )
  assert_eq(reconciled, CleanupRecoveredAfterLoss)
  assert_false(restored)
  assert_false(still_quarantined)
  assert_false(
    @remote_site_protocol.remote_completion_evidence_available(record),
  )
  assert_true(
    @remote_site_protocol.prepare_site_generation_restart(
      state,
      replacement_site(
        2,
        cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
      ),
    )
    is Err(QuarantinedCapacity),
  )
}

///|
test "runtime failure planning owns settlement ordering" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-runtime-a", 20, 1, bundle))
  provision(record)
  execute(record)
  let failed = @remote_site_protocol.prepare_remote_runtime_failure(
    record, false, true,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(failed), 2)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(failed).unwrap(),
    true,
  ).unwrap()
  let (execution, evidence, cleanup, available, quarantined) = @remote_site_protocol.dispatch_record_state(
    record,
  )
  assert_eq(execution, ExecutionFailed)
  assert_eq(evidence, NoEvidence)
  assert_eq(cleanup, CleanupActive)
  assert_false(available)
  assert_false(quarantined)
}

///|
test "runtime admission owns start and active resend precedence" {
  assert_eq(
    @remote_site_protocol.classify_remote_runtime_admission(
      false, true, true, true, false, true, true, true,
    ),
    RuntimeAdmissionReady,
  )
  assert_eq(
    @remote_site_protocol.classify_remote_runtime_admission(
      false, true, true, true, true, false, false, false,
    ),
    RuntimeAdmissionReuseActive,
  )
  assert_eq(
    @remote_site_protocol.classify_remote_runtime_admission(
      false, true, true, true, false, false, true, true,
    ),
    RuntimeAdmissionSiteUnavailable,
  )
  assert_eq(
    @remote_site_protocol.classify_remote_runtime_admission(
      false, false, false, false, false, false, false, false,
    ),
    RuntimeAdmissionRecordMismatch,
  )
  assert_eq(
    @remote_site_protocol.remote_runtime_admission_code(
      RuntimeAdmissionAlreadyStarted,
    ),
    8,
  )
}

///|
test "durable start boundary distinguishes pre-start and unknown work" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let dispatch = request("dispatch-start-boundary", 23, 1, bundle)
  let (_, accepted) = accept(state, dispatch)
  assert_true(@remote_site_protocol.remote_runtime_record_startable(accepted))
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(
      accepted,
      @remote_site_protocol.create_remote_runtime_custody(),
    ).unwrap(),
    RuntimeAcquireBundle,
  )

  // A failure before any start ownership is a durable release, not a
  // fabricated native failure or an implicit retry permission.
  let before_start = @remote_site_protocol.prepare_remote_runtime_failure(
    accepted, false, false,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(before_start),
    1,
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(before_start).unwrap(),
    true,
  ).unwrap()
  assert_false(@remote_site_protocol.remote_runtime_record_startable(accepted))

  let second = request("dispatch-start-owned", 24, 1, bundle)
  let (_, started) = accept(state, second)
  provision(started)
  execute(started)
  let unknown = @remote_site_protocol.prepare_remote_runtime_failure(
    started, false, false,
  ).unwrap()
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(unknown).unwrap(),
    true,
  ).unwrap()
  let (execution, _, cleanup, _, _) = @remote_site_protocol.dispatch_record_state(
    started,
  )
  assert_eq(execution, ExecutionUnknown)
  assert_eq(cleanup, CleanupUnknown)
  assert_false(@remote_site_protocol.remote_runtime_record_startable(started))
}

///|
test "runtime cleanup waits for stop then advances one durable fact at a time" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-runtime-b", 21, 1, bundle))
  provision(record)
  execute(record)
  let uncertain = @remote_site_protocol.prepare_remote_runtime_failure(
    record, false, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(uncertain), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(uncertain).unwrap(),
    true,
  ).unwrap()
  let waiting = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, false, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(waiting), 0)
  assert_true(
    @remote_site_protocol.remote_runtime_step_transition(waiting)
    is Err(InvalidTransition),
  )
  let stopped = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, true, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(stopped), 2)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(stopped).unwrap(),
    true,
  ).unwrap()
  let releasing = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, true, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(releasing), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(releasing).unwrap(),
    true,
  ).unwrap()
  let reclaim = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, true, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(reclaim), 3)
  let reclaimed = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, true, true,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(reclaimed), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(reclaimed).unwrap(),
    true,
  ).unwrap()
  let finished = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, true, true,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(finished), 4)
  assert_true(
    @remote_site_protocol.remote_runtime_step_transition(finished)
    is Err(InvalidTransition),
  )
}

///|
test "runtime custody owns stop and independent resource release facts" {
  let custody = @remote_site_protocol.create_remote_runtime_custody()
  assert_true(
    @remote_site_protocol.remote_runtime_custody_resources_reclaimed(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_operation(custody),
  )
  assert_false(
    @remote_site_protocol.remote_runtime_custody_acquire_operation(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_output(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_holding(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_bundle(custody),
  )
  assert_false(
    @remote_site_protocol.remote_runtime_custody_resources_reclaimed(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_record_failure(
      custody, true, true, false,
    ),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_stop_pending(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_confirm_stop(custody),
  )
  assert_false(
    @remote_site_protocol.remote_runtime_custody_stop_pending(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_settle_operation(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_operation_settled(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_output(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_output_released(custody),
  )
  assert_false(
    @remote_site_protocol.remote_runtime_custody_resources_reclaimed(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_holding(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_holding_released(custody),
  )
  assert_false(
    @remote_site_protocol.remote_runtime_custody_resources_reclaimed(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_bundle(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_bundle_released(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_resources_reclaimed(custody),
  )
  assert_false(
    @remote_site_protocol.remote_runtime_custody_release_bundle(custody),
  )
}

///|
test "runtime success progression owns every physical and durable step" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let dispatch = request("dispatch-runtime-success", 25, 1, bundle)
  let (_, record) = accept(state, dispatch)
  let custody = @remote_site_protocol.create_remote_runtime_custody()
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimeAcquireBundle,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_bundle(custody),
  )
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimePersistProvisioning,
  )
  provision(record)
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimeAcquireOperation,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_operation(custody),
  )
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimePersistRunning,
  )
  execute(record)
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimeExecutePhysical,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_output(custody),
  )
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimeAcquireHolding,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_holding(custody),
  )
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimeSettleOperation,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_settle_operation(custody),
  )
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimePersistSettled,
  )
  settle(record)
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimePersistRetained,
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_retain_remote_output(
      record,
      "material-generation-a",
      cid("cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"),
    ).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody).unwrap(),
    RuntimePersistEvidence,
  )
  let evidence = @remote_site_protocol.issue_remote_execution_evidence(
    issuer(state),
    record,
    cid("dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"),
  ).unwrap()
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_durable_execution_evidence(record, evidence).unwrap(),
    true,
  ).unwrap()
  let finished = @remote_site_protocol.prepare_remote_runtime_success(
    record, custody,
  ).unwrap()
  assert_eq(finished, RuntimeSuccessFinished)
  assert_eq(
    @remote_site_protocol.remote_runtime_success_action_code(finished),
    10,
  )

  let final_wire = @remote_site_protocol.dispatch_record_durable_json(record).unwrap()
  let stored = @remote_site_protocol.admit_durable_dispatch_record(
    @utf8.encode(final_wire),
  ).unwrap()
  let restored = @remote_site_protocol.restore_durable_dispatch_record(
    journal(),
    stored,
  ).unwrap()
  assert_eq(@remote_site_protocol.dispatch_record_revision(restored), 5)
  assert_eq(
    @remote_site_protocol.dispatch_record_durable_json(restored),
    Ok(final_wire),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_output(custody),
  )
  assert_eq(
    @remote_site_protocol.prepare_remote_runtime_success(record, custody),
    Err(InvalidTransition),
  )
}

///|
test "owned runtime cleanup cannot release while any custody remains" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(
    state,
    request("dispatch-runtime-owner", 25, 1, bundle),
  )
  provision(record)
  execute(record)
  let custody = @remote_site_protocol.create_remote_runtime_custody()
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_operation(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_output(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_holding(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_acquire_bundle(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_record_failure(
      custody, false, true, false,
    ),
  )
  let uncertain = @remote_site_protocol.prepare_owned_remote_runtime_failure(
    record, custody,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(uncertain), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(uncertain).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
        record, custody,
      ).unwrap(),
    ),
    0,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_confirm_stop(custody),
  )
  let settled = @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
    record, custody,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(settled), 2)
  assert_true(
    @remote_site_protocol.remote_runtime_custody_settle_operation(custody),
  )
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(settled).unwrap(),
    true,
  ).unwrap()
  let releasing = @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
    record, custody,
  ).unwrap()
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(releasing).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
        record, custody,
      ).unwrap(),
    ),
    3,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_output(custody),
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_holding(custody),
  )
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
        record, custody,
      ).unwrap(),
    ),
    3,
  )
  assert_true(
    @remote_site_protocol.remote_runtime_custody_release_bundle(custody),
  )
  let released = @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
    record, custody,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(released), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(released).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_owned_remote_runtime_cleanup(
        record, custody,
      ).unwrap(),
    ),
    4,
  )
}

///|
test "runtime cancellation and evidence rejection use common progress" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, cancelled) = accept(
    state,
    request("dispatch-runtime-c", 22, 1, bundle),
  )
  assert_true(@remote_site_protocol.remote_runtime_record_startable(cancelled))
  let cancel = @remote_site_protocol.prepare_remote_runtime_failure(
    cancelled, true, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(cancel), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(cancel).unwrap(),
    true,
  ).unwrap()
  assert_false(@remote_site_protocol.remote_runtime_record_startable(cancelled))
  let (_, rejected) = accept(
    state,
    request("dispatch-runtime-d", 23, 1, bundle),
  )
  provision(rejected)
  execute(rejected)
  settle(rejected)
  let reject = @remote_site_protocol.prepare_remote_runtime_failure(
    rejected, false, true,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(reject), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(reject).unwrap(),
    true,
  ).unwrap()
  let (_, evidence, _, available, _) = @remote_site_protocol.dispatch_record_state(
    rejected,
  )
  assert_eq(evidence, EvidenceRejected)
  assert_false(available)
}

///|
test "runtime reclaim failure remains retryable without releasing responsibility" {
  let state = journal()
  let bundle = cid(
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  let (_, record) = accept(state, request("dispatch-runtime-e", 24, 1, bundle))
  provision(record)
  execute(record)
  settle(record)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.prepare_begin_remote_release(record).unwrap(),
    true,
  ).unwrap()
  let uncertain = @remote_site_protocol.prepare_remote_runtime_reclaim_unknown(
    record,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(uncertain), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(uncertain).unwrap(),
    true,
  ).unwrap()
  let retry = @remote_site_protocol.prepare_remote_runtime_cleanup(
    record, false, true, false,
  ).unwrap()
  assert_eq(@remote_site_protocol.remote_runtime_step_action_code(retry), 1)
  @remote_site_protocol.commit_dispatch_transition(
    @remote_site_protocol.remote_runtime_step_transition(retry).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_runtime_step_action_code(
      @remote_site_protocol.prepare_remote_runtime_cleanup(
        record, false, true, false,
      ).unwrap(),
    ),
    3,
  )
}
