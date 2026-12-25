///|
test "Slack list columns fit the shared layout" {
  for definition in @catalog.slack_http_list_definitions() {
    assert_true(
      @local.installed_projected_list_column_capacity(definition.list.columns)
      is Some(_),
    )
  }
}
