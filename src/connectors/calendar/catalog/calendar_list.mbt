///|
pub fn calendar_list_definition() -> @list.ListSpec[Unit] {
  calendar_rest_list().list
}

///|
pub fn calendar_rest_list() -> @list.RestListDefinition {
  let definition = @list.admit_rest_list_definition(
    @utf8.encode(calendar_list_original),
    "calendars",
  ).unwrap()
  let list = {
    ..definition.list,
    check_page: Some((_, root) => check_list_kind(root)),
    check_row: Some(check_list_entry),
  }
  { ..definition, list, }
}

///|
fn check_list_kind(root : @decode.ObjectView) -> Result[Unit, @list.ListIssue] {
  guard @decode.lookup(root, "kind") is Some(kind) &&
    @decode.text(kind) is Ok("calendar#calendarList") else {
    return Err(InvalidResponse)
  }
  Ok(())
}

///|
fn check_list_entry(row : @decode.ObjectView) -> Result[Unit, @list.ListIssue] {
  // The request excludes deleted calendars. An unexpected tombstone makes
  // the original response invalid.
  match @decode.field(row, "deleted") {
    Missing => Ok(())
    Present(value) if @decode.boolean(value) is Ok(false) => Ok(())
    _ => Err(InvalidResponse)
  }
}
