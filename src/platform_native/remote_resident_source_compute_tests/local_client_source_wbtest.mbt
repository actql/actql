// Internal Native connection acceptance using the existing actual acquisition
// and publication/delivery owners. Store reopen is not a separate-process
// restart, and this fixture is not public CLI ingress or read authorization.

///|
async fn local_client_source_publication_case(
  race : Bool,
  cancel_before_start~ : Bool = false,
  delivery_handoff~ : Bool = false,
  original_normalization~ : Bool = false,
  source_completion~ : Bool = false,
  multiple_results~ : Bool = false,
  multiple_sources~ : Bool = false,
  equal_sources~ : Bool = false,
) -> Unit {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    abort("Native Client Source acceptance requires its actual DuckDB fixture")
  }
  let sqlite = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let library = @duckdb.load_library(library_path).unwrap()
  let name = if delivery_handoff {
    "native-client-source-delivery-process.duckdb"
  } else {
    "native-client-source-" + @env.now().to_string() + ".duckdb"
  }
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let mut database = sqlite
    .open_database(root_path + "/" + name + ".sqlite3", 131072L)
    .unwrap()
  // This is an independently authored test-owned initial row, not production
  // bootstrap or a repair of an adopted Host. No Submission receipt is faked.
  database.begin_immediate().unwrap()
  database.install_client_run_definition_schema(8L).unwrap()
  database.insert("client_run_custody", "issued", b"0").unwrap() |> ignore
  database.insert("client_cancel_custody", "issued", b"0").unwrap() |> ignore
  database.insert("client_submitted_intent_custody", "issued", b"0").unwrap()
  |> ignore
  database.insert("client_submitted_intent_usage", "retained", b"0:0").unwrap()
  |> ignore
  database
  .insert(
    "client_submission_epoch", "authority", b"{\"authentication_key\":\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\",\"observed_at\":0,\"version\":\"actql-native-submission-epoch-custody/0.1\"}",
  )
  .unwrap()
  |> ignore
  database.commit().unwrap()
  let mut journal = @client.open_native_client_run_journal(database, 8).unwrap()
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  let mut authority = @client.open_native_client_epoch_authority(
    database, crypto, 100.0,
  ).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let reference = @client.prepare_native_client_submission_reference(
    authority.issue_epoch(scope, true, 1000.0).unwrap(),
    "original-source-request",
  ).unwrap()
  let environment = @host.admit_client_check_environment(
    resident_effect_source_environment,
    resident_effect_source_bundle_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let selected_result_count = if multiple_results { 3 } else { 1 }
  let acquisition_count = if multiple_sources { 2 } else { 1 }
  let document = if multiple_sources {
    let sources = if equal_sources {
      resident_source_join_document.replace(
        old="\"filter\":\"id > 0\"",
        new="\"filter\":\"id > 2\"",
      )
    } else {
      resident_source_join_document
    }
    sources
    .replace(
      old="\"before_join\":{\"from\":{\"stage\":\"left\",\"result\":\"rows\"}}",
      new="\"earlier\":{\"from\":{\"stage\":\"left\",\"result\":\"rows\"}},\"earlier_alias\":{\"from\":{\"stage\":\"left\",\"result\":\"rows\"}}",
    )
    .replace(old="\"filter\":\"id > 1\"", new="\"filter\":\"id > 2\"")
  } else if multiple_results {
    resident_compute_document.replace(
      old="\"answer\":{\"from\":{\"result\":\"r\",\"stage\":\"compute\"}}",
      new="\"answer\":{\"from\":{\"result\":\"r\",\"stage\":\"compute\"}},\"earlier\":{\"from\":{\"result\":\"r\",\"stage\":\"acquire\"}},\"earlier_alias\":{\"from\":{\"result\":\"r\",\"stage\":\"acquire\"}}",
    )
  } else if original_normalization {
    resident_compute_document.replace(
      old="\"resource\":\"r\"",
      new="\"resource\":\"r\",\"view\":\"v\"",
    )
  } else {
    resident_compute_document
  }
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" + document + ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = @client.prepare_native_client_submitted_program(
    intent,
    environment,
    None,
    [],
    @host.client_standard_effect_computation_limits(),
  ).unwrap()
  guard @client.native_client_submitted_preparation(preparation)
    is @client.Computation(prepared) else {
    fail("Native frontend did not prepare the ordinary Source Program")
  }
  assert_true(@resident.resident_source_compute_shape_supported(prepared))
  let manifests = @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let compilation = @host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @host.client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let compiled = @host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    compiled, "native-client-fixture", "original-source-run", "2026-10-10T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    @client.native_client_submission_request_id(reference),
  ).unwrap()
  let configured = resident_compute_configuration(library, path)
  // Keep the representative execution inside a declared 512 MiB envelope;
  // use the existing task/acquisition quantities without inflating a bound.
  let configuration : @resident.ResidentSourceComputeConfiguration = {
    ..configured,
    source: {
      ..configured.source,
      ledger: {
        ..configured.source.ledger,
        retained_bytes: 536870912L,
        execution_bytes: 536870912L,
      },
    },
  }
  let mut acquisitions = 0
  let mut consumers = 0
  let mut cleanups = 0
  let mut permitted = true
  let mut clock_calls = 0
  let store_name = name + "-publication"
  root.create_directory(store_name).unwrap() |> ignore
  let store_root = root_path + "/" + store_name
  let initial_store = @store.open_store(
    sqlite,
    store_root,
    local_client_publication_cid("native-client-original-store"),
    128L,
    8L,
    1000000L,
  ).unwrap()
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
  let installed = @client.install_native_client_cancellation_publication(
    initial_store, "native-client-fixture", 1000000, 100000, 100,
  ).unwrap()
  journal.bind_installed_publication(request, installed, () => true).unwrap()
  if cancel_before_start {
    guard journal.lookup(request, true) is Ok(@client.Retained(before_start)) else {
      fail("accepted original Run missing")
    }
    let original = journal
      .cancel_operation(
        request,
        "native-client-fixture",
        "before-source-start",
        @client.native_client_run_record_revision(before_start).to_int(),
        () => true,
        installed,
      )
      .unwrap()
    assert_eq(
      @client.native_client_cancellation_action(original),
      @host.AcceptCancellation,
    )
    assert_true(
      @client.open_native_client_source_work(
        journal,
        request,
        prepared,
        compiled,
        definition,
        configuration,
        name,
        () => "2026-10-10T00:00:01.000Z",
        () => true,
        observe=event => {
          match event {
            @resident.AcquisitionEntered => acquisitions += 1
            @resident.ConsumerEntered(_) => consumers += 1
            @resident.CleanupCompleted => cleanups += 1
            _ => ()
          }
          true
        },
      )
      is Err(@client.CancelledBeforeStart),
    )
    assert_eq(acquisitions, 0)
    assert_eq(consumers, 0)
    assert_eq(cleanups, 0)
    assert_eq(initial_store.capacity_usage().unwrap().reserved_bytes, 0L)
    assert_true(initial_store.close().unwrap())
    database.close_checked().unwrap()
    resident_compute_reclaim(root, name)
    return
  }
  if source_completion {
    let key = @host.client_request_scope_cid(request)
    let before = database.read("client_runs", key).unwrap().body
    // Current authorization still precedes audit, start claim and Source I/O.
    assert_true(
      @client.open_native_client_local_source_work(
        journal,
        request,
        prepared,
        compiled,
        definition,
        configuration,
        name,
        () => "2026-10-10T00:00:01.000Z",
        () => false,
        observe=event => {
          match event {
            @resident.AcquisitionEntered => acquisitions += 1
            @resident.ConsumerEntered(_) => consumers += 1
            @resident.CleanupCompleted => cleanups += 1
            _ => ()
          }
          true
        },
      )
      is Err(@client.AuthorizationDenied),
    )
    assert_eq(database.read("client_runs", key).unwrap().body, before)
    assert_eq(acquisitions, 0)
    assert_eq(consumers, 0)
    assert_eq(cleanups, 0)
    assert_eq(initial_store.capacity_usage().unwrap().reserved_bytes, 0L)
  }
  assert_true(initial_store.close().unwrap())
  let current_time = () => {
    clock_calls += 1
    if clock_calls == 1 {
      "2026-10-10T00:00:01.000Z"
    } else {
      "2026-10-10T00:00:02.000Z"
    }
  }
  let current_authorization = () => permitted
  let observe = event => {
    match event {
      @resident.AcquisitionEntered => acquisitions += 1
      @resident.ConsumerEntered(_) => consumers += 1
      @resident.CleanupCompleted => cleanups += 1
      _ => ()
    }
    true
  }
  let acquired_sources = []
  let work = if multiple_sources {
    let inputs = @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      [configuration.source],
    ).unwrap()
    @client.open_native_client_source_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      configuration,
      name,
      current_time,
      current_authorization,
      observe~,
      inputs~,
      authorize_source=source_ref => {
        acquired_sources.push(source_ref)
        permitted && source_ref == configuration.source.source_ref
      },
    ).unwrap()
  } else if original_normalization || source_completion {
    let inputs = @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      [configuration.source],
    ).unwrap()
    @client.open_native_client_local_source_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      configuration,
      name,
      current_time,
      current_authorization,
      observe~,
      inputs~,
      authorize_source=source_ref => {
        acquired_sources.push(source_ref)
        permitted && source_ref == configuration.source.source_ref
      },
    ).unwrap()
  } else {
    @client.open_native_client_source_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      configuration,
      name,
      current_time,
      current_authorization,
      observe~,
    ).unwrap()
  }
  if multiple_sources || original_normalization || source_completion {
    assert_eq(
      acquired_sources,
      Array::make(acquisition_count, configuration.source.source_ref),
    )
  }
  if source_completion {
    let normalization = @host.prepared_client_local_normalization_original(
      prepared,
    ).unwrap()
    assert_true(
      physical_equal(
        normalization,
        @host.issue_prepared_client_local_normalization(prepared).unwrap(),
      ),
    )
    let evidence = @host.prepared_client_local_normalization_evidence(
      prepared, normalization,
    ).unwrap()
    // Existing independently pinned sole-view journal: one original occurrence.
    assert_eq(
      @publication.run_evidence_value_identity(evidence),
      "sha256:ab38441a7255bbf31e4b031ae9281ccf792ac10f673ca3b90d2dea76fa161887",
    )
  }
  if !multiple_sources {
    let original = work
      .publication_invocation(resident_compute_limits(), 1000000, 100000, 100)
      .unwrap()
    let repeated = work
      .publication_invocation(resident_compute_limits(), 1000000, 100000, 100)
      .unwrap()
    assert_eq(clock_calls, 2)
    assert_eq(
      @publication.run_evidence_value_json(original.0),
      @publication.run_evidence_value_json(repeated.0),
    )
    assert_eq(
      @publication.publication_contract_identity(original.3),
      @publication.publication_contract_identity(repeated.3),
    )
    assert_true(
      @publication.admit_completed_source_observation_binding(
        original.0,
        original.1,
        "connector://crm/main/r#v",
        "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
        "sha256:" + "a".repeat(64),
        "sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf",
        1000000,
        100000,
        100,
      )
      is Ok(_),
    )
  }
  permitted = false
  assert_true(
    work.publication_original(resident_compute_limits(), 1000000, 100000, 100)
    is Err(@client.AuthorizationDenied),
  )
  permitted = true
  work.execute_compute_cooperative(None, () => true).unwrap()
  let output = work.prepare_result_export(resident_compute_limits()).unwrap()
  let body = StringBuilder()
  while output.next().unwrap() is Some(chunk) {
    body.write_string(chunk)
  }
  body.write_string(output.finish().unwrap())
  // Static independent expected value/schema/column order for this Program.
  assert_eq(body.to_string(), "[{\"id\":3}]")
  assert_eq(output.result_fields().unwrap(), ["id"])
  assert_eq(output.row_count().unwrap(), 1)
  assert_eq(
    output.result_schema_wire().unwrap(),
    "{\"id\":{\"nullable\":false,\"type\":\"number\"}}",
  )
  let original = work
    .publication_original(resident_compute_limits(), 1000000, 100000, 100)
    .unwrap()
  assert_eq(original.source_evidence.length(), acquisition_count)
  assert_eq(
    original.input_relation_cids.length(),
    if equal_sources {
      1
    } else {
      acquisition_count
    },
  )
  let store = local_client_publication_context(
    work,
    compiled,
    definition,
    request,
    original,
    sqlite,
    store_root,
    value => permitted = value,
    journal,
    race,
    original_normalization=original_normalization || source_completion,
    source_completion~,
    selected_result_count~,
  )
  if !race {
    local_client_read_committed_result(
      store, definition, request, "original-read",
    )
  }
  assert_false(work.close())
  assert_eq(cleanups, 0)
  output.cancel()
  assert_true(work.close())
  if race {
    assert_true(
      work.publication_invocation(
        resident_compute_limits(),
        1000000,
        100000,
        100,
      )
      is Err(@client.NeedsOriginalReconciliation),
    )
  } else {
    assert_true(
      work.publication_invocation(
        resident_compute_limits(),
        1000000,
        100000,
        100,
      )
      is Err(@client.Observation(@resident.Unavailable)),
    )
  }
  assert_true(work.close())
  assert_eq(acquisitions, acquisition_count)
  assert_eq(consumers, 1)
  assert_eq(cleanups, 1)
  let usage = work.usage()
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_transfer_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  // Temporary Compute holds are gone; the Named Result has independent
  // durable retention and can be reread without reopening Source or Compute.
  if race {
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  } else {
    assert_true(store.capacity_usage().unwrap().reserved_bytes > 0L)
  }
  assert_true(store.close().unwrap())
  if multiple_results {
    resident_compute_reclaim(root, name)
  }
  let store = @store.open_store(
    sqlite,
    store_root,
    local_client_publication_cid("native-client-original-store"),
    128L,
    8L,
    1000000L,
  ).unwrap()
  if !race {
    local_client_read_committed_result(
      store, definition, request, "new-read-after-reopen",
    )
    if multiple_results {
      let earlier_rows = if equal_sources {
        "{\"id\":3}\n"
      } else {
        "{\"id\":1}\n{\"id\":2}\n{\"id\":3}\n"
      }
      local_client_read_committed_result(
        store,
        definition,
        request,
        "earlier-after-reopen",
        name="earlier",
        expected=earlier_rows,
      )
      local_client_read_committed_result(
        store,
        definition,
        request,
        "earlier-alias-after-reopen",
        name="earlier_alias",
        expected=earlier_rows,
      )
    }
  }
  if !race {
    guard journal.lookup(request, true)
      is Ok(@client.Retained(original_after_reopen)) else {
      fail("original Run missing after Store reopen")
    }
    let observed = journal
      .cancel_operation(
        request,
        "native-client-fixture",
        "after-store-reopen",
        @client.native_client_run_record_revision(original_after_reopen).to_int(),
        () => true,
        @client.install_native_client_cancellation_publication(
          store, "native-client-fixture", 1000000, 100000, 100,
        ).unwrap(),
      )
      .unwrap()
    assert_eq(
      @client.native_client_cancellation_action(observed),
      @host.AlreadyTerminal,
    )
  }
  if !race {
    // Reopen actual admission custody as well as the Result Store. This is
    // same-process restoration, not the final separate-process CLI acceptance.
    database.close_checked().unwrap()
    database = sqlite
      .open_database(root_path + "/" + name + ".sqlite3", 131072L)
      .unwrap()
    journal = @client.open_native_client_run_journal(database, 8).unwrap()
    authority = @client.open_native_client_epoch_authority(
      database, crypto, 100.0,
    ).unwrap()
    let restored_reference = @client.admit_native_client_submission_reference(
      @client.native_client_submission_reference_wire(reference),
    ).unwrap()
    local_client_read_result_sink(
      journal, authority, restored_reference, store, definition, request, "native-cli-sink-after-reopen",
    )
    assert_eq(acquisitions, acquisition_count)
    assert_eq(consumers, 1)
    assert_eq(cleanups, 1)
  }
  assert_true(store.close().unwrap())
  guard journal.lookup(request, true)
    is Ok(@client.Retained(before_failed_observation)) else {
    fail("original Run missing before closed Store observation")
  }
  let original_revision = @client.native_client_run_record_revision(
    before_failed_observation,
  ).to_int()
  assert_true(
    journal.cancel_operation(
      request,
      "native-client-fixture",
      "closed-store-cancel",
      original_revision,
      () => true,
      @client.install_native_client_cancellation_publication(
        store, "native-client-fixture", 1000000, 100000, 100,
      ).unwrap(),
    )
    is Err(@client.PublicationObservation(@store.Closed)),
  )
  assert_true(
    journal.lookup_cancellation(
      request,
      "native-client-fixture",
      "closed-store-cancel",
      original_revision,
      () => true,
    )
    is Ok(@client.UnresolvedCancellationHistory),
  )
  // Repetition keeps the original Run and cannot acquire/compute again. These
  // facts do not mark an unpublished Run as succeeded or a cancellation done.
  assert_true(
    @client.open_native_client_source_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      configuration,
      name,
      () => "2026-10-10T00:00:03.000Z",
      () => true,
    )
    is Err(@client.NeedsOriginalReconciliation),
  )
  assert_eq(acquisitions, acquisition_count)
  assert_eq(consumers, 1)
  assert_eq(cleanups, 1)
  if delivery_handoff {
    let lookup = (selected_store : @store.Store, attempt_id : String) => {
      selected_store.with_publication_read(read => {
        read.lookup_result_delivery({
          namespace_id: "native-client-fixture",
          authority_scope_cid: scope,
          run_definition_cid: @publication.publication_contract_identity(
            definition,
          ),
          principal_id: "fixture-principal",
          purpose: "inspect",
          result_name: "answer",
          attempt_id,
        })
      })
    }
    let status = lookup(initial_store, "native-cli-sink-after-reopen")
    // The original Store was closed. Reopen its exact adopted file only to
    // collect already-issued reference facts; never create replacement data.
    assert_true(status is Err(@store.Closed))
    let retained_store = @store.open_store(
      sqlite,
      store_root,
      local_client_publication_cid("native-client-original-store"),
      128L,
      8L,
      1000000L,
    ).unwrap()
    let status = lookup(retained_store, "native-cli-sink-after-reopen")
      .unwrap()
      .unwrap()
    for
      (key, value) in [
        (
          "submission",
          @client.native_client_submission_reference_wire(reference),
        ),
        ("scope", scope),
        ("run", @publication.publication_contract_identity(definition)),
        ("attempt", @publication.publication_contract_identity(status.attempt)),
        (
          "record",
          @publication.publication_contract_identity(status.record.unwrap()),
        ),
        (
          "receipt",
          @publication.publication_contract_identity(
            status.host_release_receipt.unwrap(),
          ),
        ),
        ("acquisitions", acquisitions.to_string()),
        ("consumers", consumers.to_string()),
        ("cleanups", cleanups.to_string()),
      ] {
      database
      .insert("test_source_delivery_reference", key, @utf8.encode(value))
      .unwrap()
      |> ignore
    }
    let lost_admissions = Ref(0)
    let lost_authority = @access.install_native_result_access_authority(
      requested => {
        requested.run_definition_cid ==
        @publication.publication_contract_identity(definition) &&
        requested.principal_id == "fixture-principal"
      },
      _ => {
        lost_admissions.val += 1
        Some({
          authorization_context_cid: local_client_publication_cid(
            "lost-open-auth",
          ),
          data_ceiling_cid: local_client_publication_cid("lost-open-ceiling"),
          egress_admission_cid: local_client_publication_cid("lost-open-egress"),
          expires_at: "2099-01-01T00:00:00.000Z",
          max_bytes: 128,
          max_uses: 1,
        })
      },
      _ => true,
    )
    let lost_service = @access.install_native_result_access_service(
      retained_store,
      lost_authority,
      () => "2026-10-10T00:00:09.000Z",
      1000000,
      100000,
      16,
      128,
      3,
    ).unwrap()
    // Durable opening has completed. Its response is deliberately not handed
    // to a reader and no byte is requested. Physical close cannot complete it.
    let lost = journal
      .open_submitted_result(
        authority,
        reference,
        scope,
        () => true,
        1104.0,
        lost_service,
        {
          namespace_id: "native-client-fixture",
          principal_id: "fixture-principal",
          purpose: "inspect",
          result_name: "answer",
          format: "jsonl",
          attempt_id: "native-cli-open-response-lost",
        },
      )
      .unwrap()
    assert_eq(lost_admissions.val, 1)
    lost.close().unwrap()
    let lost_status = lookup(retained_store, "native-cli-open-response-lost")
      .unwrap()
      .unwrap()
    let lost_record = lost_status.record.unwrap()
    let lost_projection = @publication.project_delivery_record(lost_record).unwrap()
    assert_eq(lost_projection.state, "streaming")
    assert_eq(lost_projection.confirmed_byte_count, 0L)
    assert_true(lost_status.host_release_receipt is None)
    for
      (key, value) in [
        (
          "lost_attempt",
          @publication.publication_contract_identity(lost_status.attempt),
        ),
        ("lost_record", @publication.publication_contract_identity(lost_record)),
      ] {
      database
      .insert("test_source_delivery_reference", key, @utf8.encode(value))
      .unwrap()
      |> ignore
    }
    assert_true(retained_store.close().unwrap())
  }
  database.close_checked().unwrap()
  if !multiple_results {
    resident_compute_reclaim(root, name)
  }
}

///|
async test "Native Client original Run reaches actual Source Compute Result export and cleanup" {
  local_client_source_publication_case(false)
}

///|
async test "Native original publication and cancellation cannot both win the same admission fence" {
  local_client_source_publication_case(true)
}

///|
async test "Native installed original Store permits public cancellation before Source start" {
  local_client_source_publication_case(false, cancel_before_start=true)
}

///|
async test "Native Local original explicit-view audit reaches the same Source Result and cleanup owners" {
  local_client_source_publication_case(false, original_normalization=true)
}

///|
async test "Native Local original sole-view completion retains its journal through Source Result and cleanup" {
  local_client_source_publication_case(false, source_completion=true)
}

///|
async test "Native Source publishes early and aliased Named Results in one original Run" {
  local_client_source_publication_case(false, multiple_results=true)
}

///|
async test "Native Local Source Work commits a join and its original input Results together" {
  local_client_source_publication_case(
    false,
    multiple_results=true,
    multiple_sources=true,
  )
}

///|
async test "identical relation contents keep two acquisition receipts and publish one derivation input" {
  local_client_source_publication_case(
    false,
    multiple_results=true,
    multiple_sources=true,
    equal_sources=true,
  )
}
