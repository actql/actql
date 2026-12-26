///|
// This shape fixture exercises the Common journal. It does not authenticate
// an epoch on behalf of the installed Host.
let memory_submission_token : String =
  #|{"authenticator":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","authorityScopeCid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","epochNonce":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","expiresAt":2000,"notBefore":1000,"version":"actql-submission-epoch/0.1"}

///|
let memory_submission_intent : String =
  #|{"input":{"format":"aql-text","text":"SELECT n FROM UNNEST([1,2,2,3]) AS n EXCEPT DISTINCT SELECT n FROM UNNEST([2,4]) AS n ORDER BY n"},"kind":"aql","parameters":null}

///|
fn stage_memory_journal_plan(
  memory : MemoryJournal,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
) -> Result[Unit, String] {
  guard !memory.closed && memory.writable && memory.transaction is Some(rows) else {
    return Err("write transaction required")
  }
  let matches = (expected : @publication_host.ClientJournalPhysicalExactRow) => {
    let target : @publication_host.ClientJournalPhysicalKey = {
      namespace_name: expected.namespace_name,
      key: expected.row.key,
    }
    memory_lookup(memory, @publication_host.ReadKey(target)) is Some(actual) &&
    actual.revision == expected.row.revision &&
    actual.body == expected.row.body
  }
  let conflict = "changed memory original"
  plan.stage(
    guards => if guards.all(matches) { Ok(()) } else { Err(conflict) },
    replacement => {
      let { original, revision, body, } = replacement
      for index, entry in rows {
        if entry.namespace_name == original.namespace_name &&
          entry.row.key == original.row.key &&
          entry.row.revision == original.row.revision &&
          entry.row.body == original.row.body {
          rows[index] = { ..entry, row: { ..entry.row, revision, body, }, }
          memory.store.writes += 1
          memory.generation += 1
          return Ok(())
        }
      }
      Err(conflict)
    },
    mutation => {
      let observed = memory_lookup(
        memory,
        @publication_host.ReadKey(mutation.target),
      )
      match (mutation.expected_revision, observed) {
        (None, None) =>
          memory_insert(memory, mutation.target, mutation.body).map(_ => true)
        (Some(revision), Some(row)) if row.revision == revision =>
          memory_compare_exchange(
            memory,
            mutation.target,
            revision,
            mutation.body,
          ).map(_ => true)
        _ => Ok(false)
      }
    },
    original => Ok(matches(original)),
    conflict,
  )
}

///|
test "S7 memory recovers original compat-13 Preparing after commit reply loss without writes" {
  let token = @publication_host.admit_client_submission_epoch_token(
    memory_submission_token,
  ).unwrap()
  let reference = @publication_host.prepare_client_submission_reference_record(
    token, "original-submit",
  ).unwrap()
  let key = @publication_host.client_submission_reference_record_request_id(
    reference,
  )
  assert_eq(
    key, "sha256:60829347a8a67a0290d02e6fc991daaec4bb8097d27c611bd9f6c572ba293267",
  )
  let intent = @publication_host.prepare_client_submitted_intent(
    memory_submission_intent, 65536, 8192, 64,
  ).unwrap()
  let memory = new_memory_submission_journal()
  let port = funded_memory_port()
  assert_true(
    memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  guard prepare_memory_submission(memory, reference, intent, 1500.0)
    is Ok(Append(append)) else {
    fail("Common must prepare the first original intent")
  }
  let (original, bytes, issued_revision, issued) = @publication_host.client_submitted_journal_append_rows(
    append,
  )
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_submitted_intents",
    key,
  }
  assert_eq(original, key)
  assert_eq((issued_revision, issued), (0L, b"1"))
  let (usage_revision, usage) = @publication_host.client_submitted_journal_append_usage(
    append,
  ).unwrap()
  stage_memory_journal_plan(memory, {
    guards: [],
    mutations: [
      {
        target: memory_issued_key,
        expected_revision: Some(issued_revision),
        body: issued,
      },
      {
        target: memory_usage_key,
        expected_revision: Some(usage_revision),
        body: usage,
      },
      { target, expected_revision: None, body: bytes, },
    ],
    exact_replacement: None,
  }).unwrap()
  memory.lose_next_commit_reply = true
  assert_true(
    memory_step_disposition(memory, port, Commit)
    is TransactionRequiresReconciliation,
  )
  assert_true(memory.transaction is None)
  assert_eq(
    (memory_write_counts(memory), memory.store.rows.length()),
    ((1, 3), 3),
  )

  // Start a new read; no Run was selected or started, and no write is permitted.
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  guard prepare_memory_submission(memory, reference, intent, 2000.0)
    is Ok(Retained(saved)) else {
    fail("same expired reference must observe the successful original commit")
  }
  let saved_row = @publication_host.client_saved_submission_row(saved)
  assert_eq(
    (saved_row.key, saved_row.revision, saved_row.body),
    (key, 0L, bytes),
  )
  let record = @publication_host.client_saved_submission_record(saved)
  assert_eq(
    @publication_host.client_submitted_intent_wire(record.intent),
    memory_submission_intent,
  )
  assert_true(record.run_admission is None)
  let other = @publication_host.prepare_client_submission_reference_record(
    token, "other-submission",
  ).unwrap()
  assert_true(
    prepare_memory_submission(memory, other, intent, 2000.0)
    is Err(EpochRejected(Expired)),
  )
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_eq(
    (memory_write_counts(memory), memory.store.rows.length()),
    ((1, 3), 3),
  )
}

///|
test "S7 memory rolls back staged CAS and refuses a write through a read scope" {
  let memory = new_memory_submission_journal()
  let port = funded_memory_port()
  let original : @publication_host.ClientJournalPhysicalExactRow = {
    namespace_name: memory_issued_key.namespace_name,
    row: { key: memory_issued_key.key, revision: 0L, body: b"0", },
  }
  let plan : @publication_host.ClientJournalPhysicalWritePlan = {
    guards: [original],
    mutations: [],
    exact_replacement: Some({ original, revision: 1L, body: b"1", }),
  }
  assert_true(
    memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  stage_memory_journal_plan(memory, plan).unwrap()
  assert_true(
    stage_memory_journal_plan(memory, plan) is Err("changed memory original"),
  )
  assert_true(
    memory_step_disposition(memory, port, Rollback) is TransactionAcknowledged,
  )
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  assert_true(
    stage_memory_journal_plan(memory, plan) is Err("write transaction required"),
  )
  let issued = read_memory_submission_point(memory, ReadKey(memory_issued_key))
    .unwrap()
    .unwrap()
  assert_eq((issued.revision, issued.body), (0L, b"0"))
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_eq(
    (memory_write_counts(memory), memory.store.rows.length()),
    ((0, 1), 2),
  )
}

///|
test "S7 memory rejects a prior read header after the original scope closes" {
  let memory = new_memory_submission_journal()
  let port = funded_memory_port()
  let target : @publication_host.ClientJournalPhysicalReadTarget = ReadKey(
    memory_issued_key,
  )
  assert_true(
    (port.observe_header)(memory, target) is Err("read transaction required"),
  )
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let original = (port.observe_header)(memory, target).unwrap().unwrap()
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_true(
    memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  assert_true(
    (port.read_exact_body)(memory, target, original)
    is Err("expired read scope"),
  )
  let current = read_memory_submission_point(memory, target).unwrap().unwrap()
  assert_eq((current.revision, current.body), (0L, b"0"))
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  assert_eq(memory_write_counts(memory), (0, 0))
}

///|
test "S7 memory close retires the original handle and retains one store for Saved" {
  let memory = new_memory_submission_journal()
  let port = funded_memory_port()
  let target : @publication_host.ClientJournalPhysicalReadTarget = ReadKey(
    memory_issued_key,
  )
  assert_true(
    memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  assert_eq(
    (port.compare_exchange)(memory, memory_issued_key, 0L, b"7").unwrap(),
    1L,
  )
  assert_true(
    close_memory_journal(memory)
    is Err("memory journal still has an active transaction"),
  )
  let original = (port.observe_header)(memory, target).unwrap().unwrap()
  assert_true(
    memory_step_disposition(memory, port, Commit) is TransactionAcknowledged,
  )
  let retained = close_memory_journal(memory).unwrap()
  assert_true(close_memory_journal(memory) is Err("memory journal is closed"))
  assert_true(
    (port.observe_header)(memory, target) is Err("memory journal is closed"),
  )
  assert_true(
    (port.read_exact_body)(memory, target, original)
    is Err("memory journal is closed"),
  )
  assert_true(
    (port.transaction_step)(memory, BeginImmediate).result
    is Err({ reply: StepNotIssued, .. }),
  )
  let saved = reopen_memory_journal(retained).unwrap()
  assert_true(
    memory_step_disposition(saved, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  assert_true(
    (port.read_exact_body)(saved, target, original) is Err("expired read scope"),
  )
  let row = read_memory_submission_point(saved, target).unwrap().unwrap()
  assert_eq((row.revision, row.body), (1L, b"7"))
  assert_true(
    memory_step_disposition(saved, port, Commit) is TransactionAcknowledged,
  )
  close_memory_journal(saved).unwrap() |> ignore
  assert_true(
    reopen_memory_journal(retained)
    is Err("retained memory journal was already reopened"),
  )
  assert_eq(memory_write_counts(saved), (1, 1))
}
