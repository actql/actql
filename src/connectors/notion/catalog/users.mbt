///|
pub fn notion_users_rest_list() -> @list.RestListDefinition {
  let selected = @list.admit_rest_list_definition(
    @utf8.encode(notion_users_original),
    resource="users",
    derived=name => if name == "email" { Some(notion_user_email) } else { None },
  ).unwrap()
  let list = {
    ..selected.list,
    check_page: Some((_, root) => check_notion_users_envelope(root)),
    check_row: Some(check_notion_user),
  }
  { ..selected, list, }
}

///|
fn check_notion_users_envelope(
  root : @decode.ObjectView,
) -> Result[Unit, @list.ListIssue] {
  guard text_is(root, "object", "list") &&
    text_is(root, "type", "user") &&
    @decode.lookup(root, "user") is Some(details) &&
    @decode.open_object(details) is Ok(_) else {
    return Err(InvalidResponse)
  }
  Ok(())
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
  contract : @contract.Contract,
) -> Result[@admitted.CheckedValue, @list.ListIssue] {
  let email = if text_is(row.object, "type", "person") &&
    @decode.lookup(row.object, "person") is Some(person) &&
    @decode.open_object(person) is Ok(fields) {
    @decode.lookup(fields, "email")
  } else {
    None
  }
  @list.admit_original_cell("email", email, contract)
}
