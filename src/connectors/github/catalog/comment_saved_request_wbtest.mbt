///|
test "saved comment recovery verifies the independently approved text and DispatchKey" {
  let origin = "https://api.github.com"
  let subject_id = "I_original"
  let text = "café\r\n"
  let key = "sha256:" + @sha.hex(b"original-dispatch")
  let saved = finalize_comment_request(origin, subject_id, text, key).unwrap()
  let decoded : Json = {
    "version": Json(comment_request_version),
    "origin": Json(origin),
    "method": "POST",
    "path": "/graphql",
    "subjectId": Json(subject_id),
    "logicalBody": Json(text),
    "requestTag": Json(key),
    "requestCid": Json(saved.request_cid),
    "body": Json(saved.body),
  }
  let cursor = saved_comment_test_cursor(decoded)
  let approved : Json = { "subject_id": Json(subject_id), "body": Json(text) }
  let approved_wire = approved
  let approved = @canonical.from_json(approved_wire, 4, 2, 128)
  let restored = admit_installed_saved_comment_request(
    origin,
    "issue_comments",
    approved,
    key,
    saved.request_cid,
    cursor,
  ).unwrap()
  assert_eq(restored.request.body, @utf8.encode(saved.body))
  assert_eq(restored.request_cid, saved.request_cid)
  assert_eq(restored.dispatch_key_cid, key)
  assert_true(
    admit_installed_saved_comment_request(
      origin,
      "issue_comments",
      approved,
      "sha256:" + @sha.hex(b"different-dispatch"),
      saved.request_cid,
      cursor,
    )
    is Err(BindingChanged),
  )
  let exchange = comment_http_exchange(CreateComment)
  let boundary = "sha256:" + @sha.hex(b"original-repository-boundary")
  let binding : Json = [
    "github",
    "issue_comment",
    Json(boundary),
    Json(exchange.operation),
    Json(origin),
    "POST",
    Json(exchange.path),
    Json::array(
      exchange.headers.map(header => [Json(header.0), Json(header.1)]),
    ),
    Json(exchange.response_headers),
    Json(exchange.max_request_bytes),
    Json(exchange.max_response_bytes),
    "issue_comments",
    { "separator": "\n\n", "prefix": "<!-- actql:effect:", "suffix": " -->" },
  ]
  assert_eq(
    comment_recovery_binding(
      "github", origin, "issue_comments", boundary, exchange,
    ),
    binding,
  )
  let fresh = prepare_installed_comment_row(
    origin,
    "issue_comments",
    boundary,
    { node_id: "R_original", database_id: 123L, name_with_owner: "owner/repo", },
    approved,
  ).unwrap()
  assert_eq((fresh.finalize)(key), Some((saved.request_cid, decoded)))
  assert_eq(fresh.target_resource, "issues")
  let recovery = saved_comment_test_cursor([
    binding,
    [[Json(saved.request_cid), approved_wire, decoded]],
    Json("sha256:" + @sha.hex(b"runtime-bundle")),
  ])
  let original = admit_installed_saved_comment_row(
    origin, "issue_comments", boundary, recovery, 0, 1, approved, key,
  ).unwrap()
  assert_eq(original.request.body, restored.request.body)
  assert_eq(
    Some(fresh.logical_request_cid),
    comment_logical_request_cid(original.logical, boundary, "issue_comments"),
  )
  assert_true(
    admit_installed_saved_comment_row(
      origin, "issue_comments", boundary, recovery, 0, 2, approved, key,
    )
    is Err(BindingChanged),
  )
  assert_true(
    admit_installed_saved_comment_row(
      origin, "issue_comments", "foreign", recovery, 0, 1, approved, key,
    )
    is Err(BindingChanged),
  )
}

///|
fn saved_comment_test_cursor(value : Json) -> @decode.Cursor {
  let raw = @source.parse_json_bytes_preserving(
    @utf8.encode(value.stringify()),
    { max_input_bytes: 8192, max_nodes: 128, max_depth: 16, },
  ).unwrap()
  @decode.admit(raw, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 4096,
    max_total_string_bytes: 8192,
  }).unwrap()
}
