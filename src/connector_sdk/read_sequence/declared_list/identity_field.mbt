///|
/// Extract a required identity without normalizing its original text.
pub fn bounded_identity_field(
  root : @decode.ObjectView,
  name : String,
  max_text_bytes : Int32,
) -> Result[String, ListIssue] {
  guard @decode.lookup(root, name) is Some(cursor) &&
    @decode.text(cursor) is Ok(text) &&
    !text.is_empty() else {
    return Err(InvalidCell(name))
  }
  match
    @admitted.admit_usage(
      @contract.primitive(@contract.StringType, nullable=false),
      cursor,
      { max_nodes: 1, max_depth: 1, max_text_bytes, },
    ) {
    Ok(_) => Ok(text)
    Err(_) => Err(BudgetExceeded)
  }
}
