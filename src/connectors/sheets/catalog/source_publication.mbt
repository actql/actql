///|
pub struct SheetsSourcePublication {
  spreadsheet_id : String
  range : GridRange
  columns : Array[Column]
  catalog_cid : String
}

///|
pub fn SheetsSourcePublication::views(self : Self, command : Bool) -> Json {
  if !command {
    return {
      "views": [
        {
          "resource": "rows",
          "resource_kind": "sheet_rows",
          "fields": range_columns_json(self.columns),
        },
      ],
    }
  }
  let schema : Map[String, Json] = Map([])
  for column in self.columns {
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
fn source_configuration_matches(
  original : @decode.Cursor,
  expected : Json,
) -> Bool {
  match expected {
    String(value) => @decode.text(original).to_option() == Some(value)
    Number(value, ..) =>
      @decode.int32(original).to_option() == Some(value.to_int())
    True => @decode.boolean(original).to_option() == Some(true)
    False => @decode.boolean(original).to_option() == Some(false)
    Array(values) => {
      guard @decode.array_length(original) == Some(values.length()) else {
        return false
      }
      for index, value in values {
        guard @decode.element_at(original, index) is Some(item) &&
          source_configuration_matches(item, value) else {
          return false
        }
      }
      true
    }
    Object(values) => {
      guard @decode.object_length(original) == Some(values.length()) else {
        return false
      }
      values
      .iter()
      .all(entry => {
        @decode.lookup_original_field(original, entry.0).map_or(false, item => {
          source_configuration_matches(item, entry.1)
        })
      })
    }
    Null => false
  }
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
    range_integer(binding.get("append_sheet_id")) is Some(_) &&
    check_range(range, columns, limits) is Ok(_) &&
    document.get("publication_cid") is Some(String(publication_cid)) else {
    return None
  }
  for
    (site_name, binding_name) in [
      ("spreadsheetId", "spreadsheet_id"),
      ("gridRange", "read_grid"),
      ("appendSheetId", "append_sheet_id"),
      ("columns", "columns"),
    ] {
    guard site.get(site_name) is Some(value) &&
      binding.get(binding_name) is Some(expected) &&
      source_configuration_matches(value, expected) else {
      return None
    }
  }
  document.remove("publication_cid") |> ignore
  guard range_content_cid(Json::object(document), limits) is Ok(cid) &&
    cid == publication_cid else {
    return None
  }
  Some({ spreadsheet_id, range, columns, catalog_cid, })
}
