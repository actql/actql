///|
test "Gmail list columns fit the shared layout" {
  for
    list in [
      @catalog.gmail_label_list_definition("me"),
      @catalog.gmail_thread_list_definition("me"),
    ] {
    assert_true(
      @local.installed_projected_list_column_capacity(list.columns) is Some(_),
    )
  }
}
