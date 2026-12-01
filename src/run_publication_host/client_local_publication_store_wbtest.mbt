///|
test "canonical Publication selection fences the admitted installation and original Store" {
  let config = b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}"
  let installation = select_client_local_journal_installation(
    local_scope_test_account(),
    initialization_fixture_account(),
    config,
    initialization_fixture_physical(),
    initialization_fixture_body(),
  ).unwrap()
  let authority = "sha256:" + "a".repeat(64)
  let request_for = target => {
    @publication.seal_publication_contract(
      "publication_request",
      "{\"namespace_id\":\"local\",\"authority_scope_cid\":\"" +
      authority +
      "\",\"run_definition_cid\":\"" +
      authority +
      "\",\"inventory\":[{\"result_definition_cid\":\"" +
      authority +
      "\",\"result_name\":\"answer\"}],\"publication_policy_cid\":\"" +
      authority +
      "\",\"publication_target_cid\":\"" +
      target +
      "\",\"requested_at\":\"2026-09-18T00:00:00.000Z\",\"version\":\"actql-publication-request/0.1\"}",
      4096,
      64,
      8,
    ).unwrap()
  }
  let request = request_for(authority)
  let request_cid = @publication.publication_contract_identity(request)
  let location : ClientLocalPublicationStorePhysical = {
    installation_root: (1UL, 2UL),
    managed_root: (7UL, 8UL),
    database: (7UL, 18446744073709551615UL),
  }
  let original = select_client_local_publication_store(
    installation, "local", authority, authority, location,
  ).unwrap()
  let binding = client_local_publication_store_binding(original)
  assert_eq(
    binding,
    client_publication_store_binding_body(
      "local", authority, 7UL, 18446744073709551615UL,
    ).unwrap(),
  )
  assert_true(
    client_local_publication_store_matches_run(
      original, installation, request, request_cid, binding, authority, location,
    ),
  )
  assert_false(
    client_local_publication_store_matches_run(
      original, installation, request, authority, binding, authority, location,
    ),
  )
  let foreign_target = request_for("sha256:" + "b".repeat(64))
  assert_false(
    client_local_publication_store_matches_run(
      original,
      installation,
      foreign_target,
      @publication.publication_contract_identity(foreign_target),
      binding,
      authority,
      location,
    ),
  )
  let reopened = select_client_local_journal_installation(
    local_scope_test_account(),
    initialization_fixture_account(),
    config,
    initialization_fixture_physical(),
    initialization_fixture_body(),
  ).unwrap()
  assert_false(
    client_local_publication_store_matches_run(
      original, reopened, request, request_cid, binding, authority, location,
    ),
  )
  let cold_store = select_client_local_publication_store(
    reopened, "local", authority, authority, location,
  ).unwrap()
  assert_true(
    client_local_publication_store_matches_run(
      cold_store, reopened, request, request_cid, binding, authority, location,
    ),
  )
  assert_false(
    client_local_publication_store_matches_run(
      original,
      installation,
      request,
      request_cid,
      binding,
      authority,
      { ..location, database: (7UL, 9UL), },
    ),
  )
  assert_false(
    client_local_publication_store_matches_run(
      original,
      installation,
      request,
      request_cid,
      binding,
      authority,
      { ..location, managed_root: (7UL, 9UL), },
    ),
  )
  assert_false(
    client_local_publication_store_matches_run(
      original,
      installation,
      request,
      request_cid,
      binding + " ",
      authority,
      location,
    ),
  )
  assert_true(
    select_client_local_publication_store(
      installation,
      "local",
      authority,
      authority,
      { ..location, installation_root: (1UL, 20UL), },
    )
    is Err(ForeignInstallation),
  )
  assert_true(
    select_client_local_publication_store(
      installation, "local", authority, "other", location,
    )
    is Err(ForeignStore),
  )
}
