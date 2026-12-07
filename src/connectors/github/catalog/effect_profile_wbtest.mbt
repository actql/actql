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
