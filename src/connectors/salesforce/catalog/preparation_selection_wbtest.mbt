///|
let local_preparation_provider_wire : String =
  #|{"version":"actql-config/0.1","native":{"salesforce":{"connection_revision":"connection-original","connector_registration":"salesforce","connector_revision":"salesforce/0.1","environment":"local","namespace_id":"namespace-original","org_id":"00D000000000001EAA","resource_origin":"https://example.invalid"}}}

///|
// These matching Native definitions are compile-only until a separately
// selected physical fixture executes them. Selection is not a Work token.
test "Native preparation Provider selection preserves values without granting I/O" {
  let selected = admit_salesforce_preparation_selection(
    local_preparation_provider_wire.replace_all(
      old="\"namespace_id\":\"namespace-original\"",
      new="\"namespace_id\":\"e\\u0301\\r\\n\"",
    ),
  ).unwrap()
  assert_eq(selected.namespace_id, "e\u0301\r\n")
  assert_eq(selected.org_id, "00D000000000001EAA")
  assert_eq(selected.connection_revision, "connection-original")
  assert_eq(selected.environment, "local")
  assert_eq(selected.connector_registration, "salesforce")
  assert_eq(selected.connector_revision, "salesforce/0.1")
  assert_eq(selected.resource_origin, "https://example.invalid")
  for
    (old, replacement) in [
      ("\"environment\":\"local\",", ""),
      ("\"namespace_id\":\"namespace-original\"", "\"namespace_id\":null"),
      ("connection-original", ""),
      ("salesforce/0.1", "salesforce/unsupported"),
      (
        "\"connector_registration\":\"salesforce\"", "\"connector_registration\":\"other\"",
      ),
      ("https://example.invalid", "http://example.invalid"),
      ("https://example.invalid", "https://user@example.invalid"),
      ("https://example.invalid", "https://example.invalid/path"),
      ("https://example.invalid", "https://example.invalid?query"),
      ("https://example.invalid", "https://example.invalid#fragment"),
      ("https://example.invalid", "https://example.invalid\\r\\n"),
      ("https://example.invalid", "https://example.invalid\\t"),
      ("https://example.invalid", "https://"),
      (
        "\"environment\":\"local\"", "\"environment\":\"local\",\"secret_path\":\"token\"",
      ),
      (
        "\"environment\":\"local\"", "\"environment\":\"local\",\"site_key\":\"invented\"",
      ),
      ("namespace-original", "n".repeat(513)),
    ] {
    assert_true(
      admit_salesforce_preparation_selection(
        local_preparation_provider_wire.replace_all(old~, new=replacement),
      )
      is Err(InvalidSelection),
    )
  }
}
