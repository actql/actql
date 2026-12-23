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

///|
async test "Kintone Form HTTP budget reuses an issued grant and refuses an extra use" {
  let caps : Array[Int32] = []
  let uses : FormHttpUses[Int32] = FormHttpUses::new(3)
  let issue : async (Int32) -> Result[Int32, String] = cap => {
    caps.push(cap)
    Ok(caps.length())
  }
  assert_true(uses.take(2, issue) is Ok(1))
  assert_true(uses.take(2, issue) is Ok(1))
  assert_true(uses.take(2, issue) is Ok(2))
  assert_true(uses.take(2, issue) is Err(Exhausted))
  assert_eq(caps, [2, 1])
  let occurrences = FormHttpOccurrences::new()
  assert_eq(occurrences.take("dispatch"), Some("dispatch-kintone-form-0"))
  assert_eq(occurrences.take("dispatch"), Some("dispatch-kintone-form-1"))
  assert_eq(occurrences.take_index(2L), None)
}
