///|
fn sheets_adoption_cursor(wire : String) -> @decode.Cursor {
  @decode.admit(
    @source.parse_json(wire, {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 32,
    }).unwrap(),
    {
      max_nodes: 8192,
      max_depth: 32,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    },
  ).unwrap()
}

///|
test "Sheets ordinary, update, and clear Sources retain their published Catalogs" {
  let columns =
    #|[{"name":"text","nullable":false,"type":"string"},{"name":"amount","nullable":true,"type":"number"}]
  let grid =
    #|{"endColumn":2,"endRow":4,"sheetId":0,"startColumn":0,"startRow":0}
  let original = @rows.restore_row_declaration(
    "sheet-book",
    "sheets",
    "sheets/0.1",
    "{\"views\":[{\"resource\":\"rows\",\"resource_kind\":\"sheet_rows\",\"fields\":" +
    columns +
    "}]}",
    None,
  ).unwrap()
  let profile_wire =
    #|{"connectorId":"sheet-book","publicationPath":"/adopted/publication.json","limits":{"maxResponseBytes":4096,"maxTotalResponseBytes":4096,"maxNodes":512,"maxDepth":16,"maxRows":4,"maxPages":1,"maxRequests":1,"perPage":4,"maxRequestBytes":4096,"maxValueNodes":1,"maxValueTextBytes":4096,"maxDeclarationBytes":8192,"maxDeclarationNodes":1024,"maxCursorBytes":1,"maxIdentityBytes":1,"maxTargetBytes":4096,"maxRowsWireBytes":4096,"maxRowsWireNodes":64,"maxRowsWireDepth":4,"maxSecretBytes":128}}
  let profile = @local.installed_http_source_profile(
    sheets_adoption_cursor(profile_wire),
  )
  let publication_wire = catalog_cid => {
    let body = "{\"binding\":{\"api_origin\":\"https://sheet.example:8443\",\"append_sheet_id\":7,\"columns\":" +
      columns +
      ",\"read_grid\":" +
      grid +
      ",\"spreadsheet_id\":\"book\"},\"catalogCid\":\"" +
      catalog_cid +
      "\",\"connectorId\":\"sheet-book\",\"version\":\"actql-sheets-publication/0.1\"}"
    let cid = "sha256:" + @sha.hex(@utf8.encode(body))
    body[:body.length() - 1].to_owned() +
    ",\"publication_cid\":\"" +
    cid +
    "\"}"
  }
  let wire = publication_wire(original.catalog_cid)
  let adoption : @local.InstalledHttpSourceAdoption = {
    profile,
    origin: "https://sheet.example:8443",
    site_fields: Map([
      ("spreadsheetId", sheets_adoption_cursor("\"book\"")),
      ("appendSheetId", sheets_adoption_cursor("7")),
      ("gridRange", sheets_adoption_cursor(grid)),
      ("columns", sheets_adoption_cursor(columns)),
    ]),
    files: Map([
      (
        "/adopted/publication.json",
        { wire, cursor: sheets_adoption_cursor(wire), },
      ),
    ]),
    project_store_command: None,
    fund: (_, _) => true,
  }
  let source_site_wire =
    #|{"version":"fixture","apiOrigin":"https://sheet.example:8443","credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/adopted/key","environment":"test","journalRoot":"/adopted/credentials","namespaceId":"fixture","siteGeneration":1,"siteKey" :"sheet-site"}
  let source_site = @local.admit_installed_http_source_site(
    sheets_adoption_cursor(source_site_wire),
    "fixture",
  ).unwrap()
  let site : @local.InstalledHttpSourceSiteRead = {
    principal: "owner",
    site: source_site,
    managed_root: Some("/adopted"),
  }
  let admitted = match admit_sheets_source(adoption, site) {
    Ok(admitted) => admitted
    Err(Limits) => abort("shared limits")
    Err(Profile) => abort("shared profile")
    Err(Site) => abort("shared site")
  }
  assert_eq(admitted.definition.declaration.catalog, original.catalog)
  assert_eq(admitted.definition.declaration.view_bodies, original.view_bodies)
  assert_eq(admitted.published_catalog_cid, original.catalog_cid)
  assert_true(admitted.reference is None)
  assert_true(
    admit_sheets_source(
      { ..adoption, origin: "https://foreign.example", },
      site,
    )
    is Err(Profile),
  )
  let defaults_wire =
    #|{"connectorId":"sheet-book","publicationPath":"/adopted/publication.json"}
  let defaults = {
    ..adoption,
    profile: @local.installed_http_source_profile(
      sheets_adoption_cursor(defaults_wire),
      origin_units=adoption.origin.length(),
    ),
  }
  let from_default = admit_sheets_source(defaults, site).unwrap()
  assert_eq(from_default.published_catalog_cid, original.catalog_cid)
  let bad_limits_wire =
    #|{"connectorId":"sheet-book","publicationPath":"/adopted/publication.json","limits":{}}
  let bad_limits = @local.installed_http_source_profile(
    sheets_adoption_cursor(bad_limits_wire),
    origin_units=adoption.origin.length(),
  )
  assert_true(
    admit_sheets_source({ ..defaults, profile: bad_limits, }, site) is Err(_),
  )
  let changed = adoption.site_fields.copy()
  changed["appendSheetId"] = sheets_adoption_cursor("8")
  assert_true(
    admit_sheets_source({ ..adoption, site_fields: changed, }, site)
    is Err(Profile),
  )
  let too_small = profile_wire.replace(old="\"maxRows\":4", new="\"maxRows\":3")
  assert_true(
    admit_sheets_source(
      {
        ..adoption,
        profile: @local.installed_http_source_profile(
          sheets_adoption_cursor(too_small),
        ),
      },
      site,
    )
    is Err(Profile),
  )
  let limits : @catalog.Limits = {
    max_bytes: 65536,
    max_nodes: 8192,
    max_depth: 32,
    max_cells: 6400,
  }
  let published = @catalog.read_sheets_source_publication(
    wire,
    adoption.origin,
    "sheet-book",
    adoption.site_fields,
    limits,
  ).unwrap()
  let effect_site : @installed_effect.InstalledHttpEffectPublishedSite = {
    namespace_id: "fixture",
    principal: "owner",
    environment: "test",
    site_key: "sheet-site",
    site_generation: 1,
    origin: adoption.origin,
    fields: adoption.site_fields,
  }
  let append_sources =
    #|[{"target":"text","field":"message","null_behavior":"reject"},{"target":"amount","field":"number","null_behavior":"reject"}]
  let sources_cursor = sheets_adoption_cursor(append_sources)
  let append_profile = sheets_adoption_cursor(
    "{\"sources\":" + append_sources + "}",
  )
  let publication_site = sheets_adoption_cursor(
    "{\"spreadsheetId\":\"book\",\"appendSheetId\":7,\"gridRange\":" +
    grid +
    ",\"columns\":" +
    columns +
    "}",
  )
  let publishing = publish_installed_sheets_profile({
    connector_id: "sheet-book",
    principal: "owner",
    profile: append_profile,
    effect: true,
    site: source_site,
    site_fields: @decode.open_object(publication_site).unwrap(),
  }).unwrap()
  assert_eq(publishing.connection, "sheets:sheet.example:8443/book")
  assert_eq(publishing.reads.length(), 1)
  assert_eq(publishing.reads[0].resource, "rows")
  assert_eq(publishing.reads[0].request.operation, "sheets:grid:read")
  let appearance = (publishing.observe)(
    {
      run_invocation_cid: "invocation",
      dispatch_request_cid: "dispatch",
      occurrence: "metadata",
    },
    [
      {
        use_cid: "use",
        response: {
          accepted: true,
          status: 200,
          headers: [],
          body: b"{\"spreadsheetId\":\"book\",\"sheets\":[{\"properties\":{\"sheetId\":0,\"sheetType\":\"GRID\",\"gridProperties\":{\"rowCount\":4,\"columnCount\":2}}},{\"properties\":{\"sheetId\":7,\"sheetType\":\"GRID\",\"gridProperties\":{\"rowCount\":4,\"columnCount\":2}}}]}",
        },
      },
    ],
  ).unwrap()
  let saved = (appearance.seal)(Some("environment")).unwrap()
  let original_bytes = @utf8.decode(saved.original)
  let input : @installed_effect.InstalledHttpEffectPublishedOriginalInput = {
    project_scope: None,
    connector_id: "sheet-book",
    site: effect_site,
    writes: sources_cursor,
    publication: sheets_adoption_cursor(original_bytes),
    publication_bytes: saved.original,
    publication_environment: (_, _) => Err(InvalidConfiguration),
    fund: (_, _) => true,
  }
  let append = installed_sheets_effect_declaration(input, _ => true).unwrap()
  guard append.visible is Some((declared_append, [mapping_body])) else {
    fail("the adopted publication must restore its original append Mapping")
  }
  assert_eq(declared_append.catalog_cid, original.catalog_cid)
  assert_eq(appearance.mappings, [mapping_body])
  let hidden = installed_sheets_effect_declaration(input, _ => false).unwrap()
  assert_true(hidden.visible is None)
  assert_eq(hidden.connector_id, input.connector_id)
  assert_eq(hidden.catalog_cid, admitted.published_catalog_cid)
  assert_eq(append.catalog_cid, hidden.catalog_cid)
  assert_true(
    installed_sheets_effect_declaration(
      { ..input, connector_id: "other-book", },
      _ => false,
    )
    is Err(InvalidConfiguration),
  )
  let restored_append = restore_installed_sheets_append(
    wire,
    "sheet-book",
    effect_site,
    sources_cursor,
    (_, _) => true,
  ).unwrap()
  let legacy_writes =
    #|{"writes":[{"resource":"append_rows","resource_kind":"sheet_collection","primary_identity":null,"collection_identity":{"spreadsheet_id":"book","sheet_id":7},"fields":[{"name":"text","nullable":false,"type":"string"},{"name":"amount","nullable":true,"type":"number"}],"create":{"fields":["text","amount"],"required":["text","amount"],"permission":"sheets:cells:append"}}]}
  let legacy_mapping = @rows.prepare_row_mapping(
    original,
    legacy_writes,
    "append_rows",
    [
      { target: "text", field: "message", null_behavior: "reject", },
      { target: "amount", field: "number", null_behavior: "reject", },
    ],
  ).unwrap()
  assert_eq(restored_append.declaration.catalog_cid, original.catalog_cid)
  assert_eq(restored_append.mapping.body, legacy_mapping.body)
  assert_eq(restored_append.mapping.mapping_cid, legacy_mapping.mapping_cid)
  assert_true(
    restore_installed_sheets_append(
      wire,
      "sheet-book",
      { ..effect_site, fields: changed, },
      sources_cursor,
      (_, _) => true,
    )
    is Err(InvalidConfiguration),
  )
  assert_true(
    restore_installed_sheets_append(
      wire,
      "sheet-book",
      effect_site,
      sources_cursor,
      (_, _) => false,
    )
    is Err(ConfigurationCapacity),
  )
  let selected : @installed_effect.InstalledEffectMappingSelection = {
    resource: restored_append.mapping.resource,
    mapping_ref: restored_append.mapping.mapping_ref,
    mapping_cid: restored_append.mapping.mapping_cid,
  }
  let append = installed_sheets_append_codec(
    restored_append.publication,
    adoption.origin,
    "sheet-book",
    selected,
    31005,
  ).unwrap()
  let row : @installed_effect.InstalledEffectApprovedRow = {
    value_wire: "{\"text\":\"=literal\",\"amount\":12}",
    selector_wire: "1",
    dispatch_key_cid: "sha256:" + "b".repeat(64),
    target_recovery_wire: None,
    saved_request_wire: None,
  }
  let candidate = append
    .prepare_candidate(row.value_wire, row.selector_wire, (_, _) => true)
    .unwrap()
  let delivery = append
    .prepare_delivery(append.binding, row, (_, _) => true)
    .unwrap()
  assert_eq(append.describe[0].request.max_response_bytes, 2000000)
  let metadata = (status, body) => {
    (append.describe[0].project)({
      use_cid: "use",
      response: { accepted: true, status, headers: [], body, },
    })
  }
  let sheets = (id : Int32, width : Int32) => {
    let wire =
      $|{"spreadsheetId":"book","sheets":[{"properties":{"sheetId":0,"gridProperties":{"rowCount":4,"columnCount":2}}},{"properties":{"sheetId":\{id},"gridProperties":{"rowCount":4,"columnCount":\{width}}}}]}
    @utf8.encode(wire)
  }
  assert_true(metadata(200, sheets(7, 2)) is Some(Verified))
  assert_true(metadata(200, sheets(8, 2)) is Some(WriteDenied))
  assert_true(metadata(200, sheets(7, 1)) is Some(WriteDenied))
  for (first, second) in [(1, 2), (2, 1)] {
    let conflict =
      $|{"spreadsheetId":"book","sheets":[{"properties":{"sheetId":0,"gridProperties":{"rowCount":4,"columnCount":2}}},{"properties":{"sheetId":7,"gridProperties":{"rowCount":4,"columnCount":\{first}}}},{"properties":{"sheetId":7,"gridProperties":{"rowCount":4,"columnCount":\{second}}}}]}
    assert_true(metadata(200, @utf8.encode(conflict)) is None)
  }
  assert_true(metadata(200, b"{") is None)
  assert_true(metadata(503, sheets(8, 2)) is None)
  assert_true(append.commit_policy is SignedReview)
  assert_eq(append.recipe.writes[0].max_response_bytes, 31005)
  assert_eq(delivery.request.max_response_bytes, 31005)
  assert_eq(delivery.original.logical_cid, candidate.logical_cid)
  assert_eq(delivery.original.request_cid, candidate.logical_cid)
  assert_eq(delivery.request.operation, "sheets:cells:append")
  assert_eq(delivery.request.path, "/v4/spreadsheets/book:batchUpdate")
  assert_eq(
    delivery.request.body,
    b"{\"requests\":[{\"appendCells\":{\"sheetId\":7,\"rows\":[{\"values\":[{\"userEnteredValue\":{\"stringValue\":\"=literal\"}},{\"userEnteredValue\":{\"numberValue\":12}}]}],\"fields\":\"userEnteredValue\"}}]}",
  )
  let ack : @http.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: b"{\"spreadsheetId\":\"book\",\"replies\":[{}]}",
  }
  assert_eq(
    (delivery.project)(row.dispatch_key_cid, ack),
    Some({
      "state": "applied",
      "result": {
        "spreadsheet_id": "book",
        "sheet_id": 7,
        "acknowledged_rows": 1,
      },
    }),
  )
  assert_true(
    (delivery.project)(row.dispatch_key_cid, { ..ack, status: 503, }) is None,
  )
  let range_views = @rows.project_relation_declaration_input(
    published.views(true),
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let range_base = @rows.restore_relation_row_declaration(
    "sheet-book",
    "sheets",
    "sheets/0.1",
    range_views,
    None,
  ).unwrap()
  let legacy_base : Json = {
    "catalog": Json(range_base.catalog),
    "contracts": Json::array(range_base.contracts.map(Json::string)),
  }
  for clear in [false, true] {
    let command_wire = if clear {
      @catalog.clear_command_json("sheet-book", columns, grid, limits).unwrap()
    } else {
      @catalog.range_command_json("sheet-book", columns, grid, limits).unwrap()
    }
    let legacy = @catalog.range_catalog_json(
      legacy_base.stringify(),
      command_wire,
      limits,
    ).unwrap()
    let legacy_cursor = sheets_adoption_cursor(legacy)
    let final_cid = @decode.lookup_original_field(legacy_cursor, "catalog_cid").unwrap()
      |> @decode.text
      |> Result::unwrap
    let option = if clear { Json("clear") } else { Json(true) }
    let command_profile = profile_wire[:profile_wire.length() - 1].to_owned() +
      ",\"rangeCommand\":" +
      option.stringify() +
      "}"
    let command_publication = publication_wire(final_cid)
    let range_profile = "{\"rangeCommand\":" + option.stringify() + "}"
    let range_publication = publish_installed_sheets_profile({
      connector_id: "sheet-book",
      principal: "owner",
      profile: sheets_adoption_cursor(range_profile),
      effect: true,
      site: source_site,
      site_fields: @decode.open_object(publication_site).unwrap(),
    }).unwrap()
    assert_eq(range_publication.reads[0].resource, "range_target")
    let generation = (range_publication.observe)(
      {
        run_invocation_cid: "invocation",
        dispatch_request_cid: "dispatch",
        occurrence: "metadata",
      },
      [
        {
          use_cid: "use",
          response: {
            accepted: true,
            status: 200,
            headers: [],
            body: b"{\"spreadsheetId\":\"book\",\"sheets\":[{\"properties\":{\"sheetId\":0,\"sheetType\":\"GRID\",\"gridProperties\":{\"rowCount\":4,\"columnCount\":2}}}]}",
          },
        },
      ],
    ).unwrap()
    assert_eq(generation.declaration.catalog_cid, final_cid)
    assert_true(generation.mappings.is_empty())
    let sealed_range = (generation.seal)(Some("command-environment")).unwrap()
    let sealed_original = @utf8.decode(sealed_range.original)
    assert_eq(@json.parse(sealed_original), @json.parse(command_publication))
    let range_input : @installed_effect.InstalledHttpEffectPublishedOriginalInput = {
      ..input,
      writes: sheets_adoption_cursor(option.stringify()),
      publication: sheets_adoption_cursor(sealed_original),
      publication_bytes: sealed_range.original,
      publication_environment: (_, _) => Err(InvalidConfiguration),
    }
    let checked_range = installed_sheets_effect_declaration(range_input, _ => {
      true
    }).unwrap()
    let hidden_range = installed_sheets_effect_declaration(range_input, _ => {
      false
    }).unwrap()
    assert_true(hidden_range.visible is None)
    assert_eq(hidden_range.connector_id, range_input.connector_id)
    assert_eq(hidden_range.catalog_cid, final_cid)
    assert_eq(checked_range.catalog_cid, final_cid)
    let adopted_range = checked_range.visible.unwrap()
    assert_eq(adopted_range.0.catalog, generation.declaration.catalog)
    assert_true(adopted_range.1.is_empty())
    let range = match
      admit_sheets_source(
        {
          ..adoption,
          profile: @local.installed_http_source_profile(
            sheets_adoption_cursor(command_profile),
          ),
          files: Map([
            (
              "/adopted/publication.json",
              {
                wire: command_publication,
                cursor: sheets_adoption_cursor(command_publication),
              },
            ),
          ]),
        },
        site,
      ) {
      Ok(value) => value
      Err(Profile) =>
        fail("published Catalog mismatch, legacy wire \{legacy.length()} bytes")
      Err(Limits) =>
        fail("published Catalog limits, legacy wire \{legacy.length()} bytes")
      Err(Site) => fail("published Catalog Site")
    }
    let wrong_option = if clear { Json(true) } else { Json("clear") }
    let wrong_profile = profile_wire[:profile_wire.length() - 1].to_owned() +
      ",\"rangeCommand\":" +
      wrong_option.stringify() +
      "}"
    assert_true(
      admit_sheets_source(
        {
          ..adoption,
          profile: @local.installed_http_source_profile(
            sheets_adoption_cursor(wrong_profile),
          ),
          files: Map([
            (
              "/adopted/publication.json",
              {
                wire: command_publication,
                cursor: sheets_adoption_cursor(command_publication),
              },
            ),
          ]),
        },
        site,
      )
      is Err(Profile),
    )
    assert_eq(range.definition.declaration.view_bodies, range_base.view_bodies)
    assert_eq(range.published_catalog_cid, final_cid)
    let reference = range.reference.unwrap()
    assert_eq(reference.resource, "range_target")
    let original = sheets_adoption_cursor(reference.wire)
    assert_eq(
      @decode.lookup_original_field(original, "authority_scope_cid").bind(value => {
        @decode.text(value).to_option()
      }),
      // Independently computed from the existing Node Account/Site preimages.
      Some(
        "sha256:5a9ec5aa4a322f86b2b2f0b76fdc05b1f0cfa7037c724cbc47beb64c2b31fd73",
      ),
    )
    assert_eq(
      @decode.lookup_original_field(original, "boundary_cid").bind(value => {
        @decode.text(value).to_option()
      }),
      Some(final_cid),
    )
    let operations = range.resource_operations.get("range_target").unwrap()
    assert_eq(operations[0].name, range.definition.operations[0].name)
    assert_true(operations[0].verb is Get)
    assert_true(
      operations[0].route is FixedPath("/v4/spreadsheets/book", ExactPath),
    )
    let (_, request, query) = @catalog.range_target_http_read("book")
    assert_eq(
      request, "/v4/spreadsheets/book?fields=spreadsheetId%2Csheets(properties(sheetId%2CsheetType%2CgridProperties(rowCount%2CcolumnCount)))",
    )
    assert_true(query.is_empty())
    assert_true(range.definition.operations[0].verb is JsonPost)

    let original_range = restore_installed_sheets_range(
      command_publication,
      "sheet-book",
      adoption.origin,
      adoption.site_fields,
      site,
      clear,
      (_, _) => true,
    ).unwrap()
    let command_ref = original_range.command.mapping_ref
    assert_eq(original_range.declaration.view_bodies, range_base.view_bodies)
    assert_eq(
      command_ref,
      if clear {
        "command:sheet-book.sheets.clear_range.v1"
      } else {
        "command:sheet-book.sheets.update_range.v0"
      },
    )
    let binding_cid = "sha256:5a9ec5aa4a322f86b2b2f0b76fdc05b1f0cfa7037c724cbc47beb64c2b31fd73"
    assert_eq(original_range.binding_cid, binding_cid)
    assert_true(
      restore_installed_sheets_range(
        command_publication,
        "sheet-book",
        adoption.origin,
        adoption.site_fields,
        site,
        !clear,
        (_, _) => true,
      )
      is Err(InvalidConfiguration),
    )
    let codec = installed_sheets_range_codec(
      original_range.publication,
      adoption.origin,
      "sheet-book",
      original_range.command,
      original_range.binding_cid,
      clear,
      17001,
      (_, _) => true,
    ).unwrap()
    let value = if clear {
      "{}"
    } else {
      (
        #|{"rows":[{"text":"=literal","amount":1},{"text":"two","amount":2},{"text":"three","amount":3},{"text":"four","amount":4}]}
      )
    }
    let selected_row : @installed_effect.InstalledEffectApprovedRow = {
      ..row,
      value_wire: value,
      selector_wire: reference.wire,
    }
    let candidate = codec
      .prepare_candidate(value, reference.wire, (_, _) => true)
      .unwrap()
    let request = codec
      .prepare_delivery(codec.binding, selected_row, (_, _) => true)
      .unwrap()
    assert_true(codec.commit_policy is AccountDecision)
    assert_eq(codec.recipe.writes[0].max_response_bytes, 17001)
    assert_eq(request.request.max_response_bytes, 17001)
    let recovered = codec
      .prepare_delivery(
        codec.binding,
        { ..selected_row, saved_request_wire: Some(request.recovery_wire), },
        (_, _) => true,
      )
      .unwrap()
    assert_eq(candidate.logical_cid, request.original.logical_cid)
    assert_eq(recovered.original.request_cid, request.original.request_cid)
    assert_eq(recovered.request.body, request.request.body)
    let foreign_recovery = selected_row.dispatch_key_cid +
      "/" +
      request.original.request_cid +
      (if clear { "/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa" } else { "/extra" })
    assert_true(
      codec.prepare_delivery(
        codec.binding,
        { ..selected_row, saved_request_wire: Some(foreign_recovery), },
        (_, _) => true,
      )
      is Err(InvalidConfiguration),
    )
    assert_eq(request.request.path, "/v4/spreadsheets/book:batchUpdate")
    assert_true(
      codec.prepare_candidate(value, "{}", (_, _) => true)
      is Err(InvalidConfiguration),
    )
    assert_true(
      codec.prepare_delivery(codec.binding, selected_row, (_, _) => false)
      is Err(ConfigurationCapacity),
    )
    let expected_result : Map[String, Json] = Map([
      ("spreadsheet_id", "book"),
      ("sheet_id", 0),
      (if clear { "cleared_rows" } else { "acknowledged_rows" }, 4),
    ])
    if clear {
      assert_eq(request.request.operation, "sheets:cells:clear")
      assert_true(
        request.original.body.contains("bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"),
      )
      assert_true(
        request.original.body.contains(
          "\"rows\":[],\"fields\":\"userEnteredValue\"",
        ),
      )
      let success : @http.Response = {
        ..ack,
        body: b"{\"spreadsheetId\":\"book\",\"replies\":[{},{\"createDeveloperMetadata\":{\"developerMetadata\":{\"metadataId\":1,\"metadataKey\":\"actql_request\",\"metadataValue\":\"{\\\"marker\\\":\\\"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb\\\",\\\"range\\\":{\\\"endColumn\\\":2,\\\"endRow\\\":4,\\\"sheetId\\\":0,\\\"startColumn\\\":0,\\\"startRow\\\":0}}\",\"visibility\":\"DOCUMENT\",\"location\":{\"sheetId\":0}}}}]}",
      }
      assert_true((request.project)(row.dispatch_key_cid, ack) is None)
      assert_eq(
        (recovered.project)(row.dispatch_key_cid, success),
        Some({ "state": "applied", "result": Json::object(expected_result) }),
      )
    } else {
      assert_eq(request.request.operation, "sheets:cells:update")
      assert_true(
        request.original.body.contains("\"stringValue\":\"=literal\""),
      )
      assert_eq(
        (recovered.project)(row.dispatch_key_cid, ack),
        Some({ "state": "applied", "result": Json::object(expected_result) }),
      )
    }
  }
}
