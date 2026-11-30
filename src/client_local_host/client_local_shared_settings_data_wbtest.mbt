///|
test "standard saved Store uses the declaration in the original source root" {
  let source = "/install/source"
  let setup = @publication_host.client_local_product_sdk_bootstrap_originals(
    source, "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let bodies = setup.original.common
  let selected = admit_client_local_standard_saved_store(
    source,
    "local-cli",
    bodies.store,
    bodies.retention_policy,
  ).unwrap()
  assert_eq(selected.namespace_id, "local")
  assert_eq(selected.store_name, "results")
  assert_eq(selected.store_authority_cid, "sha256:" + @sha.hex(bodies.store))
  assert_true(
    admit_client_local_standard_saved_store(
      "/install",
      "local-cli",
      bodies.store,
      bodies.retention_policy,
    )
    is Err(InvalidLocalRunLocation),
  )
  assert_true(
    admit_client_local_standard_saved_store(
      source,
      "local-cli",
      bodies.store,
      bodies.retention_dependencies,
    )
    is Err(InvalidLocalResultRetentionPolicy),
  )
}
