///|
pub(all) struct NotionUserListLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_rows : Int32
  max_cursor_bytes : Int32
  max_identity_bytes : Int32
  max_value_nodes : Int32
  max_value_text_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum NotionUserListIssue {
  InvalidLimits
  BudgetExceeded
  InvalidResponse
  InvalidCursor
  DuplicateUser
  InvalidCell(String)
  InvalidSelection(String)
}

///|
pub struct NotionUserListIdentityProgress {
  priv max_rows : Int32
  priv seen : Map[String, Bool]
}

///|
fn notion_user_issue(issue : @list.ListIssue) -> NotionUserListIssue {
  match issue {
    InvalidLimits => InvalidLimits
    BudgetExceeded => BudgetExceeded
    InvalidCursor => InvalidCursor
    DuplicateKey => DuplicateUser
    InvalidCell(name) => InvalidCell(name)
    InvalidSelection(name) => InvalidSelection(name)
    InvalidResponse | ProviderError(_) => InvalidResponse
  }
}

///|
fn user_contract(name : String) -> @contract.Contract {
  @contract.primitive(StringType, nullable=name != "id")
}

///|
let notion_users : @list.ListSpec[Unit] = {
  resource: "users",
  request: {
    path: "/v1/users",
    operation: "notion:users:list",
    fixed: [],
    size_arg: "page_size",
    cursor_arg: "start_cursor",
  },
  rows_at: ["results"],
  cursor: FlaggedToken(flag_at=["has_more"], token_at=["next_cursor"]),
  columns: [
    {
      name: "id",
      contract: user_contract("id"),
      source: At(["id"]),
      text_limit: Some("identity"),
    },
    {
      name: "name",
      contract: user_contract("name"),
      source: At(["name"]),
      text_limit: None,
    },
    {
      name: "type",
      contract: user_contract("type"),
      source: At(["type"]),
      text_limit: None,
    },
    {
      name: "email",
      contract: user_contract("email"),
      source: Derived(notion_user_email),
      text_limit: None,
    },
  ],
  unique_key: Some("id"),
  errors: {},
  check_page: None,
  check_row: Some(check_notion_user),
}

///|
pub fn notion_user_list_column_names() -> Array[String] {
  @list.column_names(notion_users)
}

///|
fn text_is(view : @decode.ObjectView, name : String, expected : String) -> Bool {
  @decode.lookup(view, name).map(value => @decode.text(value) == Ok(expected)) ==
  Some(true)
}

///|
fn check_notion_user(row : @decode.ObjectView) -> Result[Unit, @list.ListIssue] {
  guard text_is(row, "object", "user") else { return Err(InvalidResponse) }
  match @decode.field(row, "type") {
    Missing | ExplicitNull => Ok(())
    Present(value) =>
      match @decode.text(value) {
        Ok("person") => check_notion_user_variant(row, "person")
        Ok("bot") => check_notion_user_variant(row, "bot")
        _ => Err(InvalidCell("type"))
      }
  }
}

///|
fn check_notion_user_variant(
  row : @decode.ObjectView,
  kind : String,
) -> Result[Unit, @list.ListIssue] {
  guard @decode.lookup(row, kind) is Some(value) &&
    @decode.open_object(value) is Ok(_) else {
    return Err(InvalidCell(kind))
  }
  Ok(())
}

///|
fn notion_user_email(
  row : @list.RowInput,
) -> Result[@admitted.CheckedValue, @list.ListIssue] {
  let email = if text_is(row.object, "type", "person") &&
    @decode.lookup(row.object, "person") is Some(person) &&
    @decode.open_object(person) is Ok(fields) {
    @decode.lookup(fields, "email")
  } else {
    None
  }
  let contract = user_contract("email")
  guard email is Some(email) else {
    return Ok(@admitted.checked_null_value(contract).unwrap())
  }
  // The original token bounds this scalar. The shared page reader charges
  // its decoded text against the cumulative value budget.
  let span = @decode.cursor_span(email)
  @admitted.admit(contract, email, {
    max_nodes: 1,
    max_depth: 1,
    max_text_bytes: span.end_byte - span.start_byte,
  }).map_err(_ => InvalidCell("email"))
}

///|
pub fn project_notion_user_list(
  bytes : Bytes,
  limits : NotionUserListLimits,
) -> Result[@list.Page, NotionUserListIssue] {
  let input = match
    @list.admit_response(
      bytes,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(input) => input
    Err(issue) => return Err(notion_user_issue(issue))
  }
  let root = input.root
  // Envelope errors and the provider's hard page cap precede the reader's
  // configured row limit. The cursor declaration checks the flag/token pair.
  guard text_is(root, "object", "list") &&
    text_is(root, "type", "user") &&
    @decode.lookup(root, "user") is Some(details) &&
    @decode.open_object(details) is Ok(_) &&
    @decode.lookup(root, "results") is Some(results) &&
    @decode.array_length(results) is Some(count) &&
    count <= 100 else {
    return Err(InvalidResponse)
  }
  @list.read_page(notion_users, (), input, {
    max_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_rows: limits.max_rows,
    max_cursor_bytes: limits.max_cursor_bytes,
    max_value_nodes: limits.max_value_nodes,
    max_value_text_bytes: limits.max_value_text_bytes,
    column_text_limits: { "identity": limits.max_identity_bytes },
  }).map_err(notion_user_issue)
}

///|
pub fn prepare_notion_user_list_identity_progress(
  max_rows : Int32,
) -> Result[NotionUserListIdentityProgress, NotionUserListIssue] {
  if max_rows < 1 {
    return Err(InvalidLimits)
  }
  Ok({ max_rows, seen: {}, })
}

///|
pub fn track_notion_user_list_page_identities(
  progress : NotionUserListIdentityProgress,
  page : @list.Page,
) -> Result[Unit, NotionUserListIssue] {
  let ids = @list.page_keys(page)
  if ids.length() > progress.max_rows - progress.seen.length() {
    return Err(BudgetExceeded)
  }
  for id in ids {
    if progress.seen.contains(id) {
      return Err(DuplicateUser)
    }
  }
  for id in ids {
    progress.seen[id] = true
  }
  Ok(())
}

///|
pub fn notion_user_list_checked_metadata(
  page : @list.Page,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, String?), NotionUserListIssue] {
  if max_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  let writer = @encode.measuring_writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(BudgetExceeded)
  }
  let row_count = @list.row_count(page)
  try {
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "nextCursor")
    match page.next_cursor {
      Some(cursor) => @encode.string_value(writer, cursor)
      None => @encode.null_value(writer)
    }
    @encode.ordered_key(writer, "rowCount")
    @encode.number_value(writer, row_count.to_double())
    @encode.end_object(writer)
    ignore(@encode.finish_measurement(writer))
    Ok((row_count, page.next_cursor))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(BudgetExceeded)
    }
  }
}

///|
pub fn notion_user_list_rows_wire(
  page : @list.Page,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, NotionUserListIssue] {
  @list.rows_wire(page, names[:], max_bytes, max_nodes, max_depth).map_err(
    notion_user_issue,
  )
}

///|
pub fn notion_user_list_schema_wire(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, NotionUserListIssue] {
  @list.schema_wire(notion_users, max_bytes, max_nodes, max_depth).map_err(
    notion_user_issue,
  )
}

///|
pub fn notion_user_list_facts_wire() -> String {
  @list.facts_wire(notion_users)
}
