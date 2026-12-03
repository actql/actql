///|
fn legacy_diagnostic_count(value : StringView, limit : String) -> Bool {
  value.length() < limit.length() ||
  (value.length() == limit.length() && value.to_owned() <= limit)
}

///|
// The existing durable diagnostic formats are matched at compile time.
fn legacy_client_budget_message(message : String) -> Bool {
  if message ==
    "SERIALIZE row limit exceeded (serialize.row_limit). Reduce input rows or increase SERIALIZE OPTIONS max_rows." {
    return true
  }
  let view = message[:]
  lexmatch view {
    (
      re"^Execution failed: phase=local_managed_advance; task=" +
      (re"(?:0|[1-9][0-9]{0,9})" as task) +
      re"; cause=" +
      (re"[a-z_]+(?:\.[a-z_]+)*" as cause) +
      re"\. Original execution failure; resource quantities were not retained\.$",
      after=_,
    ) =>
      message.length() <= 512 &&
      cause.length() <= 96 &&
      legacy_diagnostic_count(task, "2147483647")
    (
      re"^Execution failed: phase=local_managed_advance; task=" +
      (re"(?:0|[1-9][0-9]{0,9})" as task) +
      re"; step=" +
      (re"(?:0|[1-9][0-9]{0,9})" as step) +
      re"; cause=" +
      (re"[a-z_]+(?:\.[a-z_]+)*" as cause) +
      re"\. Original execution failure; resource quantities were not retained\.",
      after=tail,
    ) => {
      if message.length() > 512 ||
        cause.length() > 96 ||
        !legacy_diagnostic_count(task, "2147483647") ||
        !legacy_diagnostic_count(step, "2147483647") {
        return false
      }
      if tail.is_empty() {
        return true
      }
      let max_units = 512 -
        "Execution failed: phase=local_managed_advance; task=2147483647; step=2147483647; cause=".length() -
        96 -
        ". Original execution failure; resource quantities were not retained.".length() -
        1
      guard tail.strip_prefix(" ") is Some(explanation) else { return false }
      explanation.length() > 0 &&
      explanation.length() <= max_units &&
      @execution.row_failure_diagnostic_explanation(cause.to_owned()) ==
      Some(explanation.to_owned())
    }
    (
      re"^Budget exceeded: phase=local_managed_advance; task=" +
      (re"(?:0|[1-9][0-9]{0,9})" as task) +
      re"; step=" +
      (re"(?:0|[1-9][0-9]{0,9})" as step) +
      re"; dimension=logical_work; requested_delta=unavailable; remaining=unavailable; policy=" +
      (re"(?:0|[1-9][0-9]{0,18})" as policy) +
      re"; unit=work_units; setting=(?:installation\.sourceFreeMaxWork|unavailable)\. Runtime logical work; requested and remaining quantities were not retained\.$",
      after=_,
    ) =>
      message.length() <= 512 &&
      legacy_diagnostic_count(task, "2147483647") &&
      legacy_diagnostic_count(step, "2147483647") &&
      legacy_diagnostic_count(policy, "9223372036854775807")
    (
      re"^Budget exceeded: phase=local_managed_advance; dimension=" +
      (re"(?:retained_bytes|execution_bytes)" as dimension) +
      re"; requested_delta=(?:0|[1-9][0-9]{0,18}|unavailable); remaining=(?:0|[1-9][0-9]{0,18}|unavailable); policy=(?:0|[1-9][0-9]{0,18}|unavailable); unit=logical_bytes; setting=installation\.requestMemory\." +
      (re"(?:retainedBytes|executionBytes)" as setting) +
      re"\. Logical quota, not process RSS\.$",
      after=_,
    ) =>
      if dimension == "retained_bytes" {
        setting == "retainedBytes"
      } else {
        setting == "executionBytes"
      }
    (
      re"^Budget exceeded: phase=local_managed_advance; dimension=(?:value_capture_work|control_work); requested_delta=(?:>=[1-9][0-9]{0,18}|unavailable); remaining=(?:0|[1-9][0-9]{0,18}|unavailable); policy=(?:0|[1-9][0-9]{0,18}|unavailable); unit=work_units; setting=installation\.sourceFreeMaxWork\. Runtime work, not Program parsing/checking\. A lower bound does not give the complete UTF8 demand\.$",
      after=_,
    ) => true
    _ => false
  }
}

///|
/// Recover only a known diagnostic from the same original Run and control.
fn client_retained_budget_failure_message(
  key : String,
  run_id : String,
  control : @canonical.CanonicalValue,
) -> String? {
  fn field(value, name) {
    match @canonical.object_field(value, name) {
      Some(@canonical.String(text)) => Some(text)
      _ => None
    }
  }
  guard field(control, "physical_stop") == Some("confirmed") &&
    @source.parse_json_bytes_preserving(@utf8.encode(key), {
      max_input_bytes: 100000,
      max_nodes: 10000,
      max_depth: 64,
    })
    is Ok(parsed) else {
    return None
  }
  let previous = @canonical.from_source(
    parsed,
    10000,
    64,
    100000,
    data_keys=true,
  ) catch {
    _ => return None
  }
  guard field(previous, "run_id") == Some(run_id) &&
    field(previous, "status") == Some("failed") &&
    @canonical.object_field(previous, "result_available")
    is Some(@canonical.Bool(false)) &&
    @canonical.object_field(previous, "next_action") is Some(action) &&
    field(action, "kind") == Some("none") &&
    @canonical.object_field(previous, "terminal_error") is Some(error) &&
    field(error, "code") == Some("ACTQL_E_UNPUBLISHED_RUN") &&
    field(error, "message") is Some(message) &&
    @canonical.object_field(previous, "control") is Some(original) &&
    @canonical.object_field_count(original) == Some(3) &&
    field(original, "physical_stop") == Some("confirmed") &&
    @canonical.object_field(original, "revision")
    is Some(@canonical.Number(revision)) &&
    @canonical.object_field(control, "revision")
    is Some(@canonical.Number(current_revision)) &&
    revision == current_revision &&
    @canonical.object_field(original, "cancellation_requested")
    is Some(@canonical.Bool(cancelled)) &&
    @canonical.object_field(control, "cancellation_requested")
    is Some(@canonical.Bool(current_cancelled)) &&
    cancelled == current_cancelled else {
    return None
  }
  if legacy_client_budget_message(message) {
    Some(message)
  } else {
    None
  }
}
