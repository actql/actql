///|
test "Kintone sets the exact ordinary and guest HTTP targets before transport" {
  let read = kintone_http_target(FormRead, None)
  assert_eq(read.operation, "kintone:form:read")
  assert_eq(read.verb.name(), "POST")
  assert_eq(read.path, "/k/v1/app/form/fields.json")
  assert_eq(read.method_override, Some("GET"))
  let update = kintone_http_target(UpdateRecord, Some("7"))
  assert_eq(update.verb.name(), "PUT")
  assert_eq(update.path, "/k/guest/7/v1/records.json")
  assert_eq(update.method_override, None)
  let deletion = kintone_http_target(DeleteRecord, Some("7"))
  assert_eq(deletion.verb.name(), "POST")
  assert_eq(deletion.path, update.path)
  assert_eq(deletion.method_override, Some("DELETE"))
  let origin = "https://provider.invalid"
  assert_true(
    kintone_http_scope_matches(
      deletion,
      origin,
      Some(origin),
      Some("kintone"),
      Some(deletion.operation),
    ),
  )
  assert_false(
    kintone_http_scope_matches(
      deletion,
      origin,
      Some(origin),
      Some("kintone"),
      Some(update.operation),
    ),
  )
}
