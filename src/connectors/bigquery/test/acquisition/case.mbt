///|
pub fn acquisition() -> @fixture.Case {
  let profile =
    #|{"version":"actql-installed-bigquery-source/0.1","siteProfilePath":"/source/site.json","accountConfigurationWire":"{}","connectorId":"bigquery","resource":"usage_30d","project":"acme-project","dataset":"product","table":"usage","location":"EU","metadataPath":"/source/metadata.json","limits":{"maxSecretBytes":1024,"maxResponseBytes":4096,"maxTotalResponseBytes":32768,"maxNodes":1000,"maxDepth":16,"maxNameBytes":256,"maxRows":4,"perPage":4,"maxValueNodes":1000,"maxValueTextBytes":4096,"maxCursorBytes":256,"maxIdentityBytes":1024,"maxTargetBytes":8192,"maxRouteComponentBytes":1024,"maxRowsWireBytes":65536,"maxRowsWireNodes":4096,"maxRowsWireDepth":16,"maxRequestBytes":8192,"maxPages":4,"maxRequests":8,"pollDelayMs":0,"maxDeclarationBytes":200000,"maxDeclarationNodes":20000,"maxCaBytes":8192,"maxFields":16,"maxSchemaBytes":4096,"maxResults":4,"timeoutMs":0,"maximumBytesBilled":"1000000"}}
  let site =
    #|{"version":"actql-installed-bigquery-site/0.1","apiOrigin":"https://service.example","namespaceId":"fixture","environment":"test","siteKey":"read","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","tokenEnvironment":"FIXTURE_TOKEN","journalRoot":"/original/journal"}
  let metadata =
    #|{"version":"actql-bigquery-read-metadata/0.1","connectorId":"bigquery","apiOrigin":"https://service.example","resource":"usage_30d","project":"acme-project","dataset":"product","table":"usage","location":"EU","body":"eyJraW5kIjoiYmlncXVlcnkjdGFibGUiLCJldGFnIjoib3JpZ2luYWwtbWV0YWRhdGEiLCJ0eXBlIjoiVEFCTEUiLCJ0YWJsZVJlZmVyZW5jZSI6eyJwcm9qZWN0SWQiOiJhY21lLXByb2plY3QiLCJkYXRhc2V0SWQiOiJwcm9kdWN0IiwidGFibGVJZCI6InVzYWdlIn0sInNjaGVtYSI6eyJmaWVsZHMiOlt7Im5hbWUiOiJUUkVORCIsInR5cGUiOiJTVFJJTkciLCJtb2RlIjoiTlVMTEFCTEUifV19fQ=="}

  let job = Ref("")
  let filter = Ref("")
  {
    name: "bigquery",
    connection: "bigquery:bigquery",
    resource: "usage_30d",
    profile,
    site,
    files: Map([("/source/metadata.json", metadata)]),
    queries: @fixture.text_cases("dock.usage_30d", "TREND"),
    whole: false,
    input_format: "sql",
    score_type: "string",
    requests: 2,
    store: None,
    respond: (request, index) => {
      if index == 0 {
        guard request.verb is Post && request.path.has_suffix("/jobs") else {
          abort("unexpected job")
        }
        let text = @utf8.decode(request.body) catch {
          _ => abort("invalid job")
        }
        guard (@json.parse(text) catch { _ => abort("invalid job") })
          is Object(fields) &&
          fields.get("jobReference") is Some(Object(reference)) &&
          reference.get("jobId") is Some(String(id)) &&
          fields.get("configuration") is Some(configuration) else {
          abort("missing job")
        }
        job.val = id
        filter.val = text
        let reply =
          $|{"kind":"bigquery#job","jobReference":\{Json::object(reference).stringify()},"configuration":\{configuration.stringify()},"status":{"state":"DONE"}}
        @utf8.encode(reply)
      } else {
        guard request.verb is Get &&
          request.path.contains("/queries/" + job.val) else {
          abort("unexpected results")
        }
        let rows = @fixture.trends(filter.val)
          .map(value => "{\"f\":[{\"v\":" + value + "}]}")
          .join(",")
        let reply =
          $|{"kind":"bigquery#getQueryResultsResponse","jobReference":{"projectId":"acme-project","jobId":"\{job.val}","location":"EU"},"jobComplete":true,"schema":{"fields":[{"name":"TREND","type":"STRING","mode":"NULLABLE"}]},"totalRows":"\{@fixture.trends(filter.val).length()}","rows":[\{rows}]}
        @utf8.encode(reply)
      }
    },
  }
}
