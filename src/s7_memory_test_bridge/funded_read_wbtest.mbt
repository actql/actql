///|
test "S7 corpus memory selects the original named body across insertion order" {
  assert_original_body(
    "content", "rows.jsonl", b"{\"id\":1}\n{\"id\":2}\n", b"{\"id\":1}\n{\"id\":2}\n",
  )
}

///|
test "S7 memory admits one original read stamp and does not reuse it after reopening" {
  let memory = w0_original_memory("content", "unused")
  let port = funded_memory_port()
  let key : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "content",
    key: "!",
  }
  let target = @publication_host.ReadKey(key)
  assert_true((port.observe_read_stamp)(memory) is Err(_))
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let first = (port.observe_read_stamp)(memory).unwrap()
  assert_true((port.observe_read_stamp)(memory) is Err(_))
  let facts = @publication_host.bind_client_journal_fact_generation(
    memory.connection,
  )
  let admitted = facts.admit_read(first).unwrap()
  let row = @publication_host.read_client_journal_funded_row(
      port,
      memory,
      target,
      (),
      (_, request, header, _) => {
        if request is ReadKey(original) &&
          original == key &&
          header == { key: "!", revision: 0L, body_bytes: 7L, } {
          Ok(())
        } else {
          Err("unexpected original point or extent")
        }
      },
    )
    .unwrap()
    .unwrap()
  let observed : Result[@publication_host.ClientJournalPhysicalRow?, String] = Ok(
    Some(row),
  )
  let fact = @publication_host.retain_client_journal_point_fact(
    admitted, target, observed,
  ).unwrap()
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let same = (port.observe_read_stamp)(memory).unwrap()
  assert_true(first.same_physical_mark(same))
  let observed_events = memory.events.length()
  guard fact.lookup(facts.admit_read(same).unwrap(), key, extent => {
      if extent == 7L {
        Ok(())
      } else {
        Err("changed retained extent")
      }
    })
    is Ok(PointObserved(Some(retained_row))) else {
    fail("same memory connection did not reuse the original point")
  }
  assert_eq(retained_row.body, b"earlier")
  assert_eq(memory.events.length(), observed_events)
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  assert_true((port.observe_header)(memory, target) is Ok(Some(_)))
  assert_true((port.observe_read_stamp)(memory) is Err(_))
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  let reopened = reopen_memory_journal(close_memory_journal(memory).unwrap()).unwrap()
  assert_true((port.observe_read_stamp)(memory) is Err(_))
  assert_true(
    memory_step_disposition(reopened, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let other = (port.observe_read_stamp)(reopened).unwrap()
  assert_eq(first.data_version(), other.data_version())
  assert_false(first.same_physical_mark(other))
  assert_true(facts.admit_read(other) is None)
  assert_true(
    memory_step_disposition(reopened, port, Commit) is TransactionAcknowledged,
  )
  close_memory_journal(reopened).unwrap() |> ignore
}

///|
test "S7 corpus memory next uses UTF-8 key order inside the original namespace" {
  let memory = w0_original_memory("content", "unused")
  memory.store.rows.push({
    namespace_name: "binary",
    row: { key: "\u{10000}", revision: 0L, body: b"later", },
  })
  memory.store.rows.push({
    namespace_name: "foreign",
    row: { key: "b", revision: 1L, body: b"foreign", },
  })
  memory.store.rows.push({
    namespace_name: "binary",
    row: { key: "\u{E000}", revision: 9007199254740993L, body: b"next", },
  })
  let target : @publication_host.ClientJournalPhysicalReadTarget = @publication_host.ReadAfter({
      namespace_name: "binary",
      key: "!",
    },
  )
  let port = funded_memory_port()
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let result = @publication_host.read_client_journal_funded_row(
    port,
    memory,
    target,
    {
      namespace_name: "binary",
      key: "\u{E000}",
      revision: 9007199254740993L,
      body_bytes: 4L,
    },
    fund_original_memory_read,
  )
  guard result is Ok(Some(row)) else {
    fail("binary next row did not return from its original memory row")
  }
  assert_eq(row.key, "\u{E000}")
  assert_eq(row.revision, 9007199254740993L)
  assert_eq(row.body, b"next")
  assert_eq(memory.events, ["header", "fund", "check original", "body"])
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
}
