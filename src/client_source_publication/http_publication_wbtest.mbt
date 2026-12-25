///|
async test "publication releases the original Site without repeating discovery" {
  let order : Array[String] = []
  let ports : HttpSourcePublicationPorts[String, String, String, String, String] = {
    authorize: () => {
      order.push("authorize")
      Ok(Some("grant"))
    },
    send: grant => {
      assert_eq(grant, "grant")
      order.push("send")
      Ok("reply")
    },
    observe: reply => {
      assert_eq(reply, "reply")
      order.push("observe")
      Ok("binding")
    },
    save: (reply, value) => {
      assert_eq(reply, "reply")
      assert_eq(value, "binding")
      order.push("save")
      Ok(value)
    },
    close: () => {
      order.push("close")
      Err("original Site pending")
    },
    retain: cause => {
      assert_eq(cause, "original Site pending")
      order.push("retain")
      Ok(cause)
    },
  }
  let result = publish_http_source(ports, () => "denied", (original, _) =>
    original)
  assert_eq(result, Err("original Site pending"))
  assert_eq(order, ["authorize", "send", "observe", "save", "close", "retain"])
}
