///|
test "Salesforce effect declarations project the admitted serial and collection writes" {
  let registry = @connector.prepare_capability_registry(
    [
      {
        name: "salesforce",
        acquisition: false,
        fixed_compute: false,
        effect: true,
      },
    ],
    1,
    32,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let installed = @connector.install_capability_implementations(
    registry,
    [(registration, "original driver")],
    1,
  ).unwrap()
  let resource = "ActQL_Test_Record__c"
  let describe = @utf8.encode(
    (
      #|{"name":"ActQL_Test_Record__c","createable":true,"updateable":true,"fields":[{"name":"External_Key__c","type":"string","nillable":false,"defaultedOnCreate":false,"createable":true,"externalId":true,"unique":true,"caseSensitive":true},{"name":"Optional_Value__c","type":"string","nillable":true,"defaultedOnCreate":false,"createable":true,"updateable":true}]}
    ),
  )
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id: "namespace-a",
    principal: "principal-a",
    environment: "test",
    connection_revision: "connection-revision-a",
    org_id: "00D000000000001EAA",
    site_key: "site-a",
    site_generation: 4,
    connector_registration: "salesforce",
    connector_revision: "salesforce/test-revision",
    resource_origin: "https://example.invalid",
    run_invocation_cid: "sha256:" + "a".repeat(64),
    dispatch_request_cid: "sha256:" + "b".repeat(64),
    sync_occurrence: "sync-a",
  }
  let sync = @catalog.begin_named_catalog_sync([resource]).unwrap()
  @catalog.catalog_sync_describe(sync, resource, describe, {
    max_bytes: 1000,
    max_nodes: 100,
    max_depth: 10,
    max_fields: 10,
    max_name_units: 100,
  }).unwrap()
  @catalog.finish_catalog_sync(sync).unwrap()
  let observation = @catalog.prepare_catalog_observation(
    sync,
    binding,
    "",
    [Some("sha256:" + "d".repeat(64))],
    [Some(@catalog.catalog_response_sha256(describe))],
    4096,
  ).unwrap()
  let operations : Array[
    (
      @catalog.WriteOperation,
      @catalog.WriteTargetValue,
      @connector.EffectOperation,
    ),
  ] = [
    (WriteCreate, NoWriteTarget, Create),
    (WriteUpdateById, RecordId("001000000000001"), Update),
    (
      WriteUpsertByExternalId("External_Key__c"),
      ExternalText("external"),
      Upsert,
    ),
  ]
  let routes : Array[(@catalog.WriteCapabilityRoute, @effect.EffectApplyRoute)] = [
    (SerialRows, SingleSerial),
    (ContinueCollection, CollectionContinue),
  ]
  for (operation, target, expected) in operations {
    let (field, body) = match operation {
      WriteCreate => ("External_Key__c", "{\"External_Key__c\":\"one\"}")
      _ => ("Optional_Value__c", "{\"Optional_Value__c\":\"value\"}")
    }
    let projection = @catalog.prepare_write_projection(
      observation,
      binding,
      resource,
      operation,
      [field],
      1,
    ).unwrap()
    let write = @catalog.prepare_write_body(projection, @utf8.encode(body), {
      max_bytes: 1000,
      max_nodes: 20,
      max_depth: 2,
    }).unwrap()
    let request = @catalog.prepare_single_write_request(
      write,
      "v66.0",
      target,
      { max_path_bytes: 500, max_target_bytes: 100, max_body_bytes: 1000, },
    ).unwrap()
    for (route, expected_route) in routes {
      let evidence = @catalog.prepare_write_capability_evidence(
        request,
        "sha256:" + "f".repeat(64),
        route,
        4096,
      ).unwrap()
      let declared = project_write_effect_declaration(
        installed, registration, "salesforce/test-revision", evidence,
      ).unwrap()
      assert_eq(declared.operation, expected)
      assert_eq(declared.route, expected_route)
      assert_eq(declared.atomicity, PerItem)
      assert_eq(declared.resource, resource)
      assert_eq(
        declared.credential_operation,
        @catalog.single_write_request_grant_operation(request),
      )
      inspect(declared.revision, content="salesforce/test-revision")
      inspect(declared.implementation, content="original driver")
    }
  }
}
