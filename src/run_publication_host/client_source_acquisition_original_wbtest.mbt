///|
test "Source admission counts legacy JSON escapes and the submitted intent at 65536 bytes" {
  let prepared = "{\"kind\":\"prepared\",\"text\":\"é\"}"
  let authorization = "{\"kind\":\"authorization\"}"
  let intent = "sha256:" + "a".repeat(64)
  fn request(payload : String) -> String {
    let inventory : Json = { "target": Json::string(payload) }
    inventory.stringify()
  }
  fn admission(inventory : String) -> Bytes {
    let document : Json = {
      "prepared": Json::string(prepared),
      "authorization": Json::string(authorization),
      "sourceInventory": Json::string(inventory),
      "submittedIntentCid": Json::string(intent),
    }
    @utf8.encode(document.stringify())
  }
  let target = "a\\b\"é😃\n"
  let padding = 65536 - admission(request(target)).length()
  let exact = request(target + "x".repeat(padding))
  let over = request(target + "x".repeat(padding + 1))
  assert_eq(admission(exact).length(), 65536)
  assert_eq(admission(over).length(), 65537)
  assert_true(
    client_source_admission_evidence_fits(
      prepared, authorization, exact, intent,
    ),
  )
  assert_false(
    client_source_admission_evidence_fits(prepared, authorization, over, intent),
  )
}
