///|
fn verify_node_values_publisher(
  first : ClientLocalNodeValuesFirstWrite,
  installed : ClientLocalNodeValuesInstalledPolicy,
  namespace_name : String,
  store_authority : String,
) -> Unit raise {
  let account = local_scope_test_account()
  let installation = select_client_local_journal_installation(
    account,
    initialization_fixture_account(),
    b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    initialization_fixture_physical(),
    initialization_fixture_body(),
  ).unwrap()
  let location : ClientLocalPublicationStorePhysical = {
    installation_root: (1UL, 2UL),
    managed_root: (7UL, 8UL),
    database: (9007199254740993UL, 18446744073709551615UL),
  }
  let selected = select_client_local_publication_store(
    installation, namespace_name, store_authority, store_authority, location,
  ).unwrap()
  let definition = first.original.definition
  let scope = client_request_authority_scope_cid(first.original.request)
  let run = @publication.publication_contract_identity(definition)
  let policy = client_local_node_values_publication_policy_cid()
  assert_eq(
    policy, "sha256:77180d43d144df9cd5b8f6427308a25f312ede1b0f7e6da34ab9bd910b5cd869",
  )
  assert_true(policy != account.configuration_cid())
  fn issue_request(policy_cid) {
    @publication.seal_publication_contract(
      "publication_request",
      "{\"namespace_id\":\"" +
      namespace_name +
      "\",\"authority_scope_cid\":\"" +
      scope +
      "\",\"run_definition_cid\":\"" +
      run +
      "\",\"inventory\":[{\"result_definition_cid\":\"" +
      store_authority +
      "\",\"result_name\":\"main\"}],\"publication_policy_cid\":\"" +
      policy_cid +
      "\",\"publication_target_cid\":\"" +
      store_authority +
      "\",\"requested_at\":\"2026-10-12T00:00:00.000Z\",\"version\":\"actql-publication-request/0.1\"}",
      4096,
      128,
      16,
    ).unwrap()
  }
  let request = issue_request(policy)
  let saved = inspect_client_saved_run_original(
    first.original.reference,
    { key: first.run.key, body: first.run.body, revision: 0L, },
    "foreign original",
  ).unwrap()
  let (profile, adoption, read_selection) = installed.saved_policy()
  let accepted = admit_client_saved_run_original_policy(
    saved.policy_evidence(),
    profile,
    adoption,
    read_selection,
  ).unwrap()
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let policy_wire = @utf8.decode(accepted.body)
  let write_context = bind_client_committed_run_write_context(
    selected,
    first.original.request,
    first.original.definition,
    policy_wire,
    Some(first.publication.body),
    request,
    limits,
  ).unwrap()
  let read_context = bind_client_committed_run_write_context(
    selected,
    saved.run.request,
    saved.run.definition,
    policy_wire,
    saved.run.publication_binding,
    request,
    limits,
  ).unwrap()
  assert_eq(write_context.identity, read_context.identity)
  assert_true(
    bind_client_committed_run_write_context(
      selected,
      saved.run.request,
      saved.run.definition,
      policy_wire,
      None,
      request,
      limits,
    )
    is Err(CommittedPublicationOriginal),
  )
  let foreign = select_client_local_publication_store(
    installation,
    namespace_name,
    store_authority,
    store_authority,
    { ..location, database: (4UL, 6UL), },
  ).unwrap()
  assert_true(
    bind_client_committed_run_write_context(
      foreign,
      saved.run.request,
      saved.run.definition,
      policy_wire,
      saved.run.publication_binding,
      request,
      limits,
    )
    is Err(CommittedPublicationOriginal),
  )
  assert_true(
    bind_client_committed_run_write_context(
      selected,
      saved.run.request,
      saved.run.definition,
      policy_wire,
      saved.run.publication_binding,
      request,
      { ..limits, wire_bytes: 8, },
    )
    is Err(CommittedPublicationBounds),
  )
  let attempt = @publication.issue_publication_attempt(
    request,
    definition,
    "node-values-publisher",
    store_authority,
    None,
    "2026-10-12T00:00:00.000Z",
    4096,
    128,
    16,
  ).unwrap()
  let request_cid = @publication.publication_contract_identity(request)
  let attempt_cid = @publication.publication_contract_identity(attempt)
  let index = @publication.seal_publication_contract(
    "public_index_entry",
    "{\"namespace_id\":\"" +
    namespace_name +
    "\",\"authority_scope_cid\":\"" +
    scope +
    "\",\"run_definition_cid\":\"" +
    run +
    "\",\"publication_request_cid\":\"" +
    request_cid +
    "\",\"publication_attempt_cid\":\"" +
    attempt_cid +
    "\",\"invocation_cid\":\"" +
    store_authority +
    "\",\"result_manifest_cid\":\"" +
    store_authority +
    "\",\"run_receipt_cid\":\"" +
    store_authority +
    "\",\"captured_run_cid\":\"" +
    store_authority +
    "\",\"durable_result_binding_cids\":[\"" +
    store_authority +
    "\"],\"committed_at\":\"2026-10-12T00:00:01.000Z\",\"version\":\"actql-public-index-entry/0.1\"}",
    4096,
    128,
    16,
  ).unwrap()
  let observed = Ref(Some(account))
  let reads = Ref(0)
  let stages = []
  let live = Ref(true)
  fn install(candidate) {
    install_client_local_node_values_publisher(
      first.publication_original(),
      selected,
      candidate,
      attempt,
      "operator",
      "local-files",
      () => {
        reads.val += 1
        observed.val
      },
      () => live.val,
      fact => {
        stages.push(fact.stage)
        fact.publication_request_cid == request_cid &&
        fact.public_index_entry_cid ==
        (if fact.stage == "request" {
          None
        } else {
          Some(@publication.publication_contract_identity(index))
        })
      },
    )
  }
  assert_true(
    install(issue_request(account.configuration_cid())) is Err(ForeignRequest),
  )
  assert_eq(reads.val, 0)
  let publisher = install(request).unwrap()
  assert_true(
    publisher.check(request, attempt, store_authority, Request, None) is Ok(_),
  )
  assert_true(
    publisher.check(request, attempt, store_authority, Commit, Some(index))
    is Ok(_),
  )
  assert_true(
    publisher.check(
      request,
      attempt,
      store_authority,
      ReturnCommitted,
      Some(index),
    )
    is Ok(_),
  )
  assert_eq(stages, ["request", "commit", "return_committed"])
  let before_cloned = reads.val
  assert_true(
    publisher.check(
      issue_request(policy),
      attempt,
      store_authority,
      Request,
      None,
    )
    is Err(ForeignRequest),
  )
  assert_eq(reads.val, before_cloned)
  observed.val = Some(
    @authorization.admit_account_configuration_json(
      "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"local:operator\",\"entries\":[]}",
    ).unwrap(),
  )
  assert_true(
    publisher.check(request, attempt, store_authority, Request, None)
    is Err(NotCurrent),
  )
  assert_true(
    publisher.check(request, attempt, store_authority, Commit, Some(index))
    is Err(NotCurrent),
  )
  assert_true(
    publisher.check(
      request,
      attempt,
      store_authority,
      ReturnCommitted,
      Some(index),
    )
    is Err(NotCurrent),
  )
  assert_eq(stages.length(), 3)
  live.val = false
  let stopped_reads = reads.val
  assert_true(
    publisher.check(request, attempt, store_authority, Request, None)
    is Err(NotCurrent),
  )
  assert_eq(reads.val, stopped_reads)
}
