///|
/// The split only creates strings after the exact expanded row charge fits.
fn split_text_cell(
  column : Column,
  cursor : @decode.Cursor,
  separator : String,
  original_body_bytes : Int32,
  limits : @admitted.Limits,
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
    for _ in text.split(separator) {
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
fn read_converted_cell(
  column : Column,
  row : RowInput,
  path : Array[String],
  limits : @admitted.Limits,
  convert : (@decode.Cursor) -> Result[
    (@admitted.CheckedValue, Int32, Int32),
    ListIssue,
  ],
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  match at_path(row.object, path[:]) {
    Err(InvalidParent(name)) => Err(InvalidCell(name))
    Ok(None) | Err(NullParent) => missing_column_cell(column, limits)
    Ok(Some(cursor)) if @decode.is_null(cursor) =>
      read_explicit_null(column, cursor, limits)
    Ok(Some(cursor)) => convert(cursor)
  }
}

///|
fn read_explicit_null(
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
/// The provider chooses which original spelling to convert. The checked
/// UTC Timestamp has one node and exactly 24 ASCII bytes, reserved first.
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
  guard limits.max_nodes >= 1 && limits.max_text_bytes >= 24 else {
    return Err(BudgetExceeded)
  }
  guard project(original) is Some(text) &&
    @admitted.checked_timestamp_conversion(text, column.contract) is Some(value) else {
    return Err(InvalidCell(column.name))
  }
  Ok((value, 1, 24))
}

///|
fn original_object_member(source : ColumnSource) -> String? {
  match source {
    At([name])
    | SplitText([name], ..)
    | NumberTokenDecimal([name])
    | DecimalText([name])
    | TimestampText([name], ..)
    | ObjectFields([name], _) => Some(name)
    _ => None
  }
}

///|
fn read_object_fields(
  column : Column,
  row : RowInput,
  cursor : @decode.Cursor,
  sources : Map[String, ColumnSource],
  limits : @admitted.Limits,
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
  let selected : Array[Column] = []
  for index in 0..<count {
    let field = @contract.field_at(fields, index).unwrap()
    guard sources.get(field.name) is Some(source) &&
      original_object_member(source) is Some(original) &&
      @decode.lookup(object, original) is Some(_) &&
      !names.contains(original) else {
      return Err(InvalidCell(column.name))
    }
    names.push(original)
    selected.push({ name: field.name, contract: field.contract, source, })
  }
  guard @decode.object_has_only_fields(object, names) else {
    return Err(InvalidCell(column.name))
  }
  let original = { ..row, object, cursor, }
  let children = []
  let mut nodes = 1
  let mut text = name_bytes
  for field in selected {
    match
      read_cell(field, original, {
        max_nodes: limits.max_nodes - nodes,
        max_depth: limits.max_depth - 1,
        max_text_bytes: limits.max_text_bytes - text,
      }) {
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
