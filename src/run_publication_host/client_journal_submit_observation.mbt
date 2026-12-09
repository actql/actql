///|
pub(all) enum ClientJournalSubmitDisposition {
  ContinueOriginal
  ReplayReady
  Disclose
  HistoryUnresolvable
}

///|
/// Only the authenticated Journal observation can choose replay or disclosure.
/// An interrupted dispatch can disclose a recovered outcome but cannot replay.
pub fn client_journal_submit_observation(
  kind : String,
  before_dispatch : Bool,
) -> ClientJournalSubmitDisposition {
  match kind {
    "preparing" => ContinueOriginal
    "unresolvable" if before_dispatch => HistoryUnresolvable
    "ready" if before_dispatch => ReplayReady
    _ => Disclose
  }
}

///|
pub fn client_journal_submit_retained_problem(observation : String?) -> String? {
  match observation {
    Some("recorded" | "already_satisfied") => None
    Some("conflict") => Some("ClientSubmittedIntentConflict")
    _ => Some("ClientSubmittedIntentCorrupt")
  }
}

///|
pub fn client_journal_submit_epoch_problem(validity : String) -> String? {
  match validity {
    "admissible" => None
    "expired" => Some("ClientSubmissionEpochExpired")
    _ => Some("ClientSubmissionEpochNotYetValid")
  }
}

///|
pub fn client_submit_retained_attempt_kind(
  observed : String?,
  previous : String,
  recorded : Bool,
) -> String? {
  match observed {
    Some("already_satisfied") => Some("already_satisfied")
    Some("recorded") => Some(previous)
    _ if recorded => None
    _ => Some(previous)
  }
}

///|
pub fn client_submit_attempt_rejected(kind : String) -> Bool {
  kind == "refused" || kind == "conflict"
}

///|
/// Only an expired reference with no retained outcome is eligible for an
/// explicit restart. The selected Journal supplies its original lookup.
pub fn client_restart_prior_unresolvable(
  validity : String,
  retained : () -> Bool,
) -> Bool {
  validity == "expired" && !retained()
}

///|
pub fn client_restart_expiry_advances(prior : Double, fresh : Double) -> Bool {
  !(prior >= fresh)
}

///|
pub fn client_restart_acknowledged(
  acknowledgement : String?,
  actor_valid : Bool,
) -> Bool {
  acknowledgement == Some("possible_prior_execution_and_effects") && actor_valid
}
