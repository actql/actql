// GitHub's Issue read through the GraphQL API, bound to the published
// repository's global node ID. The connector sends only fixed, read-only
// documents; callers supply typed variables, never query text. Every page
// resolves the repository by `node(id:)`, so a different repository under the
// same name is never read. Node IDs are opaque strings and compared exactly.

///|
/// The fixed repository lookup used only by the explicit publication step.
pub let repository_query : String = "query ActqlRepository($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { __typename id databaseId nameWithOwner } }"

///|
/// The fixed Issue page read. The repository is resolved by its published
/// node ID on every page.
pub let issues_query : String = "query ActqlIssues($id: ID!, $first: Int!, $after: String, $states: [IssueState!], $labels: [String!], $since: DateTime) { node(id: $id) { __typename ... on Repository { id databaseId nameWithOwner issues(first: $first, after: $after, states: $states, labels: $labels, filterBy: {since: $since}) { pageInfo { hasNextPage endCursor } nodes { number id title state stateReason body author { login } assignees(first: 100) { totalCount pageInfo { hasNextPage endCursor } nodes { login } } labels(first: 100) { totalCount pageInfo { hasNextPage endCursor } nodes { name } } comments { totalCount } milestone { title } createdAt updatedAt closedAt url } } } } }"

///|
fn repository_name_valid(name : String) -> Bool {
  if name.is_empty() || name.length() > 100 || name == "." || name == ".." {
    return false
  }
  for index = 0; index < name.length(); index = index + 1 {
    let unit = name[index].to_int()
    if !((unit >= 65 && unit <= 90) ||
      (unit >= 97 && unit <= 122) ||
      (unit >= 48 && unit <= 57) ||
      unit == 46 ||
      unit == 95 ||
      unit == 45) {
      return false
    }
  }
  true
}

///|
/// Bounded, stateless validation of borrowed configuration Text only. No
/// locator, request, copy, holding, permission or repository binding is issued.
pub fn repository_access_valid(owner : String, name : String) -> Bool {
  repository_name_valid(owner) && repository_name_valid(name)
}

///|
fn optional_json(value : String?) -> Json {
  match value {
    Some(text) => Json(text)
    None => Json::null()
  }
}

///|
/// The JSON body of a publication lookup.
pub fn repository_request(owner : String, name : String) -> String {
  (
    {
      "query": Json(repository_query),
      "variables": { "owner": Json(owner), "name": Json(name) },
    } : Json).stringify()
}

///|
/// The Issue filters a read may carry. `state` is "open", "closed" or "all".
#derive(Eq, Debug)
pub(all) struct IssueFilters {
  state : String
  labels : Array[String]
  since : String?
}

///|
#derive(Eq, Debug)
pub(all) enum GraphqlRequestIssue {
  InvalidNodeId
  InvalidPageSize
  InvalidCursor
  InvalidState
  InvalidLabel
  InvalidSince
}

///|
/// The JSON body of one Issue page request: the fixed query with typed
/// variables only.
pub fn issues_request(
  node_id : String,
  first : Int32,
  after : String?,
  filters : IssueFilters,
) -> Result[String, GraphqlRequestIssue] {
  if node_id.is_empty() || node_id.length() > 256 {
    return Err(InvalidNodeId)
  }
  if first < 1 || first > 100 {
    return Err(InvalidPageSize)
  }
  if after is Some(cursor) && (cursor.is_empty() || cursor.length() > 1024) {
    return Err(InvalidCursor)
  }
  let states : Json = match filters.state {
    "open" => [Json("OPEN")]
    "closed" => [Json("CLOSED")]
    "all" => Json::null()
    _ => return Err(InvalidState)
  }
  if filters.labels.any(label => label.is_empty() || label.length() > 256) ||
    filters.labels.length() > 20 {
    return Err(InvalidLabel)
  }
  let since = match filters.since {
    Some(value) =>
      match canonical_timestamp(value) {
        Some(_) => Some(value)
        None => return Err(InvalidSince)
      }
    None => None
  }
  Ok(
    (
      {
        "query": Json(issues_query),
        "variables": {
          "id": Json(node_id),
          "first": Json(first),
          "after": optional_json(after),
          "states": states,
          "labels": if filters.labels.is_empty() {
            Json::null()
          } else {
            Json(filters.labels)
          },
          "since": optional_json(since),
        },
      } : Json).stringify(),
  )
}

///|
/// Why a GraphQL response is not an accepted page or repository. None of
/// these is a completed read: an HTTP 200 with `errors` or incomplete `data`
/// is refused, and a rate limit is a stop, never a retry.
#derive(Eq, Debug)
pub(all) enum GraphqlResponseIssue {
  InvalidResponse
  RateLimited
  Errors(String)
  RepositoryUnavailable
  SubjectUnavailable
  ForeignSubject
  WrongType(String)
  ForeignRepository
  IdRepresentationChanged
  BindingChanged
  MissingCursor
  BudgetExceeded
  Row(IssuePageIssue)
}

///|
/// A repository as one response states it.
#derive(Eq, Debug)
pub(all) struct GraphqlRepository {
  node_id : String
  database_id : Int64
  name_with_owner : String
}

///|
/// One accepted Issue page and its continuation.
#derive(Eq, Debug)
pub(all) struct GraphqlIssuePage {
  repository : GraphqlRepository
  rows : Array[IssueRow]
  pending_fields : Array[IssueFieldContinuation]
  has_next_page : Bool
  end_cursor : String?
}

///|
#derive(Eq, Debug)
pub(all) struct IssueFieldContinuation {
  row_index : Int32
  field : String
  after : String
  total_count : Int64
}

///|
fn graphql_text_connection(
  object : @decode.ObjectView,
  name : String,
  item_name : String,
  body : Bytes,
  max_bytes : Int32,
) -> Result[(Array[String], String?, Int64), IssuePageIssue] {
  let cursor = match required_field(object, name) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.open_object(cursor) is Ok(connection) else {
    return Err(InvalidField(name))
  }
  let values = match object_text_array(connection, "nodes", item_name) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if values.length() > 100 {
    return Err(InvalidField(name))
  }
  let total = match
    required_integer(connection, "totalCount", body, max_bytes) {
    Ok(value) if value >= values.length().to_int64() && value <= 2147483647L =>
      value
    _ => return Err(InvalidField(name))
  }
  guard @decode.lookup(connection, "pageInfo") is Some(info_cursor) &&
    @decode.open_object(info_cursor) is Ok(info) &&
    @decode.lookup(info, "hasNextPage") is Some(next_cursor) &&
    @decode.boolean(next_cursor) is Ok(has_next) else {
    return Err(InvalidField(name))
  }
  let after = match nullable_text(info, "endCursor") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if has_next {
    match after {
      Some(value) if !value.is_empty() &&
        value.length() <= 1024 &&
        !values.is_empty() &&
        values.length().to_int64() < total => Ok((values, Some(value), total))
      _ => Err(InvalidField(name))
    }
  } else {
    Ok((values, None, total))
  }
}

///|
fn admit_body(
  body : Bytes,
  limits : PageLimits,
) -> Result[@decode.ObjectView, GraphqlResponseIssue] {
  if limits.max_bytes <= 0 ||
    limits.max_nodes <= 0 ||
    limits.max_depth <= 0 ||
    limits.max_rows <= 0 {
    return Err(InvalidResponse)
  }
  if body.length() > limits.max_bytes {
    return Err(BudgetExceeded)
  }
  guard @source.parse_json_bytes(body, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    })
    is Ok(root) &&
    @decode.open_object(root) is Ok(object) else {
    return Err(InvalidResponse)
  }
  // Any `errors` member refuses the response, even with `data`: partial
  // data is not a page. A rate limit is reported as such.
  match @decode.field(object, "errors") {
    Missing => ()
    _ => {
      guard @decode.lookup(object, "errors") is Some(errors) &&
        @decode.elements(errors) is Ok(items) &&
        !items.is_empty() else {
        return Err(InvalidResponse)
      }
      let mut kind = ""
      for item in items {
        if @decode.open_object(item) is Ok(error) &&
          @decode.lookup(error, "type") is Some(type_cursor) &&
          @decode.text(type_cursor) is Ok(text) {
          if text == "RATE_LIMITED" {
            return Err(RateLimited)
          }
          if kind.is_empty() {
            kind = text
          }
        }
      }
      return Err(Errors(if kind.is_empty() { "UNKNOWN" } else { kind }))
    }
  }
  guard @decode.lookup(object, "data") is Some(data) &&
    @decode.open_object(data) is Ok(data_object) else {
    return Err(InvalidResponse)
  }
  Ok(data_object)
}

///|
fn repository_of(
  object : @decode.ObjectView,
) -> Result[GraphqlRepository, GraphqlResponseIssue] {
  guard @decode.lookup(object, "__typename") is Some(type_cursor) &&
    @decode.text(type_cursor) is Ok(type_name) else {
    return Err(InvalidResponse)
  }
  if type_name != "Repository" {
    return Err(WrongType(type_name))
  }
  guard @decode.lookup(object, "id") is Some(id_cursor) &&
    @decode.text(id_cursor) is Ok(node_id) &&
    !node_id.is_empty() &&
    @decode.lookup(object, "databaseId") is Some(database_cursor) &&
    @decode.safe_integer(database_cursor) is Ok(database_id) &&
    database_id > 0L &&
    @decode.lookup(object, "nameWithOwner") is Some(name_cursor) &&
    @decode.text(name_cursor) is Ok(name_with_owner) else {
    return Err(InvalidResponse)
  }
  Ok({ node_id, database_id, name_with_owner, })
}

///|
/// Project a publication lookup: the repository named `owner/name` now.
pub fn project_repository_response(
  body : Bytes,
  limits : PageLimits,
) -> Result[GraphqlRepository, GraphqlResponseIssue] {
  let data = match admit_body(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match @decode.field(data, "repository") {
    Present(value) =>
      match @decode.open_object(value) {
        Ok(object) => repository_of(object)
        Err(_) => Err(InvalidResponse)
      }
    ExplicitNull => Err(RepositoryUnavailable)
    Missing => Err(InvalidResponse)
  }
}

///|
fn graphql_text(
  object : @decode.ObjectView,
  name : String,
) -> Result[String, IssuePageIssue] {
  match @decode.field(object, name) {
    Missing => Err(MissingRequiredField(name))
    ExplicitNull => Err(NullRequiredField(name))
    Present(value) =>
      match @decode.text(value) {
        Ok(text) => Ok(text)
        Err(_) => Err(InvalidField(name))
      }
  }
}

///|
fn graphql_timestamp(
  object : @decode.ObjectView,
  name : String,
  nullable : Bool,
) -> Result[String?, IssuePageIssue] {
  match @decode.field(object, name) {
    Missing => Err(MissingRequiredField(name))
    ExplicitNull =>
      if nullable {
        Ok(None)
      } else {
        Err(NullRequiredField(name))
      }
    Present(value) =>
      match @decode.text(value) {
        Ok(text) =>
          match canonical_timestamp(text) {
            Some(canonical) => Ok(Some(canonical))
            None => Err(InvalidField(name))
          }
        Err(_) => Err(InvalidField(name))
      }
  }
}

///|
fn graphql_comment_count(
  object : @decode.ObjectView,
  body : Bytes,
  max_bytes : Int32,
) -> Result[Int64, IssuePageIssue] {
  let cursor = match required_field(object, "comments") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.open_object(cursor) is Ok(connection) else {
    return Err(InvalidField("comments"))
  }
  guard @decode.lookup(connection, "totalCount") is Some(count) else {
    return Err(MissingRequiredField("comments"))
  }
  match original_integer(body, count, max_bytes) {
    Some(total) if total >= 0L && total <= 2147483647L => Ok(total)
    _ => Err(InvalidField("comments"))
  }
}

///|
/// One GraphQL Issue node as the same `issues` row the REST read produced.
/// See docs/reviews/2026-10-04-github-graphql-read.md for the field map.
fn graphql_issue_row(
  object : @decode.ObjectView,
  body_bytes : Bytes,
  max_bytes : Int32,
  pull_request~ : Bool = false,
) -> Result[(IssueRow, Array[(String, String, Int64)]), IssuePageIssue] {
  let number = match @decode.field(object, "number") {
    Present(value) =>
      match original_integer(body_bytes, value, max_bytes) {
        Some(number) if number > 0L && number <= 2147483647L => number
        _ => return Err(InvalidField("number"))
      }
    Missing => return Err(MissingRequiredField("number"))
    ExplicitNull => return Err(NullRequiredField("number"))
  }
  let node_id = match graphql_text(object, "id") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let title = match graphql_text(object, "title") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let state = match graphql_text(object, "state") {
    Ok("OPEN") => "open"
    Ok("CLOSED") => "closed"
    Ok("MERGED") if pull_request => "merged"
    Ok(_) => return Err(InvalidField("state"))
    Err(issue) => return Err(issue)
  }
  // The body is kept exactly as GitHub states it: an empty string stays an
  // empty string. GraphQL's `body` is non-null, so this read never yields a
  // NULL body (see docs/reviews/2026-10-04-github-graphql-read.md).
  let body = match graphql_text(object, "body") {
    Ok(text) => Some(text)
    Err(issue) => return Err(issue)
  }
  let author = match @decode.field(object, "author") {
    ExplicitNull => None
    Present(value) =>
      match @decode.open_object(value) {
        Ok(user) =>
          match graphql_text(user, "login") {
            Ok(login) => Some(login)
            Err(issue) => return Err(issue)
          }
        Err(_) => return Err(InvalidField("author"))
      }
    Missing => return Err(MissingRequiredField("author"))
  }
  // Issue-only stateReason is inapplicable to an admitted native PullRequest.
  // This is not a missing-field fallback for Issue or an authored write input.
  let state_reason = if pull_request {
    None
  } else {
    match nullable_text(object, "stateReason") {
      Ok(None) => None
      Ok(Some("COMPLETED")) => Some("completed")
      Ok(Some("DUPLICATE")) => Some("duplicate")
      Ok(Some("NOT_PLANNED")) => Some("not_planned")
      Ok(Some("REOPENED")) => Some("reopened")
      Ok(Some(_)) => return Err(InvalidField("stateReason"))
      Err(issue) => return Err(issue)
    }
  }
  let url = match required_text(object, "url") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let pending = []
  let arrays = []
  for (name, item_name) in [("assignees", "login"), ("labels", "name")] {
    let (values, after, total) = match
      graphql_text_connection(object, name, item_name, body_bytes, max_bytes) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match after {
      Some(cursor) => pending.push((name, cursor, total))
      None =>
        if values.length().to_int64() != total {
          return Err(InvalidField(name))
        }
    }
    arrays.push(values)
  }
  let milestone = match milestone_title(object) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let comments = match graphql_comment_count(object, body_bytes, max_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let created_at = match graphql_timestamp(object, "createdAt", false) {
    Ok(Some(value)) => value
    Ok(None) => return Err(NullRequiredField("createdAt"))
    Err(issue) => return Err(issue)
  }
  let updated_at = match graphql_timestamp(object, "updatedAt", false) {
    Ok(Some(value)) => value
    Ok(None) => return Err(NullRequiredField("updatedAt"))
    Err(issue) => return Err(issue)
  }
  let closed_at = match graphql_timestamp(object, "closedAt", true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    (
      {
        number,
        node_id,
        title,
        state,
        state_reason,
        assignees: arrays[0],
        labels: arrays[1],
        url,
        body,
        author,
        comments,
        milestone,
        created_at,
        updated_at,
        closed_at,
      },
      pending,
    ),
  )
}

///|
/// Project one Issue page of the repository published as
/// `expected_node_id`/`expected_database_id`/`expected_name_with_owner`.
/// The page is accepted only when the response resolves exactly that
/// repository: another repository is refused, the same repository under
/// another ID representation needs an explicit re-publication, and a renamed
/// or transferred repository needs an explicit re-binding.
fn project_issue_like_response(
  body : Bytes,
  limits : PageLimits,
  expected_node_id : String,
  expected_database_id : Int64,
  expected_name_with_owner : String,
  pull_requests : Bool,
) -> Result[
  (GraphqlIssuePage, Array[PullRequestNativeFields]),
  GraphqlResponseIssue,
] {
  let data = match admit_body(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let node = match @decode.field(data, "node") {
    Present(value) =>
      match @decode.open_object(value) {
        Ok(object) => object
        Err(_) => return Err(InvalidResponse)
      }
    // The published repository is gone or no longer readable: never fall
    // back to a name lookup.
    ExplicitNull => return Err(RepositoryUnavailable)
    Missing => return Err(InvalidResponse)
  }
  let repository = match repository_of(node) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if repository.database_id != expected_database_id {
    return Err(ForeignRepository)
  }
  if repository.node_id != expected_node_id {
    return Err(IdRepresentationChanged)
  }
  if repository.name_with_owner != expected_name_with_owner {
    return Err(BindingChanged)
  }
  let connection = if pull_requests { "pullRequests" } else { "issues" }
  guard @decode.lookup(node, connection) is Some(issues_cursor) &&
    @decode.open_object(issues_cursor) is Ok(issues) &&
    @decode.lookup(issues, "pageInfo") is Some(info_cursor) &&
    @decode.open_object(info_cursor) is Ok(info) &&
    @decode.lookup(info, "hasNextPage") is Some(next_cursor) &&
    @decode.boolean(next_cursor) is Ok(has_next_page) &&
    @decode.lookup(issues, "nodes") is Some(nodes_cursor) &&
    @decode.elements(nodes_cursor) is Ok(nodes) else {
    return Err(InvalidResponse)
  }
  let end_cursor = match @decode.field(info, "endCursor") {
    Present(value) =>
      match @decode.text(value) {
        Ok(text) if !text.is_empty() => Some(text)
        _ => return Err(InvalidResponse)
      }
    ExplicitNull => None
    Missing => return Err(InvalidResponse)
  }
  if has_next_page && end_cursor is None {
    return Err(MissingCursor)
  }
  if nodes.length() > limits.max_rows {
    return Err(BudgetExceeded)
  }
  let rows = []
  let native_fields = []
  let pending_fields = []
  for item in nodes {
    guard @decode.open_object(item) is Ok(object) else {
      return Err(InvalidResponse)
    }
    if pull_requests {
      match required_text(object, "__typename") {
        Ok("PullRequest") => ()
        Ok(other) => return Err(WrongType(other))
        Err(issue) => return Err(Row(issue))
      }
      match graphql_pull_request_fields(object) {
        Ok(value) => native_fields.push(value)
        Err(issue) => return Err(Row(issue))
      }
    }
    match
      graphql_issue_row(
        object,
        body,
        limits.max_bytes,
        pull_request=pull_requests,
      ) {
      Ok((row, pending)) => {
        for (field, after, total_count) in pending {
          pending_fields.push({
            row_index: rows.length(),
            field,
            after,
            total_count,
          })
        }
        rows.push(row)
      }
      Err(issue) => return Err(Row(issue))
    }
  }
  Ok(
    (
      { repository, rows, pending_fields, has_next_page, end_cursor, },
      native_fields,
    ),
  )
}

///|
/// Preserve the existing Issue admission and its exact wire projection.
pub fn project_issues_response(
  body : Bytes,
  limits : PageLimits,
  expected_node_id : String,
  expected_database_id : Int64,
  expected_name_with_owner : String,
) -> Result[GraphqlIssuePage, GraphqlResponseIssue] {
  project_issue_like_response(
    body, limits, expected_node_id, expected_database_id, expected_name_with_owner,
    false,
  ).map(value => value.0)
}
