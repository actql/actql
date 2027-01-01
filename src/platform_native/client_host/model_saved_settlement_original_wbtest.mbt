///|
fn saved_model_journal_rows(
  run : NativeClientRunRecord,
  store_authority : String,
  binding : String,
  slot : Int32,
  observation~ : String? = None,
  dependency~ : NativeModelEntryDependency? = None,
  attachment~ : Bool = false,
  retain_raw~ : Bool = true,
  timestamped~ : Bool = false,
  raw_policy~ : String? = None,
) -> (String, String, Bytes, Bytes) raise {
  let id = @publication.publication_contract_identity(run.definition)
  let context = @publication.publication_contract_json(run.definition)
  let source = @source.parse_json_bytes_preserving(@utf8.encode(context), {
    max_input_bytes: 65536,
    max_nodes: 1024,
    max_depth: 32,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 1024,
    max_depth: 32,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap()
  let fields = @decode.open_object(cursor).unwrap()
  let context_cid = epoch_text(fields, "authorization_context_cid").unwrap()
  let task = "sha256:" + "a".repeat(64)
  let fixed = "sha256:" + "b".repeat(64)
  let program = "sha256:" + "c".repeat(64)
  let scope = "sha256:" + "d".repeat(64)
  let input = "sha256:" + "e".repeat(64)
  let call_wire =
    $|{"effective_inputs_cid":"\{input}","fixed_request_cid":"\{fixed}","input_artifact_cid":"\{input}","input_key_cid":"\{input}","model_task_cid":"\{task}","program_definition_cid":"\{program}","source_ordinal":\{slot},"unit_definition_cid":"\{program}","version":"actql-model-call-slot/0.1"}
  let call = @publication.seal_run_evidence_value(
    "model_call_slot", call_wire, 16384, 256, 8,
  ).unwrap()
  let slot_cid = @publication.run_evidence_value_identity(call)
  let authority_wire =
    $|{"account_configuration_cid":"\{program}","answering_authority":null,"basis":"account_allow","connection":"models/fixture","entry_id":"fixture","execution_context_cid":"\{context_cid}","fixed_request_cid":"\{fixed}","host_policy_cid":"\{input}","model_invocation_scope_cid":"\{scope}","model_task_cid":"\{task}","operation":"infer","principal":"fixture-principal","program_definition_cid":"\{program}","resource":"\{task}","run_authorization_cid":"\{input}","run_definition_cid":"\{id}","satisfied_claims":[],"version":"actql-model-dispatch-authority/0.1"}
  let authority = @publication.seal_run_evidence_value(
    "model_dispatch_authority", authority_wire, 16384, 256, 8,
  ).unwrap()
  let authority_cid = @publication.run_evidence_value_identity(authority)
  let attempt_wire =
    $|{"attempt":1,"authority_evidence_cid":"\{authority_cid}","fixed_request_cid":"\{fixed}","model_task_cid":"\{task}","provider_id":"models/fixture","run_definition_cid":"\{id}","slot_cid":"\{slot_cid}","version":"actql-model-call-attempt/0.1"}
  let attempt = @publication.seal_run_evidence_value(
    "model_call_attempt", attempt_wire, 16384, 256, 8,
  ).unwrap()
  let attempt_cid = @publication.run_evidence_value_identity(attempt)
  let entry = native_model_entry_body(
    run.request,
    run.definition,
    slot,
    call,
    attempt,
    authority,
    65536,
    dependency~,
    raw_policy~,
  ).unwrap()
  if dependency is Some(_) || raw_policy is Some(_) {
    assert_eq(
      native_model_entry_body(
        run.request,
        run.definition,
        slot,
        call,
        attempt,
        authority,
        entry.length(),
        dependency~,
        raw_policy~,
      ).unwrap(),
      entry,
    )
    assert_true(
      native_model_entry_body(
        run.request,
        run.definition,
        slot,
        call,
        attempt,
        authority,
        entry.length() - 1,
        dependency~,
        raw_policy~,
      )
      is Err(CapacityExceeded),
    )
  }
  let digest = "sha256:" + @sha.hex(entry)
  let request = @host.client_request_scope_cid(run.request)
  let raw_cid = "sha256:" +
    @sha.hex(@utf8.encode("fixture-raw-" + slot.to_string()))
  let roles = [
    ("model_call_attempt", attempt_cid),
    ("model_attempt_accounting", fixed),
    ("model_attempt_outcome", task),
    ("model_dispatch_authority", authority_cid),
    ("model_slot_capture", input),
  ]
  if observation is Some(cid) {
    roles.push(("model_invocation_evidence", cid))
  }
  if retain_raw {
    roles.push(("model_raw_response", raw_cid))
  }
  if attachment {
    roles.push(("model_attachment_admission", fixed))
  }
  roles.push(("model_capture_bundle", program))
  let leaves : Array[String] = []
  for (role, cid) in roles {
    let holding = @publication.model_scoped_private_holding_cid(
      run.definition,
      store_authority,
      scope,
      slot_cid,
      attempt_cid,
      1,
      "settled",
      role,
    ).unwrap()
    let leaf =
      $|{"cid":"\{cid}","holding_cid":"\{holding}","role":"\{role}"}
    leaves.push(leaf)
  }
  let evidence = leaves.join(",")
  let settled_at = if timestamped {
    "\"settled_at\":\"2026-10-02T00:00:00.000Z\","
  } else {
    ""
  }
  let settlement =
    $|{"attempt_cid":"\{attempt_cid}","entry_digest":"\{digest}","request_scope_cid":"\{request}","run_definition_cid":"\{id}","scope_cid":"\{scope}","store_binding":"\{binding}","version":"actql-native-model-call-settlement-original/0.1","slot":\{slot},\{settled_at}"evidence":[\{evidence}]}
  (attempt_cid, raw_cid, entry, @utf8.encode(settlement))
}

///|
test "saved Model failure Journal points bind the original Entry and selected settlement" {
  let (database, journal, request) = journal_start_operation_fixture(
    "r13-saved-model-settlement-points",
  )
  let store = "sha256:" + "f".repeat(64)
  let binding = "fixture-publication"
  let run = {
    ..journal.retained(request).unwrap().unwrap(),
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
    publication_binding: Some(binding),
  }
  let first = saved_model_journal_rows(run, store, binding, 0)
  let adjacent = saved_model_journal_rows(run, store, binding, 1)
  assert_true(first.0 != adjacent.0)
  let write = (rows : (String, String, Bytes, Bytes)) => {
    let (attempt, _, entry, settlement) = rows
    database.insert("client_model_call_originals", attempt, entry).unwrap()
    |> ignore
    database
    .insert("client_model_call_settlements", attempt, settlement)
    .unwrap()
    |> ignore
  }
  let scope = "sha256:" + "d".repeat(64)
  let ordinal = @model.model_call_entry_journal_scope_ordinal_key(scope, 0)
  database
  .insert(ordinal.namespace_name, ordinal.key, @utf8.encode(first.0))
  .unwrap()
  |> ignore
  let entered = journal_test_read_access(database, [])
  let check_entered = attempt => {
    journal.transaction_with_reads(
      () => require_unsettled_model_ordinal(entered, scope, 0, attempt),
      reads=Some(entered),
    )
  }
  check_entered(first.0).unwrap()
  assert_true(check_entered(adjacent.0) is Err(CustodyLost))
  write(first)
  assert_true(check_entered(first.0) is Err(CustodyLost))
  let settlement = database
    .scan_after("client_model_call_settlements", "")
    .unwrap()
  assert_eq(settlement.key, first.0)
  assert_true(
    database.scan_after("client_model_call_settlements", first.0)
    is Err(@sqlite.NotFound),
  )
  write(adjacent)
  let cap = first.2.length().to_int64() + first.3.length().to_int64()
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  let select = (authority, locator : (String, String), maximum) => {
    journal.transaction_with_reads(
      () => {
        journal.read_saved_model_settlement_locked(
          run,
          binding,
          authority,
          SavedFailure(locator.0, locator.1),
          maximum,
          reads,
        )
      },
      reads=Some(reads),
    )
  }
  let locator = (first.0, first.1)
  let selected = select(store, locator, cap).unwrap()
  assert_eq(selected.raw_cid, Some(first.1))
  assert_eq(selected.outcome_cid, "sha256:" + "a".repeat(64))
  assert_eq(@publication.run_evidence_value_identity(selected.attempt), first.0)
  assert_eq(calls, [
    "fenced",
    "begin",
    "read-bounded:client_model_call_originals:" + first.0,
    "read-bounded:client_model_call_settlements:" + first.0,
    "commit",
  ])
  assert_true(select(store, locator, cap - 1L) is Err(CapacityExceeded))
  assert_eq(
    select(store, locator, cap + 1L).unwrap().slot_cid,
    selected.slot_cid,
  )
  assert_true(select(store, (first.0, adjacent.1), cap) is Err(CustodyLost))
  assert_eq(select(store, locator, cap).unwrap().raw_cid, Some(first.1))
  assert_true(
    select(store, (adjacent.0, first.1), cap + 1L) is Err(CustodyLost),
  )
  assert_true(
    select("sha256:" + "1".repeat(64), locator, cap) is Err(CustodyLost),
  )
  // Identical bytes written at a stale successor are still a different
  // physical row. The point reader cannot expose the old diagnosis from it.
  database
  .compare_exchange("client_model_call_settlements", first.0, 0L, first.3)
  .unwrap()
  |> ignore
  assert_true(select(store, locator, cap) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
test "dependent Model success Journal points select the exact originating slot and full success inventory" {
  let (database, journal, request) = journal_start_operation_fixture(
    "r6-saved-model-dependency-points",
  )
  let store = "sha256:" + "f".repeat(64)
  let binding = "fixture-publication"
  let scope_cid = "sha256:" + "d".repeat(64)
  let observation_cid = "sha256:" + "1".repeat(64)
  let second_observation = "sha256:" + "2".repeat(64)
  let dependency : NativeModelEntryDependency = {
    scope: scope_cid,
    ports: [
      {
        input: 0,
        stage: 1,
        step: 2,
        evidence: DeclaredResult(
          "sha256:" + "3".repeat(64),
          "sha256:" + "4".repeat(64),
        ),
        producer_scope: "sha256:" + "5".repeat(64),
      },
      {
        input: 1,
        stage: 1,
        step: 2,
        evidence: InternalOutput(
          {
            producer_task: 2,
            producer_step: 2,
            consumer_task: 4,
            consumer_step: 5,
            consumer_port: 1,
          },
          "sha256:" + "4".repeat(64),
        ),
        producer_scope: "sha256:" + "5".repeat(64),
      },
    ],
    producers: [
      {
        scope: "sha256:" + "5".repeat(64),
        slots: [
          (
            0,
            "sha256:" + "6".repeat(64),
            Some("sha256:" + "7".repeat(64)),
            "sha256:" + "8".repeat(64),
          ),
        ],
      },
    ],
  }
  let run = {
    ..journal.retained(request).unwrap().unwrap(),
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
    publication_binding: Some(binding),
  }
  let first = saved_model_journal_rows(
    run,
    store,
    binding,
    0,
    observation=Some(observation_cid),
  )
  let adjacent = saved_model_journal_rows(
    run,
    store,
    binding,
    1,
    observation=Some(second_observation),
    attachment=true,
  )
  let failure = saved_model_journal_rows(
    run,
    store,
    binding,
    2,
    attachment=true,
  )
  let dependent = saved_model_journal_rows(
    run,
    store,
    binding,
    3,
    observation=Some(observation_cid),
    dependency=Some(dependency),
  )
  let mock_producer = dependency.producers[0]
  let (slot, attempt, _, bundle) = mock_producer.slots[0]
  let mock_dependency = {
    ..dependency,
    producers: [{ ..mock_producer, slots: [(slot, attempt, None, bundle)], }],
  }
  let mock = saved_model_journal_rows(
    run,
    store,
    binding,
    4,
    observation=Some(observation_cid),
    retain_raw=false,
    dependency=Some(mock_dependency),
  )
  for
    (attempt, _, entry, settlement) in [
      first, adjacent, failure, dependent, mock,
    ] {
    database.insert("client_model_call_originals", attempt, entry).unwrap()
    |> ignore
    database
    .insert("client_model_call_settlements", attempt, settlement)
    .unwrap()
    |> ignore
  }
  let first_cap = first.2.length().to_int64() + first.3.length().to_int64()
  let adjacent_cap = adjacent.2.length().to_int64() +
    adjacent.3.length().to_int64()
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  let select = (authority, selection, maximum) => {
    journal.transaction_with_reads(
      () => {
        journal.read_saved_model_settlement_locked(
          run, binding, authority, selection, maximum, reads,
        )
      },
      reads=Some(reads),
    )
  }
  let exact : NativeSavedModelSuccessSelection = {
    recovery: None,
    slot: 0,
    scope_cid,
    observation_cid,
    dependency: None,
    require_raw: true,
  }
  let waiting = model_waiting_test_record(database, run.definition)
  let unclaimed = { ..run, checkpoint: Some(waiting), }
  let restricted = journal_test_read_access(database, [])
  assert_true(
    read_native_model_settlement_in_snapshot(
      unclaimed,
      binding,
      store,
      DependentSuccess(first.0, exact),
      first_cap,
      restricted,
    )
    is Err(CustodyLost),
  )
  let borrowed_scopes = Ref(0)
  let approved_failure = ApprovedFailure(failure.0, failure.1, _ => {
    borrowed_scopes.val += 1
    Err(CustodyLost)
  })
  for original in [run, unclaimed] {
    assert_true(
      journal.transaction_with_reads(
        () => {
          journal.read_saved_model_settlement_locked(
            original, binding, store, approved_failure, first_cap, restricted,
          )
        },
        reads=Some(restricted),
      )
      is Err(CustodyLost),
    )
  }
  assert_eq(borrowed_scopes.val, 0)
  let requested = DependentSuccess(first.0, exact)
  let selected = select(store, requested, first_cap).unwrap()
  assert_true(selected.original_raw_policy(restricted) is Err(CustodyLost))
  let recovered : NativeRecoveredModelAttempt = {
    cid: @publication.run_evidence_value_identity(selected.attempt),
    has_ordinal: true,
  }
  let prior = model_replay_test_inventory([Settled(recovered)], Some((12L, 2L))).unwrap()
  assert_true(prior.matches_settled_dependency(0, first.0))
  assert_false(prior.matches_settled_dependency(1, first.0))
  assert_false(prior.matches_settled_dependency(0, adjacent.0))
  let unknown = model_replay_test_inventory(
    [Settled(recovered), Pending({ ..recovered, cid: adjacent.0, })],
    Some((19L, 3L)),
  ).unwrap()
  assert_false(unknown.matches_settled_dependency(0, first.0))
  assert_false(unknown.matches_settled_dependency(1, adjacent.0))
  let original_settings : Array[LocalModelHttpInstallationSettings] = [
    {
      task_id: "retained-task",
      provider_id: "retained-provider",
      files: {
        setting: "credential-selection.json",
        installation_revision: "revision.json",
        configuration_contract: "configuration.json",
        response_profile: "profile.json",
      },
      response_profile_cid: "sha256:" + "d".repeat(64),
      execution_file: Some("execution.json"),
      policy_file: Some("policy.json"),
    },
  ]
  let original_reads = Ref(0)
  let recorded = () => {
    original_reads.val += 1
    Ok(original_settings[:])
  }
  let no_successor : Unit? = None
  let settings = prior
    .select_completion_http_settings(no_successor, [][:], false, recorded)
    .unwrap()
  assert_eq(settings[0].files.setting, original_settings[0].files.setting)
  assert_true(
    unknown.select_completion_http_settings(
      no_successor,
      [][:],
      false,
      recorded,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    prior.select_completion_http_settings(Some(()), [][:], false, recorded)
    is Err(ForeignOriginal),
  )
  assert_eq(original_reads.val, 1)
  let unindexed = model_replay_test_inventory(
    [Settled({ ..recovered, has_ordinal: false, })],
    Some((12L, 2L)),
  ).unwrap()
  assert_false(unindexed.matches_settled_dependency(0, first.0))
  assert_eq(selected.raw_cid, Some(first.1))
  assert_eq(selected.success.unwrap().observation_cid, observation_cid)
  assert_eq(selected.success.unwrap().bundle_cid, "sha256:" + "c".repeat(64))
  let limits = @model.model_call_settlement_export_limits(1048576, 100000)
  // Only sizing runs here. The existing Bundle decoder checks its content
  // after the original finite allowance has been accepted.
  let bundle_wire = "x".repeat(1911)
  let bundle_nodes = bundle_wire.length()
  let quote : Ref[(Int64, Int64, Int64)?] = Ref(None)
  let execution_limit = Ref(9223372036854775807L)
  let funded = {
    ..reads,
    before_metadata_construction: Some((retained, execution, block) => {
      quote.val = Some((retained, execution, block))
      if execution > execution_limit.val {
        Err(CapacityExceeded)
      } else {
        Ok(())
      }
    }),
  }
  let fund_bundle = maximum => {
    fund_native_saved_model_leaf(
      funded,
      bundle_wire,
      maximum,
      bundle_nodes,
      limits.max_depth,
      capture_bundle=true,
    )
  }
  assert_true(
    fund_native_saved_model_leaf(
      funded,
      bundle_wire,
      limits.max_bytes,
      bundle_nodes,
      limits.max_depth,
    )
    is Err(CustodyLost),
  )
  assert_true(quote.val is None)
  assert_true(fund_bundle(bundle_wire.length() - 1) is Err(CustodyLost))
  assert_true(quote.val is None)
  assert_true(
    fund_native_saved_model_construction(funded, 1L, 1L, -1L)
    is Err(CapacityExceeded),
  )
  assert_true(quote.val is None)
  fund_bundle(limits.max_bytes).unwrap()
  let (retained, execution, block) = quote.val.unwrap()
  assert_true(retained > 0L && execution > retained)
  if @resources.has_managed_allocator_placement() {
    assert_true(block > 0L)
  } else {
    assert_eq(block, 0L)
  }
  execution_limit.val = execution - 1L
  assert_true(fund_bundle(limits.max_bytes) is Err(CapacityExceeded))
  execution_limit.val = execution
  fund_bundle(limits.max_bytes).unwrap()
  assert_eq(quote.val, Some((retained, execution, block)))
  let original_reads = [
    "fenced",
    "begin",
    "read-bounded:client_model_call_originals:" + first.0,
    "read-bounded:client_model_call_settlements:" + first.0,
    "commit",
  ]
  assert_eq(calls, original_reads)
  calls.clear()
  quote.val = None
  execution_limit.val = 9223372036854775807L
  let funded_selection = journal
    .transaction_with_reads(
      () => {
        journal.read_saved_model_settlement_locked(
          run, binding, store, requested, first_cap, funded,
        )
      },
      reads=Some(funded),
    )
    .unwrap()
  assert_eq(funded_selection.raw_cid, selected.raw_cid)
  assert_true(quote.val is Some(_))
  assert_eq(calls, original_reads)
  assert_true(select(store, requested, first_cap - 1L) is Err(CapacityExceeded))
  assert_eq(
    select(
      store,
      DependentSuccess(adjacent.0, {
        ..exact,
        slot: 1,
        observation_cid: second_observation,
      }),
      adjacent_cap,
    ).unwrap().raw_cid,
    Some(adjacent.1),
  )
  assert_true(
    select(
      store,
      DependentSuccess(adjacent.0, { ..exact, slot: 1, }),
      adjacent_cap,
    )
    is Err(CustodyLost),
  )
  assert_true(
    select(store, DependentSuccess(first.0, { ..exact, slot: 1, }), first_cap)
    is Err(CustodyLost),
  )
  assert_true(
    select(
      store,
      DependentSuccess(first.0, { ..exact, scope_cid: second_observation, }),
      first_cap,
    )
    is Err(CustodyLost),
  )
  assert_true(
    select(second_observation, requested, first_cap) is Err(CustodyLost),
  )
  assert_true(
    select(store, SavedFailure(first.0, first.1), first_cap) is Err(CustodyLost),
  )
  assert_true(
    select(
      store,
      DependentSuccess(failure.0, { ..exact, slot: 2, }),
      adjacent_cap,
    )
    is Err(CustodyLost),
  )
  assert_true(
    select(store, SavedFailure(failure.0, failure.1), adjacent_cap).unwrap().success
    is None,
  )
  let dependent_cap = dependent.2.length().to_int64() +
    dependent.3.length().to_int64()
  let dependent_selection = DependentSuccess(dependent.0, {
    ..exact,
    slot: 3,
    dependency: Some(dependency),
  })
  assert_eq(
    select(store, dependent_selection, dependent_cap).unwrap().raw_cid,
    Some(dependent.1),
  )
  assert_true(
    select(store, dependent_selection, dependent_cap - 1L)
    is Err(CapacityExceeded),
  )
  assert_true(
    select(
      store,
      DependentSuccess(dependent.0, { ..exact, slot: 3, }),
      dependent_cap,
    )
    is Err(CustodyLost),
  )
  let changed = {
    ..dependency,
    ports: [
      dependency.ports[0],
      {
        ..dependency.ports[1],
        evidence: InternalOutput(
          {
            producer_task: 2,
            producer_step: 2,
            consumer_task: 4,
            consumer_step: 5,
            consumer_port: 1,
          },
          "sha256:" + "9".repeat(64),
        ),
      },
    ],
  }
  assert_true(
    select(
      store,
      DependentSuccess(dependent.0, {
        ..exact,
        slot: 3,
        dependency: Some(changed),
      }),
      dependent_cap,
    )
    is Err(CustodyLost),
  )
  assert_true(
    select(store, SavedFailure(dependent.0, dependent.1), dependent_cap)
    is Err(CustodyLost),
  )
  let observe_entry = (attempt, digest, maximum) => {
    journal.transaction_with_reads(
      () => {
        journal.read_dependent_model_entry_locked(
          attempt, digest, maximum, reads,
        )
      },
      reads=Some(reads),
    )
  }
  let bundle = "sha256:" + "c".repeat(64)
  let mock_cap = mock.2.length().to_int64() + mock.3.length().to_int64()
  let mock_selection = {
    ..exact,
    slot: 4,
    require_raw: false,
    dependency: Some(mock_dependency),
  }
  let mock_success = select(
    store,
    DependentSuccess(mock.0, mock_selection),
    mock_cap,
  ).unwrap()
  assert_eq(mock_success.raw_cid, None)
  assert_eq(mock_success.success.unwrap().observation_cid, observation_cid)
  assert_eq(
    select(
      store,
      ReferencedSuccess(scope_cid, (4, mock.0, None, bundle)),
      mock_cap,
    ).unwrap().success.unwrap().bundle_cid,
    bundle,
  )
  assert_true(
    select(
      store,
      DependentSuccess(mock.0, { ..mock_selection, require_raw: true, }),
      mock_cap,
    )
    is Err(CustodyLost),
  )
  assert_true(
    select(
      store,
      ReferencedSuccess(scope_cid, (0, first.0, None, bundle)),
      first_cap,
    )
    is Err(CustodyLost),
  )
  let restored_mock = admit_native_saved_dependent_model_entry(
    reads,
    run,
    mock.2,
    mock.0,
  ).unwrap()
  assert_eq(
    restored_mock.producers[0].slots,
    mock_dependency.producers[0].slots,
  )
  let original_a = ReferencedSuccess(
    scope_cid,
    (0, first.0, Some(first.1), bundle),
  )
  assert_eq(
    select(store, original_a, first_cap).unwrap().success.unwrap().bundle_cid,
    bundle,
  )
  assert_true(
    select(store, original_a, first_cap - 1L) is Err(CapacityExceeded),
  )
  assert_true(
    select(second_observation, original_a, first_cap) is Err(CustodyLost),
  )
  for
    reference in [
      ReferencedSuccess(scope_cid, (0, adjacent.0, Some(first.1), bundle)),
      ReferencedSuccess(scope_cid, (0, first.0, Some(adjacent.1), bundle)),
      ReferencedSuccess(scope_cid, (0, first.0, Some(first.1), adjacent.1)),
      ReferencedSuccess(second_observation, (0, first.0, Some(first.1), bundle)),
      ReferencedSuccess(scope_cid, (2, failure.0, Some(failure.1), bundle)),
    ] {
    assert_true(select(store, reference, dependent_cap) is Err(CustodyLost))
  }
  let from_prior_model = ReferencedSuccess(
    scope_cid,
    (3, dependent.0, Some(dependent.1), bundle),
  )
  assert_eq(
    select(store, from_prior_model, dependent_cap).unwrap().raw_cid,
    Some(dependent.1),
  )
  let extent = dependent.2.length().to_int64()
  let digest = "sha256:" + @sha.hex(dependent.2)
  assert_eq(observe_entry(dependent.0, digest, extent).unwrap(), dependent.2)
  let restored = observe_entry(dependent.0, digest, extent)
    .bind(body => {
      admit_native_saved_dependent_model_entry(reads, run, body, dependent.0)
    })
    .unwrap()
  assert_eq(restored.scope, dependency.scope)
  assert_eq(restored.ports.length(), 2)
  guard restored.ports[0].evidence is DeclaredResult(artifact, manifest) &&
    restored.ports[1].evidence is InternalOutput(edge, output) else {
    fail("missing original dependency evidence")
  }
  assert_eq(artifact, "sha256:" + "3".repeat(64))
  assert_eq(manifest, "sha256:" + "4".repeat(64))
  assert_eq(output, "sha256:" + "4".repeat(64))
  assert_eq(
    (
      edge.producer_task,
      edge.producer_step,
      edge.consumer_task,
      edge.consumer_step,
      edge.consumer_port,
    ),
    (2, 2, 4, 5, 1),
  )
  assert_eq(restored.producers[0].slots, dependency.producers[0].slots)
  assert_true(
    admit_native_saved_dependent_model_entry(reads, run, dependent.2, first.0)
    is Err(CustodyLost),
  )
  assert_true(
    admit_native_saved_dependent_model_entry(reads, run, first.2, first.0)
    is Err(CustodyLost),
  )

  let malformed_dependencies : Array[(String, NativeModelEntryDependency)] = [
    (
      "duplicate receiving port",
      { ..dependency, ports: [dependency.ports[0], dependency.ports[0]], },
    ),
    (
      "different receiving operation port",
      {
        ..dependency,
        ports: [dependency.ports[0], { ..dependency.ports[1], input: 2, }],
      },
    ),
    (
      "missing producer",
      {
        ..dependency,
        ports: [
          dependency.ports[0],
          { ..dependency.ports[1], producer_scope: second_observation, },
        ],
      },
    ),
    (
      "foreign producer",
      {
        ..dependency,
        producers: [{ ..dependency.producers[0], scope: second_observation, }],
      },
    ),
  ]
  // Use a new attempt for each saved Entry, preserving the valid original.
  // Rejection must precede any producer read.
  for index, (label, malformed) in malformed_dependencies {
    let (attempt, _, entry, _) = saved_model_journal_rows(
      run,
      store,
      binding,
      index + 5,
      dependency=Some(malformed),
    )
    database.insert("client_model_call_originals", attempt, entry).unwrap()
    |> ignore
    let digest = "sha256:" + @sha.hex(entry)
    calls.clear()
    let recovered = journal.transaction_with_reads(
      () => {
        journal
        .read_dependent_model_entry_locked(
          attempt,
          digest,
          entry.length().to_int64(),
          reads,
        )
        .bind(body => {
          admit_native_saved_dependent_model_entry(reads, run, body, attempt)
        })
      },
      reads=Some(reads),
    )
    guard recovered is Err(CustodyLost) else {
      fail("expected the saved dependency to refuse " + label)
    }
    assert_eq(calls, [
      "fenced",
      "begin",
      "read-bounded:client_model_call_originals:" + attempt,
      "rollback",
    ])
  }
  assert_eq(
    select(store, dependent_selection, dependent_cap).unwrap().raw_cid,
    Some(dependent.1),
  )

  assert_true(
    observe_entry(dependent.0, digest, extent - 1L) is Err(CapacityExceeded),
  )
  assert_true(
    observe_entry(dependent.0, "sha256:" + "0".repeat(64), extent)
    is Err(CustodyLost),
  )
  assert_true(
    observe_entry("sha256:" + "0".repeat(64), digest, extent)
    is Err(CustodyLost),
  )
  database
  .compare_exchange("client_model_call_originals", dependent.0, 0L, dependent.2)
  .unwrap()
  |> ignore
  assert_true(
    select(store, dependent_selection, dependent_cap) is Err(CustodyLost),
  )
  assert_true(observe_entry(dependent.0, digest, extent) is Err(CustodyLost))
  database
  .compare_exchange("client_model_call_settlements", first.0, 0L, first.3)
  .unwrap()
  |> ignore
  assert_true(select(store, requested, first_cap) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
test "pre-entry refusal rejects an ordinal, original Entry or settlement independently" {
  let (database, journal, _) = journal_start_operation_fixture(
    "pre-entry-refusal",
  )
  let reads = journal_test_read_access(database, [])
  let check = (scope, attempt) => {
    journal.transaction_with_reads(
      () => require_absent_model_attempt(reads, scope, attempt),
      reads=Some(reads),
    )
  }
  let scope = "sha256:" + "a".repeat(64)
  let other = "sha256:" + "b".repeat(64)
  let first = "sha256:" + "c".repeat(64)
  let second = "sha256:" + "d".repeat(64)
  let ordinal = @model.model_call_entry_journal_scope_ordinal_key(scope, 0)
  let input = "sha256:" + "e".repeat(64)
  let resumed = NativeReturnedUnsentModelAttempt::BeforeResumedEntry(
    0, first, input,
  )
  let location : @model.ModelScopeIndexLocation = {
    scope_cid: scope,
    input_cid: input,
  }
  let check_resumed = index => {
    journal.transaction_with_reads(
      () => resumed.confirm_absent_entry(reads, scope, index),
      reads=Some(reads),
    )
  }
  assert_true(check_resumed(None) is Err(Physical(@sqlite.NotFound)))
  assert_true(
    check_resumed(Some((0L, [{ ..location, input_cid: second, }])))
    is Err(CustodyLost),
  )
  assert_true(
    check_resumed(Some((0L, [{ ..location, scope_cid: other, }])))
    is Err(CustodyLost),
  )
  check_resumed(Some((0L, [location]))).unwrap()
  check(scope, first).unwrap()
  database
  .insert(ordinal.namespace_name, ordinal.key, @utf8.encode(first))
  .unwrap()
  |> ignore
  assert_true(check(scope, first) is Err(CustodyLost))
  assert_true(check_resumed(Some((0L, [location]))) is Err(CustodyLost))
  let successor = () => {
    journal.transaction_with_reads(
      () => require_absent_model_attempt(reads, scope, second, slot=1),
      reads=Some(reads),
    )
  }
  successor().unwrap()
  let next = @model.model_call_entry_journal_scope_ordinal_key(scope, 1)
  database.insert(next.namespace_name, next.key, @utf8.encode(second)).unwrap()
  |> ignore
  assert_true(successor() is Err(CustodyLost))
  check(other, first).unwrap()
  database.insert("client_model_call_originals", first, b"x").unwrap() |> ignore
  assert_true(check(other, first) is Err(CustodyLost))
  check(other, second).unwrap()
  database.insert("client_model_call_settlements", second, b"xx").unwrap()
  |> ignore
  assert_true(check(other, second) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
test "A second Model settlement capacity refusal keeps the first settlement and both original Entries" {
  let (database, journal, request) = journal_start_operation_fixture(
    "second-model-settlement-refusal",
  )
  defer database.close_checked().unwrap()
  let binding = "fixture-publication"
  let run = {
    ..journal.retained(request).unwrap().unwrap(),
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
    publication_binding: Some(binding),
  }
  let store = "sha256:" + "f".repeat(64)
  let scope = "sha256:" + "d".repeat(64)
  let first = saved_model_journal_rows(run, store, binding, 0, timestamped=true)
  let second = saved_model_journal_rows(
    run,
    store,
    binding,
    1,
    timestamped=true,
  )
  let calls : Array[String] = []
  let access = journal_test_operation_access(database, calls)
  for slot, row in [first, second] {
    let key = @model.model_call_entry_journal_scope_ordinal_key(scope, slot)
    database.insert(key.namespace_name, key.key, @utf8.encode(row.0)).unwrap()
    |> ignore
    database.insert("client_model_call_originals", row.0, row.2).unwrap()
    |> ignore
  }
  database.insert("client_model_call_settlements", first.0, first.3).unwrap()
  |> ignore
  let table = "client_model_call_originals"
  let total = (first.2.length() + first.3.length() + second.2.length() + 142).to_int64()
  journal
  .transaction_with_reads(
    () => {
      reserve_client_journal_capacity(
        database, table, scope, total, 3L, total, 6L, access,
      )
      .map(_ => ())
      .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
    },
    reads=Some(access.reads),
  )
  .unwrap()
  let original_budget = read_client_journal_capacity(
    database, table, scope, access,
  ).unwrap()
  let refused = journal.transaction_with_reads(
    () => {
      // Rollback must also undo a body already issued by this Write.
      insert_client_journal_value(
        database,
        "client_model_call_settlements",
        second.0,
        second.3,
        access,
      )
      .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
      .bind(_ => {
        grow_client_journal_capacity(
          database,
          table,
          scope,
          original_budget,
          second.3.length().to_int64(),
          1L,
          total,
          6L,
          Some(access),
        ).map_err(issue => {
          if issue is @sqlite.CapacityExceeded {
            CapacityExceeded
          } else {
            Physical(issue)
          }
        })
      })
    },
    reads=Some(access.reads),
  )
  guard refused is Err(issue) else {
    abort("the second settlement must exceed the original capacity")
  }
  assert_true(
    confirmed_model_settlement_refusal(Some(SettlementIndexCapacity), issue)
    is Some(SettlementIndexCapacity),
  )
  assert_true(
    confirmed_model_settlement_refusal(Some(InputCapacity), issue) is None,
  )
  for
    reason in [
      EvidenceCapacity,
      InputCapacity,
      SettlementIndexCapacity,
      RefusedOverrun,
    ] {
    assert_true(
      confirmed_model_settlement_refusal(
        Some(reason),
        journal_test_routed_commit_issue(),
      )
      is None,
    )
  }
  let retained = read_client_journal_capacity(database, table, scope, access).unwrap()
  assert_eq(retained.reserved_bytes, original_budget.reserved_bytes)
  assert_eq(retained.reserved_objects, original_budget.reserved_objects)
  assert_eq(
    database.read_with_body_limit(table, first.0, 65536L).unwrap().body,
    first.2,
  )
  assert_eq(
    database.read_with_body_limit(table, second.0, 65536L).unwrap().body,
    second.2,
  )
  assert_eq(
    database
    .read_with_body_limit("client_model_call_settlements", first.0, 65536L)
    .unwrap().body,
    first.3,
  )
  let verify = () => {
    journal.transaction_with_reads(
      () => {
        recheck_model_settlement_refusal_prefix(
          run,
          binding,
          scope,
          3,
          Some((1, second.0)),
          65536L,
          access.reads,
        )
      },
      reads=Some(access.reads),
    )
  }
  assert_true(verify() is Ok(_))
  let verify_predecessor = () => {
    journal.transaction_with_reads(
      () => {
        recheck_model_settlement_refusal_prefix(
          run,
          binding,
          scope,
          1,
          None,
          65536L,
          access.reads,
        )
      },
      reads=Some(access.reads),
    )
  }
  assert_true(verify_predecessor() is Ok(_))
  journal
  .transaction_with_reads(
    () => {
      database
      .remove_exact(table, first.0, 0L, first.2)
      .bind(_ => database.insert(table, first.0, second.2))
      .map(_ => ())
      .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
    },
    reads=Some(access.reads),
  )
  .unwrap()
  assert_true(verify() is Err(CustodyLost))
  assert_true(verify_predecessor() is Err(CustodyLost))
}

///|
test "an Effect with a confirmed Store refusal keeps only the original unsettled attempt" {
  let (database, journal, request) = journal_start_operation_fixture(
    "model-effect-refusal",
  )
  defer database.close_checked().unwrap()
  let binding = "fixture-publication"
  let run = {
    ..journal.retained(request).unwrap().unwrap(),
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
    publication_binding: Some(binding),
  }
  let scope = "sha256:" + "d".repeat(64)
  let (attempt, _, entry, settlement) = saved_model_journal_rows(
    run,
    "sha256:" + "f".repeat(64),
    binding,
    0,
    timestamped=true,
  )
  let access = journal_test_operation_access(database, [])
  let check = candidate => {
    journal.transaction_with_reads(
      () => {
        recheck_model_settlement_refusal_prefix(
          run,
          binding,
          scope,
          2,
          Some((0, candidate)),
          1048576L,
          access.reads,
        )
      },
      reads=Some(access.reads),
    )
  }
  let ordinal = @model.model_call_entry_journal_scope_ordinal_key(scope, 0)
  assert_true(check(attempt) is Err(_))
  database
  .insert(ordinal.namespace_name, ordinal.key, @utf8.encode(attempt))
  .unwrap()
  |> ignore
  database.insert("client_model_call_originals", attempt, entry).unwrap()
  |> ignore
  check(attempt).unwrap()
  assert_true(check("sha256:" + "e".repeat(64)) is Err(CustodyLost))
  database.insert("client_model_call_settlements", attempt, settlement).unwrap()
  |> ignore
  assert_true(check(attempt) is Err(CustodyLost))
  let original = (cid, slot, key) => {
    require_original_model_ordinal(access.reads, cid, slot, key)
  }
  original(scope, 0, attempt).unwrap()
  let other = "sha256:" + "e".repeat(64)
  assert_true(original(other, 0, attempt) is Err(CustodyLost))
  assert_true(original(scope, 1, attempt) is Err(CustodyLost))
  assert_true(original(scope, 0, other) is Err(CustodyLost))
  database
  .compare_exchange(
    ordinal.namespace_name,
    ordinal.key,
    0L,
    @utf8.encode(attempt),
  )
  .unwrap()
  |> ignore
  assert_true(original(scope, 0, attempt) is Err(CustodyLost))
  assert_true(
    NativeModelSettlementRefusalReason::EvidenceCapacity.values_failure()
    is Some(ResultStoreCapacityExceeded),
  )
  assert_true(
    NativeModelSettlementRefusalReason::RefusedOverrun.values_failure() is None,
  )
}

///|
test "upstream policy is part of the immutable private Entry and exact settlement reservation" {
  let (database, journal, request) = journal_start_operation_fixture(
    "upstream-policy-entry",
  )
  let store = "sha256:" + "f".repeat(64)
  let binding = "fixture-publication"
  let run = {
    ..journal.retained(request).unwrap().unwrap(),
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
    publication_binding: Some(binding),
  }
  let observation = "sha256:" + "1".repeat(64)
  // Journal ordering and byte ownership only. The actual sealed policy is
  // exercised with the original Model scope in raw_capture_registration.
  let policy = "{\"selected_at\":\"2026-10-02T00:00:00.000Z\"}"
  let legacy = saved_model_journal_rows(
    run,
    store,
    binding,
    0,
    observation=Some(observation),
  )
  let (attempt, _, entry, settlement) = saved_model_journal_rows(
    run,
    store,
    binding,
    0,
    observation=Some(observation),
    raw_policy=Some(policy),
  )
  assert_eq(attempt, legacy.0)
  assert_true(entry.length() > legacy.2.length())
  let reads = journal_test_read_access(database, [])
  let cap = entry.length().to_int64() + settlement.length().to_int64()
  let select = maximum => {
    journal.transaction_with_reads(
      () => {
        journal.read_saved_model_settlement_locked(
          run,
          binding,
          store,
          DependentSuccess(attempt, {
            recovery: None,
            slot: 0,
            scope_cid: "sha256:" + "d".repeat(64),
            observation_cid: observation,
            dependency: None,
            require_raw: true,
          }),
          maximum,
          reads,
        )
      },
      reads=Some(reads),
    )
  }
  let entries = "client_model_call_originals"
  let settlements = "client_model_call_settlements"
  let rollback : Result[Unit, NativeClientRunJournalIssue] = journal.transaction_with_reads(
    () => {
      database.insert(entries, attempt, entry).unwrap() |> ignore
      Err(CapacityExceeded)
    },
    reads=Some(reads),
  )
  assert_true(rollback is Err(CapacityExceeded))
  assert_true(database.scan_after(entries, "") is Err(@sqlite.NotFound))
  database.insert(entries, attempt, entry).unwrap() |> ignore
  database.insert(settlements, attempt, settlement).unwrap() |> ignore
  assert_eq(select(cap).unwrap().raw_policy, Some(policy))
  assert_true(select(cap - 1L) is Err(CapacityExceeded))
  assert_eq(select(cap).unwrap().raw_policy, Some(policy))
  assert_true(
    @model.read_model_call_settlement_index(
      parse_native_saved_model_cursor(reads, settlement, 48, 4).unwrap(),
      request,
      run.definition,
      binding,
      attempt,
      legacy.2,
    )
    is Err(_),
  )
  database.close_checked().unwrap()
}

///|
test "returned Model terminal proof selects the same Journal settlement without a write" {
  let name = "returned-model-failed-owner"
  let (database, journal, request, _, _, _, reference) = run_observation_reuse_fixture(
    name,
  )
  defer database.close_checked().unwrap()
  journal.operation_active = false
  journal.invalidate_operation_record()
  let binding = "returned-model-publication"
  let authority = "sha256:" + "f".repeat(64)
  let operations = standalone_journal_access(database)
  journal.bind_publication(request, binding, () => true, operations).unwrap()
  claim_native_client_retained_work_first_start(journal, request, () => true).unwrap()
  |> ignore
  let reads = operations.reads
  let (submitted, run) = journal
    .transaction_with_reads(
      () => {
        journal.saved_run_state_locked(reference, request, reads=Some(reads))
      },
      reads=Some(reads),
    )
    .unwrap()
  let (attempt, raw, entry, settlement) = saved_model_journal_rows(
    run, authority, binding, 0,
  )
  database.insert("client_model_call_originals", attempt, entry).unwrap()
  |> ignore
  let candidate = @publication.issue_effect_free_unpublished_run_state_wire(
    name,
    "2026-10-02T00:00:01.000Z",
    ["answer"],
    true,
    false,
    65536,
    8192,
    64,
    observed_terminal_outcome=Some(@publication.Failed),
  ).unwrap()
  let observation = @publication.prepare_run_state_observation(
    candidate,
    name,
    0L,
    65536,
    8192,
    64,
    control=run.work_control(true),
  ).unwrap()
  let writer = @encode.writer(131072, 8, 1)
  @encode.begin_object(writer)
  @encode.key(writer, "manifest")
  @encode.null_value(writer)
  @encode.key(writer, "model_failure_attempt_cid")
  @encode.string_value(writer, attempt)
  @encode.key(writer, "model_failure_raw_cid")
  @encode.string_value(writer, raw)
  @encode.key(writer, "run_definition_cid")
  @encode.string_value(
    writer,
    @publication.publication_contract_identity(run.definition),
  )
  @encode.key(writer, "state")
  @encode.string_value(writer, observation.wire(0L).unwrap())
  @encode.end_object(writer)
  let wire = @encode.finish(writer)
  let saved = @host.admit_client_retained_run_state_original(
    run.definition,
    wire,
    0L,
    observation.key(),
  ).unwrap()
  let original = {
    ..submitted,
    run_state_original: Some(wire),
    run_state_observation: Some((0L, Some(observation.key()))),
    restored_state_original: Some(saved),
  }
  let observe = store => {
    journal.transaction_with_reads(
      () => {
        journal.retained_unpublished_terminal_in_snapshot(
          original, run, binding, store, 65536L, reads,
        )
      },
      reads=Some(reads),
    )
  }
  assert_true(observe(authority) is Err(_))
  database.insert("client_model_call_settlements", attempt, settlement).unwrap()
  |> ignore
  assert_true(observe(authority) is Ok(true))
  assert_true(observe("sha256:" + "a".repeat(64)) is Err(CustodyLost))
  let unchanged = database
    .read("client_model_call_settlements", attempt)
    .unwrap()
  assert_eq(unchanged.revision, 0L)
  assert_eq(unchanged.body, settlement)
  assert_eq(journal.retained(request).unwrap().unwrap().revision, run.revision)
}
