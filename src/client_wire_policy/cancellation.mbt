///|
/// Schema admission remains at each wire adapter. The requested identity,
/// response kind and revision have one meaning across all representations.
pub(all) struct CancellationReader[T] {
  field : (T, String) -> T?
  text : (T, String) -> String?
  number : (T, String) -> Double?
  valid_reference : (T) -> Bool
  valid_outcome : (T) -> Bool
}

///|
pub fn[T] CancellationReader::same_target(
  self : Self[T],
  actual : T,
  expected : T,
) -> Bool {
  for key in ["namespaceId", "authorityScopeCid", "runDefinitionCid"] {
    guard (self.text)(actual, key) is Some(value) &&
      (self.text)(expected, key) == Some(value) else {
      return false
    }
  }
  true
}

///|
fn[T] CancellationReader::matches(
  self : Self[T],
  actual : T,
  expected : T,
) -> Bool {
  (self.valid_reference)(actual) &&
  self.same_target(actual, expected) &&
  (self.text)(actual, "cancelId") == (self.text)(expected, "cancelId") &&
  (self.number)(actual, "expectedRevision") ==
  (self.number)(expected, "expectedRevision")
}

///|
pub fn[T] CancellationReader::outcome(
  self : Self[T],
  value : T,
  expected : T?,
) -> Bool {
  guard (self.valid_outcome)(value) &&
    (self.field)(value, "cancelRef") is Some(original) &&
    (self.valid_reference)(original) &&
    (self.field)(value, "ref") is Some(target) &&
    self.same_target(target, original) &&
    (self.number)(value, "revision") is Some(revision) &&
    (self.number)(original, "expectedRevision") is Some(before) &&
    revision >= before &&
    ((self.text)(value, "kind") != Some("accepted") || revision > before) else {
    return false
  }
  match expected {
    None => true
    Some(requested) =>
      (self.valid_reference)(requested) && self.matches(original, requested)
  }
}

///|
pub fn[T] CancellationReader::lookup(
  self : Self[T],
  value : T,
  expected : T,
) -> Bool {
  guard (self.valid_reference)(expected) else { return false }
  match (self.text)(value, "kind") {
    Some("found") =>
      (self.field)(value, "cancellation") is Some(reply) &&
      self.outcome(reply, Some(expected))
    Some("unknown") =>
      (self.field)(value, "cancelRef") is Some(actual) &&
      self.matches(actual, expected)
    _ => false
  }
}

///|
pub fn[T] CancellationReader::attempt(
  self : Self[T],
  value : T,
  expected : T,
  attempt : T,
) -> Bool {
  guard (self.valid_reference)(expected) &&
    (self.field)(value, "attemptRef") is Some(actual) &&
    (self.text)(attempt, "operation") == Some("cancel") &&
    (self.text)(actual, "operation") == Some("cancel") &&
    (self.text)(attempt, "attemptId") is Some(id) &&
    (self.text)(actual, "attemptId") == Some(id) else {
    return false
  }
  let kind = (self.text)(value, "kind")
  match kind {
    Some("accepted") | Some("already_satisfied") => {
      guard (self.field)(value, "cancellation") is Some(reply) &&
        self.outcome(reply, Some(expected)) else {
        return false
      }
      match (self.text)(reply, "kind") {
        Some("accepted") => kind == Some("accepted")
        Some("already_requested") | Some("already_terminal") =>
          kind == Some("already_satisfied")
        _ => false
      }
    }
    Some("conflict") | Some("refused") =>
      match (self.field)(value, "cancelRef") {
        Some(reference) => self.matches(reference, expected)
        None => kind == Some("refused")
      }
    _ => false
  }
}
