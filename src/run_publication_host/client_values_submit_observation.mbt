///|
pub(all) enum ClientValuesSubmitWaitDisposition {
  HistoryUnresolvable
  CapacityRefused
  RetryUnused
}

///|
/// The caller rechecks Current and the retained attempt after the flight.
/// Only a confirmed capacity refusal can leave the reference unused.
pub fn client_values_submit_after_unused_flight(
  originally_retained : Bool,
  kind : String,
  reason : String?,
  guarantee : String?,
  previous_intent : String?,
  requested_intent : String,
) -> ClientValuesSubmitWaitDisposition {
  if originally_retained ||
    kind != "refused" ||
    reason != Some("admission_capacity") ||
    guarantee != Some("attempt_uncommitted_unconsumed") {
    HistoryUnresolvable
  } else if previous_intent == Some(requested_intent) {
    CapacityRefused
  } else {
    RetryUnused
  }
}

///|
pub(all) enum ClientValuesSubmitObservationPoint {
  JoinedFlight
  RetainedIntent
  BeforeDispatch
  LostReply
}

///|
pub(all) enum ClientValuesSubmitObservationDisposition {
  Proceed
  Unresolvable
  Recorded
  AlreadySatisfied
}

///|
/// Classify only the observation from the owner's existing read. In
/// particular a lost reply grants no new dispatch and can confirm only Ready.
pub fn client_values_submit_observed(
  point : ClientValuesSubmitObservationPoint,
  kind : String,
) -> ClientValuesSubmitObservationDisposition {
  match (point, kind) {
    (JoinedFlight, "preparing") | (LostReply, "ready") => Recorded
    (LostReply, _) | (RetainedIntent, "preparing") => Proceed
    (RetainedIntent | BeforeDispatch, "unresolvable")
    | (BeforeDispatch, "preparing") => Unresolvable
    _ => AlreadySatisfied
  }
}

///|
pub(all) enum ClientValuesSubmitOriginalDisposition {
  Dispatch
  Observe
  CustodyLost
}

///|
pub fn client_values_submit_original_disposition(
  retained_intent : String?,
  retained_phase : String?,
  accepted : Bool,
  requested_intent : String,
) -> ClientValuesSubmitOriginalDisposition {
  if retained_intent != Some(requested_intent) {
    CustodyLost
  } else if retained_phase != Some("preparing") || accepted {
    Observe
  } else {
    Dispatch
  }
}

///|
pub fn client_values_submit_admission_matches(
  namespace_id : String,
  authority_scope_cid : String,
  admitted_namespace : String,
  admitted_scope : String,
  exact_revision : Bool,
) -> Bool {
  admitted_namespace == namespace_id &&
  admitted_scope == authority_scope_cid &&
  exact_revision
}

///|
pub fn client_values_submit_needs_first_preparation(
  retained : Bool,
  refused : Bool,
) -> Bool {
  !retained && !refused
}

///|
/// Only an inert original refusal proves that a first preparation did not
/// accept work. A Provider callback can leave the submission uncertain.
pub fn client_values_first_model_refusal_is_definite(
  acquisitions : Int32,
  has_serialization : () -> Bool,
  has_installed_selection : () -> Bool,
  consume_original_refusal : () -> Bool,
) -> Bool {
  acquisitions == 0 &&
  !has_serialization() &&
  !has_installed_selection() &&
  consume_original_refusal()
}
