///|
priv enum ClientJournalFactState {
  Available(ClientJournalPhysicalReadStamp?)
  Writing(ClientJournalStampedWrite)
  ReconciliationRequired
}

///|
/// Common tracking for one already admitted physical Store connection.
struct ClientJournalFactGeneration {
  connection : ClientJournalPhysicalConnection
  mut state : ClientJournalFactState
  mut generation : Int64
}

///|
struct ClientJournalOriginalDataStamp {
  owner : ClientJournalFactGeneration
  physical : ClientJournalPhysicalReadStamp
  generation : Int64
}

///|
struct ClientJournalStampedWrite {
  physical : ClientJournalPhysicalReadStamp
}

///|
/// A complete point observation with original, admitted row custody.
struct ClientJournalPointFact {
  stamp : ClientJournalOriginalDataStamp
  key : ClientJournalPhysicalKey
  row : ClientJournalPhysicalRow?
}

///|
pub(all) enum ClientJournalPointFactLookup {
  PointUnobserved
  PointObserved(ClientJournalPhysicalRow?)
}

///|
pub fn bind_client_journal_fact_generation(
  connection : ClientJournalPhysicalConnection,
) -> ClientJournalFactGeneration {
  { connection, state: Available(None), generation: 0L, }
}

///|
fn ClientJournalFactGeneration::advance(
  self : ClientJournalFactGeneration,
) -> Bool {
  if self.generation == 9223372036854775807L {
    self.state = ReconciliationRequired
    false
  } else {
    self.generation += 1L
    true
  }
}

///|
/// Invalidate retained facts when a read cannot establish its original
/// physical mark. An interrupted Write needs the original reconciliation.
pub fn ClientJournalFactGeneration::invalidate(
  self : ClientJournalFactGeneration,
) -> Unit {
  match self.state {
    Writing(_) => self.state = ReconciliationRequired
    Available(Some(_)) if self.advance() => self.state = Available(None)
    _ => ()
  }
}

///|
fn ClientJournalFactGeneration::observe(
  self : ClientJournalFactGeneration,
  physical : ClientJournalPhysicalReadStamp,
) -> Bool {
  guard self.state is Available(previous) else { return false }
  guard physical_equal(self.connection, physical.connection) else {
    self.invalidate()
    return false
  }
  if previous is Some(stamp) &&
    !stamp.same_physical_mark(physical) &&
    !self.advance() {
    return false
  }
  self.state = Available(Some(physical))
  true
}

///|
/// Use the mark from the first read of the current physical transaction.
/// The caller still owns scope, capacity, and each authorization check.
pub fn ClientJournalFactGeneration::admit_read(
  self : ClientJournalFactGeneration,
  physical : ClientJournalPhysicalReadStamp,
) -> ClientJournalOriginalDataStamp? {
  if self.observe(physical) {
    Some({ owner: self, physical, generation: self.generation, })
  } else {
    None
  }
}

///|
fn ClientJournalOriginalDataStamp::is_current(
  self : ClientJournalOriginalDataStamp,
) -> Bool {
  self.owner.state is Available(Some(physical)) &&
  self.owner.generation == self.generation &&
  physical.same_physical_mark(self.physical)
}

///|
/// Compare data admitted for this Store. The caller discards all retained
/// facts when the current boundary cannot supply a matching admission.
pub fn ClientJournalOriginalDataStamp::same_original_data(
  self : ClientJournalOriginalDataStamp,
  other : ClientJournalOriginalDataStamp,
) -> Bool {
  physical_equal(self.owner, other.owner) &&
  self.generation == other.generation &&
  self.physical.same_physical_mark(other.physical) &&
  other.is_current()
}

///|
/// Bind the mark sampled inside the original Write before its first mutation.
pub fn ClientJournalFactGeneration::begin_write(
  self : ClientJournalFactGeneration,
  physical : ClientJournalPhysicalReadStamp,
) -> ClientJournalStampedWrite? {
  if !self.observe(physical) {
    return None
  }
  let write = { physical, }
  self.state = Writing(write)
  Some(write)
}

///|
/// The disposition includes the physical reply, matching scope return and
/// the same-step transaction state. An acknowledged write advances the local
/// generation under its pre-mutation mark, even if a peer committed later.
pub fn ClientJournalFactGeneration::finish_write(
  self : ClientJournalFactGeneration,
  write : ClientJournalStampedWrite,
  step : ClientJournalPhysicalTransactionStep,
  disposition : ClientJournalTransactionDisposition,
) -> ClientJournalOriginalDataStamp? {
  guard self.state is Writing(current) && physical_equal(current, write) else {
    return None
  }
  match (step, disposition) {
    (Commit, TransactionAcknowledged) if self.advance() => {
      self.state = Available(Some(write.physical))
      Some({
        owner: self,
        physical: write.physical,
        generation: self.generation,
      })
    }
    (Rollback, TransactionAcknowledged) => {
      self.state = Available(Some(write.physical))
      None
    }
    _ => {
      self.state = ReconciliationRequired
      None
    }
  }
}

///|
/// Keep a complete exact point after its owner verifies the return. An ACK
/// stamp may also bind the known successor of that same original Write.
pub fn[E] retain_client_journal_point_fact(
  stamp : ClientJournalOriginalDataStamp,
  target : ClientJournalPhysicalReadTarget,
  observed : Result[ClientJournalPhysicalRow?, E],
) -> ClientJournalPointFact? {
  guard target is ReadKey(key) && observed is Ok(row) && stamp.is_current() else {
    return None
  }
  if row is Some(value) && (value.key != key.key || value.revision < 0L) {
    return None
  }
  Some({ stamp, key, row, })
}

///|
/// Check the current caller's bound before sharing retained body bytes.
/// The check does not acquire another body loan or authorize the operation.
pub fn[E] ClientJournalPointFact::lookup(
  self : ClientJournalPointFact,
  stamp : ClientJournalOriginalDataStamp,
  key : ClientJournalPhysicalKey,
  accept_body_extent : (Int64) -> Result[Unit, E],
) -> Result[ClientJournalPointFactLookup, E] {
  if self.key != key || !self.stamp.same_original_data(stamp) {
    return Ok(PointUnobserved)
  }
  if self.row is Some(row) &&
    accept_body_extent(row.body.length().to_int64()) is Err(issue) {
    return Err(issue)
  }
  if self.stamp.same_original_data(stamp) {
    Ok(PointObserved(self.row))
  } else {
    Ok(PointUnobserved)
  }
}
