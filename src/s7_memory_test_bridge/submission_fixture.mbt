///|
let memory_issued_key : @publication_host.ClientJournalPhysicalKey = {
  namespace_name: "client_submitted_intent_custody",
  key: "issued",
}

///|
let memory_usage_key : @publication_host.ClientJournalPhysicalKey = {
  namespace_name: "client_submitted_intent_usage",
  key: "retained",
}

///|
pub fn read_memory_submission_point(
  memory : MemoryJournal,
  target : @publication_host.ClientJournalPhysicalReadTarget,
) -> Result[@publication_host.ClientJournalPhysicalRow?, String] {
  @publication_host.read_client_journal_funded_row(
    funded_memory_port(),
    memory,
    target,
    65536L,
    (_, _, header, bound) => {
      if header.body_bytes <= bound {
        Ok(())
      } else {
        Err("memory read bound")
      }
    },
  )
}

///|
pub fn prepare_memory_submission(
  memory : MemoryJournal,
  reference : @publication_host.ClientSubmissionReferenceRecord,
  intent : @publication_host.ClientSubmittedIntent,
  now : Double,
) -> Result[
  @publication_host.ClientSubmittedJournalAppendPlan,
  @publication_host.ClientSubmittedJournalAppendIssue[String],
] {
  let validity = @publication_host.submission_epoch_validity(
    @publication_host.client_submission_epoch_token_body(
      @publication_host.client_submission_reference_record_epoch(reference),
    ),
    now,
  ).unwrap()
  @publication_host.prepare_client_submitted_journal_append(
    reference,
    intent,
    validity,
    1024,
    (table, key) => {
      read_memory_submission_point(
        memory,
        ReadAfter({ namespace_name: table, key, }),
      )
    },
    (table, key) => {
      read_memory_submission_point(
        memory,
        ReadKey({ namespace_name: table, key, }),
      )
    },
    row => {
      @publication_host.decode_client_submitted_journal_row(row.body).map_err(_ => {
        "submission custody"
      })
    },
    _ => Err("unexpected Compute admission"),
    "submission custody",
    usage=Some(() => {
      read_memory_submission_point(memory, ReadKey(memory_usage_key))
    }),
  )
}

///|
pub fn new_memory_submission_journal() -> MemoryJournal {
  open_memory_journal([
    {
      namespace_name: memory_issued_key.namespace_name,
      row: { key: memory_issued_key.key, revision: 0L, body: b"0", },
    },
    {
      namespace_name: memory_usage_key.namespace_name,
      row: { key: memory_usage_key.key, revision: 0L, body: b"0:0", },
    },
  ])
}

///|
pub fn memory_stage_preparing(
  memory : MemoryJournal,
  reference : @publication_host.ClientSubmissionReferenceRecord,
  intent : @publication_host.ClientSubmittedIntent,
  now : Double,
) -> @publication_host.ClientJournalPhysicalKey raise {
  let port = funded_memory_port()
  guard prepare_memory_submission(memory, reference, intent, now)
    is Ok(Append(append)) else {
    fail("the original memory Submission must be newly prepared")
  }
  let (key, body, issued_revision, issued) = @publication_host.client_submitted_journal_append_rows(
    append,
  )
  let (usage_revision, usage) = @publication_host.client_submitted_journal_append_usage(
    append,
  ).unwrap()
  assert_eq(
    (port.compare_exchange)(memory, memory_issued_key, issued_revision, issued).unwrap(),
    issued_revision + 1L,
  )
  assert_eq(
    (port.compare_exchange)(memory, memory_usage_key, usage_revision, usage).unwrap(),
    usage_revision + 1L,
  )
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_submitted_intents",
    key,
  }
  assert_eq((port.insert)(memory, target, body).unwrap(), 0L)
  target
}
