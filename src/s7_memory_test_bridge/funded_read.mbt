///|
/// Only test receipts and the connection stamp live here. The installed
/// memory backend owns the records, transaction and acknowledgement.
priv struct MemoryStore {
  identity : @publication_host.ClientJournalPhysicalDatabaseIdentity
  backend : @journal.Registration
  lose_reply : Ref[Bool]
  mut committed_transactions : Int32
  mut writes : Int32
}

///|
pub struct MemoryJournal {
  priv store : MemoryStore
  priv physical : @sqlite.NativeLocalJournalConnection
  priv connection : @publication_host.ClientJournalPhysicalConnection
  events : Array[String]
  priv mut read_started : Bool
  priv mut header_current : Bool
}

///|
pub struct RetainedMemoryJournal {
  priv mut store : MemoryStore?
}

///|
fn open_memory_connection(
  store : MemoryStore,
  physical : @sqlite.NativeLocalJournalConnection,
) -> MemoryJournal {
  {
    store,
    physical,
    connection: @publication_host.bind_client_journal_physical_connection(
      store.identity,
    ),
    events: [],
    read_started: false,
    header_current: false,
  }
}

///|
let last_memory_store_inode : Ref[UInt64] = Ref(0UL)

///|
fn open_memory_journal(
  rows : Array[@publication_host.ClientJournalPhysicalExactRow],
) -> MemoryJournal {
  last_memory_store_inode.val += 1UL
  let lose_reply = Ref(false)
  let backend = @journal_memory.registration(acknowledge_commit=() => {
    let lost = lose_reply.val
    lose_reply.val = false
    !lost
  })
  let (physical, _) = (backend.connect)("s7", Fresh, None).unwrap()
  (physical.transaction_step)(BeginImmediate).result.unwrap()
  (physical.catalog_initialize)().unwrap()
  for entry in rows {
    let { namespace_name, row, } = entry
    let limit = row.body.length().to_int64()
    (physical.mutate_record)(
      InsertRecord,
      { namespace_name, key: row.key, },
      row.body,
      limit,
    ).unwrap()
    |> ignore
    if row.revision > 0L {
      (physical.replace_exact_record)(
        {
          original: { namespace_name, row: { ..row, revision: 0L, }, },
          revision: row.revision,
          body: row.body,
        },
        limit,
      ).unwrap()
    }
  }
  (physical.transaction_step)(Commit).result.unwrap()
  open_memory_connection(
    {
      identity: { device: 1UL, inode: last_memory_store_inode.val, },
      backend,
      lose_reply,
      committed_transactions: 0,
      writes: 0,
    },
    physical,
  )
}

///|
fn memory_issue(issue : @sqlite.NativeSqliteIssue) -> String {
  match issue {
    DatabaseClosed => "memory journal is closed"
    Busy => "memory journal still has an active transaction"
    Collision => "changed memory original"
    Physical(reason) => reason
    _ => "memory journal unavailable"
  }
}

///|
pub fn close_memory_journal(
  memory : MemoryJournal,
) -> Result[RetainedMemoryJournal, String] {
  (memory.physical.close)()
  .map_err(memory_issue)
  .map(_ => {
    memory.header_current = false
    { store: Some(memory.store), }
  })
}

///|
pub fn lose_memory_commit_ack(memory : MemoryJournal) -> Result[Unit, String] {
  guard (memory.physical.write_active)() is Ok(true) &&
    !memory.store.lose_reply.val else {
    return Err("expected an unarmed active write")
  }
  memory.store.lose_reply.val = true
  Ok(())
}

///|
pub fn reopen_memory_journal(
  retained : RetainedMemoryJournal,
) -> Result[MemoryJournal, String] {
  guard retained.store is Some(store) else {
    return Err("retained memory journal was already reopened")
  }
  (store.backend.connect)("s7", Existing, None)
  .map_err(memory_issue)
  .map(pair => {
    retained.store = None
    open_memory_connection(store, pair.0)
  })
}

///|
fn w0_original_memory(namespace_name : String, key : String) -> MemoryJournal {
  open_memory_journal([
    { namespace_name, row: { key: "~", revision: 0L, body: b"later", }, },
    {
      namespace_name: "foreign",
      row: { key, revision: 9007199254740993L, body: b"foreign", },
    },
    { namespace_name, row: { key: "!", revision: 0L, body: b"earlier", }, },
  ])
}

///|
fn[T] forbidden_memory_operation() -> Result[T, String] {
  Err("unadmitted memory operation")
}

///|
pub fn funded_memory_port() -> @publication_host.ClientJournalPhysicalPort[
  MemoryJournal,
  @publication_host.ClientJournalPhysicalReadStamp,
  String,
] {
  {
    read_row: (_, _) => forbidden_memory_operation(),
    observe_read_stamp: memory => {
      guard (memory.physical.transaction_active)() is Ok(true) &&
        (memory.physical.write_active)() is Ok(false) &&
        !memory.read_started else {
        return Err("read stamp requires the first access of an active read")
      }
      memory.read_started = true
      (memory.physical.data_version)()
      .map_err(memory_issue)
      .bind(version => {
        match
          memory.connection.observe_read_stamp(memory.store.identity, version) {
          Some(mark) => Ok(mark)
          None => Err("foreign memory store")
        }
      })
    },
    observe_header: (memory, target) => {
      match (memory.physical.transaction_active)() {
        Err(issue) => return Err(memory_issue(issue))
        Ok(false) => return Err("read transaction required")
        Ok(true) => ()
      }
      memory.read_started = true
      memory.events.push("header")
      (memory.physical.observe_header)(target)
      .map_err(memory_issue)
      .map(observed => {
        memory.header_current = observed is Some(_)
        observed
      })
    },
    read_exact_body: (memory, target, observed) => {
      match (memory.physical.transaction_active)() {
        Err(issue) => return Err(memory_issue(issue))
        Ok(active) if !active || !memory.header_current =>
          return Err("expired read scope")
        Ok(_) => ()
      }
      memory.events.push("check original")
      (memory.physical.read_exact_body)(target, observed)
      .map_err(memory_issue)
      .map(row => {
        memory.events.push("body")
        row
      })
    },
    read_body_batch: None,
    match_exact_rows: None,
    insert: (memory, key, body) => {
      memory_mutate(memory, key, None, body).map_err(memory_issue)
    },
    compare_exchange: (memory, key, revision, body) => {
      memory_mutate(memory, key, Some(revision), body).map_err(memory_issue)
    },
    remove_exact: (_, _, _, _) => forbidden_memory_operation(),
    capacity_usage: (_, _) => forbidden_memory_operation(),
    read_capacity: (_, _) => forbidden_memory_operation(),
    reserve_capacity: (_, _, _, _) => forbidden_memory_operation(),
    release_exact_capacity: (_, _, _) => forbidden_memory_operation(),
    grow_capacity: (_, _, _, _, _, _) => forbidden_memory_operation(),
    transaction_step: memory_transaction_step,
    transaction_fenced: _ => forbidden_memory_operation(),
    fence_transactions: memory => memory.events.push("unexpected fence"),
    find_run_definition_key: (_, _) => forbidden_memory_operation(),
    observe_evidence_usage: (_, _, _) => forbidden_memory_operation(),
    read_schema: (_, _) => forbidden_memory_operation(),
    install_schema: (_, _, _) => forbidden_memory_operation(),
    clock: (_, _) => forbidden_memory_operation(),
    random_bytes: (_, _) => forbidden_memory_operation(),
  }
}

///|
fn memory_transaction_step(
  memory : MemoryJournal,
  step : @publication_host.ClientJournalPhysicalTransactionStep,
) -> @publication_host.ClientJournalPhysicalTransactionObservation[String] {
  let writer = (memory.physical.write_active)() is Ok(true)
  let observed = (memory.physical.transaction_step)(step)
  memory.header_current = false
  if (step is BeginDeferred || step is BeginImmediate) &&
    observed.result is Ok(_) {
    memory.read_started = false
  }
  if writer &&
    step is Commit &&
    (
      observed.result is Ok(_) ||
      observed.result is Err({ reply: StepReplyLost, .. })
    ) {
    memory.store.committed_transactions += 1
  }
  if step is Rollback && observed.result is Ok(_) {
    memory.store.lose_reply.val = false
  }
  {
    result: observed.result.map_err(failure => {
      reply: failure.reply,
      cause: memory_issue(failure.cause),
    }),
    state: observed.state.map(value => value.map_err(memory_issue)),
  }
}

///|
fn memory_mutate(
  memory : MemoryJournal,
  target : @publication_host.ClientJournalPhysicalKey,
  revision : Int64?,
  body : Bytes,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  guard (memory.physical.write_active)() is Ok(true) else {
    return Err(Physical("write transaction required"))
  }
  let mutation : @batch.RecordMutation = match revision {
    None => InsertRecord
    Some(value) => ReplaceRecord(value)
  }
  (memory.physical.mutate_record)(
    mutation,
    target,
    body,
    body.length().to_int64(),
  ).map(next => {
    memory.store.writes += 1
    memory.header_current = false
    next
  })
}

///|
pub fn memory_step_disposition(
  memory : MemoryJournal,
  port : @publication_host.ClientJournalPhysicalPort[
    MemoryJournal,
    @publication_host.ClientJournalPhysicalReadStamp,
    String,
  ],
  step : @publication_host.ClientJournalPhysicalTransactionStep,
) -> @publication_host.ClientJournalTransactionDisposition {
  let result = (port.transaction_step)(memory, step)
  let scope : @publication_host.ClientJournalTransactionScopeResult = match
    result.result {
    Ok(_) => ReturnedSuccess
    Err(issue) => ReturnedFailure(issue.reply)
  }
  @publication_host.client_journal_transaction_disposition(
    step,
    scope,
    result.state.bind(state => state.to_option()),
  )
}

///|
priv struct ExpectedOriginalMemoryRead {
  namespace_name : String
  key : String
  revision : Int64
  body_bytes : Int64
}

///|
fn fund_original_memory_read(
  memory : MemoryJournal,
  target : @publication_host.ClientJournalPhysicalReadTarget,
  header : @publication_host.ClientJournalPhysicalHeader,
  expected : ExpectedOriginalMemoryRead,
) -> Result[Unit, String] {
  memory.events.push("fund")
  guard target is @publication_host.ReadAfter(anchor) &&
    anchor.namespace_name == expected.namespace_name &&
    anchor.key == "!" &&
    header.key == expected.key &&
    header.revision == expected.revision &&
    header.body_bytes == expected.body_bytes else {
    return Err("unexpected original target or header")
  }
  Ok(())
}

///|
pub fn assert_original_body(
  namespace_name : String,
  key : String,
  body : Bytes,
  expected : Bytes,
) -> Unit raise {
  let target : @publication_host.ClientJournalPhysicalReadTarget = @publication_host.ReadAfter({
      namespace_name,
      key: "!",
    },
  )
  let memory = w0_original_memory(namespace_name, key)
  let port = funded_memory_port()
  assert_true(
    memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  assert_eq((port.insert)(memory, { namespace_name, key, }, body).unwrap(), 0L)
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let result = @publication_host.read_client_journal_funded_row(
    port,
    memory,
    target,
    {
      namespace_name,
      key,
      revision: 0L,
      body_bytes: expected.length().to_int64(),
    },
    fund_original_memory_read,
  )
  guard result is Ok(Some(row)) else {
    fail("the produced bytes did not return from their original memory row")
  }
  assert_eq(row.revision, 0L)
  assert_eq(row.body, expected)
  assert_eq(memory.events, ["header", "fund", "check original", "body"])
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_eq(memory_write_counts(memory), (1, 1))
}

///|
pub fn memory_write_counts(memory : MemoryJournal) -> (Int32, Int32) {
  (memory.store.committed_transactions, memory.store.writes)
}
