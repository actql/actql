///|
pub(all) struct QueryPageLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_rows : Int32
  max_locator_units : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum QueryPageIssue {
  InvalidLimits
  BudgetExceeded
  InvalidResponse
  InvalidLocator
  MissingRequiredField(String)
  NullRequiredField(String)
  UnexpectedField(String)
  ValueAdmission(String, @admitted.Issue)
  /// A decimal reply with more integer digits than its declared type.
  ValueOutOfRange(String)
  /// A decimal reply with a nonzero digit beyond its declared scale.
  ValueBeyondScale(String)
}

///|
/// One bounded Salesforce query batch. This is provider observation material,
/// not a typed Relation or a completed Acquisition receipt.
pub struct QueryPage {
  projection : ReadProjection
  rows : Array[Array[@admitted.CheckedValue]]
  done : Bool
  next_url : String?
  total_size : Int64
  response_sha256 : String
}

///|
priv struct QueryValueBudget {
  mut nodes : Int32
  mut text_bytes : Int32
  max_depth : Int32
}

///|
fn admit_query_cell(
  cursor : @decode.Cursor,
  contract : @contract.Contract,
  field_name : String,
  budget : QueryValueBudget,
) -> Result[@admitted.CheckedValue, QueryPageIssue] {
  let (checked, nodes, text) = match
    @admitted.admit_usage(contract, cursor, {
      max_nodes: budget.nodes,
      max_depth: budget.max_depth,
      max_text_bytes: budget.text_bytes,
    }) {
    Ok(result) => result
    Err(@admitted.ValueIssue(@admitted.BudgetExceeded, ..)) =>
      return Err(BudgetExceeded)
    Err(issue) => return Err(ValueAdmission(field_name, issue))
  }
  budget.nodes -= nodes
  budget.text_bytes -= text
  Ok(checked)
}

///|
/// A Salesforce `datetime` cell: its documented UTC spelling
/// `yyyy-MM-ddTHH:mm:ss.SSS+0000` is admitted as the ActQL timestamp of the
/// same instant, ending in `Z`. Any other spelling, offset or precision is an
/// invalid timestamp; nothing is rounded or read in a local time zone.
fn admit_datetime_cell(
  cursor : @decode.Cursor,
  contract : @contract.Contract,
  field_name : String,
  budget : QueryValueBudget,
) -> Result[@admitted.CheckedValue, QueryPageIssue] {
  // A value that is not text is refused by the common admission itself.
  guard @decode.text(cursor) is Ok(text) else {
    return admit_query_cell(cursor, contract, field_name, budget)
  }
  let span = @decode.cursor_span(cursor)
  guard salesforce_datetime_utc(text) is Some(utc) else {
    return Err(
      ValueAdmission(
        field_name,
        @admitted.ValueIssue(@admitted.InvalidTimestamp, path=[], span~),
      ),
    )
  }
  let converted = match
    @decode.admit({ value: String(utc), span, }, {
      max_nodes: budget.nodes,
      max_depth: budget.max_depth,
      max_string_bytes: budget.text_bytes,
      max_total_string_bytes: budget.text_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(BudgetExceeded)
  }
  admit_query_cell(converted, contract, field_name, budget)
}

///|
/// A Salesforce Number, Currency or Percent cell: the value the reply's JSON number
/// text denotes is admitted as the declared `decimal(P,S)`, computed from
/// the text's digits, not through binary64. `finite_number` only checks that
/// the cell is a JSON number; its binary64 result is not used. Text that is
/// not a JSON number is the wrong type; a value with too many integer digits
/// or a nonzero digit beyond the scale is refused, never rounded.
fn admit_decimal_cell(
  cursor : @decode.Cursor,
  source : Bytes,
  field : FieldMetadata,
  contract : @contract.Contract,
  budget : QueryValueBudget,
) -> Result[@admitted.CheckedValue, QueryPageIssue] {
  let span = @decode.cursor_span(cursor)
  guard @decode.finite_number(cursor) is Ok(_) else {
    return Err(
      ValueAdmission(
        field.name,
        @admitted.ValueIssue(@admitted.WrongType, path=[], span~),
      ),
    )
  }
  guard described_decimal(field) is Some((precision, scale)) &&
    source_lexeme(source, cursor) is Some(lexeme) else {
    return Err(InvalidResponse)
  }
  let text = match json_number_decimal(lexeme, precision, scale) {
    Ok(value) => value
    Err(DecimalRange) => return Err(ValueOutOfRange(field.name))
    Err(DecimalScale) => return Err(ValueBeyondScale(field.name))
    Err(DecimalFormat) =>
      return Err(
        ValueAdmission(
          field.name,
          @admitted.ValueIssue(@admitted.InvalidDecimal, path=[], span~),
        ),
      )
  }
  let converted = match
    @decode.admit({ value: String(text), span, }, {
      max_nodes: budget.nodes,
      max_depth: budget.max_depth,
      max_string_bytes: budget.text_bytes,
      max_total_string_bytes: budget.text_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(BudgetExceeded)
  }
  admit_query_cell(converted, contract, field.name, budget)
}

///|
/// The provider delimiter is projected into the same bounded Array Contract.
/// Count and bound the expansion before allocating converted nodes or copies.
fn admit_multipicklist_cell(
  cursor : @decode.Cursor,
  contract : @contract.Contract,
  field_name : String,
  budget : QueryValueBudget,
) -> Result[@admitted.CheckedValue, QueryPageIssue] {
  guard @decode.text(cursor) is Ok(text) else {
    return Err(
      ValueAdmission(
        field_name,
        @admitted.ValueIssue(
          @admitted.WrongType,
          path=[],
          span=@decode.cursor_span(cursor),
        ),
      ),
    )
  }
  if budget.nodes < 1 || (!text.is_empty() && budget.nodes < 2) {
    return Err(BudgetExceeded)
  }
  let mut count = if text.is_empty() { 0 } else { 1 }
  for unit in text {
    if unit == ';' {
      if count >= budget.nodes - 1 {
        return Err(BudgetExceeded)
      }
      count += 1
    }
  }
  // Delimiters are not payload text after the original physical projection.
  guard @scalar.admit_utf8_length64(
      text,
      budget.text_bytes.to_int64() + (count - 1).max(0).to_int64(),
    )
    is Ok(_) else {
    return Err(BudgetExceeded)
  }
  let span = @decode.cursor_span(cursor)
  let nodes : Array[@source.Node] = []
  if !text.is_empty() {
    for part in text.split(";") {
      nodes.push({ value: @source.String(part.to_owned()), span, })
    }
  }
  let converted = match
    @decode.admit({ value: @source.Array(nodes), span, }, {
      max_nodes: budget.nodes,
      max_depth: budget.max_depth,
      max_string_bytes: budget.text_bytes,
      max_total_string_bytes: budget.text_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(BudgetExceeded)
  }
  admit_query_cell(converted, contract, field_name, budget)
}

///|
fn admit_compound_cell(
  cursor : @decode.Cursor,
  source : Bytes,
  field : FieldMetadata,
  components : Array[(String, FieldMetadata)],
  contract : @contract.Contract,
  budget : QueryValueBudget,
) -> Result[@admitted.CheckedValue, QueryPageIssue] {
  guard @decode.open_object(cursor) is Ok(object) &&
    @decode.object_field_names(cursor) is Ok(names) else {
    return admit_query_cell(cursor, contract, field.name, budget)
  }
  if components.is_empty() || names.length() != components.length() {
    return Err(InvalidResponse)
  }
  for name in names {
    if !components.any(part => part.0 == name) {
      return Err(UnexpectedField(field.name + "." + name))
    }
  }
  if budget.nodes < 1 + components.length() {
    return Err(BudgetExceeded)
  }
  let converted : Array[@source.Field] = []
  for (name, component) in components {
    guard @decode.lookup(object, name) is Some(value) else {
      return Err(MissingRequiredField(field.name + "." + name))
    }
    let span = @decode.cursor_span(value)
    let projected = if @decode.is_null(value) {
      @source.Null
    } else if described_decimal_type(component.native_type) {
      guard @decode.finite_number(value) is Ok(_) &&
        described_decimal(component) is Some((precision, scale)) &&
        source_lexeme(source, value) is Some(lexeme) else {
        return Err(
          ValueAdmission(
            field.name,
            @admitted.ValueIssue(
              @admitted.WrongType,
              path=[@source.Key(name)],
              span~,
            ),
          ),
        )
      }
      let text = match json_number_decimal(lexeme, precision, scale) {
        Ok(text) => text
        Err(DecimalRange) => return Err(ValueOutOfRange(field.name))
        Err(DecimalScale) => return Err(ValueBeyondScale(field.name))
        Err(DecimalFormat) => return Err(InvalidResponse)
      }
      @source.String(text)
    } else {
      guard @decode.text(value) is Ok(text) else {
        return Err(
          ValueAdmission(
            field.name,
            @admitted.ValueIssue(
              @admitted.WrongType,
              path=[@source.Key(name)],
              span~,
            ),
          ),
        )
      }
      @source.String(text)
    }
    converted.push({
      key: name,
      key_span: span,
      value: { value: projected, span, },
    })
  }
  let converted = match
    @decode.admit(
      { value: @source.Object(converted), span: @decode.cursor_span(cursor), },
      {
        max_nodes: budget.nodes,
        max_depth: budget.max_depth,
        max_string_bytes: budget.text_bytes,
        max_total_string_bytes: budget.text_bytes,
      },
    ) {
    Ok(value) => value
    Err(_) => return Err(BudgetExceeded)
  }
  admit_query_cell(converted, contract, field.name, budget)
}

///|
fn query_api_version_valid(version : String) -> Bool {
  if version.length() < 4 || !version.has_prefix("v") {
    return false
  }
  let mut dot = false
  let mut before = 0
  let mut after = 0
  for index = 1; index < version.length(); index = index + 1 {
    let character = version[index]
    if character == '.' {
      if dot || before == 0 {
        return false
      }
      dot = true
    } else if character >= '0' && character <= '9' {
      if dot {
        after += 1
      } else {
        before += 1
      }
    } else {
      return false
    }
  }
  dot && after > 0 && version[1] != '0'
}

///|
fn query_page_locator_valid(locator : String, query_path : String) -> Bool {
  let prefix = query_path + "/"
  if locator.length() <= prefix.length() || !locator.has_prefix(prefix) {
    return false
  }
  for index = prefix.length(); index < locator.length(); index = index + 1 {
    let character = locator[index]
    if !((character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9') ||
      character == '-' ||
      character == '_') {
      return false
    }
  }
  true
}

///|
fn salesforce_query_page_header(
  object : @decode.ObjectView,
) -> Result[(Bool, Int64), QueryPageIssue] {
  guard @decode.lookup(object, "done") is Some(done_cursor) &&
    @decode.boolean(done_cursor) is Ok(done) &&
    @decode.lookup(object, "totalSize") is Some(total_cursor) &&
    @decode.safe_integer(total_cursor) is Ok(total_size) &&
    total_size >= 0L else {
    return Err(InvalidResponse)
  }
  Ok((done, total_size))
}

///|
fn salesforce_query_page_locator(
  object : @decode.ObjectView,
  done : Bool,
) -> Result[String?, QueryPageIssue] {
  match @decode.field(object, "nextRecordsUrl") {
    Missing | ExplicitNull if done => Ok(None)
    Present(cursor) if !done =>
      match @decode.text(cursor) {
        Ok(locator) => Ok(Some(locator))
        _ => Err(InvalidLocator)
      }
    _ => Err(InvalidLocator)
  }
}

///|
pub fn project_query_page(
  bytes : Bytes,
  plan : ReadProjection,
  api_version : String,
  limits : QueryPageLimits,
) -> Result[QueryPage, QueryPageIssue] {
  project_query_page_with_original_parser(
    bytes,
    plan,
    api_version,
    limits,
    None,
  )
}

///|
fn project_query_page_with_original_parser(
  bytes : Bytes,
  plan : ReadProjection,
  api_version : String,
  limits : QueryPageLimits,
  parser : @source.JsonParse?,
) -> Result[QueryPage, QueryPageIssue] {
  if limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_depth < 0 ||
    limits.max_rows < 0 ||
    limits.max_locator_units < 0 {
    return Err(InvalidLimits)
  }
  guard salesforce_query_path(api_version) is Some(query_path) else {
    return Err(InvalidLimits)
  }
  if bytes.length() > limits.max_bytes {
    return Err(BudgetExceeded)
  }
  let parsed = match parser {
    None =>
      match
        @source.parse_json_bytes_preserving(bytes, {
          max_input_bytes: limits.max_bytes,
          max_nodes: limits.max_nodes,
          max_depth: limits.max_depth,
        }) {
        Ok(value) => value
        Err(issue) => return Err(query_source_issue(issue))
      }
    Some(cursor) =>
      for tick = 0 {
        match @source.advance_json_parse(cursor, 4096) {
          Ok(JsonParseContinue(..)) => continue tick + 1
          Ok(JsonParseComplete(parsed, ..)) => break parsed.node
          Ok(JsonParseFailed(issue, ..)) =>
            return Err(query_source_issue(issue))
          Err(_) => return Err(InvalidResponse)
        }
      }
  }
  let root = match
    @decode.admit(parsed, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(BudgetExceeded)
  }
  guard @decode.open_object(root) is Ok(object) &&
    salesforce_query_page_header(object) is Ok((done, total_size)) &&
    @decode.lookup(object, "records") is Some(records_cursor) &&
    @decode.array_length(records_cursor) is Some(count) else {
    return Err(InvalidResponse)
  }
  if count > limits.max_rows {
    return Err(BudgetExceeded)
  }
  let next_url = match salesforce_query_page_locator(object, done) {
    Ok(Some(locator)) if locator.length() > limits.max_locator_units ||
      !query_page_locator_valid(locator, query_path) =>
      return Err(InvalidLocator)
    Ok(next_url) => next_url
    Err(issue) => return Err(issue)
  }
  let rows = []
  let budget : QueryValueBudget = {
    nodes: limits.max_nodes,
    text_bytes: limits.max_bytes,
    max_depth: limits.max_depth,
  }
  for index in 0..<count {
    guard @decode.element_at(records_cursor, index) is Some(cursor) &&
      @decode.open_object(cursor) is Ok(record) &&
      @decode.object_field_names(cursor) is Ok(names) else {
      return Err(InvalidResponse)
    }
    for name in names {
      if name != "attributes" && !plan.fields.any(field => field.name == name) {
        return Err(UnexpectedField(name))
      }
    }
    let cells = []
    for column in 0..<plan.fields.length() {
      let field = plan.fields[column]
      let contract = plan.contracts[column]
      match @decode.lookup(record, field.name) {
        None => {
          if !field.nullable {
            return Err(MissingRequiredField(field.name))
          }
          if budget.nodes == 0 {
            return Err(BudgetExceeded)
          }
          budget.nodes -= 1
          cells.push(@admitted.checked_null_value(contract).unwrap())
        }
        Some(value) => {
          if @decode.is_null(value) && !field.nullable {
            return Err(NullRequiredField(field.name))
          }
          let admitted = if field.native_type == "datetime" &&
            !@decode.is_null(value) {
            admit_datetime_cell(value, contract, field.name, budget)
          } else if field.native_type == "multipicklist" &&
            !@decode.is_null(value) {
            admit_multipicklist_cell(value, contract, field.name, budget)
          } else if (
              field.native_type == "location" || field.native_type == "address"
            ) &&
            !@decode.is_null(value) {
            admit_compound_cell(
              value,
              bytes,
              field,
              plan.field_components[column],
              contract,
              budget,
            )
          } else if described_decimal_type(field.native_type) &&
            !@decode.is_null(value) {
            admit_decimal_cell(value, bytes, field, contract, budget)
          } else {
            admit_query_cell(value, contract, field.name, budget)
          }
          match admitted {
            Ok(checked) => cells.push(checked)
            Err(issue) => return Err(issue)
          }
        }
      }
    }
    rows.push(cells)
  }
  Ok({
    projection: plan,
    rows,
    done,
    next_url,
    total_size,
    response_sha256: @sha.hex(bytes),
  })
}

///|
pub fn query_page_matches_projection(
  page : QueryPage,
  plan : ReadProjection,
) -> Bool {
  physical_equal(page.projection, plan)
}

///|
pub fn query_page_row_count(page : QueryPage) -> Int32 {
  page.rows.length()
}

///|
pub fn query_page_cell(
  page : QueryPage,
  row : Int32,
  column : Int32,
) -> @admitted.CheckedValue? {
  match page.rows.get(row) {
    Some(values) => values.get(column)
    None => None
  }
}

///|
/// The projected field names, in the order of each row's cells.
pub fn query_page_field_names(page : QueryPage) -> Array[String] {
  read_projection_fields(page.projection)
}

///|
pub fn query_page_done(page : QueryPage) -> Bool {
  page.done
}

///|
pub fn query_page_next_url(page : QueryPage) -> String? {
  page.next_url
}

///|
pub fn query_page_response_sha256(page : QueryPage) -> String {
  page.response_sha256
}

///|
pub fn query_page_total_size(page : QueryPage) -> Int64 {
  page.total_size
}

///|
/// A provider value that is not a value of its declared ActQL type. It names
/// the Resource, the field, the declared type and the kind of violation;
/// the value itself is never part of it.
#derive(Eq, Debug)
pub(all) struct QueryValueViolation {
  resource : String
  field : String
  expected_type : String
  kind : String
}

///|
/// The value violation behind a page failure, if the failure is one: the
/// wrong type (`type`), a null or missing required value (`null`,
/// `missing`), a value that is not a valid spelling of its type (`format`),
/// or a decimal with too many integer digits (`range`) or a nonzero digit
/// beyond its scale (`scale`). Budget and response failures are not value
/// violations.
pub fn query_page_value_violation(
  issue : QueryPageIssue,
  plan : ReadProjection,
) -> QueryValueViolation? {
  let (field, kind) = match issue {
    ValueOutOfRange(field) => (field, "range")
    ValueBeyondScale(field) => (field, "scale")
    MissingRequiredField(field) => (field, "missing")
    NullRequiredField(field) => (field, "null")
    ValueAdmission(field, @admitted.ValueIssue(kind, ..)) =>
      match kind {
        WrongType => (field, "type")
        UnexpectedNull => (field, "null")
        InvalidNumber
        | InvalidUnicode
        | NonCanonicalText
        | InvalidDecimal
        | InvalidDate
        | InvalidTimestamp
        | StringConstraint => (field, "format")
        _ => return None
      }
    ValueAdmission(field, @admitted.Decode(decoded)) =>
      match decoded.kind {
        WrongType => (field, "type")
        UnexpectedNull => (field, "null")
        OutOfRange | InvalidDecimal | InvalidUnicode => (field, "format")
        _ => return None
      }
    _ => return None
  }
  guard plan.fields.search_by(value => value.name == field) is Some(index) else {
    return None
  }
  let expected_type = if plan.fields[index].native_type == "location" ||
    plan.fields[index].native_type == "address" {
    "object"
  } else {
    guard read_value_type(plan.fields[index].native_type) is Some(value) else {
      return None
    }
    value
  }
  Some({ resource: plan.resource, field, expected_type, kind, })
}

///|
/// A violation as canonical JSON.
pub fn query_value_violation_json(value : QueryValueViolation) -> String {
  object([
    ("expected_type", Json(value.expected_type)),
    ("field", Json(value.field)),
    ("kind", Json(value.kind)),
    ("resource", Json(value.resource)),
  ]).stringify()
}

///|
fn query_source_issue(issue : @source.ParseError) -> QueryPageIssue {
  match issue.issue {
    InputLimit | NodeLimit | DepthLimit => BudgetExceeded
    _ => InvalidResponse
  }
}
