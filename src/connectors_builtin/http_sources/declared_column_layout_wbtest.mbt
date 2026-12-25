///|
test "registered static HTTP list columns fit the shared layout" {
  for version, registration in installed_http_sources {
    if registration.reader is Rest(read) {
      guard read() is Ok(definition) &&
        @local.installed_projected_list_column_capacity(definition.list.columns)
        is Some(_) else {
        fail("invalid or unfunded declared list " + version)
      }
    }
  }
}
