///|
test "registered static HTTP list columns fit the shared layout" {
  let lists = [
    (
      @calendar.calendar_source_profile_version,
      @calendar.calendar_http_list().list,
    ),
    (
      @gmail.gmail_source_profile_version,
      @gmail_catalog.gmail_label_list_definition("me"),
    ),
    (
      @gmail.gmail_source_profile_version,
      @gmail_catalog.gmail_thread_list_definition("me"),
    ),
    (
      @notion.notion_source_profile_version,
      @notion.notion_users_http_list().list,
    ),
  ]
  for definition in @slack_catalog.slack_http_list_definitions() {
    lists.push((@slack.slack_source_profile_version, definition.list))
  }
  for entry in lists {
    let (version, list) = entry
    guard installed_http_source_registration(version) is Some(_) &&
      @local.installed_projected_list_column_capacity(list.columns) is Some(_) else {
      fail("unfunded declared list " + version + "/" + list.resource)
    }
  }
}
