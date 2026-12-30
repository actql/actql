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
  reply_fields().same_submission(left, right)
}

///|
#export_name("wireSubmissionRestart")
pub fn wire_submission_restart(original : WireValue, fresh : WireValue) -> Bool {
  reply_fields().restart(original, fresh)
}

///|
fn SubmissionShapes::reader(self : Self) -> @policy.SubmissionReader[WireValue] {
  {
    read: reply_fields(),
    reference: self.request.submission,
    restart: self.request.restart,
    valid_attempt: self.request.attempt,
    connection: self.request.connection,
    admission: self.admission,
    held: self.held,
    check: self.check,
    valid_outcome: self.outcome,
    valid_lookup: self.lookup,
  }
}

///|
fn optional_submission_history(value : WireValue) -> WireValue? {
  if wire_undefined(value) {
    None
  } else {
    Some(value)
  }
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
  guard wire_undefined(intent) || wire_is_text(intent) else { return false }
  shapes
  .reader()
  .outcome(
    value,
    selected,
    expected,
    if wire_undefined(intent) {
      None
    } else {
      Some(wire_string(intent))
    },
    if provided {
      SubmittedHistory(optional_submission_history(history))
    } else {
      SavedHistory
    },
  )
}

///|
#export_name("wireSubmissionLookup")
pub fn wire_submission_lookup(
  shapes : SubmissionShapes,
  value : WireValue,
  selected : WireValue,
  expected : WireValue,
) -> Bool {
  shapes.reader().lookup(value, selected, expected)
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
  wire_is_text(intent) &&
  shapes
  .reader()
  .attempt(
    value,
    selected,
    expected,
    wire_string(intent),
    attempt,
    optional_submission_history(history),
  )
}

///|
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
  (shapes.request.submissionName)(name) &&
  wire_is_text(intent) &&
  shapes
  .reader()
  .named_attempt(
    value,
    selected,
    wire_string(name),
    candidate,
    wire_string(intent),
    attempt,
  )
}
