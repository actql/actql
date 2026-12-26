///|
test "observation labels distinguish scopes from revision paths and keep the ASCII boundary" {
  let label = "0123456789abcdef".repeat(4)
  assert_true(valid_observation_label(label, revision=false))
  assert_false(valid_observation_label(label + "x", revision=true))
  assert_true(valid_observation_label("profile/v1.a_b-c", revision=true))
  assert_false(valid_observation_label("profile/v1.a_b-c", revision=false))
  for rejected in ["", "one\n", "one two", "〇", "a:b"] {
    assert_false(valid_observation_label(rejected, revision=true))
  }
}

///|
test "observation metadata admits only the supplied Ledger fields and available measures are supported" {
  let field = "actql.resource.example"
  let group = ObservationGroup::Attributes
  assert_false(group.names().contains(field))
  let allowed = group.names(resources=[field])
  assert_true(allowed.contains(field))
  for required in required_observation_attributes() {
    assert_true(allowed.contains(required))
  }
  let measures = ObservationGroup::Measurements
  for name in available_observation_measurements() {
    assert_true(measures.defaults().contains(name))
  }
  assert_true(measures.names().contains("cost"))
  assert_false(measures.supported("cost"))
  assert_false(measures.defaults().contains("cost"))
}
