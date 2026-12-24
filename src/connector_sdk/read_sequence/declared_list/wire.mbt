///|
pub fn[B] schema_wire(
  spec : ListSpec[B],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let fields = match
    @contract.object_contract(
      spec.columns.map(column => (column.name, column.contract)),
      nullable=false,
      max_fields=spec.columns.length(),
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
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let selected = match select_columns(page.columns[:], names) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let writer = @encode.writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(BudgetExceeded)
  }
  try {
    @encode.begin_array(writer)
    for row in page.rows {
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
  let query = []
  if !request.size_first {
    query.append(request.fixed)
  }
  if request.size_arg is Some(parameter) {
    query.push((parameter, size.to_string()))
  }
  if request.size_first {
    query.append(request.fixed)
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
pub fn checked_page_metadata(
  page : Page,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, String?), ListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let writer = @encode.measuring_writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(BudgetExceeded)
  }
  let count = row_count(page)
  try {
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "nextCursor")
    match page.next_cursor {
      Some(cursor) => @encode.string_value(writer, cursor)
      None => @encode.null_value(writer)
    }
    @encode.ordered_key(writer, "rowCount")
    @encode.number_value(writer, count.to_double())
    @encode.end_object(writer)
    ignore(@encode.finish_measurement(writer))
    Ok((count, page.next_cursor))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(BudgetExceeded)
    }
  }
}
