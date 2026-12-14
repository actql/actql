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
async test "HTTP page advancement requires acknowledgement and stops at a refused page" {
  let events = []
  let result : Result[Unit, HttpSourcePagesIssue[RestPageIssue]] = drive_http_source_pages(
    5,
    fn(attempt, page) {
      if attempt != page {
        abort("unexpected page")
      }
      events.push(("exchange", page))
      Ok({
        verb: Get,
        status: 200,
        retry_after: None,
        observed_at_ms: 0L,
        authorised_until_ms: 1000L,
        acknowledge_retry: fn() { abort("unexpected retry") },
        consume: fn() {
          let body = if page == 0 {
            b"{\"ok\":true,\"items\":[{\"id\":1}],\"next\":\"original\"}"
          } else {
            b"{\"ok\":false,\"error\":\"expired\"}"
          }
          @decode.open_object(rest_test_decode(body))
          .map_err(_ => InvalidResponse)
          .bind(root => rest_check_success_fields(root, "ok", "error"))
          .map(_ => {
            events.push(("ack", page))
            false
          })
        },
      })
    },
    fn(_) { abort("unexpected wait") },
  )
  assert_true(result is Err(Host(ProviderError("expired"))))
  assert_eq(events, [("exchange", 0), ("ack", 0), ("exchange", 1)])
}
