///|
pub fn gmail_label_list_definition(
  encoded_mailbox : String,
) -> @list.ListSpec[Unit] {
  declared_gmail_labels(encoded_mailbox, check_row=Some(check_label_kind))
}

///|
fn check_label_kind(row : @decode.ObjectView) -> Result[Unit, @list.ListIssue] {
  guard @decode.lookup(row, "type") is Some(kind) &&
    @decode.text(kind) is Ok("system" | "user") else {
    return Err(InvalidCell("type"))
  }
  Ok(())
}
