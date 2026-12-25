///|
test "adopted Base64 body reserves the original quote before checking canonical encoding" {
  let events : Array[(String, Int64, Int64)] = []
  let funded = Ref(true)
  let adoption : InstalledHttpSourceAdoption = {
    profile: installed_http_source_profile(http_source_site_fixture("1", "")),
    origin: "https://service.example",
    site_fields: Map([]),
    files: Map([]),
    project_store_command: None,
    fund: (retained, execution) => {
      events.push(("fund", retained, execution))
      funded.val
    },
  }
  let quote = (bytes : Int32, units : Int32) => {
    events.push(("quote", bytes.to_int64(), units.to_int64()))
    @execution.execution_capacity(7L, 9L)
  }
  assert_true(
    adoption.decode_base64_body("YQ", 1, quote) is Err(InvalidEncoding),
  )
  assert_true(adoption.decode_base64_body("YWE=", 1, quote) is Err(BodyLimit))
  assert_true(events.is_empty())
  assert_eq(adoption.decode_base64_body("YQ==", 1, quote).unwrap(), b"a")
  let expected = [("quote", 1L, 4L), ("fund", 7L, 9L)]
  assert_eq(events, expected)
  events.clear()
  funded.val = false
  assert_true(adoption.decode_base64_body("YR==", 1, quote) is Err(Capacity))
  assert_eq(events, expected)
  events.clear()
  funded.val = true
  assert_true(
    adoption.decode_base64_body("YR==", 1, quote) is Err(InvalidEncoding),
  )
  assert_eq(events, expected)
}
