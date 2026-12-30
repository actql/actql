///|
pub(all) struct SubmissionShapes {
  request : RequestShapes
  admission : (WireValue, WireValue) -> Bool
  held : (WireValue, String) -> Bool
  check : (WireValue) -> Bool
  outcome : (WireValue) -> Bool
  lookup : (WireValue) -> Bool
}

///|
extern "js" fn negative_zero(value : WireValue) -> Bool = "value => Object.is(value, -0)"

///|
#export_name("wireEpochOrder")
pub fn wire_epoch_order(value : WireValue) -> Bool {
  let start = wire_field(value, "notBefore")
  let end = wire_field(value, "expiresAt")
  !negative_zero(start) &&
  !negative_zero(end) &&
  wire_number(end) > wire_number(start)
}

///|
#export_name("wireSameSubmission")
pub fn wire_same_submission(left : WireValue, right : WireValue) -> Bool {
  guard response_same(left, right, "nonce") else { return false }
  let original = wire_field(left, "epoch")
  let actual = wire_field(right, "epoch")
  for
    name in [
      "version", "authorityScopeCid", "epochNonce", "notBefore", "expiresAt", "authenticator",
    ] {
    if !response_same(original, actual, name) {
      return false
    }
  }
  true
}

///|
fn same_submission_scope(left : WireValue, right : WireValue) -> Bool {
  response_same(
    wire_field(left, "epoch"),
    wire_field(right, "epoch"),
    "authorityScopeCid",
  )
}

///|
#export_name("wireSubmissionRestart")
pub fn wire_submission_restart(original : WireValue, fresh : WireValue) -> Bool {
  same_submission_scope(original, fresh) &&
  wire_number(wire_field(wire_field(original, "epoch"), "expiresAt")) <
  wire_number(wire_field(wire_field(fresh, "epoch"), "expiresAt"))
}

///|
fn SubmissionShapes::reference(
  self : Self,
  actual : WireValue,
  expected : WireValue,
) -> Bool {
  (self.request.submission)(actual) &&
  (self.request.submission)(expected) &&
  wire_same_submission(actual, expected)
}

///|
fn SubmissionShapes::history_matches(
  self : Self,
  actual : WireValue,
  expected : WireValue,
) -> Bool {
  if wire_undefined(actual) || wire_undefined(expected) {
    return wire_equal(actual, expected)
  }
  request_object(expected) &&
  response_same(actual, expected, "acknowledgement") &&
  self.reference(
    wire_field(actual, "submissionRef"),
    wire_field(expected, "submissionRef"),
  )
}

///|
#export_name("wireSubmitReply")
pub fn wire_submit_reply(
  shapes : SubmissionShapes,
  value : WireValue,
  selected : WireValue,
  id : String,
) -> Bool {
  if wire_string(optional_wire_field(value, "kind")) == "held" {
    (shapes.request.connection)(selected) && (shapes.held)(value, id)
  } else {
    (shapes.admission)(value, selected)
  }
}

///|
fn SubmissionShapes::facts(
  self : Self,
  value : WireValue,
  selected : WireValue,
  expected : WireValue,
  intent : WireValue,
) -> Bool {
  let history = wire_field(value, "unresolvedHistory")
  guard self.reference(wire_field(value, "submissionRef"), expected) &&
    (
      wire_undefined(intent) ||
      wire_equal(wire_field(value, "intentCid"), intent)
    ) &&
    (wire_undefined(history) || (self.request.restart)(history, expected)) else {
    return false
  }
  match wire_string(wire_field(value, "kind")) {
    "ready" => {
      let admission = wire_field(value, "admission")
      response_same(
        wire_field(admission, "ref"),
        wire_field(expected, "epoch"),
        "authorityScopeCid",
      ) &&
      (self.admission)(admission, selected)
    }
    "held" => {
      let held = wire_field(value, "held")
      (self.request.connection)(selected) &&
      (self.held)(held, wire_string(wire_field(expected, "nonce")))
    }
    _ => true
  }
}

///|
#export_name("wireSubmissionOutcome")
pub fn wire_submission_outcome(
  shapes : SubmissionShapes,
  value : WireValue,
  selected : WireValue,
  expected : WireValue,
  intent : WireValue,
  history : WireValue,
  provided : Bool,
) -> Bool {
  guard (shapes.outcome)(value) else { return false }
  let check = wire_field(value, "checkObservation")
  (wire_undefined(check) || (shapes.check)(check)) &&
  (
    !provided ||
    shapes.history_matches(wire_field(value, "unresolvedHistory"), history)
  ) &&
  shapes.facts(value, selected, expected, intent)
}

///|
#export_name("wireSubmissionLookup")
pub fn wire_submission_lookup(
  shapes : SubmissionShapes,
  value : WireValue,
  selected : WireValue,
  expected : WireValue,
) -> Bool {
  (shapes.lookup)(value) &&
  shapes.facts(value, selected, expected, missing_attachment())
}

///|
fn SubmissionShapes::attempt_matches(
  self : Self,
  value : WireValue,
  expected : WireValue,
) -> Bool {
  let actual = wire_field(value, "attemptRef")
  (self.request.attempt)(expected) &&
  (self.request.attempt)(actual) &&
  wire_string(wire_field(expected, "operation")) == "submit" &&
  response_same(actual, expected, "operation") &&
  response_same(actual, expected, "attemptId")
}

///|
#export_name("wireSubmissionAttempt")
pub fn wire_submission_attempt(
  shapes : SubmissionShapes,
  value : WireValue,
  selected : WireValue,
  expected : WireValue,
  intent : WireValue,
  attempt : WireValue,
  history : WireValue,
) -> Bool {
  guard (shapes.request.submission)(expected) &&
    shapes.attempt_matches(value, attempt) else {
    return false
  }
  let kind = wire_string(wire_field(value, "kind"))
  if kind == "recorded" || kind == "already_satisfied" {
    let outcome = wire_field(value, "outcome")
    return wire_submission_outcome(
        shapes, outcome, selected, expected, intent, history, true,
      ) &&
      (
        kind != "already_satisfied" ||
        wire_string(wire_field(outcome, "kind")) != "preparing"
      )
  }
  (
    kind == "refused" &&
    wire_string(wire_field(value, "reason")) == "authorization"
  ) ||
  (
    shapes.reference(wire_field(value, "submissionRef"), expected) &&
    wire_equal(wire_field(value, "intentCid"), intent)
  )
}

///|
/// Named requests may resolve to an earlier epoch in the same authority.
#export_name("wireNamedSubmissionAttempt")
pub fn wire_named_submission_attempt(
  shapes : SubmissionShapes,
  value : WireValue,
  selected : WireValue,
  name : WireValue,
  candidate : WireValue,
  intent : WireValue,
  attempt : WireValue,
) -> Bool {
  guard (shapes.request.connection)(selected) &&
    (shapes.request.submissionName)(name) &&
    (shapes.request.submission)(candidate) &&
    shapes.attempt_matches(value, attempt) &&
    wire_equal(wire_field(value, "requestName"), name) &&
    wire_equal(wire_field(value, "intentCid"), intent) else {
    return false
  }
  if wire_string(wire_field(value, "kind")) != "observed" {
    return true
  }
  let outcome = wire_field(value, "outcome")
  let original = wire_field(outcome, "submissionRef")
  guard (shapes.request.submission)(original) &&
    same_submission_scope(original, candidate) else {
    return false
  }
  if wire_string(wire_field(outcome, "kind")) == "unresolvable" {
    wire_submission_lookup(shapes, outcome, selected, original)
  } else {
    wire_submission_outcome(
      shapes,
      outcome,
      selected,
      original,
      intent,
      missing_attachment(),
      false,
    )
  }
}
