// Pure typed projection from the existing GitHub Catalog Owner. Exchanges,
// original Credential membership, accounting and cleanup stay at the Site.

///|
pub fn github_pull_requests_request_json(
  node_id : String,
  first : Int32,
  has_after : Bool,
  after : String,
  state : String,
  labels : Array[String],
) -> String {
  let value : Json = match
    @catalog.pull_requests_request(
      node_id,
      first,
      if has_after {
        Some(after)
      } else {
        None
      },
      { state, labels, },
    ) {
    Ok(body) => { "body": Json(body) }
    Err(issue) => {
      let name = match issue {
        InvalidNodeId => "InvalidNodeId"
        InvalidPageSize => "InvalidPageSize"
        InvalidCursor => "InvalidCursor"
        InvalidState => "InvalidState"
        InvalidLabel => "InvalidLabel"
        InvalidSince => "InvalidSince"
      }
      { "refused": Json(name) }
    }
  }
  value.stringify()
}

///|
#export_name("githubPullRequestPageReadBegin")
pub fn github_pull_request_page_read_begin(
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_pages : Int32,
  expected_node_id : String,
  expected_database_id : Double,
  expected_name_with_owner : String,
) -> Result[@catalog.PullRequestPageRead, @catalog.GraphqlResponseIssue] {
  @catalog.begin_pull_request_page_read(
    body,
    { max_bytes, max_nodes, max_depth, max_rows, },
    max_pages,
    expected_node_id,
    expected_database_id.to_int64(),
    expected_name_with_owner,
  )
}

///|
#export_name("githubPullRequestPageReadNextRequestJson")
pub fn github_pull_request_page_read_next_request_json(
  read : @catalog.PullRequestPageRead,
  first : Int32,
) -> Result[String, @catalog.GraphqlResponseIssue] {
  @catalog.pull_request_page_read_next_request(read, first).map(request => {
    ({ "body": optional_text(request) } : Json).stringify()
  })
}

///|
#export_name("githubPullRequestPageReadAccept")
pub fn github_pull_request_page_read_accept(
  read : @catalog.PullRequestPageRead,
  body : Bytes,
) -> Result[Unit, @catalog.GraphqlResponseIssue] {
  @catalog.pull_request_page_read_accept(read, body)
}

///|
fn pull_request_row_json(row : @catalog.PullRequestRow) -> Json {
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
#export_name("githubPullRequestPageReadFinishJson")
pub fn github_pull_request_page_read_finish_json(
  read : @catalog.PullRequestPageRead,
) -> Result[String, @catalog.GraphqlResponseIssue] {
  @catalog.pull_request_page_read_finish(read).map(page => {
    (
      {
        "rows": Json(page.rows.map(pull_request_row_json)),
        "hasNextPage": Json(page.has_next_page),
        "endCursor": optional_text(page.end_cursor),
        "repository": graphql_repository_json(page.repository),
      } : Json).stringify()
  })
}

///|
#export_name("githubPullRequestPageReadClose")
pub fn github_pull_request_page_read_close(
  read : @catalog.PullRequestPageRead,
) -> Unit {
  @catalog.pull_request_page_read_close(read)
}

///|
#export_name("githubPullRequestsRequestJson")
pub fn github_pull_requests_request_json__js(
  js_arg_0 : String,
  js_arg_1 : Int32,
  js_arg_2 : Bool,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : FixedArray[String],
) -> String {
  let js_boundary_export_result = github_pull_requests_request_json(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
  )
  js_boundary_export_result
}
