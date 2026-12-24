// Command declaration data stays ordinary Catalog data. Its interpretation,
// dependency references and canonical identities belong to the provider.

///|
fn range_contract_ref(value : Json) -> Json {
  guard value is Object(fields) else { return Json::null() }
  { "id": fields["id"], "version": fields["version"], "cid": fields["cid"] }
}

///|
fn range_declaration_names(
  connector_id : String,
  clear : Bool,
) -> (String, String, String, String) {
  if clear {
    (
      connector_id + ".sheets.clear_range.command_input",
      connector_id + ".sheets.clear_range.command_output",
      "command:" + connector_id + ".sheets.clear_range.v1",
      "sheets:cells:clear",
    )
  } else {
    (
      connector_id + ".sheets.command_input",
      connector_id + ".sheets.command_output",
      "command:" + connector_id + ".sheets.update_range.v0",
      "sheets:cells:update",
    )
  }
}

///|
fn range_output_fields_document(clear : Bool) -> Json {
  let fields : Map[String, Json] = Map([
    ("spreadsheet_id", { "type": "string", "nullable": false }),
    ("sheet_id", { "type": "number", "nullable": false }),
  ])
  fields[if clear { "cleared_rows" } else { "acknowledged_rows" }] = {
    "type": "number",
    "nullable": false,
  }
  Json::object(fields)
}

///|
fn range_contract_document(id : String, kind : String, fields : Json) -> Json {
  {
    "schema": "actql.contract/0.1",
    "id": Json(id),
    "version": "sheets/0.1",
    "kind": Json(kind),
    "body": {
      "type": "object",
      "nullable": false,
      "additional_properties": false,
      "fields": fields,
    },
  }
}

///|
fn range_named_contract(
  id : String,
  kind : String,
  fields : Json,
  limits : Limits,
) -> Result[Json, RangeFailure] {
  let body = range_contract_document(id, kind, fields)
  let cid = match range_content_cid(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard body is Object(fields) else {
    return Err(range_failure("InvalidSheetsRangeInput"))
  }
  fields["cid"] = Json(cid)
  Ok(Json::object(fields))
}

///|
fn range_input_fields_document(
  fields : Map[String, Json],
  row_count : Int32,
) -> Json {
  {
    "rows": {
      "type": "array",
      "nullable": false,
      "max_items": Json(row_count),
      "items": {
        "type": "object",
        "nullable": false,
        "additional_properties": false,
        "fields": Json::object(fields),
      },
    },
  }
}

///|
fn range_command_document(
  connector_id : String,
  command_id : String,
  input : Json,
  output : Json,
  input_fields : Json,
  operation : String,
) -> Json {
  {
    "schema": "actql.command_contract/0.1",
    "command_id": Json(command_id),
    "connector_id": Json(connector_id),
    "version": "sheets/0.1",
    "target": { "resource_kind": "sheet_range", "cardinality": "single" },
    "input_schema": range_contract_ref(input),
    "output_schema": range_contract_ref(output),
    "input_contract": { "additional_properties": false, "fields": input_fields },
    "permissions": [operation],
    "preview": { "strength": "exact" },
    "outcome": "synchronous",
    "idempotency": { "support": "unsupported" },
    "reversibility": "unknown",
    "atomicity": "single_target",
  }
}

///|
fn range_command_bundle_document(
  command : Json,
  input : Json,
  output : Json,
  command_id : String,
  cid : String,
  body : String,
) -> Json {
  {
    "command": command,
    "contracts": [input, output],
    "installed": {
      "resource": "range_target",
      "commandRef": Json(command_id),
      "commandCid": Json(cid),
      "body": Json(body),
    },
  }
}

///|
pub fn range_command_json(
  connector_id : String,
  columns_wire : String,
  range_wire : String,
  limits : Limits,
) -> Result[String, RangeFailure] {
  guard range_parse(columns_wire, limits, "InvalidSheetsRangeInput")
    is Ok(columns) &&
    range_columns(columns) is Some(columns) else {
    return Err(range_contract_failure(InvalidSchema))
  }
  guard range_parse(range_wire, limits, "InvalidSheetsRangeInput") is Ok(range) &&
    range_of_json(range) is Some(range) else {
    return Err(range_contract_failure(InvalidRange))
  }
  let row_count = range.end_row - range.start_row
  let fields : Map[String, Json] = Map([])
  for column in columns {
    fields[column.name] = {
      "type": match column.cell_type {
        Text => Json("string")
        Number => Json("number")
        Boolean => Json("boolean")
      },
      "nullable": false,
    }
  }
  let input_fields = range_input_fields_document(fields, row_count)
  let (input_id, output_id, command_id, operation) = range_declaration_names(
    connector_id, false,
  )
  let input = match
    range_named_contract(input_id, "command_input", input_fields, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let output = match
    range_named_contract(
      output_id,
      "command_output",
      range_output_fields_document(false),
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let body = range_command_document(
    connector_id, command_id, input, output, input_fields, operation,
  )
  let cid = match range_content_cid(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard body is Object(fields) else {
    return Err(range_failure("InvalidSheetsRangeInput"))
  }
  fields["contract_cid"] = Json(cid)
  let command = Json::object(fields)
  let body = match range_canonical(command, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  range_canonical(
    range_command_bundle_document(command, input, output, command_id, cid, body),
    limits,
  )
}

///|
fn range_contract_cid(value : Json) -> String {
  match value {
    Object(fields) =>
      match fields.get("cid") {
        Some(String(value)) => value
        _ => ""
      }
    _ => ""
  }
}

///|
priv struct RangePublishedCatalog {
  catalog : Json
  contracts : Array[Json]
  command : Json
  cid : String
}

///|
fn range_catalog_with_command(
  catalog_wire : String,
  original_contracts : Array[Json],
  range_command_wire : String,
  limits : Limits,
) -> Result[RangePublishedCatalog, RangeFailure] {
  guard range_parse(catalog_wire, limits, "InvalidSheetsRangeInput")
    is Ok(Object(catalog)) &&
    range_parse(range_command_wire, limits, "InvalidSheetsRangeInput")
    is Ok(Object(range_command)) &&
    range_command.get("contracts") is Some(Array(additional)) &&
    range_command.get("command") is Some(command) else {
    return Err(range_failure("InvalidSheetsRangeInput"))
  }
  let contracts = []
  for original in original_contracts {
    guard original is String(wire) &&
      range_parse(wire, limits, "InvalidSheetsRangeInput") is Ok(value) else {
      return Err(range_failure("InvalidSheetsRangeInput"))
    }
    contracts.push(value)
  }
  for contract in additional {
    contracts.push(contract)
  }
  contracts.sort_by((left, right) => {
    @text.compare_utf16(range_contract_cid(left), range_contract_cid(right))
  })
  catalog.remove("catalog_cid") |> ignore
  catalog["commands"] = Json::array([command])
  catalog["contracts"] = Json::array(contracts)
  let cid = match range_content_cid(Json::object(catalog), limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  catalog["catalog_cid"] = Json(cid)
  Ok({ catalog: Json::object(catalog), contracts, command, cid, })
}

///|
pub fn range_catalog_json(
  declared_wire : String,
  range_command_wire : String,
  limits : Limits,
) -> Result[String, RangeFailure] {
  guard range_parse(declared_wire, limits, "InvalidSheetsRangeInput")
    is Ok(Object(declared)) &&
    declared.get("catalog") is Some(String(catalog_wire)) &&
    declared.get("contracts") is Some(Array(original_contracts)) else {
    return Err(range_failure("InvalidSheetsRangeInput"))
  }
  let { catalog, command, contracts, cid, } = match
    range_catalog_with_command(
      catalog_wire, original_contracts, range_command_wire, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let catalog_wire = match range_canonical(catalog, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let contract_wires = []
  for contract in contracts {
    match range_canonical(contract, limits) {
      Ok(value) => contract_wires.push(Json(value))
      Err(issue) => return Err(issue)
    }
  }
  declared["catalog_cid"] = Json(cid)
  declared["catalog"] = Json(catalog_wire)
  declared["contracts"] = Json::array(contract_wires)
  // Keep the complete SAME Command beside the Catalog for the existing
  // common Environment constructor. No Host-specific second recipe adds it.
  let command_wire = match range_canonical(command, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  declared["command_bodies"] = Json::array([Json(command_wire)])
  range_canonical(Json::object(declared), limits)
}
