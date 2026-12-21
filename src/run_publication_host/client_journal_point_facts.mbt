///|
priv enum ClientJournalFactState {
  Available(ClientJournalPhysicalReadStamp?)
  Writing(ClientJournalStampedWrite)
  ReconciliationRequired
}

///|
priv enum ClientJournalCheckedInstallationRows {
  ReturnedInstallationRows(ClientLocalJournalInstallationOriginal)
  EnteredInstallationRows(ClientLocalJournalInstallationOriginal, Int64, Bool)
}

///|
priv struct ClientJournalReadReturn {
  entered : Int64
  returned : Int64
}

///|
/// Common tracking for one already admitted physical Store connection.
struct ClientJournalFactGeneration {
  connection : ClientJournalPhysicalConnection
  mut state : ClientJournalFactState
  mut generation : Int64
  mut read_return : ClientJournalReadReturn?
  mut checked_installation_rows : ClientJournalCheckedInstallationRows?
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
/// A point proved in one physically entered Read. It can be reused inside
/// that Read, or after the original Host reports its successful return.
struct ClientJournalReadPoint {
  fact : ClientJournalPointFact
  reader : Int64
  linked : Bool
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
  {
    connection,
    state: Available(None),
    generation: 0L,
    read_return: None,
    checked_installation_rows: None,
  }
}

///|
fn ClientJournalFactGeneration::advance(
  self : ClientJournalFactGeneration,
) -> Bool {
  self.checked_installation_rows = None
  self.read_return = None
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
    Writing(_) => {
      self.checked_installation_rows = None
      self.read_return = None
      self.state = ReconciliationRequired
    }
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
/// Admit the first mark of a physical Read together with the physical return
/// of its predecessor. A missing return invalidates all facts from that
/// generation, even if the SQLite mark itself still compares equal.
pub fn ClientJournalFactGeneration::admit_read_with_return(
  self : ClientJournalFactGeneration,
  physical : ClientJournalPhysicalReadStamp,
  reader : Int64,
  returned : Int64,
) -> ClientJournalOriginalDataStamp? {
  guard reader > 0L && returned >= 0L && returned < reader else {
    self.invalidate()
    return None
  }
  if self.read_return is Some(previous) {
    if reader < previous.entered ||
      (reader == previous.entered && returned != previous.returned) {
      self.invalidate()
      return None
    }
    if reader > previous.entered && returned != previous.entered {
      self.invalidate()
    }
  }
  self
  .admit_read(physical)
  .map(stamp => {
    self.read_return = Some({ entered: reader, returned, })
    stamp
  })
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
/// Verify the entered reader and completed predecessor recorded at admission.
pub fn ClientJournalOriginalDataStamp::matches_read_return(
  self : ClientJournalOriginalDataStamp,
  reader : Int64,
  returned : Int64,
) -> Bool {
  self.is_current() &&
  self.owner.read_return is Some(loan) &&
  loan.entered == reader &&
  loan.returned == returned
}

///|
/// A Journal and Publication pair must come from distinct database files.
pub fn ClientJournalOriginalDataStamp::same_physical_database(
  self : ClientJournalOriginalDataStamp,
  other : ClientJournalOriginalDataStamp,
) -> Bool {
  self.owner.connection.database == other.owner.connection.database
}

///|
/// A complete installation verification belongs to the already selected
/// original in this Store generation. Callers still check live authorization.
pub fn ClientJournalOriginalDataStamp::installation_rows_current(
  self : ClientJournalOriginalDataStamp,
  installation : ClientLocalJournalInstallationOriginal,
) -> Bool {
  self.is_current() &&
  self.owner.checked_installation_rows
  is Some(ReturnedInstallationRows(verified)) &&
  physical_equal(verified, installation)
}

///|
/// Record the verified settings and complete adoption after the original
/// SQLite Read and its Host scope have both returned successfully.
pub fn ClientJournalOriginalDataStamp::retain_installation_rows_after_return(
  self : ClientJournalOriginalDataStamp,
  installation : ClientLocalJournalInstallationOriginal,
) -> Bool {
  if !self.is_current() {
    return false
  }
  self.owner.checked_installation_rows = Some(
    ReturnedInstallationRows(installation),
  )
  true
}

///|
/// Reuse complete installation membership in the exact active read, or from
/// the exact earlier read whose physical return the adapter confirmed. The
/// proof carries data correspondence. With an epoch fence it also requires
/// the original physical epoch point to have been verified in that Read.
/// Callers still check authorization and time.
pub fn[E] ClientJournalOriginalDataStamp::observe_installation_rows_in_read(
  self : ClientJournalOriginalDataStamp,
  installation : ClientLocalJournalInstallationOriginal,
  reader : Int64,
  returned : Int64,
  observe : () -> Result[Unit, E],
  lost : E,
  epoch_pinned~ : Bool = false,
) -> Result[Unit, E] {
  guard reader > 0L && returned >= 0L && returned < reader && self.is_current() else {
    return Err(lost)
  }
  let proved = if self.owner.checked_installation_rows
    is Some(EnteredInstallationRows(original, origin, original_epoch_pinned)) {
    physical_equal(original, installation) &&
    (origin == reader || origin == returned) &&
    (!epoch_pinned || original_epoch_pinned)
  } else {
    false
  }
  let checked = if proved { Ok(()) } else { observe() }
  checked.bind(_ => {
    if !self.is_current() {
      return Err(lost)
    }
    self.owner.checked_installation_rows = Some(
      EnteredInstallationRows(installation, reader, epoch_pinned),
    )
    Ok(())
  })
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
/// Continue a scoped observation only within the Write entered from its mark.
pub fn ClientJournalStampedWrite::follows(
  self : Self,
  before : ClientJournalOriginalDataStamp,
) -> Bool {
  before.owner.state is Writing(current) &&
  physical_equal(self, current) &&
  before.owner.generation == before.generation &&
  self.physical.same_physical_mark(before.physical)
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
      self.checked_installation_rows = None
      self.state = ReconciliationRequired
      None
    }
  }
}

///|
/// The original SQL reply was lost and a separate returned snapshot matched
/// the complete successor. Retire all earlier facts and admit only fresh marks.
pub fn ClientJournalFactGeneration::finish_observed_write(
  self : Self,
  write : ClientJournalStampedWrite,
) -> Unit {
  if self.state is Writing(current) &&
    physical_equal(current, write) &&
    self.advance() {
    self.state = Available(None)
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

///|
pub fn[E] retain_client_journal_read_point(
  stamp : ClientJournalOriginalDataStamp,
  reader : Int64,
  target : ClientJournalPhysicalReadTarget,
  observed : Result[ClientJournalPhysicalRow?, E],
) -> ClientJournalReadPoint? {
  guard reader > 0L else { return None }
  retain_client_journal_point_fact(stamp, target, observed).map(fact => {
    fact,
    reader,
    linked: stamp.owner.read_return is Some(loan) && loan.entered == reader,
  })
}

///|
pub fn[E] ClientJournalReadPoint::lookup(
  self : ClientJournalReadPoint,
  stamp : ClientJournalOriginalDataStamp,
  reader : Int64,
  returned : Int64,
  key : ClientJournalPhysicalKey,
  accept_body_extent : (Int64) -> Result[Unit, E],
) -> Result[ClientJournalPointFactLookup, E] {
  let returned_earlier = self.linked &&
    stamp.owner.read_return is Some(loan) &&
    loan.entered == reader &&
    loan.returned == returned &&
    self.reader < returned
  if reader <= 0L ||
    returned < 0L ||
    returned >= reader ||
    (self.reader != reader && self.reader != returned && !returned_earlier) {
    return Ok(PointUnobserved)
  }
  self.fact.lookup(stamp, key, accept_body_extent)
}

///|
/// A selected immutable result retained under its original Store mark.
struct ClientJournalSelectedFact[Key, Value] {
  selection : Key
  stamp : ClientJournalOriginalDataStamp
  value : Value
}

///|
pub fn[Key, Value] retain_client_journal_selection(
  selection : Key,
  stamp : ClientJournalOriginalDataStamp,
  value : Value,
) -> ClientJournalSelectedFact[Key, Value] {
  { selection, stamp, value, }
}

///|
pub fn[Key : Eq, Value] ClientJournalSelectedFact::read(
  self : Self[Key, Value],
  selection : Key,
  stamp : ClientJournalOriginalDataStamp,
) -> Value? {
  if self.selection == selection && self.stamp.same_original_data(stamp) {
    Some(self.value)
  } else {
    None
  }
}

///|
pub fn[Key, Value] ClientJournalSelectedFact::is_current(
  self : Self[Key, Value],
) -> Bool {
  self.stamp.is_current()
}

///|
/// The exact rows (including absences) consumed by a selected original.
struct ClientJournalPointSelection {
  points : Map[ClientJournalPhysicalKey, ClientJournalPhysicalRow?]
}

///|
pub fn new_client_journal_point_selection() -> ClientJournalPointSelection {
  { points: {}, }
}

///|
pub fn ClientJournalPointSelection::retain(
  self : Self,
  key : ClientJournalPhysicalKey,
  row : ClientJournalPhysicalRow?,
) -> Unit {
  self.points.set(key, row)
}

///|
pub fn ClientJournalPointSelection::matches(
  self : Self,
  match_exact : (ClientJournalPhysicalKey, ClientJournalPhysicalRow?) -> Bool,
) -> Bool {
  for key, row in self.points {
    if !match_exact(key, row) {
      return false
    }
  }
  true
}
