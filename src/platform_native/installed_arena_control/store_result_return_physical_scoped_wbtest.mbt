///|
/// This selected physical counter uses the existing publication fixture's
/// normative bodies and actual Store payload, not a synthetic delivery handle.
fn store_result_payload_cid(label : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(label))
}

///|
fn store_result_contract(
  name : String,
  body : String,
) -> @publication.PublicationContract {
  @publication.seal_publication_contract(name, body, 65536, 512, 16).unwrap()
}

///|
priv struct NativePublicationCommitFixture {
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  bindings : Array[@publication.PublicationContract]
  manifest : @publication.PublicationContract
  receipt : @publication.PublicationContract
  captured_run : @publication.PublicationContract
  request : @publication.PublicationContract
  attempt : @publication.PublicationContract
  index : @publication.PublicationContract
  payload_request : @payload.PublicationPayloadRequest
  material_generation_cid : String
  schema_wire : String
}

///|
fn store_result_commit_plan(
  program_cid : String,
  token : String,
) -> @publication.PublicationContract {
  store_result_contract(
    "compiled_plan",
    "{\"version\":\"actql-compiled-plan/0.1\"," +
    "\"compiler_version\":\"compiler-0.1\"," +
    "\"aoa_ir_version\":\"aoa-ir-0.1\"," +
    "\"executable_plan_cid\":\"" +
    store_result_payload_cid(token + "-executable") +
    "\",\"program_definition_cid\":\"" +
    program_cid +
    "\",\"program_semantics_cid\":\"" +
    store_result_payload_cid(token + "-semantics") +
    "\",\"aoa_contract_cid\":\"" +
    store_result_payload_cid(token + "-aoa-contract") +
    "\",\"aoa_logical_cid\":\"" +
    store_result_payload_cid(token + "-aoa-logical") +
    "\"}",
  )
}

///|
fn store_result_commit_evidence(
  name : String,
  body : String,
) -> @publication.RunEvidenceValue {
  @publication.seal_run_evidence_value(name, body, 65536, 4096, 32).unwrap()
}

///|
fn store_result_commit_fixture(
  store : @store.Store,
  store_authority_cid : String,
  token : String,
) -> NativePublicationCommitFixture {
  let program_cid = store_result_payload_cid(token + "-program")
  let template = store_result_commit_evidence(
    "bound_invocation_template",
    "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    program_cid +
    "\",\"parameter_values_cid\":\"" +
    store_result_payload_cid(token + "-parameters") +
    "\",\"invocation_bindings_cid\":\"" +
    store_result_payload_cid(token + "-bindings") +
    "\",\"check_environment_cid\":\"" +
    store_result_payload_cid(token + "-environment") +
    "\",\"grammar_manifest_cid\":\"" +
    store_result_payload_cid(token + "-grammar") +
    "\",\"required_profile_contracts\":[]," +
    "\"barrier_contract_manifest_cid\":\"" +
    store_result_payload_cid(token + "-barriers") +
    "\",\"source_evidence\":\"unbound\"}",
  )
  let plan = store_result_commit_plan(program_cid, token)
  let execution_context_cid = store_result_payload_cid(token + "-execution")
  let host_policy_cid = store_result_payload_cid(token + "-host-policy")
  let prepared = store_result_commit_evidence(
    "prepared_invocation",
    "{\"version\":\"actql-prepared-invocation/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @publication.run_evidence_value_identity(template) +
    "\",\"compiled_plan_cid\":\"" +
    @publication.publication_contract_identity(plan) +
    "\",\"execution_context_cid\":\"" +
    execution_context_cid +
    "\",\"host_policy_cid\":\"" +
    host_policy_cid +
    "\",\"policy_decision\":\"allow\"," +
    "\"expires_at\":\"2026-09-21T04:00:00.000Z\"}",
  )
  let authorization = store_result_commit_evidence(
    "run_authorization",
    "{\"version\":\"actql-run-authorization/0.1\"," +
    "\"prepared_invocation_cid\":\"" +
    @publication.run_evidence_value_identity(prepared) +
    "\",\"execution_context_cid\":\"" +
    execution_context_cid +
    "\",\"host_policy_cid\":\"" +
    host_policy_cid +
    "\",\"decision\":\"allowed\"}",
  )
  let admission = @publication.admit_run_publication(
    template, prepared, authorization, plan,
  ).unwrap()
  let run_definition = @publication.issue_run_definition(
    admission,
    "scope",
    token + "-run",
    store_result_payload_cid(token + "-inputs"),
    "2026-09-20T00:00:00.000Z",
    "2026-09-21T04:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let observation = store_result_commit_evidence(
    "observation_set",
    "{\"version\":\"actql-observation-set/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @publication.run_evidence_value_identity(template) +
    "\",\"source_evidence_cids\":[]," +
    "\"captured_input_artifact_cids\":[]," +
    "\"consistency\":\"no_external_sources\"," +
    "\"capture_started_at\":null,\"capture_completed_at\":null," +
    "\"replayability\":{\"materialized\":false," +
    "\"availability_evidence_cids\":[]},\"data_policy_cid\":\"" +
    store_result_payload_cid(token + "-observation-policy") +
    "\"}",
  )
  let invocation = @publication.issue_run_invocation_from_originals(
    template,
    observation,
    @publication.NoModelSlots,
    @publication.NoContentGenerations,
    65536,
    4096,
    32,
  ).unwrap()
  let definition = @publication.result_definition_contract(
    @publication.prepare_result_definition(program_cid, "answer").unwrap(),
  )
  let row_wire = "[{\"value\":7}]"
  let schema_wire = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let rows_source = @source.parse_json(row_wire, {
    max_input_bytes: 65536,
    max_nodes: 4096,
    max_depth: 32,
  }).unwrap()
  let rows = @json.from_source(rows_source, 4096, 32, 65536) catch {
    _ => abort("invalid native publication rows fixture")
  }
  let relation_writer = @encode.hashing_writer(65536, 4096, 32) catch {
    _ => abort("invalid native publication Relation writer")
  }
  let logical_cid = try {
    @encode.begin_object(relation_writer)
    @encode.key(relation_writer, "sort")
    @encode.string_value(relation_writer, "relation")
    @encode.key(relation_writer, "value")
    @json.emit_value(rows, relation_writer)
    @encode.end_object(relation_writer)
    let (digest, _, _) = @encode.finish_hash_usage(relation_writer)
    "sha256:" + digest
  } catch {
    _ => abort("invalid native publication Relation identity")
  }
  let schema_cid = store_result_payload_cid(schema_wire)
  let data_policy_cid = store_result_payload_cid(token + "-data-policy")
  let authority_scope_cid = store_result_payload_cid(token + "-authority-scope")
  let evidence = @publication.issue_result_occurrence_evidence(
    definition,
    logical_cid,
    schema_cid,
    store_result_payload_cid(token + "-compute"),
    [],
    store_result_payload_cid(token + "-result-scope"),
    data_policy_cid,
    "actql-native-host",
    authority_scope_cid,
    65536,
    4096,
    32,
  ).unwrap()
  let ordering = @publication.result_ordering_evidence_contract(evidence)
  let derivation = @publication.result_ordering_derivation_contract(evidence)
  let retention = store_result_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    store_result_payload_cid(token + "-retention") +
    "\",\"effective_data_policy_cid\":\"" +
    data_policy_cid +
    "\",\"available_until\":\"2026-09-21T00:00:00.000Z\"," +
    "\"delete_by\":\"2026-09-22T00:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-22T00:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    store_result_payload_cid(token + "-metadata-policy") +
    "\",\"metadata_delete_by\":\"2026-09-23T00:00:00.000Z\"," +
    "\"clock_contract_cid\":\"" +
    store_result_payload_cid(token + "-clock") +
    "\"}",
  )
  let artifact = @publication.issue_complete_result_artifact(
    definition, invocation, evidence, retention, 1, 65536, 4096, 32,
  ).unwrap()
  let manifest = @publication.issue_result_manifest(
    run_definition,
    invocation,
    [definition],
    [artifact],
    65536,
    4096,
    32,
  ).unwrap()
  let journal = store_result_commit_evidence(
    "normalization_journal",
    "{\"version\":\"actql-normalization-journal/0.1\"," +
    "\"rule_catalog_cid\":\"" +
    store_result_payload_cid(token + "-rules") +
    "\",\"entries\":[]}",
  )
  let receipt = @publication.issue_effect_free_run_receipt(
    admission,
    run_definition,
    invocation,
    observation,
    [definition],
    [artifact],
    manifest,
    journal,
    [],
    [],
    [],
    [],
    [],
    65536,
    4096,
    32,
  ).unwrap()
  let snapshot = match
    @publication.admit_captured_result_snapshot(
      definition,
      artifact,
      row_wire,
      ["value"],
      65536,
      4096,
      32,
    ) {
    Ok(value) => value
    Err(@publication.CaptureIssuanceReferenceMismatch(field)) =>
      abort("native publication snapshot reference: " + field)
    Err(@publication.CaptureIssuanceInvalidRows(field)) =>
      abort("native publication snapshot rows: " + field)
    Err(@publication.CaptureIssuanceInvalidFields(field)) =>
      abort("native publication snapshot fields: " + field)
    Err(_) => abort("invalid native publication snapshot")
  }
  let authoring = store_result_commit_evidence(
    "authoring_context",
    "{\"version\":\"actql-authoring-context/0.1\"," +
    "\"program_definition_cid\":\"" +
    program_cid +
    "\",\"annotations\":[]}",
  )
  let captured_run = @publication.issue_effect_free_captured_run(
    run_definition,
    invocation,
    [definition],
    [artifact],
    manifest,
    receipt,
    [snapshot],
    [],
    authoring,
    [],
    65536,
    4096,
    32,
  ).unwrap()
  let codec_cid = store_result_payload_cid(token + "-codec")
  let payload_request = @payload.prepare_publication_payload_request(
    store_authority_cid,
    store_result_payload_cid(token + "-payload-attempt"),
    store_result_payload_cid(token + "-material"),
    @publication.publication_contract_identity(definition),
    logical_cid,
    schema_cid,
    @publication.publication_contract_identity(ordering),
    codec_cid,
    64L,
    1L,
  ).unwrap()
  let writer = store.begin_payload(payload_request).unwrap()
  writer.append(@utf8.encode(row_wire)).unwrap()
  let payload = writer.seal().unwrap()
  let binding = @publication.issue_durable_result_binding(
    run_definition,
    definition,
    invocation,
    artifact,
    ordering,
    retention,
    codec_cid,
    ["value"],
    schema_wire,
    payload.material_generation_cid,
    store_authority_cid,
    1,
    payload.generation.size,
    payload.physical_digest[7:].to_owned(),
    65536,
    4096,
    32,
  ).unwrap()
  let request = @publication.issue_publication_request(
    run_definition,
    [definition],
    "namespace_id",
    authority_scope_cid,
    store_result_payload_cid(token + "-publication-policy"),
    store_result_payload_cid(token + "-publication-target"),
    "2026-09-20T00:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let attempt = @publication.issue_publication_attempt(
    request,
    run_definition,
    token + "-publication-attempt",
    store_result_payload_cid(token + "-fence"),
    None,
    "2026-09-20T00:00:01.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let index = @publication.issue_public_index_entry(
    run_definition,
    invocation,
    manifest,
    receipt,
    captured_run,
    [binding],
    request,
    attempt,
    "2026-09-20T00:00:02.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  {
    run_definition,
    invocation,
    definitions: [definition],
    artifacts: [artifact],
    derivations: [derivation],
    orderings: [ordering],
    retentions: [retention],
    bindings: [binding],
    manifest,
    receipt,
    captured_run,
    request,
    attempt,
    index,
    payload_request,
    material_generation_cid: payload.material_generation_cid,
    schema_wire,
  }
}

///|
fn commit_store_result_fixture(
  store : @store.Store,
  fixture : NativePublicationCommitFixture,
) -> Result[@store.NativePublicationCommit, @store.NativePublicationStoreIssue] {
  store.with_publication_write(write => {
    commit_scoped_store_result_fixture(write, fixture)
  })
}

///|
fn commit_scoped_store_result_fixture(
  write : @store.NativePublicationWrite,
  fixture : NativePublicationCommitFixture,
) -> Result[@store.NativePublicationCommit, @store.NativePublicationStoreIssue] {
  write.commit_publication(
    fixture.run_definition,
    fixture.invocation,
    fixture.definitions,
    fixture.artifacts,
    fixture.derivations,
    fixture.orderings,
    fixture.retentions,
    fixture.bindings,
    [fixture.schema_wire],
    fixture.manifest,
    fixture.receipt,
    fixture.captured_run,
    fixture.request,
    fixture.attempt,
    fixture.index,
    65536,
    4096,
    32,
  )
}

///|
priv enum CombinedJournalProbe {
  CommittedManifest
  SplitPublicationDatabase
  SplitPublicationWal
}

///|
fn combined_result_manifest_work(
  host : InstalledArenaHost,
  sqlite : InstalledArenaSqliteLibrary,
  path : String,
  probe : CombinedJournalProbe,
) -> Bool raise {
  let library = sqlite.library.unwrap()
  let journal_root = @filesystem.open_root(path).unwrap()
  let store_ownership = journal_root
    .inspect_directory("store")
    .unwrap()
    .unwrap()
  let journal_name = @host.client_local_journal_database_filename()
  host.enter_domain_read(sqlite.domain).unwrap()
  let database = library
    .open_database_with_custody(path + "/" + journal_name, 65536L)
    .unwrap()
  host.leave_domain_read(sqlite.domain).unwrap()
  let generation = journal_root
    .inspect_generation(journal_name)
    .unwrap()
    .unwrap()
  let receiver : StoreWalReceiver = {
    host,
    domain: sqlite.domain,
    library,
    active: false,
    cleanup: false,
    sql: false,
    sql_entries: 0,
    normal_entries: 0,
    fail_cleanup_return: false,
    fail_normal_return: false,
    return_ack_pending: false,
    fail_cleanup_sql: false,
    cleanup_sql_recoveries: 0,
  }
  let original = store_wal_prepare_original(library, receiver, fn(
    receiver,
    library,
    tag,
  ) {
    store_wal_route(receiver, library, tag)
  })
  original.activate().unwrap()
  let authority = store_result_payload_cid("combined-manifest-authority")
  let open_store = () => {
    @store.open_original_local_store_with_custody(
      @store.CombinedJournal(
        (
          database,
          journal_root,
          { device: generation.device, inode: generation.inode, },
          @host.ClientPublicationClockConfirmation::new(),
        ),
      ),
      Some(original),
      path + "/store",
      authority,
      256L,
      8L,
      65536L,
      root_ownership=Some(store_ownership),
    )
  }
  let close_journal = fn() raise {
    original.enter_cleanup().unwrap()
    database.close_checked().unwrap()
    original.leave_store().unwrap()
    original.close_checked().unwrap()
    assert_false(database.matches_original_store_operation(original))
    journal_root.close().unwrap()
  }
  let legacy = @host.client_local_publication_database_filename()
  let legacy_name = match probe {
    CommittedManifest => None
    SplitPublicationDatabase => Some(legacy)
    SplitPublicationWal => Some(legacy + "-wal")
  }
  if legacy_name is Some(name) {
    let publication_root = @filesystem.open_root(path + "/store").unwrap()
    let writer = publication_root.create_writer("old-publication", 3L).unwrap()
    writer.append(b"old").unwrap()
    let retained = writer.seal(name).unwrap()
    writer.close_retaining_files().unwrap()
    guard open_store() is Err(@store.CleanupRequired(failure)) else {
      fail("combined Store accepted a lone legacy publication file")
    }
    guard failure.issue() is @store.UnknownStoreFormat(root) &&
      root == path + "/store" else {
      fail("expected the original format refusal for \{name}")
    }
    failure.retry_cleanup().unwrap()
    assert_eq(
      publication_root.inspect_generation(name).unwrap(),
      Some(retained),
    )
    publication_root.reclaim_generation(name, retained).unwrap()
    publication_root.close().unwrap()
    close_journal()
    return true
  }
  let store = open_store().unwrap()
  let fixture = store_result_commit_fixture(
    store, authority, "combined-manifest",
  )
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let preparation = @publication.start_effect_free_publication_commit_check(
    fixture.run_definition,
    fixture.invocation,
    fixture.definitions,
    fixture.artifacts,
    fixture.derivations,
    fixture.orderings,
    fixture.retentions,
    fixture.bindings,
    fixture.manifest,
    fixture.receipt,
    fixture.captured_run,
    fixture.request,
    fixture.attempt,
    fixture.index,
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
    1048576,
  )
  while !preparation.advance(32).unwrap().0 {
    ()
  }
  let view = preparation.finish_view().unwrap()
  let request = @publication.project_publication_request_context(
    fixture.request,
  ).unwrap()
  let plan = preparation
    .prepare_store_commit_rows(
      view,
      [fixture.schema_wire],
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .unwrap()
    .prepare_committed_publication(
      request,
      store_result_payload_cid("combined-manifest-context"),
      limits,
    )
    .unwrap()
  assert_true(
    store.journal_publication_current(database)
    is Err(@store.InvalidConfiguration),
  )
  let journal_write = database.enter_store_operation(Some(original)).unwrap()
  let read = journal_write.read_access()
  let inspect_manifest = () => {
    store.inspect_committed_result_manifest_in_original_read(
      read,
      request.namespace_id,
      request.authority_scope_cid,
      @publication.publication_contract_identity(fixture.run_definition),
      limits,
    )
  }
  let normal_entries = receiver.normal_entries
  assert_true(inspect_manifest().unwrap() is None)
  database.begin_journal_write().unwrap()
  let before_current = receiver.sql_entries
  assert_true(
    store.retained_data_current() is Err(@store.Database(@sqlite.Busy)),
  )
  store.journal_publication_current(database).unwrap()
  assert_eq(receiver.sql_entries, before_current)
  plan
  .apply(
    _ => @sqlite.InvalidName,
    @sqlite.Collision,
    (namespace_name, key, body) => {
      database.insert(namespace_name, key, body).map(_ => true)
    },
    (_, _, _) => Err(@sqlite.Collision),
  )
  .unwrap()
  database.commit_journal_write().unwrap()
  preparation.release_view(view).unwrap()
  let before_read = receiver.sql_entries
  let (index, manifest) = inspect_manifest().unwrap().unwrap()
  assert_eq(
    @publication.publication_contract_identity(manifest),
    @publication.publication_contract_identity(fixture.manifest),
  )
  assert_eq(
    @publication.public_index_manifest_result_names_json(
      index,
      manifest,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ).unwrap(),
    "[\"answer\"]",
  )
  assert_true(
    receiver.active && !receiver.sql && receiver.sql_entries > before_read,
  )
  assert_true(
    database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction),
  )
  assert_eq(receiver.normal_entries, normal_entries)
  let journal_read = @store.journal_publication_read_entry(database, read)
  let (scope, nested, nested_write) = journal_read
    .with_read(store, scoped => {
      scoped.retained_data_current().unwrap()
      Ok(
        (
          scoped,
          store.with_publication_read(_ => Ok(())),
          store.with_journal_publication_write(journal_write, _ => Ok(())),
        ),
      )
    })
    .unwrap()
  assert_true(scope.retained_data_current() is Err(@store.InvalidConfiguration))
  // The owning entry reaches SQLite on the same already-entered connection.
  assert_true(nested is Err(@store.Database(@sqlite.Physical(_))))
  assert_true(nested_write is Err(@store.CleanupPending))
  let (commit_scope, blocked) = store
    .with_journal_publication_write(journal_write, scoped => {
      Ok((scoped, store.with_journal_publication_read(read, _ => Ok(()))))
    })
    .unwrap()
  assert_true(blocked is Err(@store.CleanupPending))
  assert_eq(receiver.normal_entries, normal_entries)
  assert_true(
    scope.inspect_committed_publication(
      request.namespace_id,
      request.authority_scope_cid,
      @publication.publication_contract_identity(fixture.run_definition),
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Err(@store.InvalidConfiguration),
  )
  assert_true(
    commit_scoped_store_result_fixture(commit_scope, fixture)
    is Err(@store.InvalidConfiguration),
  )
  original.leave_store().unwrap()
  assert_true(inspect_manifest() is Err(@store.InvalidConfiguration))
  assert_true(
    journal_read.with_read(store, _ => Ok(()))
    is Err(@store.InvalidConfiguration),
  )
  assert_true(
    store.with_journal_publication_write(journal_write, scoped => {
      commit_scoped_store_result_fixture(scoped, fixture)
    })
    is Err(@store.InvalidConfiguration),
  )

  let nested_owned = store
    .with_publication_read(_ => Ok(store.with_publication_read(_ => Ok(()))))
    .unwrap()
  assert_true(nested_owned is Err(@store.CleanupPending))
  let selected = store
    .with_publication_read(fn(read) {
      read.resolve_committed_result(
        request.namespace_id,
        request.authority_scope_cid,
        @publication.publication_contract_identity(fixture.run_definition),
        "answer",
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
    })
    .unwrap()
    .unwrap()
  assert_eq(
    selected.read.result_artifact_cid,
    @publication.publication_contract_identity(fixture.artifacts[0]),
  )
  assert_eq(
    selected.read.material_generation_cid,
    fixture.material_generation_cid,
  )
  assert_true(store.close().unwrap())
  close_journal()
  true
}

///|
test "combined Journal Read observes committed Result names on its same SQLite connection" {
  store_wal_physical_case(
    false,
    combined_manifest_probe=Some(CommittedManifest),
  )
}

///|
test "combined Store refuses a leftover split Publication database" {
  store_wal_physical_case(
    false,
    combined_manifest_probe=Some(SplitPublicationDatabase),
  )
}

///|
test "combined Store refuses a leftover split Publication WAL" {
  store_wal_physical_case(
    false,
    combined_manifest_probe=Some(SplitPublicationWal),
  )
}

///|
test "successful formal Result acquisition survives lost original return until child ACK" {
  store_wal_physical_case(false, open_probe=6)
}

///|
fn store_result_return_work(
  library : @sqlite.Library,
  original : @sqlite.NativeStoreOperationOriginal,
  receiver : StoreWalReceiver,
  path : String,
) -> Bool raise {
  let authority = store_result_payload_cid("formal-return-authority")
  let store = @store.open_original_local_store_with_custody(
    @store.StandaloneJournal(library),
    Some(original),
    path,
    authority,
    256L,
    8L,
    65536L,
    diagnostic_ceiling=Some(256),
  ).unwrap()
  let fixture = store_result_commit_fixture(store, authority, "formal-return")
  commit_store_result_fixture(store, fixture).unwrap() |> ignore
  let grant = @publication.issue_result_read_grant(
    fixture.index,
    fixture.manifest,
    ["answer"],
    ["jsonl"],
    "principal",
    "download",
    store_result_payload_cid("ceiling"),
    64,
    1,
    "2026-09-21T00:00:00.000Z",
    store_result_payload_cid("authorization"),
    store_result_payload_cid("egress"),
    65536,
    512,
    16,
  ).unwrap()
  // All actual durable publication and grant checks precede the injected loss.
  // The body acquires its real Reader; only its SAME original return fails.
  receiver.fail_normal_return = true
  assert_true(
    store.begin_result_delivery(
      fixture.index,
      fixture.manifest,
      grant,
      fixture.retentions[0],
      fixture.bindings[0],
      fixture.material_generation_cid,
      "answer",
      "jsonl",
      "formal-return-delivery",
      "2026-09-20T01:00:00.000Z",
      fixture.schema_wire,
      ["value"],
      3,
      64,
      65536,
      512,
      16,
      64L,
    )
    is Err(@store.OperationRouting(None, _)),
  )
  let sql_before = receiver.sql_entries
  let normal_before = receiver.normal_entries
  assert_true(store.close() is Err(@store.CleanupPending))
  assert_true(original.close_checked() is Err(_))
  assert_true(library.close_checked() is Err(_))
  receiver.fail_cleanup_return = true
  assert_true(
    store.retry_pending_result_delivery_cleanup()
    is Err(@store.OperationRouting(_, _)),
  )
  assert_true(store.close() is Err(@store.CleanupPending))
  assert_eq(receiver.sql_entries, sql_before)
  assert_eq(receiver.normal_entries, normal_before)
  // Recovery returns the original flight, then closes the retained child only.
  // Neither acquisition, attempt/grant claiming nor SQL is replayed.
  assert_true(store.retry_pending_result_delivery_cleanup().unwrap())
  assert_false(store.retry_pending_result_delivery_cleanup().unwrap())
  assert_eq(receiver.sql_entries, sql_before)
  assert_eq(receiver.normal_entries, normal_before)
  assert_true(store.capacity_usage() is Err(_))
  assert_eq(store_wal_library_children(library), 1)
  assert_true(store.close().unwrap())
  original.close_checked().unwrap()
  original.primary_code() == 33 && original.cleanup_code() == 44
}
