///|
fn named_describe_limits() -> DescribeLimits {
  {
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 10,
    max_fields: 20,
    max_name_units: 1000,
  }
}

///|
test "a named describe-only observation is incomplete and records no listing" {
  assert_true(begin_named_catalog_sync([]) is Err(InvalidLimits))
  assert_true(
    begin_named_catalog_sync(["A__c", "A__c"]) is Err(DuplicateResource("A__c")),
  )
  assert_true(begin_named_catalog_sync(["bad name"]) is Err(InvalidResponse))
  let sync = begin_named_catalog_sync(["Record__c", "Gone__c", "Later__c"]).unwrap()
  assert_true(catalog_sync_is_named(sync))
  let describe = "{\"name\":\"Record__c\",\"queryable\":true,\"createable\":true,\"updateable\":true,\"fields\":[{\"name\":\"Id\",\"type\":\"id\",\"nillable\":false}]}"
  catalog_sync_describe(
    sync,
    "Record__c",
    @utf8.encode(describe),
    named_describe_limits(),
  ).unwrap()
  // The provider does not find this name for the principal.
  catalog_sync_unavailable(sync, "Gone__c", NotFound).unwrap()
  // The last name is never described: it stays unobserved.
  cancel_catalog_sync(sync).unwrap()
  finish_catalog_sync(sync).unwrap()
  let binding = observation_test_binding()
  let digest = catalog_response_sha256(@utf8.encode(describe))
  assert_true(
    prepare_catalog_observation(
      sync,
      binding,
      "sha256:" + "c".repeat(64),
      [Some("sha256:" + "d".repeat(64)), None, None],
      [Some(digest), None, None],
      4096,
    )
    is Err(InvalidUseEvidence),
  )
  let observation = prepare_catalog_observation(
    sync,
    binding,
    "",
    [Some("sha256:" + "d".repeat(64)), None, None],
    [Some(digest), None, None],
    4096,
  ).unwrap()
  let body = catalog_observation_json(observation)
  assert_true(body.contains("\"listing_response_sha256\":null"))
  assert_true(body.contains("\"listing_use_cid\":null"))
  assert_true(body.contains("\"truncated\":true"))
  assert_true(body.contains("\"name\":\"Gone__c\",\"outcome\":\"not_found\""))
  assert_true(body.contains("\"name\":\"Later__c\",\"outcome\":\"cancelled\""))
  assert_false(catalog_observation_is_complete(observation))
  assert_true(
    catalog_observation_resource(observation, binding, "Record__c") is Ok(_),
  )
  assert_true(
    catalog_observation_resource(observation, binding, "Gone__c")
    is Err(DescribeUnavailable(NotFound)),
  )
  // Recovery reproduces the exact observation without provider I/O.
  let recovered = recover_named_catalog_observation(
    body,
    ["Record__c", "Gone__c", "Later__c"],
    [Some(@utf8.encode(describe)), None, None],
    [1, 8, 7],
    binding,
    [Some("sha256:" + "d".repeat(64)), None, None],
    [Some(digest), None, None],
    named_describe_limits(),
    4096,
  ).unwrap()
  assert_eq(catalog_observation_identity(recovered), observation.cid)
  assert_true(
    recover_named_catalog_observation(
      body,
      ["Record__c", "Gone__c", "Later__c"],
      [Some(@utf8.encode(describe)), None, None],
      [1, 8, 7],
      { ..binding, site_generation: 5, },
      [Some("sha256:" + "d".repeat(64)), None, None],
      [Some(digest), None, None],
      named_describe_limits(),
      4096,
    )
    is Err(ForeignObservation),
  )
  // A 404 describe is NotFound, distinct from a permission failure.
  assert_eq(catalog_http_failure(404, b"[]", 100), NotFound)
  assert_eq(catalog_http_failure(403, b"[]", 100), PermissionDenied)
}

///|
test "a write refresh selects each positive Describe from the same named publication" {
  let names = ["First__c", "Second__c", "Unavailable__c"]
  let sync = begin_named_catalog_sync(names).unwrap()
  let limits = named_describe_limits()
  let body = name => {
    @utf8.encode(
      "{\"name\":\"" +
      name +
      "\",\"queryable\":true,\"createable\":true,\"updateable\":true,\"fields\":[{\"name\":\"Id\",\"type\":\"id\",\"nillable\":false}]}",
    )
  }
  let left = body(names[0])
  let right = body(names[1])
  catalog_sync_describe(sync, names[0], left, limits).unwrap()
  catalog_sync_describe(sync, names[1], right, limits).unwrap()
  catalog_sync_unavailable(sync, names[2], NotFound).unwrap()
  finish_catalog_sync(sync).unwrap()
  let binding = observation_test_binding()
  let original = prepare_catalog_observation(
    sync,
    binding,
    "",
    [Some("sha256:" + "1".repeat(64)), Some("sha256:" + "2".repeat(64)), None],
    [
      Some(catalog_response_sha256(left)),
      Some(catalog_response_sha256(right)),
      None,
    ],
    8192,
  ).unwrap()
  let refresh = (resource, response) => {
    refresh_named_catalog_http_observation(
      original,
      resource,
      200,
      response,
      "sha256:" + "3".repeat(64),
      limits,
      8192,
    )
  }
  for i in 0..<2 {
    let current = refresh(names[i], body(names[i])).unwrap()
    assert_eq(current.names, [names[i]])
    assert_true(current.binding == original.binding)
    assert_true(refresh(names[i], body(names[1 - i])) is Err(_))
  }
  assert_true(refresh(names[2], body(names[2])) is Err(InvalidNamedResource))
  assert_true(
    refresh("Other__c", body("Other__c")) is Err(InvalidNamedResource),
  )
  assert_eq(original.names, names)
}
