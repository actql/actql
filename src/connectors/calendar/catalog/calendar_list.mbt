///|
pub fn calendar_list_definition() -> @list.ListSpec[Unit] {
  let list = declared_calendar_list(check_row=Some(check_list_entry))
  { ..list, check_page: Some((_, root) => check_list_kind(root)), }
}

///|
pub fn calendar_list_page_size_limit() -> Int32 {
  declared_calendar_list_page_limit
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
