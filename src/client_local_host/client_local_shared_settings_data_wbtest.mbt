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
