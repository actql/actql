///|
#derive(Eq)
priv enum CatalogFixtureBinding {
  DirectLocal(scope~ : String, connection_revision~ : String)
  Site(key~ : String, generation~ : Int32, connection_revision~ : String)
}

///|
fn resource_catalog_fixture(connector : String) -> Catalog {
  let limits : Limits = {
    max_bytes: 16384,
    max_nodes: 512,
    max_depth: 16,
    max_members: 16,
  }
  let catalog_body = "\"commands\":[],\"connector_id\":\"\{connector}\",\"connector_version\":\"0.1\",\"contracts\":[],\"schema\":\"actql.connector_catalog/0.1\",\"source_views\":[]}"
  let catalog_cid = "sha256:" + @sha.hex(@utf8.encode("{" + catalog_body))
  let catalog_json = "{\"catalog_cid\":\"\{catalog_cid}\"," + catalog_body
  let prefix = "{\"command_contracts\":[],\"connector_capabilities\":[],\"connector_catalogs\":[\{catalog_json}],\"contract_registry\":[],"
  let suffix = "\"host_policy_profile\":{},\"mapping_contracts\":[],\"model_task_contracts\":[],\"schema_snapshots\":[],\"source_views\":[],\"version\":\"actql-check-environment/0.1\"}"
  let cid = "sha256:" + @sha.hex(@utf8.encode(prefix + suffix))
  let environment = read(
    @utf8.encode(prefix + "\"evidence_bundle_cid\":\"\{cid}\"," + suffix),
    cid,
    limits,
  ).unwrap()
  let registry = check_contract_registry(environment, limits).unwrap()
  catalog_at(check_catalog_contents(registry, limits).unwrap(), 0).unwrap()
}

///|
fn resource_catalog_account(
  columns : Map[String, ResourceCatalogColumnCapabilities],
) -> ResourceCatalogMetadata {
  let rows = @carrier.rows(
    [
      (
        @row.Unqualified("Name"),
        @value_contract.string_contract(nullable=false),
      ),
    ],
    field_set=Open,
    max_fields=8,
    max_name_bytes=128,
  ).unwrap()
  resource_catalog_metadata(@carrier.relation(rows), queryable=true, columns~)
}

///|
fn resource_catalog_issue(
  result : Result[ResourceCatalogMetadata, ResourceCatalogLookupIssue],
) -> ResourceCatalogLookupIssue {
  match result {
    Err(issue) => issue
    Ok(_) => abort("expected a Resource Catalog lookup issue")
  }
}

///|
test "Resource refresh preserves the static Catalog and each observation's column capabilities" {
  let catalog = resource_catalog_fixture("salesforce")
  let identity = catalog_identity(catalog)
  let binding = DirectLocal(scope="account-A", connection_revision="rev-1")
  let prior_metadata = resource_catalog_account({
    "Name": { filterable: Some(true), sortable: None, },
  })
  let prior = resource_catalog_snapshot(
    catalog_identity(catalog).2,
    binding~,
    observation_cid="observation-1",
    coverage=TruncatedListing,
    resources={ "Account": Described(prior_metadata) },
  )
  let refreshed_metadata = resource_catalog_account({
    "Name": { filterable: Some(false), sortable: Some(true), },
  })
  let refreshed = resource_catalog_snapshot(
    catalog_identity(catalog).2,
    binding~,
    observation_cid="observation-2",
    coverage=TruncatedListing,
    resources={ "Account": Described(refreshed_metadata) },
  )
  assert_eq(prior.catalog_cid, identity.2)
  assert_eq(refreshed.catalog_cid, identity.2)
  let selected = resource_catalog_lookup(
    prior,
    catalog_cid=catalog_identity(catalog).2,
    binding~,
    current_observation_cid="observation-1",
    name="Account",
    required_fields=["Name"][:],
  ).unwrap()
  assert_true(selected.queryable)
  let rows = @carrier.relation_rows(selected.carrier).unwrap()
  let field = @carrier.field_at(rows, 0).unwrap()
  assert_eq(field.name, @row.Unqualified("Name"))
  assert_true(field.contract is Some(_))
  assert_eq(
    resource_catalog_column(selected, "Name"),
    Some({ filterable: Some(true), sortable: None, }),
  )
  let selected = resource_catalog_lookup(
    refreshed,
    catalog_cid=catalog_identity(catalog).2,
    binding~,
    current_observation_cid="observation-2",
    name="Account",
    required_fields=["Name"][:],
  ).unwrap()
  assert_eq(
    resource_catalog_column(selected, "Name"),
    Some({ filterable: Some(false), sortable: Some(true), }),
  )
}

///|
test "Resource lookup preserves listing coverage and individual describe outcomes" {
  let catalog = resource_catalog_fixture("salesforce")
  let binding = Site(key="site-A", generation=1, connection_revision="rev-1")
  let states : Array[(ResourceCatalogCoverage, ResourceCatalogLookupIssue)] = [
    (CompleteListing, NotVisible),
    (TruncatedListing, ListingTruncated),
    (NamedResources, NotObserved),
  ]
  for (coverage, expected) in states {
    let snapshot = resource_catalog_snapshot(
      catalog_identity(catalog).2,
      binding~,
      observation_cid="observation-1",
      coverage~,
      resources={},
    )
    assert_eq(
      resource_catalog_issue(
        resource_catalog_lookup(
          snapshot,
          catalog_cid=catalog_identity(catalog).2,
          binding~,
          current_observation_cid="observation-1",
          name="Account",
          required_fields=[][:],
        ),
      ),
      expected,
    )
  }
  let snapshot = resource_catalog_snapshot(
    catalog_identity(catalog).2,
    binding~,
    observation_cid="observation-2",
    coverage=NamedResources,
    resources={
      "Account": Described(
        resource_catalog_account({
          "Name": { filterable: None, sortable: None, },
        }),
      ),
      "Contact": DescribeUnavailable,
      "Missing": DescribeNotFound,
    },
  )
  assert_eq(
    resource_catalog_issue(
      resource_catalog_lookup(
        snapshot,
        catalog_cid=catalog_identity(catalog).2,
        binding~,
        current_observation_cid="observation-2",
        name="Contact",
        required_fields=[][:],
      ),
    ),
    DescribeUnavailable,
  )
  assert_eq(
    resource_catalog_issue(
      resource_catalog_lookup(
        snapshot,
        catalog_cid=catalog_identity(catalog).2,
        binding~,
        current_observation_cid="observation-2",
        name="Missing",
        required_fields=[][:],
      ),
    ),
    DescribeNotFound,
  )
  assert_eq(
    resource_catalog_issue(
      resource_catalog_lookup(
        snapshot,
        catalog_cid=catalog_identity(catalog).2,
        binding~,
        current_observation_cid="observation-2",
        name="Account",
        required_fields=["Unknown"][:],
      ),
    ),
    FieldUnconfirmed("Unknown"),
  )
  let metadata = resource_catalog_lookup(
    snapshot,
    catalog_cid=catalog_identity(catalog).2,
    binding~,
    current_observation_cid="observation-2",
    name="Account",
    required_fields=["Name"][:],
  ).unwrap()
  assert_eq(
    resource_catalog_column(metadata, "Name"),
    Some({ filterable: None, sortable: None, }),
  )
}

///|
test "Resource lookup refuses another Catalog, connection, Site generation, or occurrence" {
  let catalog = resource_catalog_fixture("salesforce")
  let binding = Site(key="site-A", generation=1, connection_revision="rev-1")
  let snapshot = resource_catalog_snapshot(
    catalog_identity(catalog).2,
    binding~,
    observation_cid="observation-1",
    coverage=CompleteListing,
    resources={},
  )
  assert_eq(
    resource_catalog_issue(
      resource_catalog_lookup(
        snapshot,
        catalog_cid=catalog_identity(resource_catalog_fixture("github")).2,
        binding~,
        current_observation_cid="observation-1",
        name="Account",
        required_fields=[][:],
      ),
    ),
    ForeignCatalog,
  )
  for
    other in [
      Site(key="site-A", generation=2, connection_revision="rev-1"),
      Site(key="site-A", generation=1, connection_revision="rev-2"),
      DirectLocal(scope="account-A", connection_revision="rev-1"),
    ] {
    assert_eq(
      resource_catalog_issue(
        resource_catalog_lookup(
          snapshot,
          catalog_cid=catalog_identity(catalog).2,
          binding=other,
          current_observation_cid="observation-1",
          name="Account",
          required_fields=[][:],
        ),
      ),
      ForeignBinding,
    )
  }
  assert_eq(
    resource_catalog_issue(
      resource_catalog_lookup(
        snapshot,
        catalog_cid=catalog_identity(catalog).2,
        binding~,
        current_observation_cid="observation-2",
        name="Account",
        required_fields=[][:],
      ),
    ),
    SupersededObservation,
  )
}
