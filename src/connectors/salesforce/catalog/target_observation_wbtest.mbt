///|
fn target_observation_test_limits() -> TargetObservationLimits {
  { max_bytes: 1024, max_nodes: 32, max_depth: 5, max_identity_bytes: 1024, }
}

///|
test "a Salesforce target Preview keeps the observed Name and logical row only" {
  let (observation, binding) = declared_observation(choices_describe())
  let projection = prepare_write_projection(
    observation,
    binding,
    "Record__c",
    WriteUpdateById,
    ["Name"],
    1,
  ).unwrap()
  let body = prepare_write_body(
    projection,
    @utf8.encode("{\"Name\":\"a01000000000001\"}"),
    write_body_test_limits(),
  ).unwrap()
  let request = prepare_single_write_request(
    body,
    "v62.0",
    RecordId("a01000000000001"),
    write_request_test_limits(),
  ).unwrap()
  let raw =
    #|{"Id":"a01000000000001AAA","Name":"observed-before","OrganizationId":"00D000000000001EAA"}
  let observed = prepare_target_observation(
    request,
    200,
    @utf8.encode(raw),
    target_observation_test_limits(),
  ).unwrap()
  let row = prepare_observed_target_preview_row(request, observed, 1024).unwrap()
  assert_eq(target_preview_row_target_wire(row), "\"a01000000000001\"")
  assert_eq(
    target_preview_row_before_wire(row),
    "{\"Name\":\"observed-before\"}",
  )
  assert_eq(
    target_preview_row_after_wire(row),
    "{\"Name\":\"a01000000000001\"}",
  )
  assert_eq(
    target_preview_row_changes_wire(row),
    "{\"Name\":\"a01000000000001\"}",
  )
  assert_eq(
    target_preview_row_guard_cid(row),
    target_observation_version_cid(observed),
  )
}

///|
test "compound target Preview keeps the original component values and authored changes" {
  for
    (describe, fields, raw, before, after) in [
      (
        geolocation_describe(),
        ["Location__Latitude__s", "Location__Longitude__s"],
        (
          #|{"Id":"a01000000000001AAA","Location__Latitude__s":37.5,"Location__Longitude__s":-122.25}
        ),
        (
          #|{"Location__Latitude__s":"37.500000000000000","Location__Longitude__s":"-122.250000000000000"}
        ),
        (
          #|{"Location__Latitude__s":"37.750000000000000","Location__Longitude__s":"-122.500000000000000"}
        ),
      ),
      (
        address_describe(),
        ["BillingCity", "BillingStreet"],
        (
          #|{"Id":"a01000000000001AAA","BillingCity":"old city","BillingStreet":"old street"}
        ),
        (
          #|{"BillingCity":"old city","BillingStreet":"old street"}
        ),
        (
          #|{"BillingCity":"東京","BillingStreet":"line 1\nline 2"}
        ),
      ),
      (
        address_describe(custom=true),
        ["Address__CountryCode__s", "Address__StateCode__s"],
        (
          #|{"Id":"a01000000000001AAA","Address__CountryCode__s":"JP","Address__StateCode__s":"13"}
        ),
        (
          #|{"Address__CountryCode__s":"JP","Address__StateCode__s":"13"}
        ),
        (
          #|{"Address__CountryCode__s":"JP","Address__StateCode__s":"13"}
        ),
      ),
    ] {
    let (observation, binding) = declared_observation(describe)
    let projection = prepare_write_projection(
      observation,
      binding,
      "Record__c",
      WriteUpdateById,
      fields,
      2,
    ).unwrap()
    let body = prepare_write_body(
      projection,
      @utf8.encode(after),
      write_body_test_limits(),
    ).unwrap()
    let request = prepare_single_write_request(
      body,
      "v62.0",
      RecordId("a01000000000001"),
      write_request_test_limits(),
    ).unwrap()
    let observed = prepare_target_observation(
      request,
      200,
      @utf8.encode(raw),
      target_observation_test_limits(),
    ).unwrap()
    let preview = prepare_observed_target_preview_row(request, observed, 1024).unwrap()
    assert_eq(target_preview_row_before_wire(preview), before)
    assert_eq(target_preview_row_after_wire(preview), after)
  }
}

///|
test "target observation binds the exact record before a guard exists" {
  let update = prepare_single_write_request(
    write_request_body(WriteUpdateById),
    "v66.0",
    RecordId("001000000000001"),
    write_request_test_limits(),
  ).unwrap()
  let before = @utf8.encode(
    "{\"Id\":\"001000000000001AAA\",\"Optional_Value__c\":\"old\"}",
  )
  let observed = prepare_target_observation(
    update,
    200,
    before,
    target_observation_test_limits(),
  ).unwrap()
  assert_eq(target_observation_response_sha256(observed), @sha.hex(before))
  assert_eq(
    target_observation_before_value_wire(observed),
    "{\"Optional_Value__c\":\"old\"}",
  )
  let preview_row = prepare_observed_target_preview_row(update, observed, 1024).unwrap()
  assert_eq(target_preview_row_target_wire(preview_row), "\"001000000000001\"")
  assert_eq(
    target_preview_row_guard_cid(preview_row),
    target_observation_version_cid(observed),
  )
  assert_eq(
    target_preview_row_before_wire(preview_row),
    "{\"Optional_Value__c\":\"old\"}",
  )
  assert_eq(
    target_preview_row_after_wire(preview_row),
    "{\"Optional_Value__c\":\"value\"}",
  )
  assert_eq(
    target_preview_row_changes_wire(preview_row),
    target_preview_row_after_wire(preview_row),
  )
  let other_body = prepare_write_body(
    update.projection,
    @utf8.encode("{\"Optional_Value__c\":\"changed\"}"),
    write_body_test_limits(),
  ).unwrap()
  let other_request = prepare_single_write_request(
    other_body,
    "v66.0",
    RecordId("001000000000001"),
    write_request_test_limits(),
  ).unwrap()
  assert_true(
    prepare_observed_target_preview_row(other_request, observed, 1024)
    is Err(ForeignTarget),
  )
  let reordered = prepare_target_observation(
    update,
    200,
    @utf8.encode(
      "{\"Other\":7,\"Optional_Value__c\":\"old\",\"Id\":\"001000000000001AAA\"}",
    ),
    target_observation_test_limits(),
  ).unwrap()
  assert_eq(
    target_observation_before_value_wire(reordered),
    target_observation_before_value_wire(observed),
  )
  assert_true(
    target_observation_version_cid(reordered) !=
    target_observation_version_cid(observed),
  )
  assert_true(target_observation_version_cid(observed).has_prefix("sha256:"))
  let changed = prepare_target_observation(
    update,
    200,
    @utf8.encode(
      "{\"Id\":\"001000000000001AAA\",\"Optional_Value__c\":\"new\"}",
    ),
    target_observation_test_limits(),
  ).unwrap()
  assert_true(
    target_observation_version_cid(changed) !=
    target_observation_version_cid(observed),
  )
  assert_true(
    prepare_target_observation(
      update,
      200,
      @utf8.encode("{\"Id\":\"001000000000002\",\"Optional_Value__c\":\"old\"}"),
      target_observation_test_limits(),
    )
    is Err(ForeignTarget),
  )
  assert_true(
    prepare_target_observation(
      update,
      404,
      before,
      target_observation_test_limits(),
    )
    is Err(InvalidRecord),
  )
  assert_true(
    prepare_target_observation(
      update,
      200,
      @utf8.encode("{\"Id\":\"001000000000001\"}"),
      target_observation_test_limits(),
    )
    is Err(InvalidRecord),
  )
  assert_true(
    prepare_target_observation(update, 200, before, {
      ..target_observation_test_limits(),
      max_bytes: 8,
    })
    is Err(CapacityExceeded),
  )
}

///|
test "external-ID target observation rejects a different provider row" {
  let upsert = prepare_single_write_request(
    write_request_body(WriteUpsertByExternalId("External_Key__c")),
    "v66.0",
    ExternalText("key-1"),
    write_request_test_limits(),
  ).unwrap()
  assert_true(
    prepare_target_observation(
      upsert,
      200,
      @utf8.encode(
        "{\"Id\":\"001000000000001\",\"External_Key__c\":\"key-1\",\"Optional_Value__c\":\"old\"}",
      ),
      target_observation_test_limits(),
    )
    is Ok(_),
  )
  assert_true(
    prepare_target_observation(
      upsert,
      200,
      @utf8.encode(
        "{\"Id\":\"001000000000001\",\"External_Key__c\":\"key-2\",\"Optional_Value__c\":\"old\"}",
      ),
      target_observation_test_limits(),
    )
    is Err(ForeignTarget),
  )
  assert_true(
    prepare_target_observation(
      upsert,
      200,
      @utf8.encode("{\"Id\":\"001000000000001\",\"Optional_Value__c\":\"old\"}"),
      target_observation_test_limits(),
    )
    is Err(InvalidRecord),
  )
}

///|
test "target guard excludes only top-level read-history scalar values and keeps raw evidence" {
  let request = prepare_single_write_request(
    write_request_body(WriteUpdateById),
    "v66.0",
    RecordId("001000000000001"),
    write_request_test_limits(),
  ).unwrap()
  let original = "{\"Id\":\"001000000000001AAA\",\"Optional_Value__c\":\"é\",\"LastViewedDate\":null,\"LastReferencedDate\":\"2026-11-06T00:00:00.000Z\",\"SystemModstamp\":\"revision-1\",\"LastModifiedDate\":\"business-time\",\"Name\":\"business-name\",\"Other\":7}"
  let history = "{\"Id\":\"001000000000001AAA\",\"Optional_Value__c\":\"é\",\"LastViewedDate\":\"2026-11-06T01:00:00.000Z\",\"LastReferencedDate\":null,\"SystemModstamp\":\"revision-1\",\"LastModifiedDate\":\"business-time\",\"Name\":\"business-name\",\"Other\":7}"
  let observe = (wire : String) => {
    prepare_target_observation(request, 200, @utf8.encode(wire), {
      ..target_observation_test_limits(),
      max_nodes: 64,
    }).unwrap()
  }
  let before = observe(original)
  let after = observe(history)
  assert_eq(
    target_observation_response_sha256(before),
    @sha.hex(@utf8.encode(original)),
  )
  assert_eq(
    target_observation_response_sha256(after),
    @sha.hex(@utf8.encode(history)),
  )
  assert_true(
    target_observation_response_sha256(before) !=
    target_observation_response_sha256(after),
  )
  assert_eq(
    target_observation_version_cid(before),
    target_observation_version_cid(after),
  )
  assert_eq(
    target_observation_before_value_wire(before),
    target_observation_before_value_wire(after),
  )
  for
    changed in [
      original.replace(old="é", new="changed"),
      original.replace(old="revision-1", new="revision-2"),
      original.replace(old="business-time", new="new-business-time"),
      original.replace(old="business-name", new="new-business-name"),
      original.replace(old="\"Other\":7", new="\"Other\":8"),
      original.replace(old=",\"LastViewedDate\":null", new=""),
      original.replace(
        old="\"LastViewedDate\":null",
        new="\"LastViewedDate\":42",
      ),
      original.replace(
        old="\"Other\":7",
        new="\"Other\":{\"LastViewedDate\":null}",
      ),
    ] {
    assert_true(
      target_observation_version_cid(observe(changed)) !=
      target_observation_version_cid(before),
    )
  }
  assert_true(
    prepare_target_observation(
      request,
      200,
      @utf8.encode(
        original.replace(old="001000000000001AAA", new="001000000000002AAA"),
      ),
      { ..target_observation_test_limits(), max_nodes: 64, },
    )
    is Err(ForeignTarget),
  )
}

///|
test "record-state digest uses original UTF8 value spans without reconstructing JSON" {
  let bytes = @utf8.encode(
    "{\"é\":\"😀\",\"LastReferencedDate\" : \"2026-11-06T00:00:00.000Z\", \"LastViewedDate\":null,\"nested\":{\"LastViewedDate\":\"keep\"}}",
  )
  let source = @source.parse_json_bytes_preserving(bytes, {
    max_input_bytes: 1024,
    max_nodes: 32,
    max_depth: 5,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 32,
    max_depth: 5,
    max_string_bytes: 1024,
    max_total_string_bytes: 1024,
  }).unwrap()
  let object = @decode.open_object(cursor).unwrap()
  // Independent literal: reversed metadata ordering, UTF8 prefix, nested
  // same-name field and all whitespace survive exactly; only one value changes.
  assert_eq(
    target_record_state_sha256(bytes, object).unwrap(),
    @sha.hex(
      @utf8.encode(
        "{\"é\":\"😀\",\"LastReferencedDate\" : null, \"LastViewedDate\":null,\"nested\":{\"LastViewedDate\":\"keep\"}}",
      ),
    ),
  )
}

///|
test "Salesforce HTTP admission and target evidence agree across Host targets" {
  let (catalog, binding) = write_test_observation()
  let request = prepare_single_write_request(
    write_request_body(WriteUpdateById),
    "v66.0",
    RecordId("001000000000001"),
    write_request_test_limits(),
  ).unwrap()
  let scope : SalesforceHttpScope = {
    operation: "salesforce:record:update",
    namespace_id: binding.namespace_id,
    principal: binding.principal,
    environment: binding.environment,
    site_key: binding.site_key,
    site_generation: binding.site_generation,
    connector_registration: binding.connector_registration,
    connector_revision: binding.connector_revision,
    resource_origin: binding.resource_origin,
    run_invocation_cid: binding.run_invocation_cid,
    dispatch_request_cid: binding.dispatch_request_cid,
  }
  let write = authorize_single_write_http(
    request,
    catalog,
    binding.org_id,
    scope,
  ).unwrap()
  assert_eq(write.verb, "PATCH")
  assert_eq(write.body, Some("{\"Optional_Value__c\":\"value\"}"))
  let target_scope = { ..scope, operation: "salesforce:record:observe", }
  let read = authorize_target_observation_http(
    request,
    catalog,
    binding.org_id,
    target_scope,
    false,
  ).unwrap()
  assert_eq(read.verb, "GET")
  assert_eq(read.path, write.path)
  assert_eq(read.body, None)
  assert_true(
    authorize_target_observation_http(
      request,
      catalog,
      binding.org_id,
      { ..target_scope, site_generation: target_scope.site_generation + 1, },
      false,
    )
    is Err(ForeignRequest),
  )
  assert_true(
    authorize_target_observation_http(
      request,
      catalog,
      binding.org_id,
      target_scope,
      true,
    )
    is Err(AccountConditionalUnavailable),
  )
  let reply = @utf8.encode(
    "{\"Id\":\"001000000000001AAA\",\"Optional_Value__c\":\"old\"}",
  )
  let limits = target_observation_test_limits()
  let optional = project_target_http(request, 200, reply, limits, true)
    .unwrap()
    .unwrap()
  let required = project_target_http(request, 200, reply, limits, false)
    .unwrap()
    .unwrap()
  assert_eq(
    target_observation_version_cid(optional),
    target_observation_version_cid(required),
  )
  assert_eq(target_observation_response_sha256(required), @sha.hex(reply))
  assert_true(
    project_target_http(request, 404, reply, limits, true) is Ok(None),
  )
  assert_true(
    project_target_http(request, 404, reply, limits, false)
    is Err(ProjectionFailure(InvalidRecord)),
  )
}

///|
test "registered missing Salesforce target observation selects only the external ID upsert read" {
  let path = "/services/data/v66.0/sobjects/Account/External_Id__c/record-1"
  assert_eq(
    registered_missing_target_read("salesforce:record:upsert", path),
    Some({ operation: "salesforce:record:observe", path, }),
  )
  for
    operation in [
      "salesforce:record:update", "salesforce:record:create", "salesforce:record:observe",
      "other:record:upsert",
    ] {
    assert_eq(registered_missing_target_read(operation, path), None)
  }
}
