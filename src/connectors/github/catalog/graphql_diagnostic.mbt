///|
pub fn issue_row_diagnostic(issue : IssuePageIssue) -> Json {
  match issue {
    MissingRequiredField(field) =>
      { "issue": "MissingRequiredField", "field": Json(field) }
    NullRequiredField(field) =>
      { "issue": "NullRequiredField", "field": Json(field) }
    InvalidField(field) => { "issue": "InvalidField", "field": Json(field) }
  }
}

///|
pub fn graphql_issue_diagnostic(issue : GraphqlResponseIssue) -> Json {
  match issue {
    InvalidResponse => { "kind": "InvalidResponse" }
    RateLimited => { "kind": "RateLimited" }
    Errors(kind) => { "kind": "Errors", "type": Json(kind) }
    RepositoryUnavailable => { "kind": "RepositoryUnavailable" }
    SubjectUnavailable => { "kind": "SubjectUnavailable" }
    ForeignSubject => { "kind": "ForeignSubject" }
    WrongType(name) => { "kind": "WrongType", "type": Json(name) }
    ForeignRepository => { "kind": "ForeignRepository" }
    IdRepresentationChanged => { "kind": "IdRepresentationChanged" }
    BindingChanged => { "kind": "BindingChanged" }
    MissingCursor => { "kind": "MissingCursor" }
    BudgetExceeded => { "kind": "BudgetExceeded" }
    Row(row) => { "kind": "Row", "row": issue_row_diagnostic(row) }
  }
}
