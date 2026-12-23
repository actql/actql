///|
pub(all) struct CalendarListLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_rows : Int32
  max_cursor_units : Int32
  max_value_nodes : Int32
  max_value_text_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum CalendarListIssue {
  InvalidLimits
  BudgetExceeded
  InvalidResponse
  InvalidCursor
  InvalidSelection(String)
  DuplicateCalendar(String)
  InvalidCell(String)
}

///|
// A bounded observation in the Calendar runtime, not a Source receipt or a
// capability inferred from accessRole. Keep original body identity for custody.
pub struct CalendarListPage {
  response_sha256 : String
  next_page_token : String?
  priv rows : Array[Array[@admitted.CheckedValue]]
  priv keys : Array[String]
}

///|
pub fn calendar_list_request() -> @list.RequestSpec {
  declared_calendar_list().request
}

///|
pub fn calendar_list_column_names() -> Array[String] {
  @list.column_names(declared_calendar_list())
}

///|
fn calendar_list_limits_valid(limits : CalendarListLimits) -> Bool {
  limits.max_bytes > 0 &&
  limits.max_nodes > 0 &&
  limits.max_depth > 0 &&
  limits.max_rows > 0 &&
  limits.max_cursor_units > 0 &&
  limits.max_value_nodes > 0 &&
  limits.max_value_text_bytes > 0
}

///|
pub fn project_calendar_list(
  bytes : Bytes,
  limits : CalendarListLimits,
) -> Result[CalendarListPage, CalendarListIssue] {
  decode_calendar_list_page(bytes, limits).bind(page => {
    let seen = Set([])
    for key in page.keys {
      if seen.contains(key) {
        return Err(DuplicateCalendar(key))
      }
      seen.insert(key)
    }
    Ok(page)
  })
}

///|
/// Decode one provider response. The caller owns key uniqueness across pages.
pub fn decode_calendar_list_page(
  bytes : Bytes,
  limits : CalendarListLimits,
) -> Result[CalendarListPage, CalendarListIssue] {
  if !calendar_list_limits_valid(limits) {
    return Err(InvalidLimits)
  }
  if bytes.length() > limits.max_bytes {
    return Err(BudgetExceeded)
  }
  let parsed = match
    @source.parse_json_bytes(bytes, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        match issue.issue {
          InputLimit | NodeLimit | DepthLimit => BudgetExceeded
          _ => InvalidResponse
        },
      )
  }
  let cursor = match
    @decode.admit(parsed, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(BudgetExceeded)
  }
  guard @decode.open_object(cursor) is Ok(root) &&
    @decode.lookup(root, "kind") is Some(kind) &&
    @decode.text(kind) is Ok("calendar#calendarList") else {
    return Err(InvalidResponse)
  }
  let spec = declared_calendar_list()
  guard spec.cursor is TokenAt([token_key]) && spec.rows_at is [rows_key] else {
    return Err(InvalidResponse)
  }
  let next_page_token = match @decode.field(root, token_key) {
    Missing => None
    ExplicitNull => return Err(InvalidCursor)
    Present(value) => {
      guard @decode.text(value) is Ok(token) &&
        !token.is_empty() &&
        token.length() <= limits.max_cursor_units else {
        return Err(InvalidCursor)
      }
      Some(token)
    }
  }
  let list = match @decode.field(root, rows_key) {
    Missing =>
      return Ok({
        response_sha256: @sha.hex(bytes),
        next_page_token,
        rows: [],
        keys: [],
      })
    ExplicitNull => return Err(InvalidResponse)
    Present(value) => value
  }
  guard @decode.array_length(list) is Some(count) else {
    return Err(InvalidResponse)
  }
  if count > limits.max_rows {
    return Err(BudgetExceeded)
  }
  let rows = []
  let keys = []
  let mut nodes = limits.max_value_nodes
  let mut text_bytes = limits.max_value_text_bytes
  for index in 0..<count {
    guard @decode.open_object(@decode.element_at(list, index).unwrap())
      is Ok(row) else {
      return Err(InvalidResponse)
    }
    // The physical request excludes deleted entries. Do not turn a tombstone
    // into a current calendar or silently filter it before key validation.
    match @decode.field(row, "deleted") {
      Missing => ()
      Present(value) if @decode.boolean(value) is Ok(false) => ()
      _ => return Err(InvalidResponse)
    }
    let values = []
    for column in spec.columns {
      let name = column.name
      guard column.source is At([native_name]) &&
        @decode.lookup(row, native_name) is Some(value) &&
        @decode.text(value) is Ok(text) else {
        return Err(InvalidCell(name))
      }
      if spec.unique_key == Some(name) {
        if text.is_empty() {
          return Err(InvalidCell(name))
        }
        keys.push(text)
      }
      // All declared fields are checked before any selected projection. No
      // schema inference, provider type table or permission comes from values.
      let (checked, used_nodes, used_text) = match
        @admitted.admit_usage(column.contract, value, {
          max_nodes: nodes,
          max_depth: limits.max_depth,
          max_text_bytes: text_bytes,
        }) {
        Ok(value) => value
        Err(@admitted.ValueIssue(@admitted.BudgetExceeded, ..)) =>
          return Err(BudgetExceeded)
        Err(_) => return Err(InvalidCell(name))
      }
      nodes -= used_nodes
      text_bytes -= used_text
      values.push(checked)
    }
    rows.push(values)
  }
  Ok({ response_sha256: @sha.hex(bytes), next_page_token, rows, keys, })
}

///|
pub fn calendar_list_row_count(page : CalendarListPage) -> Int32 {
  page.rows.length()
}

///|
// Source key observation is independent of requested columns. The physical
// sequencer also rejects repeated original keys across response pages.
pub fn calendar_list_ids(page : CalendarListPage) -> Array[String] {
  page.keys.copy()
}

///|
pub fn calendar_list_rows_wire(
  page : CalendarListPage,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, CalendarListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let columns = calendar_list_column_names()
  let selected = match @list.select_columns(columns[:], names[:]) {
    Ok(value) => value
    Err(InvalidSelection(name)) => return Err(InvalidSelection(name))
    Err(_) => return Err(InvalidResponse)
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
pub fn calendar_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, CalendarListIssue] {
  @list.schema_wire(declared_calendar_list(), max_bytes, max_nodes, max_depth).map_err(issue => {
      match issue {
        InvalidLimits => InvalidLimits
        BudgetExceeded => BudgetExceeded
        _ => InvalidResponse
      }
    },
  )
}

///|
pub fn calendar_list_facts_wire() -> String {
  @list.facts_wire(declared_calendar_list())
}
