///|
// Only this test owns these finite fixture limits. The real component, domains,
// Read claim, SQL phase exchanges and constructor callbacks remain production.
priv struct JournalMetadataOriginalReadFixture {
  host : @arena.InstalledArenaHost
  read_domain : @arena.InstalledArenaDomain
  sqlite_domain : @arena.InstalledArenaDomain
  read : @arena.InstalledArenaOriginalRead
  pair : @arena.InstalledArenaLocalHostResources
  original : NativeLocalJournalOriginalResources
  database : Ref[@sqlite.Database?]
  journal : Ref[NativeClientRunJournal?]
}

///|
suberror JournalMetadataFixtureDomainFailure {
  JournalMetadataFixtureDomainFailure(
    String,
    @bootstrap.NativeBackedExecutionIssue,
  )
}

///|
impl Show for JournalMetadataFixtureDomainFailure with fn output(self, logger) {
  let JournalMetadataFixtureDomainFailure(stage, issue) = self
  logger.write_string("Journal metadata fixture ")
  logger.write_string(stage)
  logger.write_string(" domain pending: ")
  logger.write_string(@debug.to_string(issue))
}

///|
fn journal_metadata_original_read_fixture(
  retained_limit~ : Int64 = 4194304L,
  journal_name~ : String = "journal-metadata-original-read",
) -> JournalMetadataOriginalReadFixture raise {
  let fixture = journal_metadata_original_read_resources(retained_limit)
  fixture.original
  .stage(@arena.HostSqlite, fn() {
    let library = fixture.host
      .borrow_local_host_sqlite(fixture.pair)
      .map_err(issue => OriginalResources(issue))
      .unwrap()
    // Cases that construct more than one owner share the process root but
    // initialize the Journal's genesis separately for each original.
    let path = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap() +
      "/" +
      journal_name +
      ".sqlite3"
    match library.open_database_with_custody(path, 2097152L) {
      Ok(value) => fixture.database.val = Some(value)
      Err(failure) => {
        failure.retry_cleanup().unwrap()
        return Err(CustodyLost)
      }
    }
    let db = fixture.database.val.unwrap()
    initialize_native_client_run_journal(db)
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    .unwrap()
    fixture.journal.val = Some(
      open_native_client_run_journal(db, 256)
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .unwrap(),
    )
    Ok(())
  })
  .unwrap()
  fixture
}

///|
fn journal_metadata_original_read_resources(
  retained_limit : Int64,
  shared_wal_bytes~ : Int64 = 0L,
  workspace~ : Int64 = 1048576L,
  read_execution_limit~ : Int64 = 67108864L,
) -> JournalMetadataOriginalReadFixture raise {
  let mib = 1048576L
  let arena_bytes = 256L * mib
  let host = @arena.prepare_installed_arena_host(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    1L,
    arena_bytes,
    {
      planning_work: 4096,
      attempts: 2048,
      holdings: 1024,
      transfer_bytes: 32L * mib,
      retained_bytes: 0L,
      execution_bytes: arena_bytes + shared_wal_bytes,
    },
    65536L,
    journal_shared_wal_bytes=shared_wal_bytes,
  ).unwrap()
  host.acquire().unwrap()
  let backing = host.borrow_backing().unwrap()
  host.enter_backing_borrow_scope(backing).unwrap()
  let read_domain = match
    host
    .prepare_domain_in_process(backing, 128L * mib, {
      planning_work: 1024,
      attempts: 512,
      holdings: 256,
      transfer_bytes: 16L * mib,
      retained_bytes: retained_limit,
      execution_bytes: read_execution_limit,
    })
    .unwrap() {
    @arena.PreparedDomain(value) => value
    @arena.PendingDomain(_, issue) =>
      raise JournalMetadataFixtureDomainFailure("Read", issue)
  }
  host.transfer_domain(read_domain).unwrap()
  let sqlite_domain = match
    host
    .prepare_domain_in_process(backing, 32L * mib, {
      planning_work: 16,
      attempts: 8,
      holdings: 4,
      transfer_bytes: 4L * mib,
      retained_bytes: 0L,
      execution_bytes: 16L * mib,
    })
    .unwrap() {
    @arena.PreparedDomain(value) => value
    @arena.PendingDomain(_, issue) =>
      raise JournalMetadataFixtureDomainFailure("SQLite", issue)
  }
  host.transfer_domain(sqlite_domain).unwrap()
  host.leave_backing_borrow_scope(backing).unwrap()
  host.return_backing_borrow(backing).unwrap()
  host.prepare_domain_read(read_domain).unwrap()
  host.prepare_domain_read(sqlite_domain).unwrap()
  let read = match
    host
    .prepare_domain_original_read(read_domain, {
      bootstrap_retained: 65536L,
      bootstrap_execution: 65536L,
      workspace_execution: workspace,
      read_retained: 65536L,
      read_execution: workspace,
    })
    .unwrap() {
    @arena.ReadyOriginalRead(value) => value
    @arena.PendingOriginalRead(_, _) => fail("metadata original Read pending")
  }
  let component = @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT").unwrap()
  let sqlite = match
    host
    .prepare_sqlite_library(sqlite_domain, component, 8L * mib, 256)
    .unwrap() {
    @arena.ReadySqlite(value) => value
    @arena.PendingSqlite(_, _) =>
      fail("metadata selected SQLite component pending")
  }
  let pair = host.bind_local_host_resources(read, sqlite).unwrap()
  host.prepare_local_host_read_consumer(pair, 65536L, workspace).unwrap()
  |> ignore
  let original = native_local_journal_original_resources(host, pair, read, 0L)
  let database : Ref[@sqlite.Database?] = Ref(None)
  let journal : Ref[NativeClientRunJournal?] = Ref(None)
  { host, read_domain, sqlite_domain, read, pair, original, database, journal, }
}

///|
// Fixture input is issued once by the real checked owner before entering the
// measured Read. No legacy Database, raw Plan factory or admission stub is used.
fn journal_metadata_original_row(ordinal : Int32) -> (String, Bytes) {
  let suffix = ordinal.to_string()
  let (request, prepared, compiled, definition) = journal_test_run(
    "metadata-request-" + ordinal.to_string(),
    "metadata-run-" + ordinal.to_string(),
    scope="sha256:" + "0".repeat(64 - suffix.length()) + suffix,
  )
  let plan = capture_native_run_plan_original(prepared, compiled, definition).unwrap()
  let observation = capture_native_run_observation_originals(
    compiled, definition,
  ).unwrap()
  let record : NativeClientRunRecord = {
    request,
    definition,
    dispatch_reserved: false,
    physical_start_claimed: false,
    cancellation_head: None,
    publication_binding: None,
    publication_policy_originals: None,
    effect_material_originals: None,
    task_materials_cid: None,
    source_progress: None,
    debug_park: None,
    local_run_policy_originals: None,
    run_observation_originals: Some(
      native_run_observation_originals_wire(
        @host.bind_client_run_observation_plan(
          observation,
          plan.original,
          definition,
          @host.client_request_program_cid(request),
        ).unwrap(),
      ).unwrap(),
    ),
    observation_original: None,
    revision: 0L,
    checkpoint: None,
    checkpoint_companion: false,
  }
  (@host.client_request_scope_cid(request), run_record_body(record).unwrap())
}

///|
fn JournalMetadataOriginalReadFixture::queries(
  self : Self,
) -> NativeLocalJournalReadQueries {
  {
    original: self.original,
    database: self.database.val.unwrap(),
    crypto: None,
    stamp_original: None,
    write_host: None,
    publication_read: @publication_store.standalone_publication_read_entry(),
    stamped_write: None,
    failure: None,
    optional_placement: false,
    invalidate_snapshot: _ => (),
  }
}

///|
fn journal_metadata_decode_original(
  fixture : JournalMetadataOriginalReadFixture,
  key : String,
) -> Result[NativeClientRunRecord, NativeLocalAdoptionIssue] {
  fixture.original.stage(@arena.HostRead, fn() {
    // A new router for each decode must not reset the original Read's retained
    // output. The SQL query leaves/reenters the SAME bound physical pair.
    let queries = fixture.queries()
    let reads = queries.access()
    let decoded : Result[NativeClientRunRecord, NativeLocalAdoptionIssue] = match
      read_client_journal_value(reads.database, "client_runs", key, Some(reads)) {
      Err(issue) => Err(NativeLocalAdoptionIssue::Physical(issue))
      Ok(row) =>
        fixture.journal.val
        .unwrap()
        .admit_retained_record(key, row, reads=Some(reads))
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    }
    match queries.failure {
      Some(primary) => Err(primary)
      None => decoded
    }
  })
}

///|
test "pre-placement capacity refusal keeps the same Host and Journal available for the next SELECT and close" {
  let limit = 4194304L
  let fixture = journal_metadata_original_read_fixture(retained_limit=limit)
  let (key, body) = journal_metadata_original_row(0)
  fixture.original
  .stage(@arena.HostSqlite, fn() {
    fixture.database.val
    .unwrap()
    .insert_with_body_extent("client_runs", key, body, body.length().to_int64())
    .map(_ => ())
    .map_err(issue => Physical(issue))
  })
  .unwrap()
  let retained = fixture.original.metadata_retained()
  let refused = fixture.original.stage(@arena.HostRead, fn() {
    fixture.host
    .prepare_domain_original_read_construction(
      fixture.read,
      limit,
      0L,
      1L,
      optional_limit=true,
    )
    .map_err(issue => {
      NativeLocalAdoptionIssue::OriginalResources(@arena.Read(issue))
    })
  })
  assert_true(
    refused
    is Err(
      OriginalResources(
        @arena.Read(
          @arena.Domain(
            @bootstrap.Accounting(
              @resources.Resource(@resources.RetentionLimit),
            ),
          ),
        ),
      ),
    ),
  )
  let (funded, problem) = fixture.original
    .stage(@arena.HostRead, fn() {
      let queries = fixture.queries()
      let funded = queries.reserve_metadata_construction(
        limit,
        0L,
        1L,
        optional_limit=true,
        retain_output=false,
      )
      Ok((funded, queries.failure))
    })
    .unwrap()
  assert_true(funded is Ok(false))
  assert_true(problem is None)
  assert_eq(fixture.original.metadata_retained(), retained)
  assert_true(physical_equal(fixture.original.read, fixture.read))
  // The original router leaves for the SQLite SELECT and re-enters this
  // consumer. No replacement Read, database, or submission is involved.
  assert_true(
    journal_metadata_decode_original(fixture, key) is Ok(record) &&
    @host.client_request_scope_cid(record.request) == key,
  )
  account_original_read_close_fixture(fixture)
}

///|
test "Journal metadata retains multiple decoded originals on one real Read through refusal and retirement" {
  let fixture = journal_metadata_original_read_fixture()
  let held : Ref[Array[NativeClientRunRecord]] = Ref([])
  let mut previous = 0L
  let mut refused = false
  for ordinal in 0..<128 {
    let (key, body) = journal_metadata_original_row(ordinal)
    fixture.original
    .stage(@arena.HostSqlite, fn() {
      fixture.database.val
      .unwrap()
      .insert_with_body_extent(
        "client_runs",
        key,
        body,
        body.length().to_int64(),
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    })
    .unwrap()
    match journal_metadata_decode_original(fixture, key) {
      Ok(record) => {
        assert_true(fixture.original.metadata_retained() > previous)
        previous = fixture.original.metadata_retained()
        assert_eq(@host.client_request_scope_cid(record.request), key)
        assert_true(record.observation_original is Some(_))
        held.val.push(record)
        assert_true(physical_equal(fixture.original.read, fixture.read))
        fixture.host
        .require_local_host_consuming_read_current(fixture.pair, fixture.read)
        .unwrap()
      }
      Err(
        OriginalResources(
          @arena.Read(
            @arena.Domain(
              @bootstrap.Accounting(
                @resources.Resource(@resources.RetentionLimit),
              ),
            ),
          ),
        ),
      ) => {
        assert_true(held.val.length() >= 2)
        // Earlier callbacks in this refused decode may already have returned
        // live partials. They are not refunded or exposed as a completed row.
        assert_true(fixture.original.metadata_retained() >= previous)
        refused = true
        break
      }
      Err(_) =>
        fail(
          "metadata decode failed before the actual original capacity refusal",
        )
    }
  }
  assert_true(refused)
  assert_true(
    fixture.host.require_local_host_consuming_read_current(
      fixture.pair,
      fixture.read,
    )
    is Err(_),
  )
  // Real aliases still belong to this Read after the refused constructor.
  assert_true(fixture.host.close_domain_original_read(fixture.read) is Err(_))
  held.val = []
  fixture.journal.val = None
  fixture.original
  .stage(
    @arena.HostSqlite,
    fn() {
      fixture.database.val
      .unwrap()
      .close_checked()
      .map_err(issue => Physical(issue))
    },
    cleanup=true,
  )
  .unwrap()
  fixture.database.val = None
  fixture.host.close_local_host_resources(fixture.pair).unwrap()
  fixture.host.close_domain_after_owner_ack(fixture.sqlite_domain).unwrap()
  fixture.host.close_domain_after_owner_ack(fixture.read_domain).unwrap()
  fixture.host.try_close().unwrap()
}

///|
fn effect_route_original_read_quote_case(
  one_short : Bool,
  signing~ : Bool = false,
) -> Unit raise {
  let limit = 4194304L // Existing fixture default, not a product allowance.
  let initial = 65536L + 65536L // Original bootstrap + initial Read consumer.
  // Routing includes the retained invalidator and the scoped placement mode.
  // Initial signing adds 24H/64R/32W within the same Read.
  let signing_controls = if signing { 24L * 16L + (64L + 32L) * 8L } else { 0L }
  let controls = effect_journal_route_control_cost + signing_controls
  let fixture = journal_metadata_original_read_fixture(retained_limit=limit)
  // The absolute construction entrance adds the original 65536-byte consumer
  // to metadata; its same ledger also retains the 65536-byte bootstrap. Reserve
  // the remaining prefix on this Owner before recording it. No payload is copied.
  let previous = limit - initial - controls + (if one_short { 1L } else { 0L })
  fixture.original
  .stage(@arena.HostRead, fn() {
    fixture.host
    .prepare_domain_original_read_construction(
      fixture.read,
      previous,
      previous,
      controls,
    )
    .map_err(issue => OriginalResources(@arena.Read(issue)))
  })
  .unwrap()
  fixture.original.host_metadata_retained = previous
  let result = fixture.original.stage(@arena.HostRead, fn() {
    if signing {
      fixture.original.retain_initial_signing_journal_controls()
    } else {
      fixture.original.retain_effect_journal_route_controls()
    }
  })
  if one_short {
    assert_true(result is Err(OriginalResources(_)))
    assert_eq(fixture.original.metadata_retained(), previous)
  } else {
    result.unwrap()
    assert_eq(fixture.original.metadata_retained(), limit - initial)
    assert_true(physical_equal(fixture.original.read, fixture.read))
    // Outside the actual entered phase, another route cannot allocate.
    assert_true(
      fixture.original.retain_effect_journal_route_controls()
      is Err(OriginalResourceScopePending),
    )
    assert_eq(fixture.original.metadata_retained(), limit - initial)
  }
  // Actual original cleanup, after all route aliases are gone. No synthetic
  // physical ACK or allowance refund is made by the metadata admission.
  account_original_read_close_fixture(fixture)
}

///|
test "Effect Journal routing controls fit the exact same real Read retained boundary" {
  effect_route_original_read_quote_case(false)
}

///|
test "Effect Journal routing one short refuses before retained controls change" {
  effect_route_original_read_quote_case(true)
}

///|
test "Initial signing Journal routing fits the exact same real Read retained boundary" {
  effect_route_original_read_quote_case(false, signing=true)
}

///|
test "Initial signing Journal routing one short refuses before retained controls change" {
  effect_route_original_read_quote_case(true, signing=true)
}

///|
fn native_model_http_configuration_original_read_refusal(
  one_short : Bool,
) -> Unit raise {
  let name = if one_short {
    "model-http-config-one-short"
  } else {
    "model-http-config-foreign"
  }
  let setting = name + ".json"
  let provider = name + ".provider.json"
  let selected_credential = name + ".bearer"
  let revision = name + ".revision.json"
  let contract = name + ".contract.json"
  let response = name + ".response.json"
  let profile_cid = "sha256:" + "0".repeat(64)
  let revision_body = b"{\"revision\":1}"
  let contract_body = b"{\"contract\":1}"
  let revision_cid = "sha256:" + @sha.hex(revision_body)
  let contract_cid = "sha256:" + @sha.hex(contract_body)
  let body = if one_short {
    b"["
  } else {
    @utf8.encode(
      "{\"version\":\"actql-config/0.1\",\"native\":{\"preparation_credential\":{\"credential_file\":\"" +
      selected_credential +
      "\",\"provider_file\":\"" +
      provider +
      "\"}}}",
    )
  }
  let provider_body = @utf8.encode(
    "{\"adapter_kind\":\"portable-http\",\"api_mode\":\"chat-completions\",\"configuration_contract_cid\":\"" +
    contract_cid +
    "\",\"credential_ref\":\"file:some-other.bearer\",\"endpoint\":\"https://models.example/v1/chat/completions\",\"installation_revision_cid\":\"" +
    revision_cid +
    "\",\"model_id\":\"deployed-model\",\"provider_id\":\"model-test\",\"response_profile_cid\":\"" +
    profile_cid +
    "\",\"selector\":\"authored-alias\"}",
  )
  let root = @filesystem.open_private_root(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap(),
  ).unwrap()
  let files = [setting, provider, revision, contract, response]
  for i, contents in [body, provider_body, revision_body, contract_body, b"{}"] {
    let writer = root
      .create_writer(name + ".stage-" + i.to_string(), 1024L)
      .unwrap()
    writer.append(contents).unwrap()
    writer.seal(files[i]).unwrap() |> ignore
  }
  root.close().unwrap()
  let host = policy_host_fixture(name, files~)
  let crypto = host.epoch.crypto
  let fixture = journal_metadata_original_read_fixture()
  // Initial bootstrap and Read consumer each retain 65536 on this ledger.
  // The setting retains three headers, two references and at most the input
  // length in UTF16 units for its two selected names.
  let cost = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 2L,
    scalar_words: 0L,
    owned_utf16_units: Int32::min(256, body.length()).to_int64(),
    owned_wire_bytes: 0L,
  }).unwrap()
  let prefix = if one_short { 4194304L - 2L * 65536L - cost + 1L } else { 0L }
  let capture = prepare_native_local_journal_capture_with_original_resources(
    host.session,
    fixture.host,
    fixture.pair,
    fixture.read,
    crypto,
    100.0,
    8,
    8388608L,
    metadata_retained=prefix,
  )
  capture.opening = JournalAcquired(host)
  capture.read_operation = capture.read_operation.try_enter().unwrap()
  capture.read_material = Some(host.adopted_current_material().unwrap())
  let original = capture.original_resources.unwrap()
  let limits : @environment.Limits = {
    max_bytes: 8192,
    max_nodes: 128,
    max_depth: 8,
    max_members: 16,
  }
  if !one_short {
    assert_true(
      @model.read_portable_model_http_chat_file_route(
        provider_body, "model-test", revision_cid, contract_cid, profile_cid, "some-other.bearer",
        limits,
      )
      is Some(_),
    )
  }
  let refused = original
    .stage(@arena.HostRead, fn() {
      if one_short {
        fixture.host
        .prepare_domain_original_read_construction(
          fixture.read,
          prefix,
          prefix,
          16L,
        )
        .map_err(issue => OriginalResources(@arena.Read(issue)))
        .unwrap()
      }
      let result = capture.read_model_http_configuration_in_original_read(
        {
          setting,
          installation_revision: revision,
          configuration_contract: contract,
          response_profile: response,
        },
        "model-test",
        profile_cid,
        {
          bodies: limits,
          contracts: { max_nodes: 8, max_depth: 4, max_text_bytes: 128, },
          max_work: 65536,
        },
      )
      // Parsing this admitted malformed file would refuse its shape. The
      // earlier actual Ledger refusal leaves the previous retained prefix.
      Ok(
        if one_short {
          result is Err(Original(OriginalResources(_)))
        } else {
          // A later parser refusal with the same public issue would already
          // have retained the Provider wire and defaults construction.
          result is Err(Original(CustodyLost)) &&
          original.metadata_retained() == cost
        },
      )
    })
    .unwrap()
  assert_true(refused)
  if one_short {
    assert_eq(original.metadata_retained(), prefix)
  }
  assert_true(
    host.database.scan_after("client_local_installation_originals", "")
    is Err(@sqlite.NotFound),
  )
  capture.opening = JournalNotAttempted
  capture.read_material = None
  host.close().unwrap()
  crypto.close_checked().unwrap()
  account_original_read_close_fixture(fixture)
}

///|
test "Native Model configuration refuses the original Read one short before parsing its setting" {
  native_model_http_configuration_original_read_refusal(true)
}

///|
test "Native Model configuration refuses a foreign credential in the adopted original Read" {
  native_model_http_configuration_original_read_refusal(false)
}

///|
test "Native Model credential adoption and lookup use the original scoped SQLite and Read phases" {
  let name = "model-http-scoped-installation"
  let (installed, file, provider, selection) = local_installation_fixture(name)
  let config_files = installed.session.settings.files.map(selected => {
    selected.name
  })
  let input = {
    ..adoption_capture_test_input(name),
    configuration_files: config_files,
  }
  installed.close().unwrap()
  let crypto = installed.epoch.crypto
  let fixture = journal_metadata_original_read_fixture()
  let adoption = fixture.original
    .stage(@arena.HostRead, fn() {
      let original = match
        prepare_native_local_existing_adoption_capture_in_current_read_context(
          input, crypto, 256,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        original
        .open(
          construction=Some(value => {
            fixture.original.prepare_account_construction(value)
          }),
        )
        .issue() {
        None => Ok(original)
        Some(AdoptionOriginal(issue)) => Err(issue)
        Some(_) => Err(CustodyLost)
      }
    })
    .unwrap()
  let capture = adoption
    .capture_journal_with_original_resources(
      fixture.host,
      fixture.pair,
      fixture.read,
      100.0,
      8,
      8388608L,
      metadata_retained=fixture.original.metadata_retained(),
    )
    .unwrap()
  let adopted = native_scoped_model_credential(
    capture,
    file.name,
    provider.name,
    selection,
    adopt=true,
  )
  let restored = native_scoped_model_credential(
    capture,
    file.name,
    provider.name,
    selection,
    adopt=false,
  )
  assert_eq(restored, adopted)
  assert_true(adoption.close().issue() is None)
  assert_true(capture.descriptor_cleanup_acknowledged())
  assert_true(crypto.close_checked() is Ok(_))
  account_original_read_close_fixture(fixture)
}

///|
fn native_scoped_model_credential(
  capture : NativeLocalJournalCapture,
  setting : String,
  provider : String,
  selection : NativeLocalPreparationInstallationSelection,
  adopt~ : Bool,
) -> Bytes raise {
  let stage = Ref("open scoped journal")
  let written = Ref(false)
  let original = capture.original_resources.unwrap()
  let foreign = local_runtime_empty(None)
  foreign.ready = true
  let without_model = local_runtime_empty(
    Some((original.host, original.read)),
    original_resources=Some(original.pair),
  )
  without_model.ready = true
  let result = capture.with_original_read(host => {
    // A live Read alone cannot load from another Runtime or substitute a
    // system library for an unselected optional member.
    stage.val = "refuse the foreign Runtime and the unselected Model HTTP library"
    guard capture.require_model_http_runtime_in_original_read(foreign)
      is Err(ForeignOriginal) &&
      capture.require_model_http_runtime_in_original_read(without_model)
      is Err(Library(Unavailable)) &&
      foreign.model_http_load is None &&
      without_model.model_http_load is None else {
      return Err(NativeLocalAdoptionIssue::CustodyLost)
    }
    stage.val = "observe current adoption"
    capture.with_current_adoption_material_in_original_read(
      (current, _, operations) => {
        stage.val = "select adopted files"
        guard physical_equal(host, current) &&
          current.session.settings.files
          .iter()
          .find_first(value => value.name == setting)
          is Some(adopted_setting) &&
          current.session.settings.files
          .iter()
          .find_first(value => value.name == provider)
          is Some(adopted_provider) else {
          return Err(CustodyLost)
        }
        stage.val = "confirm direct SQL refusal"
        guard current.database.read(
            "client_local_installation_originals", setting,
          )
          is Err(_) else {
          return Err(CustodyLost)
        }
        stage.val = "verify original custody before lookup"
        let expected = if adopt { b"0" } else { b"1" }
        guard (operations.reads.read)(
            "client_local_installation_custody", "issued",
          )
          is Ok(witness) &&
          witness.body == expected &&
          witness.revision == (if adopt { 0L } else { 1L }) else {
          return Err(CustodyLost)
        }
        stage.val = "enter scoped installation transaction"
        current.journal
        .transaction_with_reads(
          () => {
            stage.val = "adopt or restore original credential"
            current.installation_original_locked(
              adopted_setting,
              adopted_provider,
              selection,
              adopt,
              () => {
                capture.check_original_read_lifetime().map_err(_ => CustodyLost)
              },
              capture=Some(capture),
              operations~,
            )
          },
          reads=Some(operations.reads),
        )
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        .bind(projected => {
          stage.val = "export original projection"
          projected.export_original().map_err(issue => Filesystem(issue))
        })
      },
      installation_written=if adopt { Some(written) } else { None },
    )
  })
  assert_eq(written.val, adopt)
  match result {
    Ok(Ok(value)) => value
    Ok(Err(Journal(CustodyLost))) => fail(stage.val + " refused custody")
    Ok(Err(Journal(Physical(_)))) => fail(stage.val + " refused SQLite")
    Ok(Err(Journal(issue))) if issue.requires_transaction_reconciliation() =>
      fail(stage.val + " lost transaction certainty")
    Ok(Err(Filesystem(_))) => fail(stage.val + " refused filesystem")
    Ok(Err(_)) => fail(stage.val + " refused observation")
    Err(Physical(_) | DatabasePending(_, Physical(_))) =>
      fail(stage.val + " refused original SQLite")
    Err(Filesystem(_) | DatabasePending(_, Filesystem(_))) =>
      fail(stage.val + " refused original filesystem")
    Err(OriginalResources(_)) => fail(stage.val + " refused original resources")
    Err(_) => fail(stage.val + " refused original Read")
  }
}

///|
fn native_business_journal_loan_case(
  name : String,
  bind : Bool,
  check_scope_reuse~ : Bool = false,
  record_waiting_stop~ : Bool = false,
  return_content_journal~ : Bool = false,
  repeat_metadata_reads~ : Bool = false,
) -> Unit raise {
  let fixture = journal_metadata_original_read_fixture()
  let arena = fixture.host
  let backing = arena.borrow_backing().unwrap()
  arena.enter_backing_borrow_scope(backing).unwrap()
  let domain = match
    arena
    .prepare_domain_in_process(backing, 32L * 1048576L, {
      planning_work: 32,
      attempts: 16,
      holdings: 8,
      transfer_bytes: 1048576L,
      retained_bytes: 1048576L,
      execution_bytes: 16L * 1048576L,
    })
    .unwrap() {
    @arena.PreparedDomain(value) => value
    @arena.PendingDomain(_, issue) =>
      raise JournalMetadataFixtureDomainFailure("business", issue)
  }
  arena.transfer_domain(domain).unwrap()
  arena.leave_backing_borrow_scope(backing).unwrap()
  arena.return_backing_borrow(backing).unwrap()
  arena.prepare_domain_read(domain).unwrap()
  let execution = match
    arena.prepare_domain_retained_execution(domain).unwrap() {
    @arena.ReadyRetainedExecution(value) => value
    @arena.PendingRetainedExecution(_, _) => fail("business execution pending")
  }
  let (installed, _, _, _) = local_installation_fixture(name)
  let input = {
    ..adoption_capture_test_input(name),
    configuration_files: installed.session.settings.files.map(file => file.name),
  }
  let crypto = installed.epoch.crypto
  installed.close().unwrap()
  let adoption = fixture.original
    .stage(@arena.HostRead, fn() {
      prepare_native_local_existing_adoption_capture_in_current_read_context(
        input, crypto, 256,
      ).bind(adoption => {
        match
          adoption
          .open(
            construction=Some(value => {
              fixture.original.prepare_account_construction(value)
            }),
          )
          .issue() {
          None => Ok(adoption)
          Some(AdoptionOriginal(issue)) => Err(issue)
          Some(_) => Err(CustodyLost)
        }
      })
    })
    .unwrap()
  let capture = adoption
    .capture_journal_with_original_resources(
      arena,
      fixture.pair,
      fixture.read,
      100.0,
      8,
      8388608L,
      metadata_retained=fixture.original.metadata_retained(),
    )
    .unwrap()
  let runtime = local_runtime_empty(None)
  runtime.ready = true
  let library = arena.borrow_local_host_sqlite(fixture.pair).unwrap()
  let operation = prepare_native_local_original_store_operation(
    capture,
    runtime,
    ScopedLibrary(library),
    execution~,
  ).unwrap()
  let scoped_material = Ref(None)
  assert_true(operation.begin_captured_journal_read() is Err(_))
  let check = fn(host : NativeLocalHostConnection) raise {
    host.packaged_runtime = Some({
      current: runtime,
      installed_assets: (
        @host.client_local_product_assets(),
        native_values_work_test_installed_contracts(),
      ),
      files: [],
      pair: None,
      principal: "operator",
      connection: "cli",
      scope: "",
    })
    operation.activate().unwrap()
    let bridge = operation.sqlite_original().unwrap()
    let combined = operation.combined_journal_original().unwrap()
    let (database, _, _, clocks) = combined
    assert_true(physical_equal(database, host.database))
    assert_true(physical_equal(clocks, host.publication_clocks))
    let read_adoption = () => {
      capture.with_original_journal_queries((_, queries) => {
        let read = queries.access().read
        read("client_local_adoption", "adoption").map_err(issue => {
          Physical(issue)
        })
      })
    }
    assert_true(read_adoption() is Ok(_))
    assert_false(operation.pending_scope().unwrap())
    assert_true(
      operation.begin_captured_journal_read()
      is Err(StoreOperationForeignOriginal),
    )
    if !bind {
      assert_true(
        @publication_store.open_original_local_store_with_custody(
          @publication_store.CombinedJournal(combined),
          Some(bridge),
          @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap() +
          "/store",
          "sha256:" + "1".repeat(64),
          -1L,
          8L,
          4096L,
        )
        is Err(RefusedBeforeAcquisition(InvalidConfiguration)),
      )
      assert_false(database.matches_original_store_operation(bridge))
      assert_true(read_adoption() is Ok(_))
      return
    }
    // The combined Store associates this exact live bridge before lending
    // the already opened Journal again.
    bridge.enter_store().unwrap()
    database.bind_original_store_operation(bridge).unwrap()
    bridge.leave_store().unwrap()
    assert_true(
      database.read("client_local_adoption", "adoption")
      is Err(@sqlite.OperationRoutingBefore(_)),
    )
    let loaded = read_adoption().unwrap()
    if repeat_metadata_reads {
      let original = capture.original_resources.unwrap()
      let coheld = original.metadata_retained()
      let read = original.metadata_read.unwrap()
      // A Store routed on the same Host does not own an independent audit.
      assert_eq(operation.receiver.route(Some(library), 0), 0)
      assert_true(operation.receiver.store_read_is_active(original))
      original.metadata_read = None
      defer {
        original.metadata_read = Some(read)
      }
      for _ in 0..<128 {
        let audit = original.lend_metadata()
        assert_true(original.use_metadata(audit))
        original.retain_metadata_total(coheld + 4096L)
        original.finish_metadata_read(
          audit,
          Operation,
          retain_installation=false,
        )
        assert_eq(original.metadata_retained(), coheld)
      }
      assert_eq(operation.receiver.route(Some(library), 3), 0)
      original.metadata_read = Some(read)
      assert_model_run_observation_loan(capture, name)
    }
    assert_false(operation.pending_scope().unwrap())
    operation.begin_captured_journal_read().unwrap() |> ignore
    assert_true(operation.begin_captured_journal_read() is Err(_))
    assert_eq(read_adoption().unwrap().body, loaded.body)
    let model_observations = Ref(0)
    let observe_model = () => {
      operation.observe_original_model_status(
        current => {
          guard physical_equal(current, capture) else {
            return Err(StoreOperationForeignOriginal)
          }
          model_observations.val += 1
          read_adoption()
          .map(row => row.body)
          .map_err(issue => StoreOperationCapture(issue))
        },
        issue => issue,
      )
    }
    assert_true(operation.pending_scope().unwrap())
    assert_true(observe_model() is Err(StoreOperationUnavailable))
    assert_eq(model_observations.val, 0)
    operation.finish_captured_journal_read().unwrap()
    assert_false(operation.pending_scope().unwrap())
    assert_true(operation.finish_captured_journal_read() is Err(_))
    capture.check_current_in_original_read().unwrap()
    assert_true(
      database.read("client_local_adoption", "adoption")
      is Err(@sqlite.OperationRoutingBefore(_)),
    )
    assert_true(
      arena.observe_domain_retained_execution_scope(execution)
      is Ok(@resources.RetainedReadUnentered),
    )
    operation.enter_business_from_original_read().unwrap()
    defer (if operation.receiver.borrowed_read {
      operation.return_business_to_original_read() |> ignore
    })
    let write_on_original = () => {
      operation.with_publisher_journal_entries(
        (_, _) => Err(SelectionMismatch),
        (host, operations, _) => {
          host.journal
          .transaction_with_reads(() => Ok(()), reads=Some(operations.reads))
          .map_err(issue => Journal(issue))
        },
      )
    }
    operation.with_original_file_delivery_read(write_on_original).unwrap()
    assert_false(bridge.pending_scope().unwrap())
    assert_true(
      arena.observe_domain_retained_execution_scope(execution)
      is Ok(@resources.RetainedReadEntered),
    )
    assert_eq(observe_model().unwrap(), loaded.body)
    assert_true(
      arena.observe_domain_retained_execution_scope(execution)
      is Ok(@resources.RetainedReadEntered),
    )
    assert_true(
      operation.with_original_file_delivery_read(fn() -> Result[
        Unit,
        NativeLocalPublisherBindingIssue,
      ] {
        write_on_original().bind(_ => Err(AuthorizationDenied))
      })
      is Err(Delivery(AuthorizationDenied)),
    )
    assert_true(
      arena.observe_domain_retained_execution_scope(execution)
      is Ok(@resources.RetainedReadEntered),
    )
    if repeat_metadata_reads {
      let original = capture.original_resources.unwrap()
      let run_metadata = original.metadata_read.unwrap()
      let coheld = original.metadata_retained()
      operation.receiver.source_control = Some({
        key: {
          namespace_id: "fixture",
          scope: "scope",
          definition_cid: "definition",
        },
        publication_store: None,
        cancel: None,
        return_physical: None,
        reading: false,
        stop_requested: false,
      })
      for index in 0..<128 {
        let observed = operation.with_original_source_control_read(current => {
          guard physical_equal(current, capture) &&
            current.fund_saved_result_read_metadata(4096L, 4096L) &&
            original.metadata_retained() >= coheld + 4096L else {
            return Err(NativeLocalAdoptionIssue::CustodyLost)
          }
          if index % 2 == 0 {
            read_adoption().map(_ => ())
          } else {
            Err(Journal(AuthorizationDenied))
          }
        })
        if index % 2 == 0 {
          assert_true(observed is Ok(Ok(_)))
        } else {
          assert_true(observed is Ok(Err(Journal(AuthorizationDenied))))
        }
        assert_true(
          original.metadata_read is Some(owner) &&
          physical_equal(owner, run_metadata),
        )
        assert_eq(original.metadata_retained(), coheld)
      }
      operation.receiver.source_control = None
    }
    operation.return_business_to_original_read().unwrap()
    assert_eq(observe_model().unwrap(), loaded.body)
    assert_eq(model_observations.val, 2)
    assert_false(operation.pending_scope().unwrap())
    assert_true(
      arena.observe_domain_retained_execution_scope(execution)
      is Ok(@resources.RetainedReadUnentered),
    )
    if check_scope_reuse {
      let result = capture.with_current_adoption_material_in_original_read((
        _,
        material,
        _,
      ) => {
        let read_scope = () => {
          capture.operation_scope(host, material, "operator", "cli")
        }
        let expected = read_scope().unwrap()
        let admitted = host.journal.admitted_adoption
        guard admitted
          is Some(
            @host.Observed(database, account, original, row, (device, inode)),
          ) else {
          return Err(CustodyLost)
        }
        let observe = (row, generation) => {
          host.journal.admitted_adoption = Some(
            @host.Observed(database, account, original, row, generation),
          )
        }
        // The wire record can be held in a different allocation after an audit.
        observe(
          { key: row.key, body: row.body, revision: row.revision, },
          (device, inode),
        )
        defer {
          host.journal.admitted_adoption = admitted
        }
        try {
          let before = native_timing_counter_value(18)
          assert_true(before > 0L)
          assert_eq(read_scope().unwrap(), expected)
          assert_eq(native_timing_counter_value(18), before)
          for
            (changed, generation) in [
              ({ ..row, key: "foreign", }, (device, inode)),
              ({ ..row, body: b"foreign", }, (device, inode)),
              ({ ..row, revision: row.revision + 1L, }, (device, inode)),
              (row, (device, inode ^ 1UL)),
            ] {
            observe(changed, generation)
            let before = native_timing_counter_value(18)
            assert_true(read_scope() is Err(CustodyLost))
            assert_eq(native_timing_counter_value(18), before + 1L)
          }
          scoped_material.val = Some(material)
        } catch {
          error => Ok(Err(error))
        } noraise {
          _ => Ok(Ok(()))
        }
      })
      match result {
        Ok(Ok(_)) => ()
        Ok(Err(error)) => raise error
        Err(_) => fail("Scope reuse fixture could not enter the Journal Read")
      }
    }
  }
  match
    capture.with_original_read(host => {
      try check(host) catch {
        error => Err(error)
      } noraise {
        _ => Ok(())
      }
    }) {
    Ok(Ok(_)) => ()
    Ok(Err(issue)) => raise issue
    Err(InvalidInput) => fail("captured business Journal Read was not admitted")
    Err(CustodyLost) => fail("captured business Journal Read lost custody")
    Err(OriginalResources(_) | OriginalResourceScopePending) =>
      fail("captured business Journal Read failed its physical scope")
    Err(_) => fail("captured business Journal Read did not return")
  }
  let host = capture.original_host().unwrap()
  if scoped_material.val is Some(material) {
    assert_true(capture.read_material is None)
    assert_true(host.journal.admitted_adoption is None)
    assert_true(
      capture.operation_scope(host, material, "operator", "cli")
      is Err(OriginalResourceScopePending),
    )
  }
  let audited = capture.original_resources
    .unwrap()
    .audit_read_stage(host.database, crypto, queries => {
      let reads = queries.access()
      queries.with_original_journal_snapshot(reads, () => {
        local_adoption_row(
          host.database,
          host.adoption_row_body(),
          reads=Some(reads),
        )
      })
    })
  match audited {
    Ok(_) => ()
    Err(CustodyLost) =>
      fail("the original current audit observed a different adoption")
    Err(JournalStepFailed(SqlStep(@sqlite.BeginDeferred, observation), _)) if observation.result
      is Err({ issue: @sqlite.OperationRoutingBefore(_), .. }) =>
      fail("the original current audit attempted SQLite without its bridge")
    Err(_) => fail("the original current audit did not return")
  }
  let read_again = capture.with_original_read(_ => {
    capture.with_original_journal_queries((_, queries) => {
      (queries.access().read)("client_local_adoption", "adoption").map_err(issue => {
        Physical(issue)
      })
    })
  })
  match read_again {
    Ok(Ok(_)) => ()
    Ok(Err(_)) => fail("the second Journal callback failed")
    Err(InvalidInput) => fail("the second Journal Read was not admitted")
    Err(CustodyLost) => fail("the second Journal Read lost original custody")
    Err(OriginalResources(_) | OriginalResourceScopePending) =>
      fail("the second Journal Read failed its physical scope")
    Err(JournalStepFailed(_, _)) =>
      fail("the second Journal Read failed its current SQLite transaction")
    Err(_) => fail("the second Journal Read did not return")
  }
  if repeat_metadata_reads {
    let original = capture.original_resources.unwrap()
    let opening = original.metadata_retained()
    let retained_delivery = capture.lend_original_read_metadata().unwrap()
    let delivery_payload = capture
      .with_original_read(
        _ => {
          guard capture.fund_saved_result_read_metadata(65536L, 65536L) else {
            return None
          }
          Some(Bytes::make(65536, 17))
        },
        retained_metadata=retained_delivery,
      )
      .unwrap()
      .unwrap()
    let coheld = original.metadata_retained()
    assert_true(coheld >= opening + 65536L)
    for _ in 0..<128 {
      let row = capture
        .with_original_read(current => {
          guard physical_equal(current, host) &&
            capture.fund_saved_result_read_metadata(65536L, 65536L) else {
            return Err(NativeLocalAdoptionIssue::CustodyLost)
          }
          let projection_workspace = Bytes::make(65536, delivery_payload[0])
          guard projection_workspace.length() == delivery_payload.length() else {
            return Err(NativeLocalAdoptionIssue::CustodyLost)
          }
          capture.with_original_journal_queries((_, queries) => {
            (queries.access().read)("client_local_adoption", "adoption").map_err(issue => {
                Physical(issue)
              },
            )
          })
        })
        .unwrap()
        .unwrap()
      assert_true(row.body.length() > 0)
      assert_eq(original.metadata_retained(), coheld)
    }
    let (active_refused, delivery_returned, after_return, expected) = capture
      .with_original_read(_ => {
        let active = original.metadata_read.unwrap()
        let before = original.metadata_retained()
        let refused = !capture.return_original_read_metadata(active)
        let returned = capture.return_original_read_metadata(retained_delivery)
        (
          refused,
          returned,
          original.metadata_retained(),
          before - retained_delivery.retained,
        )
      })
      .unwrap()
    assert_true(active_refused)
    assert_true(delivery_returned)
    assert_eq(after_return, expected)
    assert_eq(original.metadata_retained(), opening)
    assert_false(capture.return_original_read_metadata(retained_delivery))
  }
  if record_waiting_stop {
    // A Request can stop the underlying Read before the execution owner
    // enters cleanup. An occupied physical frame still prevents any stop.
    arena.enter_domain_read_cleanup(domain).unwrap()
    let observed = Ref(false)
    let pending = operation.with_returned_business_stop_read(() => {
      observed.val = true
      Ok(())
    })
    arena.leave_domain_read(domain).unwrap()
    assert_true(pending is Err(OriginalResourceScopePending))
    assert_false(observed.val)
    assert_true(
      arena.require_domain_retained_execution_current(execution) is Err(_),
    )
    assert_true(
      arena.observe_domain_retained_execution_cleanup_scope(execution) is Err(_),
    )
    operation
    .with_returned_business_stop_read(() => {
      capture
      .with_original_read(current => {
        guard physical_equal(current, host) else {
          return Err(NativeLocalAdoptionIssue::CustodyLost)
        }
        capture.with_original_journal_queries((_, queries) => {
          (queries.access().read)("client_local_adoption", "adoption").map_err(issue => {
            Physical(issue)
          })
        })
      })
      .bind(value => value)
    })
    .unwrap()
    |> ignore
    assert_false(operation.receiver.returned_business_stop_read)
    assert_false(operation.pending_scope().unwrap())
    assert_true(
      operation.receiver.originals(Some(library), false)
      is Err(StoreOperationExecution(_)),
    )
    arena.enter_domain_retained_execution_cleanup(execution).unwrap()
    arena.leave_domain_retained_execution(execution).unwrap()
    assert_true(
      operation.receiver.originals(Some(library), false)
      is Err(StoreOperationExecution(_)),
    )
    // A Model stop write uses the same Read. Preserve its original refusal
    // and return the route before any subsequent cleanup borrows it.
    assert_true(
      operation.with_returned_business_stop_read(() => {
        capture
        .with_original_read(fn(_) -> Result[Unit, NativeLocalAdoptionIssue] {
          Err(CustodyLost)
        })
        .bind(value => value)
      })
      is Err(CustodyLost),
    )
    assert_false(operation.receiver.returned_business_stop_read)
    assert_false(operation.pending_scope().unwrap())
    let calls = Ref(0)
    operation.receiver.run_stop_after_return = Some(() => {
      calls.val += 1
      capture
      .with_original_read(current => {
        guard physical_equal(current, host) &&
          arena.borrow_domain_retained_execution_ledger(execution) is Err(_) else {
          return Err(NativeLocalAdoptionIssue::CustodyLost)
        }
        capture.with_borrowed_journal_in_original_read(() => Err(CustodyLost), (
          loaned,
          _,
          operations,
          write,
        ) => {
          guard physical_equal(loaned, host) &&
            operation.sqlite_original() is Ok(bridge) &&
            host.database.matches_original_store_operation(bridge) else {
            return Err(CustodyLost)
          }
          let reads = Some(operations.reads)
          host.journal
          .transaction_with_reads(
            () => {
              if host.database.uses_pinned_local_journal() {
                guard write.rows.pinned_write_current() is Ok(true) else {
                  return Err(CustodyLost)
                }
              }
              local_adoption_row(
                host.database,
                host.adoption_row_body(),
                reads~,
              )
              .map(_ => None)
              .map_err(issue => {
                match issue {
                  Journal(cause) => cause
                  _ => CustodyLost
                }
              })
            },
            reads~,
          )
          .map_err(issue => Journal(issue))
        })
      })
      .bind(value => value)
    })
    arena.enter_domain_retained_execution_cleanup(execution).unwrap()
    assert_true(
      operation.finish_pending_run_stop(None)
      is Err(OriginalResourceScopePending),
    )
    assert_eq(calls.val, 0)
    let original_stop = operation.receiver.run_stop_after_return.unwrap()
    assert_false(operation.defer_file_model_terminal(Err(CustodyLost)))
    assert_true(
      physical_equal(
        operation.receiver.run_stop_after_return.unwrap(),
        original_stop,
      ),
    )
    arena.leave_domain_retained_execution(execution).unwrap()
    operation.finish_pending_run_stop(None).unwrap()
    operation.finish_pending_run_stop(None).unwrap()
    assert_eq(calls.val, 1)
    assert_false(operation.pending_scope().unwrap())
    assert_false(operation.receiver.returned_business_stop_read)
    assert_true(operation.receiver.run_stop_after_return is None)
    assert_true(
      operation.receiver.originals(Some(library), false)
      is Err(StoreOperationExecution(_)),
    )
    assert_true(
      arena.observe_domain_retained_execution_cleanup_scope(execution)
      is Ok(@resources.RetainedReadUnentered),
    )
  }
  if return_content_journal {
    let bridge = operation.sqlite_original().unwrap()
    let host = capture.original_host().unwrap()
    assert_true(
      operation.return_captured_observation_store()
      is Err(StoreOperationCapture(OriginalResourceScopePending)),
    )
    bridge.enter_cleanup().unwrap()
    assert_true(
      operation.return_captured_observation_store()
      is Err(StoreOperationCapture(OriginalResourceScopePending)),
    )
    assert_true(host.database.matches_original_store_operation(bridge))
    bridge.leave_store().unwrap()
    operation.return_captured_observation_store().unwrap()
    assert_false(host.database_closed)
    assert_true(operation.receiver.closed)
    assert_false(operation.receiver.ready)
    assert_false(host.database.matches_original_store_operation(bridge))
    capture
    .with_original_read(current => {
      guard physical_equal(current, host) else {
        return Err(NativeLocalAdoptionIssue::CustodyLost)
      }
      capture.with_original_journal_queries((_, queries) => {
        (queries.access().read)("client_local_adoption", "adoption").map_err(issue => {
          Physical(issue)
        })
      })
    })
    .unwrap()
    .unwrap()
    |> ignore
  }
  operation.close_captured_journal_database().unwrap()
  assert_true(
    capture.original_resources.unwrap().combined_store_operation is None,
  )
  operation.close_checked().unwrap()
  assert_true(adoption.close().issue() is None)
  runtime.close().unwrap()
  crypto.close_checked().unwrap()
  arena.close_domain_retained_execution(execution).unwrap()
  arena.close_domain_after_owner_ack(domain).unwrap()
  account_original_read_close_fixture(fixture)
}

///|
test "Native business Journal borrows its already bound SQLite under the original Read" {
  native_business_journal_loan_case("journal-business-loan", true)
}

///|
test "Native scope CID reuse requires the same adoption row in the live Read" {
  native_business_journal_loan_case(
    "journal-authority-scope-reuse",
    true,
    check_scope_reuse=true,
  )
}

///|
test "Native waiting Effect stop borrows the bound Journal after Business returns" {
  native_business_journal_loan_case(
    "journal-waiting-effect-stop",
    true,
    record_waiting_stop=true,
  )
}

///|
test "Native Content stop reads the same Journal after its cleanup-only Store returns" {
  native_business_journal_loan_case(
    "journal-content-store-return",
    true,
    return_content_journal=true,
  )
}

///|
test "Native business Journal releases its unbound Store candidate after refusal" {
  native_business_journal_loan_case("journal-business-refusal", false)
}

///|
// The Read and its retained-byte ledger are real. Private fixture records
// present mismatched preparation inputs, without issuing a signing use or
// claiming that the test has an installed approval path.
test "Host attestation refuses mismatched preparation before entering its captured Read route" {
  let fixture = journal_metadata_original_read_fixture()
  let foreign_db = epoch_test_database("attestation-prequote-checkpoint")
  let (_, request, waiting) = checkpoint_test_waiting(foreign_db, [])
  let artifact = waiting.checkpoint.unwrap().artifact
  let run_definition_cid = artifact.checkpoint.run_definition_cid().unwrap()
  let name = "attestation-prequote"
  let (host, file) = initial_reviewer_fixture(
    name,
    account=installed_host_subject_account,
    host_signing_subject=Some(
      ("host-machine", "host-cli", "key/initial-host-attestation"),
    ),
  )
  let crypto = host.epoch.crypto
  let installed = installed_subject_reviewer(host, file)
  let account = host.restore_initial_host_signing_account(installed).unwrap()
  let key = host
    .acquire_initial_reviewer_signing_key(account.original.reviewer, installed)
    .unwrap()
  let capture = prepare_native_local_journal_capture_with_original_resources(
    host.session,
    fixture.host,
    fixture.pair,
    fixture.read,
    crypto,
    100.0,
    8,
    8388608L,
  )
  capture.opening = JournalAcquired(host)
  capture.read_operation = capture.read_operation.try_enter().unwrap()
  let material = host.adopted_current_material().unwrap()
  let account = {
    ..account,
    original: {
      ..account.original,
      reviewer: {
        ..account.original.reviewer,
        original_read: Some((capture, material)),
      },
    },
  }
  let reference = prepare_native_client_submission_reference(
    host.epoch
    .issue_epoch(key.fields.authority_scope_cid, true, 1000.0)
    .unwrap(),
    "prequote-refusal",
  ).unwrap()
  let library = local_journal_test_library()
  let store = @publication_store.open_store(
    library,
    observed_state_store_fixture(name + ".store"),
    "sha256:" + "c".repeat(64),
    65536L,
    8L,
    131072L,
  ).unwrap()
  let selected : NativeLocalCheckpointSelection = {
    reference,
    request,
    run_definition_cid: artifact.checkpoint.run_definition_cid().unwrap(),
    checkpoint_id: artifact.checkpoint.checkpoint_id,
    checkpoint_cid: artifact.checkpoint_cid,
    kind: artifact.checkpoint.kind,
    recorded_effect_answer: false,
  }
  let saved = {
    capture,
    store,
    selected,
    principal: "machine-user",
    connection: "cli",
    namespace_id: "prequote-fixture",
    attempted: false,
    retired: false,
    approval_attempted: false,
    approval_original: None,
    target_original: None,
    target_inputs: None,
    operator_signer: None,
    answer_origin: AdoptedLocalCheckpointAnswer,
    target_reads: None,
    retained_persisted: None,
    _retained_checkpoint: None,
    _retained_continuation: None,
    _checkpoint_approval_read: None,
    _retained_original: None,
    _retained_store_location: None,
    _retained_restoration: None,
    _retained_file_entry_control: None,
    _retained_publication_construction: None,
    _retained_constructor_bytes: 0L,
  }
  let state = native_client_run_checkpoint_state(waiting).unwrap()
  let current_calls = Ref(0)
  let binding : NativeLocalEffectReviewerBinding = {
    host,
    crypto,
    principal: "machine-user",
    connection: "cli",
    reference,
    request,
    original: {
      checkpoint_cid: artifact.checkpoint_cid,
      run_definition_cid: Some(run_definition_cid),
      revision: waiting.revision,
      cancellation_requested: false,
      state: Some(state),
    },
    approval_scope: SavedApproval(saved),
    installed,
    now: () => {
      current_calls.val += 1
      1001.0
    },
  }
  let limits = native_checkpoint_limits()
  let writer = @encode.writer(
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  emit_saved_effect_resolution(
    writer,
    artifact,
    "machine-user",
    "rejected",
    artifact.checkpoint.created_at,
  )
  let proof = @checkpoint.prepare_resolution_proof(
    artifact,
    @encode.finish(writer),
    limits,
  ).unwrap()
  let registration : @effect_resolution.NativeEffectReviewerRegistration = {
    selection: {
      principal_id: binding.principal,
      checkpoint_cid: artifact.checkpoint_cid,
    },
    key_id: installed.reviewer.key_id,
    reviewer_id: installed.reviewer.reviewer_id,
    public_key_pem: installed.reviewer.public_key_pem,
    approval_authority_scope_cid: key.fields.authority_scope_cid,
    authority_context_cid: key.fields.authority_scope_cid,
    policy_cid: key.fields.account_configuration_cid,
  }
  let materials : NativeLocalReviewerProofMaterials = {
    key: InitialReviewerKey(key),
    reviewer: binding,
    registration,
    original: {
      artifact,
      revision: waiting.revision,
      cancellation_requested: false,
      state: Some(state),
      reported_unknown_effect_count: 0,
      settlement_only: false,
    },
    proof: ResolutionOriginal(proof),
  }
  let authenticated : NativeLocalAuthenticatedEffectReviewer = {
    binding,
    registration,
    limits,
    resolution_wire: "",
    authentication: {
      key_id: registration.key_id,
      reviewer_id: registration.reviewer_id,
      expected_authority_scope_cid: registration.approval_authority_scope_cid,
      authority_context_cid: registration.authority_context_cid,
      policy_cid: registration.policy_cid,
      proof_preimage: proof.preimage(),
    },
  }
  let mismatch = {
    ..authenticated,
    authentication: {
      ..authenticated.authentication,
      proof_preimage: "foreign preimage",
    },
  }
  let foreign_host = checkpoint_lookup_host_fixture(
    "attestation-foreign-receiver",
  )
  let foreign = {
    ..authenticated,
    binding: { ..binding, host: foreign_host, },
  }
  let original = capture.original_resources.unwrap()
  for receiver in [mismatch, foreign] {
    let retained = original.metadata_retained()
    let route = native_timing_counter_value(33)
    let refused = original
      .stage(@arena.HostRead, fn() {
        Ok(
          receiver.prepare_initial_host_attestation(
            account, materials, "refused",
          )
          is Err(HostAttestationUnavailable),
        )
      })
      .unwrap()
    assert_eq(original.metadata_retained(), retained)
    assert_eq(native_timing_counter_value(33), route)
    assert_eq(current_calls.val, 0)
    assert_true(
      capture.read_material is None && capture.read_operation_issue is None,
    )
    assert_true(refused)
  }
  capture.read_operation = @host.client_journal_read_operation_idle()
  // The fixture lent this old Host to the negative input. Close it through
  // its actual owner, independently from the separately entered Read.
  capture.opening = JournalNotAttempted
  assert_true(store.close().unwrap())
  host.close().unwrap()
  crypto.close_checked().unwrap()
  let foreign_crypto = foreign_host.epoch.crypto
  foreign_host.close().unwrap()
  foreign_crypto.close_checked().unwrap()
  foreign_db.close_checked().unwrap()
  account_original_read_close_fixture(fixture)
}

///|
fn saved_capture_probe_quote_case(one_short : Bool) -> Unit raise {
  let limit = 4194304L
  let initial = 65536L + 65536L
  let (retained, _, raw) = saved_effect_capture_probe_construction().unwrap()
  assert_true(retained > 0L)
  let fixture = journal_metadata_original_read_fixture(retained_limit=limit)
  let previous = limit - initial - retained + (if one_short { 1L } else { 0L })
  fixture.original
  .stage(@arena.HostRead, fn() {
    fixture.host
    .prepare_domain_original_read_construction(
      fixture.read,
      previous,
      previous,
      raw,
    )
    .map_err(issue => OriginalResources(@arena.Read(issue)))
  })
  .unwrap()
  assert_true(
    prepare_saved_effect_capture_probe(fixture.original, previous)
    is Err(OriginalResourceScopePending),
  )
  let result = fixture.original.stage(@arena.HostRead, fn() {
    prepare_saved_effect_capture_probe(fixture.original, previous)
  })
  if one_short {
    assert_true(result is Err(OriginalResources(_)))
  } else {
    assert_eq(result.unwrap(), limit - initial)
  }
  account_original_read_close_fixture(fixture)
}

///|
test "Saved Capture probe fits the exact same real Read retained boundary" {
  saved_capture_probe_quote_case(false)
}

///|
test "Saved Capture probe refuses a one-short real Read retained boundary" {
  saved_capture_probe_quote_case(true)
}

///|
test "Saved Capture keeps the typed Store failure for its exact retained identity" {
  let fixture = journal_metadata_original_read_fixture()
  let (host, reference, request, checkpoint) = local_checkpoint_lookup_fixture(
    "saved-capture-store-current",
    waiting=false,
  )
  let crypto = host.epoch.crypto
  let capture = prepare_native_local_journal_capture_with_original_resources(
    host.session,
    fixture.host,
    fixture.pair,
    fixture.read,
    crypto,
    100.0,
    8,
    8388608L,
  )
  capture.opening = JournalAcquired(host)
  let store = @publication_store.open_store(
    local_journal_test_library(),
    observed_state_store_fixture("saved-capture-store-current.store"),
    "sha256:" + "c".repeat(64),
    65536L,
    8L,
    131072L,
  ).unwrap()
  let selected : NativeLocalCheckpointSelection = {
    reference,
    request,
    run_definition_cid: checkpoint.checkpoint.run_definition_cid().unwrap(),
    checkpoint_id: checkpoint.checkpoint.checkpoint_id,
    checkpoint_cid: checkpoint.checkpoint_cid,
    kind: checkpoint.checkpoint.kind,
    recorded_effect_answer: false,
  }
  let original = capture.original_resources.unwrap()
  let review = original
    .stage(@arena.HostRead, fn() {
      capture.prepare_saved_effect_review(
        store,
        selected,
        "operator",
        "cli",
        "saved-capture-store-current",
        AdoptedLocalCheckpointAnswer,
      )
    })
    .unwrap()
  let location = store.custody_location().unwrap()
  review._retained_store_location = Some(location)
  original
  .stage(@arena.HostRead, fn() { review.saved_capture_store_current() })
  .unwrap()
  assert_true(store.close().unwrap())
  let (closed, foreign) = original
    .stage(@arena.HostRead, fn() {
      let closed = review.saved_capture_store_current()
        is Err(Journal(PublicationObservation(@publication_store.Closed)))
      let (authority, device, inode) = location
      review._retained_store_location = Some((authority, device, inode ^ 1UL))
      let foreign = review.saved_capture_store_current()
        is Err(Journal(CustodyLost))
      Ok((closed, foreign))
    })
    .unwrap()
  assert_true(closed)
  assert_true(foreign)
  review.retire_read_aliases()
  capture.opening = JournalNotAttempted
  host.close().unwrap()
  crypto.close_checked().unwrap()
  account_original_read_close_fixture(fixture)
}

///|
test "Native scoped Journal reuses the whole manifest point and retires it after a direct write" {
  let name = "stamped-manifest-point"
  let (installed, _, _, _) = local_installation_fixture(name)
  let input = {
    ..adoption_capture_test_input(name),
    configuration_files: installed.session.settings.files.map(selected => {
      selected.name
    }),
  }
  let crypto = installed.epoch.crypto
  installed.close().unwrap()
  let fixture = journal_metadata_original_read_fixture()
  let adoption = fixture.original
    .stage(@arena.HostRead, fn() {
      let original = match
        prepare_native_local_existing_adoption_capture_in_current_read_context(
          input, crypto, 256,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        original
        .open(
          construction=Some(value => {
            fixture.original.prepare_account_construction(value)
          }),
        )
        .issue() {
        None => Ok(original)
        Some(AdoptionOriginal(issue)) => Err(issue)
        Some(_) => Err(CustodyLost)
      }
    })
    .unwrap()
  let capture = adoption
    .capture_journal_with_original_resources(
      fixture.host,
      fixture.pair,
      fixture.read,
      100.0,
      8,
      8388608L,
      metadata_retained=fixture.original.metadata_retained(),
    )
    .unwrap()
  assert_true(capture.open().issue() is None)
  let host = capture.original_host().unwrap()
  let physical = capture.original_resources.unwrap()
  let before = native_timing_counter_value(1)
  assert_true(capture.check_current().issue() is None)
  let cleared = native_timing_counter_value(1)
  assert_true(host.journal_stamp.unwrap().manifest is Some(_))
  assert_true(capture.check_current().issue() is None)
  // The scoped case must receive its configured timing environment.
  // Do not let a silent counter turn the physical-count assertion into a skip.
  let cached = native_timing_counter_value(1)
  assert_true(before >= 0L && cleared >= before && cached >= cleared)
  // A complete point misses in two statements: the header and exact body.
  assert_eq(cleared - before - (cached - cleared), 2L)
  physical
  .stage(@arena.HostSqlite, fn() {
    host.database
    .compare_exchange(
      "client_local_settings",
      "manifest",
      0L,
      host.session.settings.manifest,
    )
    .map(_ => ())
    .map_err(issue => Physical(issue))
  })
  .unwrap()
  assert_true(
    capture.check_current().issue() is Some(JournalAdoption(CustodyLost)),
  )
  assert_true(host.journal_stamp.unwrap().manifest is None)
  assert_true(adoption.close().issue() is None)
  assert_true(capture.descriptor_cleanup_acknowledged())
  assert_true(crypto.close_checked() is Ok(_))
  account_original_read_close_fixture(fixture)
}

///|
// Scoped Native caller over the installed component. The legacy initializer
// seeds this exact state only once; the tested open and checks use the pair.
test "selected Native configuration batches the exact retained manifest and files" {
  let process_root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let input = @filesystem.open_private_root(process_root).unwrap()
  let name = "retained-batch"
  let config_names = ["batch-a.json", "batch-b.json", "batch-c.json"]
  for i, file in config_names {
    let writer = input
      .create_writer("batch-stage-" + i.to_string(), 128L)
      .unwrap()
    writer.append(b"{}").unwrap()
    writer.seal(file).unwrap() |> ignore
  }
  input.close().unwrap()
  let seed = policy_host_fixture(name, files=config_names)
  seed.close().unwrap()

  let crypto = epoch_test_crypto()
  let adoption_input = {
    ..adoption_capture_test_input(name),
    configuration_files: config_names,
  }
  let fixture = journal_metadata_original_read_fixture()
  let adoption = fixture.original
    .stage(@arena.HostRead, fn() {
      let original = match
        prepare_native_local_existing_adoption_capture_in_current_read_context(
          adoption_input, crypto, 256,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        original
        .open(
          construction=Some(value => {
            fixture.original.prepare_account_construction(value)
          }),
        )
        .issue() {
        None => Ok(original)
        Some(AdoptionOriginal(issue)) => Err(issue)
        Some(_) => Err(CustodyLost)
      }
    })
    .unwrap()
  let capture = adoption
    .capture_journal_with_original_resources(
      fixture.host,
      fixture.pair,
      fixture.read,
      100.0,
      8,
      8388608L,
      metadata_retained=fixture.original.metadata_retained(),
    )
    .unwrap()
  assert_eq(capture.open().issue_family(), 0)
  let opened = capture.original_host().unwrap()
  let original = capture.original_resources.unwrap()
  let size = opened.session.settings.files.length()
  assert_eq(size, 3)

  // A point can bind and step an already prepared statement. Count actual
  // SELECT work separately from preparation, including the changed-row case.
  let counters = () => {
    let prepares = native_timing_counter_value(1)
    let steps = native_timing_counter_value(2)
    assert_true(prepares >= 0L && steps >= 0L)
    (prepares, steps)
  }

  let (before_prepare, before_step) = counters()
  original
  .stage(@arena.HostSqlite, fn() {
    opened.session.settings.check_retained(opened.database)
  })
  .unwrap()
  let (prepares, steps) = counters()
  let points = steps - before_step
  assert_eq((prepares - before_prepare, points), (0L, 4L))
  let (before_prepare, before_step) = counters()
  original
  .audit_read_stage(opened.database, crypto, queries => {
    let selected = opened.session.settings
    queries.check_retained_configuration(selected, Some(selected.manifest))
  })
  .unwrap()
  let (prepares, steps) = counters()
  let grouped = steps - before_step
  assert_eq((prepares - before_prepare, grouped), (1L, 1L))
  let (before_prepare, before_step) = counters()
  original
  .audit_read_stage(opened.database, crypto, queries => {
    queries.check_retained_configuration(opened.session.settings, None)
  })
  .unwrap()
  let (prepares, steps) = counters()
  let files = steps - before_step
  assert_eq((prepares - before_prepare, files), (1L, 1L))
  original.check_journal_current(opened).unwrap()
  println(
    "CONFIGURATION_BATCH sqlite_steps points=" +
    points.to_string() +
    " grouped=" +
    grouped.to_string() +
    " files=" +
    files.to_string(),
  )

  original
  .stage(@arena.HostSqlite, fn() {
    let key = "file:" + config_names[1]
    opened.database
    .compare_exchange("client_local_settings", key, 0L, b"[]")
    .map(_ => ())
    .map_err(issue => Physical(issue))
  })
  .unwrap()
  let (before_prepare, before_step) = counters()
  assert_true(
    original.audit_read_stage(opened.database, crypto, queries => {
      let selected = opened.session.settings
      queries.check_retained_configuration(selected, Some(selected.manifest))
    })
    is Err(CustodyLost),
  )
  let (prepares, steps) = counters()
  assert_eq((prepares - before_prepare, steps - before_step), (1L, 1L))
  assert_true(original.check_journal_current(opened) is Err(CustodyLost))
  assert_true(adoption.close().issue() is None)
  assert_true(adoption.descriptor_cleanup_acknowledged())
  assert_true(capture.descriptor_cleanup_acknowledged())
  crypto.close_checked().unwrap()
  account_original_read_close_fixture(fixture)
  println("CONFIGURATION_BATCH changed refused and first close complete")
}

///|
priv struct SavedResultChunkFixture {
  adoption : NativeLocalAdoptionCapture
  runtime : NativeLocalPackagedRuntime
  operation : NativeLocalStoreOperation
  store : @publication_store.Store
  evidence : NativeSavedResultEvidence
  request : @host.ClientSavedResultReadRequest
}

///|
fn saved_result_chunk_fixture(
  physical : JournalMetadataOriginalReadFixture,
  name : String,
) -> SavedResultChunkFixture raise {
  let (installed, _, _, _) = local_installation_fixture(name)
  let input = {
    ..adoption_capture_test_input(name),
    configuration_files: installed.session.settings.files.map(file => file.name),
  }
  let crypto = installed.epoch.crypto
  installed.close().unwrap()
  let adoption = physical.original
    .stage(@arena.HostRead, fn() {
      prepare_native_local_existing_adoption_capture_in_current_read_context(
        input, crypto, 256,
      ).bind(adoption => {
        match
          adoption
          .open(
            construction=Some(value => {
              physical.original.prepare_account_construction(value)
            }),
          )
          .issue() {
          None => Ok(adoption)
          Some(AdoptionOriginal(issue)) => Err(issue)
          Some(_) => Err(CustodyLost)
        }
      })
    })
    .unwrap()
  let capture = adoption
    .capture_journal_with_original_resources(
      physical.host,
      physical.pair,
      physical.read,
      100.0,
      8,
      8388608L,
      metadata_retained=physical.original.metadata_retained(),
    )
    .unwrap()
  let runtime = local_runtime_empty(None)
  runtime.ready = true
  let library = physical.host.borrow_local_host_sqlite(physical.pair).unwrap()
  let operation = prepare_native_local_original_store_operation(
    capture,
    runtime,
    ScopedLibrary(library),
  ).unwrap()
  let path = observed_state_store_fixture(name + ".store")
  let root = @filesystem.open_private_root(path).unwrap()
  let ownership = root.private_ownership().unwrap()
  root.close().unwrap()
  let cid = (label : String) => "sha256:" + @sha.hex(@utf8.encode(label))
  let authority = cid("authority")
  let store = capture
    .with_original_read(host => {
      host.packaged_runtime = Some({
        current: runtime,
        installed_assets: (
          @host.client_local_product_assets(),
          native_values_work_test_installed_contracts(),
        ),
        files: [],
        pair: None,
        principal: "operator",
        connection: "cli",
        scope: "",
      })
      operation.activate().unwrap()
      @publication_store.open_original_local_store_with_custody(
        @publication_store.CombinedJournal(
          operation.combined_journal_original().unwrap(),
        ),
        Some(operation.sqlite_original().unwrap()),
        path,
        authority,
        65536L,
        8L,
        65536L,
        root_ownership=Some(ownership),
      ).unwrap()
    })
    .unwrap()
  let (evidence, request) = saved_result_chunk_inputs(capture, store, authority)
  { adoption, runtime, operation, store, evidence, request, }
}

///|
fn SavedResultChunkFixture::close(self : SavedResultChunkFixture) -> Unit raise {
  assert_true(self.store.close().unwrap())
  self.operation.close_captured_journal_database().unwrap()
  assert_true(self.adoption.close().issue() is None)
  self.runtime.close().unwrap()
  self.evidence.capture.crypto.close_checked().unwrap()
}

///|
test "Native observation Store return permits a fresh Read of the same Journal" {
  let physical = journal_metadata_original_read_fixture()
  let fixture = saved_result_chunk_fixture(physical, "observation-store-return")
  let capture = fixture.evidence.capture
  let host = capture.original_host().unwrap()
  let bridge = fixture.operation.sqlite_original().unwrap()
  assert_true(host.database.matches_original_store_operation(bridge))
  let refused_idle = capture
    .with_original_read(_ => {
      capture.with_original_journal_queries((_, queries) => {
        let store = fixture.store
        let refused_idle = store.retained_data_current()
          is Err(Database(@sqlite.Busy))
        let entry = queries.publication_read
        entry
        .retained_data_current(store)
        .bind(_ => entry.with_read(store, read => read.retained_data_current()))
        .map(_ => refused_idle)
        .map_err(issue => Journal(PublicationObservation(issue)))
      })
    })
    .unwrap()
    .unwrap()
  assert_true(refused_idle)
  assert_true(fixture.store.close().unwrap())
  fixture.operation.return_captured_observation_store().unwrap()
  assert_false(host.database.matches_original_store_operation(bridge))
  assert_true(
    capture.original_resources.unwrap().combined_store_operation is None,
  )
  assert_false(host.database_closed)

  let library = physical.host.borrow_local_host_sqlite(physical.pair).unwrap()
  let next = prepare_native_local_original_store_operation(
    capture,
    fixture.runtime,
    ScopedLibrary(library),
  ).unwrap()
  let read = capture
    .with_original_read(current => {
      let same_host = physical_equal(current, host)
      let refused = next.return_captured_observation_store()
        is Err(StoreOperationUnavailable)
      next.begin_captured_journal_read().unwrap() |> ignore
      let bound = current.database.matches_original_store_operation(
        next.sqlite_original().unwrap(),
      )
      next.finish_captured_journal_read().unwrap()
      (same_host, refused, bound)
    })
    .unwrap()
  assert_eq(read, (true, true, true))
  next.close_captured_journal_database().unwrap()
  assert_true(host.database_closed)
  assert_true(fixture.adoption.close().issue() is None)
  fixture.runtime.close().unwrap()
  capture.crypto.close_checked().unwrap()
  account_original_read_close_fixture(physical)
}

///|
async fn run_saved_result_chunk_case(
  name : String,
  run : async (SavedResultChunkFixture) -> Unit,
) -> Unit {
  let physical = journal_metadata_original_read_fixture(
    journal_name="journal-metadata-original-read-" + name,
  )
  // Optimized async continuations can retain the fixture until the task
  // returns. Join that task before acknowledging the parent Library and Read.
  @async.with_task_group(async fn(_) {
    let fixture = saved_result_chunk_fixture(physical, name)
    run(fixture)
    fixture.close()
  })
  account_original_read_close_fixture(physical)
}

///|
async test "Native saved Result chunks reuse Current regardless of the chunk count" {
  run_saved_result_chunk_case("saved-result-chunk-current", async fn(fixture) {
    let (_, material) = saved_result_chunk_ports(
      fixture.store,
      fixture.evidence,
      fixture.request,
    )
    for maximum in [4, 16] {
      let lease = (material.open)(
        fixture.evidence.selected,
        "jsonl",
        fixture.evidence,
      ).unwrap()
      let current = native_timing_counter_value(18)
      assert_true(current > 0L)
      let bytes = StringBuilder()
      let mut chunks = 0
      let mut offset = 0L
      let mut rows = 0L
      while (lease.read)(offset, maximum).unwrap() is Some(chunk) {
        chunks += 1
        offset += chunk.bytes.length().to_int64()
        bytes.write_string(@utf8.decode_lossy(chunk.bytes))
        rows += chunk.rows
        assert_eq(native_timing_counter_value(18), current)
      }
      assert_eq(rows, 3L)
      assert_eq(chunks, if maximum == 4 { 6 } else { 2 })
      assert_eq(bytes.to_string(), "{\"n\":1}\n{\"n\":2}\n{\"n\":3}\n")
      assert_eq(native_timing_counter_value(18), current)
      (lease.release)().unwrap()
    }
  })
}

///|
async test "Native saved Result START refuses a replaced current source before writing" {
  run_saved_result_chunk_case("saved-result-start-current", async fn(fixture) {
    let (journal, _) = saved_result_chunk_ports(
      fixture.store,
      fixture.evidence,
      fixture.request,
    )
    let plan : @host.ClientJournalPhysicalWritePlan = {
      guards: [],
      mutations: [],
      exact_replacement: None,
    }
    let capture = fixture.evidence.capture
    assert_true(
      (journal.compare_exchange)(plan, fixture.evidence) is @host.Committed(_),
    )
    let session = capture.original_session()
    session.source_root
    .reclaim_generation(session.source_name, session.source_generation)
    .unwrap()
    let replacement = session.source_root
      .create_writer("saved-result-current.stage", 4096L)
      .unwrap()
    replacement.append(local_preparation_account(true, true)).unwrap()
    replacement.seal(session.source_name).unwrap() |> ignore
    let full = native_timing_counter_value(32)
    assert_true(
      (journal.compare_exchange)(plan, fixture.evidence)
      is @host.Unavailable(
        @host.SavedResultStorageFailure(
          SavedResultNativeBinding(Adoption(SourceChanged)),
        ),
      ),
    )
    assert_eq(native_timing_counter_value(32), full + 1L)
    assert_false(fixture.operation.receiver.reading_saved_result_chunk)
  })
}

///|
async test "Native saved Result failed chunk returns its flag before the next Store read" {
  run_saved_result_chunk_case("saved-result-failed-chunk", async fn(fixture) {
    let (_, material) = saved_result_chunk_ports(
      fixture.store,
      fixture.evidence,
      fixture.request,
    )
    let lease = (material.open)(
      fixture.evidence.selected,
      "jsonl",
      fixture.evidence,
    ).unwrap()
    let current = native_timing_counter_value(18)
    assert_true(
      (lease.read)(1L, 4) is Err(SavedResultNativeStore(StateCollision)),
    )
    assert_eq(native_timing_counter_value(18), current)
    assert_false(fixture.operation.receiver.reading_saved_result_chunk)
    assert_false(fixture.operation.pending_scope().unwrap())
    (lease.release)().unwrap()
    let (usage, current_calls) = fixture.evidence.capture
      .with_original_read(_ => {
        let current = native_timing_counter_value(18)
        let usage = fixture.store.capacity_usage()
        (usage, native_timing_counter_value(18) - current)
      })
      .unwrap()
    assert_eq(usage.unwrap().reserved_objects, 1L)
    assert_eq(current_calls, 2L)
  })
}

///|
async test "Native saved Result returns its Reader after the original Read refuses delivery workspace" {
  run_saved_result_chunk_case("saved-result-funding-return", async fn(fixture) {
    let (_, material) = saved_result_chunk_ports(
      fixture.store,
      fixture.evidence,
      fixture.request,
    )
    let lease = (material.open)(
      fixture.evidence.selected,
      "jsonl",
      fixture.evidence,
    ).unwrap()
    let bridge = fixture.operation.sqlite_original().unwrap()
    let refusal = fixture.evidence.with_material_read(
      fixture.store,
      cause => cause,
      reading_chunk=true,
      () => {
        fixture.store.with_publication_read(_ => {
          bridge
          .prepare_delivery_workspace(2097152, 16384, 0, 1048577)
          .map_err(issue => @publication_store.Database(issue))
        })
      },
    )
    assert_true(refusal is Err(SavedResultNativeStore(OperationRouting(_, _))))
    assert_true(
      fixture.operation.receiver.primary
      is Some(
        StoreOperationResources(
          @arena.Read(Domain(Accounting(Resource(RetentionLimit)))),
        ),
      ),
    )
    assert_true(fixture.operation.pending_scope().unwrap())
    (lease.release)().unwrap()
    assert_false(fixture.operation.pending_scope().unwrap())
    let returned_again = (lease.release)()
    assert_true(returned_again is Ok(_))
  })
}

///|
async test "Native combined Store refuses independent publication without a Journal Write loan" {
  run_saved_result_chunk_case("publication-combined-missing-loan", fixture => {
    assert_true(fixture.store.uses_combined_publication())
    assert_true(
      native_client_independent_publication_commit(fixture.store)
      is Err(@native_publication.CommitFenceUnavailable),
    )
    assert_false(fixture.operation.pending_scope().unwrap())
  })
}

///|
test "128 same Host Journal reads release only their own retained metadata" {
  native_business_journal_loan_case(
    "journal-repeated-metadata-read",
    true,
    repeat_metadata_reads=true,
  )
}

///|
async test "a returned Model Read keeps its own metadata while another physical Read enters" {
  run_saved_result_chunk_case("model-read-coheld-metadata", async fn(fixture) {
    let capture = fixture.evidence.capture
    let original = capture.original_resources.unwrap()
    let opening = original.metadata_retained()
    let model = capture.lend_original_read_metadata().unwrap()
    let continued = capture.with_original_read_async(
      async fn(host) noraise {
        guard capture.async_read is Some(read) &&
          capture.fund_saved_result_read_metadata(65536L, 65536L) else {
          return false
        }
        let before = original.metadata_retained()
        guard capture.return_async_model_read(original, host, read) is Ok(_) &&
          original.metadata_read is None &&
          original.metadata_retained() == before else {
          return false
        }
        @async.pause()
        let other = capture.with_original_read(current => {
          physical_equal(current, host) &&
          capture.fund_saved_result_read_metadata(32768L, 32768L) &&
          original.metadata_retained() >= before + 32768L
        })
        guard other is Ok(true) &&
          original.metadata_retained() == before &&
          capture.enter_returned_async_model_read(read) is Ok(current) &&
          physical_equal(current, host) &&
          original.metadata_read is Some(active) &&
          physical_equal(active, model) else {
          return false
        }
        true
      },
      retained_metadata=model,
    )
    assert_true(continued is Ok(true))
    assert_true(capture.return_original_read_metadata(model))
    assert_eq(original.metadata_retained(), opening)
  })
}

///|
async test "a retained carrier route failure wakes a waiting Model without retiring the Store" {
  run_saved_result_chunk_case("model-route-return-failure", async fn(fixture) {
    let capture = fixture.evidence.capture
    let resources = capture.original_resources.unwrap()
    let operation = fixture.operation
    assert_true(operation.journal_route_is_bound())
    let waiting = @async.Semaphore::Semaphore(1, initial_value=0)
    @async.with_task_group(group => {
      let result = group.spawn(() => {
        waiting.release()
        capture.wait_for_model_journal_route(resources)
      })
      waiting.acquire()
      operation.receiver.business_pending = true
      assert_true(
        operation.suspend_retained_carrier_journal()
        is Err(StoreOperationUnavailable),
      )
      assert_true(result.wait() is Err(StoreOperationUnavailable))
      assert_true(operation.journal_route_is_bound())
      assert_true(operation.pending_scope() is Ok(true))
    })
    operation.receiver.business_pending = false
  })
}

///|
// The existing paired Read has a 64 KiB bootstrap and a 64 KiB consumer.
// Retain a first Account body on that same owner, then admit a 4096-byte
// original. Its two headers stay live and its temporary buffers do not.
fn account_metadata_read_boundary(
  binding~ : Bool,
  one_short~ : Bool,
) -> Unit raise {
  let limit = 4194304L
  let available = limit - 2L * 65536L
  let previous = available - 4128L + (if one_short { 1L } else { 0L })
  let first = local_account_file_read_construction(previous - 32L, true)
  let next = local_account_file_read_construction(4096L, true)
  let fixture = journal_metadata_original_read_resources(limit)
  defer close_journal_metadata_read_resources(fixture)
  let original = fixture.original
  let owner = if binding {
    Some(
      prepare_local_adoption_binding(
        fixture.host,
        fixture.pair,
        fixture.read,
        epoch_test_crypto(),
        adoption_capture_test_input("account-metadata"),
        4096,
      ),
    )
  } else {
    None
  }
  let prepare = request => {
    original.stage(@arena.HostRead, () => {
      match owner {
        Some(adapter) => Ok(adapter.prepare_account_construction(request))
        None => Ok(original.prepare_account_construction(request))
      }
    })
  }
  let held = () => {
    match owner {
      Some(adapter) => adapter.metadata_retained
      None => original.metadata_retained()
    }
  }
  assert_true(prepare(first) is Ok(true))
  assert_eq(held(), previous)
  let result = prepare(next)
  if one_short {
    let issue = match owner {
      Some(adapter) => {
        assert_true(result is Ok(false))
        adapter.construction_issue.unwrap()
      }
      None => {
        guard result is Err(OriginalResources(@arena.Read(issue))) else {
          fail("expected a refused Account constructor")
        }
        issue
      }
    }
    assert_true(
      issue
      is (Domain(Accounting(Resource(RetentionLimit)))
      | Read(Resource(RetentionLimit))),
    )
    assert_eq(held(), previous)
  } else {
    assert_true(result is Ok(true))
    assert_eq(held(), available)
    fixture.host
    .require_local_host_consuming_read_current(fixture.pair, fixture.read)
    .unwrap()
  }
  assert_true(physical_equal(fixture.read, original.read))
  if owner is Some(adapter) {
    assert_true(physical_equal(fixture.read, adapter.read))
    assert_true(adapter.capture is Some(_))
    let closed = adapter.operate(3)
    assert_eq(closed.issue_family(), if one_short { 5 } else { 0 })
    assert_true(adapter.descriptor_cleanup_acknowledged())
    adapter.crypto.close_checked().unwrap()
  }
  // This scoped diagnostic consumed its issue. Leave the reservation on the
  // original Read for physical retirement, just as in the Account open cases.
  original.account_construction_issue = None
}

///|
test "Journal Account construction fits the remaining bytes on its original Read" {
  account_metadata_read_boundary(binding=false, one_short=false)
}

///|
test "Journal Account construction one byte short preserves the first Account" {
  account_metadata_read_boundary(binding=false, one_short=true)
}

///|
test "adoption Account construction fits the remaining bytes on its original Read" {
  account_metadata_read_boundary(binding=true, one_short=false)
}

///|
test "adoption Account construction one byte short preserves the first Account" {
  account_metadata_read_boundary(binding=true, one_short=true)
}

///|
test "retained display frames share the original Read with the next delivery peak" {
  for short in [0L, 1L] {
    let limit = 4194304L
    let fixture = journal_metadata_original_read_resources(limit)
    defer close_journal_metadata_read_resources(fixture)
    let original = fixture.original
    let workspace = limit - 2L * 65536L - 96L + short
    let peak = bytes => {
      fixture.host
      .prepare_domain_original_read_construction(
        fixture.read,
        bytes,
        bytes,
        32L,
      )
      .map_err(issue => OriginalResources(@arena.Read(issue)))
    }
    original
    .stage(@arena.HostRead, () => {
      peak(workspace - 32L).bind(_ => {
        original
        .retain_read_frame(32L)
        .map_err(issue => OriginalResources(@arena.Read(issue)))
      })
    })
    .unwrap()
    assert_eq(original.metadata_retained(), 32L)
    let second = original.stage(@arena.HostRead, () => {
      peak(workspace + original.metadata_retained()).bind(_ => {
        original
        .retain_read_frame(64L)
        .map_err(issue => OriginalResources(@arena.Read(issue)))
      })
    })
    if short == 0L {
      second.unwrap()
      assert_eq(original.metadata_retained(), 96L)
    } else {
      assert_true(
        second
        is Err(
          OriginalResources(
            @arena.Read(
              Domain(Accounting(Resource(RetentionLimit)))
              | Read(Resource(RetentionLimit)),
            ),
          ),
        ),
      )
      assert_eq(original.metadata_retained(), 32L)
    }
  }
}

///|
async test "Native publication construction keeps the exact retained prefix through capacity and return" {
  for short in [0L, 1L] {
    run_saved_result_chunk_case(
      "saved-publication-construction-boundary-" + short.to_string(),
      async fn(fixture) {
        let (_, material) = saved_result_chunk_ports(
          fixture.store,
          fixture.evidence,
          fixture.request,
        )
        let lease = (material.open)(
          fixture.evidence.selected,
          "jsonl",
          fixture.evidence,
        ).unwrap()
        let operation = fixture.operation
        let bridge = operation.sqlite_original().unwrap()
        let capture = fixture.evidence.capture
        let original = capture.original_resources.unwrap()
        let prefix = operation.receiver.publication_preparation_bytes
        let prepare = (quote : () -> (Int64, Int64, Bool)) => {
          fixture.evidence.with_material_read(
            fixture.store,
            cause => cause,
            reading_chunk=true,
            () => {
              fixture.store.with_publication_read(_ => {
                let (retained, execution, output) = quote()
                bridge
                .prepare_publication_construction(
                  retained, execution, 32L, output,
                )
                .map_err(issue => @publication_store.Database(issue))
              })
            },
          )
        }
        // Two scratch phases reuse the same Read; only the prepared output
        // remains additive when the next receipt is prepared.
        prepare(() => (120L, 4216L, true)).unwrap()
        prepare(() => (0L, 8192L, false)).unwrap()
        prepare(() => (0L, 12288L, false)).unwrap()
        assert_eq(
          operation.receiver.publication_preparation_bytes,
          prefix + 120L,
        )
        assert_false(operation.pending_scope().unwrap())
        let capacity_result = prepare(() => {
          // This fixture has a 4 MiB retention limit, with separate 64 KiB
          // bootstrap and initial consumer reservations on this Read.
          let remaining = 4194304L -
            2L * 65536L -
            original.metadata_retained() -
            operation.receiver.delivery_preparation_bytes -
            prefix -
            120L
          (remaining + short, remaining + short, false)
        })
        if short == 0L {
          assert_true(capacity_result is Ok(_))
          assert_true(operation.receiver.return_acknowledged)
          assert_false(operation.pending_scope().unwrap())
        } else {
          assert_true(
            capacity_result
            is Err(SavedResultNativeStore(OperationRouting(_, _))),
          )
          assert_true(
            operation.receiver.primary
            is Some(
              StoreOperationResources(
                @arena.Read(Domain(Accounting(Resource(RetentionLimit)))),
              ),
            ),
          )
          assert_false(operation.receiver.return_acknowledged)
          assert_true(operation.pending_scope().unwrap())
        }
        assert_eq(
          operation.receiver.publication_preparation_bytes,
          prefix + 120L,
        )
        assert_true(
          physical_equal(operation.receiver.original.unwrap(), original),
        )
        (lease.release)().unwrap()
        assert_false(operation.pending_scope().unwrap())
        (lease.release)().unwrap()
        assert_false(operation.pending_scope().unwrap())
      },
    )
  }
}

///|
fn assert_model_run_observation_loan(
  capture : NativeLocalJournalCapture,
  label : String,
) -> Unit raise {
  let (request, _, _, definition) = journal_test_run(
    label + "-model-request",
    label + "-model-run",
  )
  capture
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    host.journal
    .transaction_with_reads(
      () => host.journal.bind_run_locked(request, definition, operations~),
      reads=Some(operations.reads),
    )
    .map(_ => host.journal.invalidate_operation_run())
    .map_err(issue => Journal(issue))
  })
  .unwrap()
  let original = capture.original_resources.unwrap()
  let baseline = original.metadata_retained()
  let extent = capture
    .with_current_adoption_material_in_original_read((host, _, operations) => {
      guard host.journal.retained_for_run_observation(request, operations.reads)
        is Ok(Some(first)) &&
        host.journal.admitted_run_decode is Some(loan) &&
        loan.metadata.retained > 0L &&
        first.revision == 0L else {
        return Err(Journal(CustodyLost))
      }
      Ok(loan.metadata.retained)
    })
    .unwrap()
  assert_eq(original.metadata_retained(), baseline + extent)
  let second : Result[Unit, NativeLocalAdoptionIssue] = capture.with_current_adoption_material_in_original_read((
      host,
      _,
      operations,
    ) => {
      guard host.journal.admitted_record is Some(cached) &&
        host.journal.retained_for_run_observation(request, operations.reads)
        is Ok(Some(same)) &&
        physical_equal(cached.record, same) &&
        original.metadata_retained() == baseline + extent &&
        host.journal.recheck_model_run_cut(request, operations.reads) is Ok(_) else {
        return Err(Journal(CustodyLost))
      }
      host.journal.invalidate_operation_run()
      guard original.metadata_retained() == baseline + extent &&
        host.journal.retained_for_run_observation(request, operations.reads)
        is Ok(Some(next)) &&
        !physical_equal(same, next) &&
        same.revision == next.revision &&
        original.metadata_retained() == baseline + 2L * extent else {
        return Err(Journal(CustodyLost))
      }
      Err(Journal(AuthorizationDenied))
    },
  )
  assert_true(second is Err(Journal(AuthorizationDenied)))
  assert_eq(original.metadata_retained(), baseline + extent)
  capture
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    guard host.journal.admitted_record is Some(cached) &&
      host.journal.retained(request, reads=Some(operations.reads))
      is Ok(Some(exported)) &&
      physical_equal(cached.record, exported) &&
      host.journal.admitted_run_decode is None else {
      return Err(Journal(CustodyLost))
    }
    host.journal.invalidate_operation_run()
    Ok(())
  })
  .unwrap()
  assert_eq(original.metadata_retained(), baseline + extent)
}

///|
test "two Model settlements reuse one checked Run across Entry Raw and evidence reads" {
  let physical = journal_metadata_original_read_fixture(
    journal_name="journal-model-settlement-loan",
  )
  defer account_original_read_close_fixture(physical)
  let fixture = saved_result_chunk_fixture(
    physical, "model-settlement-journal-loan",
  )
  defer fixture.close()
  fixture.evidence.capture
  .with_original_read(_ => {
    try model_settlement_run_loan_case(fixture) catch {
      issue => Err(issue)
    } noraise {
      _ => Ok(())
    }
  })
  .unwrap()
  .unwrap()
}

///|
fn model_settlement_run_loan_case(
  fixture : SavedResultChunkFixture,
) -> Unit raise {
  let capture = fixture.evidence.capture
  let original = capture.original_resources.unwrap()
  let store = fixture.store
  let namespace_id = "local"
  let (authority, device, inode) = store.custody_location().unwrap()
  let binding = installed_publication_binding(
    namespace_id, authority, device, inode,
  ).unwrap()
  let (request, _, _, definition) = journal_test_run(
    "settlement-loan-request", "settlement-loan-run",
  )
  let run = capture
    .with_current_adoption_material_in_original_read((host, _, operations) => {
      host.journal
      .transaction_with_reads(
        () => host.journal.bind_run_locked(request, definition, operations~),
        reads=Some(operations.reads),
      )
      .bind(_ => {
        host.journal.bind_publication(request, binding, () => true, operations)
      })
      .bind(_ => {
        match
          claim_native_client_retained_work_first_start_with_operations(
            host.journal,
            request,
            () => Ok(()),
            NoPendingSourceInventory,
            operations~,
          ) {
          Ok(_) => Ok(())
          Err(Journal(issue)) => Err(issue)
          Err(_) => Err(CustodyLost)
        }
      })
      .bind(_ => host.journal.retained(request, reads=Some(operations.reads)))
      .map_err(issue => Journal(issue))
    })
    .unwrap()
    .unwrap()
  let entries = [0, 1].map(slot => {
    saved_model_journal_rows(run, authority, binding, slot, timestamped=true)
  })
  capture
  .with_original_journal_queries((host, _) => {
    host.journal.invalidate_operation_run()
    Ok(())
  })
  .unwrap()
  let mut after_first = None
  for (attempt, _, entry, settlement) in entries {
    // The fixture provides canonical rows. Exercise the actual clocked
    // Entry and settlement Writes and both original read/key operations.
    for
      (namespace_name, body) in [
        ("client_model_call_originals", entry),
        ("client_model_call_settlements", settlement),
      ] {
      if namespace_name == "client_model_call_settlements" {
        capture
        .with_current_adoption_material_in_original_read((host, _, operations) => {
          native_model_raw_run_current(
            host,
            request,
            definition,
            binding,
            operations.reads,
          )
        })
        .unwrap()
        capture
        .with_current_adoption_material_in_original_read((host, _, operations) => {
          native_model_settlement_evidence_key(
            host,
            request,
            namespace_id,
            store,
            operations.reads,
            current => {
              current.revision == run.revision &&
              !current.cancellation_requested()
            },
          ).map(_ => ())
        })
        .unwrap()
      }
      capture
      .with_current_adoption_material_in_original_read((host, _, operations) => {
        let reads = operations.reads
        host.journal
        .with_model_clocked_write(None, reads, _ => {
          guard host.journal.retained_for_run_observation(request, reads)
            is Ok(Some(current)) &&
            current.revision == run.revision else {
            return Err(ForeignRun)
          }
          insert_client_journal_value(
            host.database,
            namespace_name,
            attempt,
            body,
            operations,
          )
          .map(_ => ())
          .map_err(issue => Physical(issue))
        })
        .map_err(issue => Journal(issue))
      })
      .unwrap()
    }
    let retained = original.metadata_retained()
    match after_first {
      None => after_first = Some(retained)
      Some(before) => assert_eq(retained, before)
    }
  }
  capture
  .with_original_journal_queries((host, queries) => {
    guard host.journal.admitted_run_decode is Some(loan) &&
      loan.metadata.retained > 0L &&
      entries.all(row => {
        read_client_journal_value(
          host.database,
          "client_model_call_originals",
          row.0,
          Some(queries.access()),
        )
        is Ok({ body, .. }) &&
        body == row.2 &&
        read_client_journal_value(
          host.database,
          "client_model_call_settlements",
          row.0,
          Some(queries.access()),
        )
        is Ok({ body: saved, .. }) &&
        saved == row.3
      }) else {
      return Err(Journal(CustodyLost))
    }
    Ok(())
  })
  .unwrap()
}

///|
#cfg(target="native")
test "Journal Run decoding shares the original Read with returned Model scratch and retained proof" {
  let construction = @host.RunJournalParse(131072)
  let (decode, _) = @host.client_run_journal_decode_construction(construction).unwrap()
  // The fixture starts with a 64 KiB Read and a 64 KiB bootstrap reservation.
  let initial = 2L * 65536L
  let scratch = 65536L
  let proof = 8192L
  for short in [0L, 1L] {
    let fixture = journal_metadata_original_read_fixture(
      retained_limit=initial + decode + scratch + proof - short,
      journal_name="model-scratch-proof-" + short.to_string(),
    )
    defer account_original_read_close_fixture(fixture)
    let original = fixture.original
    let result = original.stage(@arena.HostRead, () => {
      fixture.host
      .prepare_domain_original_read_reusable_construction(
        fixture.read,
        scratch,
        proof,
        1L,
      )
      .map_err(issue => OriginalResources(@arena.Read(issue)))
      .bind(_ => {
        // A returned frame can be borrowed again, while the first Call's
        // cancellation proof remains in this already entered Read.
        fixture.host
        .prepare_domain_original_read_reusable_construction(
          fixture.read,
          scratch,
          0L,
          1L,
        )
        .map_err(issue => OriginalResources(@arena.Read(issue)))
      })
      .bind(_ => {
        let queries = fixture.queries()
        match queries.prepare_run_decode(construction) {
          Ok(_) => Ok(())
          Err(_) => Err(queries.failure.unwrap())
        }
      })
    })
    if short == 0L {
      result.unwrap()
    } else {
      assert_true(
        result
        is Err(
          OriginalResources(
            @arena.Read(
              @arena.Domain(
                @bootstrap.Accounting(
                  @resources.Resource(@resources.RetentionLimit),
                ),
              )
              | @arena.Read(@resources.Resource(@resources.RetentionLimit)),
            ),
          ),
        ),
      )
    }
  }
}
