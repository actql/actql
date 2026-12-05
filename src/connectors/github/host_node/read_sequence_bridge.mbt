///|
fn github_outer_refusal_code(refusal : @read_sequence.Refusal) -> String {
  match refusal {
    RequestLimit => "GitHubReadPageLimit"
    RowLimit => "GitHubReadRowLimit"
    RepeatedCursor => "GitHubCursorCycle"
  }
}

///|
#export_name("githubStartReadSequence")
pub fn github_start_read_sequence(
  max_requests : Int32,
  max_rows : Double,
) -> @read_sequence.ReadSequence {
  @read_sequence.start({ max_requests, max_rows: max_rows.to_int64(), })
}

///|
#export_name("githubSpendReadRequest")
pub fn github_spend_read_request(
  sequence : @read_sequence.ReadSequence,
) -> Result[(Int32, Int32), String] {
  sequence
  .spend_requests()
  .map(spend => (spend.first_ordinal, spend.remaining_requests))
  .map_err(github_outer_refusal_code)
}

///|
fn[T] github_accept_outer_page(
  sequence : @read_sequence.ReadSequence,
  rows : Array[T],
  next_cursor : String?,
  row_json : (T) -> Json,
) -> Result[(String, String?), String] {
  match sequence.accept_page(rows=rows.length(), next_cursor~) {
    Continue(cursor~, ..) =>
      Ok((Json(rows.map(row_json)).stringify(), Some(cursor)))
    Finished => Ok((Json(rows.map(row_json)).stringify(), None))
    Refused(refusal) => Err(github_outer_refusal_code(refusal))
  }
}
