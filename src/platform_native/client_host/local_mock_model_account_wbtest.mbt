///|
test "Mock Task borrowing requires the Account profile selected at adoption" {
  let current_profile = @authorization.local_mock_profile_identity()
  // The predecessor is an independently pinned, recognized Mock original.
  let previous_profile = {
    ..current_profile,
    profile_cid: "sha256:fe8f88f3465a18456678bf9bf32943dcc4e4a8654b6d449f0c6af174fffd7e3a",
  }
  let wire = @authorization.local_mock_account_configuration({
    account_id: "local-cli",
    principal: "local-cli",
    control_connection: "local",
    sources: [],
    model_tasks: [],
    request_target: None,
    update_target: None,
    signing_key_resource: None,
  }).unwrap()
  let current = @authorization.admit_account_configuration_json(wire).unwrap()
  let previous = @authorization.admit_account_configuration_json(
    wire.replace(
      old=current_profile.profile_cid,
      new=previous_profile.profile_cid,
    ),
  ).unwrap()
  assert_true(original_mock_account_matches(Ok(current), current_profile))
  assert_true(original_mock_account_matches(Ok(previous), previous_profile))
  assert_false(original_mock_account_matches(Ok(previous), current_profile))
  assert_false(original_mock_account_matches(Ok(current), previous_profile))
  assert_false(
    original_mock_account_matches(Err(ForeignAccount), current_profile),
  )
}
