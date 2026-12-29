///|
pub fn acquisition() -> @fixture.Case {
  let profile =
    #|{"version":"actql-installed-sheets-source/0.1","siteProfilePath":"/source/site.json","accountConfigurationWire":"{}","connectorId":"sheets","publicationPath":"/source/publication.json"}
  let site =
    #|{"version":"actql-installed-sheets-site/0.1","apiOrigin":"https://service.example","namespaceId":"fixture","environment":"test","siteKey":"read","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","tokenEnvironment":"FIXTURE_TOKEN","journalRoot":"/original/journal","spreadsheetId":"book","appendSheetId":7,"columns":[{"name":"label","nullable":false,"type":"string"},{"name":"trend","nullable":true,"type":"string"}],"gridRange":{"endColumn":2,"endRow":4,"sheetId":0,"startColumn":0,"startRow":0}}

  let views =
    #|{"views":[{"resource":"rows","resource_kind":"sheet_rows","fields":[{"name":"label","nullable":false,"type":"string"},{"name":"trend","nullable":true,"type":"string"}]}]}
  let declaration = @rows.restore_row_declaration(
    "sheets",
    "sheets",
    "sheets/0.1",
    views,
    None,
  ).unwrap()
  let body =
    $|{"binding":{"api_origin":"https://service.example","append_sheet_id":7,"columns":[{"name":"label","nullable":false,"type":"string"},{"name":"trend","nullable":true,"type":"string"}],"read_grid":{"endColumn":2,"endRow":4,"sheetId":0,"startColumn":0,"startRow":0},"spreadsheet_id":"book"},"catalogCid":"\{declaration.catalog_cid}","connectorId":"sheets","version":"actql-sheets-publication/0.1"}
  let cid = "sha256:" + @sha.hex(@utf8.encode(body))
  let wire = body[:body.length() - 1].to_owned() +
    ",\"publication_cid\":\"" +
    cid +
    "\"}"
  let reply =
    #|{"spreadsheetId":"book","sheets":[{"properties":{"sheetId":0},"data":[{"startRow":0,"startColumn":0,"rowData":[{"values":[{"effectiveValue":{"stringValue":"fixed"}},{"effectiveValue":{"stringValue":"b"}}]},{"values":[{"effectiveValue":{"stringValue":"fixed"}},{"effectiveValue":{"stringValue":"a"}}]},{"values":[{"effectiveValue":{"stringValue":"fixed"}},{"effectiveValue":{"stringValue":"b"}}]},{"values":[{"effectiveValue":{"stringValue":"fixed"}},{}]}]}]}]}
  {
    name: "sheets",
    connection: "sheets:service.example/book",
    resource: "rows",
    profile,
    site,
    files: Map([("/source/publication.json", wire)]),
    queries: @fixture.text_cases("dock.rows", "trend"),
    whole: false,
    input_format: "sql",
    score_type: "string",
    requests: 1,
    store: None,
    respond: (request, _) => {
      guard request.verb is Post &&
        request.path.contains("book:getByDataFilter") else {
        abort("unexpected grid request")
      }
      @utf8.encode(reply)
    },
  }
}
