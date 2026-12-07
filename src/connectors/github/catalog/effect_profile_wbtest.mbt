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
test "installed comment profile admits the original Site and publication before installing the mappings" {
  let wire =
    #|{"accountConfigurationWire":"{}","connectorId":"original","publicationPath":"/publication.json","siteProfilePath":"/site.json","version":"actql-installed-github-effect/0.1","writes":[{"resource":"issue_comments","sources":[{"field":"cafe\u0301","null_behavior":"reject","target":"body"}]}]}
  let decode = (text : String) => {
    let source = @source.parse_json(text, {
      max_input_bytes: 1024,
      max_nodes: 40,
      max_depth: 8,
    }).unwrap()
    @decode.admit(source, {
      max_nodes: 40,
      max_depth: 8,
      max_string_bytes: 1024,
      max_total_string_bytes: 1024,
    }).unwrap()
  }
  let absolute = (path : String) => path.has_prefix("/")
  let profile = admit_comment_effect_profile(decode(wire), absolute).unwrap()
  assert_eq(profile.site_profile_path, "/site.json")
  assert_eq(profile.publication_path, "/publication.json")
  assert_eq(profile.writes[0].sources[0].field, "cafe\u0301")
  for
    invalid in [
      wire.replace(old="/site.json", new="relative.json"),
      wire.replace(old="\"version\":", new="\"extra\":0,\"version\":"),
      wire.replace(old="\"field\":", new="\"foreign\":"),
    ] {
    assert_true(
      admit_comment_effect_profile(decode(invalid), absolute)
      is Err(InvalidProfile),
    )
  }
}
