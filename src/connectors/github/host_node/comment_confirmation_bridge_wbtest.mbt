///|
fn bridge_confirmation_body(
  node_id~ : String = "IC_original",
  comment_id~ : String = "7",
  subject_id~ : String = "I_original",
) -> Bytes {
  @utf8.encode(
    (
      {
        "data": {
          "node": {
            "__typename": "IssueComment",
            "id": Json(node_id),
            "fullDatabaseId": Json(comment_id),
            "body": Json(
              "logical\n\n<!-- actql:effect:sha256:" + "a".repeat(64) + " -->",
            ),
            "issue": { "__typename": "Issue", "id": Json(subject_id) },
            "repository": {
              "__typename": "Repository",
              "id": "R_original",
              "databaseId": 13,
              "nameWithOwner": "o/r",
            },
          },
        },
      } : Json).stringify(),
  )
}

///|
test "comment confirmation bridge returns only matched original provider DATA" {
  let original = bridge_confirmation_body()
  let projected = github_comment_confirmation_json(
    original,
    10000,
    500,
    16,
    "7",
    "IC_original",
    "I_original",
    "R_original",
    13.0,
    "o/r",
    "logical",
    "sha256:" + "a".repeat(64),
  )
  let expected : Json = {
    "subject_id": "I_original",
    "observation": {
      "kind": "typed-success-response",
      "outcome": {
        "state": "applied",
        "action": "created",
        "result": { "id": "7", "node_id": "IC_original" },
      },
    },
  }
  let actual = @json.parse(projected) catch {
    _ => abort("invalid provider DATA JSON")
  }
  assert_eq(actual, expected)
  let foreign = github_comment_confirmation_json(
    original,
    10000,
    500,
    16,
    "7",
    "IC_original",
    "I_original",
    "R_original",
    13.0,
    "o/r",
    "logical",
    "sha256:" + "b".repeat(64),
  )
  assert_true(foreign.contains("refused"))
  assert_false(foreign.contains("\"observation\""))
}

///|
test "comment confirmation bridge refuses malformed decimal and lossy repository IDs" {
  let check = (comment : String, repository : Double) => {
    let projected = github_comment_confirmation_json(
      b"{}",
      10000,
      500,
      16,
      comment,
      "IC_original",
      "I_original",
      "R_original",
      repository,
      "o/r",
      "logical",
      "sha256:" + "a".repeat(64),
    )
    assert_true(projected.contains("InvalidResponse"))
    assert_false(projected.contains("\"observation\""))
  }
  for comment in ["", "0", "-1", "1.5", "01", "+1", "9223372036854775808"] {
    check(comment, 13.0)
  }
  for repository in [0.0, -1.0, 1.5, 2147483648.0, 0.0 / 0.0, 1.0 / 0.0] {
    check("7", repository)
  }
}

///|
test "comment confirmation bridge preserves exact opaque selector in its pure request" {
  let request = github_comment_confirmation_request_json("IC_original")
  assert_true(request.contains("ActqlConfirmComment"))
  assert_true(request.contains("IC_original"))
  assert_false(request.contains("mutation "))
  assert_true(github_comment_confirmation_request_json("").contains("refused"))
}

///|
test "the bounded confirmation reply covers the longest escaped original IDs" {
  let comment_node = "\u{1}".repeat(@catalog.max_comment_subject_units)
  let subject = "\u{2}".repeat(@catalog.max_comment_subject_units)
  let id = "9223372036854775807"
  let wire = github_comment_confirmation_json(
    bridge_confirmation_body(
      node_id=comment_node,
      comment_id=id,
      subject_id=subject,
    ),
    10000,
    500,
    16,
    id,
    comment_node,
    subject,
    "R_original",
    13.0,
    "o/r",
    "logical",
    "sha256:" + "a".repeat(64),
  )
  let (_, _, limits) = installed_standard_create_confirmed_construction_profile().unwrap()[5]
  assert_true(
    @source.parse_json_bytes(@utf8.encode(wire), limits.unwrap()) is Ok(_),
  )
  let expected : Json = {
    "subject_id": Json(subject),
    "observation": {
      "kind": "typed-success-response",
      "outcome": {
        "state": "applied",
        "action": "created",
        "result": { "id": Json(id), "node_id": Json(comment_node) },
      },
    },
  }
  let actual = @json.parse(wire) catch {
    _ => abort("invalid provider DATA JSON")
  }
  assert_eq(actual, expected)
}
