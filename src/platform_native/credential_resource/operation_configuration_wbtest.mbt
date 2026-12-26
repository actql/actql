///|
fn catalog_operation_configuration(
  verb : @http.NativeHttpMethod,
  limit : Int32,
) -> NativeCredentialOperation {
  {
    resource_origin: "https://provider.example",
    operation: "salesforce:catalog:describe",
    path: "/services/data/v61.0/sobjects/Account/describe",
    credential: SecretFile("/private/provider-token"),
    verb,
    max_request_bytes: limit,
    request_headers: None,
    response_headers: None,
  }
}

///|
test "Resource admission rejects the former Catalog GET body allowance" {
  assert_false(
    valid_operation(catalog_operation_configuration(@http.Get, 65536)),
  )
  assert_true(valid_operation(catalog_operation_configuration(@http.Get, 0)))
  assert_false(valid_operation(catalog_operation_configuration(@http.Get, 1)))
  assert_false(valid_operation(catalog_operation_configuration(@http.Get, -1)))
}

///|
test "Bodyless Catalog selection does not relax Resource configuration checks" {
  let operation = catalog_operation_configuration(@http.Get, 0)
  assert_false(
    valid_operation({ ..operation, resource_origin: "http://provider.example", }),
  )
  assert_false(valid_operation({ ..operation, operation: "", }))
  assert_false(
    valid_operation({ ..operation, path: "//foreign.example/describe", }),
  )
  assert_false(valid_operation({ ..operation, credential: SecretFile(""), }))
  assert_true(
    valid_operation(catalog_operation_configuration(@http.Post, 65536)),
  )
  assert_true(
    valid_operation(catalog_operation_configuration(@http.Post, 1048576)),
  )
  assert_false(
    valid_operation(catalog_operation_configuration(@http.Post, 1048577)),
  )
  assert_true(valid_operation({ ..operation, path: "/describe?cursor=A%2fB", }))
  assert_false(
    valid_operation({ ..operation, path: "/describe?cursor=A%2zB", }),
  )
}

///|
test "Host resolver is a bounded read on the borrowed exchange only" {
  let operation = {
    ..catalog_operation_configuration(@http.Get, 0),
    credential: HostResolver,
  }
  assert_false(valid_operation(operation))
  assert_true(valid_operation(operation, host_resolver=true))
  assert_false(
    valid_operation({ ..operation, verb: @http.Post, }, host_resolver=true),
  )
  let post = { ..operation, verb: @http.Post, max_request_bytes: 1024, }
  assert_false(valid_operation(post))
  assert_true(valid_operation(post, host_resolver=true))
  let patch = { ..post, verb: @http.Patch, }
  assert_false(valid_operation(patch, host_resolver=true))
  assert_false(valid_operation(patch, signed_patch=true))
  assert_true(valid_operation(patch, host_resolver=true, signed_patch=true))
  assert_false(
    valid_operation(
      { ..patch, max_request_bytes: 0, },
      host_resolver=true,
      signed_patch=true,
    ),
  )
  assert_false(
    valid_operation({ ..operation, max_request_bytes: 1, }, host_resolver=true),
  )
  assert_false(
    valid_operation(
      { ..operation, credential: SecretFile(""), },
      host_resolver=true,
    ),
  )
}
