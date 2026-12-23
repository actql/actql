///|
#external
pub type CommentRowInput

///|
#external
pub type LogicalCommentRequest

///|
extern "js" fn CommentRowInput::read_fields(
  self : Self,
  accept : (String, String) -> Unit,
) -> Bool =
  #|(row, accept) => {
  #|  if (row === null || typeof row !== 'object' || Array.isArray(row) ||
  #|      Object.keys(row).sort().join('\0') !== 'body\0subject_id') return false;
  #|  const subject = row.subject_id, body = row.body;
  #|  if (typeof subject !== 'string' || typeof body !== 'string') return false;
  #|  accept(subject, body);
  #|  return true;
  #|}

///|
extern "js" fn comment_logical_output(
  version : String,
  origin : String,
  subject_id : String,
  logical_body : String,
) -> LogicalCommentRequest =
  #|(version, origin, subjectId, logicalBody) =>
  #|  Object.freeze({version, origin, method: 'POST', path: '/graphql', subjectId, logicalBody})

///|
extern "js" fn refuse_logical_comment(code : String) -> LogicalCommentRequest =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
/// Bind the original row without creating a physical HTTP request. The
/// physical body is bounded only after the original DispatchKey is stamped.
#export_name("githubLogicalCommentRequest")
pub fn github_logical_comment_request(
  origin : String,
  resource : String,
  row : CommentRowInput,
) -> LogicalCommentRequest {
  let original = Ref(None)
  guard row.read_fields((subject, body) => original.val = Some((subject, body))) &&
    original.val is Some((subject, body)) else {
    return refuse_logical_comment("GitHubCommentValueRefused")
  }
  match @catalog.admit_logical_comment(origin, resource, subject, body) {
    Ok(comment) =>
      comment_logical_output(
        @catalog.comment_request_version,
        comment.origin,
        comment.subject_id,
        comment.body,
      )
    Err(ForeignResource) => refuse_logical_comment("GitHubCommentValueRefused")
    Err(InvalidRequest) => refuse_logical_comment("InvalidGitHubCommentRequest")
  }
}
