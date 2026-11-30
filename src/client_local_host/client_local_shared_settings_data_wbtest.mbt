///|
test "shared Publication keeps the operator parent, manifest child and declared Store root" {
  let parent = "/private/local"
  let results = parent + "/results"
  let source = parent + "/source"
  assert_true(shared_publication_location_matches(parent, parent, results))
  assert_false(shared_publication_location_matches(parent, results, results))
  assert_false(
    shared_publication_location_matches(parent, parent, results + "/results"),
  )

  let sdk = @publication_host.client_local_product_sdk_bootstrap_originals(
    source, "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let store = sdk.original.common.store
  assert_true(
    @publication_host.client_local_product_store_authority_for_original(
      source, "local-cli", store,
    )
    is Ok(_),
  )
  assert_true(
    @publication_host.client_local_product_store_authority_for_original(
      parent, "local-cli", store,
    )
    is Err(_),
  )
}

///|
test "standard saved Store uses the declaration in the original source root" {
  let source = "/install/source"
  let setup = @publication_host.client_local_product_sdk_bootstrap_originals(
    source, "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let bodies = setup.original.common
  let selected = admit_client_local_standard_saved_store(
    source,
    bodies.store,
    bodies.retention_policy,
  ).unwrap()
  assert_eq(selected.namespace_id, "local")
  assert_eq(selected.store_name, "results")
  assert_eq(selected.store_authority_cid, "sha256:" + @sha.hex(bodies.store))
  assert_true(
    admit_client_local_standard_saved_store(
      "/install",
      bodies.store,
      bodies.retention_policy,
    )
    is Err(InvalidLocalRunLocation),
  )
  assert_true(
    admit_client_local_standard_saved_store(
      source,
      bodies.store,
      bodies.retention_dependencies,
    )
    is Err(InvalidLocalResultRetentionPolicy),
  )
}
