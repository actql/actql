///|
fn native_pull_request_bridge_body() -> Bytes {
  @utf8.encode(
    "{\"data\":{\"node\":{\"__typename\":\"Repository\",\"id\":\"R_A\",\"databaseId\":1296269,\"nameWithOwner\":\"octo/hello\",\"pullRequests\":{\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null},\"nodes\":[{\"__typename\":\"PullRequest\",\"number\":2147483647,\"id\":\"PR_A\",\"title\":\"original\",\"state\":\"MERGED\",\"body\":\"\",\"author\":null,\"assignees\":{\"totalCount\":0,\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null},\"nodes\":[]},\"labels\":{\"totalCount\":0,\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null},\"nodes\":[]},\"comments\":{\"totalCount\":2147483647},\"milestone\":{\"title\":\"2\"},\"createdAt\":\"2026-10-01T00:00:00Z\",\"updatedAt\":\"2026-10-02T00:00:00Z\",\"closedAt\":\"2026-10-02T00:00:00Z\",\"url\":\"https://github.com/octo/hello/pull/2147483647\",\"baseRefName\":\"main\",\"headRefName\":\"deleted/original\",\"isDraft\":false,\"mergeable\":\"UNKNOWN\",\"mergedAt\":\"2026-10-02T00:00:00Z\",\"mergedBy\":{\"login\":\"octo\"},\"reviewDecision\":\"APPROVED\"}]}}}}",
  )
}

///|
fn comment_bridge_subject_body() -> Bytes {
  @utf8.encode(
    "{\"data\":{\"node\":{\"__typename\":\"Repository\",\"id\":\"R_original\",\"databaseId\":13,\"nameWithOwner\":\"o/r\",\"issues\":{\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null},\"nodes\":[{\"__typename\":\"Issue\",\"id\":\"S_original\",\"number\":7,\"updatedAt\":\"2026-10-01T00:00:00Z\",\"comments\":{\"totalCount\":1}}]}}}}",
  )
}

///|
fn comment_bridge_page_body() -> Bytes {
  let repo = "{\"__typename\":\"Repository\",\"id\":\"R_original\",\"databaseId\":13,\"nameWithOwner\":\"o/r\"}"
  @utf8.encode(
    "{\"data\":{\"node\":{\"__typename\":\"Issue\",\"id\":\"S_original\",\"number\":7,\"updatedAt\":\"2026-10-01T00:00:00Z\",\"repository\":" +
    repo +
    ",\"comments\":{\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null},\"nodes\":[{\"__typename\":\"IssueComment\",\"id\":\"IC_not_public_key\",\"fullDatabaseId\":\"9007199254740993\",\"author\":null,\"body\":\" é \",\"createdAt\":\"2026-10-01T00:00:00Z\",\"updatedAt\":\"2026-10-01T00:00:00Z\",\"repository\":" +
    repo +
    "}]}}}}",
  )
}

///|
fn pr_read(node_id : String) -> GitHubRead {
  GitHubRead::new(
    { node_id, database_id: 1296269L, name_with_owner: "octo/hello", },
    PullRequests({ state: "merged", labels: [], }),
    {
      page_size: 100,
      max_requests: 3,
      max_rows: 100,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 32,
      max_request_bytes: 16384,
    },
  )
}

///|
fn test_receipt(body : Bytes) -> @http.Receipt {
  {
    response: { accepted: true, status: 200, headers: [], body, },
    use_cid: "original-use",
  }
}

///|
test "PullRequest read emits all declared fields without coercing native identities" {
  let read = pr_read("R_A")
  let page = read
    .accept(test_receipt(native_pull_request_bridge_body()), 2)
    .unwrap()
  guard page is Rows(rows, 1, Done, "original-use") else {
    abort("expected a completed page")
  }
  let expected : Json = [
    {
      "number": "2147483647",
      "node_id": "PR_A",
      "title": "original",
      "state": "merged",
      "state_reason": Json::null(),
      "body": "",
      "author": Json::null(),
      "assignees": [],
      "labels": [],
      "url": "https://github.com/octo/hello/pull/2147483647",
      "comments": "2147483647",
      "milestone": "2",
      "created_at": "2026-10-01T00:00:00.000Z",
      "updated_at": "2026-10-02T00:00:00.000Z",
      "closed_at": "2026-10-02T00:00:00.000Z",
      "base": "main",
      "head": "deleted/original",
      "draft": false,
      "mergeable": Json::null(),
      "merged_at": "2026-10-02T00:00:00.000Z",
      "merged_by": "octo",
      "review_decision": "approved",
    },
  ]
  assert_eq(Json(rows), expected)
  assert_true(read.retire())
  assert_true(read.request_body(None) is Err(_))
}

///|
test "PullRequest read refuses a foreign repository before exposing a page" {
  let foreign = pr_read("R_OTHER")
  assert_true(
    foreign.accept(test_receipt(native_pull_request_bridge_body()), 2)
    is Err(Decode(IdRepresentationChanged)),
  )
  let bound = pr_read("R_A")
  let body = try! @utf8.decode(bound.request_body(None).unwrap().unwrap())
  let inner : Json = @json.parse(body)
  guard inner is Object(payload) else { abort("invalid request body") }
  let variables : Json = {
    "id": "R_A",
    "first": 100,
    "after": Json::null(),
    "states": ["MERGED"],
    "labels": Json::null(),
  }
  assert_eq(payload.get("variables"), Some(variables))
  assert_true(body.contains("query ActqlPullRequests("))
  assert_true(!body.contains("stateReason"))
}

///|
fn comments_read(max_requests : Int32) -> GitHubRead {
  GitHubRead::new(
    { node_id: "R_original", database_id: 13L, name_with_owner: "o/r", },
    Comments,
    {
      page_size: 100,
      max_requests,
      max_rows: 10,
      max_bytes: 65536,
      max_nodes: 1000,
      max_depth: 32,
      max_request_bytes: 16384,
    },
  )
}

///|
test "comment read projects exactly six Source columns and preserves Int64 identity" {
  let read = comments_read(20)
  read.request_body(None).unwrap().unwrap() |> ignore
  assert_true(
    read.accept(test_receipt(comment_bridge_subject_body()), 19)
    is Ok(Observation),
  )
  read.request_body(None).unwrap().unwrap() |> ignore
  let page = read.accept(test_receipt(comment_bridge_page_body()), 18).unwrap()
  guard page is Rows(rows, 1, More, "original-use") else {
    abort("expected one comment page")
  }
  let expected : Json = [
    {
      "id": "9007199254740993",
      "subject_number": "7",
      "author": Json::null(),
      "body": " é ",
      "created_at": "2026-10-01T00:00:00.000Z",
      "updated_at": "2026-10-01T00:00:00.000Z",
    },
  ]
  let wire = Json(rows).stringify()
  assert_eq(Json(rows), expected)
  assert_false(wire.contains("IC_not_public_key"))
  assert_false(wire.contains("node_id"))
  assert_true(read.retire())
  assert_true(read.request_body(None) is Err(_))
}

///|
test "comment read refuses an absent request limit before sending" {
  assert_true(
    comments_read(0).request_body(None) is Err(Decode(InvalidResponse)),
  )
}

///|
test "GitHub GraphQL error body refuses the codec before it emits rows" {
  let read = pr_read("R_A")
  read.request_body(None).unwrap().unwrap() |> ignore
  assert_true(
    read.accept(
      test_receipt(
        b"{\"data\":null,\"errors\":[{\"type\":\"FORBIDDEN\",\"message\":\"refused\"}]}",
      ),
      2,
    )
    is Err(Decode(Errors(_))),
  )
}

///|
test "GitHub pull request labels finish the original page before its next cursor" {
  let original = try! @utf8.decode(native_pull_request_bridge_body())
  let listing = original
    .replace(
      old="\"pullRequests\":{\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null}",
      new="\"pullRequests\":{\"pageInfo\":{\"hasNextPage\":true,\"endCursor\":\"next-page\"}",
    )
    .replace(
      old="\"labels\":{\"totalCount\":0,\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null},\"nodes\":[]}",
      new="\"labels\":{\"totalCount\":2,\"pageInfo\":{\"hasNextPage\":true,\"endCursor\":\"more-labels\"},\"nodes\":[{\"name\":\"first\"}]}",
    )
  let child =
    #|{"data":{"node":{"__typename":"Repository","id":"R_A","databaseId":1296269,"nameWithOwner":"octo/hello","pullRequest":{"__typename":"PullRequest","number":2147483647,"id":"PR_A","updatedAt":"2026-10-02T00:00:00Z","labels":{"totalCount":2,"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[{"name":"second"}]}}}}}
  let reader = pr_read("R_A")
  let request = try! @utf8.decode(reader.request_body(None).unwrap().unwrap())
  assert_true(request.contains("query ActqlPullRequests("))
  assert_true(
    reader.accept(test_receipt(@utf8.encode(listing)), 2) is Ok(ContinuePage),
  )
  let request = try! @utf8.decode(reader.request_body(None).unwrap().unwrap())
  assert_true(request.contains("query ActqlPullRequestLabels("))
  guard reader.accept(test_receipt(@utf8.encode(child)), 1)
    is Ok(Rows(rows, 1, Cursor("next-page"), _)) else {
    abort("expected one complete pull request page")
  }
  assert_true(reader.child is None)
  assert_true(
    Json(rows).stringify().contains("\"labels\":[\"first\",\"second\"]"),
  )
  assert_true(reader.retire())
}

///|
test "the generated GitHub Acquisition registers its original factory and response headers" {
  let bundle = acquisition_bundle((_, registration) => {
    (
      @connector.capability_registration_selection_key(registration),
      pr_read("R_A"),
    )
  })
  let profiles = @connector.install_acquisition_profiles([bundle], 1, 16).unwrap()
  assert_eq(ACQUISITION_REVISION, "github/0.1")
  assert_true(profiles.select("github/0.1") is None)
  guard profiles.select(ACQUISITION_PROFILE) is Some(("github", read)) else {
    abort("expected the registered GitHub reader")
  }
  let request = try! @utf8.decode(read.request_body(None).unwrap().unwrap())
  assert_true(request.contains("query ActqlPullRequests("))
  assert_eq(acquisition_response_headers, @catalog.response_headers)
}
