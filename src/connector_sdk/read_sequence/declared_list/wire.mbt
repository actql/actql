///|
pub fn[B] schema_wire(
  spec : ListSpec[B],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ListIssue] {
  declared_schema_wire(
    spec.columns.map(column => (column.name, column.contract)),
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn declared_schema_wire(
  columns : Array[(String, @contract.Contract)],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let fields = match
    @contract.object_contract(
      columns,
      nullable=false,
      max_fields=columns.length(),
      max_name_bytes=max_bytes,
    ) {
    Ok({ shape: @contract.Object(fields), .. }) => fields
    Err(ConstructionLimit) => return Err(BudgetExceeded)
    _ => return Err(InvalidResponse)
  }
  let writer = @encode.writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(BudgetExceeded)
  }
  try {
    @encode.begin_ordered_object(writer)
    for index in 0..<@contract.field_count(fields) {
      let field = @contract.field_at(fields, index).unwrap()
      @encode.ordered_key(writer, field.name)
      @contract.emit_checked(field.contract, writer)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(BudgetExceeded)
    }
  }
}

///|
pub fn select_columns(
  columns : ArrayView[String],
  names : ArrayView[String],
) -> Result[Array[(String, Int32)], ListIssue] {
  let selected = []
  let seen : Map[String, Bool] = Map([])
  for name in names {
    guard !seen.contains(name) && columns.search(name) is Some(index) else {
      return Err(InvalidSelection(name))
    }
    seen[name] = true
    selected.push((name, index))
  }
  Ok(selected)
}

///|
pub fn rows_wire(
  page : Page,
  names : ArrayView[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ListIssue] {
  checked_rows_wire(
    page.columns[:],
    page.rows,
    names,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn checked_rows_wire(
  columns : ArrayView[String],
  rows : Array[Array[@admitted.CheckedValue]],
  names : ArrayView[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let selected = match select_columns(columns, names) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let writer = @encode.writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(BudgetExceeded)
  }
  try {
    @encode.begin_array(writer)
    for row in rows {
      @encode.begin_object(writer)
      for (name, index) in selected {
        @encode.key(writer, name)
        @admitted.emit_checked_wire_value(row[index], writer)
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(BudgetExceeded)
    }
  }
}

///|
pub fn[B] facts_wire(spec : ListSpec[B]) -> String {
  match spec.unique_key {
    Some(key) =>
      ({ "relation_keys": { "candidate_keys": [[Json(key)]] } } : Json).stringify()
    None => "{}"
  }
}

///|
pub fn request_query(
  request : RequestSpec,
  size : Int32,
  cursor : String?,
) -> Array[(String, String)] {
  let query = request.fixed.copy()
  if request.size_arg is Some(parameter) {
    query.push((parameter, size.to_string()))
  }
  if request.cursor_arg is Some(parameter) && cursor is Some(cursor) {
    query.push((parameter, cursor))
  }
  query
}

///|
pub fn[B] public_failure(
  spec : ListSpec[B],
  issue : ListIssue,
  fallback : String,
) -> (String, ListIssue) {
  match issue {
    ProviderError(code) =>
      match spec.errors.get(code) {
        Some(public_code) => (public_code, issue)
        None => (fallback, InvalidResponse)
      }
    _ => (fallback, issue)
  }
}

///|
pub fn projected_row_wire(
  columns : Array[(String, @contract.Contract)],
  values : Array[@admitted.Value],
  names : ArrayView[String],
  limits : @admitted.Limits,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ListIssue] {
  guard values.length() == columns.length() else { return Err(InvalidResponse) }
  let checked = []
  let mut remaining = limits
  for index, column in columns {
    guard @admitted.recheck_runtime_value_usage(
        values[index],
        column.1,
        remaining,
      )
      is Some((value, nodes, text)) else {
      return Err(BudgetExceeded)
    }
    remaining = {
      ..remaining,
      max_nodes: remaining.max_nodes - nodes,
      max_text_bytes: remaining.max_text_bytes - text,
    }
    checked.push(value)
  }
  let column_names = columns.map(column => column.0)
  checked_rows_wire(
    column_names[:],
    [checked],
    names,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn read_followup_response(
  body : Bytes,
  limits : DecodeLimits,
  key_field : String,
  key : String,
) -> Result[@decode.ObjectView, ListIssue] {
  admit_response(body, limits.max_bytes, limits.max_nodes, limits.max_depth).bind(input => {
      guard @decode.nonempty_text_field(input.root, key_field) is Some(actual) &&
        actual == key else {
        return Err(InvalidCell(key_field))
      }
      Ok(input.root)
    },
  )
}
