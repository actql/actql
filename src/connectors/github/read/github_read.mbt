///|
pub(all) enum Resource {
  Issues(@catalog.IssueFilters)
  PullRequests(@catalog.PullRequestFilters)
  Comments
}

///|
pub(all) struct Limits {
  page_size : Int32
  max_requests : Int32
  max_rows : Int32
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_request_bytes : Int32
}

///|
pub(all) enum Issue {
  Request(@catalog.GraphqlRequestIssue)
  Decode(@catalog.GraphqlResponseIssue)
  Rejected(@catalog.ExchangeFailure)
}

///|
priv struct Decoder {
  next : () -> Result[String?, @catalog.GraphqlResponseIssue]
  accept : (Bytes) -> Result[Unit, @catalog.GraphqlResponseIssue]
  finish : () -> Result[(Array[Json], String?), @catalog.GraphqlResponseIssue]
  retire : () -> Unit
}

///|
priv enum Lifecycle {
  Unused
  Running
  Finished
  Retired
}

///|
pub struct GitHubRead {
  repository : @catalog.GraphqlRepository
  resource : Resource
  limits : Limits
  priv mut child : Decoder?
  mut pending : String?
  mut comments : @catalog.IssueCommentsRead?
  priv mut lifecycle : Lifecycle
}

///|
pub fn GitHubRead::new(
  repository : @catalog.GraphqlRepository,
  resource : Resource,
  limits : Limits,
) -> GitHubRead {
  {
    repository,
    resource,
    limits,
    child: None,
    pending: None,
    comments: None,
    lifecycle: Unused,
  }
}

///|
fn GitHubRead::page_limits(self : Self, rows : Int32) -> @catalog.PageLimits {
  {
    max_bytes: self.limits.max_bytes,
    max_nodes: self.limits.max_nodes,
    max_depth: self.limits.max_depth,
    max_rows: rows,
  }
}

///|
fn GitHubRead::outer_request(
  self : Self,
  after : String?,
) -> Result[String?, Issue] {
  let first = self.limits.page_size
  let id = self.repository.node_id
  match self.resource {
    Issues(filters) =>
      @catalog.issues_request(id, first, after, filters)
      .map(body => Some(body))
      .map_err(error => Request(error))
    PullRequests(filters) =>
      @catalog.pull_requests_request(id, first, after, filters)
      .map(body => Some(body))
      .map_err(error => Request(error))
    Comments => {
      guard self.repository.database_id <= 2147483647L else {
        return Err(Decode(InvalidResponse))
      }
      let original = match self.comments {
        Some(original) => original
        None =>
          match
            @catalog.begin_issue_comments_read(
              self.repository,
              self.page_limits(self.limits.max_rows),
              self.limits.max_requests,
            ) {
            Err(issue) => return Err(Decode(issue))
            Ok(original) => {
              self.comments = Some(original)
              original
            }
          }
      }
      @catalog.issue_comments_read_next_request(original, first).map_err(issue => {
        Decode(issue)
      })
    }
  }
}

///|
pub let graphql_read_operation : String = "github:graphql:read"

///|
pub let graphql_read_target : String = "/graphql"

///|
pub fn GitHubRead::request_body(
  self : Self,
  after : String?,
) -> Result[Bytes?, Issue] {
  if self.lifecycle is Retired {
    return Err(Decode(InvalidResponse))
  }
  let body = match self.pending {
    Some(body) => {
      self.pending = None
      Ok(Some(body))
    }
    None => self.outer_request(after)
  }
  body.map(body => body.map(wire => @utf8.encode(wire)))
}

///|
fn GitHubRead::request(
  self : Self,
  after : String?,
) -> Result[@http.Request?, Issue] {
  self
  .request_body(after)
  .map(body => {
    body.map(body => {
      operation: graphql_read_operation,
      verb: Post,
      path: graphql_read_target,
      headers: @catalog.request_headers(),
      response_headers: acquisition_response_headers,
      body,
      max_request_bytes: self.limits.max_request_bytes,
      max_response_bytes: self.limits.max_bytes,
    })
  })
}

///|
fn GitHubRead::start_decoder(
  self : Self,
  body : Bytes,
  remaining : Int32,
) -> Result[Decoder, @catalog.GraphqlResponseIssue] {
  let repository = self.repository
  let size = self.limits.page_size
  let limits = self.page_limits(size)
  match self.resource {
    Issues(_) =>
      @catalog.begin_issue_page_read(
        body,
        limits,
        remaining + 1,
        repository.node_id,
        repository.database_id,
        repository.name_with_owner,
      ).map(original => {
        next: () => @catalog.issue_page_read_next_request(original, size),
        accept: body => @catalog.issue_page_read_accept(original, body),
        finish: () => {
          @catalog.issue_page_read_finish(original).map(page => {
            (
              page.rows.map(issue_row),
              if page.has_next_page {
                page.end_cursor
              } else {
                None
              },
            )
          })
        },
        retire: () => @catalog.issue_page_read_close(original),
      })
    PullRequests(_) =>
      @catalog.begin_pull_request_page_read(
        body,
        limits,
        remaining + 1,
        repository.node_id,
        repository.database_id,
        repository.name_with_owner,
      ).map(original => {
        next: () => @catalog.pull_request_page_read_next_request(original, size),
        accept: body => @catalog.pull_request_page_read_accept(original, body),
        finish: () => {
          @catalog.pull_request_page_read_finish(original).map(page => {
            (
              page.rows.map(pull_request_row),
              if page.has_next_page {
                page.end_cursor
              } else {
                None
              },
            )
          })
        },
        retire: () => @catalog.pull_request_page_read_close(original),
      })
    Comments => Err(InvalidResponse)
  }
}

///|
pub fn GitHubRead::accept(
  self : Self,
  receipt : @http.Receipt,
  remaining : Int32,
) -> Result[@progress.Page[Array[Json]], Issue] {
  if self.comments is Some(original) {
    if @catalog.issue_comments_read_accept(original, receipt.response.body)
      is Err(issue) {
      return Err(Decode(issue))
    }
    return @catalog.issue_comments_read_take_page(original)
      .map_err(issue => Decode(issue))
      .map(page => {
        match page {
          Some(page) =>
            Rows(
              page.rows.map(comment_row),
              page.rows.length(),
              if original.complete() {
                Done
              } else {
                More
              },
              receipt.use_cid,
            )
          None => Observation
        }
      })
  }
  let decoder = match self.child {
    Some(decoder) => {
      if (decoder.accept)(receipt.response.body) is Err(issue) {
        return Err(Decode(issue))
      }
      decoder
    }
    None =>
      match self.start_decoder(receipt.response.body, remaining) {
        Err(issue) => return Err(Decode(issue))
        Ok(decoder) => {
          self.child = Some(decoder)
          decoder
        }
      }
  }
  match (decoder.next)() {
    Err(issue) => Err(Decode(issue))
    Ok(Some(body)) => {
      self.pending = Some(body)
      Ok(ContinuePage)
    }
    Ok(None) =>
      (decoder.finish)()
      .map_err(issue => Decode(issue))
      .map(page => {
        self.child = None
        Rows(
          page.0,
          page.0.length(),
          page.1.map(cursor => @progress.Cursor(cursor)).unwrap_or(Done),
          receipt.use_cid,
        )
      })
  }
}

///|
pub fn GitHubRead::declaration(
  self : Self,
) -> @progress.Declaration[Array[Json], Issue, @catalog.RateLimitBasis] {
  {
    next: after => self.request(after),
    accept: (reply, remaining) => self.accept(reply, remaining),
    inspect: response => {
      let headers : @catalog.HeaderObservation = { entries: response.headers, }
      if response.accepted && response.status == 200 {
        Ok(@catalog.rate_limit_basis(headers))
      } else {
        Err(Rejected(@catalog.classify_failure(response.status, headers)))
      }
    },
    exhausted: quota => quota.remaining is Some(0L),
  }
}

///|
/// Retire codec state separately from the Host's transport and RowRun owner.
pub fn GitHubRead::retire(self : Self) -> Bool {
  if self.lifecycle is Running {
    return false
  }
  self.lifecycle = Retired
  if self.child is Some(decoder) {
    (decoder.retire)()
  }
  if self.comments is Some(original) {
    @catalog.issue_comments_read_close(original)
  }
  self.child = None
  self.pending = None
  self.comments = None
  true
}

///|
pub async fn[Cause] GitHubRead::run(
  self : Self,
  http : @http.Http[Cause],
  custody : @progress.Custody[Array[Json], Cause],
) -> Result[
  Array[@progress.AcceptedPage],
  @progress.Stopped[Issue, @catalog.RateLimitBasis, Cause],
] noraise {
  guard self.lifecycle is Unused else {
    return Err({
      issue: Provider(Decode(InvalidResponse), None),
      accepted: [],
      unfetched: { after: None, page: 1, },
    })
  }
  self.lifecycle = Running
  defer {
    self.lifecycle = Finished
  }
  @progress.read(
    self.declaration(),
    {
      max_requests: self.limits.max_requests,
      max_rows: self.limits.max_rows.to_int64(),
    },
    http,
    custody,
  )
}
