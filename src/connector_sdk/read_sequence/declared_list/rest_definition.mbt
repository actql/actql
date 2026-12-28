///|
/// The selected source in an actql-rest-connector/0.1 definition.
/// Page size is a service limit. The Host supplies its own request and read budgets.
pub(all) struct RestListDefinition {
  connector : String
  origin : String
  resource_kind : String
  list : ListSpec[Unit]
  page_limit : Int32?
  version_header : (String, String)?
  transform : String?
}

///|
#derive(Eq, Debug)
pub(all) enum RestListDefinitionIssue {
  InvalidDocument
  InvalidConnector
  InvalidResource
  InvalidRequest
  InvalidPagination
  InvalidFields
  TransformRequiresSingleSource
}

///|
priv suberror InvalidRestList {
  InvalidRestList(RestListDefinitionIssue)
}

///|
priv struct RestListDocument {
  connector : String
  origin : String
  transform : String?
  sources : @decode.Cursor
}

///|
fn rest_definition_required(
  object : @decode.ObjectView,
  name : String,
  issue : RestListDefinitionIssue,
) -> @decode.Cursor raise InvalidRestList {
  match @decode.lookup(object, name) {
    Some(value) => value
    None => raise InvalidRestList(issue)
  }
}

///|
fn rest_definition_text(
  object : @decode.ObjectView,
  name : String,
  issue : RestListDefinitionIssue,
) -> String raise InvalidRestList {
  guard @decode.text(rest_definition_required(object, name, issue)) is Ok(text) &&
    !text.is_empty() else {
    raise InvalidRestList(issue)
  }
  text
}

///|
fn valid_rest_transform_path(path : String) -> Bool {
  path.has_suffix(".mjs") &&
  path
  .split("/")
  .all(part => {
    !part.is_empty() &&
    part != "." &&
    part != ".." &&
    part
    .iter()
    .all(c => {
      (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '-' ||
      c == '.'
    })
  })
}

///|
fn rest_definition_path(
  cursor : @decode.Cursor,
  issue : RestListDefinitionIssue,
) -> Array[String] raise InvalidRestList {
  guard @decode.elements(cursor) is Ok(segments) && !segments.is_empty() else {
    raise InvalidRestList(issue)
  }
  segments.map(segment => {
    guard @decode.text(segment) is Ok(name) && !name.is_empty() else {
      raise InvalidRestList(issue)
    }
    name
  })
}

///|
fn rest_definition_pagination(
  value : @decode.Cursor,
) -> (RowsSpec, CursorSpec, String?, Int32?) raise InvalidRestList {
  guard @decode.closed_object(value, [
      "kind", "items", "itemsOptional", "next", "parameter", "token", "flag", "pageLimit",
    ])
    is Ok(pagination) else {
    raise InvalidRestList(InvalidPagination)
  }
  let items = rest_definition_path(
    rest_definition_required(pagination, "items", InvalidPagination),
    InvalidPagination,
  )
  let rows = match @decode.lookup(pagination, "itemsOptional") {
    None => RowsSpec::Required(items)
    Some(value) if @decode.boolean(value) is Ok(true) => MissingIsEmpty(items)
    _ => raise InvalidRestList(InvalidPagination)
  }
  match rest_definition_text(pagination, "kind", InvalidPagination) {
    "single" => {
      guard @decode.object_has_only_fields(pagination, [
        "kind", "items", "itemsOptional",
      ]) else {
        raise InvalidRestList(InvalidPagination)
      }
      (rows, Single, None, None)
    }
    "cursor" => {
      let next = rest_definition_path(
        rest_definition_required(pagination, "next", InvalidPagination),
        InvalidPagination,
      )
      let parameter = rest_definition_text(
        pagination,
        "parameter",
        InvalidPagination,
      )
      guard @http.rest_get_parameter_valid(parameter) else {
        raise InvalidRestList(InvalidPagination)
      }
      let token = @decode.lookup(pagination, "token")
      let cursor = match (@decode.lookup(pagination, "flag"), token) {
        (Some(flag), None) =>
          CursorSpec::FlaggedToken(
            flag_at=rest_definition_path(flag, InvalidPagination),
            token_at=next,
          )
        (None, None) => TokenAt(next)
        (None, Some(token)) =>
          match @decode.text(token) {
            Ok("present-nonempty") => PresentTokenAt(next, empty_ends=false)
            Ok("present-empty-ends") => PresentTokenAt(next, empty_ends=true)
            _ => raise InvalidRestList(InvalidPagination)
          }
        _ => raise InvalidRestList(InvalidPagination)
      }
      let page_limit = match @decode.lookup(pagination, "pageLimit") {
        None => None
        Some(limit) if @decode.int32(limit) is Ok(limit) && limit > 0 =>
          Some(limit)
        _ => raise InvalidRestList(InvalidPagination)
      }
      (rows, cursor, Some(parameter), page_limit)
    }
    _ => raise InvalidRestList(InvalidPagination)
  }
}

///|
fn rest_definition_get(
  value : @decode.Cursor,
  operation : String,
  cursor : String?,
) -> (RequestSpec, (String, String)?) raise InvalidRestList {
  guard @decode.closed_object(value, [
      "method", "path", "fixed", "sizeParameter", "versionHeader",
    ])
    is Ok(read) &&
    rest_definition_text(read, "method", InvalidRequest) == "GET" else {
    raise InvalidRestList(InvalidRequest)
  }
  let path = rest_definition_text(read, "path", InvalidRequest)
  guard @http.rest_get_path_valid(path, path.length()) else {
    raise InvalidRestList(InvalidRequest)
  }
  let size = @decode.lookup(read, "sizeParameter").map(value => {
    guard @decode.text(value) is Ok(name) &&
      @http.rest_get_parameter_valid(name) &&
      cursor != Some(name) else {
      raise InvalidRestList(InvalidRequest)
    }
    name
  })
  guard (cursor is None) == (size is None) else {
    raise InvalidRestList(InvalidRequest)
  }
  let query = []
  if @decode.lookup(read, "fixed") is Some(value) {
    guard @decode.elements(value) is Ok(pairs) else {
      raise InvalidRestList(InvalidRequest)
    }
    let seen : Map[String, Unit] = Map([])
    for pair in pairs {
      guard @decode.elements(pair) is Ok([key, value]) &&
        @decode.text(key) is Ok(name) &&
        @http.rest_get_parameter_valid(name) &&
        @decode.text(value) is Ok(value) &&
        @http.rest_request_text_valid(value, false) &&
        cursor != Some(name) &&
        size != Some(name) &&
        !seen.contains(name) else {
        raise InvalidRestList(InvalidRequest)
      }
      seen[name] = ()
      query.push((name, value))
    }
  }
  let version_header = @decode.lookup(read, "versionHeader").map(value => {
    guard @decode.closed_object(value, ["name", "value"]) is Ok(header) else {
      raise InvalidRestList(InvalidRequest)
    }
    let name = rest_definition_text(header, "name", InvalidRequest)
    let value = rest_definition_text(header, "value", InvalidRequest)
    guard @http.rest_version_header_valid(
      name,
      value,
      64,
      @http.CREDENTIAL_MAX_HEADER_VALUE_BYTES,
    ) else {
      raise InvalidRestList(InvalidRequest)
    }
    (name, value)
  })
  (
    { path, operation, fixed: query, size_arg: size, cursor_arg: cursor, },
    version_header,
  )
}

///|
fn rest_definition_columns(
  fields : @decode.Cursor,
  key : String,
  derived : (String) -> ColumnProjection?,
) -> Array[Column] raise InvalidRestList {
  guard @decode.elements(fields) is Ok(fields) && !fields.is_empty() else {
    raise InvalidRestList(InvalidFields)
  }
  let seen : Map[String, Unit] = Map([])
  let mut keyed = false
  let columns = fields.map(field => {
    guard @decode.closed_object(field, [
        "name", "type", "nullable", "at", "derived",
      ])
      is Ok(field) &&
      @decode.boolean(
        rest_definition_required(field, "nullable", InvalidFields),
      )
      is Ok(nullable) else {
      raise InvalidRestList(InvalidFields)
    }
    let name = rest_definition_text(field, "name", InvalidFields)
    guard @http.rest_get_parameter_valid(name) && !seen.contains(name) else {
      raise InvalidRestList(InvalidFields)
    }
    seen[name] = ()
    let primitive : @contract.Primitive = match
      rest_definition_text(field, "type", InvalidFields) {
      "string" => StringType
      "integer" => Signed64Type
      "boolean" => BooleanType
      "number" => NumberType
      "timestamp" => TimestampType
      _ => raise InvalidRestList(InvalidFields)
    }
    let column = match
      (@decode.lookup(field, "at"), @decode.lookup(field, "derived")) {
      (Some(at), None) =>
        column(
          name,
          primitive,
          rest_definition_path(at, InvalidFields),
          nullable~,
        )
      (None, None) => column(name, primitive, [name], nullable~)
      (None, Some(value)) if @decode.boolean(value) is Ok(true) =>
        match derived(name) {
          Some(project) => derived_column(name, primitive, project, nullable~)
          None => raise InvalidRestList(InvalidFields)
        }
      _ => raise InvalidRestList(InvalidFields)
    }
    if name == key {
      keyed = primitive is StringType && !nullable && column.source is At(_)
    }
    column
  })
  guard keyed else { raise InvalidRestList(InvalidFields) }
  columns
}

///|
/// Admission takes the original definition and one named source. It prepares
/// request and response data only. It neither creates a Site nor authorizes a send.
pub fn admit_rest_list_definition(
  bytes : Bytes,
  resource? : String,
  derived~ : (String) -> ColumnProjection? = _ => None,
  external~ : Bool = false,
) -> Result[RestListDefinition, RestListDefinitionIssue] {
  try {
    let document = read_rest_list_document(bytes, external)
    let resource = match resource {
      Some(name) => name
      None => {
        guard @decode.object_length(document.sources) is Some(1) &&
          @decode.field_at(document.sources, 0) is Some((name, _)) else {
          raise InvalidRestList(InvalidResource)
        }
        name
      }
    }
    guard @decode.open_object(document.sources) is Ok(sources) else {
      raise InvalidRestList(InvalidResource)
    }
    Ok(
      read_rest_list_source(
        document,
        resource,
        rest_definition_required(sources, resource, InvalidResource),
        derived,
      ),
    )
  } catch {
    InvalidRestList(issue) => Err(issue)
  }
}

///|
/// Admit every source of an external definition before it can be installed.
pub fn admit_external_rest_list_definitions(
  bytes : Bytes,
) -> Result[Array[RestListDefinition], RestListDefinitionIssue] {
  try {
    let document = read_rest_list_document(bytes, true)
    guard @decode.object_length(document.sources) is Some(count) && count > 0 else {
      raise InvalidRestList(InvalidResource)
    }
    let definitions = []
    for index in 0..<count {
      guard @decode.field_at(document.sources, index) is Some((name, source)) else {
        raise InvalidRestList(InvalidResource)
      }
      definitions.push(read_rest_list_source(document, name, source, _ => None))
    }
    Ok(definitions)
  } catch {
    InvalidRestList(issue) => Err(issue)
  }
}

///|
fn read_rest_list_document(
  bytes : Bytes,
  external : Bool,
) -> RestListDocument raise InvalidRestList {
  let max_bytes = 65536
  let max_nodes = 4096
  let max_depth = 32
  guard @source.parse_json_bytes_preserving(bytes, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(document) &&
    @decode.admit(document, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(root) &&
    @decode.closed_object(
      root,
      if external {
        [
          "version", "id", "origin", "auth", "sources", "connection", "transform",
        ]
      } else {
        ["version", "id", "origin", "auth", "sources", "connection"]
      },
    )
    is Ok(root) else {
    raise InvalidRestList(InvalidDocument)
  }
  guard rest_definition_text(root, "version", InvalidConnector) ==
    "actql-rest-connector/0.1" &&
    @decode.closed_object(
      rest_definition_required(root, "auth", InvalidConnector),
      ["kind"],
    )
    is Ok(auth) &&
    rest_definition_text(auth, "kind", InvalidConnector) == "bearer" else {
    raise InvalidRestList(InvalidConnector)
  }
  let connector = rest_definition_text(root, "id", InvalidConnector)
  let origin = rest_definition_text(root, "origin", InvalidConnector)
  guard @http.rest_get_parameter_valid(connector) &&
    @http.rest_https_origin_valid(origin) else {
    raise InvalidRestList(InvalidConnector)
  }
  if @decode.lookup(root, "connection") is Some(connection) {
    guard @decode.open_object(connection) is Ok(_) else {
      raise InvalidRestList(InvalidConnector)
    }
  }
  let transform = match @decode.lookup(root, "transform") {
    None => None
    Some(value) => {
      guard @decode.text(value) is Ok(path) && valid_rest_transform_path(path) else {
        raise InvalidRestList(InvalidConnector)
      }
      Some(path)
    }
  }
  let sources = rest_definition_required(root, "sources", InvalidResource)
  if transform is Some(_) &&
    @decode.object_length(sources) is Some(count) &&
    count > 1 {
    raise InvalidRestList(TransformRequiresSingleSource)
  }
  { connector, origin, transform, sources, }
}

///|
fn read_rest_list_source(
  document : RestListDocument,
  resource : String,
  raw_source : @decode.Cursor,
  derived : (String) -> ColumnProjection?,
) -> RestListDefinition raise InvalidRestList {
  guard @http.rest_get_parameter_valid(resource) &&
    @decode.closed_object(raw_source, [
      "read", "pagination", "fields", "operation", "uniqueKey", "resourceKind",
    ])
    is Ok(source) else {
    raise InvalidRestList(InvalidResource)
  }
  let operation = match @decode.lookup(source, "operation") {
    None => "\{document.connector}:\{resource}:list"
    Some(_) => rest_definition_text(source, "operation", InvalidResource)
  }
  let (rows_at, cursor, cursor_arg, page_limit) = rest_definition_pagination(
    rest_definition_required(source, "pagination", InvalidPagination),
  )
  let (request, version_header) = rest_definition_get(
    rest_definition_required(source, "read", InvalidRequest),
    operation,
    cursor_arg,
  )
  let key = rest_definition_text(source, "uniqueKey", InvalidFields)
  let resource_kind = match @decode.lookup(source, "resourceKind") {
    None => resource
    Some(_) => rest_definition_text(source, "resourceKind", InvalidResource)
  }
  guard @http.rest_get_parameter_valid(resource_kind) else {
    raise InvalidRestList(InvalidResource)
  }
  let columns = rest_definition_columns(
    rest_definition_required(source, "fields", InvalidFields),
    key,
    derived,
  )
  {
    connector: document.connector,
    origin: document.origin,
    resource_kind,
    page_limit,
    version_header,
    transform: document.transform,
    list: {
      resource,
      request,
      rows_at,
      cursor,
      columns,
      unique_key: Some(key),
      errors: {},
      envelope_fields: None,
      check_page: None,
      check_row: None,
    },
  }
}
