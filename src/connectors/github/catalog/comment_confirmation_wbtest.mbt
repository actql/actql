///|
fn confirmation_repository() -> GraphqlRepository {
  { node_id: "R_original", database_id: 13L, name_with_owner: "o/r", }
}

///|
fn confirmation_reply(
  content : String,
  node_id~ : String = "IC_original",
  id~ : String = "7",
  subject~ : String = "I_original",
  repository~ : String = "R_original",
  kind~ : String = "IssueComment",
) -> String {
  (
    {
      "data": {
        "node": {
          "__typename": Json(kind),
          "id": Json(node_id),
          "fullDatabaseId": Json(id),
          "body": Json(content),
          "issue": { "__typename": "Issue", "id": Json(subject) },
          "repository": {
            "__typename": "Repository",
            "id": Json(repository),
            "databaseId": 13,
            "nameWithOwner": "o/r",
          },
        },
      },
    } : Json).stringify()
}

///|
fn confirm_comment(
  reply : String,
  logical : String,
  tag~ : String = "sha256:" + "a".repeat(64),
) -> Result[ConfirmedComment, GraphqlResponseIssue] {
  project_comment_confirmation_response(
    @utf8.encode(reply),
    { max_bytes: 100000, max_nodes: 1000, max_depth: 32, max_rows: 1, },
    7L,
    "IC_original",
    "I_original",
    confirmation_repository(),
    logical,
    tag,
  )
}

///|
test "saved comment request preserves exact bytes and its original authorization" {
  let origin = "https://api.github.test"
  let subject = "I_original"
  let logical = " e\u{301}\r\n\u{1F600} "
  let tag = "sha256:" + "a".repeat(64)
  let request = finalize_comment_request(origin, subject, logical, tag).unwrap()
  let body = @utf8.encode(request.body)
  let limits : PageLimits = {
    max_bytes: body.length(),
    max_nodes: 1000,
    max_depth: 32,
    max_rows: 1,
  }
  assert_eq(
    admit_original_marked_comment_request(
      body,
      limits,
      origin,
      request.request_cid,
      subject,
      logical,
      tag,
    ),
    Ok(()),
  )
  let approved : OriginalCommentBinding = {
    version: comment_request_version,
    origin,
    verb: "POST",
    path: "/graphql",
    subject_id: subject,
    logical_body: logical,
    request_tag: tag,
  }
  assert_eq(
    admit_bound_original_comment(
      body,
      limits,
      approved,
      approved,
      request.request_cid,
    ),
    Ok(()),
  )
  for
    foreign in [
      { ..approved, request_tag: "sha256:" + "b".repeat(64), },
      { ..approved, origin: "https://foreign.example", },
      { ..approved, logical_body: " é\r\n\u{1F600} ", },
    ] {
    assert_eq(
      admit_bound_original_comment(
        body,
        limits,
        foreign,
        approved,
        request.request_cid,
      ),
      Err(BindingChanged),
    )
  }
  let changed = @utf8.encode(request.body + " ")
  let roomy = { ..limits, max_bytes: changed.length(), }
  assert_eq(
    admit_original_marked_comment_request(
      changed,
      roomy,
      origin,
      request.request_cid,
      subject,
      logical,
      tag,
    ),
    Err(BindingChanged),
  )
  let wrong_text = " é\r\n\u{1F600} "
  let substituted = finalize_comment_request(origin, subject, wrong_text, tag).unwrap()
  assert_eq(
    admit_original_marked_comment_request(
      @utf8.encode(substituted.body),
      roomy,
      origin,
      substituted.request_cid,
      subject,
      logical,
      tag,
    ),
    Err(BindingChanged),
  )
  assert_eq(
    admit_original_marked_comment_request(
      changed,
      limits,
      origin,
      request.request_cid,
      subject,
      logical,
      tag,
    ),
    Err(BudgetExceeded),
  )
}

///|
test "comment confirmation requests only the original opaque comment" {
  let expected : Json = {
    "query": "query ActqlConfirmComment($id: ID!) { node(id: $id) { __typename ... on IssueComment { id fullDatabaseId body issue { __typename id } repository { __typename id databaseId nameWithOwner } } } }",
    "variables": { "id": "IC_original" },
  }
  assert_eq(
    comment_confirmation_request("IC_original"),
    Ok(expected.stringify()),
  )
  assert_eq(comment_confirmation_request(""), Err(InvalidSubjectId))
  assert_eq(
    comment_confirmation_request("x".repeat(257)),
    Err(InvalidSubjectId),
  )
}

///|
test "comment confirmation requires exact original content and marker without normalization" {
  let logical = " e\u{301}\r\n\u{1F600} "
  let physical = logical +
    "\n\n<!-- actql:effect:sha256:" +
    "a".repeat(64) +
    " -->"
  let confirmed = confirm_comment(confirmation_reply(physical), logical).unwrap()
  assert_eq(confirmed, {
    id: 7L,
    node_id: "IC_original",
    subject_id: "I_original",
  })
  assert_eq(confirmed_comment_effect_outcome(confirmed), {
    "kind": "typed-success-response",
    "outcome": {
      "state": "applied",
      "action": "created",
      "result": { "id": "7", "node_id": "IC_original" },
    },
  })
  assert_eq(
    confirm_comment(confirmation_reply(physical), " é\r\n\u{1F600} "),
    Err(BindingChanged),
  )
  assert_eq(
    confirm_comment(confirmation_reply(logical), logical),
    Err(BindingChanged),
  )
  assert_eq(
    confirm_comment(
      confirmation_reply(physical),
      logical,
      tag="sha256:" + "b".repeat(64),
    ),
    Err(BindingChanged),
  )
}

///|
test "comment confirmation preserves an explicitly empty logical body" {
  let physical = "\n\n<!-- actql:effect:sha256:" + "a".repeat(64) + " -->"
  assert_true(confirm_comment(confirmation_reply(physical), "") is Ok(_))
  assert_eq(
    confirm_comment(confirmation_reply(physical[2:].to_owned()), ""),
    Err(BindingChanged),
  )
}

///|
test "comment confirmation refuses a foreign comment subject repository or native kind" {
  let physical = "body\n\n<!-- actql:effect:sha256:" + "a".repeat(64) + " -->"
  for
    reply in [
      confirmation_reply(physical, node_id="IC_other"),
      confirmation_reply(physical, id="8"),
      confirmation_reply(physical, subject="I_other"),
      confirmation_reply(physical, repository="R_other"),
      confirmation_reply(physical, kind="PullRequestReviewComment"),
    ] {
    assert_true(confirm_comment(reply, "body") is Err(_))
  }
}

///|
test "comment confirmation never treats missing partial or malformed readback as no mutation" {
  for
    reply in [
      "{}", "{\"data\":{\"node\":null}}", "{\"errors\":[{\"type\":\"NOT_FOUND\",\"message\":\"missing\"}],\"data\":null}",
    ] {
    assert_true(confirm_comment(reply, "body") is Err(_))
  }
  assert_true(
    confirm_comment("{}", "body", tag="not-an-original-key") is Err(_),
  )
  assert_true(
    confirm_comment("{}", "x".repeat(max_comment_characters))
    is Err(BudgetExceeded),
  )
  assert_true(
    project_comment_confirmation_response(
      b"{}",
      { max_bytes: 1, max_nodes: 1000, max_depth: 32, max_rows: 1, },
      7L,
      "IC_original",
      "I_original",
      confirmation_repository(),
      "body",
      "sha256:" + "a".repeat(64),
    )
    is Err(BudgetExceeded),
  )
}
