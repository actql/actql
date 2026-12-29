///|
pub fn acquisition() -> @fixture.Case {
  let published = @rows.restore_relation_row_declaration(
    "fixture",
    "github",
    "github/0.1",
    @catalog.installed_read_view_document(),
    None,
  ).unwrap()
  let catalog = @rows.row_declaration_catalog_cid(published)

  let profile =
    #|{"version":"actql-installed-github-source/0.1","connectorId":"fixture","siteProfilePath":"/source/site.json","publicationPath":"/source/publication.json","accountConfigurationWire":"{}","limits":{"maxSecretBytes":1024,"maxResponseBytes":65536,"maxTotalResponseBytes":262144,"maxNodes":4096,"maxDepth":32,"maxRows":4,"maxPages":3,"maxRequests":4,"perPage":4,"maxRequestBytes":16384,"maxCursorBytes":3072,"maxIdentityBytes":65536,"maxTargetBytes":1024,"maxValueNodes":4096,"maxValueTextBytes":65536,"maxRowsWireBytes":65536,"maxRowsWireNodes":4096,"maxRowsWireDepth":32,"maxDeclarationBytes":12288,"maxDeclarationNodes":16384}}
  let site =
    #|{"version":"actql-installed-github-site/0.1","apiOrigin":"https://github.invalid","owner":"octo","repo":"hello","namespaceId":"ns","environment":"test","siteKey":"github-read","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","tokenEnvironment":"GITHUB_FIXTURE_TOKEN","caPath":"/original/ca","journalRoot":"/original/journal"}
  let publication =
    $|{"version":"actql-github-publication/0.1","connectorId":"fixture","apiOrigin":"https://github.invalid","owner":"octo","repo":"hello","catalogCid":"\{catalog}","repository":{"id":1296269,"node_id":"R_A"}}
  let empty =
    #|{"totalCount":0,"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}
  let nodes = [(3, 4), (2, 0), (1, 4)]
    .map(pair => {
      let item =
        $|{"__typename":"Issue","number":\{pair.0},"id":"I_\{pair.0}","title":"test","body":"","state":"OPEN","stateReason":null,"author":null,"labels":\{empty},"assignees":\{empty},"comments":{"totalCount":\{pair.1}},"milestone":null,"createdAt":"2026-10-01T00:00:00Z","updatedAt":"2026-10-02T00:00:00Z","closedAt":null,"url":"https://github.com/octo/hello/issues/\{pair.0}"}
      item
    })
    .join(",")
  let page =
    $|{"data":{"node":{"__typename":"Repository","id":"R_A","databaseId":1296269,"nameWithOwner":"octo/hello","issues":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[\{nodes}]}}}}
  {
    name: "github",
    connection: "github:fixture",
    resource: "issues",
    profile,
    site,
    files: Map([("/source/publication.json", publication)]),
    queries: [
      (
        "SELECT comments AS score FROM dock.issues WHERE comments > 0",
        ["{\"score\":\"4\"}", "{\"score\":\"4\"}"],
        false,
      ),
      (
        "SELECT number AS id, comments AS score FROM dock.issues WHERE comments >= 0 ORDER BY comments, number LIMIT 2",
        ["{\"id\":\"2\",\"score\":\"0\"}", "{\"id\":\"1\",\"score\":\"4\"}"],
        true,
      ),
      (
        "SELECT comments AS score FROM dock.issues WHERE comments < 0",
        [],
        false,
      ),
      (
        "SELECT comments AS score FROM dock.issues WHERE author IS NOT NULL",
        [],
        false,
      ),
    ],
    whole: false,
    input_format: "sql",
    score_type: "int64",
    requests: 1,
    store: None,
    respond: (request, _) => {
      guard request.path == "/graphql" && request.verb is Post else {
        abort("unexpected operation")
      }
      @utf8.encode(page)
    },
  }
}
