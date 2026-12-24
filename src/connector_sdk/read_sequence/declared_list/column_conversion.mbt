///|
/// The split only creates strings after the exact expanded row charge fits.
fn split_text_cell(
  column : Column,
  cursor : @decode.Cursor,
  separator : String,
  original_body_bytes : Int32,
  limits : @admitted.Limits,
  allow_empty~ : Bool,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard !separator.is_empty() &&
    @scalar.admit_utf8_length(separator, 2147483647) is Ok(separator_bytes) &&
    column.contract.shape is @contract.Array(item, max_items~) &&
    item.shape is @contract.Text(_) &&
    @decode.text(cursor) is Ok(text) &&
    @scalar.admit_utf8_length(text, original_body_bytes) is Ok(source_bytes) else {
    return Err(InvalidCell(column.name))
  }
  let mut count = 0
  if !text.is_empty() {
    for part in text.split(separator) {
      if !allow_empty && part.is_empty() {
        return Err(InvalidCell(column.name))
      }
      if count >= limits.max_nodes - 1 {
        return Err(BudgetExceeded)
      }
      count += 1
    }
  }
  let text_bytes = source_bytes - Int32::max(count - 1, 0) * separator_bytes
  if limits.max_nodes < 1 ||
    (count > 0 && limits.max_depth < 1) ||
    text_bytes > limits.max_text_bytes {
    return Err(BudgetExceeded)
  }
  if max_items is Some(limit) && count.to_int64() > limit {
    return Err(InvalidCell(column.name))
  }
  let values = @admitted.prepare_array_value(count).unwrap()
  if count > 0 {
    for part in text.split(separator) {
      let value = @admitted.text_value(part.to_owned(), text_bytes).unwrap()
      ignore(@admitted.append_array_item(values, value))
    }
  }
  let value = @admitted.finish_array_value(values).unwrap()
  match @admitted.recheck_runtime_value_usage(value, column.contract, limits) {
    Some(checked) => Ok(checked)
    None => Err(InvalidCell(column.name))
  }
}

///|
fn missing_column_cell(
  column : Column,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard @admitted.checked_null_value(column.contract) is Some(value) else {
    return Err(InvalidCell(column.name))
  }
  guard limits.max_nodes >= 1 else { return Err(BudgetExceeded) }
  Ok((value, 1, 0))
}

///|
fn read_relative_cell(
  column : Column,
  row : RowInput,
  cursor : @decode.Cursor,
  limits : @admitted.Limits,
  wire : ListWireProjectionBudget,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  if original_column_path(column.source) is Some([]) || @decode.is_null(cursor) {
    return read_cell_at(column, { ..row, cursor, }, cursor, limits, wire)
  }
  guard @decode.open_object(cursor) is Ok(object) else {
    return Err(InvalidCell(column.name))
  }
  read_cell(column, { ..row, cursor, object, }, limits, wire)
}

///|
fn read_admitted_cell(
  column : Column,
  cursor : @decode.Cursor,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  @admitted.admit_usage(column.contract, cursor, limits).map_err(issue => {
    match issue {
      ValueIssue(BudgetExceeded, ..) => BudgetExceeded
      _ => InvalidCell(column.name)
    }
  })
}

///|
fn read_number_token_decimal(
  column : Column,
  row : RowInput,
  cursor : @decode.Cursor,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  read_decimal_lexeme(column, limits, () => {
    guard @decode.finite_number(cursor) is Ok(_) &&
      original_token(row, cursor) is Some(token) else {
      return Err(InvalidCell(column.name))
    }
    let lexeme = @utf8.decode(token) catch {
      _ => return Err(InvalidCell(column.name))
    }
    Ok((lexeme, token.length()))
  })
}

///|
fn read_decimal_lexeme(
  column : Column,
  limits : @admitted.Limits,
  input : () -> Result[(String, Int32), ListIssue],
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard limits.max_nodes >= 1 else { return Err(BudgetExceeded) }
  guard column.contract.shape is @contract.Decimal(precision~, scale~) else {
    return Err(InvalidCell(column.name))
  }
  let (lexeme, max_input_units) = match input() {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let text = match
    @admitted.normalize_decimal_text(lexeme, precision, scale, max_input_units) {
    Ok(value) => value
    Err(OutOfRange) => return Err(DecimalOutOfRange(column.name))
    Err(BeyondScale) => return Err(DecimalBeyondScale(column.name))
    Err(_) => return Err(InvalidCell(column.name))
  }
  let text_bytes = text.length()
  guard text_bytes <= limits.max_text_bytes else { return Err(BudgetExceeded) }
  guard @admitted.checked_decimal_wire_value(text, column.contract)
    is Some(value) else {
    return Err(InvalidCell(column.name))
  }
  Ok((value, 1, text_bytes))
}

///|
fn read_scalar_text(
  column : Column,
  cursor : @decode.Cursor,
  projection : ScalarTextProjection,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard @decode.text(cursor) is Ok(original) else {
    return Err(InvalidCell(column.name))
  }
  if original.is_empty() {
    return missing_column_cell(column, limits)
  }
  guard limits.max_nodes >= 1 else { return Err(BudgetExceeded) }
  match projection {
    Text => read_admitted_cell(column, cursor, limits)
    BooleanToken =>
      match original {
        "true" | "false" =>
          match
            @admitted.recheck_runtime_value_usage(
              @admitted.boolean_value(original == "true"),
              column.contract,
              limits,
            ) {
            Some(checked) => Ok(checked)
            None => Err(InvalidCell(column.name))
          }
        _ => Err(InvalidCell(column.name))
      }
    Temporal(project) => read_temporal_text(column, original, project, limits)
  }
}

///|
/// Admit canonical date and timestamp representations on the same row budget.
fn read_temporal_text(
  column : Column,
  original : String,
  project : (String) -> String?,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  let width = match column.contract.shape {
    @contract.Date => 10
    @contract.Timestamp => 24
    _ => return Err(InvalidCell(column.name))
  }
  guard limits.max_nodes >= 1 && limits.max_text_bytes >= width else {
    return Err(BudgetExceeded)
  }
  guard project(original) is Some(text) else {
    return Err(InvalidCell(column.name))
  }
  let checked = match column.contract.shape {
    @contract.Date => @admitted.checked_date_conversion(text, column.contract)
    _ => @admitted.checked_timestamp_conversion(text, column.contract)
  }
  match checked {
    Some(value) => Ok((value, 1, width))
    None => Err(InvalidCell(column.name))
  }
}

///|
fn read_timestamp_text(
  column : Column,
  cursor : @decode.Cursor,
  project : (String) -> String?,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard column.contract.shape is @contract.Timestamp &&
    @decode.text(cursor) is Ok(original) else {
    return Err(InvalidCell(column.name))
  }
  read_temporal_text(column, original, project, limits)
}

///|
fn original_column_path(source : ColumnSource) -> Array[String]? {
  match source {
    At(path)
    | SplitText(path, ..)
    | SplitNonemptyText(path, ..)
    | ScalarText(path, _)
    | NumberTokenDecimal(path)
    | DecimalText(path)
    | TimestampText(path, ..)
    | DateText(path, ..)
    | ObjectText(path, ..)
    | ObjectFields(path, _)
    | ObjectProjection(path, _)
    | ArrayElements(path, _)
    | KeyedArrayElements(path, _, _) => Some(path)
    TaggedValue(wire, _) => Some(wire.path)
    Derived(_) => None
  }
}

///|
fn read_object_fields(
  column : Column,
  row : RowInput,
  cursor : @decode.Cursor,
  sources : Map[String, ColumnSource],
  limits : @admitted.Limits,
  wire : ListWireProjectionBudget,
  closed~ : Bool,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard column.contract.shape is @contract.Object(fields) &&
    @decode.open_object(cursor) is Ok(object) else {
    return Err(InvalidCell(column.name))
  }
  let count = @contract.field_count(fields)
  let name_bytes = @contract.field_name_bytes(fields)
  if limits.max_depth < 1 ||
    limits.max_nodes <= count ||
    limits.max_text_bytes < name_bytes {
    return Err(BudgetExceeded)
  }
  guard sources.length() == count else { return Err(InvalidCell(column.name)) }
  let names : Array[String] = []
  let selected : Array[(Column, Array[String], @decode.Cursor)] = []
  for index in 0..<count {
    let field = @contract.field_at(fields, index).unwrap()
    guard sources.get(field.name) is Some(source) &&
      original_column_path(source) is Some(path) &&
      !path.is_empty() &&
      !selected.iter().any(entry => entry.1 == path) &&
      at_path(object, path[:]) is Ok(Some(original)) else {
      return Err(InvalidCell(column.name))
    }
    if !names.contains(path[0]) {
      names.push(path[0])
    }
    selected.push(
      ({ name: field.name, contract: field.contract, source, }, path, original),
    )
  }
  guard !closed || @decode.object_has_only_fields(object, names) else {
    return Err(InvalidCell(column.name))
  }
  let original = { ..row, object, cursor, }
  let children = []
  let mut nodes = 1
  let mut text = name_bytes
  for (field, _, input) in selected {
    match
      read_cell_at(
        field,
        original,
        input,
        {
          max_nodes: limits.max_nodes - nodes,
          max_depth: limits.max_depth - 1,
          max_text_bytes: limits.max_text_bytes - text,
        },
        wire,
      ) {
      Ok((value, used_nodes, used_text)) => {
        nodes += used_nodes
        text += used_text
        children.push(value)
      }
      Err(issue) => return Err(issue)
    }
  }
  guard @admitted.checked_contract_object_value(column.contract, children)
    is Some(value) else {
    return Err(InvalidCell(column.name))
  }
  Ok((value, nodes, text))
}

///|
fn read_array_elements(
  column : Column,
  row : RowInput,
  cursor : @decode.Cursor,
  source : ColumnSource,
  limits : @admitted.Limits,
  wire : ListWireProjectionBudget,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  guard column.contract.shape is @contract.Array(item, max_items~) &&
    @decode.array_length(cursor) is Some(count) else {
    return Err(InvalidCell(column.name))
  }
  if max_items is Some(limit) && count.to_int64() > limit {
    return Err(InvalidCell(column.name))
  }
  if limits.max_nodes <= count || (count > 0 && limits.max_depth < 1) {
    return Err(BudgetExceeded)
  }
  let keyed = match column.source {
    KeyedArrayElements(_, _, spec) => {
      guard wire.charge_array_items(count) else { return Err(BudgetExceeded) }
      let seen : Map[String, Bool] = Map([])
      Some((spec, seen))
    }
    _ => None
  }
  let child : Column = { name: column.name, contract: item, source, }
  let children = []
  let mut nodes = 1
  let mut text = 0
  for index in 0..<count {
    let value = @decode.element_at(cursor, index).unwrap()
    if keyed is Some((spec, seen)) {
      guard @decode.open_object(value) is Ok(object) &&
        @decode.nonempty_text_field(object, spec.field) is Some(id) &&
        (spec.accepts)(id) &&
        @decode.lookup(object, spec.members_field) is Some(members) &&
        @decode.object_length(members) == Some(spec.members_count) else {
        return Err(InvalidCell(column.name))
      }
      if seen.contains(id) {
        return Err(InvalidCell(column.name))
      }
      seen[id] = true
    }
    let remaining : @admitted.Limits = {
      max_nodes: limits.max_nodes - nodes,
      max_depth: limits.max_depth - 1,
      max_text_bytes: limits.max_text_bytes - text,
    }
    let converted = read_relative_cell(child, row, value, remaining, wire)
    match converted {
      Ok((checked, used_nodes, used_text)) => {
        children.push(checked)
        nodes += used_nodes
        text += used_text
      }
      Err(issue) => return Err(issue)
    }
  }
  guard @admitted.checked_contract_array_value(column.contract, children[:])
    is Some(value) else {
    return Err(InvalidCell(column.name))
  }
  Ok((value, nodes, text))
}
