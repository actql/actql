///|
test "HubSpot retains the second response and its geometry through acknowledgement and retirement" {
  let schema = b"{\"results\":[{\"name\":\"name\",\"type\":\"string\",\"fieldType\":\"text\"}]}"
  let limits : @catalog.PropertyLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_properties: 10,
    max_name_units: 64,
  }
  let original = @catalog.project_properties(schema, "companies", limits).unwrap()
  let read = hubspot_open_managed_http_read(
    original,
    "7",
    "companies",
    ["name"],
    4,
    1,
    2,
    2,
    4,
    4096,
    100,
    8,
    10,
    64,
    64,
    100,
    4096,
    4096,
    100,
    8,
  )
  let account = b"{}"
  ignore(read.budget.take_request())
  ignore(
    hubspot_managed_http_capacity(
      read, 2.0, account, "/account-info/v3/details", "2", 1.0,
    ),
  )
  ignore(read.budget.take_request())
  let total = account.length() + schema.length()
  ignore(
    hubspot_managed_http_capacity(
      read,
      schema.length().to_double(),
      schema,
      read.schema_path,
      total.to_string(),
      2.0,
    ),
  )
  let held = read.property_source.unwrap()
  assert_eq(@catalog.property_response_source_geometry_data(held).length(), 12)
  assert_true(hubspot_managed_http_property_catalog(read, schema) is Ok(_))
  assert_eq(@catalog.property_response_source_geometry_data(held).length(), 0)
  assert_eq(read.property_geometry.length(), 12)
  assert_true(
    hubspot_managed_http_property_catalog(read, schema) is Err(InvalidResponse),
  )
  assert_true(hubspot_retire_managed_http_read(read))
  assert_true(read.property_source is None)
  assert_eq(read.property_geometry.length(), 0)
}
