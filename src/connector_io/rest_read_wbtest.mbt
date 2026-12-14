///|
fn rest_test_decode(bytes : Bytes) -> @decode.Cursor {
  let source = @source.parse_json_bytes_preserving(bytes, {
    max_input_bytes: 2048,
    max_nodes: 40,
    max_depth: 5,
  }).unwrap()
  @decode.admit(source, {
    max_nodes: 40,
    max_depth: 5,
    max_string_bytes: 2048,
    max_total_string_bytes: 2048,
  }).unwrap()
}

///|
fn rest_test_page(
  pagination : RestPagination,
  position : RestPagePosition,
  body : Bytes,
  headers~ : Array[(String, String)] = [],
  rows~ : Int32 = 2,
) -> Result[RestPagePosition, RestPageIssue] {
  rest_next_position(
    pagination,
    position,
    rest_test_decode(body),
    body,
    headers,
    origin="https://provider.example",
    path="/items",
    row_count=rows,
    requested_rows=2,
    max_continuation_bytes=256,
  )
}

///|
test "REST cursor and token keep original contents and enforce the declared end" {
  assert_eq(
    rest_test_page(
      Cursor(parameter="after", at=["next"], more_at=Some(["more"])),
      First,
      b"{\"next\":\"a+/=\",\"more\":true}",
    ),
    Ok(Query(parameter="after", value="a+/=")),
  )
  assert_eq(
    rest_test_page(
      Cursor(parameter="after", at=["next"], more_at=Some(["more"])),
      First,
      b"{\"next\":null,\"more\":true}",
    ),
    Err(InvalidContinuation),
  )
  assert_eq(
    rest_test_page(
      PageToken(parameter="page", at=["next"]),
      First,
      b"{\"next\":\"\"}",
    ),
    Ok(End),
  )
  assert_eq(rest_test_page(Single, First, b"[]"), Ok(End))
}

///|
test "REST offset counts real rows and refuses an empty page before a declared total" {
  let pagination = Offset(parameter="offset", start=5L, end=TotalAt(["total"]))
  let first = rest_first_position(pagination)
  let second = rest_test_page(pagination, first, b"{\"total\":8}").unwrap()
  assert_eq(second, OffsetAt(parameter="offset", value=7L))
  assert_eq(
    rest_test_page(pagination, second, b"{\"total\":8}", rows=1),
    Ok(End),
  )
  assert_eq(
    rest_test_page(pagination, second, b"{\"total\":8}", rows=0),
    Err(InvalidContinuation),
  )
  assert_eq(
    rest_test_page(pagination, first, b"{\"total\":8.0000000000000001}"),
    Err(InvalidContinuation),
  )
}

///|
test "REST URL and Link continuation remain on the original origin and resource" {
  let pagination = NextUrl(at=["next"])
  assert_eq(
    rest_test_page(
      pagination,
      First,
      b"{\"next\":\"https://provider.example/items?after=a%2B\"}",
    ),
    Ok(Target("/items?after=a%2B")),
  )
  for
    body in [
      b"{\"next\":\"https://provider.example.other/items?after=a\"}", b"{\"next\":\"//provider.example/items?after=a\"}",
      b"{\"next\":\"/items/other?after=a\"}",
    ] {
    assert_eq(rest_test_page(pagination, First, body), Err(InvalidContinuation))
  }
  assert_eq(
    rest_test_page(LinkNext, First, b"{}", headers=[
      (
        "Link", "</items?before=a>; rel=prev; title=\"one,two;three\", <?after=b>; rel=\"next alternate\"",
      ),
    ]),
    Ok(Target("/items?after=b")),
  )
  assert_eq(
    rest_test_page(LinkNext, First, b"{}", headers=[
      ("Link", "</items?after=a>; rel=next"),
      ("link", "</items?after=b>; rel=next"),
    ]),
    Err(InvalidContinuation),
  )
}

///|
async test "REST page advancement requires the preceding acknowledgement and never sends after a refusal" {
  let definition = {
    operation: "list",
    origin: "https://provider.example",
    path: "/items",
    auth: Bearer,
    query: [("type", "current")],
    page_size: Some(("limit", 5)),
    headers: [],
    response_headers: [],
    response: SuccessField(status=200, ok="ok", error="error"),
    items: ["items"],
    pagination: Cursor(parameter="after", at=["next"], more_at=None),
  }
  let events = []
  let request_count = Ref(0)
  let outcome : Result[Unit, RestReadIssue[String]] = drive_rest_read(
    definition,
    {
      max_pages: 5,
      max_rows: 3L,
      max_page_rows: 2,
      max_continuation_bytes: 30,
    },
    {
      exchange: fn(request) {
        request_count.val += 1
        events.push("exchange")
        let (query, body) = match request_count.val {
          1 =>
            (
              [("type", "current"), ("limit", "2")],
              b"{\"ok\":true,\"items\":[{\"id\":1}],\"next\":\"original\"}",
            )
          2 =>
            (
              [("type", "current"), ("limit", "2"), ("after", "original")],
              b"{\"ok\":false,\"error\":\"expired\"}",
            )
          _ => abort("unexpected exchange")
        }
        if request.query != query || request.path != "/items" {
          abort("unexpected request")
        }
        Ok({ accepted: true, status: 200, headers: [], body, })
      },
      decode: body => Ok((rest_test_decode(body), body)),
      project: (_, maximum) => {
        if maximum != 2 {
          abort("unexpected remaining rows")
        }
        events.push("project")
        Ok(1)
      },
      consume: fn(rows) {
        if rows != 1 {
          abort("unexpected row count")
        }
        events.push("ack")
        Ok(())
      },
    },
  )
  assert_true(outcome is Err(Page(ProviderError("expired"))))
  assert_eq(events, ["exchange", "project", "ack", "exchange"])
}
