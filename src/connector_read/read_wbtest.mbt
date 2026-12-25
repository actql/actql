///|
fn fixture_request(after : String?) -> @http.Request {
  {
    operation: "read",
    verb: Post,
    path: "/read",
    headers: [],
    response_headers: [],
    body: @utf8.encode(after.unwrap_or("")),
    max_request_bytes: 128,
    max_response_bytes: 128,
  }
}

///|
async test "final row receipt is consumed before a metadata verification at the row limit" {
  let events : Array[String] = []
  let verify = { ..fixture_request(None), operation: "verify", }
  let declared : ReadDeclaration[Unit, Unit, String, Unit] = {
    next: _ => Ok(Some(fixture_request(None))),
    accept: (receipt, _, _, _) => {
      if receipt.use_cid == "rows" {
        Ok(
          Rows((), 1, Verify(verify, FinishAfterVerification), receipt.use_cid),
        )
      } else {
        Ok(Verified)
      }
    },
    inspect: _ => Ok(()),
    exhausted: _ => false,
    keys: _ => None,
  }
  let custody : ReadCustody[Unit, Unit, String] = {
    current: () => Ok(()),
    consume: (_, _, _) => {
      events.push("consume rows")
      Ok(())
    },
    observe: (_, _) => {
      events.push("consume verification")
      Ok(())
    },
  }
  let exchange : async (@http.Request, Int32) -> Result[
    (@http.Receipt, Unit),
    String,
  ] noraise = (request, _) => {
    events.push(request.operation)
    Ok(
      (
        @http.Receipt::{
          response: { accepted: true, status: 200, headers: [], body: b"", },
          use_cid: if request.operation == "read" {
            "rows"
          } else {
            "metadata"
          },
        },
        (),
      ),
    )
  }
  let accepted = read_with_evidence(
    declared,
    { max_requests: 2, max_rows: 1L, },
    (request, _, ordinal) => exchange(request, ordinal),
    custody,
    max_pages=Some(1),
  ).unwrap()
  assert_eq(events, ["read", "consume rows", "verify", "consume verification"])
  assert_eq(accepted.length(), 1)
  assert_eq(accepted[0].use_cid, "rows")
  events.clear()
  let bounded = read_with_evidence(
    declared,
    { max_requests: 1, max_rows: 1L, },
    (request, _, ordinal) => exchange(request, ordinal),
    custody,
    max_pages=Some(1),
  )
  assert_true(bounded is Err({ issue: Allowance(RequestLimit), .. }))
  assert_eq(events, ["read", "consume rows"])
}

///|
async test "each row page is verified before advancing or reporting the next page limit" {
  let events : Array[String] = []
  let verify = { ..fixture_request(None), operation: "verify", }
  let declared : ReadDeclaration[Unit, Unit, String, Unit] = {
    next: position => Ok(Some(fixture_request(position.cursor))),
    accept: (receipt, _, position, _) => {
      match receipt.use_cid {
        "first" =>
          Ok(
            Rows(
              (),
              1,
              Verify(verify, NextAfterVerification(Some("next"))),
              receipt.use_cid,
            ),
          )
        "second" =>
          Ok(
            Rows(
              (),
              if position.remaining_rows == 0L {
                0
              } else {
                1
              },
              Verify(verify, FinishAfterVerification),
              receipt.use_cid,
            ),
          )
        _ => Ok(Verified)
      }
    },
    inspect: _ => Ok(()),
    exhausted: _ => false,
    keys: _ => None,
  }
  let custody : ReadCustody[Unit, Unit, String] = {
    current: () => Ok(()),
    consume: (_, _, _) => {
      events.push("consume rows")
      Ok(())
    },
    observe: (_, _) => {
      events.push("consume verification")
      Ok(())
    },
  }
  let exchange : async (@http.Request, Int32) -> Result[
    (@http.Receipt, Unit),
    String,
  ] noraise = (request, _) => {
    let name = if request.operation == "verify" {
      "verify"
    } else if request.body == b"next" {
      "second"
    } else {
      "first"
    }
    events.push(name)
    Ok(
      (
        {
          response: { accepted: true, status: 200, headers: [], body: b"", },
          use_cid: name,
        },
        (),
      ),
    )
  }
  let limits : @sequence.Limits = { max_requests: 4, max_rows: 2L, }
  let accepted = read_with_evidence(
    declared,
    limits,
    (request, _, ordinal) => exchange(request, ordinal),
    custody,
    max_pages=Some(2),
  ).unwrap()
  assert_eq(accepted.map(value => value.page), [1, 2])
  assert_eq(events, [
    "first", "consume rows", "verify", "consume verification", "second", "consume rows",
    "verify", "consume verification",
  ])
  events.clear()
  guard read_with_evidence(
      declared,
      limits,
      (request, _, ordinal) => exchange(request, ordinal),
      custody,
      max_pages=Some(1),
    )
    is Err({ issue: PageLimit, accepted, unfetched, }) else {
    fail("the next page must be refused after verification")
  }
  assert_eq(accepted.map(value => value.page), [1])
  assert_eq(unfetched.page, 2)
  assert_eq(unfetched.after, Some("next"))
  assert_eq(events, ["first", "consume rows", "verify", "consume verification"])
  events.clear()
  let tail = read_with_evidence(
    declared,
    { ..limits, max_rows: 1L, },
    (request, _, ordinal) => exchange(request, ordinal),
    custody,
    max_pages=Some(2),
  ).unwrap()
  assert_eq(tail.map(value => value.rows), [1, 0])
  assert_eq(events, [
    "first", "consume rows", "verify", "consume verification", "second", "consume rows",
    "verify", "consume verification",
  ])
  events.clear()
  guard read_with_evidence(
      declared,
      { ..limits, max_requests: 3, },
      (request, _, ordinal) => exchange(request, ordinal),
      custody,
      max_pages=Some(2),
    )
    is Err({ issue: Allowance(RequestLimit), accepted, .. }) else {
    fail("the final verification must spend a request")
  }
  assert_eq(accepted.map(value => value.rows), [1, 1])
  assert_eq(events, [
    "first", "consume rows", "verify", "consume verification", "second", "consume rows",
  ])
}

///|
async test "a quota stop keeps an accepted page and its unfetched position" {
  let calls = []
  let consumed = []
  let declared : Declaration[Array[Int32], String, Int32] = {
    next: after => Ok(Some(fixture_request(after))),
    inspect: _ => Ok(0),
    exhausted: quota => quota == 0,
    accept: (receipt, _) => Ok(Rows([1], 1, Cursor("next"), receipt.use_cid)),
  }
  let stopped = read(
    declared,
    { max_requests: 2, max_rows: 2L, },
    (request, ordinal) => {
      calls.push((ordinal, request.body))
      Ok({
        response: { accepted: true, status: 200, headers: [], body: b"a", },
        use_cid: "original",
      })
    },
    {
      current: () => Ok(()),
      observe: () => Err("unexpected observation"),
      consume: (rows, _) => {
        consumed.append(rows)
        Ok(())
      },
    },
  )
  guard stopped
    is Err(
      {
        issue: RateLimited(0),
        accepted,
        unfetched: { after: Some("next"), page: 2, },
      },
    ) else {
    abort("expected an accepted page followed by rate-limited unfetched input")
  }
  assert_eq(calls, [(0, b"")])
  assert_eq(consumed, [1])
  assert_eq(accepted[0].use_cid, "original")
  let report = stopped.unwrap_err().report(issue => issue is RateLimited(0))
  assert_true(report.diagnostic)
  assert_eq(report.cause, None)
  assert_eq(report.accepted[0].use_cid, "original")
  assert_eq(report.unfetched.after, Some("next"))
  assert_eq(report.unfetched.page, 2)
}

///|
async test "a repeated cursor stops before disclosing the rejected page" {
  let calls = Ref(0)
  let consumed = []
  let declared : Declaration[Array[Int32], String, Unit] = {
    next: after => Ok(Some(fixture_request(after))),
    inspect: _ => Ok(()),
    exhausted: _ => false,
    accept: (receipt, _) => Ok(Rows([1], 1, Cursor("repeat"), receipt.use_cid)),
  }
  let stopped = read(
    declared,
    { max_requests: 2, max_rows: 2L, },
    (_, ordinal) => {
      calls.val += 1
      Ok({
        response: { accepted: true, status: 200, headers: [], body: b"x", },
        use_cid: ordinal.to_string(),
      })
    },
    {
      current: () => Ok(()),
      observe: () => Err("unexpected observation"),
      consume: (rows, _) => {
        consumed.append(rows)
        Ok(())
      },
    },
  )
  guard stopped
    is Err(
      {
        issue: Allowance(RepeatedCursor),
        accepted,
        unfetched: { after: Some("repeat"), page: 2, },
      },
    ) else {
    abort("expected cursor cycle after the first page")
  }
  assert_eq(calls.val, 2)
  assert_eq(accepted.length(), 1)
  assert_eq(consumed, [1])
}

///|
fn progressing_fixture() -> Declaration[Array[Int32], String, Unit] {
  {
    next: after => Ok(Some(fixture_request(after))),
    inspect: _ => Ok(()),
    exhausted: _ => false,
    accept: (receipt, _) => {
      match receipt.response.body {
        b"a" => Ok(Rows([1], 1, Cursor("next"), receipt.use_cid))
        b"observation" => Ok(Observation)
        b"b" => Ok(Rows([2], 1, Done, receipt.use_cid))
        _ => Err("unexpected receipt")
      }
    },
  }
}

///|
async test "multiple pages consume observations before advancing the logical cursor" {
  let calls = []
  let delivered = []
  let observations = Ref(0)
  let bodies = [b"a", b"observation", b"b"]
  let cursors = []
  let declared = {
    ..progressing_fixture(),
    next: after => {
      cursors.push(after)
      Ok(Some(fixture_request(after)))
    },
  }
  let outcome : Result[Array[AcceptedPage], Stopped[String, Unit, String]] = read(
    declared,
    { max_requests: 3, max_rows: 2L, },
    (request, ordinal) => {
      calls.push((ordinal, request.body))
      Ok({
        response: {
          accepted: true,
          status: 200,
          headers: [],
          body: bodies[ordinal],
        },
        use_cid: ordinal.to_string(),
      })
    },
    {
      current: () => Ok(()),
      observe: () => {
        observations.val += 1
        Ok(())
      },
      consume: (rows, page) => {
        delivered.push((page, rows))
        Ok(())
      },
    },
  )
  guard outcome is Ok(pages) else { abort("expected complete pages") }
  assert_eq(calls, [(0, b""), (1, b"next"), (2, b"next")])
  assert_eq(cursors, [None, Some("next"), Some("next")])
  assert_eq(observations.val, 1)
  assert_eq(delivered, [(1, [1]), (2, [2])])
  assert_eq(pages.map(page => page.use_cid), ["0", "2"])
}

///|
async test "a listing consumes its receipt before the original children and next cursor" {
  for
    (request_limit, repeated_child, repeated_in_batch) in [
      (4, false, false),
      (5, true, false),
      (2, false, false),
      (4, false, true),
    ] {
    let base = fixture_request(None)
    let first = { ..base, path: "/items/first", }
    let second = { ..base, path: "/items/second", }
    let sent = []
    let observed = []
    let delivered = []
    let declared : ReadDeclaration[Array[String], Int32, Unit, Unit] = {
      next: position => {
        let path = if position.cursor is Some("next") {
          "/next"
        } else {
          "/list"
        }
        Ok(Some({ ..base, path, }))
      },
      accept: (receipt, ordinal, _, _) => {
        let projected = match ordinal {
          0 =>
            Followups({
              requests: [
                { request: first, key: "first", },
                {
                  request: second,
                  key: if repeated_in_batch {
                    "first"
                  } else {
                    "second"
                  },
                },
              ],
              after: Cursor("next"),
            })
          1 => Rows(["first"], 1, More, receipt.use_cid)
          2 => Rows(["second"], 1, More, receipt.use_cid)
          _ if repeated_child =>
            Followups({
              requests: [{ request: first, key: "first", }],
              after: Done,
            })
          _ => Rows([], 0, Done, receipt.use_cid)
        }
        Ok(projected)
      },
      inspect: _ => Ok(()),
      exhausted: _ => false,
      keys: rows => Some(rows),
    }
    let outcome = read_with_evidence(
      declared,
      { max_requests: request_limit, max_rows: 3L, },
      (request, _, ordinal) => {
        sent.push(request.path)
        Ok(
          (
            {
              response: {
                accepted: true,
                status: 200,
                headers: [],
                body: b"page",
              },
              use_cid: ordinal.to_string(),
            },
            ordinal,
          ),
        )
      },
      {
        current: () => Ok(()),
        observe: (ordinal, delay) => {
          guard delay is None else { return Err("unexpected wait") }
          observed.push(ordinal)
          Ok(())
        },
        consume: (rows, ordinal, page) => {
          guard observed == [0] else {
            return Err("listing receipt unavailable")
          }
          delivered.push((rows, ordinal, page))
          Ok(())
        },
      },
    )
    if request_limit == 2 {
      assert_true(outcome is Err({ issue: Allowance(RequestLimit), .. }))
      assert_eq(sent, ["/list"])
      assert_eq(delivered, [])
    } else if repeated_in_batch {
      assert_true(outcome is Err({ issue: DuplicateKey, .. }))
      assert_eq(sent, ["/list"])
      assert_eq(delivered, [])
    } else {
      assert_eq(sent, ["/list", "/items/first", "/items/second", "/next"])
      assert_eq(observed, [0])
      assert_eq(delivered[0], (["first"], 1, 1))
      assert_eq(delivered[1], (["second"], 2, 1))
      if repeated_child {
        assert_true(outcome is Err({ issue: DuplicateKey, .. }))
        assert_eq(delivered.length(), 2)
      } else {
        assert_true(outcome is Ok(_))
        assert_eq(delivered[2], ([], 3, 2))
      }
    }
  }
}

///|
async test "request and row allowances retain the first page and refuse the second" {
  for refusal in [@sequence.RequestLimit, @sequence.RowLimit] {
    let calls = Ref(0)
    let delivered = []
    let max_requests = if refusal is RequestLimit { 1 } else { 2 }
    let outcome = read(
      progressing_fixture(),
      { max_requests, max_rows: 1L, },
      (_, ordinal) => {
        calls.val += 1
        let body = if ordinal == 0 { b"a" } else { b"b" }
        Ok({
          response: { accepted: true, status: 200, headers: [], body, },
          use_cid: ordinal.to_string(),
        })
      },
      {
        current: () => Ok(()),
        observe: () => Err("unexpected observation"),
        consume: (rows, _) => {
          delivered.append(rows)
          Ok(())
        },
      },
    )
    guard outcome
      is Err(
        {
          issue: Allowance(issue),
          accepted,
          unfetched: { after: Some("next"), page: 2, },
        },
      ) else {
      abort("expected the next page to be refused")
    }
    assert_eq(issue, refusal)
    assert_eq(calls.val, max_requests)
    assert_eq(delivered, [1])
    assert_eq(accepted.map(page => page.use_cid), ["0"])
  }
}

///|
async test "cancellation at the exchange keeps the accepted prefix and sends no later request" {
  let calls = []
  let delivered = []
  let stop = Ref("original cancellation")
  let outcome = read(
    progressing_fixture(),
    { max_requests: 3, max_rows: 3L, },
    (request, ordinal) => {
      calls.push(request.body)
      if ordinal == 0 {
        Ok({
          response: { accepted: true, status: 200, headers: [], body: b"a", },
          use_cid: "first",
        })
      } else {
        Err(stop)
      }
    },
    {
      current: () => Ok(()),
      observe: () => Err(Ref("unexpected observation")),
      consume: (rows, _) => {
        delivered.append(rows)
        Ok(())
      },
    },
  )
  guard outcome
    is Err(
      {
        issue: Exchange(cause),
        accepted,
        unfetched: { after: Some("next"), page: 2, },
      },
    ) else {
    abort("expected cancellation before the second page")
  }
  assert_true(physical_equal(cause, stop))
  let report = outcome.unwrap_err().report(issue => issue is Exchange(_))
  assert_true(report.diagnostic)
  assert_true(physical_equal(report.cause.unwrap(), stop))
  assert_true(physical_equal(report.accepted, accepted))
  assert_eq(report.unfetched.after, Some("next"))
  assert_eq(report.unfetched.page, 2)
  assert_eq(accepted.map(page => page.use_cid), ["first"])
  assert_eq(calls, [b"", b"next"])
  assert_eq(delivered, [1])
}

///|
async test "the common reader rejects duplicate keys before delivering the next page" {
  for
    pages in [
      [(["one", "one"], Done)],
      [(["one"], Cursor("next")), (["one"], Done)],
    ] {
    let sent = Ref(0)
    let delivered : Array[(Array[String], String, Int32)] = []
    let declaration : ReadDeclaration[Array[String], String, Unit, Unit] = {
      next: position => Ok(Some(fixture_request(position.cursor))),
      accept: (receipt, _, position, _) => {
        let (keys, next) = pages[position.page - 1]
        Ok(Rows(keys, keys.length(), next, receipt.use_cid))
      },
      inspect: _ => Ok(()),
      exhausted: _ => false,
      keys: keys => Some(keys),
    }
    let result = read_with_evidence(
      declaration,
      { max_requests: 3, max_rows: 3L, },
      (request, _, ordinal) => {
        sent.val += 1
        Ok(
          (
            {
              use_cid: ordinal.to_string(),
              response: {
                accepted: true,
                status: 200,
                headers: [],
                body: request.body,
              },
            },
            ordinal.to_string(),
          ),
        )
      },
      {
        current: () => Ok(()),
        observe: (_, _) => Err(()),
        consume: (keys, original, page) => {
          delivered.push((keys, original, page))
          Ok(())
        },
      },
      max_pages=Some(2),
    )
    assert_true(result is Err({ issue: DuplicateKey, .. }))
    assert_eq(sent.val, pages.length())
    if pages.length() == 1 {
      assert_eq(delivered, [])
    } else {
      assert_eq(delivered, [(["one"], "0", 1)])
    }
  }
}

///|
async test "a common Source read stopped after receipt discloses no page and sends no continuation" {
  let sent = []
  let delivered = []
  let current = Ref(true)
  let outcome = read(
    progressing_fixture(),
    { max_requests: 2, max_rows: 2L, },
    (request, ordinal) => {
      sent.push((ordinal, request.body))
      current.val = false
      Ok({
        response: { accepted: true, status: 200, headers: [], body: b"a", },
        use_cid: "original-receipt",
      })
    },
    {
      current: () => if current.val { Ok(()) } else { Err("stopped") },
      observe: () => Err("unexpected observation"),
      consume: (rows, _) => {
        delivered.append(rows)
        Ok(())
      },
    },
  )
  assert_true(
    outcome
    is Err(
      {
        issue: Exchange("stopped"),
        accepted: [],
        unfetched: { after: None, page: 1, },
      },
    ),
  )
  assert_eq(sent, [(0, b"")])
  assert_true(delivered.is_empty())
}

///|
async test "a continued child cannot replace the leading page receipt" {
  let observed = []
  let declaration : ReadDeclaration[Unit, Int32, Unit, Unit] = {
    next: _ => Ok(Some(fixture_request(None))),
    inspect: _ => Ok(()),
    exhausted: _ => false,
    keys: _ => None,
    accept: (receipt, ordinal, _, _) => {
      match ordinal {
        0 => Ok(ContinuePage)
        1 =>
          Ok(
            Followups({
              requests: [{ request: fixture_request(None), key: "child", }],
              after: Done,
            }),
          )
        2 => Ok(ContinueFollowup(fixture_request(None)))
        _ => Ok(Rows((), 1, Done, receipt.use_cid))
      }
    },
  }
  let readout = read_with_evidence(
    declaration,
    { max_requests: 4, max_rows: 1L, },
    (_, _, ordinal) => {
      Ok(
        (
          {
            use_cid: ordinal.to_string(),
            response: { accepted: true, status: 200, headers: [], body: b"", },
          },
          ordinal,
        ),
      )
    },
    {
      current: () => Ok(()),
      observe: (ordinal, _) => {
        observed.push(ordinal)
        Ok(())
      },
      consume: (_, ordinal, _) => {
        guard ordinal == 3 && observed == [0, 1, 2] else {
          return Err("response order")
        }
        Ok(())
      },
    },
  )
  guard readout is Ok(pages) else { fail("expected a captured page") }
  assert_eq(pages.map(page => page.use_cid), ["0"])
}

///|
async test "a declared empty tail spends one request and must deliver an empty page" {
  for
    (next, row_limit, tail_rows, request_limit, page_limit, requests, delivered) in [
      (EmptyTail("next"), 1L, 0, 2, 2, [None, Some("next")], [1, 0]),
      (EmptyTail("next"), 1L, 1, 2, 2, [None, Some("next")], [1]),
      (EmptyTail("next"), 2L, 1, 2, 2, [None, Some("next")], [1]),
      (EmptyTail("next"), 1L, 0, 1, 2, [None], [1]),
      (EmptyTail("next"), 1L, 0, 2, 1, [None], []),
      (Cursor("next"), 1L, 0, 2, 2, [None], []),
    ] {
    let sent = []
    let consumed = []
    let declared : ReadDeclaration[Int32, Int32, Unit, Unit] = {
      next: position => Ok(Some(fixture_request(position.cursor))),
      accept: (receipt, ordinal, position, _) => {
        guard position.empty_tail == (ordinal != 0) else { return Err(()) }
        if ordinal == 0 {
          Ok(Rows(1, 1, next, receipt.use_cid))
        } else {
          Ok(Rows(tail_rows, tail_rows, Done, receipt.use_cid))
        }
      },
      inspect: _ => Ok(()),
      exhausted: _ => false,
      keys: _ => None,
    }
    let result : Result[Array[AcceptedPage], Stopped[Unit, Unit, Unit]] = read_with_evidence(
      declared,
      { max_requests: request_limit, max_rows: row_limit, },
      (_, position, ordinal) => {
        sent.push(position.cursor)
        Ok(
          (
            {
              response: { accepted: true, status: 200, headers: [], body: b"", },
              use_cid: ordinal.to_string(),
            },
            ordinal,
          ),
        )
      },
      {
        current: () => Ok(()),
        observe: (_, _) => Ok(()),
        consume: (rows, _, _) => {
          consumed.push(rows)
          Ok(())
        },
      },
      max_pages=Some(page_limit),
    )
    assert_eq(sent, requests)
    assert_eq(consumed, delivered)
    match (delivered.length(), request_limit, page_limit) {
      (2, _, _) => assert_true(result is Ok(_))
      (_, 1, _) =>
        assert_true(result is Err({ issue: Allowance(RequestLimit), .. }))
      (_, _, 1) => assert_true(result is Err({ issue: PageLimit, .. }))
      _ => assert_true(result is Err({ issue: Allowance(RowLimit), .. }))
    }
  }
}
