///|
// Independent SHA-256 preimages: scripts/fixtures/store-targets/identities.json.
// No production selector, ReferenceIssuer, installation or I/O is exercised.
fn store_target_fixture(
  kind : String,
) -> (@environment.MappingContractShapes, @environment.CatalogContents) {
  let (wire, expected) = match kind {
    "relation" =>
      (
        (
          #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:72bcd8da7d4e7e4b8bf2d9245d7ca27aa12ca830c8850b2ae2ff3ac1a8191a7a","commands":[],"connector_id":"storage","connector_version":"fixture-1","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"storage","connector_version":"fixture-1"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:cca7401a5902985aa7eee89fcd41bfc40c179835c2867f6d9deba27cae8ca5ec","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:7fae723f1acb3a3f12a119e694093026b43df030207845a6ca4c6376ee26f635","mapping_ref":"mapping:fixture.archive.v1","permission_rules":[{"effect_kind":"store","permissions":["scope:write"],"selector_class":"none","write_fields":["id","value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bd89154b566792abefae13b781921bdb85725e117f241b99ce245d14d0efa37a","version":"fixture-1","writable_fields":["id","value"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
        ),
        "sha256:cca7401a5902985aa7eee89fcd41bfc40c179835c2867f6d9deba27cae8ca5ec",
      )
    "object" =>
      (
        (
          #|{"command_contracts":[{"command_id":"command:fixture.upload.v1","connector_id":"storage","contract_cid":"sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94","schema":"actql.command_contract/0.1","target":{"cardinality":"single","resource_kind":"file"},"version":"fixture-1"}],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:1442d63d3e52158944b356d5edd1c448628d4d277653c1a6d86d4906fe358ea7","commands":[{"command_id":"command:fixture.upload.v1","connector_id":"storage","contract_cid":"sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94","schema":"actql.command_contract/0.1","target":{"cardinality":"single","resource_kind":"file"},"version":"fixture-1"}],"connector_id":"storage","connector_version":"fixture-1","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"storage","connector_version":"fixture-1"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:bb2e3910304842b946e1f9a377f6213546474ac6fd652064f20d07343ef8f28d","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:68800b14080ec66a048fbc8e4c643cdc4a8b68ba3c91b29ac0d454ab6750c5bb","mapping_ref":"mapping:fixture.archive.v1","permission_rules":[{"effect_kind":"store","permissions":["scope:write"],"selector_class":"none","write_fields":["id","value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","store_command":{"catalog_cid":"sha256:1442d63d3e52158944b356d5edd1c448628d4d277653c1a6d86d4906fe358ea7","command_contract_cid":"sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94","command_ref":"command:fixture.upload.v1"},"target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bd89154b566792abefae13b781921bdb85725e117f241b99ce245d14d0efa37a","version":"fixture-1","writable_fields":["id","value"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
        ),
        "sha256:bb2e3910304842b946e1f9a377f6213546474ac6fd652064f20d07343ef8f28d",
      )
    "ambiguous" =>
      (
        (
          #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:72bcd8da7d4e7e4b8bf2d9245d7ca27aa12ca830c8850b2ae2ff3ac1a8191a7a","commands":[],"connector_id":"storage","connector_version":"fixture-1","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"storage","connector_version":"fixture-1"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:f7364137b42c73c1cfbb7b9628fbd10c9d0ce1138f35f0de32b3ce976eed6587","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:c3e930e3c01e785717226229265775e481b4b67fa0586acd233a384c38237706","mapping_ref":"mapping:fixture.other.v1","permission_rules":[{"effect_kind":"store","permissions":["scope:other"],"selector_class":"none","write_fields":["id","value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:e33336737c8eaa9a7b76efeb383cc72b102f5a19086ff6b047e393524a7b57a5","version":"fixture-1","writable_fields":["id","value"]},{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:7fae723f1acb3a3f12a119e694093026b43df030207845a6ca4c6376ee26f635","mapping_ref":"mapping:fixture.archive.v1","permission_rules":[{"effect_kind":"store","permissions":["scope:write"],"selector_class":"none","write_fields":["id","value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bd89154b566792abefae13b781921bdb85725e117f241b99ce245d14d0efa37a","version":"fixture-1","writable_fields":["id","value"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
        ),
        "sha256:f7364137b42c73c1cfbb7b9628fbd10c9d0ce1138f35f0de32b3ce976eed6587",
      )
    "nonstore" =>
      (
        (
          #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:72bcd8da7d4e7e4b8bf2d9245d7ca27aa12ca830c8850b2ae2ff3ac1a8191a7a","commands":[],"connector_id":"storage","connector_version":"fixture-1","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"storage","connector_version":"fixture-1"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:e3c8ba7a9d71f2ed618dee1aa83b19af24d415aaa6dc13087fbf5b481554e325","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:62422e107be993ac00f781da58343eb949b862add08d55da06888a93d53a12ff","mapping_ref":"mapping:fixture.archive.v1","permission_rules":[{"effect_kind":"create","permissions":["scope:write"],"selector_class":"none","write_fields":["id","value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bd89154b566792abefae13b781921bdb85725e117f241b99ce245d14d0efa37a","version":"fixture-1","writable_fields":["id","value"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
        ),
        "sha256:e3c8ba7a9d71f2ed618dee1aa83b19af24d415aaa6dc13087fbf5b481554e325",
      )
    "foreignCatalog" =>
      (
        (
          #|{"command_contracts":[{"command_id":"command:fixture.upload.v1","connector_id":"storage","contract_cid":"sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94","schema":"actql.command_contract/0.1","target":{"cardinality":"single","resource_kind":"file"},"version":"fixture-1"}],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:1442d63d3e52158944b356d5edd1c448628d4d277653c1a6d86d4906fe358ea7","commands":[{"command_id":"command:fixture.upload.v1","connector_id":"storage","contract_cid":"sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94","schema":"actql.command_contract/0.1","target":{"cardinality":"single","resource_kind":"file"},"version":"fixture-1"}],"connector_id":"storage","connector_version":"fixture-1","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"fixture","connector_id":"storage","connector_version":"fixture-1"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:a05bf50cfd5f02a7c8ad458a375b846b9c1e08285f91dd154eedc38a034f0790","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:6960590acec3fcbd045e40dbb94ec08f77c3a2d271943b019a8ada57283a3208","conversions":[],"mapping_contract_cid":"sha256:4f9dcb10dce16185b27e3609278cf732714a788aeefa39840fa5589cf0f4ab97","mapping_ref":"mapping:fixture.archive.v1","permission_rules":[{"effect_kind":"store","permissions":["scope:write"],"selector_class":"none","write_fields":["id","value"]}],"primary_identity":"id","required_fields":["id","value"],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"id":{"field":"id","null_behavior":"reject"},"value":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","store_command":{"catalog_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","command_contract_cid":"sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94","command_ref":"command:fixture.upload.v1"},"target_ref":"connector://storage/archive","target_schema":{"additional_properties":false,"fields":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bd89154b566792abefae13b781921bdb85725e117f241b99ce245d14d0efa37a","version":"fixture-1","writable_fields":["id","value"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
        ),
        "sha256:a05bf50cfd5f02a7c8ad458a375b846b9c1e08285f91dd154eedc38a034f0790",
      )
    _ => abort("unknown independent STORE fixture")
  }
  let limits : @environment.Limits = {
    max_bytes: 40000,
    max_nodes: 4000,
    max_depth: 100,
    max_members: 100,
  }
  let environment = @environment.read(@utf8.encode(wire), expected, limits).unwrap()
  let shapes = @environment.check_mapping_contract_shapes(
    environment, limits, 1000,
  ).unwrap()
  let catalogs = @environment.check_catalog_contents(
    @environment.check_contract_registry(environment, limits).unwrap(),
    limits,
  ).unwrap()
  (shapes, catalogs)
}

///|
fn store_target_alias() -> @query_program.UpdateTargetAlias {
  {
    name: [
      { value: "storage", quoted: false, },
      { value: "archive", quoted: false, },
    ],
    target_ref: "connector://storage/archive",
    installation_binding_cid: "sha256:" + "d".repeat(64),
    installation_owner_cid: "sha256:" + "e".repeat(64),
  }
}

///|
fn store_target_publication(
  kind : String,
) -> @query_program.StoreTargetPublication {
  let (mappings, catalogs) = store_target_fixture(kind)
  @query_program.bind_store_target_publication(
    mappings,
    catalogs,
    [store_target_alias()],
    1000,
  ).unwrap()
}

///|
test "STORE relation selection retains original environment and installation" {
  let (mappings, catalogs) = store_target_fixture("relation")
  let publication = @query_program.bind_store_target_publication(
    mappings,
    catalogs,
    [store_target_alias()],
    1000,
  ).unwrap()
  let selected = @query_program.resolve_store_target_binding(
    publication,
    store_target_alias().name,
    100,
  ).unwrap()
  assert_eq(
    @query_program.resolved_store_target(selected),
    ("connector://storage/archive", "mapping:fixture.archive.v1"),
  )
  assert_eq(
    @query_program.resolved_store_target_identity(selected),
    (
      "sha256:cca7401a5902985aa7eee89fcd41bfc40c179835c2867f6d9deba27cae8ca5ec",
      "sha256:7fae723f1acb3a3f12a119e694093026b43df030207845a6ca4c6376ee26f635",
      store_target_alias().installation_binding_cid,
      store_target_alias().installation_owner_cid,
    ),
  )
  assert_true(@query_program.resolved_store_target_command(selected) is None)
  assert_true(
    physical_equal(
      @query_program.store_target_publication_catalogs(publication),
      catalogs,
    ),
  )
  assert_true(
    physical_equal(
      @query_program.store_target_publication_environment(publication),
      @environment.mapping_shape_environment(mappings),
    ),
  )
  assert_true(
    physical_equal(
      @query_program.resolved_store_target_mapping(selected),
      @environment.mapping_shape_at(mappings, 0).unwrap(),
    ),
  )
}

///|
test "STORE object selection retains the complete original Mapping Command pair" {
  let publication = store_target_publication("object")
  let selected = @query_program.resolve_store_target_binding(
    publication,
    store_target_alias().name,
    100,
  ).unwrap()
  let pair = @query_program.resolved_store_target_command(selected).unwrap()
  assert_true(
    physical_equal(
      @environment.store_command_mapping(pair),
      @query_program.resolved_store_target_mapping(selected),
    ),
  )
  let target = @environment.store_command_target(pair)
  assert_eq(@environment.command_target_id(target), "command:fixture.upload.v1")
  assert_eq(@environment.command_target_resource_kind(target), "file")
  assert_eq(
    @environment.command_target_cid(target),
    "sha256:2024e0f48c6f29f89e2c602a46923697183b70ff9fb2be1db847a1374c630c94",
  )
  assert_eq(
    @query_program.resolved_store_target_identity(selected),
    (
      "sha256:bb2e3910304842b946e1f9a377f6213546474ac6fd652064f20d07343ef8f28d",
      "sha256:68800b14080ec66a048fbc8e4c643cdc4a8b68ba3c91b29ac0d454ab6750c5bb",
      store_target_alias().installation_binding_cid,
      store_target_alias().installation_owner_cid,
    ),
  )
}

///|
test "STORE counts every structural Mapping before SET types or grants" {
  assert_eq(
    @query_program.resolve_store_target_binding(
      store_target_publication("ambiguous"),
      store_target_alias().name,
      100,
    ).unwrap_err(),
    AmbiguousMapping,
  )
  assert_eq(
    @query_program.resolve_store_target_binding(
      store_target_publication("nonstore"),
      store_target_alias().name,
      100,
    ).unwrap_err(),
    UnresolvedMapping,
  )
  let publication = store_target_publication("relation")
  let absent : Array[@query.NamePart] = [
    { value: "storage", quoted: false, },
    { value: "other", quoted: false, },
  ]
  assert_eq(
    @query_program.resolve_store_target_binding(publication, absent, 100).unwrap_err(),
    UnresolvedTarget,
  )
}

///|
test "STORE publication owns alias arrays and refuses duplicate logical targets" {
  let (mappings, catalogs) = store_target_fixture("relation")
  let target_alias = store_target_alias()
  let aliases = [target_alias]
  let publication = @query_program.bind_store_target_publication(
    mappings, catalogs, aliases, 1000,
  ).unwrap()
  aliases.clear()
  target_alias.name.clear()
  assert_true(
    @query_program.resolve_store_target_binding(
      publication,
      store_target_alias().name,
      100,
    )
    is Ok(_),
  )
  let target_alias = store_target_alias()
  let duplicate = @query_program.bind_store_target_publication(
    mappings,
    catalogs,
    [target_alias, target_alias],
    1000,
  ).unwrap()
  assert_eq(
    @query_program.resolve_store_target_binding(
      duplicate,
      target_alias.name,
      100,
    ).unwrap_err(),
    AmbiguousTarget,
  )
}

///|
test "STORE rejects a copied equal CID environment and malformed publication" {
  let (mappings, catalogs) = store_target_fixture("relation")
  let (_, copied_catalogs) = store_target_fixture("relation")
  assert_eq(
    @query_program.bind_store_target_publication(
      mappings,
      copied_catalogs,
      [store_target_alias()],
      1000,
    ).unwrap_err(),
    ForeignEnvironment,
  )
  let invalid = { ..store_target_alias(), installation_owner_cid: "not-a-cid", }
  assert_eq(
    @query_program.bind_store_target_publication(
      mappings,
      catalogs,
      [invalid],
      1000,
    ).unwrap_err(),
    InvalidPublication,
  )
  assert_eq(
    @query_program.bind_store_target_publication(
      mappings,
      catalogs,
      [store_target_alias()],
      -1,
    ).unwrap_err(),
    InvalidPublication,
  )
}

///|
test "STORE publication and resolution charge their complete bounded inventory" {
  let (mappings, catalogs) = store_target_fixture("object")
  let aliases = [store_target_alias()]
  let publication = @query_program.bind_store_target_publication(
    mappings, catalogs, aliases, 1000,
  ).unwrap()
  let exact = @query_program.store_target_publication_work(publication)
  // Alias(3), Mapping(1), writable(2), rule(1), fields(2), permission(1), Catalog and Command(2).
  assert_eq(exact, 12)
  assert_true(
    @query_program.bind_store_target_publication(
      mappings, catalogs, aliases, exact,
    )
    is Ok(_),
  )
  assert_eq(
    @query_program.bind_store_target_publication(
      mappings,
      catalogs,
      aliases,
      exact - 1,
    ).unwrap_err(),
    WorkLimit,
  )
  // Two name parts on each side, one comparison, and one candidate.
  assert_true(
    @query_program.resolve_store_target_binding(publication, aliases[0].name, 6)
    is Ok(_),
  )
  assert_eq(
    @query_program.resolve_store_target_binding(publication, aliases[0].name, 5).unwrap_err(),
    WorkLimit,
  )
  assert_true(
    @query_program.resolve_concrete_store_target_binding(
      publication,
      aliases[0].target_ref,
      "mapping:fixture.archive.v1",
      2,
    )
    is Ok(_),
  )
  assert_eq(
    @query_program.resolve_concrete_store_target_binding(
      publication,
      aliases[0].target_ref,
      "mapping:fixture.archive.v1",
      1,
    ).unwrap_err(),
    WorkLimit,
  )
}

///|
test "STORE concrete occurrence retains the original Mapping and installation" {
  let publication = store_target_publication("ambiguous")
  let selected = @query_program.resolve_concrete_store_target_binding(
    publication, "connector://storage/archive", "mapping:fixture.archive.v1", 100,
  ).unwrap()
  assert_eq(
    @query_program.resolved_store_target(selected),
    ("connector://storage/archive", "mapping:fixture.archive.v1"),
  )
  assert_eq(
    @query_program.resolve_concrete_store_target_binding(
      publication, "connector://other/archive", "mapping:fixture.archive.v1", 100,
    ).unwrap_err(),
    UnresolvedTarget,
  )
  assert_eq(
    @query_program.resolve_concrete_store_target_binding(
      publication, "connector://storage/archive", "mapping:fixture.missing.v1", 100,
    ).unwrap_err(),
    UnresolvedMapping,
  )
  let target_alias = store_target_alias()
  let equivalent = {
    ..target_alias,
    name: [{ value: "other", quoted: false, }],
  }
  let (mappings, catalogs) = store_target_fixture("object")
  let publication = @query_program.bind_store_target_publication(
    mappings,
    catalogs,
    [target_alias, equivalent],
    1000,
  ).unwrap()
  assert_true(
    @query_program.resolve_concrete_store_target_binding(
      publication,
      target_alias.target_ref,
      "mapping:fixture.archive.v1",
      100,
    )
    is Ok(_),
  )
  let foreign = {
    ..equivalent,
    installation_owner_cid: "sha256:" + "f".repeat(64),
  }
  let publication = @query_program.bind_store_target_publication(
    mappings,
    catalogs,
    [target_alias, foreign],
    1000,
  ).unwrap()
  assert_eq(
    @query_program.resolve_concrete_store_target_binding(
      publication,
      target_alias.target_ref,
      "mapping:fixture.archive.v1",
      100,
    ).unwrap_err(),
    AmbiguousTarget,
  )
}

///|
test "STORE invalid published Command cannot fall back to relation materialization" {
  let (mappings, catalogs) = store_target_fixture("foreignCatalog")
  assert_eq(
    @query_program.bind_store_target_publication(
      mappings,
      catalogs,
      [store_target_alias()],
      1000,
    ).unwrap_err(),
    InvalidPublication,
  )
}
