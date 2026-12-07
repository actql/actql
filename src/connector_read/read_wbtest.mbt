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
async test "a quota stop keeps an accepted page and its unfetched position" {
  let calls = []
  let consumed = []
  let declared : Declaration[Int32, String, Int32] = {
    next: after => Ok(Some(fixture_request(after))),
    inspect: _ => Ok(0),
    exhausted: quota => quota == 0,
    accept: (receipt, _) => Ok(Rows([1], Cursor("next"), receipt.use_cid)),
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
}

///|
async test "a repeated cursor stops before disclosing the rejected page" {
  let calls = Ref(0)
  let consumed = []
  let declared : Declaration[Int32, String, Unit] = {
    next: after => Ok(Some(fixture_request(after))),
    inspect: _ => Ok(()),
    exhausted: _ => false,
    accept: (receipt, _) => Ok(Rows([1], Cursor("repeat"), receipt.use_cid)),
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
