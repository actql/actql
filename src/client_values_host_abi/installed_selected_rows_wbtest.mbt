///|
extern "js" fn record_selected_rows_test(
  port : InstalledSelectedRowsPort,
  namespace_id : String,
  scope : String,
  definition : String,
  rows : Int32,
) -> Bool = "(port, ns, scope, definition, rows) => port.record(ns, scope, definition, rows)"

///|
extern "js" fn selected_rows_test_snapshot(
  port : InstalledSelectedRowsPort,
) -> String = "port => JSON.stringify(port.snapshot() ?? null)"

///|
test "installed selected rows preserve the public attribute shape and original Run" {
  let port = open_installed_selected_rows()
  let scope = "sha256:" + "1".repeat(64)
  let definition = "sha256:" + "2".repeat(64)
  assert_eq(selected_rows_test_snapshot(port), "null")
  assert_true(record_selected_rows_test(port, "original", scope, definition, 1))
  assert_true(record_selected_rows_test(port, "original", scope, definition, 2))
  let attributes = Json::object({
    "actql.rows.selection": Json::string("run-definition"),
    "actql.rows.kind": Json::string("run"),
    "actql.rows.returned": Json::number(3.0),
    "actql.rows.coverage": Json::string("selected-returned"),
  })
  assert_eq(
    @json.parse(selected_rows_test_snapshot(port)),
    Json::object({
      "ref": Json::object({
        "namespaceId": Json::string("original"),
        "authorityScopeCid": Json::string(scope),
        "runDefinitionCid": Json::string(definition),
      }),
      "attributes": attributes,
    }),
  )
  assert_true(
    record_selected_rows_test(port, "different", scope, definition, 0),
  )
  assert_eq(
    @json.parse(selected_rows_test_snapshot(port)),
    Json::object({ "attributes": attributes }),
  )
}
