///|
pub fn gmail_thread_list_definition(mailbox : String) -> @list.ListSpec[Unit] {
  {
    ..declared_gmail_threads(mailbox, check_row=Some(check_thread_summary)),
    check_page: Some((_, page) => check_thread_estimate(page)),
  }
}

///|
pub fn gmail_thread_list_page_limit() -> Int32 {
  declared_gmail_threads_page_limit
}

///|
fn check_thread_estimate(
  page : @decode.ObjectView,
) -> Result[Unit, @list.ListIssue] {
  match @decode.field(page, "resultSizeEstimate") {
    Missing => Ok(())
    Present(value) if @decode.safe_integer(value) is Ok(estimate) &&
      estimate >= 0L &&
      estimate <= 4_294_967_295L => Ok(())
    _ => Err(InvalidResponse)
  }
}

///|
fn check_thread_summary(
  row : @decode.ObjectView,
) -> Result[Unit, @list.ListIssue] {
  if !@decode.object_has_only_fields(row, ["id", "snippet", "historyId"]) {
    return Err(InvalidResponse)
  }
  for name in ["snippet", "historyId"] {
    match @decode.field(row, name) {
      Missing => ()
      Present(value) if @decode.text(value) is Ok(_) => ()
      _ => return Err(InvalidResponse)
    }
  }
  Ok(())
}

///|
pub fn gmail_thread_followup() -> @list.HttpDetailRead {
  {
    request_operation: "gmail:threads:get",
    request_query: [
      ("format", "metadata"),
      ("metadataHeaders", "Subject"),
      ("metadataHeaders", "Date"),
      (
        "fields", "id,messages(id,threadId,labelIds,internalDate,payload(headers(name,value)))",
      ),
    ],
    key_field: "id",
    columns: gmail_thread_columns(),
    content_limits: [
      "maxMessages", "maxLabels", "maxHeaders", "maxHeaderUnits", "maxCommentDepth",
    ],
    project: (root, id, budget) => {
      project_gmail_thread(root, id, budget).map_err(issue => {
        match issue {
          BudgetExceeded => @list.BudgetExceeded
          _ => @list.InvalidResponse
        }
      })
    },
  }
}
