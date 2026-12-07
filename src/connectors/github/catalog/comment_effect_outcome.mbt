///|
/// A Created reply supplies evidence for an independently authorized
/// confirmation. An unknown reply never proves refusal or success.
pub fn comment_effect_outcome(status : Int32, outcome : CommentOutcome) -> Json {
  match outcome {
    Created(id~, node_id~) =>
      {
        "kind": "provider-response",
        "providerEvidence": {
          "kind": "CreatedComment",
          "comment_id": Json::number(id.to_double()),
          "node_id": Json(node_id),
        },
      }
    Refused(status~) =>
      comment_refusal("GitHubCommentRefused", { "http_status": Json(status) })
    Rejected(kind~) =>
      comment_refusal("GitHubCommentRejected", {
        "http_status": Json(status),
        "type": Json(kind),
      })
    Unknown =>
      {
        "kind": Json(
          if status >= 200 && status < 300 {
            "unclassified-response"
          } else {
            "provider-response"
          },
        ),
      }
  }
}

///|
fn comment_refusal(code : String, details : Json) -> Json {
  {
    "kind": "typed-failure-response",
    "outcome": {
      "state": "failed",
      "error": {
        "code": Json(code),
        "message": "GitHub did not create the comment",
        "details": details,
      },
    },
  }
}
