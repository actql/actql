///|
// Independently authored preimages and SHA-256 pins are retained in
// scripts/fixtures/logical-update-targets/mapping-identities.json.
// These tests do not establish installation, authority, or runtime acceptance.
fn update_target_fixture(kind : String) -> @environment.MappingContractShapes {
  let wire = match kind {
    "one" =>
      (
        #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:623f74e265dcfb5d8db585547ab6f6e30aa89c6cfebddc3be637a9e2f418e223","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:c5f2a27863845a53f525724d1365e5331db1711b9b0355be51c32268939c003d","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
      )
    "multiple" =>
      (
        #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:91104be4ba0e708d32df0f56c5ba47cbfe3cdf824ea804142c7a01045a465c88","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:c5f2a27863845a53f525724d1365e5331db1711b9b0355be51c32268939c003d","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]},{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:dbfd90991ca3582e7c44127ee28281201a27b0c629ae1f4f4a3b58a75f396bd5","mapping_ref":"mapping:crm.account.other.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:other"],"selector_class":"id","write_fields":["Id"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Id":{"field":"id","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"number"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:1208f407bf69f466944f865797ce7407361d822605d1fbbb502177af4b63958f","version":"fixture","writable_fields":["Id"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
      )
    "foreign" =>
      (
        #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:1a8becd3303dc18241d72d3ef3e9829b5b9f0de6b1439e026b0a9a6c6ae61dc5","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:c5f2a27863845a53f525724d1365e5331db1711b9b0355be51c32268939c003d","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]},{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:7258fb9387bdedc40f35424be671ea9c3426d0c66f8fac56b33dcaa93bab9fea","mapping_ref":"mapping:crm.contact.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/contact","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
      )
    "zero" =>
      (
        #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:498df22ff7f912101eba2b8f05f5b1978003897e90b6e31548498664388f59ea","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:9f80c15abc9043074fb5049ea671fd9ae2d364c955378365cae6ea4bef43a8af","mapping_ref":"mapping:crm.account.create.v1","permission_rules":[{"effect_kind":"create","permissions":["scope:create"],"selector_class":"none","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
      )
    "invalid" =>
      (
        #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:7796ec28c8658138cb4ccb57ba48500fde3c33a33df5a90805bf5ff7a73730cd","host_policy_profile":{},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:c5f2a27863845a53f525724d1365e5331db1711b9b0355be51c32268939c003d","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]},{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:66c986da6089f7424441368f9e21b4b3c5de84c0009bbfb826f142737d11ffb7","mapping_ref":"mapping:crm.account.invalid.v1","permission_rules":[{"effect_kind":"invented","permissions":["scope:invented"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"name","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"fixture","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
      )
    _ => abort("unknown fixed fixture")
  }
  let expected = match kind {
    "one" =>
      "sha256:623f74e265dcfb5d8db585547ab6f6e30aa89c6cfebddc3be637a9e2f418e223"
    "multiple" =>
      "sha256:91104be4ba0e708d32df0f56c5ba47cbfe3cdf824ea804142c7a01045a465c88"
    "foreign" =>
      "sha256:1a8becd3303dc18241d72d3ef3e9829b5b9f0de6b1439e026b0a9a6c6ae61dc5"
    "zero" =>
      "sha256:498df22ff7f912101eba2b8f05f5b1978003897e90b6e31548498664388f59ea"
    "invalid" =>
      "sha256:7796ec28c8658138cb4ccb57ba48500fde3c33a33df5a90805bf5ff7a73730cd"
    _ => abort("unknown fixed fixture")
  }
  let limits : @environment.Limits = {
    max_bytes: 20000,
    max_nodes: 2000,
    max_depth: 100,
    max_members: 100,
  }
  let admitted = @environment.read(@utf8.encode(wire), expected, limits).unwrap()
  @environment.check_mapping_contract_shapes(admitted, limits, 100).unwrap()
}

///|
fn update_target_alias() -> @query_program.UpdateTargetAlias {
  {
    name: [
      { value: "salesforce", quoted: false, },
      { value: "Account", quoted: false, },
    ],
    target_ref: "connector://crm/account",
    installation_binding_cid: "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
    installation_owner_cid: "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
  }
}

///|
fn update_target_publication(
  kind : String,
) -> @query_program.UpdateTargetPublication {
  @query_program.bind_update_target_publication(
    update_target_fixture(kind),
    [update_target_alias()],
    100,
  ).unwrap()
}

///|
test "logical UPDATE selects the sole authoritative structural Mapping" {
  let publication = update_target_publication("one")
  let selected = @query_program.resolve_update_target_binding(
    publication,
    update_target_alias().name,
    None,
    100,
  ).unwrap()
  assert_eq(
    @query_program.resolved_update_target(selected),
    ("connector://crm/account", "mapping:crm.account.v1"),
  )
  assert_eq(
    @query_program.resolved_update_target_identity(selected),
    (
      "sha256:623f74e265dcfb5d8db585547ab6f6e30aa89c6cfebddc3be637a9e2f418e223",
      "sha256:c5f2a27863845a53f525724d1365e5331db1711b9b0355be51c32268939c003d",
      update_target_alias().installation_binding_cid,
    ),
  )
}

///|
test "logical UPDATE zero and missing authoritative alias refuse" {
  assert_eq(
    @query_program.resolve_update_target_binding(
      update_target_publication("zero"),
      update_target_alias().name,
      None,
      100,
    ).unwrap_err(),
    UnresolvedMapping,
  )
  let absent = @query_program.bind_update_target_publication(
    update_target_fixture("one"),
    [],
    100,
  ).unwrap()
  assert_eq(
    @query_program.resolve_update_target_binding(
      absent,
      update_target_alias().name,
      None,
      100,
    ).unwrap_err(),
    UnresolvedTarget,
  )
  let name : Array[@query.NamePart] = [
    { value: "salesforce", quoted: false, },
    { value: "Accounts", quoted: false, },
  ]
  assert_eq(
    @query_program.resolve_update_target_binding(
      update_target_publication("one"),
      name,
      None,
      100,
    ).unwrap_err(),
    UnresolvedTarget,
  )
}

///|
test "all structural candidates count despite different SET types or permissions" {
  let publication = update_target_publication("multiple")
  assert_eq(
    @query_program.resolve_update_target_binding(
      publication,
      update_target_alias().name,
      None,
      100,
    ).unwrap_err(),
    AmbiguousMapping,
  )
  for mapping in ["mapping:crm.account.v1", "mapping:crm.account.other.v1"] {
    let selected = @query_program.resolve_update_target_binding(
      publication,
      update_target_alias().name,
      Some({ value: mapping, quoted: true, }),
      100,
    ).unwrap()
    assert_eq(
      @query_program.resolved_update_target(selected),
      ("connector://crm/account", mapping),
    )
  }
}

///|
test "explicit logical UPDATE Mapping must match the concrete target" {
  let publication = update_target_publication("foreign")
  for
    mapping in [
      "mapping:crm.contact.v1", "mapping:missing.v1", "Mapping:crm.account.v1",
    ] {
    assert_eq(
      @query_program.resolve_update_target_binding(
        publication,
        update_target_alias().name,
        Some({ value: mapping, quoted: true, }),
        100,
      ).unwrap_err(),
      UnresolvedMapping,
    )
  }
}

///|
test "conflicting positive aliases do not choose the first installation" {
  let target_alias = update_target_alias()
  let publication = @query_program.bind_update_target_publication(
    update_target_fixture("one"),
    [target_alias, target_alias],
    100,
  ).unwrap()
  assert_eq(
    @query_program.resolve_update_target_binding(
      publication,
      target_alias.name,
      None,
      100,
    ).unwrap_err(),
    AmbiguousTarget,
  )
}

///|
test "malformed hidden Mapping rules cannot disappear from candidate coverage" {
  assert_eq(
    @query_program.bind_update_target_publication(
      update_target_fixture("invalid"),
      [update_target_alias()],
      100,
    ).unwrap_err(),
    InvalidPublication,
  )
}

///|
test "logical UPDATE candidate work is bounded before traversal" {
  let mappings = update_target_fixture("one")
  assert_eq(
    @query_program.bind_update_target_publication(
      mappings,
      [update_target_alias()],
      7,
    ).unwrap_err(),
    WorkLimit,
  )
  let publication = @query_program.bind_update_target_publication(
    mappings,
    [update_target_alias()],
    8,
  ).unwrap()
  assert_eq(
    @query_program.resolve_update_target_binding(
      publication,
      update_target_alias().name,
      None,
      5,
    ).unwrap_err(),
    WorkLimit,
  )
  assert_true(
    @query_program.resolve_update_target_binding(
      publication,
      update_target_alias().name,
      None,
      6,
    )
    is Ok(_),
  )
}

///|
test "logical UPDATE publication owns alias arrays" {
  let target_alias = update_target_alias()
  let aliases = [target_alias]
  let publication = @query_program.bind_update_target_publication(
    update_target_fixture("one"),
    aliases,
    100,
  ).unwrap()
  aliases.clear()
  target_alias.name.clear()
  let name = update_target_alias().name
  assert_true(
    @query_program.resolve_update_target_binding(publication, name, None, 100)
    is Ok(_),
  )
}

///|
test "logical UPDATE lowers to the same explicit concrete Program" {
  let suffix = " FROM RESULT updates ID x SET (Name = y)"
  let prefix = "FROM pair |> RESULT updates |> EFFECT UPDATE "
  let full = @query_program.compile(
    @query.parse_query(
      prefix +
      "TARGET 'connector://crm/account' MAPPING `mapping:crm.account.v1`" +
      suffix,
      syntax_limits(),
    ).unwrap(),
    pair_context(),
    construction_limits(),
  ).unwrap()
  let expected = @program.parse(
    (
      #|{"version":"actql/0.1","id":"fixture.pipe_slots","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"x":{"type":"number","nullable":false},"y":{"type":"number","nullable":false}},"rows":[{"x":7,"y":9}]},"as":"aql_script_seed_1"},{"from":"aql_script_seed_1","select":["x","y"],"as":"aql_script_result"}],"results":{"rows":{"from":"aql_script_result","fields":["x","y"]}},"effects":{"aql_update_effect":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"x","set":{"Name":{"field":"y"}}}}}}],"results":{"updates":{"from":{"stage":"main","result":"rows"}}}}
    ),
    construction_limits().program,
    format=Json,
  ).unwrap()
  assert_eq(semantic(full), semantic(expected))
  for
    target in [
      "salesforce.Account", "salesforce.Account MAPPING `mapping:crm.account.v1`",
    ] {
    let short = @query_program.compile(
      @query.parse_query(prefix + target + suffix, syntax_limits()).unwrap(),
      pair_context(),
      construction_limits(),
      update_targets=Some(update_target_publication("one")),
    ).unwrap()
    assert_eq(semantic(short), semantic(full))
  }
  assert_true(
    @query_program.compile(
      @query.parse_query(
        prefix + "salesforce.Account" + suffix,
        syntax_limits(),
      ).unwrap(),
      pair_context(),
      construction_limits(),
    )
    is Err(UpdateTargetBinding(UnresolvedTarget)),
  )
}

///|
test "common UPDATE publication rejects a foreign or replaced environment" {
  let mappings = update_target_fixture("one")
  let wire = @environment.mapping_shape_environment(mappings)
  let environment = @check.checking_environment(
    wire,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  let publication = "{\"aliases\":[],\"environmentCid\":\"" +
    @environment.cid(wire) +
    "\",\"updateTargets\":[{\"name\":\"salesforce.Account\",\"targetRef\":\"connector://crm/account\",\"installationBindingCid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"installationOwnerCid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\"}]}"
  assert_true(
    @source_publication.published_update_targets(environment, publication).unwrap()
    is Some(_),
  )
  let foreign = publication.replace(
    old=@environment.cid(wire),
    new="sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  )
  assert_true(
    @source_publication.published_update_targets(environment, foreign) is Err(_),
  )
  let replaced = @check.checking_environment(
    @environment.mapping_shape_environment(update_target_fixture("multiple")),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  assert_true(
    @source_publication.published_update_targets(replaced, publication)
    is Err(_),
  )
}

///|
test "concrete UPDATE binding shares installed selection without alias lookup" {
  let mappings = update_target_fixture("multiple")
  let publication = @query_program.bind_update_target_publication(
    mappings,
    [update_target_alias()],
    100,
  ).unwrap()
  let selected = @query_program.resolve_concrete_update_target_binding(
    publication, "connector://crm/account", "mapping:crm.account.v1", 100,
  ).unwrap()
  let logical = @query_program.resolve_update_target_binding(
    publication,
    update_target_alias().name,
    Some({ value: "mapping:crm.account.v1", quoted: true, }),
    100,
  ).unwrap()
  assert_eq(
    @query_program.resolved_update_target(selected),
    @query_program.resolved_update_target(logical),
  )
  assert_eq(
    @query_program.resolved_update_target_identity(selected),
    @query_program.resolved_update_target_identity(logical),
  )
  assert_eq(
    @query_program.resolved_update_target_owner_cid(selected),
    @query_program.resolved_update_target_owner_cid(logical),
  )
  assert_true(
    physical_equal(
      @query_program.update_target_publication_environment(publication),
      @environment.mapping_shape_environment(mappings),
    ),
  )
  assert_eq(
    @query_program.resolve_concrete_update_target_binding(
      publication, "connector://other/account", "mapping:crm.account.v1", 100,
    ).unwrap_err(),
    UnresolvedTarget,
  )
  assert_eq(
    @query_program.resolve_concrete_update_target_binding(
      publication, "connector://crm/account", "mapping:missing.v1", 100,
    ).unwrap_err(),
    UnresolvedMapping,
  )
}

///|
test "concrete UPDATE never chooses conflicting original installed owners" {
  let target_alias = update_target_alias()
  let equivalent = {
    ..target_alias,
    name: [
      { value: "other", quoted: false, },
      { value: "name", quoted: false, },
    ],
  }
  let publication = @query_program.bind_update_target_publication(
    update_target_fixture("one"),
    [target_alias, equivalent],
    100,
  ).unwrap()
  assert_true(
    @query_program.resolve_concrete_update_target_binding(
      publication,
      target_alias.target_ref,
      "mapping:crm.account.v1",
      100,
    )
    is Ok(_),
  )
  let conflicting = {
    ..equivalent,
    installation_owner_cid: "sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
  }
  let publication = @query_program.bind_update_target_publication(
    update_target_fixture("one"),
    [target_alias, conflicting],
    100,
  ).unwrap()
  assert_eq(
    @query_program.resolve_concrete_update_target_binding(
      publication,
      target_alias.target_ref,
      "mapping:crm.account.v1",
      100,
    ).unwrap_err(),
    AmbiguousTarget,
  )
  assert_eq(
    @query_program.resolve_concrete_update_target_binding(
      publication,
      target_alias.target_ref,
      "mapping:crm.account.v1",
      1,
    ).unwrap_err(),
    WorkLimit,
  )
}

///|
test "logical UPDATE resolves authoritative target before private ID and SET capture" {
  let prefix = "FROM pair |> EFFECT UPDATE salesforce.Account ID missing SET (Name = missing + 1)"
  let parsed = @query.parse_query(prefix, syntax_limits()).unwrap()
  assert_true(
    @query_program.compile(parsed, pair_context(), construction_limits())
    is Err(UpdateTargetBinding(UnresolvedTarget)),
  )
  assert_true(
    @query_program.compile(
      parsed,
      pair_context(),
      construction_limits(),
      update_targets=Some(update_target_publication("multiple")),
    )
    is Err(UpdateTargetBinding(AmbiguousMapping)),
  )
}

///|
test "frontend retains the exact target publication for either authored form" {
  let publication = update_target_publication("one")
  let prefix = "FROM pair |> RESULT updates |> EFFECT UPDATE "
  let suffix = " FROM RESULT updates ID x SET (Name = y)"
  for
    target in [
      "salesforce.Account", "TARGET 'connector://crm/account' MAPPING `mapping:crm.account.v1`",
    ] {
    let lowered = @frontend.lower(
      prefix + target + suffix,
      @frontend.Text,
      Some(pair_context()),
      update_targets=Some(publication),
    ).unwrap()
    assert_true(physical_equal(lowered.update_targets.unwrap(), publication))
    assert_true(lowered.program is Some(_))
  }
  let legacy = @frontend.lower(
    prefix +
    "TARGET 'connector://crm/account' MAPPING `mapping:crm.account.v1`" +
    suffix,
    @frontend.Text,
    Some(pair_context()),
  ).unwrap()
  assert_true(legacy.update_targets is None)
}

///|
test "empty logical UPDATE publication retains absent-context semantics" {
  let wire = @environment.mapping_shape_environment(
    update_target_fixture("invalid"),
  )
  let environment = @check.checking_environment(
    wire,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  let publication = "{\"aliases\":[],\"environmentCid\":\"" +
    @environment.cid(wire) +
    "\",\"updateTargets\":[]}"
  assert_true(
    @source_publication.published_update_targets(environment, publication).unwrap()
    is None,
  )
}
