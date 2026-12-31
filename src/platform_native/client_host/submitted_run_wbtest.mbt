///|
fn submitted_run_admission_body(
  admission : NativeClientSubmittedRunAdmission,
) -> Result[String, NativeClientRunJournalIssue] {
  @host.client_submitted_run_admission_wire(
    admission.request,
    admission.run_definition_cid,
    admission.revision,
  ).map_err(issue => {
    match issue {
      @host.Encoding => Encoding
      @host.CustodyLost => CustodyLost
    }
  })
}

///|
fn read_submitted_run_admission(
  wire : String,
) -> Result[NativeClientSubmittedRunAdmission, NativeClientRunJournalIssue] {
  @host.admit_client_submitted_run_admission_wire(wire)
  .map(value => {
    request: value.0,
    run_definition_cid: value.1,
    revision: value.2,
  })
  .map_err(issue => {
    match issue {
      @host.Encoding => Encoding
      @host.CustodyLost => CustodyLost
    }
  })
}

///|
fn submitted_run_test_input(
  reference : NativeClientSubmissionReference,
  run_id : String,
  scope~ : String = "sha256:" + "a".repeat(64),
) -> (
  @host.ClientSubmittedIntent,
  NativeClientSubmittedPreparation,
  @host.ClientRequestIdentity,
  @host.ClientCompiledRun,
  @publication.PublicationContract,
) raise {
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    preparation_values_document() +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = submitted_prepare(intent).unwrap()
  guard preparation.preparation is Computation(prepared) else {
    fail("ordinary original input was not prepared")
  }
  let (request, _, compiled, definition) = journal_test_prepared_run(
    prepared,
    reference.request_id,
    run_id,
    scope~,
  )
  (intent, preparation, request, compiled, definition)
}

///|
test "Native original Run admission retains exact revisions and refuses numeric or malformed text" {
  let (request, _, _, definition) = journal_test_run(
    "revision-request", "revision-run",
  )
  for revision in [0L, 9007199254740993L, 9223372036854775807L] {
    let admission : NativeClientSubmittedRunAdmission = {
      request,
      run_definition_cid: @publication.publication_contract_identity(definition),
      revision,
    }
    let wire = submitted_run_admission_body(admission).unwrap()
    assert_eq(read_submitted_run_admission(wire).unwrap().revision, revision)
    assert_true(
      read_submitted_run_admission(
        wire.replace(
          old="\"admitted_revision\":\"" + revision.to_string() + "\"",
          new="\"admitted_revision\":" + revision.to_string(),
        ),
      )
      is Err(CustodyLost),
    )
  }
  let wire = submitted_run_admission_body({
    request,
    run_definition_cid: @publication.publication_contract_identity(definition),
    revision: 0L,
  }).unwrap()
  for malformed in ["-1", "00", "9223372036854775808"] {
    assert_true(
      read_submitted_run_admission(
        wire.replace(
          old="\"admitted_revision\":\"0\"",
          new="\"admitted_revision\":\"" + malformed + "\"",
        ),
      )
      is Err(CustodyLost),
    )
  }
}

///|
test "Native original Submission and Run acceptance are atomic immutable and recoverable" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submitted-run-reopen",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "original-run",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let record = journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1002.0,
    )
    .unwrap()
  guard native_client_submitted_run_admission(record) is Some(admission) else {
    fail("original Run admission was not retained")
  }
  assert_eq(
    native_client_submitted_run_definition_cid(admission),
    @publication.publication_contract_identity(definition),
  )
  assert_eq(native_client_submitted_run_admission_revision(admission), 0L)
  guard journal.lookup(request, true) is Ok(Retained(run)) else {
    fail("original Run binding missing")
  }
  assert_false(run.dispatch_reserved)
  assert_false(run.physical_start_claimed)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 1)
  assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
  let repeated = journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1003.0,
    )
    .unwrap()
  assert_eq(repeated.revision, record.revision)
  // A later control revision cannot overwrite the immutable acceptance fact.
  journal
  .reserve_dispatch_with_operations(
    request,
    true,
    operations=standalone_journal_access(journal.database),
  )
  .unwrap()
  |> ignore
  database.close_checked().unwrap()
  let database = epoch_test_database("client-submitted-run-reopen")
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let authority = open_native_client_epoch_authority(
    database,
    epoch_test_crypto(),
    100.0,
  ).unwrap()
  let reference = admit_native_client_submission_reference(reference.wire).unwrap()
  guard journal.lookup_submitted_intent(
      authority, reference, scope, true, 1100.0,
    )
    is Ok(Submitted(restored)) &&
    native_client_submitted_run_admission(restored) is Some(admission) else {
    fail("expired original reference lost its accepted Run")
  }
  assert_eq(
    native_client_submitted_run_definition_cid(admission),
    @publication.publication_contract_identity(definition),
  )
  assert_eq(admission.revision, 0L)
  let original_request = native_client_submitted_run_request(admission)
  guard journal.lookup(original_request, true) is Ok(Retained(run)) else {
    fail("restored original Run is unavailable")
  }
  assert_eq(run.revision, 1L)
  assert_true(run.dispatch_reserved)
  assert_false(run.physical_start_claimed)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 1)
  database.close_checked().unwrap()
}

///|
test "Native first Run Write honors the original Request cancellation after reopening" {
  let name = "client-submitted-request-cancelled"
  let (database, journal, authority, reference) = submitted_test_setup(name)
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "cancelled-run",
  )
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let base = standalone_journal_access(database)
  let operations = {
    ..base,
    reads: { ..base.reads, before_submitted_decode: Some(_ => Ok(())), },
    construction: OriginalConstruction((_, _, _) => Ok(())),
  }
  for attempt in ["original-submit", "replayed-submit"] {
    journal
    .record_submitted_intent_with_operations(
      authority,
      reference,
      intent,
      scope,
      true,
      1001.0,
      operations~,
      preparing_attempt=Some((namespace_id, attempt)),
    )
    .unwrap()
    |> ignore
  }
  let read = (namespace_name, key, max_body_bytes) => {
    journal.read_bounded_journal_point(
      { key: { namespace_name, key, }, max_body_bytes, },
      Some(operations.reads),
    )
  }
  assert_eq(
    @host.read_client_submission_preparing_attempt(
      namespace_id,
      reference.original,
      intent,
      read,
      CustodyLost,
    ).unwrap(),
    Some("original-submit"),
  )
  let publisher_calls = Ref(0)
  let cancel = () => {
    journal.record_original_request_cancellation(
      authority,
      namespace_id,
      scope,
      "operator",
      reference.request_id,
      () => true,
      _ => {
        publisher_calls.val += 1
        Err(CustodyLost)
      },
      operations,
      return_refused_write=false,
    )
  }
  assert_true(cancel() is Ok(Some((AcceptCancellation, None))))
  assert_true(cancel() is Ok(Some((AlreadyRequested, None))))
  assert_eq(publisher_calls.val, 0)
  let receipt_key = @host.client_request_scope_cid(request)
  let receipt = database
    .read(@host.CLIENT_REQUEST_CANCELLATION_NAMESPACE, receipt_key)
    .unwrap()
  database.close_checked().unwrap()

  let database = epoch_test_database(name)
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let authority = open_native_client_epoch_authority(
    database,
    epoch_test_crypto(),
    100.0,
  ).unwrap()
  let lookup = () => {
    journal.lookup_submitted_intent(authority, reference, scope, true, 1002.0)
  }
  guard lookup() is Ok(Submitted(record)) else {
    fail("missing original submission")
  }
  assert_eq(native_client_submitted_intent_revision(record), 0L)
  assert_true(native_client_submitted_run_admission(record) is None)
  assert_true(
    native_local_submission_record_phase(record) is PreparationRefused,
  )
  assert_eq(
    native_client_submitted_preparation_problem(record),
    Some(("ClientRequestCancelled", "operation_failed")),
  )
  assert_eq(
    native_client_submitted_preparation_refusal_phase(record),
    "preparation_failed",
  )
  let accept = now => {
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      now,
    )
  }
  assert_true(accept(1002.0) is Err(RequestCancelled))
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  assert_true(journal.lookup(request, true) is Ok(UnresolvedHistory))
  let operations = standalone_journal_access(database)
  (operations.compare_exchange)(
    @host.CLIENT_REQUEST_CANCELLATION_NAMESPACE,
    receipt_key,
    0L,
    receipt.body,
  ).unwrap()
  |> ignore
  assert_true(lookup() is Err(CustodyLost))
  assert_true(accept(1003.0) is Err(CustodyLost))
  assert_true(
    database.read("client_runs", @host.client_request_scope_cid(request))
    is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
}

///|
fn admitted_request_cancellation_fixture(
  name : String,
) -> (
  @sqlite.Database,
  NativeClientRunJournal,
  @host.ClientRequestIdentity,
  NativeClientSubmissionReference,
  String,
  NativeClientJournalOperationAccess,
  (String, () -> Bool, NativeClientJournalOperationAccess, Bool) -> Result[
    (@host.ClientRunCancellationAction, (String, Int64)?)?,
    NativeClientRunJournalIssue,
  ],
) raise {
  let (database, journal, authority, reference) = named_test_setup(name)
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "admitted-cancelled-run",
  )
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let cid = @publication.publication_contract_identity(definition)
  let base = standalone_journal_access(database)
  let operations = {
    ..base,
    reads: { ..base.reads, before_submitted_decode: Some(_ => Ok(())), },
    construction: OriginalConstruction((_, _, _) => Ok(())),
  }
  let actor = "operator"
  let request_name = "named-cancelled-request"
  let (name_key, index) = native_client_submitted_name_index(
    namespace_id, actor, request_name, scope,
  ).unwrap()
  journal
  .resolve_submitted_name(
    authority,
    name_key,
    index,
    intent,
    Some(reference),
    scope,
    1001.0,
    () => true,
    operations,
    preparing_attempt=Some((namespace_id, "original-submit")),
  )
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  let cancel = (request_id, current, operations, return_refused_write) => {
    journal.record_original_request_cancellation(
      authority,
      namespace_id,
      scope,
      actor,
      request_id,
      current,
      _ => Err(CustodyLost),
      operations,
      return_refused_write~,
    )
  }
  (database, journal, request, reference, cid, operations, cancel)
}

///|
test "Native Request cancellation records one cancellation head for the admitted Run" {
  let (database, journal, request, reference, cid, operations, cancel_original) = admitted_request_cancellation_fixture(
    "client-admitted-request-cancellation",
  )
  let request_name = "named-cancelled-request"
  let cancel = (request_id, current) => {
    cancel_original(request_id, current, operations, false)
  }
  assert_true(cancel(request_name, () => false) is Err(AuthorizationDenied))
  assert_eq(cancellation_custody(database, 8).unwrap().0, 0)
  assert_true(
    cancel(request_name, () => true)
    is Ok(Some((AcceptCancellation, Some((original, 1L))))) &&
    original == cid,
  )
  assert_true(
    cancel(reference.request_id, () => true)
    is Ok(Some((AlreadyRequested, Some((original, 1L))))) &&
    original == cid,
  )
  assert_eq(cancellation_custody(database, 8).unwrap().0, 1)
  guard journal.lookup(request, true) is Ok(Retained(run)) else {
    fail("the cancellation lost the original Run")
  }
  assert_true(run.cancellation_requested())
  assert_false(run.physical_start_claimed)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native Request cancellation rolls back an active COMMIT refusal and quarantines a lost reply" {
  for reply_lost in [false, true] {
    let (database, journal, request, _, cid, operations, cancel) = admitted_request_cancellation_fixture(
      "client-request-cancel-commit-" + reply_lost.to_string(),
    )
    let calls : Array[String] = []
    let reads = {
      ..journal_test_read_access(database, calls),
      before_submitted_decode: operations.reads.before_submitted_decode,
    }
    let operations = { ..operations, reads, }
    if reply_lost {
      client_test_fail_commit_reply(database, 1)
    } else {
      client_test_fail_commit(database, 1)
    }
    let cancelled = cancel(
      "named-cancelled-request",
      () => true,
      operations,
      true,
    )
    if reply_lost {
      assert_true(
        cancelled is Err(JournalStepFailed(step, None)) &&
        journal_test_original_commit_failure(step, true),
      )
      assert_eq(calls[calls.length() - 1], "fence")
      assert_true(database.transaction_fenced())
      assert_true(
        journal.lookup_with_reads(request, true, reads=Some(reads))
        is Err(Fenced),
      )
    } else {
      assert_true(
        cancelled is Err(JournalStepFailed(CommitRolledBack(observation), None)) &&
        observation.result is Err({ reply: SqlNotIssued, .. }) &&
        observation.state is Some(Ok(@sqlite.ActiveSqliteTransaction)),
      )
      assert_eq(calls[calls.length() - 1], "rollback")
      assert_false(database.transaction_fenced())
      assert_true(
        database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction),
      )
      assert_eq(cancellation_custody(database, 8).unwrap().0, 0)
      guard journal.lookup_with_reads(request, true, reads=Some(reads))
        is Ok(Retained(run)) else {
        fail("the original Journal route lost its Run after rollback")
      }
      assert_false(run.cancellation_requested())
      assert_true(
        cancel("named-cancelled-request", () => true, operations, true)
        is Ok(Some((AcceptCancellation, Some((original, 1L))))) &&
        original == cid,
      )
    }
    database.close_checked().unwrap()
  }
}

///|
test "Native original Run acceptance refuses changed intent foreign owners and references" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submitted-run-refusals",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "original-run",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, false,
      1002.0,
    )
    is Err(AuthorizationDenied),
  )
  let foreign = prepare_native_client_submission_reference(
    reference.epoch,
    "different-submit",
  ).unwrap()
  assert_true(
    journal.accept_submitted_run(
      authority, foreign, preparation, request, compiled, definition, scope, true,
      1002.0,
    )
    is Err(InvalidSubmission),
  )
  // Equal semantic CIDs are insufficient: the existing compilation must retain
  // the exact preparation owner, not an independently reconstructed handle.
  let (_, _, foreign_compiled, _) = journal_test_run(
    reference.request_id,
    "original-run",
  )
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, foreign_compiled, definition, scope,
      true, 1002.0,
    )
    is Err(ChangedIntent),
  )
  let changed_intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    preparation_values_document().replace(old="{\"id\":1}", new="{\"id\":3}") +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let changed_preparation = submitted_prepare(changed_intent).unwrap()
  guard changed_preparation.preparation is Computation(changed) else {
    fail("changed original was not prepared")
  }
  let (changed_request, _, changed_compiled, changed_definition) = journal_test_prepared_run(
    changed,
    reference.request_id,
    "changed-run",
  )
  assert_true(
    journal.accept_submitted_run(
      authority, reference, changed_preparation, changed_request, changed_compiled,
      changed_definition, scope, true, 1002.0,
    )
    is Err(ChangedIntent),
  )
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  guard journal.lookup_submitted_intent(
      authority, reference, scope, true, 1003.0,
    )
    is Ok(Submitted(original)) else {
    fail("refusal changed original intent")
  }
  assert_true(original.run_admission is None)
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1004.0,
  )
  .unwrap()
  |> ignore
  let other_definition = @host.issue_client_compiled_run_definition(
    compiled, "local-test", "replacement-run", "2026-10-10T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, other_definition, scope,
      true, 1005.0,
    )
    is Err(ForeignRun),
  )
  assert_eq(run_journal_custody(database, 8).unwrap().0, 1)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native original Run acceptance separates commit loss and reply loss without partial binding" {
  for reply_lost in [false, true] {
    let name = "client-submitted-run-unknown-" + reply_lost.to_string()
    let (database, journal, authority, reference) = submitted_test_setup(name)
    let scope = "sha256:" + "a".repeat(64)
    let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
      reference, "original-run",
    )
    journal
    .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
    .unwrap()
    |> ignore
    let deadline = @host.prepare_client_request_lookup_deadline(
      reference.original,
      request,
      @publication.publication_contract_identity(definition),
      "1970-01-01T00:00:01.002Z",
      (_, _, _) => Ok(()),
    ).unwrap()
    submitted_test_fail_commit_after(database, 1, reply_lost)
    assert_true(
      journal.accept_submitted_run(
        authority, reference, preparation, request, compiled, definition, scope,
        true, 1002.0,
      )
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_true(database.transaction_fenced())
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let database = epoch_test_database(name)
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let authority = open_native_client_epoch_authority(
      database,
      epoch_test_crypto(),
      100.0,
    ).unwrap()
    let reference = admit_native_client_submission_reference(reference.wire).unwrap()
    guard journal.lookup_submitted_intent(
        authority, reference, scope, true, 1003.0,
      )
      is Ok(Submitted(original)) else {
      fail("original Submission disappeared at atomic Run acceptance")
    }
    let retained_deadline = database.read(
      deadline.target.namespace_name,
      deadline.target.key,
    )
    if reply_lost {
      let original_deadline = retained_deadline.unwrap()
      assert_eq(
        (original_deadline.revision, original_deadline.body),
        (0L, deadline.body),
      )
      assert_eq(original.run_state_observation, Some((0L, None)))
      assert_eq(original.run_state_original, None)
      guard original.run_admission is Some(admission) else {
        fail("committed Run admission missing after lost reply")
      }
      assert_eq(
        admission.run_definition_cid,
        @publication.publication_contract_identity(definition),
      )
      guard journal.lookup(admission.request, true) is Ok(Retained(run)) else {
        fail("committed Run missing")
      }
      assert_false(run.dispatch_reserved)
      assert_false(run.physical_start_claimed)
      assert_eq(run_journal_custody(database, 8).unwrap().0, 1)
    } else {
      assert_true(retained_deadline is Err(@sqlite.NotFound))
      assert_eq(original.run_state_observation, None)
      assert_true(original.run_admission is None)
      assert_true(journal.lookup(request, true) is Ok(UnresolvedHistory))
      assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
    }
    assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
    database.close_checked().unwrap()
  }
}

///|
test "Native original Run acceptance refuses absent intent and capacity without issuing a Run" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submitted-run-capacity",
    max_records=1,
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "original-run",
  )
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1001.0,
    )
    is Err(CustodyLost),
  )
  assert_eq(run_journal_custody(database, 1).unwrap().0, 0)
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1002.0)
  .unwrap()
  |> ignore
  let (other_request, other_prepared, other_compiled, other_definition) = journal_test_run(
    "unrelated-request", "unrelated-run",
  )
  journal
  .bind_run(
    other_request, other_prepared, other_compiled, other_definition, true,
  )
  .unwrap()
  |> ignore
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1003.0,
    )
    is Err(CapacityExceeded),
  )
  guard journal.lookup_submitted_intent(
      authority, reference, scope, true, 1004.0,
    )
    is Ok(Submitted(original)) else {
    fail("capacity refusal removed original intent")
  }
  assert_true(original.run_admission is None)
  assert_eq(run_journal_custody(database, 1).unwrap().0, 1)
  assert_true(journal.lookup(request, true) is Ok(UnresolvedHistory))
  database.close_checked().unwrap()
}

///|
test "Native original accepted Run rejects altered admission custody without repair" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submitted-run-custody",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "original-run",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  let original = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  let altered = @utf8.decode(original.body).replace(
    old=@publication.publication_contract_identity(definition),
    new="sha256:" + "f".repeat(64),
  )
  database
  .compare_exchange(
    "client_submitted_intents",
    reference.request_id,
    original.revision,
    @utf8.encode(altered),
  )
  .unwrap()
  |> ignore
  assert_true(
    journal.lookup_submitted_intent(authority, reference, scope, true, 1003.0)
    is Err(CustodyLost),
  )
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1004.0,
    )
    is Err(CustodyLost),
  )
  assert_eq(
    database.read("client_submitted_intents", reference.request_id).unwrap().body,
    @utf8.encode(altered),
  )
  assert_eq(run_journal_custody(database, 8).unwrap().0, 1)
  database.close_checked().unwrap()
}

///|
test "Native terminal Content retains the original serialized Plan across reopen" {
  let name = "native-terminal-content-accepted"
  let (database, journal, authority, reference) = submitted_test_setup(name)
  let scope = "sha256:" + "a".repeat(64)
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    "{\"version\":\"actql/0.1\",\"id\":\"mock-terminal-content\",\"stages\":[{\"id\":\"main\",\"inputs\":{},\"steps\":[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"id\":1},{\"id\":2}]},\"as\":\"seed\"},{\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"id\"],\"name\":\"two.jsonl\",\"preserve_order\":true,\"bounds\":{\"max_rows\":2,\"max_bytes\":64}},\"as\":\"file\"}],\"results\":{\"file\":{\"from\":\"file\",\"fields\":[\"name\",\"content\",\"media_type\",\"size_bytes\",\"row_count\"]}}}],\"results\":{\"file\":{\"from\":{\"stage\":\"main\",\"result\":\"file\"}}}}" +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let assets = @host.client_local_product_assets()
  guard @json.parse(assets.environment) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("packaged Environment evidence missing")
  }
  let environment = @host.admit_client_check_environment(
    assets.environment,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let preparation = prepare_native_client_submitted_program(
    intent,
    environment,
    None,
    [],
    @host.client_standard_effect_computation_limits(),
  ).unwrap()
  guard preparation.preparation is Computation(prepared) else {
    fail("terminal Content must retain the checked computation")
  }
  let policy_cid = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
  let policy_wire =
    #|{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}
  let policy = @host.admit_source_free_result_policy_body(
    policy_cid, policy_wire, 65536, 8192, 64,
  ).unwrap()
  guard @host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("terminal Content must have one checked serialization occurrence")
  }
  let component = @host.issue_prepared_client_serialization_plan_graph(
    prepared,
    task,
    step,
    policy,
    2,
    128,
    3,
    @host.prepared_client_values_sequence_limits(prepared),
    65536,
    8192,
    64,
  ).unwrap()
  let manifests = @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let construction = @host.measure_prepared_client_serialization_compilation_construction(
    prepared,
    component,
    manifests,
    {
      max_facts: 1000,
      max_witnesses: 1000,
      max_wire_bytes: 65536,
      max_executable_plan_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    },
  ).unwrap()
  let tasks = @host.issue_measured_client_serialization_compilation(
    prepared,
    component,
    manifests,
    construction,
    nodes_out=Ref(0L),
  ).unwrap()
  let compiled = @host.issue_client_task_compiled_run(
    prepared,
    tasks,
    scope,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let compiled = @host.with_client_source_free_result_policy(
    compiled, policy_cid, policy_wire, 65536, 8192, 64,
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    compiled,
    "local-test",
    reference.request_id,
    "2026-10-10T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @host.prepare_source_free_client_request_identity(
    prepared,
    scope,
    reference.request_id,
  ).unwrap()
  let captured = capture_native_run_plan_original(
    prepared,
    compiled,
    definition,
    before_construction=Some((_, _, _) => Ok(())),
  ).unwrap()
  let (_, other, _, _) = journal_test_run("other", "other")
  assert_true(
    capture_native_run_plan_original(other, compiled, definition)
    is Err(ForeignRun),
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, false,
      1002.0,
    )
    is Err(AuthorizationDenied),
  )
  assert_true(journal.retained(request).unwrap() is None)
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  database.close_checked().unwrap()

  let restored = epoch_test_database(name)
  let journal = open_native_client_run_journal(restored, 8).unwrap()
  guard journal.lookup(request, true) is Ok(Retained(run)) &&
    run.run_observation_originals is Some(wire) else {
    fail("missing original cold Run observation")
  }
  let original = read_native_stored_run_observation(
    wire,
    definition,
    Some(@host.client_request_program_cid(request)),
  ).unwrap()
  let saved = original.observation.plan().unwrap()
  assert_eq(saved.view, captured.original.view)
  assert_true(saved.view.contains("\"operator\":\"serialize\""))
  assert_eq(
    @publication.run_evidence_value_identity(original.observation.prepared()),
    @publication.run_evidence_value_identity(
      @host.client_compiled_run_prepared(compiled),
    ),
  )
  assert_eq(
    @publication.run_evidence_value_identity(
      original.observation.authorization(),
    ),
    @publication.run_evidence_value_identity(
      @host.client_compiled_run_authorization(compiled),
    ),
  )
  assert_false(run.dispatch_reserved)
  assert_false(run.physical_start_claimed)
  assert_eq(run_journal_custody(restored, 8).unwrap().0, 1)
  restored.close_checked().unwrap()
}
