///|
/// A selected, Common-admitted schema bound to the same metadata observation.
/// This is not a Job, SQL text, Source receipt, credential or write permission.
pub struct ReadProjection {
  priv original : TableDescription
  priv fields : Array[String]
  priv schema_wire : String
  priv schema_cid : String
  priv filter : String?
  priv ordered_statement : String?
}

///|
pub fn prepare_read_projection(
  original : TableDescription,
  selected : Array[String],
  limits : DescriptionLimits,
) -> Result[ReadProjection, DescriptionIssue] {
  if !valid_limits(limits) {
    return Err(InvalidLimits)
  }
  if selected.is_empty() || selected.length() > limits.max_fields {
    return Err(InvalidSelection)
  }
  let names : Array[String] = []
  let contracts : Array[(String, @contract.Contract)] = []
  for name in selected {
    if names.contains(name) {
      return Err(DuplicateColumn(name))
    }
    let mut found = None
    for column in original.columns {
      if column.name == name {
        found = Some(column)
        break
      }
    }
    guard found is Some(column) else { return Err(UnknownColumn(name)) }
    guard column.contract is Some(contract) else {
      return Err(UnsupportedColumn(name, column.native_type))
    }
    names.push(name)
    contracts.push((name, contract))
  }
  let root = match
    @contract.object_contract(
      contracts,
      nullable=false,
      max_fields=limits.max_fields,
      max_name_bytes=limits.max_name_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidContract(""))
  }
  guard root.shape is @contract.Object(fields) else {
    return Err(InvalidContract(""))
  }
  try {
    let writer = @encode.writer(
      limits.max_schema_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    @encode.begin_ordered_object(writer)
    for index in 0..<@contract.field_count(fields) {
      let field = @contract.field_at(fields, index).unwrap()
      @encode.ordered_key(writer, field.name)
      @contract.emit_checked(field.contract, writer)
    }
    @encode.end_object(writer)
    let schema_wire = @encode.finish(writer)
    Ok({
      original,
      fields: names,
      schema_wire,
      schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
      filter: None,
      ordered_statement: None,
    })
  } catch {
    _ => Err(DescriptionLimit)
  }
}

///|
pub fn prefilter_read_projection(
  projection : ReadProjection,
  expression : @lower.Expression,
  max_bytes : Int32,
) -> Result[
  (ReadProjection, @environment.PushdownDecision),
  @environment.PushdownResidualReason,
] {
  guard @lower.render_source_sql_filter(
      expression, quoted_query_identifier, max_bytes,
    )
    is Some(filter) else {
    return Err(SemanticMismatch)
  }
  Ok(({ ..projection, filter: Some(filter), }, Prefilter))
}

///|
pub fn read_projection_matches_description(
  value : ReadProjection,
  original : TableDescription,
) -> Bool {
  physical_equal(value.original, original)
}

///|
pub fn read_projection_fields(value : ReadProjection) -> Array[String] {
  value.fields.copy()
}

///|
pub fn read_projection_column_contract(
  value : ReadProjection,
  name : String,
) -> @contract.Contract? {
  value.original.columns
  .iter()
  .find_first(column => column.name == name)
  .bind(column => column.contract)
}

///|
pub fn read_projection_schema(value : ReadProjection) -> (String, String) {
  (value.schema_wire, value.schema_cid)
}

///|
pub fn read_declaration_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
) -> @rows.RowDeclarationLimits {
  { max_bytes, max_nodes, max_depth, max_views: 1, max_fields, }
}

///|
/// The existing Common declaration issuer validates and emits Catalog/Source
/// evidence. Unenforced provider key declarations never become uniqueness facts.
pub fn generate_read_declaration(
  value : ReadProjection,
  resource : String,
  connector_id : String,
  connector_revision : String,
  limits : @rows.RowDeclarationLimits,
  key_facts~ : String? = None,
) -> Result[@rows.RowDeclaration, @rows.RowHostIssue] {
  @rows.generate_relation_row_declaration(
    connector_id,
    "bigquery",
    connector_revision,
    [
      {
        resource,
        resource_kind: "relation",
        schema_wire: value.schema_wire,
        schema_cid: value.schema_cid,
        request_schema_wire: None,
        facts_wire: key_facts,
        acquisition_wire: None,
      },
    ],
    limits,
    pushdown=Some([
      @environment.source_sql_ordered_operations(key_facts is Some(_)),
    ]),
  )
}

///|
pub fn bigquery_ordered_sql_dialect(
  value : ReadProjection,
) -> @environment.OrderedSqlDialect {
  {
    identifier: quoted_query_identifier,
    witness_projection: (name, _) => name,
    field_projection: (name, contract) => {
      let physical = match contract.shape {
        @contract.Signed64 => "INT64"
        @contract.Boolean => "BOOL"
        _ => return Err(())
      }
      Ok((Some("TYPEOF(" + name + ") <> '" + physical + "'"), name))
    },
    comparable: name => {
      read_projection_column_contract(value, name)
      is Some({ shape: @contract.Signed64, .. })
    },
  }
}

///|
/// The additional columns decode the actual statement result only. The
/// adopted Source declaration and its original columns remain untouched.
pub fn bigquery_ordered_projection(
  value : ReadProjection,
  ordered : @environment.OrderedSqlProjection,
  witness : Array[(String, @contract.Contract)],
) -> ReadProjection? {
  guard value.filter is None &&
    value.ordered_statement is None &&
    value.original.native_type == "TABLE" &&
    ordered.original_statement == read_projection_statement(value) else {
    return None
  }
  prepare_bigquery_ordered_response(value, ordered.statement, witness)
}

///|
fn prepare_bigquery_ordered_response(
  value : ReadProjection,
  statement : String,
  witness : Array[(String, @contract.Contract)],
) -> ReadProjection? {
  let columns = value.original.columns.copy()
  let fields = value.fields.copy()
  for (name, contract) in witness {
    let native_type = match contract.shape {
      @contract.Signed64 => "INT64"
      @contract.Boolean => "BOOL"
      _ => return None
    }
    guard !fields.contains(name) else { return None }
    fields.push(name)
    columns.push({
      name,
      native_type,
      mode: "NULLABLE",
      precision: None,
      scale: None,
      max_length: None,
      collation: None,
      children: [],
      contract: Some(contract),
    })
  }
  Some({
    ..value,
    original: { ..value.original, columns, },
    fields,
    ordered_statement: Some(statement),
  })
}
