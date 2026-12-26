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

///|
async test "a denied declaration target prevents every physical publication request" {
  let requests : Array[String] = []
  let closes = Ref(0)
  let saves = Ref(0)
  let ports : HttpDeclarationPublicationPorts[
    String,
    String,
    String,
    String,
    String,
    String,
  ] = {
    authorize: target => {
      Ok(if target == "private" { None } else { Some(target) })
    },
    send: (target, _) => {
      requests.push(target)
      Ok(target)
    },
    observe: (_, receipt) => Ok(receipt),
    current: () => Ok(()),
    save: _ => {
      saves.val += 1
      Ok("published")
    },
    close: () => {
      closes.val += 1
      Ok(())
    },
    retain: cause => Ok(cause),
  }
  let denied = publish_http_declaration(
    ["public", "private"][:],
    ports,
    () => "denied",
    (cause, _) => cause,
  )
  assert_eq(denied, Err("denied"))
  assert_true(requests.is_empty())
  assert_eq(saves.val, 0)
  assert_eq(closes.val, 1)
}

///|
async test "one generation contains the completed declarations in target order" {
  let requests : Array[String] = []
  let saved : Array[String] = []
  let ports : HttpDeclarationPublicationPorts[
    String,
    String,
    String,
    String,
    String,
    String,
  ] = {
    authorize: target => Ok(Some("grant for " + target)),
    send: (target, grant) => {
      assert_eq(grant, "grant for " + target)
      requests.push(target)
      Ok("receipt for " + target)
    },
    observe: (target, receipt) => {
      assert_eq(receipt, "receipt for " + target)
      Ok("declaration for " + target)
    },
    current: () => Ok(()),
    save: declarations => {
      let generation = declarations.to_owned().join(",")
      saved.push(generation)
      Ok(generation)
    },
    close: () => Ok(()),
    retain: cause => Ok(cause),
  }
  let targets = ["first", "second"]
  let published = publish_http_declaration(targets[:], ports, () => "denied", (
    cause,
    _,
  ) => cause)
  assert_eq(requests, targets)
  assert_eq(saved, ["declaration for first,declaration for second"])
  assert_eq(published, Ok(saved[0]))
  saved.clear()
  requests.clear()
  let revoked = publish_http_declaration(
    targets[:],
    { ..ports, current: () => Err("publication changed"), },
    () => "denied",
    (cause, _) => cause,
  )
  assert_eq(revoked, Err("publication changed"))
  assert_eq(requests, targets)
  assert_true(saved.is_empty())
}
