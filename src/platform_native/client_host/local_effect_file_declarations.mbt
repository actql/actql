///|
fn local_project_mock_write_null_fields_valid(
  value : Json?,
  writable : Array[String],
) -> Bool {
  match value {
    None => true
    Some(Array(fields)) => {
      if fields.length() > writable.length() {
        return false
      }
      for index, field in fields {
        guard field is String(name) && writable.contains(name) else {
          return false
        }
        for previous in 0..<index {
          if fields[previous] == field {
            return false
          }
        }
      }
      true
    }
    _ => false
  }
}

///|
fn local_project_mock_write_null_selected(value : Json?, name : String) -> Bool {
  guard value is Some(Array(fields)) else { return false }
  for field in fields {
    if field is String(selected) && selected == name {
      return true
    }
  }
  false
}

///|
// Adapt the closed Catalog file-write forms. Common checks the
// complete original Relation and every sibling write specification.
pub fn local_project_mock_write_declarations(
  entry : Json,
  declaration : @rows.RowDeclaration,
) -> Result[Array[LocalProjectMockWriteDeclaration], @rows.RowMappingIssue] {
  guard entry is Object(fields) else { return Err(InvalidSpecification) }
  let writes = match fields.get("writes") {
    None => return Ok([])
    Some(Array(values)) => values
    _ => return Err(InvalidSpecification)
  }
  if writes.is_empty() {
    return Ok([])
  }
  guard fields.get("data") is Some(Array(data)) else {
    return Err(InvalidSpecification)
  }
  let adapted : Array[Json] = []
  let originals : Array[
    (String, String, Array[String], Array[String], Array[String], String),
  ] = []
  for write in writes {
    guard write is Object(body) else { return Err(InvalidSpecification) }
    let operation = match body.get("operation") {
      None | Some(String("update")) => "update"
      Some(String("delete")) => "delete"
      Some(String("create")) => "create"
      Some(String("upsert")) => "upsert"
      _ => return Err(InvalidSpecification)
    }
    guard local_project_mock_file_text(write, "resource") is Some(resource) &&
      body.get("primary_identity") is Some(identity) &&
      (
        identity is Object(_) ||
        local_project_mock_file_text(write, "primary_identity") is Some(_)
      ) &&
      local_project_mock_file_text(write, "permission") is Some(permission) &&
      local_project_mock_file_text(write, "observe_permission") is Some(observe) &&
      local_project_mock_file_text(write, "approval") == Some("required") &&
      local_project_mock_write_names(body.get("aliases")) is Some(aliases) &&
      !aliases.is_empty() else {
      return Err(InvalidSpecification)
    }
    let (names, selected) = if operation == "delete" {
      // The six common properties and operation exhaust the DELETE object.
      guard body.length() == 7 else { return Err(InvalidSpecification) }
      let fields : Array[String] = []
      (fields, fields)
    } else {
      let optional_count = (if body.get("write_null_fields") is Some(_) {
          1
        } else {
          0
        }) +
        (if body.get("update_fields") is Some(_) { 1 } else { 0 }) +
        (if body.get("operation") is Some(_) { 1 } else { 0 })
      guard body.length() == 7 + optional_count &&
        local_project_mock_write_names(body.get("writable_fields"))
        is Some(names) &&
        !names.is_empty() &&
        local_project_mock_write_null_fields_valid(
          body.get("write_null_fields"),
          names,
        ) else {
        return Err(InvalidSpecification)
      }
      let selected = match body.get("update_fields") {
        None => names
        Some(value) => {
          guard operation == "update" &&
            local_project_mock_write_names(Some(value)) is Some(fields) &&
            !fields.is_empty() &&
            fields.all(name => names.contains(name)) else {
            return Err(InvalidSpecification)
          }
          fields
        }
      }
      (names, selected)
    }
    guard data
      .iter()
      .find_first(candidate => {
        local_project_mock_file_text(candidate, "resource") == Some(resource)
      })
      is Some(Object(physical)) &&
      physical.get("primary_identity") == Some(identity) else {
      return Err(InvalidSpecification)
    }
    let specification : Json = if operation == "delete" {
      { "permission": Json::string(permission), "approval": "required" }
    } else {
      {
        "fields": Json::array(names.map(Json::string)),
        "permission": Json::string(permission),
        "approval": "required",
      }
    }
    let facts : Json = match
      adapted
      .iter()
      .find_first(candidate => {
        local_project_mock_file_text(candidate, "resource") == Some(resource)
      }) {
      Some(value) => value
      None => {
        let value : Json = {
          "resource": Json::string(resource),
          "primary_identity": identity,
        }
        adapted.push(value)
        value
      }
    }
    guard facts is Object(fields) && fields.get(operation) is None else {
      return Err(InvalidSpecification)
    }
    fields[operation] = specification
    originals.push((resource, operation, names, selected, aliases, observe))
  }
  let wire = match
    local_project_mock_relation_wire({ "writes": Json::array(adapted) }) {
    Ok(value) => value
    Err(_) => return Err(InvalidSpecification)
  }
  let result : Array[LocalProjectMockWriteDeclaration] = []
  for
    index, (resource, operation, names, selected, aliases, observe) in originals {
    let null_fields = match writes[index] {
      Object(body) => body.get("write_null_fields")
      _ => None
    }
    let admitted = if operation == "delete" {
      @rows.prepare_row_delete_mapping_from_writes(declaration, wire, resource)
    } else {
      let sources : Array[@rows.RowMappingSource] = selected.map(name => {
        target: name,
        field: name,
        null_behavior: if local_project_mock_write_null_selected(
            null_fields, name,
          ) {
          "write_null"
        } else {
          "reject"
        },
      })
      match operation {
        "create" =>
          @rows.prepare_row_file_create_mapping(
            declaration, wire, resource, sources,
          )
        "update" =>
          @rows.prepare_row_update_mapping(declaration, wire, resource, sources)
        "upsert" =>
          @rows.prepare_row_file_upsert_mapping(
            declaration, wire, resource, sources,
          )
        _ => Err(InvalidSpecification)
      }
    }
    let mapping = match admitted {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let writable_fields = if selected.length() == names.length() {
      mapping.write_fields
    } else {
      names
    }
    result.push({
      mapping,
      operation,
      writable_fields,
      aliases,
      _retained_observe_permission: observe,
    })
  }
  Ok(result)
}
