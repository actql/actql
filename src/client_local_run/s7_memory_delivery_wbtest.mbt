///|
fn s7_memory_open_delivery_view(
  run : @publication.PublicIndexRead,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String],
) -> (
  @publication.PublicationCommitPreparation,
  @publication.PublicationCommitReadView,
) raise {
  let owner = @publication.read_stored_effect_free_publication(
      run.namespace_id,
      run.authority_scope_cid,
      run.run_definition_cid,
      (table, key) => read(table, key).map(row => row.map(value => value.body)),
      () => Ok(()),
      32,
      1048576,
      65536,
      8192,
      64,
      32768,
    )
    .unwrap()
    .unwrap()
  let mut ready = false
  for _ in 0..<10000 {
    if owner.advance(16).unwrap().0 {
      ready = true
      break
    }
  }
  assert_true(ready)
  let view = owner.finish_view().unwrap()
  let request = owner.view_contract(view, 5).unwrap()
  let attempt = owner.view_contract(view, 6).unwrap()
  let index = owner.view_contract(view, 7).unwrap()
  owner.begin_observed_commit(view, request, attempt, index).unwrap()
  ready = false
  for _ in 0..<10000 {
    if owner.advance_observed_commit(view, 16).unwrap().0 {
      ready = true
      break
    }
  }
  assert_true(ready)
  owner.finish_observed_commit(view).unwrap() |> ignore
  (owner, view)
}

///|
priv struct S7MemorySDKSavedScope {
  account_wire : Bytes
  profile : @host.ClientLocalRunPolicyProfile
  selection : @publication.LocalSDKResultReadSelection
  adoption : String
  reference : @host.ClientSubmissionReferenceRecord
  policy : (String, String)
}

///|
priv struct S7MemorySDKLookupScope {
  preflight : LocalPublicationPreflight
  finite : @host.ClientLocalRunPolicyOriginal
  saved : S7MemorySDKSavedScope
}

///|
priv enum S7MemorySDKDeliverySource {
  First(S7MemorySDKLookupScope)
  Reopened(S7MemorySDKSavedScope)
}

///|
fn s7_memory_verify_delivery(
  memory : @memory_test.MemoryJournal,
  keys : S7MemoryPublicationKeys,
  attempt_id : String,
  expected_rows : Array[String],
  expected_fields : Array[String],
  unordered : Bool,
  lose_terminal_ack? : Bool = false,
  sdk_scope? : S7MemorySDKDeliverySource? = None,
) -> (@memory_test.MemoryJournal, String, Bytes) raise {
  let port = @memory_test.funded_memory_port()
  let before = @memory_test.memory_write_counts(memory)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let index = s7_memory_contract(memory, "public_index_entry", keys.index)
  let run = @publication.project_public_index_read(index).unwrap()
  let read = (table, key) => s7_memory_point(memory, table, key)
  let (owner, view) = s7_memory_open_delivery_view(run, read)
  let materials = owner
    .observed_result_read_materials(view, "answer", 16)
    .unwrap()
  assert_eq(
    @publication.publication_contract_identity(materials.index),
    keys.index,
  )
  assert_eq(
    @publication.publication_contract_identity(materials.manifest),
    keys.manifest,
  )
  let at = "2026-10-13T00:00:04.000Z"
  let (prepared, grant, attempt, streaming, usage, attempt_key) = match
    sdk_scope {
    Some(scope) => {
      let (source, account, finite, saved) = match scope {
        First(first) =>
          (
            local_sdk_read_source(
              first.preflight,
              selection=first.saved.selection,
            ),
            @authorization.admit_account_configuration_json(
              @utf8.decode(first.saved.account_wire),
            ).unwrap(),
            first.finite,
            first.saved,
          )
        Reopened(saved) => {
          let (source, account, finite) = s7_memory_sdk_saved_source(
            run, saved, owner, view, read,
          )
          (source, account, finite, saved)
        }
      }
      let prepared = prepare_local_sdk_read_delivery_group_for_source(
        source,
        account,
        finite,
        saved.selection,
        saved.adoption,
        owner,
        view,
        "answer",
        "jsonl",
        attempt_id,
        at,
        16,
        read,
        () => Ok(()),
      ).unwrap()
      if prepared.install_evidence {
        let evidence = prepared.evidence
        s7_memory_insert(
          memory,
          "client_local_read_evidence",
          evidence.key,
          evidence.body,
        )
      }
      assert_eq(prepared.usage_revision, None)
      (
        Some(prepared),
        prepared.grant,
        prepared.attempt,
        prepared.streaming,
        prepared.usage,
        prepared.attempt_key,
      )
    }
    None => {
      let grant = @publication.issue_result_read_grant(
        materials.index,
        materials.manifest,
        ["answer"],
        ["jsonl"],
        "local-user",
        "download",
        "sha256:" + "a".repeat(64),
        65536,
        1,
        "2026-10-13T00:00:10.000Z",
        "sha256:" + "b".repeat(64),
        "sha256:" + @sha.hex(@utf8.encode(attempt_id)),
        65536,
        8192,
        64,
      ).unwrap()
      let attempt_key = @sha.hex(@utf8.encode(attempt_id))
      assert_true(read("delivery_attempt", attempt_key).unwrap() is None)
      let attempt = @publication.issue_delivery_attempt(
        materials.index,
        materials.manifest,
        grant,
        "answer",
        "jsonl",
        attempt_id,
        at,
        65536,
        8192,
        64,
      ).unwrap()
      let grant_cid = @publication.publication_contract_identity(grant)
      assert_true(read("result_read_grant_usage", grant_cid).unwrap() is None)
      let usage = @publication.prepare_delivery_grant_usage_claim(
        grant,
        None,
        attempt,
        65536,
        8192,
        64,
      ).unwrap()
      assert_true(@publication.delivery_grant_usage_claim_is_new(usage))
      let streaming = @publication.issue_delivery_record(
        attempt,
        None,
        "streaming",
        0,
        "exact",
        None,
        None,
        None,
        None,
        at,
        [],
        65536,
        8192,
        64,
      ).unwrap()
      (None, grant, attempt, streaming, usage, attempt_key)
    }
  }
  for contract in [grant, attempt, streaming] {
    s7_memory_insert(
      memory,
      "publication_contract",
      @publication.publication_contract_identity(contract),
      @utf8.encode(@publication.publication_contract_json(contract)),
    )
  }
  let grant_cid = @publication.publication_contract_identity(grant)
  let attempt_cid = @publication.publication_contract_identity(attempt)
  if prepared is Some(sdk) {
    let (usage_key, _, _) = local_sdk_read_delivery_usage_row(sdk)
    assert_eq(usage_key, grant_cid)
  }
  s7_memory_insert(
    memory,
    "delivery_attempt",
    attempt_key,
    @utf8.encode(attempt_cid),
  )
  s7_memory_insert(
    memory,
    "result_read_grant_usage",
    grant_cid,
    @utf8.encode(@publication.delivery_grant_usage_claim_wire(usage)),
  )
  s7_memory_insert(
    memory,
    "delivery_record_head",
    attempt_cid,
    @utf8.encode(@publication.publication_contract_json(streaming)),
  )
  if prepared is Some(sdk) {
    sdk.validate_first_commit(read, () => Ok(())).unwrap()
  }
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  if prepared is Some(sdk) {
    assert_true(sdk.observe_first_commit(FirstCommitConfirmed))
  }
  owner.release_observed_commit(view).unwrap()
  owner.release_view(view).unwrap()

  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let grant = s7_memory_contract(memory, "result_read_grant", grant_cid)
  let attempt = s7_memory_contract(memory, "delivery_attempt", attempt_cid)
  let head = read("delivery_record_head", attempt_cid).unwrap().unwrap()
  assert_eq(head.revision, 0L)
  if prepared is Some(sdk) {
    observe_sdk_read_delivery_group(sdk, read).unwrap()
  }
  let streaming = @publication.admit_publication_contract(
    "delivery_record",
    @utf8.decode(head.body),
    65536,
    8192,
    64,
  ).unwrap()
  assert_eq(
    @publication.prepare_existing_delivery_attempt(Some(streaming)),
    @publication.DeliveryRejectUnresolvedAttempt,
  )
  let selected = materials.read
  let payload = read("result_payload", selected.material_generation_cid)
    .unwrap()
    .unwrap().body
  let schema = @utf8.decode(
    read("result_schema", selected.result_schema_cid).unwrap().unwrap().body,
  )
  assert_eq(@sha.hex(payload), selected.physical_sha256)
  let (output, rows) = s7_memory_serialize_payload(schema, selected, payload)
  assert_eq(selected.result_fields, expected_fields)
  assert_eq(selected.row_count, expected_rows.length().to_int64())
  assert_packaged_memory_rows(
    rows,
    expected_rows.map(row => @json.parse(row)),
    unordered,
  )
  let output_bytes = @utf8.encode(output)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )

  let length = output_bytes.length()
  let sink = @publication.prepare_delivery_sink_progress(length.to_int64()).unwrap()
  if length == 0 {
    sink.offer(b"", true).unwrap()
    assert_eq(sink.observe_empty_output(), Ok(0L))
  } else {
    let split = length / 2
    assert_true(split > 0)
    sink.offer(output_bytes[:split].to_owned(), false).unwrap()
    assert_eq(sink.confirmed_bytes(), 0L)
    assert_eq(sink.confirm_chunk(), Ok(split.to_int64()))
    sink.offer(output_bytes[split:].to_owned(), true).unwrap()
    assert_true(sink.confirm_finished() is Err(DeliverySinkSourceIncomplete))
    assert_eq(sink.confirm_chunk(), Ok(length.to_int64()))
  }
  let acknowledged = sink.confirm_finished().unwrap()
  assert_eq(acknowledged.confirmed_bytes, length.to_int64())
  let output_digest = @sha.hex(output_bytes)
  assert_eq(acknowledged.delivered_sha256, "sha256:" + output_digest)
  let receipt = @publication.issue_result_delivery_receipt(
    materials.index,
    materials.manifest,
    grant,
    attempt,
    acknowledged.confirmed_bytes.to_int(),
    output_digest,
    65536,
    8192,
    64,
  ).unwrap()
  let terminal = @publication.issue_delivery_record(
    attempt,
    Some(streaming),
    "succeeded",
    acknowledged.confirmed_bytes.to_int(),
    "exact",
    None,
    Some(output_digest),
    Some(receipt),
    None,
    "2026-10-13T00:00:05.000Z",
    [],
    65536,
    8192,
    64,
  ).unwrap()
  @publication.validate_delivery_record_transition(Some(streaming), terminal).unwrap()
  let receipt_cid = @publication.publication_contract_identity(receipt)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  s7_memory_insert(
    memory,
    "publication_contract",
    receipt_cid,
    @utf8.encode(@publication.publication_contract_json(receipt)),
  )
  assert_eq(
    (port.compare_exchange)(
      memory,
      { namespace_name: "delivery_record_head", key: attempt_cid, },
      head.revision,
      @utf8.encode(@publication.publication_contract_json(terminal)),
    ).unwrap(),
    1L,
  )
  if lose_terminal_ack {
    @memory_test.lose_memory_commit_ack(memory).unwrap()
  }
  let disposition = @memory_test.memory_step_disposition(memory, port, Commit)
  let memory = if lose_terminal_ack {
    assert_true(disposition is TransactionRequiresReconciliation)
    s7_memory_cold_reopen(memory)
  } else {
    assert_true(disposition is TransactionAcknowledged)
    memory
  }
  let after = @memory_test.memory_write_counts(memory)
  assert_eq(after.0, before.0 + 2)
  let retained = match sdk_scope {
    Some(scope) => {
      let saved = match scope {
        First(first) => first.saved
        Reopened(saved) => saved
      }
      s7_memory_sdk_lookup_reply(
        memory,
        run,
        saved,
        attempt_id,
        receipt_cid,
        reject_replay=lose_terminal_ack,
      )
    }
    None => s7_memory_lookup_delivery_receipt(memory, keys, attempt_id)
  }
  assert_eq(retained, receipt_cid)
  assert_eq(@memory_test.memory_write_counts(memory), after)
  (memory, retained, output_bytes)
}

///|
fn s7_memory_lookup_delivery_receipt(
  memory : @memory_test.MemoryJournal,
  keys : S7MemoryPublicationKeys,
  attempt_id : String,
) -> String raise {
  let port = @memory_test.funded_memory_port()
  let before = @memory_test.memory_write_counts(memory)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let read = (table, key) => {
    if table == "result_payload" || table == "result_schema" {
      return Err("receipt lookup must not open Result bytes")
    }
    s7_memory_point(memory, table, key)
  }
  let attempt_key = @sha.hex(@utf8.encode(attempt_id))
  let original = read("delivery_attempt", attempt_key).unwrap().unwrap()
  let attempt_cid = @utf8.decode(original.body)
  let attempt = sdk_delivery_stored_contract(
    "delivery_attempt", attempt_cid, read,
  ).unwrap()
  let grant_cid = @publication.delivery_attempt_read_grant_cid(attempt).unwrap()
  let grant = sdk_delivery_stored_contract("result_read_grant", grant_cid, read).unwrap()
  let index = sdk_delivery_stored_contract(
    "public_index_entry",
    keys.index,
    read,
  ).unwrap()
  let run = @publication.project_public_index_read(index).unwrap()
  let scope : @publication.DeliveryAttemptLookupScope = {
    namespace_id: run.namespace_id,
    authority_scope_cid: run.authority_scope_cid,
    run_definition_cid: run.run_definition_cid,
    principal_id: "local-user",
    purpose: "download",
    result_name: "answer",
    attempt_id,
  }
  assert_eq(
    @publication.delivery_attempt_lookup_matches_scope(attempt, grant, scope),
    Ok(true),
  )
  assert_eq(
    @publication.delivery_attempt_lookup_matches_scope(attempt, grant, {
      ..scope,
      result_name: "other",
    }),
    Ok(false),
  )
  let usage = read("result_read_grant_usage", grant_cid).unwrap().unwrap()
  let retained_use = @publication.prepare_delivery_grant_usage_claim(
    grant,
    Some(@utf8.decode(usage.body)),
    attempt,
    65536,
    8192,
    64,
  ).unwrap()
  assert_false(@publication.delivery_grant_usage_claim_is_new(retained_use))
  let row = read("delivery_record_head", attempt_cid).unwrap().unwrap()
  assert_eq(row.revision, 1L)
  let terminal = @publication.admit_publication_contract(
    "delivery_record",
    @utf8.decode(row.body),
    65536,
    8192,
    64,
  ).unwrap()
  assert_eq(
    @publication.prepare_existing_delivery_attempt(Some(terminal)),
    @publication.DeliveryConfirmSucceededRecord,
  )
  let receipt_cid = @publication.project_delivery_record(terminal).unwrap().result_delivery_receipt_cid.unwrap()
  let receipt = sdk_delivery_stored_contract(
    "result_delivery_receipt", receipt_cid, read,
  ).unwrap()
  @publication.validate_delivery_success_evidence(attempt, receipt, terminal).unwrap()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), before)
  receipt_cid
}

///|
fn s7_memory_sdk_saved_source(
  run : @publication.PublicIndexRead,
  scope : S7MemorySDKSavedScope,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String],
) -> (
  LocalSDKReadSource,
  @authorization.AdmittedAccountConfiguration,
  @host.ClientLocalRunPolicyOriginal,
) raise {
  let snapshot = match
    @host.read_client_saved_submission(
      scope.reference,
      read,
      s7_memory_inspect_run,
      "Saved policy original is unavailable",
    ) {
    Ok(Some(snapshot)) => snapshot
    Ok(None) => fail("the original Saved submission is missing after reopen")
    Err(issue) => fail("original Saved submission refusal: " + issue)
  }
  @host.confirm_client_saved_submission_locator(
    snapshot, read, "Saved locator is unavailable",
  ).unwrap()
  |> ignore
  let row = @host.client_saved_submission_run_row(snapshot).unwrap()
  let (original, policy_wire, observations) = @host.decode_client_run_journal_row_with_observation_originals(
    row.body,
  ).unwrap()
  assert_true(observations is Some(_))
  assert_eq(
    @publication.publication_contract_identity(original.definition),
    run.run_definition_cid,
  )
  let finite = @host.admit_client_local_run_policy_original(
    @utf8.encode(policy_wire.unwrap()),
    scope.profile,
    scope.reference,
    original.request,
    original.definition,
    scope.adoption,
    @publication.local_sdk_result_read_selection_cid(scope.selection),
  ).unwrap()
  let account = @authorization.admit_account_configuration_json(
    @utf8.decode(scope.account_wire),
  ).unwrap()
  let (principal, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    scope.selection,
  )
  let source = prepare_local_saved_sdk_read_source(
    snapshot,
    finite,
    scope.policy,
    account,
    principal,
    connection,
    scope.adoption,
    owner,
    view,
    selection=scope.selection,
  ).unwrap()
  (source, account, finite)
}

///|
fn s7_memory_sdk_lookup_reply(
  memory : @memory_test.MemoryJournal,
  run : @publication.PublicIndexRead,
  scope : S7MemorySDKSavedScope,
  attempt_id : String,
  receipt_cid : String,
  reject_replay? : Bool = false,
) -> String raise {
  let port = @memory_test.funded_memory_port()
  let before = @memory_test.memory_write_counts(memory)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let read = (table, key) => {
    if table == "result_payload" || table == "result_schema" {
      return Err("SDK receipt recovery must not open Result bytes")
    }
    s7_memory_point(memory, table, key)
  }
  let (owner, view) = s7_memory_open_delivery_view(run, read)
  let (source, account, finite) = s7_memory_sdk_saved_source(
    run, scope, owner, view, read,
  )
  let lookup = revoke => {
    let current = Ref(true)
    let receipt_read = Ref(false)
    let reply = local_sdk_read_delivery_lookup_wire_for_source(
      source,
      account,
      finite,
      scope.selection,
      scope.adoption,
      owner,
      view,
      "answer",
      "jsonl",
      attempt_id,
      16,
      (table, key) => {
        let row = read(table, key)
        if table == "publication_contract" &&
          key == receipt_cid &&
          row is Ok(Some(_)) {
          receipt_read.val = true
          if revoke {
            current.val = false
          }
        }
        row
      },
      () => if current.val { Ok(()) } else { Err("retained SDK scope revoked") },
    )
    assert_true(receipt_read.val)
    reply
  }
  let wire = lookup(false).unwrap()
  guard @json.parse(wire) is Object(reply) &&
    reply.get("kind") is Some(String("found")) &&
    reply.get("attempt") is Some(Object(attempt)) &&
    reply.get("record") is Some(Object(record)) &&
    reply.get("hostReleaseReceipt") is Some(Object(receipt)) else {
    fail(
      "original SDK delivery lookup must return the canonical found response",
    )
  }
  assert_eq(reply.length(), 4)
  assert_eq(attempt.get("attempt_id"), Some(Json::string(attempt_id)))
  assert_eq(record.get("state"), Some(Json::string("succeeded")))
  assert_eq(
    receipt.get("run_definition_cid"),
    Some(Json::string(run.run_definition_cid)),
  )
  assert_eq(
    receipt.get("result_delivery_receipt_cid"),
    Some(Json::string(receipt_cid)),
  )
  assert_true(lookup(true) is Err(Store(_)))
  if reject_replay {
    assert_true(
      prepare_local_sdk_read_delivery_group_for_source(
        source,
        account,
        finite,
        scope.selection,
        scope.adoption,
        owner,
        view,
        "answer",
        "jsonl",
        attempt_id,
        "2026-10-13T00:00:04.000Z",
        16,
        read,
        () => Ok(()),
      )
      is Err(ExistingAttempt),
    )
  }
  owner.release_observed_commit(view).unwrap()
  owner.release_view(view).unwrap()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), before)
  println(
    "S7_CLIENT_WIRE\tdelivery-attempt\t" +
    run.namespace_id +
    "\t" +
    run.authority_scope_cid +
    "\t" +
    run.run_definition_cid +
    "\t" +
    attempt_id +
    "\t" +
    wire,
  )
  receipt_cid
}

///|
fn s7_cancel_census(
  memory : @memory_test.MemoryJournal,
) -> Result[(Int, Int64), String] {
  @host.inspect_client_cancellation_journal_inventory(
    1024,
    (name, key) => {
      @memory_test.read_memory_submission_point(
        memory,
        ReadAfter({ namespace_name: name, key, }),
      )
    },
    (name, key) => s7_memory_point(memory, name, key),
    row => {
      s7_memory_inspect_run(row).map(original => {
        request: original.request,
        definition: original.definition,
        cancellation_head: original.cancellation_head,
      })
    },
    "invalid cancellation custody",
  )
}

///|
fn s7_cancel_original(
  memory : @memory_test.MemoryJournal,
  key : String,
) -> Result[@host.ClientCancellationJournalEncoding?, String] {
  s7_memory_point(memory, "client_cancellations", key).bind(row => {
    match row {
      None => Ok(None)
      Some(row) =>
        @host.decode_client_cancellation_journal_row(row)
        .map(value => Some(value))
        .map_err(_ => "invalid original cancellation")
    }
  })
}

///|
test "S7 original compat-13 reconciles cancel in the same memory Store after a lost COMMIT reply" {
  let text =
    #|SELECT n FROM UNNEST([1,2,2,3]) AS n EXCEPT DISTINCT SELECT n FROM UNNEST([2,4]) AS n ORDER BY n
  let (memory, intent, reference, submitted) = prepare_s7_memory_submission(
    text,
    None,
  )
  let plan = source_free_policy_plan(
    @input.local_submitted_preparation_input(submitted),
    original=Some((submitted, reference)),
  ).unwrap()
  // Install the actual checked Run with the original Submission while no
  // Compute owner exists. This test stops at the cancellation receipt.
  s7_memory_stage_run(memory, reference, intent, plan)
  let port = @memory_test.funded_memory_port()
  let issued : @host.ClientJournalPhysicalKey = {
    namespace_name: "client_cancel_custody",
    key: "issued",
  }
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  s7_memory_insert(memory, issued.namespace_name, issued.key, b"0")
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  let scope = @host.client_request_scope_cid(plan.request)
  let run_key : @host.ClientJournalPhysicalKey = {
    namespace_name: "client_runs",
    key: scope,
  }
  let run_namespace = @publication.run_definition_namespace(plan.definition).unwrap()
  let cancel_id = "cancel-compat-13"
  let attempt_id = "same-cancel-transport-attempt"
  let retained = store => {
    s7_memory_point(store, run_key.namespace_name, run_key.key).bind(row => {
      match row {
        None => Ok(None)
        Some(row) =>
          @host.decode_client_run_journal_row(row.body)
          .map(value => Some((row, value)))
          .map_err(_ => "invalid original Run")
      }
    })
  }
  fn facts(
    original : (@host.ClientJournalPhysicalRow, @host.ClientRunJournalEncoding),
  ) -> @host.ClientCancellationRunOperationFacts {
    let (row, run) = original
    {
      request: run.request,
      definition: run.definition,
      revision: row.revision,
      cancellation_requested: run.cancellation_requested(),
      publication_binding: run.publication_binding,
    }
  }
  let before = @memory_test.memory_write_counts(memory)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let terminal_observations = Ref(0)
  guard @host.prepare_client_cancellation_journal_append(
      plan.request,
      run_namespace,
      cancel_id,
      0,
      1024,
      None,
      () => s7_cancel_census(memory),
      () => retained(memory),
      facts,
      key => s7_cancel_original(memory, key),
      original => {
        terminal_observations.val += 1
        if original.0.revision == 0L {
          Ok(false)
        } else {
          Err("foreign Run revision")
        }
      },
      () => true,
    )
    is Ok(AppendCancellation(append)) else {
    fail("cancel did not select the original active Run")
  }
  let record = @host.client_cancellation_append_record(append)
  assert_true(record.action is AcceptCancellation)
  assert_eq(record.observed_revision, 1L)
  let expected_wire = @host.client_cancellation_attempt_wire(record, attempt_id).unwrap()
  let (row, run) = @host.client_cancellation_append_original(append)
  let (key, body, witness, issued_revision, issued_body) = @host.client_cancellation_append_rows(
    append,
  ).unwrap()
  let head = @host.client_cancellation_append_accepted_head(append).unwrap()
  let (_, policy, observation) = @host.decode_client_run_journal_row_with_observation_originals(
    row.body,
  ).unwrap()
  let updated = @host.client_run_journal_row_body(
    { ..run, cancellation_head: Some(head), },
    local_run_policy_originals=policy,
    run_observation_originals=observation,
  ).unwrap()
  assert_eq(
    (port.compare_exchange)(memory, run_key, row.revision, updated).unwrap(),
    1L,
  )
  s7_memory_insert(memory, "client_cancellations", key, body)
  s7_memory_insert(memory, "client_cancel_originals", key, witness)
  assert_eq(
    (port.compare_exchange)(memory, issued, issued_revision, issued_body).unwrap(),
    1L,
  )
  @memory_test.lose_memory_commit_ack(memory).unwrap()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionRequiresReconciliation,
  )

  let reopened = s7_memory_cold_reopen(memory)
  let committed = @memory_test.memory_write_counts(reopened)
  assert_eq(committed, (before.0 + 1, before.1 + 4))
  assert_true(
    @memory_test.memory_step_disposition(reopened, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let lookup = (id, revision, current) => {
    @host.lookup_client_cancellation_journal_original(
      plan.request,
      run_namespace,
      id,
      revision,
      () => s7_cancel_census(reopened),
      () => retained(reopened),
      facts,
      key => s7_cancel_original(reopened, key),
      () => current,
    )
  }
  guard lookup(cancel_id, 0, true) is Ok(OriginalCancellation(original)) else {
    fail("lookup-cancellation lost the original response")
  }
  let recovered_wire = @host.client_cancellation_attempt_wire(
    original, attempt_id,
  ).unwrap()
  assert_eq(recovered_wire, expected_wire)
  assert_eq(@host.client_cancellation_journal_row_body(original), Some(body))
  assert_true(lookup(cancel_id, 1, true) is Err(Operation(ChangedIntent)))
  assert_true(lookup(cancel_id, 0, false) is Err(AuthorizationDenied))
  assert_true(
    lookup("missing-cancel", 0, true) is Ok(UnresolvedCancellationHistory),
  )
  let (run, original_run) = retained(reopened).unwrap().unwrap()
  assert_eq(run.revision, 1L)
  let replayed = @host.prepare_client_cancellation_journal_append(
    plan.request,
    run_namespace,
    cancel_id,
    0,
    1024,
    None,
    () => s7_cancel_census(reopened),
    () => retained(reopened),
    facts,
    key => s7_cancel_original(reopened, key),
    _ => Err("cancel replay may not observe physical work"),
    () => true,
  ).unwrap()
  guard replayed is RetainedCancellation(record) else {
    fail("cancel replay created a new write plan")
  }
  assert_eq(
    @host.client_cancellation_attempt_wire(record, attempt_id),
    Some(expected_wire),
  )
  assert_eq(original_run.cancellation_head, Some(head))
  assert_eq(terminal_observations.val, 1)
  for name in ["public_index", "publication_contract", "result_payload"] {
    assert_true(
      @memory_test.read_memory_submission_point(
        reopened,
        ReadAfter({ namespace_name: name, key: "", }),
      ).unwrap()
      is None,
    )
  }
  assert_true(
    @memory_test.memory_step_disposition(reopened, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(reopened), committed)
  @memory_test.close_memory_journal(reopened).unwrap() |> ignore
  println(
    "S7_CLIENT_WIRE\tcancel\t" +
    run_namespace +
    "\t" +
    @host.client_request_authority_scope_cid(plan.request) +
    "\t" +
    local_run_definition_cid(plan) +
    "\t" +
    attempt_id +
    "\t" +
    recovered_wire,
  )
}

///|
test "S7 original compat-13 restores Saved policy for receipt lookup and a cold named read" {
  let text =
    #|SELECT n FROM UNNEST([1,2,2,3]) AS n EXCEPT DISTINCT SELECT n FROM UNNEST([2,4]) AS n ORDER BY n
  let at = "2026-10-13T00:00:00.001Z"
  let bootstrap = @host.client_local_product_sdk_bootstrap_originals(
    "/private/local", at,
  ).unwrap()
  let account = @authorization.admit_account_configuration_json(
    @utf8.decode(bootstrap.original.common.account),
  ).unwrap()
  let retention = @host.issue_client_local_run_retention_policy(
    bootstrap.profile,
    at,
  ).unwrap()
  let adoption = "sha256:" + "a".repeat(64)
  let authority = "sha256:" +
    @sha.hex(
      @host.client_local_authority_scope_body(
        account, adoption, "local-cli", "local",
      ).unwrap(),
    )
  let (memory, intent, reference, submitted) = prepare_s7_memory_submission(
    text,
    None,
    connection="local",
    authority~,
  )
  let selection_cid = @publication.local_sdk_result_read_selection_cid(
    bootstrap.read,
  )
  let request_id = @host.client_submission_reference_record_request_id(
    reference,
  )
  let policy = bootstrap.original.common.result_policy
  let policy_original = ("sha256:" + @sha.hex(policy), @utf8.decode(policy))
  let saved : S7MemorySDKSavedScope = {
    account_wire: bootstrap.original.common.account,
    profile: bootstrap.profile,
    selection: bootstrap.read,
    adoption,
    reference,
    policy: policy_original,
  }
  let expected = ["{\"n\":1}", "{\"n\":3}"]
  let published = Ref(None)
  let first_policy = Ref(None)
  exercise_source_free_named_publication(
    text,
    expected,
    "[{\"n\":1},{\"n\":3}]",
    ["n"],
    (name, _, schema) => {
      assert_eq(name, "answer")
      assert_eq(schema, "{\"n\":{\"nullable\":false,\"type\":\"number\"}}")
    },
    original=Some((submitted, reference)),
    prepare_original=Some(input => {
      let tuple : @authorization.AccessTuple = {
        principal: "local-cli",
        connection: "local",
        resource: "run",
        operation: "submit",
      }
      let permit = @authorization.bind_dispatch_authorization(
        account,
        tuple,
        Activation,
        @host.prepared_client_identity(@input.local_prepared_program(input)).program_definition_cid,
        context_cid(),
      ).unwrap()
      let plan = prepare_source_free_local_publication_run(
        input,
        authority,
        request_id,
        permit,
        account,
        tuple,
        context_cid(),
        "sha256:" + "c".repeat(64),
        "local",
        "s7-original-sdk-result",
        at,
        "2026-10-14T00:00:00.001Z",
        policy_original,
        submitted=Some(submitted),
      ).unwrap()
      (plan, account, retention)
    }),
    before_compute=Some(plan => {
      let finite = @host.bind_client_local_run_policy_original(
        bootstrap.profile,
        reference,
        plan.request,
        plan.definition,
        retention,
        at,
        adoption,
        selection_cid,
      ).unwrap()
      first_policy.val = Some(finite)
      s7_memory_stage_run(
        memory,
        reference,
        intent,
        plan,
        local_policy_original=Some(finite),
      )
    }),
    on_publication=Some(original => {
      let keys = s7_memory_publish(memory, original, ["n"], false)
      let scope : S7MemorySDKLookupScope = {
        preflight: original.preflight,
        finite: first_policy.val.unwrap(),
        saved,
      }
      published.val = Some((keys, scope))
    }),
  )
  let (keys, scope) = published.val.unwrap()
  let (reopened, original_receipt, first_bytes) = s7_memory_verify_delivery(
    memory,
    keys,
    "original-wire-result",
    expected,
    ["n"],
    false,
    lose_terminal_ack=true,
    sdk_scope=Some(First(scope)),
  )
  let (reopened, saved_receipt, saved_bytes) = s7_memory_verify_delivery(
    reopened,
    keys,
    "cold-sdk-result",
    expected,
    ["n"],
    false,
    sdk_scope=Some(Reopened(saved)),
  )
  assert_eq(first_bytes, b"{\"n\":1}\n{\"n\":3}\n")
  assert_eq(saved_bytes, first_bytes)
  assert_false(saved_receipt == original_receipt)
  @memory_test.close_memory_journal(reopened).unwrap() |> ignore
}
