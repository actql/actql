///|
fn publication_retirement_test_cid(seed : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(seed))
}

///|
fn publication_retirement_test_head(
  scope : String,
  definition : String,
  results : Int32,
) -> Bytes {
  let cid = publication_retirement_test_cid("fixture")
  @utf8.encode(
    "[\"committed-publication-head-v1\",[\"local\",\"\{scope}\",\"\{definition}\",\"\{cid}\",\"\{cid}\",\"\{cid}\"]," +
    "\"\{cid}\",\"\{cid}\",\"\{cid}\",\"\{cid}\",\"2026-12-01T00:00:00.000Z\",\"\{cid}\"," +
    "\"2026-12-07T00:00:00.000Z\",\"\{cid}\",\"\{cid}\",\{results}]",
  )
}

///|
test "publication retirement discovery advances one scoped page without selecting a foreign or changed head" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let limits = node_committed_result_limits()
  let namespace_name = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let scope = publication_retirement_test_cid("current scope")
  let foreign = publication_retirement_test_cid("other scope")
  fn key(scope, definition) {
    @publication.publication_index_scope_storage_key(
      "local",
      scope,
      definition,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ).unwrap()
  }
  let expected = []
  for index in 0..<67 {
    let definition = publication_retirement_test_cid("healthy \{index}")
    let count = if index == 0 { 0 } else { 1 }
    let body = publication_retirement_test_head(scope, definition, count)
    add_original_model_state_test_row(
      database,
      namespace_name,
      key(scope, definition),
      body,
    )
    expected.push(definition)
  }
  let other = publication_retirement_test_cid("foreign definition")
  add_original_model_state_test_row(
    database,
    namespace_name,
    key(foreign, other),
    publication_retirement_test_head(foreign, other, 1),
  )
  let stolen = publication_retirement_test_cid("old head under a new key")
  add_original_model_state_test_row(
    database,
    namespace_name,
    key(scope, stolen),
    publication_retirement_test_head(scope, expected[1], 1),
  )
  let oversized = publication_retirement_test_cid("unreadable head")
  add_original_model_state_test_row(
    database,
    namespace_name,
    key(scope, oversized),
    Bytes::make(limits.wire_bytes + 1, b'\x00'),
  )
  let changed = publication_retirement_test_cid("changed head")
  let changed_key = key(scope, changed)
  let changed_body = publication_retirement_test_head(scope, changed, 1)
  add_original_model_state_test_row(
    database, namespace_name, changed_key, changed_body,
  )
  replace_original_model_state_test_row(
    database, namespace_name, changed_key, 1L, changed_body,
  )
  let mut bodies = 0
  let mut known_current = 0
  fn page(after) {
    client_read_node_publication_retirement_page(
      journal,
      "local",
      scope,
      after,
      _ => {
        bodies += 1
        true
      },
      () => known_current += 1,
    ).unwrap()
  }
  let first = page("")
  assert_true(first.next is Some(_))
  assert_true(first.run_definitions.length() < 67)
  assert_true(bodies <= NODE_RESULT_RECOVERY_PAGE)
  let second = page(first.next.unwrap())
  assert_true(second.next is None)
  let selected = first.run_definitions
    .iter()
    .concat(second.run_definitions.iter())
    .collect()
  selected.sort()
  expected.sort()
  assert_eq(selected, expected)
  assert_eq(bodies, 69)
  assert_eq(known_current, 4)
}

///|
extern "js" fn test_publication_delivery_request(
  definition : String,
) -> ExplorerHostValue =
  #|definition => Object.freeze({indexKey: Object.freeze({runDefinitionCid: definition})})

///|
extern "js" fn test_publication_delivery_close_pending(
  pending : () -> Bool,
) -> @node_journal.HostError =
  #|pending => Object.assign(new Error("cleanup pending"), {cleanupHandle: {status: () => ({pending: pending()})}})

///|
test "publication retirement waits for the exact admitted delivery through its close" {
  let owners = client_node_published_delivery_owners()
  let first = publication_retirement_test_cid("selected delivery")
  let other = publication_retirement_test_cid("other delivery")
  assert_true(owners.client_node_published_delivery_idle(first))
  let delivery = owners.begin(test_publication_delivery_request(first))
  assert_false(owners.client_node_published_delivery_idle(first))
  assert_true(owners.client_node_published_delivery_idle(other))
  let pending = Ref(true)
  delivery.pending_cleanup = Some(
    test_publication_delivery_close_pending(() => pending.val),
  )
  assert_false(owners.client_node_published_delivery_idle(first))
  pending.val = false
  assert_true(owners.client_node_published_delivery_idle(first))
  let another = owners.begin(test_publication_delivery_request(other))
  assert_false(owners.client_node_published_delivery_idle(other))
  owners.returned(another)
  assert_true(owners.client_node_published_delivery_idle(other))
}
