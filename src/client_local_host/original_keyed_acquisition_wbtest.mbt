///|
// The existing environment contract orders evidence sections by whole-member
// canonical CID, as does rowSourceCheckEnvironment. This constructs inputs;
// it supplies no expectation for a Source observation or Model result.
fn original_keyed_environment_members(bodies : Array[String]) -> Json raise {
  let ordered = bodies.map(body => {
    let wire = @identity.stringify_value(
      @identity.from_json(@json.parse(body), 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    (@sha.hex(@utf8.encode(wire)), wire)
  })
  ordered.sort_by((left, right) => left.0.compare(right.0))
  @json.parse("[" + ordered.map(value => value.1).join(",") + "]")
}

///|
// Inputs mirror the existing finite file-listing/content declaration fixtures.
// Declaration generation builds test inputs, never expected output/custody.
fn original_keyed_declaration_environment(
  relation_versions~ : Bool = false,
  file_request_fields~ : Bool = false,
  listing_maximum~ : Int64 = 3L,
  listing_bytes~ : Int64 = 32768L,
  listing_duration_ms~ : Int64? = Some(10000L),
) -> (@row_source_host.RowDeclaration, String) raise {
  let listing = "{\"media_type\":{\"nullable\":true,\"type\":\"string\"},\"modified_at\":{\"nullable\":true,\"type\":\"timestamp\"},\"name\":{\"nullable\":false,\"type\":\"string\"},\"path\":{\"nullable\":true,\"type\":\"string\"},\"resource\":{\"nullable\":false,\"resource_kind\":\"file\",\"type\":\"resource_ref\"},\"size_bytes\":{\"nullable\":true,\"type\":\"number\"},\"version\":{\"nullable\":false,\"type\":\"string\"}}"
  let content = "{\"content\":{\"media_type\":\"application/pdf\",\"nullable\":false,\"type\":\"content_ref\"},\"resource\":{\"nullable\":false,\"resource_kind\":\"file\",\"type\":\"resource_ref\"},\"version\":{\"nullable\":false,\"type\":\"string\"}}"
  let listed : @row_source_host.RowRelationViewSpec = {
    resource: "files",
    resource_kind: "file",
    schema_wire: listing,
    schema_cid: "sha256:" + @sha.hex(@utf8.encode(listing)),
    request_schema_wire: if relation_versions && !file_request_fields {
      None
    } else {
      Some(
        "{\"additional_properties\":false,\"fields\":{\"glob\":{\"nullable\":true,\"type\":\"string\"},\"paths\":{\"items\":{\"nullable\":false,\"type\":\"string\"},\"max_items\":8,\"nullable\":true,\"type\":\"array\"}},\"nullable\":false,\"type\":\"object\"}",
      )
    },
    facts_wire: None,
    acquisition_wire: None,
  }
  let fetched : @row_source_host.RowRelationViewSpec = {
    resource: "contents",
    resource_kind: "file",
    schema_wire: content,
    schema_cid: "sha256:" + @sha.hex(@utf8.encode(content)),
    request_schema_wire: Some(
      "{\"additional_properties\":false,\"fields\":{\"resource\":{\"nullable\":false,\"resource_kind\":\"file\",\"type\":\"resource_ref\"},\"version\":{\"nullable\":false,\"type\":\"string\"}},\"nullable\":false,\"type\":\"object\"}",
    ),
    facts_wire: None,
    acquisition_wire: Some(
      "{\"authority\":\"read_content\",\"correlation\":{\"cardinality\":\"one\",\"identity\":[\"resource\",\"version\"],\"request_fields\":[\"resource\",\"version\"],\"response_fields\":[\"resource\",\"version\"]},\"kind\":\"fetch\"}",
    ),
  }
  let limits : @row_source_host.RowDeclarationLimits = {
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
    max_views: 2,
    max_fields: 20,
  }
  let initial = @row_source_host.generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [listed, fetched],
    limits,
  ).unwrap()
  let listing_schema = initial.views.filter(view => view.resource == "files")[0].carrier_schema_cid
  let content_schema = initial.views.filter(view => view.resource == "contents")[0].carrier_schema_cid
  let listed = {
    ..listed,
    // An ordinary Relation can contain a Resource's version history. It is
    // not a contradictory FILES listing and must not acquire listing facts.
    facts_wire: if relation_versions {
      None
    } else {
      Some(
        "{\"file_listing\":{\"admitted_scope_contract_cid\":\"sha256:" +
        "a".repeat(64) +
        "\",\"allow_unfiltered_listing\":true,\"kind\":\"file_listing\",\"listing_schema_contract_cid\":\"" +
        listing_schema +
        "\",\"max_examined_items\":" +
        Int64::max(9L, listing_maximum).to_string() +
        ",\"max_listing_bytes\":" +
        listing_bytes.to_string() +
        listing_duration_ms.map_or("", value => {
          ",\"max_listing_duration_ms\":" + value.to_string()
        }) +
        ",\"max_listing_items\":" +
        listing_maximum.to_string() +
        ",\"max_listing_pages\":4,\"max_request_attempts\":4,\"maximum_path_length\":64,\"selectable\":[\"paths\",\"glob\"],\"version\":\"actql-file-list/0.1\",\"version_capability\":{\"contract_cid\":\"sha256:" +
        "b".repeat(64) +
        "\",\"required_nonnull\":true}}}",
      )
    },
  }
  let fetched = {
    ..fetched,
    facts_wire: Some(
      "{\"file_content\":{\"admitted_scope_contract_cid\":\"sha256:" +
      "a".repeat(64) +
      "\",\"content_schema_contract_cid\":\"" +
      content_schema +
      "\",\"kind\":\"file_content\",\"representation\":\"exact_stored_bytes\",\"version\":\"actql-file-content/0.1\",\"version_capability\":{\"contract_cid\":\"sha256:" +
      "b".repeat(64) +
      "\",\"required_nonnull\":true}},\"lookup_capacity\":{\"completeness\":\"complete_per_requested_key\",\"max_pages_per_request\":2,\"max_response_bytes_per_page\":4096,\"max_rows_per_key\":1,\"version\":\"actql-lookup-capacity/0.1\"}}",
    ),
  }
  let declaration = @row_source_host.generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [listed, fetched],
    limits,
  ).unwrap()
  let parsed = @json.parse(source_query_original_environment)
  guard parsed is Object(base) else { abort("fixture environment object") }
  base.remove("evidence_bundle_cid")
  let (schemas, capabilities) = @row_source_host.row_declaration_evidence_members(
    declaration,
  )
  base["connector_catalogs"] = @json.parse("[" + declaration.catalog + "]")
  base["contract_registry"] = original_keyed_environment_members(
    declaration.contracts,
  )
  base["source_views"] = original_keyed_environment_members(
    declaration.view_bodies,
  )
  base["schema_snapshots"] = original_keyed_environment_members(schemas)
  base["connector_capabilities"] = original_keyed_environment_members(
    capabilities,
  )
  base["connector_manifest"] = @json.parse(
    "{\"connectors\":[" +
    declaration.manifest_entry +
    "],\"version\":\"actql-connectors/0.1\"}",
  )
  base["mapping_contracts"] = @json.parse("[]")
  guard base["host_policy_profile"] is Object(policy) else {
    abort("fixture Host policy")
  }
  policy["lookup_execution"] = @json.parse(
    "{\"max_network_attempts_per_request\":3,\"max_request_bytes_per_attempt\":4096,\"max_total_decoded_response_bytes\":32768,\"max_total_duration_ms\":30000,\"max_total_request_bytes\":32768,\"max_total_response_bytes\":32768,\"version\":\"actql-lookup-execution-policy/0.1\"}",
  )
  let wire = @identity.stringify_value(
    @identity.from_json(parsed, 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  let cid = "sha256:" + @sha.hex(@utf8.encode(wire))
  base["evidence_bundle_cid"] = @json.parse("\"" + cid + "\"")
  (
    declaration,
    @identity.stringify_value(
      @identity.from_json(parsed, 100000, 100, 1000000),
      1000000,
      100000,
      100,
    ),
  )
}

///|
fn original_keyed_run_document(
  selector_free : Bool,
  relation_versions : Bool,
  unknown_left_rows : Bool,
  serialization_max_bytes : Int32,
) -> String raise {
  let document =
    #|{"version":"actql/0.1","id":"original-keyed-content","stages":[{"id":"capture","inputs":{"contents":{"connector":"content-fixture","resource":"contents"},"files":{"connector":"content-fixture","resource":"files","request":{"paths":["invoice.pdf"],"glob":null}}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"selected"},{"join":{"left":"selected","with":"contents","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"name":"left.name","content":"right.content"}},"as":"captured"},{"from":"captured","assert_rows":{"unique_by":["name"]}},{"serialize":{"format":"jsonl","fields":["name","content"],"order_by":[{"name":"asc"}],"name":"captured.jsonl","bounds":{"max_rows":3,"max_bytes":4096}},"as":"attachment"},{"assert_rows":{"unique_by":["name"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"text":{"field":"name"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["name","outcome","value"]}}}],"results":{"rows":{"from":{"stage":"capture","result":"rows"}}}}
  let document = if selector_free || relation_versions {
    // An empty terminal listing is valid for the explicitly admitted unfiltered
    // selection, not for a missing mandatory exact path.
    let parsed = @json.parse(document)
    guard parsed is Object(root) &&
      root.get("stages") is Some(Array(stages)) &&
      stages[0] is Object(stage) &&
      stage.get("inputs") is Some(Object(inputs)) &&
      inputs.get("files") is Some(Object(files)) &&
      files.get("request") is Some(Object(request)) else {
      abort("fixture Direct request")
    }
    if relation_versions {
      // The left connector Resource is an ordinary row relation, not FILES.
      // Do not fabricate a listing observation to admit multiple versions.
      files.remove("request")
      guard stage.get("steps") is Some(Array(steps)) &&
        steps.length() >= 3 &&
        steps[2] is Object(join_step) &&
        join_step.get("join") is Some(Object(join)) else {
        abort("fixture version-history steps")
      }
      // The optional take provides an actual static bound. Its companion
      // keeps the same ordinary Source and checked target without that bound;
      // a preserving filter neither counts rows nor invents FILES evidence.
      // Preserve the existing scan/filter/select acquisition. The later
      // bounded Local prefix, not an invented Source query, owns these guards.
      join["left"] = @json.parse("\"bounded\"")
      let augmented = [
        steps[0],
        steps[1],
        @json.parse(
          "{\"from\":\"selected\",\"assert_rows\":{\"unique_by\":[\"name\"]},\"as\":\"unique_names\"}",
        ),
        @json.parse(
          "{\"from\":\"unique_names\",\"sort\":[{\"field\":\"name\",\"dir\":\"asc\",\"nulls\":\"last\"}],\"as\":\"ordered_names\"}",
        ),
        @json.parse(
          if unknown_left_rows {
            "{\"from\":\"ordered_names\",\"filter\":{\"literal\":true},\"as\":\"bounded\"}"
          } else {
            "{\"from\":\"ordered_names\",\"take\":3,\"as\":\"bounded\"}"
          },
        ),
      ]
      for index in 2..<steps.length() {
        augmented.push(steps[index])
      }
      stage["steps"] = Json::array(augmented)
    } else {
      request["paths"] = @json.parse("null")
    }
    @identity.stringify_value(
      @identity.from_json(parsed, 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
  } else {
    document
  }
  let document = if serialization_max_bytes == 4096 {
    document
  } else {
    document.replace(
      old="\"max_bytes\":4096",
      new="\"max_bytes\":" + serialization_max_bytes.to_string(),
    )
  }
  document
}

///|
fn original_keyed_run_fixture(
  selector_free~ : Bool = false,
  relation_versions~ : Bool = false,
  unknown_left_rows~ : Bool = false,
  serialization_max_bytes~ : Int32 = 4096,
  listing_maximum~ : Int64 = 3L,
  listing_bytes~ : Int64 = 32768L,
  listing_duration_ms~ : Int64? = Some(10000L),
) -> (
  @row_source_host.RowDeclaration,
  @publication_host.PreparedClientProgram,
  @publication_host.ClientCompiledRun,
  @publication.PublicationContract,
  @publication_host.ClientInferPlanGraph,
  @publication_host.ClientKeyedAcquisition,
  @planning.QueryRequirement,
) raise {
  let source_contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let (declaration, environment) = original_keyed_declaration_environment(
    relation_versions~,
    listing_maximum~,
    listing_bytes~,
    listing_duration_ms~,
  )
  let document = original_keyed_run_document(
    selector_free, relation_versions, unknown_left_rows, serialization_max_bytes,
  )
  let (prepared, compiled, definition, plan) = original_prefix_execution_fixture(
    source=true,
    environment_override=Some(environment),
    document_override=Some(document),
    serialization_bounds=(3, serialization_max_bytes),
  )
  let keyed = @publication_host.select_client_single_keyed_acquisition(prepared)
    .unwrap()
    .unwrap()
  if unknown_left_rows {
    let (rows, keys, _, _) = @publication_host.client_keyed_lookup_capacity(
      keyed, 4096, 100000,
    ).unwrap()
    assert_true(rows is None && keys is None)
  }
  let (_, direct, _) = @publication_host.client_keyed_direct_acquisition_coordinates(
    keyed,
  ).unwrap()
  let requirement = prepare_local_query_requirement(
    prepared,
    0,
    direct,
    source_contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  (declaration, prepared, compiled, definition, plan, keyed, requirement)
}
