///|
pub(all) struct RequestSpec {
  path : String
  operation : String
  fixed : Array[(String, String)]
  size_arg : String?
  cursor_arg : String?
}

///|
pub(all) enum ScalarTextProjection {
  Text
  BooleanToken
  Temporal((String) -> String?)
}

///|
pub(all) enum ColumnSource {
  At(Array[String])
  SplitText(Array[String], separator~ : String)
  SplitNonemptyText(Array[String], separator~ : String)
  ScalarText(Array[String], ScalarTextProjection)
  NumberTokenDecimal(Array[String])
  DecimalText(Array[String])
  TimestampText(Array[String], project~ : (String) -> String?)
  DateText(Array[String], project~ : (String) -> String?)
  ObjectText(Array[String], field~ : String, companion~ : String)
  ObjectFields(Array[String], Map[String, ColumnSource])
  ObjectProjection(Array[String], Map[String, ColumnSource])
  ArrayElements(Array[String], ColumnSource)
  TaggedValue(TaggedListValue, ColumnSource)
  KeyedArrayElements(Array[String], ColumnSource, ListArrayKey)
  Derived(ColumnProjection)
}

///|
pub(all) struct Column {
  name : String
  contract : @contract.Contract
  source : ColumnSource
}

///|
pub type ColumnProjection = (RowInput, @contract.Contract) -> Result[
  @admitted.CheckedValue,
  ListIssue,
]

///|
pub type RowCheck = (@decode.ObjectView) -> Result[Unit, ListIssue]

///|
pub fn column(
  name : String,
  primitive : @contract.Primitive,
  path : Array[String],
  nullable~ : Bool = true,
) -> Column {
  {
    name,
    contract: @contract.primitive(primitive, nullable~),
    source: At(path),
  }
}

///|
pub fn derived_column(
  name : String,
  primitive : @contract.Primitive,
  project : ColumnProjection,
  nullable~ : Bool = true,
) -> Column {
  let contract = @contract.primitive(primitive, nullable~)
  { name, contract, source: Derived(project), }
}

///|
pub(all) enum CursorSpec {
  TokenAt(Array[String])
  RequiredNestedToken(parent_at~ : Array[String], field_name~ : String)
  PresentTokenAt(Array[String], empty_ends~ : Bool)
  FlaggedToken(flag_at~ : Array[String], token_at~ : Array[String])
  Single
}

///|
pub(all) enum RowsSpec {
  Required(Array[String])
  MissingIsEmpty(Array[String])
}

///|
pub(all) struct ListSpec[B] {
  resource : String
  request : RequestSpec
  rows_at : RowsSpec
  cursor : CursorSpec
  columns : Array[Column]
  unique_key : String?
  errors : Map[String, String]
  envelope_fields : Array[String]?
  check_page : ((B, @decode.ObjectView) -> Result[Unit, ListIssue])?
  check_row : RowCheck?
}

///|
/// Installation information declared alongside a bounded list codec.
pub(all) struct HttpListDefinition[B] {
  registration : String
  revision : String
  resource_kind : String
  authentication : @http.RestAuth
  list : ListSpec[B]
  max_page_size : Int32?
  request_headers : Array[(String, String)]
  response_headers : Array[String]
}

///|
/// Project an optional original token chosen by a derived column. The
/// shared list reader still validates it under the cumulative page budget.
pub fn admit_original_cell(
  column : String,
  token : @decode.Cursor?,
  contract : @contract.Contract,
) -> Result[@admitted.CheckedValue, ListIssue] {
  guard token is Some(token) else {
    return match @admitted.checked_null_value(contract) {
      Some(value) => Ok(value)
      None => Err(InvalidCell(column))
    }
  }
  let span = @decode.cursor_span(token)
  @admitted.admit(contract, token, {
    max_nodes: 1,
    max_depth: 1,
    max_text_bytes: span.end_byte - span.start_byte,
  }).map_err(_ => InvalidCell(column))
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
}

///|
/// The adopted request and response bounds lent to a projected page decoder.
pub(all) struct ProjectedReadBounds {
  page_size : Int32
  max_requests : Int32
  max_rows : Int32
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_request_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ListIssue {
  InvalidLimits
  BudgetExceeded
  InvalidResponse
  InvalidCursor
  InvalidSelection(String)
  DuplicateKey(String)
  InvalidCell(String)
  DecimalOutOfRange(String)
  DecimalBeyondScale(String)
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
/// The selected original top-level JSON number token.
pub fn PageInput::number_field_token(self : Self, name : String) -> BytesView? {
  guard @decode.lookup(self.root, name) is Some(cursor) &&
    @decode.finite_number(cursor) is Ok(_) else {
    return None
  }
  let span = @decode.cursor_span(cursor)
  Some(self.bytes[span.start_byte:span.end_byte])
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
pub(all) enum ResponseKeys {
  NormalizeKeys
  PreserveKeys
}

///|
/// An SDK connector can replace the received JSON array. The Host owns the
/// provider envelope, any continuation, and admission of the returned rows.
pub type RestPageTransform = (String) -> String?

///|
pub(all) struct OrderedSeek {
  prior : String?
  page_size : Int32
  key_path : Array[String]
  strictly_after : (String, String) -> Bool
}

///|
pub fn admit_response(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  keys~ : ResponseKeys = NormalizeKeys,
) -> Result[PageInput, ListIssue] {
  admit_response_value(bytes, max_bytes, max_nodes, max_depth, keys).bind(cursor => {
    @decode.open_object(cursor)
    .map(root => { root, bytes, })
    .map_err(_ => InvalidResponse)
  })
}

///|
fn admit_response_value(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  keys : ResponseKeys,
) -> Result[@decode.Cursor, ListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if bytes.length() > max_bytes {
    return Err(BudgetExceeded)
  }
  let bounds : @source.ParseLimits = {
    max_input_bytes: max_bytes,
    max_nodes,
    max_depth,
  }
  let parsed = match keys {
    NormalizeKeys => @source.parse_json_bytes(bytes, bounds)
    PreserveKeys => @source.parse_json_bytes_preserving(bytes, bounds)
  }
  let node = match parsed {
    Ok(node) => node
    Err(issue) =>
      return Err(
        match issue.issue {
          InputLimit | NodeLimit | DepthLimit => BudgetExceeded
          _ => InvalidResponse
        },
      )
  }
  @decode.admit(node, {
    max_nodes,
    max_depth,
    max_string_bytes: max_bytes,
    max_total_string_bytes: max_bytes,
  }).map_err(issue => {
    if issue.kind == @decode.BudgetExceeded {
      BudgetExceeded
    } else {
      InvalidResponse
    }
  })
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
  let (token, flag, form) = match spec {
    Single => return Ok(None)
    RequiredNestedToken(parent_at~, field_name~) =>
      return read_required_nested_cursor(root, parent_at, field_name, max_bytes)
    TokenAt(path) => (path, None, @http.Nullable)
    PresentTokenAt(path, empty_ends~) =>
      (path, None, @http.PresentText(empty_ends~))
    FlaggedToken(flag_at~, token_at~) =>
      (token_at, Some(flag_at), @http.Nullable)
  }
  @http.rest_cursor_value(
    path => at_path(root, path[:]).map_err(_ => @http.InvalidContinuation),
    token,
    flag,
    max_bytes,
    form~,
  ).map_err(issue => {
    match issue {
      InvalidResponse => InvalidResponse
      ContinuationLimit => BudgetExceeded
      _ => InvalidCursor
    }
  })
}

///|
fn read_required_nested_cursor(
  root : @decode.ObjectView,
  parents : Array[String],
  field_name : String,
  max_bytes : Int32,
) -> Result[String?, ListIssue] {
  let mut parent = root
  for name in parents {
    match @decode.lookup(parent, name) {
      None => return Ok(None)
      Some(child) =>
        match @decode.open_object(child) {
          Ok(object) => parent = object
          Err(_) => return Err(InvalidCursor)
        }
    }
  }
  guard @decode.nonempty_text_field(parent, field_name) is Some(value) else {
    return Err(InvalidCursor)
  }
  guard @scalar.admit_utf8_length(value, max_bytes) is Ok(_) else {
    return Err(BudgetExceeded)
  }
  Ok(Some(value))
}

///|
fn read_cell(
  column : Column,
  row : RowInput,
  limits : @admitted.Limits,
  wire : ListWireProjectionBudget,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  if column.source is Derived(derive_value) {
    return read_derived_cell(column, row, derive_value, limits)
  }
  let path = original_column_path(column.source).unwrap()
  let original = if path.is_empty() && !(column.source is At(_)) {
    Ok(Some(row.cursor))
  } else {
    at_path(row.object, path[:])
  }
  match original {
    Err(InvalidParent(name)) => Err(InvalidCell(name))
    Ok(None) | Err(NullParent) =>
      if column.source is TaggedValue(_, _) {
        Err(InvalidCell(column.name))
      } else {
        missing_column_cell(column, limits)
      }
    Ok(Some(cursor)) => read_cell_at(column, row, cursor, limits, wire)
  }
}

///|
fn read_cell_at(
  column : Column,
  row : RowInput,
  cursor : @decode.Cursor,
  limits : @admitted.Limits,
  wire : ListWireProjectionBudget,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  if column.source is TaggedValue(tag, source) {
    return read_tagged_list_value(column, cursor, tag, wire).bind(value => {
      read_relative_cell({ ..column, source, }, row, value, limits, wire)
    })
  }
  if @decode.is_null(cursor) {
    return read_admitted_cell(column, cursor, limits)
  }
  match column.source {
    At(_) => read_admitted_cell(column, cursor, limits)
    SplitText(_, separator~) | SplitNonemptyText(_, separator~) =>
      split_text_cell(
        column,
        cursor,
        separator,
        row.bytes.length(),
        limits,
        allow_empty=column.source is SplitText(_, ..),
      )
    ScalarText(_, projection) =>
      read_scalar_text(column, cursor, projection, limits)
    NumberTokenDecimal(_) =>
      read_number_token_decimal(column, row, cursor, limits)
    DecimalText(_) => {
      guard @decode.text(cursor) is Ok(lexeme) else {
        return Err(InvalidCell(column.name))
      }
      if lexeme.is_empty() {
        missing_column_cell(column, limits)
      } else {
        read_decimal_lexeme(column, limits, () => {
          Ok((lexeme, row.bytes.length()))
        })
      }
    }
    TimestampText(_, project~) =>
      read_timestamp_text(column, cursor, project, limits)
    DateText(_, project~) => {
      guard column.contract.shape is @contract.Date &&
        @decode.text(cursor) is Ok(original) else {
        return Err(InvalidCell(column.name))
      }
      read_temporal_text(column, original, project, limits)
    }
    ObjectText(_, field~, companion~) => {
      guard @decode.open_object(cursor) is Ok(object) &&
        @decode.lookup(object, field) is Some(value) &&
        @decode.text(value) is Ok(text) &&
        !text.is_empty() &&
        @decode.lookup(object, companion).bind(value => {
          @decode.text(value).to_option()
        })
        is Some(_) else {
        return Err(InvalidCell(column.name))
      }
      read_admitted_cell(column, value, limits)
    }
    ObjectFields(_, members) | ObjectProjection(_, members) =>
      read_object_fields(
        column,
        row,
        cursor,
        members,
        limits,
        wire,
        closed=column.source is ObjectFields(_, _),
      )
    ArrayElements(_, item) | KeyedArrayElements(_, item, _) =>
      read_array_elements(column, row, cursor, item, limits, wire)
    TaggedValue(_, _) => Err(InvalidCell(column.name))
    Derived(derive_value) =>
      read_derived_cell(column, row, derive_value, limits)
  }
}

///|
fn read_derived_cell(
  column : Column,
  row : RowInput,
  derive_value : ColumnProjection,
  limits : @admitted.Limits,
) -> Result[(@admitted.CheckedValue, Int32, Int32), ListIssue] {
  derive_value(row, column.contract).bind(value => {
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
      Some((checked, nodes, text)) => Ok((checked, nodes, text - label_bytes))
      None => Err(BudgetExceeded)
    }
  })
}

///|
pub fn[B] read_page(
  spec : ListSpec[B],
  binding : B,
  input : PageInput,
  limits : DecodeLimits,
  max_key_text_bytes~ : Int32? = None,
  provider_page_limit~ : Int32? = None,
  seek~ : OrderedSeek? = None,
  value_depth~ : Int32? = None,
  wire_limits~ : ListWireProjectionLimits? = None,
  transform~ : RestPageTransform? = None,
  fund_transformed_rows~ : ((Bytes) -> Bool)? = None,
) -> Result[Page, ListIssue] {
  if limits.max_rows <= 0 ||
    limits.max_cursor_bytes <= 0 ||
    limits.max_value_nodes <= 0 ||
    limits.max_value_text_bytes <= 0 ||
    limits.max_depth <= 0 ||
    (max_key_text_bytes is Some(limit) && limit <= 0) {
    return Err(InvalidLimits)
  }
  if spec.check_page is Some(check) && check(binding, input.root) is Err(issue) {
    return Err(issue)
  }
  if spec.envelope_fields is Some(fields) &&
    !@decode.object_has_only_fields(input.root, fields) {
    return Err(InvalidResponse)
  }
  let rows_path = match spec.rows_at {
    Required(path) | MissingIsEmpty(path) => path
  }
  let (members, count) = match at_path(input.root, rows_path[:]) {
    Ok(Some(members)) if @decode.array_length(members) is Some(count) =>
      (Some(members), count)
    Ok(None) if spec.rows_at is MissingIsEmpty(_) => (None, 0)
    _ => return Err(InvalidResponse)
  }
  if provider_page_limit is Some(limit) && count > limit {
    return Err(InvalidResponse)
  }
  if count > limits.max_rows {
    return Err(BudgetExceeded)
  }
  let envelope_cursor = match seek {
    Some(_) => None
    None =>
      match read_cursor(input.root, spec.cursor, limits.max_cursor_bytes) {
        Ok(cursor) => cursor
        Err(issue) => return Err(issue)
      }
  }
  let (row_bytes, members, count) = match transform {
    None => (input.bytes, members, count)
    Some(transform) => {
      guard seek is None else { return Err(InvalidCursor) }
      let original = match members {
        None => "[]"
        Some(received_rows) => {
          let span = @decode.cursor_span(received_rows)
          @utf8.decode(input.bytes[span.start_byte:span.end_byte]) catch {
            _ => return Err(InvalidResponse)
          }
        }
      }
      guard transform(original) is Some(rows_wire) else {
        return Err(InvalidResponse)
      }
      guard @scalar.utf8_length_within(rows_wire, limits.max_bytes) is Some(_) else {
        return Err(BudgetExceeded)
      }
      let bytes = @utf8.encode(rows_wire)
      // The Host can now measure the exact returned bytes. Keep the original
      // envelope live and reserve the second parser before constructing it.
      if fund_transformed_rows is Some(fund) && !fund(bytes) {
        return Err(BudgetExceeded)
      }
      let cursor = match
        admit_response_value(
          bytes,
          limits.max_bytes,
          limits.max_nodes,
          limits.max_depth,
          NormalizeKeys,
        ) {
        Ok(cursor) => cursor
        Err(issue) => return Err(issue)
      }
      guard @decode.array_length(cursor) is Some(count) else {
        return Err(InvalidResponse)
      }
      guard count <= limits.max_rows else { return Err(BudgetExceeded) }
      (bytes, Some(cursor), count)
    }
  }
  let rows = []
  let keys = []
  let seen : Map[String, Bool] = Map([])
  let mut previous = seek.bind(original => original.prior)
  let mut nodes = limits.max_value_nodes
  let mut text_bytes = limits.max_value_text_bytes
  let wire : ListWireProjectionBudget = {
    tagged_cells: wire_limits.map(limit => limit.tagged_cells),
    keyed_array_items: wire_limits.map(limit => limit.keyed_array_items),
  }
  for index in 0..<count {
    let cursor = @decode.element_at(members.unwrap(), index).unwrap()
    guard @decode.open_object(cursor) is Ok(row) else {
      return Err(InvalidResponse)
    }
    if spec.check_row is Some(check) && check(row) is Err(issue) {
      return Err(issue)
    }
    if seek is Some(original) {
      guard at_path(row, original.key_path[:]) is Ok(Some(key)) &&
        @decode.text(key) is Ok(id) &&
        !id.is_empty() else {
        return Err(InvalidCursor)
      }
      if max_key_text_bytes is Some(limit) &&
        @scalar.admit_utf8_length(id, limit) is Err(_) {
        return Err(BudgetExceeded)
      }
      if seen.contains(id) {
        return Err(DuplicateKey(id))
      }
      if previous is Some(prior) && !(original.strictly_after)(id, prior) {
        return Err(InvalidCursor)
      }
      previous = Some(id)
      seen[id] = true
      keys.push(id)
    }
    let input_row = { object: row, cursor, bytes: row_bytes, }
    let values = []
    for column in spec.columns {
      let is_key = seek is None &&
        spec.unique_key is Some(key) &&
        column.name == key
      let cell_text_bytes = match max_key_text_bytes {
        Some(limit) if is_key => text_bytes.min(limit)
        _ => text_bytes
      }
      let (value, used_nodes, used_text) = match
        read_cell(
          column,
          input_row,
          {
            max_nodes: nodes,
            max_depth: value_depth.unwrap_or(limits.max_depth),
            max_text_bytes: cell_text_bytes,
          },
          wire,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if is_key {
        guard value.value is @admitted.Text(id) && !id.is_empty() else {
          return Err(InvalidCell(column.name))
        }
        if seen.contains(id) {
          return Err(DuplicateKey(id))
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
  let next_cursor = match seek {
    None => envelope_cursor
    Some(original) => {
      guard keys.length() == count && count <= original.page_size else {
        return Err(InvalidCursor)
      }
      if count == original.page_size && previous is Some(last) {
        guard @scalar.admit_utf8_length(last, limits.max_cursor_bytes) is Ok(_) else {
          return Err(BudgetExceeded)
        }
        Some(last)
      } else {
        None
      }
    }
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
pub fn[B] read_response(
  spec : ListSpec[B],
  binding : B,
  body : Bytes,
  limits : DecodeLimits,
  max_key_text_bytes~ : Int32? = None,
  provider_page_limit~ : Int32? = None,
  keys~ : ResponseKeys = NormalizeKeys,
  seek~ : OrderedSeek? = None,
  value_depth~ : Int32? = None,
  wire_limits~ : ListWireProjectionLimits? = None,
  transform~ : RestPageTransform? = None,
  fund_transformed_rows~ : ((Bytes) -> Bool)? = None,
) -> Result[Page, ListIssue] {
  admit_response(
    body,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
    keys~,
  ).bind(page => {
    read_page(
      spec,
      binding,
      page,
      limits,
      max_key_text_bytes~,
      provider_page_limit~,
      seek~,
      value_depth~,
      wire_limits~,
      transform~,
      fund_transformed_rows~,
    )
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
pub fn project_page_values(
  page : Page,
  names : ArrayView[String],
) -> Result[Array[Array[@admitted.CheckedValue]], ListIssue] {
  select_columns(page.columns[:], names).map(selected => {
    page.rows.map(row => selected.map(column => row[column.1]))
  })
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
