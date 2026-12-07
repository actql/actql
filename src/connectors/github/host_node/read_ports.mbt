///|
#external
pub type NodeReadPorts

///|
priv enum NodeReadFailure {
  Original(@journal.HostError)
  MissingOutcome
}

///|
type ReadRefusal = (@journal.HostError) -> Unit

///|
extern "js" fn NodeReadPorts::send(
  self : Self,
  ordinal : Int32,
  operation : String,
  verb : String,
  path : String,
  body : Bytes,
  headers : FixedArray[FixedArray[String]],
  response_headers : FixedArray[String],
  max_request_bytes : Int32,
  max_response_bytes : Int32,
  done : (Bool, Int32, FixedArray[FixedArray[String]], Bytes, String) -> Unit,
  refused : ReadRefusal,
) -> @js_async.Promise[Unit] =
  #|(ports, ordinal, operation, method, path, body, headers, responseHeaders, maxRequestBytes, maxResponseBytes, done, refused) =>
  #|  Promise.resolve().then(() => ports.send(ordinal, operation, method, path, body, headers, responseHeaders, maxRequestBytes, maxResponseBytes))
  #|    .then(reply => done(reply.accepted, reply.statusCode, reply.headers, reply.body, reply.useCid)).catch(refused)

///|
extern "js" fn NodeReadPorts::current(self : Self) -> Unit = "(ports) => ports.current()"

///|
extern "js" fn NodeReadPorts::observe(self : Self) -> @js_async.Promise[Unit] = "(ports) => Promise.resolve().then(() => ports.observe())"

///|
extern "js" fn NodeReadPorts::consume(
  self : Self,
  rows : String,
  page : Int32,
) -> @js_async.Promise[Unit] = "(ports, rows, page) => Promise.resolve().then(() => ports.consume(rows, page))"

///|
#external
pub type NodeReadOutput

///|
extern "js" fn complete_read(wire : String) -> NodeReadOutput = "(wire) => ({kind: 'complete', wire})"

///|
extern "js" fn stopped_read(code : String, wire : String) -> NodeReadOutput = "(code, wire) => ({kind: 'stopped', code, wire, hasCause: false})"

///|
extern "js" fn stopped_read_with_cause(
  code : String,
  wire : String,
  cause : @journal.HostError,
) -> NodeReadOutput = "(code, wire, cause) => ({kind: 'stopped', code, wire, hasCause: true, cause})"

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
fn page_json(page : @progress.AcceptedPage) -> Json {
  {
    "page": Json(page.page),
    "useCid": Json(page.use_cid),
    "rows": Json(page.rows),
  }
}

///|
fn stop_read(
  stopped : @progress.Stopped[
    @github_read.Issue,
    @catalog.RateLimitBasis,
    NodeReadFailure,
  ],
) -> NodeReadOutput {
  let extra : Map[String, Json] = Map([])
  let mut cause = None
  let code = match stopped.issue {
    Provider(Request(issue), _) => {
      extra["refusal"] = json_request_issue(issue)
      "InvalidGitHubReadRequest"
    }
    Provider(Decode(issue), quota) => {
      extra["refusal"] = graphql_issue_name(issue)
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
    Allowance(RequestLimit) => "GitHubReadPageLimit"
    Allowance(RowLimit) => "GitHubReadRowLimit"
    Allowance(RepeatedCursor) => "GitHubCursorCycle"
    Exchange(issue) => {
      if issue is Original(value) {
        cause = Some(value)
      }
      "GitHubReadInterrupted"
    }
    Observation(issue) => {
      if issue is Original(value) {
        cause = Some(value)
      }
      "GitHubObservationNotAdmitted"
    }
    Page(issue) => {
      if issue is Original(value) {
        cause = Some(value)
      }
      "GitHubPageNotAdmitted"
    }
  }
  extra["acceptedPages"] = Json(stopped.accepted.map(page_json))
  extra["unfetched"] = {
    "after": optional_text(stopped.unfetched.after),
    "page": Json(stopped.unfetched.page),
  }
  let wire = Json::object(extra).stringify()
  match cause {
    None => stopped_read(code, wire)
    Some(cause) => stopped_read_with_cause(code, wire, cause)
  }
}

///|
#export_name("githubPrepareRead")
pub fn github_prepare_read(
  resource : String,
  node_id : String,
  database_id : Double,
  name_with_owner : String,
  state : String,
  labels : FixedArray[String],
  has_since : Bool,
  since : String,
  max_requests : Int32,
  max_rows : Int32,
  page_size : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_request_bytes : Int32,
  max_subjects : Int32,
) -> @github_read.GitHubRead? {
  let labels = Array::from_fixed_array(labels)
  let resource : @github_read.Resource = match resource {
    "issues" =>
      Issues({
        state,
        labels,
        since: if has_since {
          Some(since)
        } else {
          None
        },
      })
    "pull_requests" if !has_since => PullRequests({ state, labels, })
    "issue_comments" => Comments
    _ => return None
  }
  Some(
    @github_read.GitHubRead::new(
      { node_id, database_id: database_id.to_int64(), name_with_owner, },
      resource,
      {
        max_requests,
        max_rows,
        page_size,
        max_bytes,
        max_nodes,
        max_depth,
        max_request_bytes,
        max_subjects,
      },
    ),
  )
}

///|
#export_name("githubRetireRead")
pub fn github_retire_read(read : @github_read.GitHubRead) -> Unit {
  read.retire()
}

///|
#export_name("githubRunRead")
pub fn github_run_read(
  read : @github_read.GitHubRead,
  ports : NodeReadPorts,
) -> @js_async.Promise[NodeReadOutput] {
  @js_async.Promise::from_async(() => {
    let outcome = read.run(
      (request, ordinal) => {
        let headers = request.headers.map(pair => {
          FixedArray::from_array([pair.0, pair.1])
        })
        try! @journal.await_host(
          (done, refused) => {
            ports.send(
              ordinal,
              request.operation,
              request.verb.name(),
              request.path,
              request.body,
              FixedArray::from_array(headers),
              FixedArray::from_array(request.response_headers),
              request.max_request_bytes,
              request.max_response_bytes,
              (accepted, status, headers, body, use_cid) => {
                done({
                  response: {
                    accepted,
                    status,
                    body,
                    headers: Array::from_fixed_array(headers).map(pair => {
                      (pair[0], pair[1])
                    }),
                  },
                  use_cid,
                })
              },
              refused,
            )
          },
          cause => Original(cause),
          MissingOutcome,
        )
      },
      {
        current: () => {
          @journal.attempt(() => ports.current()).map_err(cause => {
            Original(cause)
          })
        },
        observe: () => {
          try! @journal.await_action(
            () => ports.observe(),
            cause => Original(cause),
            MissingOutcome,
          )
        },
        consume: (rows, page) => {
          try! @journal.await_action(
            () => ports.consume(Json(rows).stringify(), page),
            cause => Original(cause),
            MissingOutcome,
          )
        },
      },
    )
    match outcome {
      Ok(pages) => complete_read(Json(pages.map(page_json)).stringify())
      Err(stopped) => stop_read(stopped)
    }
  })
}
