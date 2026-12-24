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
test "Sheets ordinary Source retains the published Catalog and Account subject" {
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
    fund: (_, _) => true,
  }
  let admitted = match admit_sheets_source(adoption) {
    Ok(admitted) => admitted
    Err(Limits) => abort("shared limits")
    Err(Profile) => abort("shared profile")
    Err(Site) => abort("shared site")
  }
  assert_eq(admitted.definition.declaration.catalog, original.catalog)
  assert_eq(admitted.definition.declaration.view_bodies, original.view_bodies)
  assert_eq(admitted.connection_subject, Some("sheet.example:8443/book"))
  assert_true(admitted.companion is None)
  assert_true(
    admit_sheets_source({ ..adoption, origin: "https://foreign.example", })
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
    let range = admit_sheets_source({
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
    }).unwrap()
    assert_eq(range.definition.declaration.view_bodies, range_base.view_bodies)
    assert_eq(range.companion.unwrap().catalog_cid, final_cid)
    assert_eq(range.companion.unwrap().shared_resources, ["rows"])
    assert_eq(range.connection_subject, admitted.connection_subject)
  }
}
