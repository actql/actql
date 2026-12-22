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
    setup.read,
  ).unwrap()
  assert_eq(selected.namespace_id, "local")
  assert_eq(selected.store_name, "results")
  assert_eq(selected.store_authority_cid, "sha256:" + @sha.hex(bodies.store))
  assert_eq(
    selected.result_payload_bytes,
    @publication.LOCAL_SDK_RESULT_STREAM_BYTES,
  )
  assert_eq(
    selected.store_capacity_bytes,
    @publication.LOCAL_SDK_RESULT_STREAM_BYTES,
  )
  assert_true(
    admit_client_local_standard_saved_store(
      "/install",
      "local-cli",
      bodies.store,
      bodies.retention_policy,
      setup.read,
    )
    is Err(InvalidLocalRunLocation),
  )
  assert_true(
    admit_client_local_standard_saved_store(
      source,
      "local-cli",
      bodies.store,
      bodies.retention_dependencies,
      setup.read,
    )
    is Err(InvalidLocalResultRetentionPolicy),
  )
}
