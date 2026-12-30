///|
// Same exact finite permission set as policy_account_original, explicitly in
// the existing Account Owner's canonical selector order. Never normalize a
// caller's invalid Account or weaken that Owner to make this fixture succeed.
let checkpoint_lookup_account : Bytes = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[{\"entry_id\":\"explicit-policy-operations\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"result/answer\",\"run\"]},\"operation\":{\"any_of\":[\"read\",\"submit\"]},\"exclusions\":[]}]}"

///|
// Two simultaneously live original Hosts must not contend on the same
// local-adoption.lock. Only fixture state-parent placement changes; source
// Account, limits, original scope and the production lock remain unchanged.
#cfg(target="native")
fn checkpoint_lookup_host_fixture(
  name : String,
  existing~ : Bool = false,
) -> NativeLocalHostConnection raise {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = signing_grant_fixture_require(
    @filesystem.open_private_root(path),
    "checkpoint_fixture_source_root",
  )
  let parent = name + ".parent"
  let account = name + ".account.json"
  if !existing {
    signing_grant_fixture_require(
      root.create_directory(parent),
      "checkpoint_fixture_private_parent",
    )
    |> ignore
    let writer = signing_grant_fixture_require(
      root.create_writer(name + ".stage", 4096L),
      "checkpoint_fixture_account_writer",
    )
    signing_grant_fixture_require(
      writer.append(checkpoint_lookup_account),
      "checkpoint_fixture_account_append",
    )
    signing_grant_fixture_require(
      writer.seal(account),
      "checkpoint_fixture_account_seal",
    )
    |> ignore
  }
  signing_grant_fixture_require(root.close(), "checkpoint_fixture_source_close")
  let crypto = epoch_test_crypto()
  let adoption = signing_grant_fixture_require(
    begin_native_local_host_adoption(
      path + "/" + parent,
      name + ".host",
      path,
      account,
      "operator",
      crypto,
      existing_only=existing,
    ),
    "checkpoint_fixture_adoption",
  )
  signing_grant_fixture_require(
    adoption.open_journal(
      local_journal_test_library(),
      crypto,
      100.0,
      8,
      8388608L,
    ),
    "checkpoint_fixture_original_journal",
  )
}

///|
// Journal transaction fixture only: no Provider Preview, Effect execution or
// physical CLI acceptance is represented by this sealed protocol artifact.
#cfg(target="native")
fn local_checkpoint_lookup_fixture(
  name : String,
  waiting~ : Bool = true,
  admitted~ : Bool = true,
) -> (
  NativeLocalHostConnection,
  NativeClientSubmissionReference,
  @host.ClientRequestIdentity,
  @checkpoint.SealedCheckpoint,
) raise {
  let host = checkpoint_lookup_host_fixture(name)
  let crypto = epoch_test_crypto()
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (reference, request, artifact) = seed_checkpoint_lookup_original(
    host.journal,
    host.epoch,
    scope,
    waiting~,
    admitted~,
  )
  (host, reference, request, artifact)
}

///|
fn seed_checkpoint_lookup_original(
  journal : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  scope : String,
  waiting~ : Bool = true,
  admitted~ : Bool = true,
) -> (
  NativeClientSubmissionReference,
  @host.ClientRequestIdentity,
  @checkpoint.SealedCheckpoint,
) raise {
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "checkpoint-original-submit",
  ).unwrap()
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
    fail("missing checked original")
  }
  let (request, _, compiled, definition) = journal_test_prepared_run(
    prepared,
    reference.request_id,
    "checkpoint-run",
    scope~,
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  if admitted {
    journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1002.0,
    )
    .unwrap()
    |> ignore
  }
  let artifact = checkpoint_test_artifact(definition)
  if waiting {
    journal
    .reserve_dispatch_with_operations(
      request,
      true,
      operations=standalone_journal_access(journal.database),
    )
    .unwrap()
    |> ignore
    assert_true(journal.claim_physical_start(request, true).unwrap())
    let before = journal.retained(request).unwrap().unwrap()
    journal.database
    .insert(
      "test_checkpoint_artifacts",
      artifact.checkpoint_cid,
      @utf8.encode(artifact.wire),
    )
    .unwrap()
    |> ignore
    let retained = @utf8.decode(
      journal.database
      .read("test_checkpoint_artifacts", artifact.checkpoint_cid)
      .unwrap().body,
    )
    let persisted = @checkpoint.confirm_checkpoint_persisted(artifact, retained).unwrap()
    journal
    .wait_checkpoint(
      request,
      compiled,
      persisted,
      before.revision,
      {
        authorization_context_cid: scope,
        environment_binding_cid: "sha256:" + "b".repeat(64),
      },
      [],
      "2026-10-10T00:00:30.000Z",
      () => true,
    )
    .unwrap()
    |> ignore
  }
  (reference, request, artifact)
}

///|
// Shared SQLite fixture for tests that need the accepted Run without Host
// authorization. It seeds the same acceptance and optional waiting writes.
fn checkpoint_lookup_test_journal(
  name : String,
  waiting~ : Bool = true,
  scope~ : String = "sha256:" + "a".repeat(64),
  database? : @sqlite.Database,
) -> (
  NativeClientRunJournal,
  @host.ClientRequestIdentity,
  @checkpoint.SealedCheckpoint,
) raise {
  let database = database.unwrap_or_else(() => epoch_test_database(name))
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  initialize_native_client_run_journal(database).unwrap()
  seed_test_journal_counters(database, SubmittedIntent).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
  let (_, request, artifact) = seed_checkpoint_lookup_original(
    journal,
    authority,
    scope,
    waiting~,
  )
  crypto.close_checked().unwrap()
  (journal, request, artifact)
}

///|
#cfg(target="native")
fn local_checkpoint_lookup_call(
  host : NativeLocalHostConnection,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  principal~ : String = "operator",
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  host.lookup_submitted_checkpoint_metadata(
    epoch_test_crypto(),
    principal,
    "cli",
    reference,
    request,
    1003.0,
  )
}

///|
test "an expired original Model claim remains selectable for cancellation settlement" {
  let (database, journal, request, _, _, _, reference) = run_observation_reuse_fixture(
    "expired-cancelled-model-selection",
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  let operations = standalone_journal_access(database)
  journal
  .bind_publication(request, "model-selection-store", () => true, operations)
  .unwrap()
  claim_native_client_retained_work_first_start(journal, request, () => true).unwrap()
  |> ignore
  journal.accept_fixture_cancellation(
    journal.retained(request).unwrap().unwrap(),
  )
  let cancelled = journal.retained(request).unwrap().unwrap()
  let submitted = journal.retained_submission(reference).unwrap().unwrap()
  let waiting_revision = cancelled.revision - 1L
  let template = checkpoint_test_artifact(cancelled.definition).checkpoint
  let limits = native_checkpoint_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..template,
      kind: @checkpoint.ModelInvocation,
      phase: @checkpoint.Preflight,
      requirements: [@checkpoint.InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
    },
    limits,
  ).unwrap()
  let run_id = @publication.run_definition_run_id(cancelled.definition).unwrap()
  let at = template.created_at
  let claim : @checkpoint.ResumeIntentView = {
    state: @checkpoint.ResumeClaimed,
    generation: 1L,
    claimant: "original-owner",
    lease_expires_ms: 66000L,
  }
  let checkpoint : NativeClientCheckpointRecord = {
    artifact,
    declared_results: [],
    unknown_effects: [],
    updated_at: at,
    state: @checkpoint.issue_lifecycle_run_state(
      run_id,
      @publication.Resuming,
      at,
      [],
      limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    .unwrap(),
    resolution_cid: Some("sha256:" + "c".repeat(64)),
    verified_wire: None,
    resume_intent_id: Some("sha256:" + "e".repeat(64)),
    resume_intent: Some(claim),
    source_read_entered_generation: None,
    settlement_only: false,
    effect_ledger: [],
    binding: {
      authorization_context_cid: "sha256:" + "a".repeat(64),
      environment_binding_cid: "sha256:" + "b".repeat(64),
    },
    effect_authorization: None,
  }
  let body = @host.client_checkpoint_locator_body(
    request, artifact, waiting_revision,
  ).unwrap()
  let key = @host.client_checkpoint_locator_key(
    @host.client_request_authority_scope_cid(request),
    artifact.checkpoint.checkpoint_id,
  )
  let locator = @host.decode_client_checkpoint_locator({
    key,
    revision: 0L,
    body,
  }).unwrap()
  let running = @checkpoint.issue_lifecycle_run_state(
    run_id,
    @publication.Running,
    at,
    [],
    limits,
  ).unwrap()
  fn original(physical_close_confirmed) {
    let control : @publication.RunControlFacts = {
      revision: waiting_revision.to_int(),
      cancellation_requested: false,
      physically_unstarted: false,
      pre_dispatch_failure_confirmed: false,
      physical_close_confirmed,
    }
    let observation = @publication.prepare_run_state_observation(
      running,
      run_id,
      waiting_revision,
      65536,
      8192,
      64,
      control=Some(control),
    ).unwrap()
    let state = @host.prepare_client_unpublished_run_state_original(
      cancelled.definition,
      observation.wire(waiting_revision).unwrap(),
    ).unwrap()
    let retained = @host.admit_client_retained_run_state_original(
      cancelled.definition,
      state.wire(),
      waiting_revision,
      observation.key(),
    ).unwrap()
    { ..submitted, restored_state_original: Some(retained), }
  }
  let stopped = original(true)
  let run = { ..cancelled, checkpoint: Some(checkpoint), }
  let expires = claim.lease_expires_ms
  assert_false(
    ready_model_resume_after_producer_stop(
      stopped,
      run,
      checkpoint,
      locator,
      expires - 1L,
    ),
  )
  assert_false(
    ready_model_resume_after_producer_stop(
      original(false),
      run,
      checkpoint,
      locator,
      expires,
    ),
  )
  let pending = {
    ..checkpoint,
    resume_intent: Some({ ..claim, state: @checkpoint.ResumePending, }),
  }
  assert_false(
    ready_model_resume_after_producer_stop(
      stopped, run, pending, locator, expires,
    ),
  )
  assert_true(
    ready_model_resume_after_producer_stop(
      stopped,
      { ..run, cancellation_head: None, },
      pending,
      locator,
      expires,
    ),
  )
  assert_true(
    ready_model_resume_after_producer_stop(
      stopped, run, checkpoint, locator, expires,
    ),
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native original Checkpoint metadata is readonly and survives authenticated Host reopen" {
  let name = "local-checkpoint-metadata-reopen"
  let (host, reference, request, artifact) = local_checkpoint_lookup_fixture(
    name,
  )
  let before = host.journal.retained(request).unwrap().unwrap()
  let before_wire = run_record_body(before).unwrap()
  for _ in 0..<2 {
    let original = local_checkpoint_lookup_call(host, reference, request)
      .unwrap()
      .unwrap()
    assert_eq(
      native_client_original_checkpoint_cid(original),
      artifact.checkpoint_cid,
    )
    assert_eq(
      native_client_original_checkpoint_revision(original),
      before.revision,
    )
    assert_false(
      native_client_original_checkpoint_cancellation_requested(original),
    )
    assert_eq(
      native_client_original_checkpoint_state(original).status,
      @publication.WaitingCheckpoint,
    )
    assert_eq(
      native_client_original_checkpoint_state(original).run_id,
      "checkpoint-run",
    )
    assert_eq(
      native_client_original_checkpoint_run_cid(original),
      @publication.publication_contract_identity(before.definition),
    )
    assert_eq(
      run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
      before_wire,
    )
  }
  host.close().unwrap()
  let reopened = checkpoint_lookup_host_fixture(name, existing=true)
  let restored = local_checkpoint_lookup_call(reopened, reference, request)
    .unwrap()
    .unwrap()
  assert_eq(
    native_client_original_checkpoint_cid(restored),
    artifact.checkpoint_cid,
  )
  assert_eq(
    native_client_original_checkpoint_revision(restored),
    before.revision,
  )
  assert_eq(
    run_record_body(reopened.journal.retained(request).unwrap().unwrap()).unwrap(),
    before_wire,
  )
  reopened.close().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint lookup separates cancellation request from retained Checkpoint state" {
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(
    "local-checkpoint-cancel-request",
  )
  let before = host.journal.retained(request).unwrap().unwrap()
  host.journal
  .cancellation_test_operation(
    request,
    @publication.run_definition_namespace(before.definition).unwrap(),
    "checkpoint-cancel-original",
    before.revision.to_int(),
    () => true,
    () => false,
  )
  .unwrap()
  |> ignore
  let accepted = host.journal.retained(request).unwrap().unwrap()
  assert_true(accepted.cancellation_requested())
  let bytes = run_record_body(accepted).unwrap()
  let original = local_checkpoint_lookup_call(host, reference, request)
    .unwrap()
    .unwrap()
  assert_true(
    native_client_original_checkpoint_cancellation_requested(original),
  )
  assert_eq(
    native_client_original_checkpoint_revision(original),
    accepted.revision,
  )
  assert_eq(
    native_client_original_checkpoint_state(original).status,
    @publication.WaitingCheckpoint,
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    bytes,
  )
  let key = @host.client_request_scope_cid(request)
  let legacy = old_cancellation_run_row(host.database, key, true)
  let saved = local_checkpoint_lookup_call(host, reference, request)
    .unwrap()
    .unwrap()
  assert_true(native_client_original_checkpoint_cancellation_requested(saved))
  assert_eq(native_client_original_checkpoint_revision(saved), legacy.revision)
  assert_eq(
    native_client_original_checkpoint_state(saved).wire,
    native_client_original_checkpoint_state(original).wire,
  )
  let unchanged = host.database.read("client_runs", key).unwrap()
  assert_eq(
    (unchanged.revision, unchanged.body),
    (legacy.revision, legacy.body),
  )
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint metadata never borrows authority from accepted references" {
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(
    "local-checkpoint-denied",
  )
  let before = run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap()
  assert_true(
    local_checkpoint_lookup_call(host, reference, request, principal="other")
    is Err(Journal(AuthorizationDenied)),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    before,
  )
  host.close().unwrap()
  assert_true(
    local_checkpoint_lookup_call(host, reference, request)
    is Err(Journal(AuthorizationDenied)),
  )
}

///|
#cfg(target="native")
test "Native Checkpoint metadata distinguishes an authenticated empty original from unresolved history" {
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(
    "local-checkpoint-empty",
    waiting=false,
  )
  assert_true(
    local_checkpoint_lookup_call(host, reference, request) is Ok(None),
  )
  let other = prepare_native_client_submission_reference(
    reference.epoch,
    "other-submit",
  ).unwrap()
  assert_true(
    local_checkpoint_lookup_call(host, other, request) is Err(UnresolvedHistory),
  )
  let record = host.journal.retained(request).unwrap().unwrap()
  assert_false(record.physical_start_claimed)
  assert_false(record.dispatch_reserved)
  assert_false(record.cancellation_requested())
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native preparing Submission is not an empty original Checkpoint observation" {
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(
    "local-checkpoint-preparing",
    waiting=false,
    admitted=false,
  )
  assert_true(
    local_checkpoint_lookup_call(host, reference, request)
    is Err(MissingRunAdmission),
  )
  assert_true(host.journal.retained(request).unwrap() is None)
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint metadata refuses another original request and missing Run custody" {
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(
    "local-checkpoint-foreign",
  )
  let scope = @host.client_request_authority_scope_cid(request)
  let (foreign, _, _, _) = journal_test_run(
    "foreign-request",
    "foreign-run",
    scope~,
  )
  assert_true(
    local_checkpoint_lookup_call(host, reference, foreign)
    is Err(Journal(ChangedIntent)),
  )
  let before = host.journal.retained(request).unwrap().unwrap()
  let accepted_submission = host.journal
    .retained_submission(reference)
    .unwrap()
    .unwrap()
  let saved_submission = host.database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(saved_submission.revision, accepted_submission.revision)
  let table = @utf8.encode("client_runs")
  let key = @utf8.encode(@host.client_request_scope_cid(request))
  assert_true(
    submitted_test_remove_record(
      host.journal.database,
      table,
      table.length(),
      key,
      key.length(),
    ),
  )
  assert_true(
    local_checkpoint_lookup_call(host, reference, request)
    is Err(Journal(CustodyLost)),
  )
  // The accepted Submission is never converted into a replacement Run.
  assert_true(host.journal.retained(request).unwrap() is None)
  // Current admission refuses the missing Run; the independently observed
  // physical Submission must retain its exact accepted bytes and revision.
  assert_true(host.journal.retained_submission(reference) is Err(CustodyLost))
  let after_submission = host.database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(after_submission.body, saved_submission.body)
  assert_eq(after_submission.revision, saved_submission.revision)
  assert_eq(accepted_submission.run_admission.unwrap().revision, 0L)
  assert_true(before.physical_start_claimed)
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native saved State reads original Checkpoint lifecycle without a completed Manifest or invented counter" {
  let name = "local-checkpoint-saved-state"
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(name)
  let original = local_checkpoint_lookup_call(host, reference, request)
    .unwrap()
    .unwrap()
  let before = run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap()
  let state = host
    .lookup_submitted_run_state_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      reference,
      request,
      1003.0,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  assert_true(state.original is None)
  let submitted = host.journal.retained_submission(reference).unwrap().unwrap()
  let run = host.journal.retained(request).unwrap().unwrap()
  assert_true(
    test_restore_native_saved_run_state(
      { ..submitted, run_state_observation: Some((1L, None)), },
      run,
      standalone_journal_access(host.database).reads,
    ).unwrap()
    is None,
  )
  assert_true(
    test_restore_native_saved_run_state(
      { ..submitted, run_state_original: Some("missing original metadata"), },
      run,
      standalone_journal_access(host.database).reads,
    ).unwrap()
    is None,
  )
  let original_state = native_client_original_checkpoint_state(original)
  let original_revision = native_client_original_checkpoint_revision(original)
  assert_eq(
    state.wire(),
    @publication.prepare_run_state_observation(
      original_state.wire,
      original_state.run_id,
      original_revision,
      65536,
      8192,
      64,
      control=Some({
        revision: original_revision.to_int(),
        cancellation_requested: false,
        physically_unstarted: false,
        pre_dispatch_failure_confirmed: false,
        physical_close_confirmed: false,
      }),
    )
    .unwrap()
    .wire(original_revision)
    .unwrap(),
  )
  assert_eq(
    state.control_revision(),
    native_client_original_checkpoint_revision(original),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    before,
  )
  host.close().unwrap()
  let cold = checkpoint_lookup_host_fixture(name, existing=true)
  let saved = cold
    .lookup_submitted_run_state_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      reference,
      request,
      1004.0,
      operations=standalone_journal_access(cold.database),
    )
    .unwrap()
  assert_eq(saved.wire(), state.wire())
  assert_eq(saved.control_revision(), state.control_revision())
  cold.close().unwrap()
}

///|
// Actual original rows and SQLite calls with explicit fixture authorization.
// This is not a normal installed Host/Read or a resource-funding qualification.
#cfg(target="native")
test "closed Checkpoint metadata reuses the first admitted snapshot without another metadata transaction" {
  let (database, close) = open_test_pinned_journal("checkpoint-metadata-pinned")
  defer close()
  let crypto = epoch_test_crypto()
  defer crypto.close_checked().unwrap()
  let (authority, journal) = checkpoint_lookup_pinned_journal(database, crypto)
  let scope = "sha256:" + "a".repeat(64)
  let (reference, request, artifact) = seed_checkpoint_lookup_original(
    journal, authority, scope,
  )
  let original = journal
    .transaction(() => journal.retained(request))
    .unwrap()
    .unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  authority.begin_operation(false)
  journal.operation_active = true
  journal.operation_record = Some(original)
  for index in 0..<3 {
    if index == 1 {
      // Keep the already admitted Submission/Run relationship on this Read.
      journal.operation_record = None
    }
    let value = journal
      .lookup_checkpoint_metadata(
        authority,
        reference,
        scope,
        request,
        1003.0,
        () => true,
        operations,
      )
      .unwrap()
      .unwrap()
    assert_eq(value.checkpoint_cid, artifact.checkpoint_cid)
    assert_eq(value.revision, original.revision)
    assert_eq(value.cancellation_requested, original.cancellation_requested())
    assert_eq(value.state, original.checkpoint.unwrap().state)
  }
  // The first epoch ACK and the first metadata snapshot each own a COMMIT.
  let stamp = journal.operation_checkpoint_version.unwrap()
  assert_eq(operations.reads.effect_version().unwrap(), Some(stamp))
  assert_eq(calls.filter(value => value == "begin").length(), 2)
  assert_eq(calls.filter(value => value == "commit").length(), 2)
  authority.end_operation()
  journal.operation_active = false
  journal.invalidate_operation_record()
}

///|
#cfg(target="native")
test "closed Checkpoint metadata rereads the original when the legacy SQLite version is unavailable outside the transaction" {
  let (host, reference, request, artifact) = local_checkpoint_lookup_fixture(
    "checkpoint-metadata-closed-original",
  )
  let original = host.journal
    .transaction(() => host.journal.retained(request))
    .unwrap()
    .unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(host.database, calls)
  assert_true(operations.reads.effect_version() is Err(_))
  host.epoch.begin_operation(false)
  host.journal.operation_active = true
  host.journal.operation_record = Some(original)
  for index in 0..<3 {
    if index == 1 {
      // Keep the already admitted Submission/Run relationship on this Read.
      host.journal.operation_record = None
    }
    let value = host
      .lookup_submitted_checkpoint_metadata_with_operations(
        epoch_test_crypto(),
        "operator",
        "cli",
        reference,
        request,
        1003.0,
        operations~,
      )
      .unwrap()
      .unwrap()
    assert_eq(value.checkpoint_cid, artifact.checkpoint_cid)
    assert_eq(value.revision, original.revision)
    assert_eq(value.cancellation_requested, original.cancellation_requested())
    assert_eq(value.state, original.checkpoint.unwrap().state)
  }
  // Legacy SQLite needs a transaction for every version and metadata read.
  // The first lookup also has the original epoch ACK transaction.
  assert_eq(calls.filter(value => value == "begin").length(), 4)
  assert_eq(calls.filter(value => value == "commit").length(), 4)
  assert_true(
    host.lookup_submitted_checkpoint_metadata_with_operations(
      epoch_test_crypto(),
      "other-operator",
      "cli",
      reference,
      request,
      1003.0,
      operations~,
    )
    is Err(Journal(AuthorizationDenied)),
  )
  assert_eq(calls.filter(value => value == "begin").length(), 4)
  host.epoch.end_operation()
  host.journal.operation_active = false
  host.journal.invalidate_operation_record()
  host.close().unwrap()
}

///|
fn checkpoint_lookup_pinned_journal(
  database : @sqlite.Database,
  crypto : @crypto.Library,
) -> (NativeClientEpochAuthority, NativeClientRunJournal) {
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  initialize_native_client_run_journal(database).unwrap()
  seed_test_journal_counters(database, SubmittedIntent).unwrap()
  (
    open_native_client_epoch_authority(database, crypto, 100.0).unwrap(),
    open_native_client_run_journal(database, 8).unwrap(),
  )
}

///|
test "Checkpoint cache refreshes both Run slots after a sibling SQLite cancellation" {
  for submission_only in [false, true] {
    let (path, remove) = prepare_test_pinned_journal_path(
      "checkpoint-cancel-fence-" + submission_only.to_string(),
    )
    defer remove()
    let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
    defer database.close_checked().unwrap()
    initialize_test_pinned_journal_catalog(database)
    let crypto = epoch_test_crypto()
    defer crypto.close_checked().unwrap()
    let (authority, journal) = checkpoint_lookup_pinned_journal(
      database, crypto,
    )
    let scope = "sha256:" + "a".repeat(64)
    let (reference, request, artifact) = seed_checkpoint_lookup_original(
      journal, authority, scope,
    )
    let sibling_db = @local_journal.open_host_journal(path, false, 65536L).unwrap()
    defer sibling_db.close_checked().unwrap()
    let sibling = open_native_client_run_journal(sibling_db, 8).unwrap()
    let calls : Array[String] = []
    let operations = journal_test_operation_access(database, calls)
    authority.begin_operation(false)
    journal.operation_active = true
    let look = access => {
      journal
      .lookup_checkpoint_metadata(
        authority,
        reference,
        scope,
        request,
        1003.0,
        () => true,
        access,
      )
      .unwrap()
      .unwrap()
    }
    fn run_reads() -> Int32 {
      calls
      .iter()
      .filter(value => {
        value.has_prefix("read:client_runs:") ||
        value.has_prefix("read-bounded:client_runs:")
      })
      .count()
    }
    let before = look(operations)
    let admitted_reads = run_reads()
    assert_true(admitted_reads > 0)
    assert_eq(before.checkpoint_cid, artifact.checkpoint_cid)
    assert_false(before.cancellation_requested)
    guard journal.operation_submission is Some((_, Some(admitted))) else {
      fail("the original Submission/Run snapshot is missing")
    }
    if !submission_only {
      // Exercise the independent Run slot with the same admitted snapshot.
      journal.operation_record = Some(admitted)
    }
    let version = journal.operation_checkpoint_version.unwrap()
    for _ in 1..<9 {
      if submission_only {
        journal.operation_record = None
      }
      let unchanged = look(operations)
      assert_eq(unchanged.revision, before.revision)
      assert_false(unchanged.cancellation_requested)
    }
    assert_eq(run_reads(), admitted_reads)
    assert_eq(calls.filter(value => value == "begin").length(), 2)
    assert_eq(calls.filter(value => value == "commit").length(), 2)
    println(
      "Checkpoint Run reads after 1 and 9 lookups: \{admitted_reads}/\{run_reads()}, submission only: \{submission_only}",
    )

    let saved = sibling.retained(request).unwrap().unwrap()
    let cancellation = sibling
      .cancellation_test_operation(
        request,
        @publication.run_definition_namespace(saved.definition).unwrap(),
        "sibling-checkpoint-cancel",
        before.revision.to_int(),
        () => true,
        () => false,
      )
      .unwrap()
    assert_eq(cancellation.action, @host.AcceptCancellation)
    assert_true(operations.reads.effect_version().unwrap() != Some(version))
    let after = look(operations)
    assert_eq(after.revision, native_client_cancellation_revision(cancellation))
    assert_eq(after.checkpoint_cid, before.checkpoint_cid)
    assert_eq(after.state.wire, before.state.wire)
    assert_true(after.cancellation_requested)
    assert_true(run_reads() > admitted_reads)

    // An unavailable version requires a new original snapshot and does not
    // stamp that observation for reuse, even when the Run has not changed.
    let refreshed_reads = run_reads()
    let no_version = {
      ..operations,
      reads: {
        ..operations.reads,
        read_effect_data_version: () => Err(@sqlite.Busy),
      },
    }
    let unknown = look(no_version)
    assert_eq(unknown.revision, after.revision)
    assert_true(unknown.cancellation_requested)
    assert_true(run_reads() > refreshed_reads)
    assert_true(journal.operation_checkpoint_version is None)
    authority.end_operation()
    journal.operation_active = false
    journal.invalidate_operation_record()
  }
}

///|
#cfg(target="native")
test "invalidated Checkpoint metadata retains actual COMMIT failure and original transaction fence" {
  let (host, reference, request, _) = local_checkpoint_lookup_fixture(
    "checkpoint-metadata-closed-invalidated",
  )
  let original = host.journal
    .transaction(() => host.journal.retained(request))
    .unwrap()
    .unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(host.database, calls)
  host.epoch.begin_operation(false)
  host.journal.operation_active = true
  host.journal.operation_record = Some(original)
  host
  .lookup_submitted_checkpoint_metadata_with_operations(
    epoch_test_crypto(),
    "operator",
    "cli",
    reference,
    request,
    1003.0,
    operations~,
  )
  .unwrap()
  |> ignore
  host.journal.invalidate_operation_record()
  calls.clear()
  let failed = {
    ..operations,
    reads: {
      ..operations.reads,
      transaction: operation => {
        if operation is JournalCommit {
          // Fail this exact metadata COMMIT, after the epoch clock ACK.
          client_test_fail_commit(host.database, 1)
        }
        (operations.reads.transaction)(operation)
      },
    },
  }
  assert_true(
    host.lookup_submitted_checkpoint_metadata_with_operations(
      epoch_test_crypto(),
      "operator",
      "cli",
      reference,
      request,
      1003.0,
      operations=failed,
    )
    is Err(Journal(JournalStepFailed(step, None))) &&
    journal_test_original_commit_failure(step, false),
  )
  assert_eq(calls.filter(value => value == "begin").length(), 1)
  assert_true(host.journal.fenced)
  host.database.rollback().unwrap()
  host.epoch.end_operation()
  host.journal.operation_active = false
  host.journal.invalidate_operation_record()
  host.close().unwrap()
}
