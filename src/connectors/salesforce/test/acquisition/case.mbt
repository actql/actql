///|
pub fn acquisition() -> @fixture.Case {
  let profile =
    #|{"version":"actql-installed-salesforce-source/0.1","siteProfilePath":"/source/site.json","accountConfigurationWire":"{}","connectorId":"salesforce","publicationPath":"/source/publication.json","resources":["Test_Record__c"],"metadataResources":{}}
  let site =
    #|{"version":"actql-installed-salesforce-site/0.1","apiOrigin":"https://127.0.0.1:62618","namespaceId":"namespace-a","environment":"test","siteKey":"salesforce-site","siteGeneration":1,"credentialAuthorityId":"issuer-a","credentialKeyId":"key-a","credentialPrivateKeyPath":"/fixture/key.pem","tokenEnvironment":"FIXTURE_TOKEN","journalRoot":"/fixture/credential-journal","apiVersion":"v61.0","orgId":"00D000000000001EAA","connectionRevision":"connection-revision-a"}

  let describe =
    #|{"name":"Test_Record__c","queryable":true,"createable":true,"updateable":true,"fields":[{"name":"Id","type":"id","nillable":false,"sortable":false},{"name":"Name","type":"string","nillable":false,"defaultedOnCreate":false,"createable":true,"updateable":true},{"name":"External_Key__c","type":"string","externalId":true,"unique":true,"caseSensitive":true,"nillable":false,"defaultedOnCreate":false,"createable":true,"updateable":true}]}
  let cursor = fn(wire : String) {
    @decode.admit(
      @source.parse_json(wire, {
        max_input_bytes: 65536,
        max_nodes: 8192,
        max_depth: 64,
      }).unwrap(),
      {
        max_nodes: 8192,
        max_depth: 64,
        max_string_bytes: 65536,
        max_total_string_bytes: 65536,
      },
    ).unwrap()
  }
  let selected = cursor(site)
  let plan = @host.publish_installed_salesforce_profile({
    connector_id: "salesforce",
    principal: "operator",
    profile: cursor(profile),
    effect: false,
    site: @local.admit_installed_http_source_site_with_fields(
      selected,
      "actql-installed-salesforce-site/0.1",
      ["apiVersion", "orgId", "connectionRevision"],
    ).unwrap(),
    site_fields: @decode.open_object(selected).unwrap(),
  }).unwrap()
  let use_cid = "sha256:51da7692d6cc3eff1ab403ecaf9f1458d6b695a6b0641e1aa4765a00fe53b9d5"
  let occurrence : @local.InstalledHttpProfilePublicationOccurrence = {
    run_invocation_cid: "sha256:dd19dd4e995ecded2c963a68a08efcc1b2eea1e5eb0872d2013abc2887fab998",
    dispatch_request_cid: "sha256:38bf12d1f1b40a886e2645b1b4122ec9025800e6536d7a1a3496f4ad43c2ecb6",
    occurrence: "declare-1797493497097-0",
  }
  let receipts : FixedArray[@http.Receipt] = [
    {
      response: {
        accepted: true,
        status: 200,
        headers: [],
        body: @utf8.encode(describe),
      },
      use_cid,
    },
  ]
  let generation = (plan.observe)(occurrence, receipts).unwrap()

  let wire = @utf8.decode((generation.seal)(None).unwrap().original) catch {
    _ => abort("invalid publication")
  }
  let sql = "SELECT Name AS score FROM dock.Test_Record__c"
  let a = "{\"score\":\"a\"}"
  let b = "{\"score\":\"b\"}"
  {
    name: "salesforce",
    connection: "salesforce:00D000000000001EAA",
    resource: "Test_Record__c",
    profile,
    site,
    files: Map([("/source/publication.json", wire)]),
    queries: [
      (sql + " WHERE TRUE", [b, a, b], false),
      (sql + " WHERE TRUE ORDER BY Name", [a, b, b], true),
      (sql + " WHERE Name = 'missing'", [], false),
      (sql + " WHERE Name IS NULL", [], false),
    ],
    whole: false,
    input_format: "sql",
    score_type: "string",
    requests: 2,
    store: None,
    respond: (request, index) => {
      guard request.verb is Get else { abort("unexpected verb") }
      if index == 0 {
        guard request.path == plan.reads[0].request.path else {
          abort("unexpected Describe")
        }
        @utf8.encode(describe)
      } else {
        guard request.path.contains("/query?") else {
          abort("unexpected query")
        }
        let rows = if request.path.contains("missing") ||
          request.path.contains("NULL") {
          []
        } else {
          ["b", "a", "b"]
        }
        let records = rows
          .mapi((i, name) => {
            let item =
              $|{"attributes":{"type":"Test_Record__c"},"Id":"a0000000000000\{i}AAA","Name":"\{name}","External_Key__c":"\{i}"}
            item
          })
          .join(",")
        let page =
          $|{"totalSize":\{rows.length()},"done":true,"records":[\{records}]}
        @utf8.encode(page)
      }
    },
  }
}
