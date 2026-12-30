///|
/// Adapters lend fields from their admitted DTOs without serializing the reply.
pub(all) struct ReplyFields[T] {
  field : (T, String) -> T?
  text : (T, String) -> String?
  number : (T, String) -> Double?
}

///|
pub(all) struct SubmissionReader[T] {
  read : ReplyFields[T]
  reference : (T) -> Bool
  restart : (T, T) -> Bool
  valid_attempt : (T) -> Bool
  connection : (T) -> Bool
  admission : (T, T) -> Bool
  held : (T, String) -> Bool
  check : (T) -> Bool
  valid_outcome : (T) -> Bool
  valid_lookup : (T) -> Bool
}

///|
/// A fresh attempt binds even the absence of an acknowledgement. A saved
/// observation instead carries the history of the original it identifies.
pub(all) enum SubmissionHistory[T] {
  SubmittedHistory(T?)
  SavedHistory
}

///|
fn[T] ReplyFields::same_text(
  self : Self[T],
  left : T,
  right : T,
  key : String,
) -> Bool {
  (self.text)(left, key) is Some(value) &&
  (self.text)(right, key) == Some(value)
}

///|
pub fn[T] ReplyFields::same_submission(
  self : Self[T],
  left : T,
  right : T,
) -> Bool {
  guard self.same_text(left, right, "nonce") &&
    (self.field)(left, "epoch") is Some(original) &&
    (self.field)(right, "epoch") is Some(actual) else {
    return false
  }
  for key in ["version", "authorityScopeCid", "epochNonce", "authenticator"] {
    if !self.same_text(original, actual, key) {
      return false
    }
  }
  for key in ["notBefore", "expiresAt"] {
    guard (self.number)(original, key) is Some(n) &&
      (self.number)(actual, key) == Some(n) else {
      return false
    }
  }
  true
}

///|
fn[T] ReplyFields::scope(self : Self[T], reference : T) -> String? {
  (self.field)(reference, "epoch").bind(epoch => {
    (self.text)(epoch, "authorityScopeCid")
  })
}

///|
pub fn[T] ReplyFields::restart(self : Self[T], prior : T, fresh : T) -> Bool {
  self.scope(prior) is Some(scope) &&
  self.scope(fresh) == Some(scope) &&
  (self.field)(prior, "epoch") is Some(old_epoch) &&
  (self.field)(fresh, "epoch") is Some(new_epoch) &&
  (self.number)(old_epoch, "expiresAt") is Some(before) &&
  (self.number)(new_epoch, "expiresAt") is Some(after) &&
  before < after
}

///|
fn[T] SubmissionReader::matches(
  self : Self[T],
  actual : T,
  expected : T,
) -> Bool {
  (self.reference)(actual) &&
  (self.reference)(expected) &&
  self.read.same_submission(actual, expected)
}

///|
fn[T] SubmissionReader::history_matches(
  self : Self[T],
  actual : T?,
  expected : T?,
) -> Bool {
  let read = self.read
  match (actual, expected) {
    (None, None) => true
    (Some(a), Some(b)) =>
      read.same_text(a, b, "acknowledgement") &&
      (read.field)(a, "submissionRef") is Some(left) &&
      (read.field)(b, "submissionRef") is Some(right) &&
      self.matches(left, right)
    _ => false
  }
}

///|
fn[T] SubmissionReader::facts(
  self : Self[T],
  value : T,
  selected : T,
  expected : T,
  intent : String?,
  history : SubmissionHistory[T],
) -> Bool {
  let read = self.read
  let actual = (read.field)(value, "unresolvedHistory")
  guard (read.field)(value, "submissionRef") is Some(reference) &&
    self.matches(reference, expected) &&
    (intent is None || (read.text)(value, "intentCid") == intent) else {
    return false
  }
  if history is SubmittedHistory(sent) && !self.history_matches(actual, sent) {
    return false
  }
  if actual is Some(link) && !(self.restart)(link, expected) {
    return false
  }
  match (read.text)(value, "kind") {
    Some("ready") =>
      (read.field)(value, "admission") is Some(admission) &&
      (read.field)(admission, "ref") is Some(run) &&
      read.scope(expected) is Some(scope) &&
      (read.text)(run, "authorityScopeCid") == Some(scope) &&
      (self.admission)(admission, selected)
    Some("held") =>
      (read.field)(value, "held") is Some(held) &&
      (read.text)(expected, "nonce") is Some(nonce) &&
      (self.connection)(selected) &&
      (self.held)(held, nonce)
    _ => true
  }
}

///|
pub fn[T] SubmissionReader::outcome(
  self : Self[T],
  value : T,
  selected : T,
  expected : T,
  intent : String?,
  history : SubmissionHistory[T],
) -> Bool {
  guard (self.valid_outcome)(value) else { return false }
  if (self.read.field)(value, "checkObservation") is Some(check) &&
    !(self.check)(check) {
    return false
  }
  self.facts(value, selected, expected, intent, history)
}

///|
pub fn[T] SubmissionReader::lookup(
  self : Self[T],
  value : T,
  selected : T,
  expected : T,
) -> Bool {
  (self.valid_lookup)(value) &&
  self.facts(value, selected, expected, None, SavedHistory)
}

///|
fn[T] SubmissionReader::attempt_matches(
  self : Self[T],
  value : T,
  expected : T,
) -> Bool {
  let read = self.read
  (read.field)(value, "attemptRef") is Some(actual) &&
  (self.valid_attempt)(expected) &&
  (self.valid_attempt)(actual) &&
  (read.text)(expected, "operation") == Some("submit") &&
  read.same_text(actual, expected, "operation") &&
  read.same_text(actual, expected, "attemptId")
}

///|
pub fn[T] SubmissionReader::attempt(
  self : Self[T],
  value : T,
  selected : T,
  expected : T,
  intent : String,
  attempt : T,
  history : T?,
) -> Bool {
  guard (self.reference)(expected) && self.attempt_matches(value, attempt) else {
    return false
  }
  let read = self.read
  let kind = (read.text)(value, "kind")
  if kind is Some("recorded" | "already_satisfied") {
    return (read.field)(value, "outcome") is Some(outcome) &&
      self.outcome(
        outcome,
        selected,
        expected,
        Some(intent),
        SubmittedHistory(history),
      ) &&
      (
        kind != Some("already_satisfied") ||
        (read.text)(outcome, "kind") != Some("preparing")
      )
  }
  (
    kind == Some("refused") &&
    (read.text)(value, "reason") == Some("authorization")
  ) ||
  (
    (read.field)(value, "submissionRef") is Some(actual) &&
    self.matches(actual, expected) &&
    (read.text)(value, "intentCid") == Some(intent)
  )
}

///|
pub fn[T] SubmissionReader::named_attempt(
  self : Self[T],
  value : T,
  selected : T,
  name : String,
  candidate : T,
  intent : String,
  attempt : T,
) -> Bool {
  let read = self.read
  guard (self.connection)(selected) &&
    (self.reference)(candidate) &&
    self.attempt_matches(value, attempt) &&
    (read.text)(value, "requestName") == Some(name) &&
    (read.text)(value, "intentCid") == Some(intent) else {
    return false
  }
  if (read.text)(value, "kind") != Some("observed") {
    return true
  }
  guard (read.field)(value, "outcome") is Some(outcome) &&
    (read.field)(outcome, "submissionRef") is Some(original) &&
    (self.reference)(original) &&
    read.scope(original) is Some(scope) &&
    read.scope(candidate) == Some(scope) else {
    return false
  }
  if (read.text)(outcome, "kind") == Some("unresolvable") {
    self.lookup(outcome, selected, original)
  } else {
    self.outcome(outcome, selected, original, Some(intent), SavedHistory)
  }
}
