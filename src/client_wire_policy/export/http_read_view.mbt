///|
pub(all) struct HttpReadShapes {
  plan : (WireValue) -> Bool
  inspect : (WireValue) -> Bool
  explanation : (WireValue) -> Bool
  context : (WireValue) -> Bool
  staticExplanation : (WireValue) -> Bool
  sample : (WireValue) -> Bool
  withinLimits : (WireValue, WireValue) -> Bool
  control : (WireValue, WireValue) -> Bool
  resumeRef : (WireValue) -> WireValue
}

///|
#export_name("clientHttpViewIssue")
pub fn client_http_view_issue(
  operation : String,
  body : WireValue,
  expected : WireValue,
  view : WireValue,
  shapes : HttpReadShapes,
  encoded_bytes : () -> Double,
) -> String? {
  let (kind, valid) : (@policy.HttpReadView, Bool) = match operation {
    "run-plan" => (Plan, valid_run_reference_view(view, expected, shapes.plan))
    "inspect-run" =>
      (Inspect, valid_run_reference_view(view, expected, shapes.inspect))
    "run-explanation" =>
      (
        Explanation,
        valid_run_reference_view(view, expected, shapes.explanation),
      )
    "run-explanation-context" =>
      (Explanation, valid_run_reference_view(view, expected, shapes.context))
    "static-explanation" =>
      (StaticExplanation, (shapes.staticExplanation)(view))
    "run-sample" => {
      let valid = (shapes.sample)(view) &&
        (
          wire_string(wire_field(view, "state")) != "available" ||
          matches_run_reference(wire_field(view, "source"), expected)
        )
      (Sample, valid)
    }
    "lookup-control-operation" | "resume-run" => {
      let original = if operation == "resume-run" {
        (shapes.resumeRef)(wire_field(body, "command"))
      } else {
        wire_field(body, "operationRef")
      }
      let valid = matches_run_reference(original, expected) &&
        (shapes.withinLimits)(view, body) &&
        (shapes.control)(view, original)
      (Control, valid)
    }
    _ => return Some("InvalidClientRequest")
  }
  kind.issue(
    valid,
    wire_number(wire_field(body, "maxWireBytes")),
    encoded_bytes,
  )
}

///|
/// Both the saved receipt and its current observation must refer to the
/// original command. Both operation references have passed their DTO guards.
#export_name("sameControlOperationRef")
pub fn same_control_operation_ref(left : WireValue, right : WireValue) -> Bool {
  matches_run_reference(left, wire_field(right, "run_ref")) &&
  wire_equal(
    wire_field(left, "operation_id"),
    wire_field(right, "operation_id"),
  ) &&
  wire_equal(wire_field(left, "command_cid"), wire_field(right, "command_cid")) &&
  wire_equal(
    wire_field(left, "accepted_from_revision"),
    wire_field(right, "accepted_from_revision"),
  )
}
