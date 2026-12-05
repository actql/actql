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
fn notion_users(identity_budget : @admitted.Limits) -> @list.ListSpec[Unit] {
  {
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
        source: Derived(row => {
          notion_user_value(
            "id",
            @decode.lookup(row.object, "id"),
            identity_budget,
          )
        }),
      },
      { name: "name", contract: user_contract("name"), source: At(["name"]), },
      { name: "type", contract: user_contract("type"), source: At(["type"]), },
      {
        name: "email",
        contract: user_contract("email"),
        source: Derived(notion_user_email),
      },
    ],
    unique_key: Some("id"),
    errors: {},
    check_page: None,
    check_row: Some(check_notion_user),
  }
}

///|
let notion_user_schema : @list.ListSpec[Unit] = notion_users({
  max_nodes: 1,
  max_depth: 1,
  max_text_bytes: 2147483647,
})

///|
pub fn notion_user_list_column_names() -> Array[String] {
  @list.column_names(notion_user_schema)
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
  // The shared page admission accounts for the derived string in the row budget.
  notion_user_value("email", email, {
    max_nodes: 1,
    max_depth: 1,
    max_text_bytes: 2147483647,
  })
}

///|
fn notion_user_value(
  name : String,
  field : @decode.Cursor?,
  limits : @admitted.Limits,
) -> Result[@admitted.CheckedValue, @list.ListIssue] {
  let contract = user_contract(name)
  match field {
    None =>
      match @admitted.checked_null_value(contract) {
        Some(value) => Ok(value)
        None => Err(InvalidCell(name))
      }
    Some(field) =>
      @admitted.admit(contract, field, limits).map_err(issue => {
        match issue {
          @admitted.ValueIssue(@admitted.BudgetExceeded, ..) => BudgetExceeded
          _ => InvalidCell(name)
        }
      })
  }
}

///|
pub fn project_notion_user_list(
  bytes : Bytes,
  limits : NotionUserListLimits,
) -> Result[@list.Page, NotionUserListIssue] {
  if limits.max_rows < 0 ||
    limits.max_cursor_bytes <= 0 ||
    limits.max_identity_bytes <= 0 ||
    limits.max_value_nodes < 0 ||
    limits.max_value_text_bytes < 0 {
    return Err(InvalidLimits)
  }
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
    @decode.lookup(root, "has_more") is Some(flag) &&
    @decode.boolean(flag) is Ok(_) &&
    @decode.lookup(root, "results") is Some(results) &&
    @decode.array_length(results) is Some(count) &&
    count <= 100 else {
    return Err(InvalidResponse)
  }
  if limits.max_rows == 0 && count != 0 {
    return Err(BudgetExceeded)
  }
  let spec = notion_users({
    max_nodes: limits.max_value_nodes.min(1),
    max_depth: 1,
    max_text_bytes: limits.max_identity_bytes.min(limits.max_value_text_bytes),
  })
  // A zero budget still admits an empty page. Every occupied row starts
  // with a required, nonempty ID checked under the original value budget.
  @list.read_page(spec, (), input, {
    max_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_rows: limits.max_rows.max(1),
    max_cursor_bytes: limits.max_cursor_bytes,
    max_value_nodes: limits.max_value_nodes.max(1),
    max_value_text_bytes: limits.max_value_text_bytes.max(1),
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
  @list.schema_wire(notion_user_schema, max_bytes, max_nodes, max_depth).map_err(issue => {
      // With this fixed schema, field names can only fail the requested byte cap.
      if issue is InvalidResponse {
        BudgetExceeded
      } else {
        notion_user_issue(issue)
      }
    },
  )
}

///|
pub fn notion_user_list_facts_wire() -> String {
  @list.facts_wire(notion_user_schema)
}
