///|
pub fn acquisition() -> @fixture.Case {
  let profile =
    #|{"version":"actql-installed-gcs-source/0.1","siteProfilePath":"/source/site.json","accountConfigurationWire":"{}","connectorId":"storage","project":"fixture-project","bucket":"actql-fixture","prefix":"in/","mediaType":"application/pdf"}
  let site =
    #|{"version":"actql-installed-gcs-site/0.1","namespaceId":"fixture","environment":"test","siteKey":"read","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","tokenEnvironment":"FIXTURE_TOKEN","journalRoot":"/original/journal"}

  let cursor = @decode.admit(
    @source.parse_json(profile, {
      max_input_bytes: 4096,
      max_nodes: 256,
      max_depth: 16,
    }).unwrap(),
    {
      max_nodes: 256,
      max_depth: 16,
      max_string_bytes: 4096,
      max_total_string_bytes: 4096,
    },
  ).unwrap()
  let selected = @local.installed_http_source_profile(
    cursor,
    origin_units=@catalog.gcs_source_origin.length(),
  )
  let (original, _) = @catalog.prepare_gcs_source_catalog(selected, (_, _) => {
    true
  }).unwrap()
  let (catalog, mapping) = original
    .upload_publication_data((_, _) => true)
    .unwrap()
  let scan = (predicate : String, ordered : Bool) => {
    let order = if ordered {
      // The listing has no declared tie order. Group on the object name
      // and score to supply a key while keeping both equal scores.
      (
        #|,{"from":"projected","select":["score","name"],"as":"pairs"},{"from":"pairs","group":{"by":["score","name"],"aggregates":{"n":{"fn":"count"}}},"as":"unique_pairs"},{"from":"unique_pairs","sort":[{"field":"score","dir":"asc","nulls":"last"},{"field":"name","dir":"asc","nulls":"last"}],"as":"ranked"},{"from":"ranked","select":["score"],"as":"ordered"}
      )
    } else {
      ""
    }
    let selected = if ordered { "ordered" } else { "values_only" }
    let wire =
      $|{"version":"actql/0.1","id":"conformance","stages":[{"id":"scan","inputs":{"objects":{"connector":"storage","resource":"objects","view":"records","request":{"prefix":null}}},"steps":[{"from":"objects","filter":"\{predicate}","as":"listed"},{"from":"listed","derive":{"score":{"field":"storage_class"}},"as":"projected"},{"from":"projected","select":["score"],"as":"values_only"}\{order}],"results":{"r":{"from":"\{selected}","fields":["score"]}}}],"results":{"r":{"from":{"stage":"scan","result":"r"}}}}
    wire
  }
  let a = "{\"score\":\"a\"}"
  let b = "{\"score\":\"b\"}"
  let items = ["b", "a", "b", ""]
    .mapi((index, value) => {
      let storage = if value == "" {
        ""
      } else {
        ",\"storageClass\":\"" + value + "\""
      }
      let item =
        $|{"bucket":"actql-fixture","name":"in/\{index}","generation":"1","metageneration":"1","size":"7"\{storage}}
      item
    })
    .join(",")
  let page =
    $|{"kind":"storage#objects","items":[\{items}]}
  {
    name: "gcs",
    connection: "gcs:fixture-project/actql-fixture",
    resource: "objects",
    profile,
    site,
    files: Map([]),
    queries: [
      (scan("true", false), [b, a, b, "{\"score\":null}"], false),
      (scan("storage_class IS NOT NULL", true), [a, b, b], true),
      (scan("storage_class = 'missing'", false), [], false),
      (scan("storage_class IS NULL", false), ["{\"score\":null}"], false),
    ],
    whole: true,
    input_format: "json",
    score_type: "string",
    requests: 1,
    store: Some(
      (
        @rows.row_declaration_original_json(original.declaration),
        catalog,
        mapping,
      ),
    ),
    respond: (request, _) => {
      guard request.verb is Get &&
        request.path.has_prefix("/storage/v1/b/actql-fixture/o?") else {
        abort("unexpected listing")
      }
      @utf8.encode(page)
    },
  }
}
