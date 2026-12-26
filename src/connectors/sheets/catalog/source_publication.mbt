///|
pub struct SheetsSourcePublication {
  spreadsheet_id : String
  range : GridRange
  append_sheet_id : Int32
  columns : Array[Column]
  catalog_cid : String
}

///|
pub struct SheetsPublicationSite {
  spreadsheet_id : String
  range : GridRange
  append_sheet_id : Int32
  columns : Array[Column]
}

///|
pub fn admit_sheets_publication_site(
  fields : @decode.ObjectView,
  limits : Limits,
) -> SheetsPublicationSite? {
  guard @decode.nonempty_text_field(fields, "spreadsheetId")
    is Some(spreadsheet_id) &&
    valid_spreadsheet_id(spreadsheet_id) &&
    @decode.lookup(fields, "gridRange").bind(source_site_grid) is Some(range) &&
    @decode.lookup(fields, "appendSheetId").bind(value => {
      @decode.int32(value).to_option()
    })
    is Some(append_sheet_id) &&
    append_sheet_id >= 0 &&
    @decode.lookup(fields, "columns").bind(value => {
      @decode.elements(value).to_option()
    })
    is Some(entries) &&
    entries.length() <= 64 else {
    return None
  }
  let columns = []
  for entry in entries {
    guard source_site_column(entry) is Some(column) else { return None }
    columns.push(column)
  }
  guard check_range(range, columns, limits) is Ok(_) else { return None }
  Some({ spreadsheet_id, range, append_sheet_id, columns, })
}

///|
pub fn SheetsPublicationSite::views(self : Self, command : Bool) -> Json {
  sheets_publication_views(self.columns, command)
}

///|
pub fn SheetsPublicationSite::with_catalog(
  self : Self,
  catalog_cid : String,
) -> SheetsSourcePublication {
  {
    spreadsheet_id: self.spreadsheet_id,
    range: self.range,
    append_sheet_id: self.append_sheet_id,
    columns: self.columns,
    catalog_cid,
  }
}

///|
/// Return the existing adopted publication document and its original wire.
pub fn SheetsSourcePublication::seal(
  self : Self,
  connector_id : String,
  origin : String,
  limits : Limits,
) -> (Json, String)? {
  let record : Map[String, Json] = Map([
    ("version", "actql-sheets-publication/0.1"),
    ("connectorId", Json(connector_id)),
    ("catalogCid", Json(self.catalog_cid)),
    ("binding", self.range_binding(origin)),
  ])
  guard range_content_cid(Json::object(record), limits) is Ok(cid) else {
    return None
  }
  record["publication_cid"] = Json(cid)
  let document = Json::object(record)
  range_canonical(document, limits).to_option().map(wire => (document, wire))
}

///|
pub fn SheetsSourcePublication::columns_json(self : Self) -> Json {
  range_columns_json(self.columns)
}

///|
pub fn SheetsSourcePublication::columns_wire(self : Self) -> String {
  self.columns_json().stringify()
}

///|
pub fn SheetsSourcePublication::views(self : Self, command : Bool) -> Json {
  sheets_publication_views(self.columns, command)
}

///|
fn sheets_publication_views(columns : Array[Column], command : Bool) -> Json {
  if !command {
    return {
      "views": [
        {
          "resource": "rows",
          "resource_kind": "sheet_rows",
          "fields": range_columns_json(columns),
        },
      ],
    }
  }
  let schema : Map[String, Json] = Map([])
  for column in columns {
    let kind = match column.cell_type {
      Text => "string"
      Number => "number"
      Boolean => "boolean"
    }
    schema[column.name] = {
      "type": Json(kind),
      "nullable": Json(column.nullable),
    }
  }
  let views : Array[Json] = [
    {
      "resource": "rows",
      "resource_kind": "sheet_rows",
      "schema": Json::object(schema),
    },
  ]
  views.push({
    "resource": "range_target",
    "resource_kind": "sheet_range",
    "schema": {
      "target": {
        "type": "resource_ref",
        "resource_kind": "sheet_range",
        "nullable": false,
      },
    },
  })
  { "views": Json::array(views) }
}

///|
fn source_site_grid(original : @decode.Cursor) -> GridRange? {
  guard @decode.closed_object(original, [
      "sheetId", "startRow", "endRow", "startColumn", "endColumn",
    ])
    is Ok(fields) else {
    return None
  }
  let integer = name => {
    @decode.lookup(fields, name).bind(value => @decode.int32(value).to_option())
  }
  guard integer("sheetId") is Some(sheet_id) &&
    integer("startRow") is Some(start_row) &&
    integer("endRow") is Some(end_row) &&
    integer("startColumn") is Some(start_column) &&
    integer("endColumn") is Some(end_column) else {
    return None
  }
  Some({ sheet_id, start_row, end_row, start_column, end_column, })
}

///|
fn source_site_column(original : @decode.Cursor) -> Column? {
  guard @decode.closed_object(original, ["name", "type", "nullable"])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "name") is Some(name) &&
    @decode.nonempty_text_field(fields, "type").bind(range_column_type)
    is Some(cell_type) &&
    @decode.lookup(fields, "nullable").bind(value => {
      @decode.boolean(value).to_option()
    })
    is Some(nullable) else {
    return None
  }
  Some({ name, cell_type, nullable, })
}

///|
fn source_site_columns_match(
  original : @decode.Cursor,
  columns : Array[Column],
) -> Bool {
  guard @decode.array_length(original) == Some(columns.length()) else {
    return false
  }
  for index, column in columns {
    guard @decode.element_at(original, index).bind(source_site_column) ==
      Some(column) else {
      return false
    }
  }
  true
}

///|
/// Admit the existing publication against the exact selected spreadsheet and
/// grid. The publication lends the original declaration data, not permission.
pub fn read_sheets_source_publication(
  wire : String,
  origin : String,
  connector_id : String,
  site : Map[String, @decode.Cursor],
  limits : Limits,
  max_page_rows~ : Int32 = 2147483647,
) -> SheetsSourcePublication? {
  guard range_parse(wire, limits, "InvalidSheetsPublication")
    is Ok(Object(document)) &&
    document.length() == 5 &&
    document.get("version") == Some(Json("actql-sheets-publication/0.1")) &&
    document.get("connectorId") == Some(Json(connector_id)) &&
    document.get("catalogCid") is Some(String(catalog_cid)) &&
    document.get("binding") is Some(Object(binding)) &&
    binding.length() == 5 &&
    binding.get("api_origin") == Some(Json(origin)) &&
    binding.get("spreadsheet_id") is Some(String(spreadsheet_id)) &&
    valid_spreadsheet_id(spreadsheet_id) &&
    binding.get("read_grid").bind(range_of_json) is Some(range) &&
    binding.get("columns").bind(range_columns) is Some(columns) &&
    range_integer(binding.get("append_sheet_id")) is Some(append_sheet_id) &&
    check_range(range, columns, {
      ..limits,
      max_cells: Int64::min(
        max_page_rows.to_int64() * columns.length().to_int64(),
        limits.max_cells.to_int64(),
      ).to_int(),
    })
    is Ok(_) &&
    document.get("publication_cid") is Some(String(publication_cid)) else {
    return None
  }
  guard site.get("spreadsheetId").bind(value => @decode.text(value).to_option()) ==
    Some(spreadsheet_id) &&
    site.get("appendSheetId").bind(value => @decode.int32(value).to_option()) ==
    Some(append_sheet_id) &&
    site.get("gridRange").bind(source_site_grid) == Some(range) &&
    site
    .get("columns")
    .map_or(false, value => source_site_columns_match(value, columns)) else {
    return None
  }
  document.remove("publication_cid") |> ignore
  guard range_content_cid(Json::object(document), limits) is Ok(cid) &&
    cid == publication_cid else {
    return None
  }
  Some({ spreadsheet_id, range, append_sheet_id, columns, catalog_cid, })
}

///|
/// The update and clear publications keep their original Command and carrier
/// contracts. The restored Source views alone cannot distinguish the Commands.
pub fn SheetsSourcePublication::matches_range_catalog(
  self : Self,
  connector_id : String,
  base_catalog : String,
  base_contracts : Array[String],
  clear : Bool,
  limits : Limits,
) -> Bool {
  self.restore_range_command(
    connector_id, base_catalog, base_contracts, clear, limits,
  )
  is Some(_)
}

///|
/// Select the original Command only after reconstructing its published
/// Catalog, including the carrier and input/output contracts.
pub fn SheetsSourcePublication::restore_range_command(
  self : Self,
  connector_id : String,
  base_catalog : String,
  base_contracts : Array[String],
  clear : Bool,
  limits : Limits,
) -> (String, String)? {
  guard self.original_range_catalog(
      connector_id, base_catalog, base_contracts, clear, limits,
    )
    is Some(restored) &&
    restored.cid == self.catalog_cid &&
    restored.command is Object(command) &&
    command.get("command_id") is Some(String(reference)) &&
    command.get("contract_cid") is Some(String(cid)) else {
    return None
  }
  Some((reference, cid))
}

///|
fn SheetsSourcePublication::original_range_catalog(
  self : Self,
  connector_id : String,
  base_catalog : String,
  base_contracts : Array[String],
  clear : Bool,
  limits : Limits,
) -> RangePublishedCatalog? {
  let columns = range_columns_json(self.columns).stringify()
  let range = range_json_value(self.range).stringify()
  let command = if clear {
    clear_command_json(connector_id, columns, range, limits)
  } else {
    range_command_json(connector_id, columns, range, limits)
  }
  guard command is Ok(command) else { return None }
  range_catalog_with_command(
    base_catalog,
    base_contracts.map(Json::string),
    command,
    limits,
  ).to_option()
}

///|
/// Reproduce the Catalog and Command from the original range and ordered
/// schema. Publication and replay both use this exact declaration.
pub fn SheetsSourcePublication::range_command_declaration(
  self : Self,
  connector_id : String,
  base_catalog : String,
  base_contracts : Array[String],
  clear : Bool,
  limits : Limits,
) -> (String, String, Array[String], String, String)? {
  guard self.original_range_catalog(
      connector_id, base_catalog, base_contracts, clear, limits,
    )
    is Some(restored) &&
    restored.command is Object(command) &&
    command.get("command_id") is Some(String(reference)) &&
    command.get("contract_cid") is Some(String(cid)) &&
    range_canonical(restored.catalog, limits) is Ok(catalog) else {
    return None
  }
  let contracts = []
  for original in restored.contracts {
    guard range_canonical(original, limits) is Ok(wire) else { return None }
    contracts.push(wire)
  }
  Some((catalog, restored.cid, contracts, reference, cid))
}
