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
async test "Kintone checks the final Form before completing and never replays a page" {
  for drift in [false, true] {
    let read = ManagedHttpRead::new(1, 16)
    let events : Array[String] = []
    let forms = Ref(0)
    let ports : ManagedHttpReadPorts[String] = {
      observe_form: enter => {
        enter()
        guard read.response() is Some((Form, _)) else {
          return Err("form phase")
        }
        forms.val += 1
        events.push("form")
        if drift && forms.val == 2 {
          Err("form drift")
        } else {
          Ok(())
        }
      },
      consume_page: enter => {
        enter()
        guard read.response() is Some((Page, 16)) else {
          return Err("page phase")
        }
        read.record_capacity(17)
        events.push("page")
        Ok(())
      },
      after_response: () => Ok(()),
      complete: () => {
        events.push("complete")
        Ok(true)
      },
    }
    let run = drive_managed_http_read(read, ports)
    if drift {
      assert_true(run is Err(Port("form drift")))
      assert_eq(events, ["form", "page", "form"])
    } else {
      assert_true(run is Ok(_))
      assert_eq(events, ["form", "page", "form", "complete"])
    }
    assert_true(drive_managed_http_read(read, ports) is Err(AlreadyStarted))
    assert_true(read.retire())
    assert_false(read.retire())
    assert_true(read.response() is None)
  }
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
