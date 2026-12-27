///|
test "an installed HTTP list funds its selected Catalog on the original Read" {
  let profile = installed_http_source_profile(http_source_site_fixture("1", ""))
  let adoption : InstalledHttpSourceAdoption = {
    profile,
    origin: "https://service.example",
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (_, _) => true,
  }
  let assemble = adoption => {
    installed_http_list_catalog(
      adoption,
      "directory",
      [fixture_declared_http_list()],
      {
        name: "directory:identity",
        route: FixedPath("/identity", ExactPath),
        verb: JsonPost,
        metadata: NoMetadataAuthorization,
        request_headers: [],
        response_headers: [],
      },
    )
  }
  guard assemble(adoption).unwrap().catalog is AdoptedDeclaration(original) else {
    fail("the ordinary list must produce a Catalog for adoption")
  }
  let prefix = "{\"command_contracts\":[],\"connector_capabilities\":[],\"connector_catalogs\":[" +
    original.catalog +
    "],\"contract_registry\":[],"
  let suffix = "\"host_policy_profile\":{},\"mapping_contracts\":[],\"model_task_contracts\":[],\"schema_snapshots\":[],\"source_views\":[],\"version\":\"actql-check-environment/0.1\"}"
  let cid = "sha256:" + @sha.hex(@utf8.encode(prefix + suffix))
  let bytes = @utf8.encode(
    prefix + "\"evidence_bundle_cid\":\"" + cid + "\"," + suffix,
  )
  let environment = @environment.read(bytes, cid, {
    max_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
    max_members: 32,
  }).unwrap()
  let charges = []
  let loan = @row_source_host.adopted_relation_catalog_read(
    environment,
    bytes,
    (retained, execution, survives) => {
      charges.push((retained, execution, survives))
      true
    },
  )
  let adopted = profile
    .with_adopted_relation_catalog(Some(loan), profile => {
      assemble({ ..adoption, profile, fund: (_, _) => false, })
    })
    .unwrap()
  guard adopted.catalog is AdoptedDeclaration(catalog) else {
    fail("the same list must use its adopted Catalog")
  }
  assert_eq(catalog.catalog_cid, original.catalog_cid)
  assert_eq(catalog.view_bodies, original.view_bodies)
  assert_eq(charges.length(), 3)
  let (retained, work, survives) = charges[1]
  assert_true(retained > 0L && work > retained && !survives)
  assert_eq(charges[2], (retained, retained, true))
}
