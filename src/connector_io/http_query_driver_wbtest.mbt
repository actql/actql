///|
async test "query charges and consumes the same observed pages before advancing" {
  let events : Array[String] = []
  let bodies : Array[Bytes] = [b"first", b"last"]
  let charges = [Ref(3), Ref(5)]
  let completed = Ref(0)
  let ports : QueryHttpPorts[Bytes, Ref[Int32], Int32, String] = {
    next_path: () => {
      match completed.val {
        0 => Ok(Some("/query"))
        1 => Ok(Some("/locator"))
        _ => Ok(None)
      }
    },
    send: (path, position) => {
      events.push(path)
      match (path, position) {
        ("/query", Initial) => Ok(bodies[0])
        ("/locator", Next(1)) => Ok(bodies[1])
        _ => Err("unexpected request")
      }
    },
    accepted: _ => Ok(true),
    charge: body => {
      events.push("charge")
      assert_eq(body, bodies[completed.val])
      Ok(charges[completed.val])
    },
    consume: (_, index, body, charge) => {
      events.push("consume")
      assert_eq(index, completed.val)
      assert_eq(body, bodies[index])
      charge.val += 1
      completed.val += 1
      Ok(())
    },
    complete: () => Ok(completed.val == bodies.length()),
    finish: () => Ok(completed.val),
    interrupt: () => Err("unexpected interruption"),
  }
  assert_true(drive_query_http(ports) is Ok(2))
  assert_eq(events, [
    "/query", "charge", "consume", "/locator", "charge", "consume",
  ])
  assert_eq(charges[0].val, 4)
  assert_eq(charges[1].val, 6)
}

///|
async test "query awaits charging and interrupts on HTTP or accounting refusal" {
  for
    (accepted, accounting_ok) in [(false, true), (false, false), (true, false)] {
    let events : Array[String] = []
    let entered = @cond_var.Cond()
    let release = @cond_var.Cond()
    let original = b"provider refusal"
    let ports : QueryHttpPorts[Bytes, Unit, Unit, String] = {
      next_path: () => Ok(Some("/query")),
      send: (_, _) => {
        events.push("send")
        Ok(original)
      },
      accepted: _ => Ok(accepted),
      charge: response => {
        assert_eq(response, original)
        events.push("charge")
        entered.broadcast()
        release.wait()
        if accounting_ok {
          Ok(())
        } else {
          Err("original accounting refusal")
        }
      },
      consume: (_, _, _, _) => {
        events.push("consume")
        Err("unexpected consumption")
      },
      complete: () => Err("unexpected completion"),
      finish: () => Err("unexpected finish"),
      interrupt: () => {
        events.push("interrupt")
        Ok(())
      },
    }
    @async.with_task_group(group => {
      let read = group.spawn(() => drive_query_http(ports))
      while events.length() < 2 {
        entered.wait()
      }
      assert_eq(events, ["send", "charge"])
      release.broadcast()
      let result = read.wait()
      if accounting_ok {
        assert_true(result is Err(Rejected))
      } else {
        assert_true(result is Err(Host("original accounting refusal")))
      }
      assert_eq(events, ["send", "charge", "interrupt"])
    })
  }
}

///|
async test "a query consumer refusal interrupts before another page or completion" {
  for refused_index in [0, 1] {
    let consumed = Ref(0)
    let sent = Ref(0)
    let interrupted = Ref(0)
    let ports : QueryHttpPorts[Bool, Unit, Unit, String] = {
      next_path: () => Ok(if sent.val < 2 { Some("/query") } else { None }),
      send: (_, _) => {
        sent.val += 1
        Ok(sent.val == 2)
      },
      accepted: _ => Ok(true),
      charge: _ => Ok(()),
      consume: (_, index, terminal, _) => {
        assert_eq(terminal, index == 1)
        if index == refused_index {
          Err("original consumer refusal")
        } else {
          consumed.val += 1
          Ok(())
        }
      },
      complete: () => Err("unexpected completion"),
      finish: () => Err("unexpected finish"),
      interrupt: () => {
        interrupted.val += 1
        Ok(())
      },
    }
    assert_true(
      drive_query_http(ports) is Err(Host("original consumer refusal")),
    )
    assert_eq(sent.val, refused_index + 1)
    assert_eq(consumed.val, refused_index)
    assert_eq(interrupted.val, 1)
  }
}
