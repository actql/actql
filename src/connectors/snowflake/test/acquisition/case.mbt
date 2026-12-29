///|
pub fn acquisition() -> @fixture.Case {
  let profile =
    #|{"version":"actql-installed-snowflake-source/0.1","siteProfilePath":"/source/site.json","accountConfigurationWire":"{}","connectorId":"snowflake","resource":"usage_30d","database":"PRODUCT","schema":"USAGE","table":"USAGE_30D","metadataPath":"/source/metadata.json","limits":{"maxSecretBytes":1024,"maxResponseBytes":4096,"maxTotalResponseBytes":32768,"maxNodes":1000,"maxDepth":16,"maxNameBytes":256,"maxRows":4,"perPage":4,"maxValueNodes":1000,"maxValueTextBytes":4096,"maxCursorBytes":256,"maxIdentityBytes":1024,"maxTargetBytes":8192,"maxRouteComponentBytes":1024,"maxRowsWireBytes":65536,"maxRowsWireNodes":4096,"maxRowsWireDepth":16,"maxRequestBytes":8192,"maxPages":4,"maxRequests":8,"pollDelayMs":0,"maxDeclarationBytes":200000,"maxDeclarationNodes":20000,"maxCaBytes":8192,"maxColumns":16,"maxDescriptionBytes":4096,"maxPartitions":4,"maxContractPairs":10,"timeoutSeconds":60}}
  let site =
    #|{"version":"actql-installed-snowflake-site/0.1","apiOrigin":"https://service.example","namespaceId":"fixture","environment":"test","siteKey":"read","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","tokenEnvironment":"FIXTURE_TOKEN","journalRoot":"/original/journal","warehouse":"ANALYTICS","role":"READER","authenticationType":"OAUTH"}
  let metadata =
    #|{"version":"actql-snowflake-read-metadata/0.1","connectorId":"snowflake","apiOrigin":"https://service.example","resource":"usage_30d","database":"PRODUCT","schema":"USAGE","table":"USAGE_30D","bodies":["eyJzdGF0ZW1lbnRIYW5kbGUiOiJtZXRhZGF0YS1vcmlnaW5hbCIsInNxbFN0YXRlIjoiMDAwMDAiLCJyZXN1bHRTZXRNZXRhRGF0YSI6eyJmb3JtYXQiOiJqc29udjIiLCJudW1Sb3dzIjoxLCJyb3dUeXBlIjpbeyJuYW1lIjoiVEFCTEVfQ0FUQUxPRyIsIm51bGxhYmxlIjpmYWxzZSwidHlwZSI6IlRFWFQifSx7Im5hbWUiOiJUQUJMRV9TQ0hFTUEiLCJudWxsYWJsZSI6ZmFsc2UsInR5cGUiOiJURVhUIn0seyJuYW1lIjoiVEFCTEVfTkFNRSIsIm51bGxhYmxlIjpmYWxzZSwidHlwZSI6IlRFWFQifSx7Im5hbWUiOiJDT0xVTU5fTkFNRSIsIm51bGxhYmxlIjpmYWxzZSwidHlwZSI6IlRFWFQifSx7Im5hbWUiOiJPUkRJTkFMX1BPU0lUSU9OIiwibnVsbGFibGUiOmZhbHNlLCJ0eXBlIjoiRklYRUQiLCJwcmVjaXNpb24iOjM4LCJzY2FsZSI6MH0seyJuYW1lIjoiSVNfTlVMTEFCTEUiLCJudWxsYWJsZSI6ZmFsc2UsInR5cGUiOiJURVhUIn0seyJuYW1lIjoiREFUQV9UWVBFIiwibnVsbGFibGUiOmZhbHNlLCJ0eXBlIjoiVEVYVCJ9LHsibmFtZSI6Ik5VTUVSSUNfUFJFQ0lTSU9OIiwibnVsbGFibGUiOnRydWUsInR5cGUiOiJGSVhFRCIsInByZWNpc2lvbiI6MzgsInNjYWxlIjowfSx7Im5hbWUiOiJOVU1FUklDX1NDQUxFIiwibnVsbGFibGUiOnRydWUsInR5cGUiOiJGSVhFRCIsInByZWNpc2lvbiI6MzgsInNjYWxlIjowfSx7Im5hbWUiOiJDSEFSQUNURVJfTUFYSU1VTV9MRU5HVEgiLCJudWxsYWJsZSI6dHJ1ZSwidHlwZSI6IkZJWEVEIiwicHJlY2lzaW9uIjozOCwic2NhbGUiOjB9XSwicGFydGl0aW9uSW5mbyI6W3sicm93Q291bnQiOjF9XX0sImRhdGEiOltbIlBST0RVQ1QiLCJVU0FHRSIsIlVTQUdFXzMwRCIsIlRSRU5EIiwiMSIsIllFUyIsIlRFWFQiLG51bGwsbnVsbCwiMjU2Il1dfQ=="]}

  {
    name: "snowflake",
    connection: "snowflake:snowflake",
    resource: "usage_30d",
    profile,
    site,
    files: Map([("/source/metadata.json", metadata)]),
    queries: @fixture.text_cases("dock.usage_30d", "TREND"),
    whole: false,
    input_format: "sql",
    score_type: "string",
    requests: 1,
    store: None,
    respond: (request, _) => {
      guard request.verb is Post &&
        request.path.has_prefix("/api/v2/statements?requestId=") else {
        abort("unexpected statement")
      }
      let text = @utf8.decode(request.body) catch {
        _ => abort("invalid statement")
      }
      let values = @fixture.trends(text)
      let rows = values.map(value => "[" + value + "]").join(",")
      let reply =
        $|{"statementHandle":"original-accepted-statement","sqlState":"00000","resultSetMetaData":{"format":"jsonv2","numRows":\{values.length()},"rowType":[{"name":"TREND","type":"TEXT","nullable":true}],"partitionInfo":[{"rowCount":\{values.length()}}]},"data":[\{rows}]}
      @utf8.encode(reply)
    },
  }
}
