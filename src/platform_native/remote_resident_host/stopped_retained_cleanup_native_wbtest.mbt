// Physical journal/receiver integration fixtures. Completion is issued by the
// shared protocol Owner; these tests do not claim Source/Compute execution or
// an OS process stop. The production CLI supplies the real exclusive slot.

///|
#borrow(root)
extern "C" fn cleanup_fail_root_sync(
  root : @filesystem.Root,
  failures : Int32,
) -> Unit = "actql_native_filesystem_test_fail_root_sync"

///|
struct StoppedCleanupFixture {
  admission : ResidentRunAdmission
  recorded : @publication.RecordedRunPublication
  producer_root : String
  journal : @journal.Journal
  receiver : @transfer_journal.Journal
  root : @filesystem.Root
  sqlite : @sqlite.Library
  journal_path : String
  receiver_path : String
  site : @site.ExecutionSite
  delegation : @resident.ResidentSiteDelegation
  producer : @remote.DispatchRequest
  consumer : @remote.DispatchRequest
  transfer : @transfer.RemoteTransferRequest
  cleanup_graph : @host.ClientRecordedSourceCleanup
  intent : @remote.RemoteRetainedInputIntent
  plan : @remote.RemoteRetainedInputPlan
  receipt : @transfer.RemoteTransferDestinationReceipt
}

///|
fn cleanup_cid(fill : String) -> String {
  "sha256:" + fill.repeat(64)
}

///|
fn cleanup_complete(
  journal : @journal.Journal,
  site : @site.ExecutionSite,
  request : @remote.DispatchRequest,
  manifest : @cleanup_manifest.PhysicalManifest,
  file_custody~ : @journal.NativeOutputFileCustody? = None,
  claimant~ : String? = None,
) -> (
  @remote.DispatchRecord,
  @remote.RemoteExecutionEvidence,
  @remote.RemoteManagedOutputSubject,
) {
  let scope = @remote.dispatch_request_execution_scope(request)
  let record = journal.accept(request).unwrap().1
  let capability = @remote.register_remote_execution_capability(
    site,
    scope[2],
    scope[3],
    scope[4],
    scope[5],
    scope[6],
  ).unwrap()
  let provisioning = @remote.prepare_begin_provisioning(record, capability).unwrap()
  match claimant {
    Some(value) => {
      guard journal.claim_start(provisioning, value) is Ok(@journal.Won) else {
        abort("fixture original start claim required")
      }
    }
    None => journal.commit_transition(provisioning).unwrap() |> ignore
  }
  journal
  .commit_transition(@remote.prepare_begin_remote_execution(record).unwrap())
  .unwrap()
  journal
  .commit_transition(@remote.prepare_confirm_native_settled(record).unwrap())
  .unwrap()
  let generation = "original-completed-material"
  let holding = @remote.remote_output_holding_evidence_cid(
    request,
    generation,
    manifest.referenced_bytes,
  ).unwrap()
  journal
  .commit_transition(
    @remote.prepare_retain_remote_output(record, generation, holding).unwrap(),
  )
  .unwrap()
  let measurement = @remote.prepare_remote_managed_output_measurement(
    1,
    0,
    0,
    0,
    [1],
    [1],
    [1],
    [1],
    [0],
    [1],
  ).unwrap()
  let subject = @remote.prepare_remote_managed_output_subject(
    @remote.dispatch_request_identity(request),
    generation,
    holding,
    cleanup_cid("6"),
    manifest.schema_contract_cid,
    manifest.view_contract_cid,
    manifest.codec_contract_cid,
    @cleanup_manifest.manifest_cid(manifest),
    @remote.remote_managed_output_measurement_cid(measurement),
    manifest.row_count,
    manifest.referenced_bytes,
  ).unwrap()
  let issuer = @remote.register_remote_evidence_issuer(
    site,
    scope[2],
    scope[3],
    scope[4],
    scope[5],
    @remote.remote_managed_output_evidence_kind(),
    scope[7],
  ).unwrap()
  let evidence = @remote.issue_remote_managed_output_evidence(
    issuer, record, subject,
  ).unwrap()
  journal
  .commit_evidence_transition(
    @remote.prepare_durable_execution_evidence(record, evidence).unwrap(),
    evidence,
    subject,
    measurement,
    file_custody~,
  )
  .unwrap()
  (record, evidence, subject)
}

///|
fn stopped_cleanup_fixture(
  name : String,
  producer_file~ : Bool = false,
  complete_consumer~ : Bool = true,
  borrow_input~ : Bool = true,
  producer_claim~ : Bool = false,
  deliver_consumer~ : Bool = true,
) -> StoppedCleanupFixture {
  let (sqlite_path, parent, files) = match cleanup_storage_configuration(name) {
    Ok(configuration) => configuration
    Err(message) => abort(message)
  }
  // The Native core runner owns this per-invocation namespace. These local
  // files do not need the HTTP harness's separate Store configuration.
  // Each case can preserve the same original occurrence without colliding
  // with another case's retained file under this invocation's private Root.
  let parent_root = @filesystem.open_root(parent).unwrap()
  parent_root.create_directory(name).unwrap() |> ignore
  let sqlite = @sqlite.load_library(sqlite_path).unwrap()
  let (admission, producer, wire, producer_binding, _) = resident_source_dispatch_fixture()
  let materials = rebuild_materials(admission, producer, wire).unwrap()
  let recorded = @publication.prepare_recorded_run_publication(
    materials.admission,
    materials.run_definition,
    @publication.prepare_result_definition(
      @host.prepared_client_identity(materials.prepared).program_definition_cid,
      "answer",
    ).unwrap(),
  ).unwrap()
  guard materials.compilation is @host.Tasks(compilation) else {
    abort("checked two-task compilation required")
  }
  let edge = @host.prepare_client_retained_input_edge(
    materials.prepared,
    compilation,
    materials.admission,
    materials.run_definition,
    1,
    0,
  ).unwrap()
  let scope = @remote.dispatch_request_execution_scope(producer)
  let authority = @remote.dispatch_request_journal_key(producer)[0]
  let site = @site.create_site(scope[0], 1, scope[2], 4, 4, 1048576L, 1048576L).unwrap()
  let stem = parent + "/" + name + "-" + @env.now().to_string()
  let journal_path = stem + ".site.sqlite3"
  let receiver_path = stem + ".transfer.sqlite3"
  let journal = @journal.open_journal(
    sqlite,
    journal_path,
    1048576L,
    @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1").unwrap(),
  ).unwrap()
  journal
  .retain_dispatch_envelope(
    producer,
    @remote.remote_poll_dispatch_materials_json(
      producer, producer_binding, wire,
    ).unwrap(),
  )
  .unwrap()
  let chunk = b"[{\"id\":3}]"
  // SHA-256 of these exact ten bytes, calculated independently of the Host.
  let chunk_cid = "sha256:7a4b037facb8a43d18989c0530806d5c8a3f23afd0c4be6bb7f4a0d2bf31b8bb"
  let manifest = @cleanup_manifest.admit(
    "actql-managed-physical-manifest/0.1",
    @host.client_retained_input_edge_schema_cid(edge),
    cleanup_cid("7"),
    cleanup_cid("8"),
    1,
    [chunk_cid],
    [chunk.length().to_int64()],
    [1],
    4,
    4096,
    1024L,
  ).unwrap()
  let file_custody = if producer_file {
    let occurrence = @remote.dispatch_request_identity(producer)[7:].to_owned()
    let file = @retained_file.begin_native_retained_task_file(
      files, occurrence, 1024L,
    ).unwrap()
    file.append("[{\"id\":3}]").unwrap()
    let cid = chunk_cid
    file.seal(cid, chunk.length()).unwrap()
    Some(
      @journal.prepare_native_output_file_custody(
        producer,
        occurrence,
        file.sealed_generation().unwrap(),
        cid,
        "original-completed-material",
        manifest,
      ).unwrap(),
    )
  } else {
    None
  }
  let (record, evidence, subject) = cleanup_complete(
    journal,
    site,
    producer,
    manifest,
    file_custody~,
    claimant=if producer_claim { Some("original-source-holder") } else { None },
  )
  let producer_owner = @host.prepare_client_retained_input_producer(
    edge, record, evidence, subject,
  ).unwrap()
  let transfer = @transfer.prepare_request(
    authority,
    name,
    @transfer.DirectStream,
    scope[0],
    1,
    scope[0],
    1,
    @remote.remote_managed_output_subject_projection(subject)[1],
    manifest,
    manifest.referenced_bytes,
    4102444800000L,
    cleanup_cid("a"),
    cleanup_cid("b"),
    cleanup_cid("c"),
  ).unwrap()
  let receiver = @transfer_journal.open_journal(
    sqlite, receiver_path, 1048576L, 4, 4096, 1024L,
  ).unwrap()
  let root = @filesystem.open_root(files).unwrap()
  @transfer_client.admit_durable_direct_destination(
    receiver, transfer, 1024L, 4L,
  ).unwrap()
  |> ignore
  @transfer_client.write_durable_direct_destination_chunk(
    receiver, root, transfer, 0, chunk,
  ).unwrap()
  |> ignore
  let committed = @transfer_client.commit_durable_direct_destination(
    receiver, root, transfer,
  ).unwrap()
  let receipt = receiver.inspect_destination_receipt(transfer).unwrap().unwrap()
  let current = @host.install_client_retained_input_owner_current(
    (key, generation, bundle) => {
      key == scope[0] && generation == "1" && bundle == scope[2]
    },
    () => authority,
    () => 1791200000000L,
    (_, _) => true,
  )
  let input = @host.prepare_client_retained_task_input(
    producer_owner, committed, receipt, "direct-destination", current, 100000,
  ).unwrap()
  let caller = @host.prepare_source_free_client_request_identity(
    materials.prepared,
    authority,
    "original-caller",
  ).unwrap()
  let consumer = @host.prepare_client_retained_task_dispatch(
    materials.prepared,
    compilation,
    materials.admission,
    materials.run_definition,
    caller,
    1,
    1,
    "original-consumer",
    {
      site_key: scope[0],
      site_generation: 1,
      runtime_bundle_cid: scope[2],
      connector_registration: scope[3],
      connector_revision: scope[4],
      strategy_revision: scope[5],
      obligations_cid: cleanup_cid("2"),
      budget_cid: @remote.dispatch_request_budget_cid(producer),
      grant_cid: scope[6],
      evidence_issuer_capability_cid: scope[7],
    },
    input,
    current,
  ).unwrap()
  let intent = @host.prepare_client_retained_input_intent(producer_owner, {
    destination_grant_cid: cleanup_cid("b"),
    route_capability_cid: cleanup_cid("c"),
    source_grant_cid: cleanup_cid("a"),
    transfer_attempt: name,
    transfer_expires_unix_ms: 4102444800000L,
    transfer_max_bytes: manifest.referenced_bytes,
  }).unwrap()
  let plan = @remote.prepare_remote_retained_input_plan(
    intent, subject, evidence, transfer,
  ).unwrap()
  guard admission.source is Some((source_ref, source_contract)) else {
    abort("original Source contract required")
  }
  let cleanup_graph = @host.admit_recorded_client_source_cleanup_graph(
    wire,
    @remote.dispatch_request_task_scope(producer).0,
    recorded,
    admission.expressions,
    admission.operations,
    admission.limits,
    source_ref,
    source_contract,
  ).unwrap()
  if deliver_consumer {
    journal
    .retain_dispatch_envelope(
      consumer,
      @remote.remote_poll_dispatch_materials_json(
        consumer,
        @host.client_retained_task_input_binding(input),
        wire,
      ).unwrap(),
    )
    .unwrap()
    if complete_consumer {
      cleanup_complete(journal, site, consumer, manifest) |> ignore
    } else {
      journal.accept(consumer).unwrap() |> ignore
    }
  }
  if borrow_input {
    receiver
    .acquire_destination_reader(
      transfer,
      receipt,
      @remote.dispatch_request_identity(consumer),
    )
    .unwrap()
    |> ignore
  }
  {
    admission,
    recorded,
    producer_root: files,
    journal,
    receiver,
    root,
    sqlite,
    journal_path,
    receiver_path,
    site,
    delegation: {
      coordinator_authority: authority,
      site_key: scope[0],
      runtime_bundle_cid: scope[2],
      connector_registration: scope[3],
      connector_revision: scope[4],
      strategy_revision: scope[5],
      grant_cid: scope[6],
      evidence_issuer_capability_cid: scope[7],
      budget_cids: [@remote.dispatch_request_budget_cid(producer)],
    },
    producer,
    consumer,
    transfer,
    receipt,
    cleanup_graph,
    intent,
    plan,
  }
}

///|
fn stopped_cleanup_apply(
  f : StoppedCleanupFixture,
  current : () -> Bool,
) -> Result[Unit, ResidentStoppedRetainedCleanupIssue] {
  reclaim_stopped_resident_retained_input(
    f.journal,
    f.site,
    f.delegation,
    @remote.dispatch_request_attempt_identity(f.producer).unwrap(),
    @remote.dispatch_request_attempt_identity(f.consumer).unwrap(),
    f.receiver,
    f.root,
    {
      max_binding_bytes: 100000,
      max_chunks: 4,
      max_manifest_bytes: 4096,
      max_referenced_bytes: 1024L,
    },
    current,
  )
}

///|
fn stopped_cleanup_reopen(
  f : StoppedCleanupFixture,
) -> StoppedCleanupFixture raise {
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
  {
    ..f,
    journal: @journal.open_journal(
      f.sqlite,
      f.journal_path,
      1048576L,
      @remote.create_site_dispatch_journal(f.site, "actql-remote-site/0.1").unwrap(),
    ).unwrap(),
    receiver: @transfer_journal.open_journal(
      f.sqlite,
      f.receiver_path,
      1048576L,
      4,
      4096,
      1024L,
    ).unwrap(),
  }
}

///|
test "stopped retained cleanup keeps borrow before confirmed stop and retries after reopen" {
  let f = stopped_cleanup_fixture("stop-before-return")
  assert_true(stopped_cleanup_apply(f, () => false) is Err(NotCurrent))
  f.receiver
  .validate_destination_reader(
    f.transfer,
    f.receipt,
    @remote.dispatch_request_identity(f.consumer),
  )
  .unwrap()
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
    10L,
  )
  let f = stopped_cleanup_reopen(f)
  stopped_cleanup_apply(f, () => true).unwrap()
  assert_eq(f.receiver.destination_capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_objects,
    0L,
  )
  stopped_cleanup_apply(f, () => true).unwrap()
  // Physical receiver cleanup alone never fabricates formal task release.
  assert_false(
    @remote.remote_runtime_record_released(
      f.journal.require(f.consumer).unwrap(),
    ),
  )
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "stopped retained cleanup returns only the original reader and retains another borrow" {
  let f = stopped_cleanup_fixture("other-reader")
  f.receiver
  .acquire_destination_reader(f.transfer, f.receipt, "other-original-reader")
  .unwrap()
  |> ignore
  assert_true(
    stopped_cleanup_apply(f, () => true)
    is Err(Transfer(@transfer_client.Durable(@transfer_journal.MaterialInUse))),
  )
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
    10L,
  )
  f.receiver
  .validate_destination_reader(f.transfer, f.receipt, "other-original-reader")
  .unwrap()
  assert_true(
    f.receiver.validate_destination_reader(
      f.transfer,
      f.receipt,
      @remote.dispatch_request_identity(f.consumer),
    )
    is Err(_),
  )
  let f = stopped_cleanup_reopen(f)
  assert_true(
    f.receiver
    .release_destination_reader(f.transfer, f.receipt, "other-original-reader")
    .unwrap(),
  )
  stopped_cleanup_apply(f, () => true).unwrap()
  assert_eq(f.receiver.destination_capacity_usage().unwrap().reserved_bytes, 0L)
  stopped_cleanup_apply(f, () => true).unwrap()
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "stopped retained cleanup retains reservation through physical sync failure and retry" {
  let f = stopped_cleanup_fixture("sync-retry")
  cleanup_fail_root_sync(f.root, 1)
  assert_true(
    stopped_cleanup_apply(f, () => true)
    is Err(Transfer(@transfer_client.Destination(_))),
  )
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
    10L,
  )
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_objects,
    1L,
  )
  let f = stopped_cleanup_reopen(f)
  stopped_cleanup_apply(f, () => true).unwrap()
  assert_eq(f.receiver.destination_capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_objects,
    0L,
  )
  stopped_cleanup_apply(f, () => true).unwrap()
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
fn stopped_cleanup_saved(
  f : StoppedCleanupFixture,
  current : () -> Bool,
) -> () -> Bool {
  prepare_resident_saved_input_cleanup(
    f.journal,
    f.receiver,
    Some(f.root),
    f.admission,
    f.consumer,
    1024L,
    current,
  )
  .unwrap()
  .unwrap()
}

///|
test "historical input cleanup admits accepted occurrence without creating a reader" {
  let f = stopped_cleanup_fixture(
    "accepted-without-reader",
    complete_consumer=false,
    borrow_input=false,
  )
  let original_revision = @remote.dispatch_record_revision(
    f.journal.require(f.consumer).unwrap(),
  )
  let cleanup = stopped_cleanup_saved(f, () => true)
  assert_true(cleanup())
  assert_true(cleanup())
  assert_eq(f.receiver.destination_capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(
    f.receiver.release_destination_reader(
      f.transfer,
      f.receipt,
      @remote.dispatch_request_identity(f.consumer),
    )
    is Err(@transfer_journal.Physical(@sqlite.NotFound)),
  )
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    original_revision,
  )
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "historical input cleanup requires stop and retries the original accepted borrow" {
  let f = stopped_cleanup_fixture("accepted-stop", complete_consumer=false)
  let current = Ref(false)
  let cleanup = stopped_cleanup_saved(f, () => current.val)
  assert_false(cleanup())
  f.receiver
  .validate_destination_reader(
    f.transfer,
    f.receipt,
    @remote.dispatch_request_identity(f.consumer),
  )
  .unwrap()
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
    10L,
  )
  current.val = true
  assert_true(cleanup())
  assert_true(cleanup())
  assert_eq(f.receiver.destination_capacity_usage().unwrap().reserved_bytes, 0L)
  assert_false(
    @remote.remote_runtime_record_released(
      f.journal.require(f.consumer).unwrap(),
    ),
  )
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "historical input cleanup rechecks stop between reader return and reclaim" {
  let f = stopped_cleanup_fixture(
    "accepted-stop-revoked",
    complete_consumer=false,
  )
  let calls = Ref(0)
  let restored = Ref(false)
  let cleanup = stopped_cleanup_saved(f, () => {
    calls.val = calls.val + 1
    restored.val || calls.val == 1
  })
  assert_false(cleanup())
  assert_eq(calls.val, 2)
  assert_true(
    f.receiver.validate_destination_reader(
      f.transfer,
      f.receipt,
      @remote.dispatch_request_identity(f.consumer),
    )
    is Err(_),
  )
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
    10L,
  )
  restored.val = true
  assert_true(cleanup())
  assert_eq(f.receiver.destination_capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(cleanup())
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "stopped retained cleanup retries original custody after task release and reconstruction" {
  let f = stopped_cleanup_fixture("released-cleanup-retry")
  stopped_cleanup_apply(f, () => true).unwrap()
  for request in [f.producer, f.consumer] {
    let record = f.journal.require(request).unwrap()
    f.journal
    .commit_transition(@remote.prepare_begin_remote_release(record).unwrap())
    .unwrap()
    f.journal
    .commit_transition(@remote.prepare_confirm_remote_release(record).unwrap())
    .unwrap()
  }
  let f = stopped_cleanup_reopen(f)
  let revisions = [
    @remote.dispatch_record_revision(f.journal.require(f.producer).unwrap()),
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
  ]
  assert_true(stopped_cleanup_apply(f, () => false) is Err(NotCurrent))
  for _ in 0..<2 {
    stopped_cleanup_apply(f, () => true).unwrap()
    assert_eq(
      f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
    assert_eq(
      f.receiver.destination_capacity_usage().unwrap().reserved_objects,
      0L,
    )
  }
  assert_eq(
    [
      @remote.dispatch_record_revision(f.journal.require(f.producer).unwrap()),
      @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    ],
    revisions,
  )
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
fn stopped_source_cleanup_apply(
  f : StoppedCleanupFixture,
  current : () -> Bool,
  recorded~ : Bool = false,
) -> Result[
  @host.ClientRetainedSourceCleanup,
  ResidentStoppedSourceCleanupIssue,
] {
  reclaim_stopped_resident_source_output(
    f.journal,
    f.admission,
    f.site,
    f.delegation,
    @remote.dispatch_request_attempt_identity(f.producer).unwrap(),
    @remote.dispatch_request_attempt_identity(f.consumer).unwrap(),
    f.receiver,
    f.root,
    f.producer_root,
    {
      max_binding_bytes: 100000,
      max_chunks: 4,
      max_manifest_bytes: 4096,
      max_referenced_bytes: 1024L,
    },
    current,
    recorded=if recorded { Some(f.recorded) } else { None },
  )
}

///|
test "stopped branched Source keeps the original holder and has no input to return" {
  let (sqlite_path, parent, _) = cleanup_storage_configuration(
    "branched-source-holder",
  ).unwrap()
  let sqlite = @sqlite.load_library(sqlite_path).unwrap()
  let (admission, request, wire, binding, _) = resident_source_dispatch_fixture(
    document=retained_fanout_document,
  )
  let scope = @remote.dispatch_request_execution_scope(request)
  let site = @site.create_site(scope[0], 1, scope[2], 4, 4, 1048576L, 1048576L).unwrap()
  let open = () => {
    @journal.open_journal(
      sqlite,
      parent + "/branched-source-holder.site.sqlite3",
      1048576L,
      @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1").unwrap(),
    ).unwrap()
  }
  let journal = open()
  journal
  .retain_dispatch_envelope(
    request,
    @remote.remote_poll_dispatch_materials_json(request, binding, wire).unwrap(),
  )
  .unwrap()
  let (_, record) = journal.accept(request).unwrap()
  let capability = @remote.register_remote_execution_capability(
    site,
    scope[2],
    scope[3],
    scope[4],
    scope[5],
    scope[6],
  ).unwrap()
  let start = @remote.prepare_begin_provisioning(record, capability).unwrap()
  assert_true(journal.claim_start(start, "branched-source") is Ok(@journal.Won))
  let revision = @remote.dispatch_record_revision(
    journal.require(request).unwrap(),
  )
  assert_true(journal.close())
  let reopened = open()
  let receiver = @transfer_journal.open_journal(
    sqlite,
    parent + "/branched-source-holder.transfer.sqlite3",
    1048576L,
    4,
    4096,
    1024L,
  ).unwrap()
  assert_eq(
    resident_holder_process_hold_identity(
      reopened,
      admission,
      @remote.dispatch_request_attempt_identity(request).unwrap(),
      "branched-source",
    ).unwrap(),
    "runtime-process:resident-holder:branched-source",
  )
  assert_true(
    prepare_resident_saved_input_cleanup(
      reopened,
      receiver,
      None,
      admission,
      request,
      1024L,
      () => false,
    )
    is Ok(None),
  )
  assert_eq(
    @remote.dispatch_record_revision(reopened.require(request).unwrap()),
    revision,
  )
  assert_true(reopened.start_claimant(request) is Ok(Some("branched-source")))
  assert_true(reopened.close())
  assert_true(receiver.close())
}

///|
test "recorded Source release role retains physical custody and requires original claimant" {
  let f = stopped_cleanup_fixture(
    "recorded-release-role",
    producer_file=true,
    producer_claim=true,
  )
  let revision = @remote.dispatch_record_revision(
    f.journal.require(f.producer).unwrap(),
  )
  let attempt = @remote.dispatch_request_attempt_identity(f.producer).unwrap()
  assert_true(
    prepare_resident_saved_input_cleanup(
      f.journal,
      f.receiver,
      Some(f.root),
      f.admission,
      f.producer,
      1024L,
      () => false,
      recorded_source=Some(f.recorded),
    )
    is Ok(None),
  )
  assert_eq(
    resident_holder_process_hold_identity(
      f.journal,
      f.admission,
      attempt,
      "original-source-holder",
      recorded_source=Some(f.recorded),
    ).unwrap(),
    "runtime-process:resident-holder:original-source-holder",
  )
  for wrong in ["", "replacement-holder"] {
    assert_true(
      resident_holder_process_hold_identity(
        f.journal,
        f.admission,
        attempt,
        wrong,
        recorded_source=Some(f.recorded),
      )
      is Err(Refused(@resident.NotCurrent)),
    )
  }
  assert_true(
    prepare_resident_saved_input_cleanup(
      f.journal,
      f.receiver,
      Some(f.root),
      f.admission,
      f.consumer,
      1024L,
      () => false,
      recorded_source=Some(f.recorded),
    )
    is Err(Refused(@resident.ForeignSource)),
  )
  let foreign = {
    ..f.admission,
    source: Some(("connector://foreign/r#v", cleanup_cid("f"))),
  }
  assert_true(
    prepare_resident_saved_input_cleanup(
      f.journal,
      f.receiver,
      Some(f.root),
      foreign,
      f.producer,
      1024L,
      () => false,
      recorded_source=Some(f.recorded),
    )
    is Err(Refused(@resident.ForeignSource)),
  )
  // Cleanup role projection is not stop, physical reclaim or formal release.
  let custody = @journal.recovered_site_dispatch_file_custody(
    f.journal.observation(f.producer).unwrap(),
  ).unwrap()
  assert_true(
    f.root.verify_generation(
      "output-" + @journal.native_output_file_custody_occurrence(custody),
      @journal.native_output_file_custody_generation(custody),
    ),
  )
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.producer).unwrap()),
    revision,
  )
  assert_false(
    @remote.remote_runtime_record_released(
      f.journal.require(f.producer).unwrap(),
    ),
  )
  assert_eq(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
    10L,
  )
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "stopped Source cleanup waits for consumer release and receiver retry before reclaiming the original file" {
  let f = stopped_cleanup_fixture("sole-source-cleanup", producer_file=true)
  let observation = f.journal.observation(f.producer).unwrap()
  let custody = @journal.recovered_site_dispatch_file_custody(observation).unwrap()
  let name = "output-" + @journal.native_output_file_custody_occurrence(custody)
  let generation = @journal.native_output_file_custody_generation(custody)
  assert_true(stopped_source_cleanup_apply(f, () => false) is Err(NotCurrent))
  assert_true(
    stopped_source_cleanup_apply(f, () => true) is Err(ConsumerReleasePending),
  )
  assert_true(f.root.verify_generation(name, generation))
  let consumer = f.journal.require(f.consumer).unwrap()
  f.journal
  .commit_transition(@remote.prepare_begin_remote_release(consumer).unwrap())
  .unwrap()
  f.journal
  .commit_transition(@remote.prepare_confirm_remote_release(consumer).unwrap())
  .unwrap()
  let f = stopped_cleanup_reopen(f)
  let revision = @remote.dispatch_record_revision(
    f.journal.require(f.producer).unwrap(),
  )
  cleanup_fail_root_sync(f.root, 1)
  assert_true(stopped_source_cleanup_apply(f, () => true) is Err(Receiver(_)))
  assert_true(f.root.verify_generation(name, generation))
  assert_true(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes > 0L,
  )
  for _ in 0..<2 {
    let confirmed = stopped_source_cleanup_apply(f, () => true).unwrap()
    let (producer, consumer) = @host.client_retained_source_cleanup_requests(
      confirmed,
    )
    assert_eq(
      @remote.dispatch_request_identity(producer),
      @remote.dispatch_request_identity(f.producer),
    )
    assert_eq(
      @remote.dispatch_request_identity(consumer),
      @remote.dispatch_request_identity(f.consumer),
    )
    assert_true(f.root.inspect_generation(name) is Ok(None))
    assert_eq(
      f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
    assert_eq(
      f.receiver.destination_capacity_usage().unwrap().reserved_objects,
      0L,
    )
    assert_eq(
      @remote.dispatch_record_revision(f.journal.require(f.producer).unwrap()),
      revision + 1,
    )
    assert_true(
      @remote.dispatch_record_state(f.journal.require(f.producer).unwrap()).2
      is CleanupReleasing,
    )
    assert_false(
      @remote.remote_runtime_record_released(
        f.journal.require(f.producer).unwrap(),
      ),
    )
    assert_true(
      @journal.recovered_site_dispatch_file_custody(
        f.journal.observation(f.producer).unwrap(),
      )
      is Some(_),
    )
  }
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "recorded Source cleanup waits for consumer release and receiver retry after journal reconstruction" {
  let f = stopped_cleanup_fixture("recorded-source-cleanup", producer_file=true)
  let observation = f.journal.observation(f.producer).unwrap()
  let custody = @journal.recovered_site_dispatch_file_custody(observation).unwrap()
  let name = "output-" + @journal.native_output_file_custody_occurrence(custody)
  let generation = @journal.native_output_file_custody_generation(custody)
  assert_true(
    stopped_source_cleanup_apply(f, () => false, recorded=true)
    is Err(NotCurrent),
  )
  assert_true(
    stopped_source_cleanup_apply(f, () => true, recorded=true)
    is Err(ConsumerReleasePending),
  )
  assert_true(f.root.verify_generation(name, generation))
  let consumer = f.journal.require(f.consumer).unwrap()
  f.journal
  .commit_transition(@remote.prepare_begin_remote_release(consumer).unwrap())
  .unwrap()
  f.journal
  .commit_transition(@remote.prepare_confirm_remote_release(consumer).unwrap())
  .unwrap()
  let f = stopped_cleanup_reopen(f)
  let revision = @remote.dispatch_record_revision(
    f.journal.require(f.producer).unwrap(),
  )
  cleanup_fail_root_sync(f.root, 1)
  assert_true(
    stopped_source_cleanup_apply(f, () => true, recorded=true)
    is Err(Receiver(_)),
  )
  assert_true(f.root.verify_generation(name, generation))
  assert_true(
    f.receiver.destination_capacity_usage().unwrap().reserved_bytes > 0L,
  )
  for _ in 0..<2 {
    let confirmed = stopped_source_cleanup_apply(f, () => true, recorded=true).unwrap()
    let (producer, consumer) = @host.client_retained_source_cleanup_requests(
      confirmed,
    )
    assert_eq(
      @remote.dispatch_request_identity(producer),
      @remote.dispatch_request_identity(f.producer),
    )
    assert_eq(
      @remote.dispatch_request_identity(consumer),
      @remote.dispatch_request_identity(f.consumer),
    )
    assert_true(f.root.inspect_generation(name) is Ok(None))
    assert_eq(
      f.receiver.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
    assert_eq(
      f.receiver.destination_capacity_usage().unwrap().reserved_objects,
      0L,
    )
    assert_eq(
      @remote.dispatch_record_revision(f.journal.require(f.producer).unwrap()),
      revision + 1,
    )
    assert_true(
      @remote.dispatch_record_state(f.journal.require(f.producer).unwrap()).2
      is CleanupReleasing,
    )
    assert_false(
      @remote.remote_runtime_record_released(
        f.journal.require(f.producer).unwrap(),
      ),
    )
    assert_true(
      @journal.recovered_site_dispatch_file_custody(
        f.journal.observation(f.producer).unwrap(),
      )
      is Some(_),
    )
  }
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "completed successor projection keeps exact checked producer after journal reopen" {
  let f = stopped_cleanup_fixture("completed-successor-projection")
  let before = @remote.dispatch_record_revision(
    f.journal.require(f.consumer).unwrap(),
  )
  let at = "2026-10-06T00:00:00.000Z"
  let expected = @remote.dispatch_request_identity(f.producer)
  assert_eq(
    resident_completed_consumer_producer_identity(
      f.journal,
      f.admission,
      f.consumer,
      at,
    ).unwrap(),
    expected,
  )
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    before,
  )
  assert_true(f.journal.close())
  let reopened = @journal.open_journal(
    f.sqlite,
    f.journal_path,
    1048576L,
    @remote.create_site_dispatch_journal(f.site, "actql-remote-site/0.1").unwrap(),
  ).unwrap()
  assert_eq(
    resident_completed_consumer_producer_identity(
      reopened,
      f.admission,
      f.consumer,
      at,
    ).unwrap(),
    expected,
  )
  assert_eq(
    @remote.dispatch_record_revision(reopened.require(f.consumer).unwrap()),
    before,
  )
  let saved_admission = resident_saved_source_admission(
    reopened,
    { ..f.admission, source: None, },
    @remote.dispatch_request_attempt_identity(f.producer).unwrap(),
  ).unwrap()
  assert_eq(saved_admission.source, f.admission.source)
  assert_true(reopened.close())
  assert_true(f.receiver.close())
}

///|
test "completed successor projection refuses uncompleted and foreign Source custody" {
  let f = stopped_cleanup_fixture(
    "completed-successor-uncompleted",
    complete_consumer=false,
  )
  assert_true(
    resident_completed_consumer_producer_identity(
      f.journal,
      f.admission,
      f.consumer,
      "2026-10-06T00:00:00.000Z",
    )
    is Err(_),
  )
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
  let completed = stopped_cleanup_fixture("completed-successor-foreign")
  assert_true(
    resident_completed_consumer_producer_identity(
      completed.journal,
      {
        ..completed.admission,
        source: Some(("connector://foreign/main/r#v", cleanup_cid("f"))),
      },
      completed.consumer,
      "2026-10-06T00:00:00.000Z",
    )
    is Err(_),
  )
  assert_true(
    resident_completed_consumer_producer_identity(
      completed.journal,
      completed.admission,
      completed.consumer,
      "2100-01-01T00:00:00.000Z",
    )
    is Err(_),
  )
  assert_true(
    resident_completed_consumer_producer_identity(
      completed.journal,
      completed.admission,
      completed.producer,
      "2026-10-06T00:00:00.000Z",
    )
    is Err(_),
  )
  assert_true(completed.journal.close())
  assert_true(completed.receiver.close())
}

///|
test "pending Output survives holder loss until formal release and retries the same cleanup" {
  let mut f = stopped_cleanup_fixture("pending-output-custody")
  let authority = cleanup_cid("1")
  let store_path = f.producer_root + "/publication"
  f.root.create_directory("publication").unwrap() |> ignore
  let open = () => {
    @publication_store.open_store(
      f.sqlite,
      store_path,
      authority,
      1024L,
      4L,
      65536L,
    ).unwrap()
  }
  let payload = @payload.prepare_publication_payload_request(
    authority,
    cleanup_cid("2"),
    cleanup_cid("3"),
    cleanup_cid("4"),
    cleanup_cid("5"),
    cleanup_cid("6"),
    cleanup_cid("7"),
    cleanup_cid("8"),
    32L,
    1L,
  ).unwrap()
  let key = @payload.publication_payload_request_identity(payload)
  let body = output_intent_body(
    @remote.dispatch_request_attempt_identity(f.consumer).unwrap(),
    @remote.dispatch_request_identity(f.consumer),
    @payload.publication_payload_request_json(payload).unwrap(),
  )
  f.journal.retain_output_intent(key, body).unwrap()
  let store = open()
  let writer = store.begin_payload(payload).unwrap()
  writer.append(b"[{\"id\":3}]\n").unwrap()
  writer.seal().unwrap() |> ignore
  assert_true(reclaim_resident_output_intents(f.journal, store) is Ok(1))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  assert_true(store.reconcile_payload(payload).unwrap() is Some(_))
  assert_eq(f.journal.pending_output_intents().unwrap().length(), 1)
  store.close().unwrap() |> ignore
  f = stopped_cleanup_reopen(f)
  let store = open()
  assert_true(reclaim_resident_output_intents(f.journal, store) is Ok(1))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  let active_revision = @remote.dispatch_record_revision(
    f.journal.require(f.consumer).unwrap(),
  )
  assert_true(
    begin_resident_output_release(f.journal, f.delegation, 2, f.consumer)
    is Err(OutputForeign),
  )
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    active_revision,
  )
  assert_true(
    begin_resident_output_release(
      f.journal,
      { ..f.delegation, grant_cid: cleanup_cid("0"), },
      1,
      f.consumer,
    )
    is Err(OutputForeign),
  )
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    active_revision,
  )
  // A real competing SQLite writer prevents the release intent from committing.
  let blocker = f.sqlite.open_database(f.journal_path, 1048576L).unwrap()
  blocker.begin_immediate().unwrap()
  assert_true(
    begin_resident_output_release(f.journal, f.delegation, 1, f.consumer)
    is Err(OutputJournal(_)),
  )
  assert_true(reclaim_resident_output_intents(f.journal, store) is Ok(1))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  blocker.rollback().unwrap()
  blocker.close_checked().unwrap()
  begin_resident_output_release(f.journal, f.delegation, 1, f.consumer).unwrap()
  let releasing = f.journal.require(f.consumer).unwrap()
  let release_revision = @remote.dispatch_record_revision(releasing)
  assert_true(@remote.dispatch_record_state(releasing).2 is CleanupReleasing)
  begin_resident_output_release(f.journal, f.delegation, 1, f.consumer).unwrap()
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    release_revision,
  )
  assert_eq(f.journal.pending_output_intents().unwrap().length(), 1)
  store.close().unwrap() |> ignore
  f = stopped_cleanup_reopen(f)
  let store = open()
  // Holder/controller reconstruction uses the saved release and exact payload.
  begin_resident_output_release(f.journal, f.delegation, 1, f.consumer).unwrap()
  assert_eq(
    @remote.dispatch_record_revision(f.journal.require(f.consumer).unwrap()),
    release_revision,
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  let reader = store
    .open_payload_reader(
      @payload.publication_payload_material_identity(payload),
    )
    .unwrap()
  // A held reader keeps physical cleanup pending even after release begins.
  assert_true(
    reclaim_resident_output_intents(f.journal, store)
    is Err(OutputPayloadStore(@publication_store.ReaderBusy)),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  assert_eq(f.journal.pending_output_intents().unwrap().length(), 1)
  reader.close().unwrap() |> ignore
  assert_true(reclaim_resident_output_intents(f.journal, store) is Ok(0))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(f.journal.pending_output_intents().unwrap().length(), 0)
  assert_true(reclaim_resident_output_intents(f.journal, store) is Ok(0))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(
    output_intent_release_started(
      f.journal,
      output_intent_body(
        "foreign-attempt",
        @remote.dispatch_request_identity(f.consumer),
        "",
      ),
    )
    is Err(OutputForeign),
  )
  store.close().unwrap() |> ignore
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}

///|
test "selected stopped release retries exact Output without reclaiming another releasing attempt" {
  let mut f = stopped_cleanup_fixture("selected-output-release")
  f.root.create_directory("publication").unwrap() |> ignore
  let authority = cleanup_cid("1")
  let open = () => {
    @publication_store.open_store(
      f.sqlite,
      f.producer_root + "/publication",
      authority,
      1024L,
      4L,
      65536L,
    ).unwrap()
  }
  let payload = fn(tag : String, request : @remote.DispatchRequest) {
    let payload = @payload.prepare_publication_payload_request(
      authority,
      cleanup_cid(tag),
      cleanup_cid(tag),
      cleanup_cid("4"),
      cleanup_cid("5"),
      cleanup_cid("6"),
      cleanup_cid("7"),
      cleanup_cid("8"),
      32L,
      1L,
    ).unwrap()
    f.journal
    .retain_output_intent(
      @payload.publication_payload_request_identity(payload),
      output_intent_body(
        @remote.dispatch_request_attempt_identity(request).unwrap(),
        @remote.dispatch_request_identity(request),
        @payload.publication_payload_request_json(payload).unwrap(),
      ),
    )
    .unwrap()
    payload
  }
  let producer_payload = payload("a", f.producer)
  let consumer_payload = payload("b", f.consumer)
  let store = open()
  for request in [producer_payload, consumer_payload] {
    let writer = store.begin_payload(request).unwrap()
    writer.append(b"[{\"id\":3}]\n").unwrap()
    writer.seal().unwrap() |> ignore
  }
  // A stopped holder alone cannot authorize cleanup.
  assert_true(
    reclaim_resident_dispatch_output_intents(f.journal, store, f.consumer)
    is Ok(1),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  begin_resident_output_release(f.journal, f.delegation, 1, f.producer).unwrap()
  begin_resident_output_release(f.journal, f.delegation, 1, f.consumer).unwrap()
  let reader = store
    .open_payload_reader(
      @payload.publication_payload_material_identity(consumer_payload),
    )
    .unwrap()
  assert_true(
    reclaim_resident_dispatch_output_intents(f.journal, store, f.consumer)
    is Err(OutputPayloadStore(@publication_store.ReaderBusy)),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  assert_eq(f.journal.pending_output_intents().unwrap().length(), 2)
  reader.close().unwrap() |> ignore
  store.close().unwrap() |> ignore
  f = stopped_cleanup_reopen(f)
  let store = open()
  assert_true(
    reclaim_resident_dispatch_output_intents(f.journal, store, f.consumer)
    is Ok(0),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  assert_true(store.reconcile_payload(producer_payload).unwrap() is Some(_))
  let pending = f.journal.pending_output_intents().unwrap()
  assert_eq(pending.length(), 1)
  assert_eq(
    pending[0].0,
    @payload.publication_payload_request_identity(producer_payload),
  )
  assert_true(
    reclaim_resident_dispatch_output_intents(f.journal, store, f.consumer)
    is Ok(0),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  assert_true(
    reclaim_resident_dispatch_output_intents(f.journal, store, f.producer)
    is Ok(0),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(f.journal.pending_output_intents().unwrap().length(), 0)
  store.close().unwrap() |> ignore
  assert_true(f.journal.close())
  assert_true(f.receiver.close())
}
