///|
async test "the Salesforce CLI token is bounded to the adopted alias and org before and after resolution" {
  let command = salesforce_query_command_credential(
    test_publication_site(1),
    "fixture",
    "user@example.invalid",
  ).unwrap()
  let display = @utf8.encode(
    (
      #|{"status":0,"result":{"alias":"fixture","id":"00D000000000001EAA","username":"user@example.invalid","instanceUrl":"https://127.0.0.1:62618/","connectedStatus":"Connected"}}
    ),
  )
  let foreign = @utf8.encode(
    (
      #|{"status":0,"result":{"alias":"fixture","id":"00D000000000002EAA","username":"user@example.invalid","instanceUrl":"https://127.0.0.1:62618/","connectedStatus":"Connected"}}
    ),
  )
  let token = @utf8.encode(
    (
      #|{"status":0,"result":{"accessToken":"fixture-token"}}
    ),
  )
  for
    (first, after, expected, count) in [
      (display, display, Some("fixture-token"), 3),
      (foreign, display, None, 1),
      (display, foreign, None, 3),
    ] {
    let calls = Ref(0)
    let returned = Ref(0)
    let actual = command.refresh(
      fn(program, arguments, environment) {
        guard program == "sf" &&
          environment.get("SF_TEMP_SHOW_SECRETS") == Some("false") else {
          return None
        }
        calls.val += 1
        match (calls.val, arguments.to_owned()) {
          (1, ["org", "display", "--target-org", "fixture", "--json"]) =>
            Some(first)
          (
            2,
            [
              "org",
              "auth",
              "show-access-token",
              "--target-org",
              "user@example.invalid",
              "--json",
            ],
          ) => Some(token)
          (3, ["org", "display", "--target-org", "fixture", "--json"]) =>
            Some(after)
          _ => None
        }
      },
      _ => returned.val += 1,
    )
    assert_eq(actual, expected)
    assert_eq(calls.val, count)
    assert_eq(returned.val, count)
  }
}
