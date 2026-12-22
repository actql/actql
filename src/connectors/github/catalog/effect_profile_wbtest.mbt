///|
test "installed comment profile keeps original mapping text and refuses NFC duplicates" {
  let field : CommentProfileField = {
    target: "title",
    field: "cafe\u0301\r\n",
    null_behavior: "reject",
  }
  let write : CommentProfileWrite = {
    resource: "issue_comments",
    sources: [field],
  }
  assert_eq(check_comment_profile_writes([write]), Ok(()))
  assert_eq(write.sources[0].field, "cafe\u0301\r\n")
  let duplicate = { ..write, sources: [{ ..field, field: "café\r\n", }], }
  assert_eq(
    check_comment_profile_writes([write, duplicate]),
    Err(InvalidProfile),
  )
  let distinct = { ..write, sources: [{ ..field, field: "café\n", }], }
  assert_eq(check_comment_profile_writes([write, distinct]), Ok(()))
}

///|
test "profiles sharing one GitHub repository only own their authored Mapping" {
  let cursor = text => {
    let value = @source.parse_json_bytes_preserving(@utf8.encode(text), {
      max_input_bytes: 8192,
      max_nodes: 128,
      max_depth: 16,
    }).unwrap()
    @decode.admit(value, {
      max_nodes: 128,
      max_depth: 16,
      max_string_bytes: 2048,
      max_total_string_bytes: 8192,
    }).unwrap()
  }
  let profile = body => {
    let wire =
      $|{"version":"actql-installed-github-effect/0.1","connectorId":"gh-shared","accountConfigurationWire":"{}","siteProfilePath":"/test/site.json","publicationPath":"/test/publication.json","writes":[{"resource":"issue_comments","sources":[{"target":"subject_id","field":"node_id","null_behavior":"reject"},{"target":"body","field":"\{body}","null_behavior":"reject"}]}]}
    read_installed_comment_profile(cursor(wire), b"{}").unwrap()
  }
  let mapping = body => {
    let wire =
      $|{"target_ref":"connector://gh-shared/issue_comments","row_mapping":{"body":{"field":"\{body}","null_behavior":"reject"},"subject_id":{"field":"node_id","null_behavior":"reject"}}}
    cursor(wire)
  }
  let first = profile("comment")
  let second = profile("other_comment")
  assert_true(first.owns_create_mapping("issue_comments", mapping("comment")))
  assert_false(
    first.owns_create_mapping("issue_comments", mapping("other_comment")),
  )
  assert_true(
    second.owns_create_mapping("issue_comments", mapping("other_comment")),
  )
  assert_false(second.owns_create_mapping("issue_comments", mapping("comment")))
}
