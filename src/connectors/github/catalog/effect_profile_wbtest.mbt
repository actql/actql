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
    cursor(wire)
  }
  let mapping = body => {
    let wire =
      $|{"target_ref":"connector://gh-shared/issue_comments","row_mapping":{"body":{"field":"\{body}","null_behavior":"reject"},"subject_id":{"field":"node_id","null_behavior":"reject"}}}
    cursor(wire)
  }
  let site = cursor(
    (
      #|{"version":"actql-installed-github-site/0.1","apiOrigin":"https://api.github.com","owner":"example","repo":"project","namespaceId":"workspace","environment":"test","siteKey":"site","siteGeneration":1,"credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/test/key","journalRoot":"/test/journal","tokenEnvironment":"GITHUB_TOKEN"}
    ),
  )
  let target : @installed_effect.InstalledHttpEffectTargetInput = {
    profile: profile("comment"),
    site,
    account: b"{}",
    authority: "issuer",
    connection: "github:api.github.com/example/project",
    origin: "https://api.github.com",
    resource: "issue_comments",
  }
  let first = admit_installed_comment_target(target).unwrap()
  let second = admit_installed_comment_target({
    ..target,
    profile: profile("other_comment"),
  }).unwrap()
  assert_true((first.owns_mapping)(mapping("comment")))
  assert_false((first.owns_mapping)(mapping("other_comment")))
  assert_true((second.owns_mapping)(mapping("other_comment")))
  assert_false((second.owns_mapping)(mapping("comment")))
  let (resource, read) = first.read_resource.unwrap()
  assert_eq(resource, "issues")
  assert_eq(read.operation, "github:graphql:read")
  assert_true(
    admit_installed_comment_target({ ..target, account: b"[]", }) is None,
  )
  assert_true(
    admit_installed_comment_target({ ..target, authority: "other", }) is None,
  )
  assert_true(
    admit_installed_comment_target({ ..target, connection: "other", }) is None,
  )
  assert_true(
    admit_installed_comment_target({ ..target, origin: "https://other.test", })
    is None,
  )
}
