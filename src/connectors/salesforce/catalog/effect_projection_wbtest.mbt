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
  let operations : Array[
    (WriteOperation, WriteTargetValue, @connector.EffectOperation),
  ] = [
    (WriteCreate, NoWriteTarget, Create),
    (WriteUpdateById, RecordId("001000000000001"), Update),
    (
      WriteUpsertByExternalId("External_Key__c"),
      ExternalText("external"),
      Upsert,
    ),
  ]
  let routes : Array[(WriteCapabilityRoute, @effect.EffectApplyRoute)] = [
    (SerialRows, SingleSerial),
    (ContinueCollection, CollectionContinue),
  ]
  for (operation, target, expected) in operations {
    let request = prepare_single_write_request(
      write_request_body(operation),
      "v66.0",
      target,
      write_request_test_limits(),
    ).unwrap()
    for (route, expected_route) in routes {
      let evidence = prepare_write_capability_evidence(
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
      assert_eq(declared.resource, request.projection.resource)
      assert_eq(
        declared.credential_operation,
        single_write_request_grant_operation(request),
      )
      inspect(declared.revision, content="salesforce/test-revision")
      inspect(declared.implementation, content="original driver")
    }
  }
}
