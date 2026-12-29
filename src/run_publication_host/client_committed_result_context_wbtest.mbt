///|
fn verify_node_values_committed_context(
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
  let request = @publication.seal_publication_contract(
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
    policy +
    "\",\"publication_target_cid\":\"" +
    store_authority +
    "\",\"requested_at\":\"2026-10-12T00:00:00.000Z\",\"version\":\"actql-publication-request/0.1\"}",
    4096,
    128,
    16,
  ).unwrap()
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
}
