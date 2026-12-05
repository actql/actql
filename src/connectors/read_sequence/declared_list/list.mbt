///|
pub(all) struct RequestSpec {
  path : String
  operation : String
  fixed : Array[(String, String)]
  size_arg : String
  cursor_arg : String
}

///|
pub(all) enum ColumnSource {
  At(Array[String])
  Derived((RowInput) -> Result[@admitted.CheckedValue, ListIssue])
}

///|
pub(all) struct Column {
  name : String
  contract : @contract.Contract
  source : ColumnSource
  text_limit : String?
}

///|
pub(all) enum CursorSpec {
  TokenAt(Array[String])
  FlaggedToken(flag_at~ : Array[String], token_at~ : Array[String])
}

///|
pub(all) struct ListSpec[B] {
  resource : String
  request : RequestSpec
  rows_at : Array[String]
  cursor : CursorSpec
  columns : Array[Column]
  unique_key : String?
  errors : Map[String, String]
  check_page : ((B, @decode.ObjectView) -> Result[Unit, ListIssue])?
  check_row : ((@decode.ObjectView) -> Result[Unit, ListIssue])?
}

///|
pub(all) struct DecodeLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_rows : Int32
  max_cursor_bytes : Int32
  max_value_nodes : Int32
  max_value_text_bytes : Int32
  column_text_limits : Map[String, Int32]
}

///|
#derive(Eq, Debug)
pub(all) enum ListIssue {
  InvalidLimits
  BudgetExceeded
  InvalidResponse
  InvalidCursor
  InvalidSelection(String)
  DuplicateKey
  InvalidCell(String)
  ProviderError(String)
}

///|
// Providers decode their own envelope after bounded JSON admission. The page
// keeps the original response identity so dependent reads can bind to its rows.
pub struct PageInput {
  root : @decode.ObjectView
  priv bytes : Bytes
}

///|
pub struct RowInput {
  object : @decode.ObjectView
  priv cursor : @decode.Cursor
  priv bytes : Bytes
}

///|
// Return a slice of the admitted response only for tokens inside this row.
// Exact decimal spellings are available without exposing the provider payload.
pub fn original_token(row : RowInput, token : @decode.Cursor) -> BytesView? {
  let span = @decode.cursor_span(token)
  let enclosing = @decode.cursor_span(row.cursor)
  guard @decode.tree_index(row.cursor, token) is Some(_) &&
    span.start_byte >= enclosing.start_byte &&
    span.end_byte <= enclosing.end_byte &&
    span.end_byte > span.start_byte else {
    return None
  }
  Some(row.bytes[span.start_byte:span.end_byte])
}

///|
pub struct Page {
  response_sha256 : String
  next_cursor : String?
  priv columns : Array[String]
  priv rows : Array[Array[@admitted.CheckedValue]]
  priv keys : Array[String]
}

///|
pub fn admit_response(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PageInput, ListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if bytes.length() > max_bytes {
    return Err(BudgetExceeded)
  }
  let node = match
    @source.parse_json_bytes(bytes, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    }) {
    Ok(node) => node
    Err(issue) =>
      return Err(
        match issue.issue {
          InputLimit | NodeLimit | DepthLimit => BudgetExceeded
          _ => InvalidResponse
        },
      )
  }
  let cursor = match
    @decode.admit(node, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    }) {
    Ok(cursor) => cursor
    Err(issue) =>
      return Err(
        if issue.kind == @decode.BudgetExceeded {
          BudgetExceeded
        } else {
          InvalidResponse
        },
      )
  }
  @decode.open_object(cursor)
  .map(root => { root, bytes, })
  .map_err(_ => InvalidResponse)
}

///|
priv enum PathIssue {
  NullParent
  InvalidParent(String)
}

///|
fn at_path(
  root : @decode.ObjectView,
  path : ArrayView[String],
) -> Result[@decode.Cursor?, PathIssue] {
  let mut object = root
  for index, name in path {
    let value = @decode.lookup(object, name)
    if index == path.length() - 1 || value is None {
      return Ok(value)
    }
    let cursor = value.unwrap()
    if @decode.is_null(cursor) {
      return Err(NullParent)
    }
    match @decode.open_object(cursor) {
      Ok(next) => object = next
      Err(_) => return Err(InvalidParent(name))
    }
  }
  Ok(None)
}

///|
fn read_cursor(
  root : @decode.ObjectView,
  spec : CursorSpec,
  max_bytes : Int32,
) -> Result[String?, ListIssue] {
  let token = match spec {
    TokenAt(path) =>
      match at_path(root, path[:]) {
        Ok(None) => return Ok(None)
        Err(_) => return Err(InvalidCursor)
        Ok(Some(token)) if @decode.is_null(token) => return Ok(None)
        Ok(Some(token)) => token
      }
    FlaggedToken(flag_at~, token_at~) => {
      guard at_path(root, flag_at[:]) is Ok(Some(flag)) &&
        @decode.boolean(flag) is Ok(has_more) else {
        return Err(InvalidResponse)
      }
      guard at_path(root, token_at[:]) is Ok(Some(token)) else {
        return Err(InvalidCursor)
      }
      if !has_more {
        return if @decode.is_null(token) {
          Ok(None)
        } else {
          Err(InvalidCursor)
        }
      }
      token
    }
  }
  guard @decode.text(token) is Ok(text) else { return Err(InvalidCursor) }
  if text.is_empty() {
    return match spec {
      TokenAt(_) => Ok(None)
      FlaggedToken(..) => Err(InvalidCursor)
    }
  }
  @admitted.admit_usage(
    @contract.primitive(StringType, nullable=false),
    token,
    { max_nodes: 1, max_depth: 1, max_text_bytes: max_bytes, },
  )
  .map(_ => Some(text))
  .map_err(_ => BudgetExceeded)
}

///|
fn read_cell(
  column : Column,
  row : RowInput,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  match column.source {
    At(path) => {
      let cell = at_path(row.object, path[:])
      match cell {
        Err(InvalidParent(name)) => Err(InvalidCell(name))
        Ok(Some(cursor)) =>
          @admitted.admit_usage(column.contract, cursor, limits).map_err(issue => {
            match issue {
              @admitted.ValueIssue(@admitted.BudgetExceeded, ..) =>
                BudgetExceeded
              _ => InvalidCell(column.name)
            }
          })
        Ok(None) | Err(NullParent) => {
          guard @admitted.checked_null_value(column.contract) is Some(value) else {
            return Err(InvalidCell(column.name))
          }
          guard limits.max_nodes >= 1 else { return Err(BudgetExceeded) }
          Ok((value, 1, 0))
        }
      }
    }
    Derived(derive_value) =>
      derive_value(row).bind(value => {
        // Checked enumeration labels are declaration text. The row wire
        // budgets the label; charging it here would refuse existing pages.
        let label_bytes = match (value.value, value.contract.shape) {
          (@admitted.Text(text), @contract.Text({ enumeration: Some(_), .. })) =>
            @utf8.encode(text).length()
          _ => 0
        }
        let value_limits = {
          ..limits,
          max_text_bytes: @cmp.maximum(limits.max_text_bytes, label_bytes),
        }
        match
          @admitted.recheck_runtime_value_usage(
            value.value,
            column.contract,
            value_limits,
          ) {
          Some((_, nodes, text)) => Ok((value, nodes, text - label_bytes))
          None => Err(BudgetExceeded)
        }
      })
  }
}

///|
pub fn[B] read_page(
  spec : ListSpec[B],
  binding : B,
  input : PageInput,
  limits : DecodeLimits,
) -> Result[Page, ListIssue] {
  if limits.max_rows <= 0 ||
    limits.max_cursor_bytes <= 0 ||
    limits.max_value_nodes <= 0 ||
    limits.max_value_text_bytes <= 0 ||
    limits.max_depth <= 0 {
    return Err(InvalidLimits)
  }
  for _, limit in limits.column_text_limits {
    if limit <= 0 {
      return Err(InvalidLimits)
    }
  }
  guard at_path(input.root, spec.rows_at[:]) is Ok(Some(members)) &&
    @decode.array_length(members) is Some(count) else {
    return Err(InvalidResponse)
  }
  if count > limits.max_rows {
    return Err(BudgetExceeded)
  }
  let next_cursor = match
    read_cursor(input.root, spec.cursor, limits.max_cursor_bytes) {
    Ok(cursor) => cursor
    Err(issue) => return Err(issue)
  }
  if spec.check_page is Some(check) && check(binding, input.root) is Err(issue) {
    return Err(issue)
  }
  let rows = []
  let keys = []
  let seen : Map[String, Bool] = Map([])
  let mut nodes = limits.max_value_nodes
  let mut text_bytes = limits.max_value_text_bytes
  for index in 0..<count {
    let cursor = @decode.element_at(members, index).unwrap()
    guard @decode.open_object(cursor) is Ok(row) else {
      return Err(InvalidResponse)
    }
    if spec.check_row is Some(check) && check(row) is Err(issue) {
      return Err(issue)
    }
    let input_row = { object: row, cursor, bytes: input.bytes, }
    let values = []
    for column in spec.columns {
      let cell_text_bytes = match column.text_limit {
        None => text_bytes
        Some(name) => {
          guard limits.column_text_limits.get(name) is Some(limit) else {
            return Err(InvalidLimits)
          }
          text_bytes.min(limit)
        }
      }
      let (value, used_nodes, used_text) = match
        read_cell(column, input_row, {
          max_nodes: nodes,
          max_depth: limits.max_depth,
          max_text_bytes: cell_text_bytes,
        }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if spec.unique_key is Some(key) && column.name == key {
        guard value.value is @admitted.Text(id) && !id.is_empty() else {
          return Err(InvalidCell(column.name))
        }
        if seen.contains(id) {
          return Err(DuplicateKey)
        }
        seen[id] = true
        keys.push(id)
      }
      nodes -= used_nodes
      text_bytes -= used_text
      values.push(value)
    }
    rows.push(values)
  }
  Ok({
    response_sha256: @sha.hex(input.bytes),
    next_cursor,
    columns: column_names(spec),
    rows,
    keys,
  })
}

///|
pub fn[B] column_names(spec : ListSpec[B]) -> Array[String] {
  spec.columns.map(column => column.name)
}

///|
pub fn page_keys(page : Page) -> ArrayView[String] {
  page.keys[:]
}

///|
pub fn row_count(page : Page) -> Int32 {
  page.rows.length()
}

///|
pub fn accept_page(
  sequence : @read_sequence.ReadSequence,
  page : Page,
) -> @read_sequence.Step {
  sequence.accept_page(rows=row_count(page), next_cursor=page.next_cursor)
}
