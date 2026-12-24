///|
test "Slack identity preserves the observed workspace and never infers it from display names" {
  let raw = @utf8.encode(
    "{\"ok\":true,\"team_id\":\"T-original\",\"user_id\":\"U-original\",\"team\":\"display\",\"bot_id\":\"B1\"}",
  )
  let identity = project_slack_workspace_identity(raw, 1024, 64, 8, 64).unwrap()
  assert_eq(identity.response_sha256, @sha.hex(raw))
  assert_eq(identity.user_id, "U-original")
  assert_true(slack_workspace_identity_matches(identity, "T-original"))
  assert_false(slack_workspace_identity_matches(identity, "display"))
  assert_false(slack_workspace_identity_matches(identity, "T-other"))
}

///|
test "Slack identity refuses errors absent or ambiguous original identity and malformed bytes" {
  for
    text in [
      "{}", "{\"ok\":false,\"team_id\":\"T1\",\"user_id\":\"U1\"}", "{\"ok\":true,\"team_id\":\"T1\"}",
      "{\"ok\":true,\"team_id\":null,\"user_id\":\"U1\"}", "{\"ok\":true,\"team_id\":\"\",\"user_id\":\"U1\"}",
      "{\"ok\":true,\"team_id\":\"T1\",\"user_id\":false}", "{\"ok\":true,\"team_id\":\"T1\",\"user_id\":\"U1\",\"error\":\"invalid_auth\"}",
      "{\"ok\":true,\"team_id\":\"T1\",\"team_id\":\"T2\",\"user_id\":\"U1\"}",
    ] {
    assert_true(
      project_slack_workspace_identity(@utf8.encode(text), 1024, 64, 8, 64)
      is Err(_),
    )
  }
}

///|
test "Slack identity checks actual byte tree and original identity bounds without truncating" {
  let raw = @utf8.encode("{\"ok\":true,\"team_id\":\"T1\",\"user_id\":\"U1\"}")
  for bounds in [(1, 64, 8, 64), (1024, 1, 8, 64), (1024, 64, 8, 1)] {
    assert_true(
      project_slack_workspace_identity(
        raw,
        bounds.0,
        bounds.1,
        bounds.2,
        bounds.3,
      )
      is Err(BudgetExceeded),
    )
  }
}

///|
test "Slack workspace observation uses the original text and admits both identities" {
  let check = fn(payload : Bytes, selected : String, max_bytes : Int32) {
    let input = @list.admit_response(payload, 1024, 64, 8).unwrap()
    slack_workspace_observation_matches(input.root, selected, name => {
      @list.bounded_identity_field(input.root, name, max_bytes)
    })
  }
  let original = @utf8.encode(
    (
      #|{"ok":true,"team_id":"é","user_id":"U1"}
    ),
  )
  assert_true(check(original, "é", 2) is Ok(true))
  assert_true(check(original, "e\u{0301}", 2) is Ok(false))
  assert_true(check(original, "é", 1) is Err(BudgetExceeded))
  let wide_user = @utf8.encode(
    (
      #|{"ok":true,"team_id":"é","user_id":"東京"}
    ),
  )
  assert_true(check(wide_user, "é", 5) is Err(BudgetExceeded))
  assert_true(check(wide_user, "é", 6) is Ok(true))
}
