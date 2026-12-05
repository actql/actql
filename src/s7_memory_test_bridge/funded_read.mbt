///|
pub struct MemoryRecord {
  namespace_name : String
  row : @publication_host.ClientJournalPhysicalRow
}

///|
priv struct MemoryStore {
  identity : @publication_host.ClientJournalPhysicalDatabaseIdentity
  mut rows : Array[MemoryRecord]
  mut committed_transactions : Int32
  mut writes : Int32
}

///|
pub struct MemoryJournal {
  priv store : MemoryStore
  priv connection : @publication_host.ClientJournalPhysicalConnection
  events : Array[String]
  priv mut closed : Bool
  mut transaction : Array[MemoryRecord]?
  mut writable : Bool
  mut lose_next_commit_reply : Bool
  mut generation : Int32
  mut header_generation : Int32?
  priv mut read_started : Bool
}

///|
pub struct RetainedMemoryJournal {
  priv mut store : MemoryStore?
}

///|
fn open_memory_connection(store : MemoryStore) -> MemoryJournal {
  {
    store,
    connection: @publication_host.bind_client_journal_physical_connection(
      store.identity,
    ),
    events: [],
    closed: false,
    transaction: None,
    writable: false,
    lose_next_commit_reply: false,
    generation: 0,
    header_generation: None,
    read_started: false,
  }
}

///|
let last_memory_store_inode : Ref[UInt64] = Ref(0UL)

///|
fn open_memory_journal(rows : Array[MemoryRecord]) -> MemoryJournal {
  last_memory_store_inode.val += 1UL
  open_memory_connection({
    identity: { device: 1UL, inode: last_memory_store_inode.val, },
    rows,
    committed_transactions: 0,
    writes: 0,
  })
}

///|
pub fn close_memory_journal(
  memory : MemoryJournal,
) -> Result[RetainedMemoryJournal, String] {
  if memory.closed {
    return Err("memory journal is closed")
  }
  if memory.transaction is Some(_) {
    return Err("memory journal still has an active transaction")
  }
  memory.closed = true
  memory.header_generation = None
  Ok({ store: Some(memory.store), })
}

///|
pub fn lose_memory_commit_ack(memory : MemoryJournal) -> Result[Unit, String] {
  if memory.closed ||
    !memory.writable ||
    memory.transaction is None ||
    memory.lose_next_commit_reply {
    return Err("expected an unarmed active write")
  }
  memory.lose_next_commit_reply = true
  Ok(())
}

///|
pub fn reopen_memory_journal(
  retained : RetainedMemoryJournal,
) -> Result[MemoryJournal, String] {
  guard retained.store is Some(store) else {
    return Err("retained memory journal was already reopened")
  }
  retained.store = None
  Ok(open_memory_connection(store))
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
fn memory_lookup(
  memory : MemoryJournal,
  target : @publication_host.ClientJournalPhysicalReadTarget,
) -> @publication_host.ClientJournalPhysicalRow? {
  let mut found : @publication_host.ClientJournalPhysicalRow? = None
  for entry in memory.transaction.unwrap_or(memory.store.rows) {
    match target {
      @publication_host.ReadKey(key) =>
        if entry.namespace_name == key.namespace_name &&
          entry.row.key == key.key {
          return Some(entry.row)
        }
      @publication_host.ReadAfter(key) =>
        if entry.namespace_name == key.namespace_name &&
          @utf8.encode(entry.row.key).lexical_compare(@utf8.encode(key.key)) > 0 {
          let earlier = match found {
            None => true
            Some(row) =>
              @utf8.encode(entry.row.key).lexical_compare(@utf8.encode(row.key)) <
              0
          }
          if earlier {
            found = Some(entry.row)
          }
        }
    }
  }
  found
}

///|
fn physical_header(
  row : @publication_host.ClientJournalPhysicalRow,
) -> @publication_host.ClientJournalPhysicalHeader {
  {
    key: row.key,
    revision: row.revision,
    body_bytes: row.body.length().to_int64(),
  }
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
      if memory.closed ||
        memory.transaction is None ||
        memory.writable ||
        memory.read_started {
        return Err("read stamp requires the first access of an active read")
      }
      memory.read_started = true
      // The retained handle excludes other writers. The physical mark stays
      // fixed and Common handles invalidation after this connection's writes.
      match memory.connection.observe_read_stamp(memory.store.identity, 1U) {
        Some(mark) => Ok(mark)
        None => Err("foreign memory store")
      }
    },
    observe_header: (memory, target) => {
      if memory.closed {
        return Err("memory journal is closed")
      }
      guard memory.transaction is Some(_) else {
        return Err("read transaction required")
      }
      memory.read_started = true
      memory.events.push("header")
      let row = memory_lookup(memory, target)
      memory.header_generation = if row is Some(_) {
        Some(memory.generation)
      } else {
        None
      }
      Ok(row.map(physical_header))
    },
    read_exact_body: (memory, target, observed) => {
      if memory.closed {
        return Err("memory journal is closed")
      }
      memory.events.push("check original")
      if memory.transaction is None ||
        memory.header_generation != Some(memory.generation) {
        Err("expired read scope")
      } else {
        match memory_lookup(memory, target) {
          Some(row) if physical_header(row) == observed => {
            memory.events.push("body")
            Ok(row)
          }
          _ => Err("changed physical header")
        }
      }
    },
    read_body_batch: None,
    match_exact_rows: None,
    insert: memory_insert,
    compare_exchange: memory_compare_exchange,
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
  if memory.closed {
    return {
      result: Err({
        reply: @publication_host.StepNotIssued,
        cause: "memory journal is closed",
      }),
      state: Some(Ok(@publication_host.NoActiveTransaction)),
    }
  }
  let pending = memory.transaction
  let result : Result[
    Unit,
    @publication_host.ClientJournalPhysicalTransactionFailure[String],
  ] = match (step, pending) {
    (BeginDeferred | BeginImmediate, None) => {
      memory.transaction = Some(memory.store.rows.copy())
      memory.writable = step == @publication_host.BeginImmediate
      memory.read_started = false
      Ok(())
    }
    (Commit | Rollback, Some(rows)) => {
      memory.transaction = None
      let write_commit = step == @publication_host.Commit && memory.writable
      memory.writable = false
      if write_commit {
        memory.store.rows = rows
        memory.store.committed_transactions += 1
      }
      if write_commit && memory.lose_next_commit_reply {
        memory.lose_next_commit_reply = false
        Err({
          reply: @publication_host.StepReplyLost,
          cause: "lost commit reply",
        })
      } else {
        Ok(())
      }
    }
    _ =>
      Err({
        reply: @publication_host.StepNotIssued,
        cause: "wrong transaction phase",
      })
  }
  memory.generation += 1
  {
    result,
    state: Some(
      Ok(
        if memory.transaction is Some(_) {
          @publication_host.ActiveTransaction
        } else {
          @publication_host.NoActiveTransaction
        },
      ),
    ),
  }
}

///|
fn memory_insert(
  memory : MemoryJournal,
  target : @publication_host.ClientJournalPhysicalKey,
  body : Bytes,
) -> Result[Int64, String] {
  if memory.closed {
    return Err("memory journal is closed")
  }
  guard memory.writable && memory.transaction is Some(rows) else {
    return Err("write transaction required")
  }
  guard memory_lookup(memory, @publication_host.ReadKey(target)) is None else {
    return Err("existing memory row")
  }
  rows.push({
    namespace_name: target.namespace_name,
    row: { key: target.key, revision: 0L, body, },
  })
  memory.store.writes += 1
  memory.generation += 1
  Ok(0L)
}

///|
fn memory_compare_exchange(
  memory : MemoryJournal,
  target : @publication_host.ClientJournalPhysicalKey,
  revision : Int64,
  body : Bytes,
) -> Result[Int64, String] {
  if memory.closed {
    return Err("memory journal is closed")
  }
  guard memory.writable && memory.transaction is Some(rows) else {
    return Err("write transaction required")
  }
  for index, entry in rows {
    if entry.namespace_name == target.namespace_name &&
      entry.row.key == target.key {
      guard entry.row.revision == revision && revision < 9223372036854775807L else {
        return Err("changed memory row")
      }
      rows[index] = {
        ..entry,
        row: { ..entry.row, revision: revision + 1L, body, },
      }
      memory.store.writes += 1
      memory.generation += 1
      return Ok(revision + 1L)
    }
  }
  Err("missing memory row")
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
