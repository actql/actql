///|
// Project the exact named sync and receipt inside the existing Describe
// construction frame. The Local observation stays within this stage.
fn project_installed_effect_catalog(
  sync : @catalog.CatalogSync,
  binding : @catalog.LocalCatalogObservationBinding,
  resource : String,
  kind : String,
  use_cid : String,
  digest : String,
  max_bytes : Int32,
) -> @catalog.CatalogObservation? {
  guard @catalog.catalog_sync_is_named(sync) &&
    @catalog.catalog_sync_resource(sync, resource) is Ok(metadata) &&
    (match kind {
      "create" => metadata.createable
      "update" => metadata.updateable
      "upsert" => metadata.createable && metadata.updateable
      _ => false
    }) else {
    return None
  }
  @catalog.prepare_local_catalog_observation(
    sync,
    binding,
    "",
    [Some(use_cid)],
    [Some(digest)],
    max_bytes,
  ).to_option()
}

///|
test "Registered Local Describe binds the original named metadata and use to its Account" {
  let cid = (digit : String) => "sha256:" + digit.repeat(64)
  let binding : @catalog.LocalCatalogObservationBinding = {
    account_configuration_cid: cid("1"),
    account_id: "original-account",
    authority_scope_cid: cid("2"),
    client_request_intent_cid: cid("3"),
    client_request_scope_cid: cid("4"),
    host_adoption_cid: cid("5"),
    run_invocation_cid: cid("6"),
    connection_revision: "connection-original",
    connector_registration: "salesforce",
    connector_revision: "salesforce/0.1",
    environment: "local",
    namespace_id: "namespace-original",
    org_id: "00D000000000001EAA",
    principal: "operator",
    resource_origin: "https://example.invalid",
    sync_occurrence: "describe-original",
  }
  let limits : @catalog.DescribeLimits = {
    max_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
    max_fields: 20,
    max_name_units: 1024,
  }
  let sync = @catalog.begin_named_catalog_sync(["Account"]).unwrap()
  let body = @utf8.encode(
    (
      #|{"name":"Account","queryable":true,"updateable":true,"fields":[{"name":"Id","type":"id","nillable":false}]}
    ),
  )
  @catalog.accept_catalog_http_describe(
    sync,
    "Account",
    true,
    200,
    body,
    limits,
    RequireMetadata,
  ).unwrap()
  @catalog.finish_catalog_sync(sync).unwrap()
  let digest = @catalog.catalog_response_sha256(body)
  let use_cid = cid("7")
  let catalog = project_installed_effect_catalog(
    sync, binding, "Account", "update", use_cid, digest, 4096,
  ).unwrap()
  assert_true(
    @catalog.catalog_observation_matches_local_binding(catalog, binding),
  )
  for
    foreign in [
      { ..binding, account_configuration_cid: cid("8"), },
      { ..binding, client_request_intent_cid: cid("8"), },
      { ..binding, client_request_scope_cid: cid("8"), },
      { ..binding, run_invocation_cid: cid("8"), },
    ] {
    assert_false(
      @catalog.catalog_observation_matches_local_binding(catalog, foreign),
    )
  }
  let evidence = @catalog.catalog_observation_json(catalog)
  assert_true(evidence.contains(use_cid) && evidence.contains(digest))
  assert_true(
    project_installed_effect_catalog(
      sync, binding, "Account", "create", use_cid, digest, 4096,
    )
    is None,
  )
  assert_true(
    project_installed_effect_catalog(
      sync, binding, "Foreign", "update", use_cid, digest, 4096,
    )
    is None,
  )
  assert_true(
    project_installed_effect_catalog(
      sync,
      binding,
      "Account",
      "update",
      use_cid,
      "f".repeat(64),
      4096,
    )
    is None,
  )
  assert_true(
    project_installed_effect_catalog(
      sync, binding, "Account", "update", use_cid, digest, 64,
    )
    is None,
  )
}
