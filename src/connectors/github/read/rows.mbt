///|
fn optional_text(value : String?) -> Json {
  match value {
    Some(text) => Json::string(text)
    None => Json::null()
  }
}

///|
fn issue_row(row : @catalog.IssueRow) -> Json {
  {
    "number": Json(row.number.to_string()),
    "node_id": Json(row.node_id),
    "title": Json(row.title),
    "state": Json(row.state),
    "state_reason": optional_text(row.state_reason),
    "body": optional_text(row.body),
    "author": optional_text(row.author),
    "assignees": Json(row.assignees),
    "labels": Json(row.labels),
    "url": Json(row.url),
    "comments": Json(row.comments.to_string()),
    "milestone": optional_text(row.milestone),
    "created_at": Json(row.created_at),
    "updated_at": Json(row.updated_at),
    "closed_at": optional_text(row.closed_at),
  }
}

///|
fn pull_request_row(row : @catalog.PullRequestRow) -> Json {
  let common = row.common
  let native = row.native
  {
    "number": Json(common.number.to_string()),
    "node_id": Json(common.node_id),
    "title": Json(common.title),
    "state": Json(common.state),
    "state_reason": optional_text(common.state_reason),
    "body": optional_text(common.body),
    "author": optional_text(common.author),
    "assignees": Json(common.assignees),
    "labels": Json(common.labels),
    "url": Json(common.url),
    "comments": Json(common.comments.to_string()),
    "milestone": optional_text(common.milestone),
    "created_at": Json(common.created_at),
    "updated_at": Json(common.updated_at),
    "closed_at": optional_text(common.closed_at),
    "base": Json(native.base),
    "head": Json(native.head),
    "draft": Json(native.draft),
    "mergeable": match native.mergeable {
      Some(value) => Json(value)
      None => Json::null()
    },
    "merged_at": optional_text(native.merged_at),
    "merged_by": optional_text(native.merged_by),
    "review_decision": optional_text(native.review_decision),
  }
}

///|
fn comment_row(row : @catalog.IssueCommentRow) -> Json {
  {
    "id": Json(row.id.to_string()),
    "subject_number": Json(row.subject_number.to_string()),
    "author": optional_text(row.author),
    "body": Json(row.body),
    "created_at": Json(row.created_at),
    "updated_at": Json(row.updated_at),
  }
}
