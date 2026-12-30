///|
test "Check observation binds the original scope and exact measured documents" {
  let captures = Ref(0)
  let matches = (scope, documents : FixedArray[(String, String, Double)]) => {
    @client_sdk.check_observation_inputs_match(
      "bound_input",
      scope,
      documents.length(),
      () => {
        captures.val += 1
        2
      },
      index => documents[index],
      name => {
        match name {
          "source" => Some(("text", 11.0))
          "parameters" => Some(("structured", 9.0))
          _ => None
        }
      },
    )
  }
  let originals : FixedArray[(String, String, Double)] = [
    ("source", "text", 11.0),
    ("parameters", "structured", 9.0),
  ]
  assert_false(matches("template_only", originals))
  assert_eq(captures.val, 0)
  assert_true(matches("bound_input", originals))
  assert_false(matches("bound_input", [("source", "text", 11.0)]))
  assert_false(matches("bound_input", [("other", "text", 11.0), originals[1]]))
  assert_false(
    matches("bound_input", [("source", "structured", 11.0), originals[1]]),
  )
  assert_false(matches("bound_input", [("source", "text", 10.0), originals[1]]))
}
