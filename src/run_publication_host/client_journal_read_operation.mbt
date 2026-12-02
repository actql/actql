///|
/// Logical observations retained for one original Read operation. Invalidated
/// observations cannot be used again, but the original callback still owns
/// its eventual return. This state does not acquire or release a Read.
pub enum ClientJournalReadOperation {
  Idle
  Entered
  Invalidated
}

///|
pub fn client_journal_read_operation_idle() -> ClientJournalReadOperation {
  Idle
}

///|
pub fn ClientJournalReadOperation::try_enter(
  self : ClientJournalReadOperation,
) -> ClientJournalReadOperation? {
  match self {
    Idle => Some(Entered)
    Entered | Invalidated => None
  }
}

///|
pub fn ClientJournalReadOperation::invalidate(
  self : ClientJournalReadOperation,
) -> ClientJournalReadOperation {
  match self {
    Idle => Idle
    Entered | Invalidated => Invalidated
  }
}

///|
pub fn ClientJournalReadOperation::is_entered(
  self : ClientJournalReadOperation,
) -> Bool {
  !(self is Idle)
}

///|
pub fn ClientJournalReadOperation::may_reuse(
  self : ClientJournalReadOperation,
) -> Bool {
  self is Entered
}

///|
pub fn ClientJournalReadOperation::is_invalidated(
  self : ClientJournalReadOperation,
) -> Bool {
  self is Invalidated
}
