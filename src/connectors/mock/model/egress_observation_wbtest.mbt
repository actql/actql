///|
test "Mock egress reports the selected region for the live typed-answer profile" {
  let profile = @environment.install_model_mock_profile({
    bodies: mock_answer_limits().document,
    contracts: { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
    max_work: 1000000,
  }).unwrap()
  let region = "host-local-fixture"
  assert_eq(
    observe_model_egress(profile, region),
    Some({
      classification: @environment.Public,
      region,
      provider_retention: false,
      training_use: false,
    }),
  )
  assert_true(@environment.retire_model_mock_profile(profile))
  assert_eq(observe_model_egress(profile, region), None)
}
