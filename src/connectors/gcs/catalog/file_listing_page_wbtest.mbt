///|
fn gcs_file_listing_page_fixture(body : String) -> @decode.Cursor {
  let node = @source.parse_json(body, {
    max_input_bytes: 4096,
    max_nodes: 64,
    max_depth: 8,
  }).unwrap()
  @decode.admit(node, {
    max_nodes: 64,
    max_depth: 8,
    max_string_bytes: 4096,
    max_total_string_bytes: 4096,
  }).unwrap()
}

///|
test "GCS files keeps an opaque generation and the original object name" {
  let body =
    #|{"kind":"storage#objects","prefixes":[],"items":[{"bucket":"fixture","name":"reports/a\u001fb","generation":"18446744073709551615","size":"9007199254740991","contentType":"text/plain","updated":"2026-01-03T12:13:14.123456789Z"}],"nextPageToken":"later"}
  let seen = []
  let page = admit_gcs_file_listing_page(
    gcs_file_listing_page_fixture(body),
    "fixture",
    "reports/",
    1,
    name => {
      seen.push(name)
      Some(Json("owned fixture reference"))
    },
  ).unwrap()
  assert_eq(seen, ["reports/a\u{001f}b"])
  assert_eq(page.next_token, Some("later"))
  guard page.items[0] is Object(item) else { fail("listing item") }
  assert_eq(item["version"], Json("18446744073709551615"))
  assert_eq(item["modified_at"], Json("2026-01-03T12:13:14.123456789Z"))
  assert_eq(item["size_bytes"], Json::number(9007199254740991.0))
}

///|
test "GCS files keeps empty continuation and rejects foreign metadata or an oversized provider page" {
  let empty =
    #|{"kind":"storage#objects","nextPageToken":"later"}
  let seen = Ref(0)
  let issue_reference = _ => {
    seen.val += 1
    Some(Json("owned fixture reference"))
  }
  let page = admit_gcs_file_listing_page(
    gcs_file_listing_page_fixture(empty),
    "fixture",
    "",
    1,
    issue_reference,
  ).unwrap()
  assert_true(page.items.is_empty())
  assert_eq(page.next_token, Some("later"))
  let foreign =
    #|{"kind":"storage#objects","items":[{"bucket":"foreign","name":"a","generation":"1","size":"0"}]}
  assert_true(
    admit_gcs_file_listing_page(
      gcs_file_listing_page_fixture(foreign),
      "fixture",
      "",
      1,
      issue_reference,
    )
    is Err(ObjectMismatch),
  )
  assert_true(
    admit_gcs_file_listing_page(
      gcs_file_listing_page_fixture(foreign),
      "fixture",
      "",
      0,
      issue_reference,
    )
    is Err(BudgetExceeded),
  )
  assert_eq(seen.val, 0)
}
