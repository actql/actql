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
    guard @rows.project_mock_declaration_text(write, "resource")
      is Some(resource) &&
      body.get("primary_identity") is Some(identity) &&
      (
        identity is Object(_) ||
        @rows.project_mock_declaration_text(write, "primary_identity")
        is Some(_)
      ) &&
      @rows.project_mock_declaration_text(write, "permission")
      is Some(permission) &&
      @rows.project_mock_declaration_text(write, "observe_permission")
      is Some(observe) &&
      @rows.project_mock_write_names(body.get("aliases")) is Some(aliases) &&
      !aliases.is_empty() else {
      return Err(InvalidSpecification)
    }
    guard @rows.project_mock_write_fields(body, operation)
      is Some((names, selected)) else {
      return Err(InvalidSpecification)
    }
    guard data
      .iter()
      .find_first(candidate => {
        @rows.project_mock_declaration_text(candidate, "resource") ==
        Some(resource)
      })
      is Some(Object(physical)) &&
      physical.get("primary_identity") == Some(identity) else {
      return Err(InvalidSpecification)
    }
    let specification : Json = if operation == "delete" {
      { "permission": Json::string(permission) }
    } else {
      {
        "fields": Json::array(names.map(Json::string)),
        "permission": Json::string(permission),
      }
    }
    let facts : Json = match
      adapted
      .iter()
      .find_first(candidate => {
        @rows.project_mock_declaration_text(candidate, "resource") ==
        Some(resource)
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
    let admitted = if operation == "delete" {
      @rows.prepare_row_delete_mapping_from_writes(declaration, wire, resource)
    } else {
      let sources = @rows.project_mock_write_sources(writes[index], selected)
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
