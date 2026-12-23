///|
fn json_request_issue(issue : @catalog.GraphqlRequestIssue) -> Json {
  Json(
    match issue {
      InvalidNodeId => "InvalidNodeId"
      InvalidPageSize => "InvalidPageSize"
      InvalidCursor => "InvalidCursor"
      InvalidState => "InvalidState"
      InvalidLabel => "InvalidLabel"
      InvalidSince => "InvalidSince"
    },
  )
}

///|
fn exchange_failure_json(issue : @catalog.ExchangeFailure) -> Json {
  match issue {
    RateLimited(basis) => { "kind": "RateLimited", "basis": basis_json(basis) }
    PermissionDenied => { "kind": "PermissionDenied" }
    NotFound => { "kind": "NotFound" }
    Gone => { "kind": "Gone" }
    Unprocessable => { "kind": "Unprocessable" }
    ProviderUnavailable => { "kind": "ProviderUnavailable" }
    Unexpected(code) => { "kind": "Unexpected", "status": Json(code) }
  }
}

///|
fn classify_read_stop(
  issue : @progress.ReadIssue[
    @github_read.Issue,
    @catalog.RateLimitBasis,
    @node_read.NodeReadFailure,
  ],
  extra : Map[String, Json],
) -> String {
  match issue {
    Provider(Request(issue), _) => {
      extra["refusal"] = json_request_issue(issue)
      if issue is InvalidState {
        "InvalidGitHubReadFilters"
      } else {
        "InvalidGitHubReadRequest"
      }
    }
    Provider(Decode(issue), quota) => {
      extra["refusal"] = @catalog.graphql_issue_diagnostic(issue)
      match issue {
        RateLimited => {
          if quota is Some(basis) {
            extra["basis"] = basis_json(basis)
          }
          "GitHubRateLimited"
        }
        RepositoryUnavailable => "GitHubRepositoryUnavailable"
        ForeignRepository => "GitHubRepositoryIdentityChanged"
        IdRepresentationChanged => "GitHubRepositoryRepublishRequired"
        BindingChanged => "GitHubRepositoryBindingChanged"
        _ => "GitHubGraphQLRefused"
      }
    }
    Provider(Rejected(RateLimited(basis)), _) | RateLimited(basis) => {
      extra["basis"] = basis_json(basis)
      "GitHubRateLimited"
    }
    Provider(Rejected(issue), _) => {
      extra["failure"] = exchange_failure_json(issue)
      "GitHubReadRejected"
    }
    Allowance(RequestLimit) | PageLimit => "GitHubReadPageLimit"
    Allowance(RowLimit) => "GitHubReadRowLimit"
    Allowance(RepeatedCursor) => "GitHubCursorCycle"
    Exchange(_) => "GitHubReadInterrupted"
    Observation(_) => "GitHubObservationNotAdmitted"
    Page(_) | DuplicateKey | NestedFollowups | VerificationMismatch =>
      "GitHubPageNotAdmitted"
  }
}

///|
fn positive_int(value : @node_read.Input) -> Int32? {
  let raw = value.number()
  let integer = raw.to_int()
  if integer > 0 && integer.to_double() == raw {
    Some(integer)
  } else {
    None
  }
}

///|
fn read_filters(
  state : @node_read.Input,
  labels : @node_read.Input,
  has_since : Bool,
  since : @node_read.Input,
) -> @catalog.IssueFilters? {
  guard state.is_string() &&
    labels.is_array() &&
    (!has_since || since.is_string()) else {
    return None
  }
  let original = labels.array()
  let length = original.length()
  let captured = []
  // Read indices once. Caller-owned iteration and Array species never supply data.
  for index in 0..<length {
    let label = original[index]
    guard label.is_string() else { return None }
    captured.push(label.string())
  }
  Some({
    state: state.string(),
    labels: captured,
    since: if has_since {
      Some(since.string())
    } else {
      None
    },
  })
}

///|
extern "js" fn ready(read : @github_read.GitHubRead) -> @node_read.Preparation = "(read) => ({kind: 'ready', read})"

///|
priv enum DeclaredReadResource {
  IssueRead
  PullRequestRead
  CommentRead
}

///|
fn declared_read_resource(resource : String) -> DeclaredReadResource? {
  match resource {
    "issues" => Some(IssueRead)
    "pull_requests" => Some(PullRequestRead)
    "issue_comments" => Some(CommentRead)
    _ => None
  }
}

///|
#export_name("githubDeclaresReadResource")
pub fn github_declares_read_resource(resource : String) -> Bool {
  declared_read_resource(resource) is Some(_)
}

///|
#export_name("githubPrepareRead")
pub fn github_prepare_read(
  resource : String,
  node_id : @node_read.Input,
  database_id : @node_read.Input,
  name_with_owner : @node_read.Input,
  state : @node_read.Input,
  labels : @node_read.Input,
  has_since : Bool,
  since : @node_read.Input,
  max_requests : @node_read.Input,
  max_rows : @node_read.Input,
  page_size : @node_read.Input,
  max_bytes : @node_read.Input,
  max_nodes : @node_read.Input,
  max_depth : @node_read.Input,
  max_request_bytes : @node_read.Input,
  max_subjects : @node_read.Input,
  incomplete_observation : Bool,
) -> @node_read.Preparation {
  guard node_id.is_string() && name_with_owner.is_string() else {
    return @node_read.refused("InvalidGitHubRead")
  }
  let raw_id = database_id.number()
  let id = raw_id.to_int64()
  guard id.to_double() == raw_id && raw_id.abs() <= 9007199254740991.0 else {
    return @node_read.refused("InvalidGitHubRead")
  }
  let kind = declared_read_resource(resource)
  let bounds : @github_read.Limits = match
    (
      positive_int(max_requests),
      positive_int(max_rows),
      positive_int(page_size),
      positive_int(max_bytes),
      positive_int(max_nodes),
      positive_int(max_depth),
      positive_int(max_request_bytes),
      if kind is Some(CommentRead) {
        positive_int(max_subjects)
      } else {
        Some(1)
      },
    ) {
    (
      Some(max_requests),
      Some(max_rows),
      Some(page_size),
      Some(max_bytes),
      Some(max_nodes),
      Some(max_depth),
      Some(max_request_bytes),
      Some(max_subjects),
    ) if page_size <= 100 =>
      {
        max_requests,
        max_rows,
        page_size,
        max_bytes,
        max_nodes,
        max_depth,
        max_request_bytes,
        max_subjects,
      }
    _ => return @node_read.refused("InvalidGitHubReadLimits")
  }
  let selected : @github_read.Resource = match kind {
    Some(CommentRead) => {
      if incomplete_observation {
        return @node_read.refused("GitHubObservationNotAdmitted")
      }
      Comments
    }
    Some(IssueRead) | Some(PullRequestRead) => {
      guard read_filters(state, labels, has_since, since) is Some(filters) else {
        return @node_read.refused("InvalidGitHubReadFilters")
      }
      if kind is Some(IssueRead) {
        Issues(filters)
      } else {
        guard !has_since else {
          return @node_read.refused("InvalidGitHubReadFilters")
        }
        PullRequests({ state: filters.state, labels: filters.labels, })
      }
    }
    None => return @node_read.refused("InvalidGitHubRead")
  }
  ready(
    @github_read.GitHubRead::new(
      {
        node_id: node_id.string(),
        database_id: id,
        name_with_owner: name_with_owner.string(),
      },
      selected,
      bounds,
    ),
  )
}

///|
#export_name("githubRetireRead")
pub fn github_retire_read(read : @github_read.GitHubRead) -> Bool {
  read.retire()
}

///|
#export_name("githubRunRead")
pub fn github_run_read(
  read : @github_read.GitHubRead,
  ports : @node_read.Ports,
) -> @js_async.Promise[@node_read.NodeReadOutput] {
  @js_async.Promise::from_async(() => {
    @node_read.output(
      read.run(ports.http(), ports.custody()),
      classify_read_stop,
    )
  })
}
