///|
/// The first failure is retained until the original epoch operation returns.
/// The state carries no physical fence, authenticated key or transaction ACK.
pub(all) enum ClientJournalEpochOperation[E] {
  EpochOutside
  EpochCurrent
  EpochFailed(E)
}

///|
pub fn[E] ClientJournalEpochOperation::is_entered(
  self : ClientJournalEpochOperation[E],
) -> Bool {
  !(self is EpochOutside)
}

///|
pub fn[E] ClientJournalEpochOperation::may_reuse(
  self : ClientJournalEpochOperation[E],
) -> Bool {
  self is EpochCurrent
}

///|
pub fn[E] ClientJournalEpochOperation::latch_failure(
  self : ClientJournalEpochOperation[E],
  issue : E,
) -> ClientJournalEpochOperation[E] {
  match self {
    EpochCurrent => EpochFailed(issue)
    EpochOutside | EpochFailed(_) => self
  }
}

///|
/// Only an observation from this operation's opening can seed its cache.
pub fn[O] client_journal_epoch_opening_observation(
  opened_here : Bool,
  observed : O?,
) -> O? {
  if opened_here {
    observed
  } else {
    None
  }
}

///|
/// A caller may consume old custody only at a watermark it already covers.
/// Publishing a newer observation still requires the original commit reply.
pub fn[E] ClientJournalEpochOperation::retained_watermark(
  self : ClientJournalEpochOperation[E],
  observed : (Bytes, Double, Int64)?,
  now : Double,
) -> (Bytes, Double, Int64)? {
  if self.may_reuse() && observed is Some((_, clock, _)) && now <= clock {
    observed
  } else {
    None
  }
}

///|
/// Match both the entire original wire and its exact key bytes. The caller
/// must still require current cryptographic custody before using any result.
pub fn[E] ClientJournalEpochOperation::retained_authentication(
  self : ClientJournalEpochOperation[E],
  cache : Map[String, (Bytes, Bool)],
  wire : String,
  key : Bytes,
) -> (Bytes, Bool)? {
  if !self.may_reuse() {
    return None
  }
  let cached = cache.get(wire)
  if cached is Some((original, _)) && original == key {
    cached
  } else {
    None
  }
}

///|
pub fn[E] ClientJournalEpochOperation::remember_authentication(
  self : ClientJournalEpochOperation[E],
  cache : Map[String, (Bytes, Bool)],
  wire : String,
  key : Bytes,
  valid : Bool,
) -> Unit {
  if self.may_reuse() {
    cache.set(wire, (key, valid))
  }
}
