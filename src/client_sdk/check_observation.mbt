///|
/// Bind a Check report to the exact documents captured for this request.
/// Measurements are supplied by the owner of the detached caller data.
pub fn check_observation_inputs_match(
  expected_scope : String,
  observed_scope : String,
  observed_count : Int32,
  prepare_submitted : () -> Int32,
  observed : (Int32) -> (String, String, Double),
  submitted : (String) -> (String, Double)?,
) -> Bool {
  guard expected_scope == observed_scope &&
    prepare_submitted() == observed_count else {
    return false
  }
  for index in 0..<observed_count {
    let (name, kind, bytes) = observed(index)
    guard submitted(name) == Some((kind, bytes)) else { return false }
  }
  true
}
