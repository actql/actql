///|
fn subject_exchange_refusal(issue : @catalog.CommentSubjectFailure) -> Json {
  let (code, field, description) = match issue {
    Exchange(failure) => {
      let code = match failure {
        RateLimited(_) => "GitHubRateLimited"
        PermissionDenied | NotFound | Gone => "GitHubCommentSubjectRejected"
        _ => "GitHubCommentSubjectUnverified"
      }
      (code, "failure", exchange_failure_json(failure))
    }
    Graphql(issue) => {
      let code = match issue {
        WrongType(_) => "GitHubCommentSubjectNotIssue"
        SubjectUnavailable | Errors("NOT_FOUND") | Errors("FORBIDDEN") =>
          "GitHubCommentSubjectUnavailable"
        ForeignSubject => "GitHubCommentSubjectChanged"
        ForeignRepository => "GitHubCommentForeignRepository"
        IdRepresentationChanged => "GitHubRepositoryRepublishRequired"
        BindingChanged => "GitHubRepositoryBindingChanged"
        RateLimited => "GitHubRateLimited"
        _ => "GitHubCommentSubjectRefused"
      }
      (code, "refusal", @catalog.graphql_issue_diagnostic(issue))
    }
  }
  let fields = { "code": Json(code), "definitive": Json(issue.definitive()) }
  fields[field] = description
  Json::object(fields)
}

///|
#export_name("githubCommentSubjectExchangeJson")
pub fn github_comment_subject_exchange_json(
  accepted : Bool,
  status : Int32,
  names : FixedArray[String],
  values : FixedArray[String],
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  subject_id : String,
  repository_node_id : String,
  repository_database_id : Double,
  repository_name_with_owner : String,
) -> String {
  guard headers_of(
      Array::from_fixed_array(names),
      Array::from_fixed_array(values),
    )
    is Some(headers) else {
    return subject_exchange_refusal(Exchange(Unexpected(status))).stringify()
  }
  let result : Json = match
    @catalog.observe_comment_subject(
      { accepted, status, headers: headers.entries, body, },
      { max_bytes, max_nodes, max_depth, max_rows: 1, },
      subject_id,
      {
        node_id: repository_node_id,
        database_id: repository_database_id.to_int64(),
        name_with_owner: repository_name_with_owner,
      },
    ) {
    Ok(subject) =>
      {
        "subject": {
          "node_id": Json(subject.node_id),
          "number": Json::number(subject.number.to_double()),
        },
      }
    Err(issue) => subject_exchange_refusal(issue)
  }
  result.stringify()
}
