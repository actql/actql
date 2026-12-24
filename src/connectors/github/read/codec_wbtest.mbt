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
      max_subjects: 1,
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
  let plan = read.declaration()
  let page = (plan.accept)(test_receipt(native_pull_request_bridge_body()), 2).unwrap()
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
  assert_true((plan.next)(None) is Err(_))
}

///|
test "PullRequest read refuses a foreign repository before exposing a page" {
  let foreign = pr_read("R_OTHER").declaration()
  assert_true(
    (foreign.accept)(test_receipt(native_pull_request_bridge_body()), 2)
    is Err(Decode(IdRepresentationChanged)),
  )
  let bound = pr_read("R_A").declaration()
  let body = try! @utf8.decode((bound.next)(None).unwrap().unwrap().body)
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
fn comments_read(max_requests : Int32, max_subjects : Int32) -> GitHubRead {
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
      max_subjects,
    },
  )
}

///|
test "comment read projects exactly six Source columns and preserves Int64 identity" {
  let read = comments_read(20, 10)
  let plan = read.declaration()
  (plan.next)(None).unwrap().unwrap() |> ignore
  assert_true(
    (plan.accept)(test_receipt(comment_bridge_subject_body()), 19)
    is Ok(Observation),
  )
  (plan.next)(None).unwrap().unwrap() |> ignore
  let page = (plan.accept)(test_receipt(comment_bridge_page_body()), 18).unwrap()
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
  assert_true((plan.next)(None) is Err(_))
}

///|
test "comment read refuses absent request and subject limits before sending" {
  assert_true(
    (comments_read(0, 10).declaration().next)(None)
    is Err(Decode(InvalidResponse)),
  )
  assert_true(
    (comments_read(20, 0).declaration().next)(None)
    is Err(Decode(InvalidResponse)),
  )
}

///|
async test "GitHub 429 and a quota-marked 403 stop the actual reader" {
  for status in [429, 403] {
    let sent = Ref(0)
    let outcome = pr_read("R_A").run(
      (_, _) => {
        sent.val += 1
        Ok({
          response: {
            accepted: false,
            status,
            headers: [("x-ratelimit-remaining", "0"), ("retry-after", "13")],
            body: b"",
          },
          use_cid: "refused",
        })
      },
      {
        current: () => Ok(()),
        observe: () => Err("unexpected observation"),
        consume: (_, _) => Err("unexpected page"),
      },
    )
    guard outcome
      is Err(
        {
          issue: Provider(Rejected(RateLimited(basis)), _),
          accepted,
          unfetched: { after: None, page: 1, },
        },
      ) else {
      abort("expected a provider rate-limit refusal")
    }
    assert_eq(basis.remaining, Some(0L))
    assert_eq(accepted.length(), 0)
    assert_eq(sent.val, 1)
  }
}

///|
async test "GitHub errors in HTTP 200 refuse the actual reader before custody" {
  let sent = Ref(0)
  let outcome = pr_read("R_A").run(
    (_, _) => {
      sent.val += 1
      Ok(
        test_receipt(
          b"{\"data\":null,\"errors\":[{\"type\":\"FORBIDDEN\",\"message\":\"refused\"}]}",
        ),
      )
    },
    {
      current: () => Ok(()),
      observe: () => Err("unexpected observation"),
      consume: (_, _) => Err("unexpected page"),
    },
  )
  assert_true(
    outcome
    is Err(
      {
        issue: Provider(Decode(Errors(_)), _),
        accepted: [],
        unfetched: { after: None, page: 1, },
      },
    ),
  )
  assert_eq(sent.val, 1)
}

///|
async test "GitHub retains the listing receipt when a child exhausts quota" {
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
  let requests : Array[String] = []
  let returned : Array[Array[Json]] = []
  let reader = pr_read("R_A")
  let result : Result[
    Array[@progress.AcceptedPage],
    @progress.Stopped[Issue, @catalog.RateLimitBasis, Unit],
  ] = reader.run(
    (request, ordinal) => {
      requests.push(try! @utf8.decode(request.body))
      if ordinal == 0 {
        Ok({ ..test_receipt(@utf8.encode(listing)), use_cid: "listing", })
      } else {
        Ok({
          response: {
            accepted: true,
            status: 200,
            headers: [("x-ratelimit-remaining", "0")],
            body: @utf8.encode(child),
          },
          use_cid: "child",
        })
      }
    },
    {
      current: () => Ok(()),
      observe: () => Ok(()),
      consume: (rows, _) => {
        returned.push(rows)
        Ok(())
      },
    },
  )
  guard result is Err({ issue: RateLimited(basis), accepted, unfetched, }) else {
    abort("expected quota exhaustion after the retained page")
  }
  assert_eq(basis.remaining, Some(0L))
  assert_eq(requests.length(), 2)
  assert_true(requests[0].contains("query ActqlPullRequests("))
  assert_true(requests[1].contains("query ActqlPullRequestLabels("))
  assert_eq(accepted.length(), 1)
  assert_eq(accepted[0].use_cid, "listing")
  assert_eq(accepted[0].rows, 1)
  assert_eq(unfetched.after, Some("next-page"))
  assert_eq(unfetched.page, 2)
  assert_eq(returned.length(), 1)
  assert_true(reader.child is None)
  assert_true(
    Json(returned[0]).stringify().contains("\"labels\":[\"first\",\"second\"]"),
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
  let request = (read.declaration().next)(None).unwrap().unwrap()
  assert_eq(request.response_headers, @catalog.response_headers)
}
