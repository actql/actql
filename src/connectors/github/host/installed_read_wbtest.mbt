///|
fn github_read_fixture_cursor(wire : String) -> @decode.Cursor {
  let source = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 128,
    max_depth: 16,
  }).unwrap()
  @decode.admit(source, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
}

///|
fn github_read_fixture_adoption(
  owner : String,
  catalog_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> @local.InstalledHttpSourceAdoption {
  let profile =
    #| {"version":"actql-installed-github-source/0.1","connectorId":"fixture","siteProfilePath":"/source/site.json","publicationPath":"/source/publication.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":65536,"maxTotalResponseBytes":262144,"maxNodes":4096,"maxDepth":32,"maxRows":3,"maxPages":3,"maxRequests":4,"perPage":1,"maxRequestBytes":16384,"maxCursorBytes":3072,"maxIdentityBytes":65536,"maxTargetBytes":1024,"maxValueNodes":4096,"maxValueTextBytes":65536,"maxRowsWireBytes":65536,"maxRowsWireNodes":4096,"maxRowsWireDepth":32,"maxDeclarationBytes":12288,"maxDeclarationNodes":16384}}
  let wire =
    $| {"version":"actql-github-publication/0.1","connectorId":"fixture","apiOrigin":"https://github.invalid","owner":"octo","repo":"hello","catalogCid":"\{catalog_cid}","repository":{"id":1296269,"node_id":"R_A"}}
  {
    origin: "https://github.invalid",
    profile: @local.installed_http_source_profile(
      github_read_fixture_cursor(profile),
    ),
    site_fields: Map([
      ("owner", github_read_fixture_cursor("\"" + owner + "\"")),
      ("repo", github_read_fixture_cursor("\"hello\"")),
    ]),
    files: Map([
      (
        "/source/publication.json",
        { wire, cursor: github_read_fixture_cursor(wire), },
      ),
    ]),
    project_store_command: None,
    fund,
  }
}

///|
test "adopted GitHub restores the published catalog for one authorized GraphQL operation" {
  let published = @rows.restore_relation_row_declaration(
    "fixture",
    "github",
    "github/0.1",
    @catalog.installed_read_view_document(),
    None,
  ).unwrap()
  let catalog = @rows.row_declaration_catalog_cid(published)
  let adoption = github_read_fixture_adoption("octo", catalog, (_, _) => true)
  assert_eq(github_source_selected_files(adoption.profile).unwrap(), [
    "/source/publication.json",
  ])
  let installed = admit_github_source_definition(adoption).unwrap()
  assert_eq(@rows.row_declaration_catalog_cid(installed.declaration), catalog)
  assert_eq(installed.operations.length(), 1)
  let operation = installed.operations[0]
  assert_eq(operation.name, "github:graphql:read")
  assert_true(operation.verb is JsonPost)
  assert_true(operation.route is FixedPath("/graphql", ExactPath))
  assert_eq(operation.request_headers, @catalog.request_headers())
  assert_eq(operation.response_headers, @catalog.response_headers)
}

///|
test "adopted GitHub refuses foreign repository or catalog material" {
  let funded = Ref(0)
  let foreign = github_read_fixture_adoption("other", "foreign-catalog", (_, _) => {
    funded.val += 1
    true
  })
  assert_true(admit_github_source_definition(foreign) is Err(Profile))
  assert_eq(funded.val, 0)
  let wrong_catalog = github_read_fixture_adoption("octo", "foreign-catalog", (
    _,
    _,
  ) => true)
  assert_true(admit_github_source_definition(wrong_catalog) is Err(Profile))
}

///|
test "GitHub comment publication binds its write permission and fields to the adopted Catalog" {
  let declaration = @rows.restore_relation_row_declaration(
    "gh-hello",
    "github",
    "github/0.1",
    @catalog.installed_read_view_document(),
    None,
  ).unwrap()
  let profile = id => {
    let wire =
      $|{"version":"actql-installed-github-effect/0.1","connectorId":"\{id}","accountConfigurationWire":"{}","siteProfilePath":"/site","publicationPath":"/publication","writes":[{"resource":"issue_comments","sources":[{"target":"subject_id","field":"node_id","null_behavior":"reject"},{"target":"body","field":"comment","null_behavior":"reject"}]}]}
    github_read_fixture_cursor(wire)
  }
  let mappings = @catalog.publish_installed_comment_mappings(
    profile("gh-hello"),
    declaration,
  ).unwrap()
  assert_eq(mappings.length(), 1)
  let mapping = mappings[0]
  assert_eq(mapping.resource, "issue_comments")
  assert_eq(mapping.write_fields, ["body", "subject_id"])
  assert_true(
    mapping.body.contains(
      "\"row_mapping\":{\"body\":{\"field\":\"comment\",\"null_behavior\":\"reject\"},\"subject_id\":{\"field\":\"node_id\",\"null_behavior\":\"reject\"}}",
    ),
  )
  assert_true(
    mapping.body.contains(
      "\"permission_rules\":[{\"effect_kind\":\"create\",\"permissions\":[\"github:issues:comment:create\"],\"selector_class\":\"none\",\"write_fields\":[\"body\",\"subject_id\"]}]",
    ),
  )
  assert_true(
    @catalog.publish_installed_comment_mappings(profile("gh-copy"), declaration)
    is Err(InvalidSpecification),
  )
}
