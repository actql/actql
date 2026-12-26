///|
/// One registration owns its stores. Reopening a name through another
/// registration cannot discover or create the previous Host's originals.
/// The optional acknowledgement is observed only after publishing a Write.
pub fn registration(
  acknowledge_commit~ : () -> Bool = () => true,
) -> @journal.Registration {
  let stores : Map[String, Store] = Map([])
  {
    name: "memory",
    connect: (path, mode, maximum) => {
      guard !path.is_empty() else { return Err(InvalidName) }
      // A SQLite pager ceiling is not a bound on resident memory. Refuse a
      // pager-specific opening instead of treating that ceiling as advisory.
      guard maximum is None else { return Err(UnsupportedTarget) }
      let store = match (mode, stores.get(path)) {
        (Fresh, None) => {
          let store : Store = { current: empty_state(), writing: false, }
          stores[path] = store
          store
        }
        (Fresh, Some(_)) => return Err(Collision)
        (_, None) => return Err(NotFound)
        (Existing, Some(store)) if !store.current.initialized =>
          return Err(NotFound)
        (_, Some(store)) => store
      }
      let initialize = !store.current.initialized
      let connection : Connection = {
        store,
        initialize,
        acknowledge_commit,
        closed: false,
        transaction: None,
        writable: false,
      }
      Ok((connection.ports(), initialize))
    },
  }
}

///|
/// Persistent maps let a Read keep a stable snapshot without copying the
/// Journal. One writer owns a private successor until COMMIT or rollback.
priv struct Store {
  mut current : State
  mut writing : Bool
}

///|
priv struct State {
  initialized : Bool
  version : UInt32
  rows : @sorted_map.SortedMap[RowKey, @host.ClientJournalPhysicalRow]
  body_bytes : Int64
  reservations : @hashmap.HashMap[
    @host.ClientJournalPhysicalKey,
    (Int64, Int64),
  ]
  totals : @hashmap.HashMap[String, (Int64, Int64, Int64)]
  claims : @hashmap.HashMap[@host.ClientJournalPhysicalKey, Int64]
  last_ordinal : @hashmap.HashMap[String, Int64]
  definitions : @hashmap.HashMap[String, String]
  names : Int32
  samples : @sorted_map.SortedMap[Int64, String]
  evidence : @hashmap.HashMap[
    EvidenceIndex,
    @host.ClientJournalPhysicalInventory,
  ]
  observations : @hashmap.HashMap[
    ObservationKey,
    @sqlite.NativeJournalObservationBudget,
  ]
}

///|
fn empty_state() -> State {
  {
    initialized: false,
    version: 0U,
    rows: @sorted_map.SortedMap::empty(),
    body_bytes: 0L,
    reservations: @hashmap.HashMap::empty(),
    totals: @hashmap.HashMap::empty(),
    claims: @hashmap.HashMap::empty(),
    last_ordinal: @hashmap.HashMap::empty(),
    definitions: @hashmap.HashMap::empty(),
    names: 0,
    samples: @sorted_map.SortedMap::empty(),
    evidence: @hashmap.HashMap::empty(),
    observations: @hashmap.HashMap::empty(),
  }
}

///|
priv struct Connection {
  store : Store
  initialize : Bool
  acknowledge_commit : () -> Bool
  mut closed : Bool
  mut transaction : State?
  mut writable : Bool
}

///|
fn Connection::check_open(
  self : Connection,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  if self.closed {
    Err(DatabaseClosed)
  } else {
    Ok(())
  }
}

///|
fn Connection::close(
  self : Connection,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard !self.closed else { return Err(DatabaseClosed) }
  guard self.transaction is None else { return Err(Busy) }
  self.closed = true
  Ok(())
}

///|
fn Connection::read(
  self : Connection,
  scoped~ : Bool = false,
) -> Result[State, @sqlite.NativeSqliteIssue] {
  guard !self.closed else { return Err(DatabaseClosed) }
  let state = match self.transaction {
    Some(state) => state
    None if scoped => return Err(Physical("Journal Read required"))
    None => self.store.current
  }
  guard state.initialized else { return Err(NotFound) }
  Ok(state)
}

///|
fn Connection::write(
  self : Connection,
) -> Result[State, @sqlite.NativeSqliteIssue] {
  guard self.writable else {
    return Err(
      if self.closed {
        DatabaseClosed
      } else {
        Physical("Journal Write required")
      },
    )
  }
  self.read(scoped=true)
}

///|
fn Connection::initialize_catalog(
  self : Connection,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard !self.closed else { return Err(DatabaseClosed) }
  guard self.initialize &&
    self.writable &&
    self.transaction is Some(original) &&
    !original.initialized else {
    return Err(Collision)
  }
  self.transaction = Some({ ..original, initialized: true, })
  Ok(())
}

///|
fn Connection::begin(
  self : Connection,
  writable : Bool,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  guard !self.closed else { return Err(DatabaseClosed) }
  guard self.transaction is None && !(writable && self.store.writing) else {
    return Err(Busy)
  }
  self.transaction = Some(self.store.current)
  self.writable = writable
  if writable {
    self.store.writing = true
  }
  Ok(())
}

///|
fn Connection::finish(
  self : Connection,
  commit : Bool,
) -> Result[
  Unit,
  @host.ClientJournalPhysicalTransactionFailure[@sqlite.NativeSqliteIssue],
] {
  guard self.transaction is Some(next) else {
    return Err({
      reply: StepNotIssued,
      cause: Physical("No pending transaction"),
    })
  }
  self.transaction = None
  if self.writable {
    self.writable = false
    self.store.writing = false
    if commit {
      self.store.current = { ..next, version: next.version + 1U, }
      if !(self.acknowledge_commit)() {
        return Err({
          reply: StepReplyLost,
          cause: Physical("Journal COMMIT acknowledgement lost"),
        })
      }
    }
  }
  Ok(())
}

///|
fn Connection::step(
  self : Connection,
  step : @host.ClientJournalPhysicalTransactionStep,
) -> @host.ClientJournalPhysicalTransactionObservation[
  @sqlite.NativeSqliteIssue,
] {
  let result : Result[
    Unit,
    @host.ClientJournalPhysicalTransactionFailure[@sqlite.NativeSqliteIssue],
  ] = if self.closed {
    Err({ reply: @host.StepNotIssued, cause: @sqlite.DatabaseClosed, })
  } else {
    match step {
      BeginDeferred | BeginImmediate =>
        self
        .begin(step == @host.BeginImmediate)
        .map_err(cause => { reply: @host.StepNotIssued, cause, })
      Commit | Rollback => self.finish(step == @host.Commit)
    }
  }
  {
    result,
    state: Some(
      Ok(
        if self.transaction is None {
          @host.NoActiveTransaction
        } else {
          ActiveTransaction
        },
      ),
    ),
  }
}
