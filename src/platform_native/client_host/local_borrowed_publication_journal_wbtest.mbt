///|
type BorrowedDestinationCloseCheck = (
  @transfer_journal.Journal,
  @filesystem.Root,
  @transfer.RemoteTransferRequest,
  @transfer.RemoteTransferDestinationReceipt,
) -> Unit raise

///|
#cfg(target="js")
priv struct BorrowedDestinationReaderProbe {
  mut armed : Bool
  mut descriptor : Int32?
  mut closes : Int32
  mut physical_closed : Bool
}

///|
#cfg(target="native")
fn borrowed_publication_test_root() -> (
  String,
  @filesystem.Root,
  @filesystem.LocalRootPrimitives?,
  BorrowedDestinationCloseCheck?,
) {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  (path, @filesystem.open_root(path).unwrap(), None, None)
}

///|
#cfg(target="js")
fn borrowed_publication_test_root() -> (
  String,
  @filesystem.Root,
  @filesystem.LocalRootPrimitives?,
  BorrowedDestinationCloseCheck?,
) {
  let path = create_epoch_test_directory()
  let probe : BorrowedDestinationReaderProbe = {
    armed: false,
    descriptor: None,
    closes: 0,
    physical_closed: false,
  }
  let physical = @node_filesystem.node_local_filesystem()
  let primitives : @filesystem.LocalRootPrimitives = {
    ..physical,
    open_read: path => {
      (physical.open_read)(path).map(fd => {
        if probe.armed {
          probe.descriptor = Some(fd)
        }
        fd
      })
    },
    close: fd => {
      if probe.descriptor != Some(fd) {
        return (physical.close)(fd)
      }
      probe.closes += 1
      if !probe.physical_closed {
        (physical.close)(fd).unwrap()
        probe.physical_closed = true
      }
      Err(@filesystem.Cleanup("withheld original destination Reader close"))
    },
  }
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=false,
    primitives~,
  ).unwrap()
  let check : BorrowedDestinationCloseCheck = fn(
    journal,
    root,
    request,
    receipt,
  ) raise {
    check_borrowed_destination_reader_return(
      probe, journal, root, request, receipt,
    )
  }
  (path, root, Some(primitives), Some(check))
}

///|
test "combined publication borrows the fixed Journal without a native Store route" {
  let (top, parent, root_primitives, close_probe) = borrowed_publication_test_root()
  let name = "borrowed-publication-" + @env.now().to_string()
  parent.create_directory(name).unwrap() |> ignore
  let root = parent.open_child(name).unwrap()
  let store_identity = root.create_directory("results").unwrap()
  let journal_name = @host.client_local_journal_database_filename()
  let generation = root
    .create_writer("journal-stage", 0L)
    .unwrap()
    .seal(journal_name)
    .unwrap()
  let database = @local_journal.open_host_journal(
    top + "/" + name + "/" + journal_name,
    true,
    65536L,
  ).unwrap()
  assert_true(database.uses_pinned_local_journal())
  initialize_test_pinned_journal_catalog(database)
  let (_, start_write_attempt) = database.read_data_version().unwrap()

  let cid = (label : String) => "sha256:" + @sha.hex(@utf8.encode(label))
  let authority = cid("borrowed-store-authority")
  let selection = @publication_store.CombinedJournal(
    (
      database,
      root,
      { device: generation.device, inode: generation.inode, },
      @host.ClientPublicationClockConfirmation::new(),
    ),
  )
  let store = @publication_store.open_original_local_store_with_custody(
    selection,
    None,
    top + "/" + name + "/results",
    authority,
    4096L,
    8L,
    65536L,
    root_ownership=Some(store_identity),
    root_primitives?,
  ).unwrap()
  let borrowed = database.enter_store_operation(None).unwrap()
  let callbacks = Ref(0)
  let nested = Ref(None)
  let publish = () => {
    store.with_journal_publication_write(borrowed, _ => {
      callbacks.val += 1
      nested.val = Some(store.require_borrowed_journal_write(borrowed))
      Ok(())
    })
  }
  assert_true(publish() is Err(InvalidConfiguration))
  database.begin_deferred().unwrap()
  assert_true(publish() is Err(InvalidConfiguration))
  database.rollback().unwrap()
  database.begin_immediate().unwrap()
  publish().unwrap()
  database.commit().unwrap()
  assert_true(publish() is Err(InvalidConfiguration))
  assert_eq(callbacks.val, 1)
  assert_true(nested.val is Some(Err(CleanupPending)))

  let request = @payload.prepare_publication_payload_request(
    authority,
    cid("borrowed-attempt"),
    cid("borrowed-material"),
    cid("borrowed-definition"),
    cid("borrowed-relation"),
    cid("borrowed-schema"),
    cid("borrowed-ordering"),
    cid("borrowed-codec"),
    16L,
    2L,
  ).unwrap()
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"42\n41\n").unwrap()
  let payload = writer.seal().unwrap()
  let reader = store
    .open_payload_reader(payload.material_generation_cid)
    .unwrap()
  assert_eq(reader.next(6).unwrap().bytes, b"42\n41\n")
  reader.finish().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 16L)
  store.reclaim_payload(payload.material_generation_cid).unwrap() |> ignore
  check_borrowed_publication_transferred_payload(
    database, root, store, authority, close_probe,
  )
  assert_true(store.close(recover_private_results=false).unwrap())

  let (_, finish_write_attempt) = database.read_data_version().unwrap()
  assert_true(finish_write_attempt > start_write_attempt)
  assert_eq(database.read_local_journal_catalog().unwrap(), 0L)
  database.close_checked().unwrap()
  root.close().unwrap()
  parent.close().unwrap()
}

///|
fn check_borrowed_publication_transferred_payload(
  database : @sqlite.Database,
  owner : @filesystem.Root,
  store : @publication_store.Store,
  authority : String,
  close_probe : BorrowedDestinationCloseCheck?,
) -> Unit raise {
  owner.create_directory("transfer").unwrap() |> ignore
  let root = owner.open_child("transfer").unwrap()
  defer root.close() |> ignore
  let transfer_journal = @transfer_journal.borrow_pinned_transfer_journal(
    database,
    2,
    4096,
    6L,
    max_destination_readers=1L,
  ).unwrap()
  defer transfer_journal.close() |> ignore
  let bytes = [b"42\n", b"41\n"]
  let cid = (body : Bytes) => "sha256:" + @sha.hex(body)
  let scope = cid(b"placed-output-scope")
  let (checked_request, _, _, run) = journal_test_run(
    "placed-output-request",
    "placed-output-run",
    scope~,
  )
  let definition = @publication.result_definition_contract(
    @publication.prepare_result_definition(
      @host.client_request_program_cid(checked_request),
      "answer",
    ).unwrap(),
  )
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: "local",
    authority_scope_cid: scope,
    publication_policy_cid: cid(b"publication-policy"),
    publication_target_cid: authority,
    requested_at: "2026-10-10T00:00:00.000Z",
  }
  let occurrence : @native_publication.NativeRunPublicationOccurrence = {
    attempt_id: "placed-output-attempt",
    fence_cid: cid(b"publication-fence"),
    external_idempotency_key: None,
    started_at: "2026-10-10T00:00:01.000Z",
    committed_at: "2026-10-10T00:00:02.000Z",
  }
  let (max_wire_bytes, max_nodes, max_depth) = file_publication_contract_limits
  let publication = intent
    .issue_request(run, [definition], max_wire_bytes, max_nodes, max_depth)
    .unwrap()
  let attempt = occurrence
    .issue_attempt(publication, run, max_wire_bytes, max_nodes, max_depth)
    .unwrap()
  let payload = @payload.prepare_publication_payload_request(
    authority,
    @publication.publication_contract_identity(attempt),
    cid(b"transfer-material"),
    @publication.publication_contract_identity(definition),
    cid(b"relation"),
    cid(b"schema"),
    cid(b"ordering"),
    cid(b"codec"),
    6L,
    2L,
  ).unwrap()
  let manifest = @manifest.admit(
    "actql-managed-physical-manifest/0.1",
    @payload.publication_payload_request_logical_relation(payload),
    @payload.publication_payload_request_schema(payload),
    @payload.publication_payload_request_codec(payload),
    2,
    bytes.map(cid),
    [3L, 3L],
    [1, 1],
    2,
    4096,
    6L,
  ).unwrap()
  let request_for = occurrence => {
    @transfer.prepare_request(
      "coordinator",
      occurrence,
      @transfer.DirectStream,
      "compute-site",
      2,
      "result-site",
      1,
      @payload.publication_payload_material_identity(payload),
      manifest,
      6L,
      4102444800000L,
      cid(b"send"),
      cid(b"receive"),
      cid(b"route"),
    ).unwrap()
  }
  let request = request_for("output")
  let direct = prepare_placed_file_direct_return(request).unwrap().unwrap()
  let envelope = @utf8.encode(
    @transfer.transfer_admission_envelope_json(request).unwrap(),
  )
  assert_eq(direct.envelope_bytes(), envelope.length())
  assert_eq(direct.chunk_bytes(0), Some(3L))
  assert_eq(direct.chunk_bytes(2), None)
  let request_cid = @transfer.request_cid(request)
  let admitted = direct
    .admit_envelope(
      "compute-site",
      2,
      request_cid,
      manifest.manifest_cid,
      envelope,
    )
    .unwrap()
  assert_eq(@transfer.request_cid(admitted), request_cid)
  assert_true(
    direct.admit_envelope(
      "compute-site",
      1,
      request_cid,
      manifest.manifest_cid,
      envelope,
    )
    is None,
  )
  assert_true(
    direct.admit_envelope(
      "file-producer-site",
      2,
      request_cid,
      manifest.manifest_cid,
      envelope,
    )
    is None,
  )
  assert_true(
    direct.admit_envelope(
      "compute-site",
      2,
      request_cid,
      manifest.manifest_cid,
      envelope + b" ",
    )
    is None,
  )
  assert_true(
    direct.admit_envelope(
      "compute-site",
      2,
      request_cid,
      cid(b"other-manifest"),
      envelope,
    )
    is None,
  )
  assert_true(
    direct.borrow_request("compute-site", 2, cid(b"other-transfer")) is None,
  )
  let expires = @transfer.request_expires_unix_ms(request)
  let now = expires - 1L
  let observed_time = Ref(expires)
  let operations = Ref(0)
  let reader_use = Ref(None)
  let writer = Ref(None)
  let borrows = Ref(0)
  let seal_payload = () => {
    persist_placed_transfer_payload(
      store,
      run,
      attempt,
      payload,
      () => {
        borrows.val += 1
        borrow_placed_direct_payload_reader(
          reader_use, transfer_journal, root, admitted,
        )
      },
      2,
      writer,
    ).bind(seal => {
      return_placed_direct_payload_reader(reader_use).map(_ => seal)
    })
  }
  let seal_available = Ref(false)
  let ingress = bind_placed_file_direct_ingress(direct, 6L, 2L, (
    incoming,
    operation,
  ) => {
    operations.val += 1
    @transfer_client.advance_direct_destination(
      transfer_journal,
      root,
      incoming,
      Some(observed_time.val),
      operation,
    )
    .map_err(issue => DirectOutputIngress(issue))
    .bind(reply => {
      finish_placed_direct_destination(operation, reply, store, payload, () => {
        if !seal_available.val {
          return Err(
            placed_transfer_store_issue(@publication_store.CleanupPending),
          )
        }
        seal_payload()
      })
    })
  })
  let (base, occurrence) = @transfer_client.direct_destination_paths(request).unwrap()
  assert_true(
    ingress.borrow_http_body(
      "compute-site",
      1,
      "POST",
      base,
      request_cid,
      manifest.manifest_cid,
      false,
    )
    is None,
  )
  assert_true(
    ingress.borrow_http_body(
      "compute-site",
      2,
      "PUT",
      occurrence + "/chunks/01",
      "",
      "",
      false,
    )
    is None,
  )
  assert_true(ingress.matches_transfer(request_cid))
  assert_false(ingress.matches_transfer(cid(b"other-transport-entry")))
  assert_true(
    ingress.borrow_http_body(
      "compute-site",
      2,
      "POST",
      occurrence + "/commit",
      "",
      "",
      false,
      observation_only=true,
    )
    is None,
  )
  let admission = ingress
    .borrow_http_body(
      "compute-site",
      2,
      "POST",
      base,
      request_cid,
      manifest.manifest_cid,
      false,
    )
    .unwrap()
  assert_eq(admission.bytes, envelope.length().to_int64())
  assert_true((admission.receive)(b"") is Err(DirectOutputIngress(_)))
  assert_eq(operations.val, 0)
  assert_true(
    (admission.receive)(envelope)
    is Err(DirectOutputIngress(@transfer_client.DirectDestinationExpired)),
  )
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    0L,
  )
  observed_time.val = now
  ignore((admission.receive)(envelope).unwrap())
  for index, chunk in bytes {
    let write = ingress
      .borrow_http_body(
        "compute-site",
        2,
        "PUT",
        occurrence + "/chunks/" + index.to_string(),
        "",
        "",
        false,
      )
      .unwrap()
    assert_eq(write.bytes, chunk.length().to_int64())
    ignore((write.receive)(chunk).unwrap())
  }
  let commit = ingress
    .borrow_http_body(
      "compute-site",
      2,
      "POST",
      occurrence + "/commit",
      "",
      "",
      false,
    )
    .unwrap()
  assert_true((commit.receive)(b"") is Err(Delivery(_)))
  assert_true(store.reconcile_payload(payload).unwrap() is None)
  assert_eq(borrows.val, 0)
  let observe = ingress
    .borrow_http_body(
      "compute-site",
      2,
      "POST",
      base + "/receipt",
      request_cid,
      manifest.manifest_cid,
      true,
      observation_only=true,
    )
    .unwrap()
  assert_true(
    (observe.receive)(envelope)
    is Err(
      DirectOutputIngress(
        @transfer_client.DirectDestinationOperation(
          @transfer_client.ReconciliationRequired,
        ),
      ),
    ),
  )
  assert_eq(borrows.val, 0)
  assert_true(store.reconcile_payload(payload).unwrap() is None)
  seal_available.val = true
  ignore((commit.receive)(b"").unwrap())
  let seal = store.reconcile_payload(payload).unwrap().unwrap()
  assert_eq(borrows.val, 1)
  ignore((commit.receive)(b"").unwrap())
  guard (observe.receive)(envelope)
    is Ok(@transfer_client.DirectDestinationBody(receipt_wire)) else {
    fail("expected the admitted destination receipt")
  }
  let receipt = @transfer_client.observe_committed_direct_destination_receipt(
    transfer_journal, request,
  ).unwrap()
  assert_eq(
    receipt_wire,
    @utf8.encode(@transfer.destination_receipt_json(receipt).unwrap()),
  )
  let refused_reader = @transfer_client.prepare_committed_direct_destination_reader(
    transfer_journal, root, admitted, "other-operation-owns-write",
  ).unwrap()
  assert_true(
    @transfer_client.validate_destination_material_use(refused_reader) is Err(_),
  )
  database.begin_immediate().unwrap()
  assert_true(refused_reader.pin_reader() is Err(_))
  database.rollback().unwrap()
  assert_false(
    @transfer_client.release_destination_material_use(refused_reader).unwrap(),
  )
  assert_true(
    refused_reader.pin_reader() is Err(@transfer_client.ReconciliationRequired),
  )

  assert_true(reader_use.val is None)
  let replay = store.reconcile_payload(payload).unwrap().unwrap()
  assert_eq(replay.material_generation_cid, seal.material_generation_cid)
  assert_eq(replay.physical_digest, seal.physical_digest)
  assert_eq(borrows.val, 1)
  let held_store_reader = Ref(None)
  assert_true(
    stream_placed_store_output(store, seal, request, 2, held_store_reader, (
      _,
      _,
    ) => Err("decoder-stopped"))
    is Err("decoder-stopped"),
  )
  assert_true(held_store_reader.val is Some(_))
  assert_true(store.reclaim_private_payload_request(payload) is Err(ReaderBusy))
  assert_true(
    stream_placed_store_output(store, seal, request, 2, held_store_reader, (
      _,
      _,
    ) => Ok(()))
    is Err("placed-output-reader-unavailable"),
  )
  return_placed_store_output_reader(held_store_reader).unwrap()
  assert_true(held_store_reader.val is None)
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    6L,
  )
  assert_true(
    transfer_journal.validate_destination_reader(
      request, receipt, "output-publication",
    )
    is Err(_),
  )
  retire_placed_direct_destination(transfer_journal, root, request).unwrap()
  retire_placed_direct_destination(transfer_journal, root, request).unwrap()
  observed_time.val = expires
  guard (observe.receive)(envelope)
    is Ok(@transfer_client.DirectDestinationReleased(released)) else {
    fail("the durable receipt must still confirm material release")
  }
  assert_eq(released, receipt_wire)
  let receipt_only = ingress
    .borrow_http_body(
      "compute-site",
      2,
      "POST",
      base + "/receipt",
      request_cid,
      manifest.manifest_cid,
      false,
    )
    .unwrap()
  assert_true(
    (receipt_only.receive)(envelope)
    is Err(DirectOutputIngress(@transfer_client.DirectDestinationExpired)),
  )
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    0L,
  )
  // After Transfer retirement the same Store is the only physical reader.
  let frames = []
  stream_placed_store_output(store, seal, request, 2, held_store_reader, (
    index,
    frame,
  ) => {
    frames.push((index, frame))
    Ok(())
  }).unwrap()
  assert_eq(frames, [(0, b"42"), (0, b"\n"), (1, b"41"), (1, b"\n")])
  assert_true(held_store_reader.val is None)
  let other_request = @payload.prepare_publication_payload_request(
    authority,
    seal.publication_attempt_cid,
    seal.material_generation_cid,
    seal.result_definition_cid,
    seal.logical_relation_cid,
    seal.result_schema_cid,
    cid(b"foreign-ordering"),
    seal.durable_codec_cid,
    6L,
    seal.row_count,
  ).unwrap()
  let held = store.capacity_usage().unwrap()
  assert_true(held.reserved_bytes >= 6L)
  assert_true(
    store.reclaim_private_payload_request(other_request) is Err(StateCollision),
  )
  let after_refusal = store.capacity_usage().unwrap()
  assert_eq(after_refusal.reserved_bytes, held.reserved_bytes)
  assert_eq(after_refusal.reserved_objects, held.reserved_objects)
  store.reclaim_private_payload_request(payload).unwrap()
  store.reclaim_private_payload_request(payload).unwrap()
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    held.reserved_bytes - 6L,
  )
  assert_eq(
    store.capacity_usage().unwrap().reserved_objects,
    held.reserved_objects - 1L,
  )

  let partial = request_for("output-partial-cleanup")
  retire_placed_direct_destination(transfer_journal, root, partial).unwrap()
  @transfer_client.advance_direct_destination(
    transfer_journal,
    root,
    partial,
    Some(now),
    @transfer_client.AdmitDirectDestination(6L, 2L),
  ).unwrap()
  |> ignore
  @transfer_client.advance_direct_destination(
    transfer_journal,
    root,
    partial,
    Some(now),
    @transfer_client.WriteDirectDestinationChunk(0, bytes[0]),
  ).unwrap()
  |> ignore
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    6L,
  )
  retire_placed_direct_destination(transfer_journal, root, partial).unwrap()
  retire_placed_direct_destination(transfer_journal, root, partial).unwrap()
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    0L,
  )
  assert_true(
    @transfer.direct_transfer_cleanup_confirmed(
      transfer_journal.require(partial).unwrap(),
    ),
  )

  if close_probe is Some(check) {
    let request = request_for("output-close-probe")
    let run = operation => {
      @transfer_client.advance_direct_destination(
        transfer_journal,
        root,
        request,
        Some(now),
        operation,
      ).unwrap()
    }
    ignore(run(@transfer_client.AdmitDirectDestination(6L, 2L)))
    for index, chunk in bytes {
      ignore(run(@transfer_client.WriteDirectDestinationChunk(index, chunk)))
    }
    ignore(run(@transfer_client.CommitDirectDestination))
    let receipt = @transfer_client.observe_committed_direct_destination_receipt(
      transfer_journal, request,
    ).unwrap()
    check(transfer_journal, root, request, receipt)
    let cleanup = @transfer_client.recover_durable_direct_destination_cleanup(
      transfer_journal,
      root,
      request,
      @transfer.destination_receipt_cid(receipt),
    ).unwrap()
    assert_true(
      @transfer_client.reclaim_durable_destination_material(cleanup).unwrap(),
    )
    assert_eq(
      transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
  }
}

///|
#cfg(target="js")
fn check_borrowed_destination_reader_return(
  probe : BorrowedDestinationReaderProbe,
  journal : @transfer_journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Unit raise {
  let reader_id = "publish-close-probe"
  let material = @transfer_client.pin_durable_direct_destination_material(
    journal,
    root,
    request,
    reader_id,
    @transfer.destination_receipt_cid(receipt),
  ).unwrap()
  @transfer_client.validate_destination_material_use(material).unwrap()
  let chunks = Ref(0)
  probe.armed = true
  let result = @transfer_client.stream_destination_material_use(material, 2, (
    _,
    _,
  ) => {
    chunks.val += 1
    Err("Store stopped accepting bytes")
  })
  probe.armed = false
  assert_true(
    result is Err(@transfer_client.Consumer("Store stopped accepting bytes")),
  )
  let original = probe.descriptor
  assert_true(original is Some(_))
  assert_true(
    @transfer_client.stream_destination_material_use(material, 2, (_, _) => {
      chunks.val += 1
      Ok(())
    })
    is Err(@transfer_client.InvalidRequest),
  )
  assert_true(
    @transfer_client.release_destination_material_use(material)
    is Err(@transfer_client.Destination(@filesystem.Cleanup(_))),
  )
  assert_eq(probe.descriptor, original)
  assert_eq(probe.closes, 1)
  assert_true(
    @transfer_client.release_destination_material_use(material)
    is Err(@transfer_client.Destination(@filesystem.Cleanup(_))),
  )
  journal.validate_destination_reader(request, receipt, reader_id).unwrap()
  |> ignore
  assert_eq(probe.closes, 1)
  assert_eq(chunks.val, 1)
  // Only this fixture knows the actual close succeeded before the lost reply.
  // Retire the test-only reader so the isolated fixture can reclaim.
  assert_true(probe.physical_closed)
  assert_true(
    journal.release_destination_reader(request, receipt, reader_id).unwrap(),
  )
  probe.descriptor = None
}

///|
#cfg(target="js")
test "an Effect Preview and its Checkpoint are confirmed in the same Store Read" {
  let (top, parent, root_primitives, _) = borrowed_publication_test_root()
  let name = "preview-custody"
  parent.create_directory(name).unwrap() |> ignore
  let root = parent.open_child(name).unwrap()
  let path = top + "/" + name
  let results = root.create_directory("preview-results").unwrap()
  let journal_name = @host.client_local_journal_database_filename()
  let generation = root
    .create_writer("preview-journal-stage", 0L)
    .unwrap()
    .seal(journal_name)
    .unwrap()
  let database = @local_journal.open_host_journal(
    path + "/" + journal_name,
    true,
    65536L,
  ).unwrap()
  initialize_test_pinned_journal_catalog(database)
  let authority = "sha256:" + "c".repeat(64)
  let store = @publication_store.open_original_local_store_with_custody(
    CombinedJournal(
      (
        database,
        root,
        { device: generation.device, inode: generation.inode, },
        @host.ClientPublicationClockConfirmation::new(),
      ),
    ),
    None,
    path + "/preview-results",
    authority,
    65536L,
    8L,
    65536L,
    root_ownership=Some(results),
    root_primitives?,
  ).unwrap()
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  let key = Bytes::make(32, 17)
  let wire = native_application_projection_template()
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let identity = @publication.admit_effect_preview_identity(
    wire,
    "sha256:" + "b".repeat(64),
    authoring,
    20000,
    512,
    32,
  ).unwrap()
  let (_, _, _, definition) = journal_test_run("preview-request", "preview-run")
  let original = checkpoint_test_artifact(definition)
  let continuation = "{\"state\":\"original\"}"
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..original.checkpoint,
      continuation_state_cid: "sha256:" + @sha.hex(@utf8.encode(continuation)),
      required_artifact_cid: @publication.effect_preview_semantic_identity(
        identity,
      ),
    },
    native_checkpoint_limits(),
  ).unwrap()
  let preview = store
    .prepare_effect_preview_custody(
      identity, wire, authoring, authority, crypto, key, 20000, 512, 32,
    )
    .unwrap()
  preview.persist().unwrap()
  let checkpoint = store
    .prepare_effect_checkpoint_custody(
      artifact, continuation, authority, crypto, key,
    )
    .unwrap()
  checkpoint.persist().unwrap()
  let before = store.capacity_usage().unwrap()
  let (confirmed, confirmed_identity, confirmed_wire) = store
    .with_publication_read(read => {
      read.confirm_effect_preview_custody(checkpoint, preview)
    })
    .unwrap()
  assert_eq(confirmed.artifact.wire, artifact.wire)
  assert_eq(
    @publication.effect_preview_semantic_identity(confirmed_identity),
    @publication.effect_preview_semantic_identity(identity),
  )
  assert_eq(confirmed_wire, wire)
  let after = store.capacity_usage().unwrap()
  assert_eq(after.reserved_bytes, before.reserved_bytes)
  assert_eq(after.reserved_objects, before.reserved_objects)
  assert_true(store.close(recover_private_results=false).unwrap())
  database.close_checked().unwrap()
  root.close().unwrap()
  parent.close().unwrap()
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
fn borrowed_publication_test_crypto() -> @crypto.Library {
  epoch_test_crypto()
}

///|
#cfg(target="js")
fn borrowed_publication_test_crypto() -> @crypto.Library {
  @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
}

///|
test "combined Journal commits captured Model Source occurrences for cold read" {
  let (top, parent, root_primitives, _) = borrowed_publication_test_root()
  let name = "captured-model-source-" + @env.now().to_string()
  parent.create_directory(name).unwrap() |> ignore
  let root = parent.open_child(name).unwrap()
  let results = root.create_directory("results").unwrap()
  let journal_name = @host.client_local_journal_database_filename()
  let generation = root
    .create_writer("journal-stage", 0L)
    .unwrap()
    .seal(journal_name)
    .unwrap()
  let path = top + "/" + name
  let authority = "sha256:" + "c".repeat(64)
  let crypto = borrowed_publication_test_crypto()
  let key = Bytes::makei(32, index => index.to_byte())
  let (request, prepared, compiled, run) = journal_test_prepared_run(
    whole_publication_task_fixture(true),
    "captured-request",
    "captured-run",
  )
  let (_, _, _, other) = journal_test_run("other-request", "other-run")
  let captures = [
    @publication_store.prepare_native_model_waiting_source_capture(
      b"first captured Source",
    ).unwrap(),
    @publication_store.prepare_native_model_waiting_source_capture(
      b"second captured Source",
    ).unwrap(),
  ]
  let original = "sha256:" + "f".repeat(64)
  let review_body = Json::object({
    "version": Json::string("actql-run-review-projection/0.1"),
    "prepared_invocation_cid": Json::string(original),
    "execution_context_cid": Json::string(original),
    "host_policy_cid": Json::string(original),
    "approval_claims": Json::array([Json::string("invocation_scope_approved")]),
    "authoring_context_cid": Json::string(original),
    "redaction_policy_cid": Json::string(original),
    "sensitivity": Json::string("restricted"),
    "retention_class": Json::string("approval-evidence"),
    "encryption_required": Json::boolean(true),
    "expires_at": Json::string("2026-10-11T00:00:00.000Z"),
    "displayed_scope": Json::object({
      "model_invocation_scope_cid": Json::string(original),
      "model_call_slot_cids": Json::array([Json::string(original)]),
    }),
    "displayed_authoring_context": Json::array([]),
  })
  let review = @publication.seal_run_evidence_value(
    "run_review_projection",
    review_body.stringify(),
    4096,
    64,
    8,
  ).unwrap()
  let inherited = captures.map(capture => capture.cid)
  let review_wire = @utf8.encode(@publication.run_evidence_value_json(review))
  let continuation = @utf8.encode(
    Json::object({
      "version": Json::string("actql-installed-model-checkpoint-storage/0.1"),
      "run_definition_cid": Json::string(
        @publication.publication_contract_identity(run),
      ),
      "model_invocation_scope_cid": Json::string(original),
      "review_projection_cid": Json::string(
        @publication.run_evidence_value_identity(review),
      ),
      "review_storage_cid": Json::string("sha256:" + @sha.hex(review_wire)),
      "continuation_wire": Json::string("{\"state\":\"waiting\"}"),
      "source_captures": Json::array(inherited.map(Json::string)),
    }).stringify(),
  )
  let template = checkpoint_test_artifact(run).checkpoint
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..template,
      phase: Preflight,
      kind: ModelInvocation,
      requirements: [InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
      human_summary: "Review original Model",
      required_artifact_cid: original,
      continuation_state_cid: "sha256:" + @sha.hex(continuation),
      review_projection_cid: @publication.run_evidence_value_identity(review),
    },
    native_checkpoint_limits(),
  ).unwrap()
  let next = @checkpoint.seal_checkpoint(
    {
      ..artifact.checkpoint,
      checkpoint_id: artifact.checkpoint.checkpoint_id + "-next",
    },
    native_checkpoint_limits(),
  ).unwrap()
  let source_bytes = captures[0].extent.to_int64() +
    captures[1].extent.to_int64()
  let continuation_bytes = @publication.private_evidence_record_bytes(
      continuation.length(),
    )
    .unwrap()
    .to_int64()
  let review_extent = artifact => {
    let body = @host.client_checkpoint_review_body(artifact, review, 65536, _ => {
      true
    }).unwrap()
    @publication.private_evidence_record_bytes(body.length())
    .unwrap()
    .to_int64()
  }
  // Each Checkpoint owns its Review and continuation. The Run owns each
  // Source exactly once, even when the next Checkpoint reuses the same CIDs.
  let payload_capacity = source_bytes +
    2L * continuation_bytes +
    review_extent(artifact) +
    review_extent(next)
  let open_store_with_route = (database, existing, route) => {
    @publication_store.open_original_local_store_with_custody(
      @publication_store.CombinedJournal(
        (
          database,
          root,
          { device: generation.device, inode: generation.inode, },
          @host.ClientPublicationClockConfirmation::new(),
        ),
      ),
      route,
      path + "/results",
      authority,
      payload_capacity,
      6L,
      65536L,
      existing~,
      root_ownership=Some(results),
      root_primitives?,
    ).unwrap()
  }
  let open_store = (database, existing) => {
    open_store_with_route(database, existing, None)
  }
  let database = @local_journal.open_host_journal(
    path + "/" + journal_name,
    true,
    65536L,
  ).unwrap()
  initialize_test_pinned_journal_catalog(database)
  let store = open_store(database, false)
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  journal.bind_run(request, prepared, compiled, run, true).unwrap() |> ignore
  let decisions = journal_test_two_source_decisions(prepared)
  let operations = standalone_journal_access(database)
  let start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => Ok(()),
    FirstStartSourceInventory(request, run, decisions),
    operations~,
  ).unwrap()
  let write = database.enter_store_operation(None).unwrap()
  let scope = @host.client_request_scope_cid(request)
  let enter = ordinal => {
    let entry = journal
      .enter_bound_source_acquisition(
        FirstValuesStart(start),
        decisions,
        ordinal,
        NoSourceReadGrant,
        operations,
        () => Ok(()),
      )
      .unwrap()
    start.observed_revision = entry.revision
    { entry, capture: Some(captures[ordinal]), }
  }
  let authorized = () => Ok(())
  let stage = (receipt, fund, current) => {
    journal.stage_bound_source_receipt(
      FirstValuesStart(start),
      decisions,
      receipt,
      store,
      write,
      crypto,
      Some(key),
      operations,
      fund,
      current,
    )
  }
  // Deliberately acknowledge the second occurrence while the first one stays
  // unopened. A rejected or rolled back body cannot publish its Run status.
  guard journal.lookup(request, true).unwrap() is Retained(unopened) &&
    unopened.source_progress is Some(unopened_wire) else {
    fail("missing original Source inventory")
  }
  let slots = @host.read_client_run_source_progress(
    unopened_wire,
    decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  let unopened_sources = store
    .with_publication_read(read => {
      Ok(
        read_native_run_source_bodies(read, run, slots, crypto, key, _ => true).unwrap(),
      )
    })
    .unwrap()
  let address = decisions.at(0).unwrap().occurrence_address()
  assert_true(unopened_sources.observe_source(address) is Ok(UnopenedSource))
  assert_true(
    unopened_sources.observe_source(
      @strategy_view.DirectInput(stage=99, input=0),
    )
    is Err(CustodyLost),
  )
  let second = enter(1)
  let before = database.read("client_runs", scope).unwrap()
  assert_true(stage(second, _ => true, authorized) is Err(ForeignRun))
  assert_true(
    journal.transaction(() => stage(second, _ => false, authorized))
    is Err(PublicationObservation(Database(@sqlite.CapacityExceeded))),
  )
  let (_, _, _, foreign_run) = journal_test_run(
    "foreign-receipt-source-request", "foreign-receipt-source-run",
  )
  assert_true(
    journal.transaction(() => {
      stage(
        {
          ..second,
          entry: {
            ..second.entry,
            run_definition_cid: @publication.publication_contract_identity(
              foreign_run,
            ),
          },
        },
        _ => true,
        authorized,
      )
    })
    is Err(ForeignRun),
  )
  assert_true(
    journal.transaction(() => {
      stage(
        { ..second, entry: { ..second.entry, ordinal: 0, }, },
        _ => true,
        authorized,
      )
    })
    is Err(ForeignRun),
  )
  match
    journal.transaction(() => {
      stage(second, _ => true, () => Err(AuthorizationDenied))
    }) {
    Err(AuthorizationDenied) => ()
    Err(issue) => {
      let tags = []
      test_observe_run(issue, tag => tags.push(tag), 4)
      fail("Source receipt refusal: " + @debug.to_string(tags))
    }
    Ok(_) => fail("a Source receipt committed after authorization was refused")
  }
  let unchanged = database.read("client_runs", scope).unwrap()
  assert_eq(
    (unchanged.revision, unchanged.body),
    (before.revision, before.body),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(
    store.with_publication_read(read => {
      read.require_unopened_source_slot(run, 0)
    })
    is Ok(_),
  )
  let checked = Ref(None)
  let sparse_write : Result[Unit, NativeClientRunJournalIssue] = journal.transaction(() => {
      let _ = match stage(second, _ => true, authorized) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard journal.retained(request, reads=Some(operations.reads))
        is Ok(Some(sparse)) &&
        sparse.source_progress is Some(sparse_wire) else {
        return Err(CustodyLost)
      }
      let sparse_progress = @host.read_client_run_source_progress(
        sparse_wire,
        decisions,
        @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
        64,
        (_, _, _) => true,
      ).unwrap()
      let inventory = match
        with_saved_model_read(store, operations.publication_read, read => {
          read_native_run_source_bodies(
            read,
            run,
            sparse_progress,
            crypto,
            key,
            _ => true,
          )
        }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      checked.val = Some(inventory)
      Err(ForeignRun)
    },
  )
  assert_true(sparse_write is Err(ForeignRun))
  let sparse_receipts = checked.val.unwrap()
  assert_true(sparse_receipts.observe_source(address) is Ok(UnopenedSource))
  guard sparse_receipts.observe_source(second.entry.address)
    is Ok(SavedSourceBody(receipt)) else {
    fail("the sole receipt lost its original slot")
  }
  assert_eq(receipt.ordinal, 1)
  assert_eq(receipt.body, captures[1].body)
  assert_true(
    native_lookup_source_receipt_binding(run, receipt.ordinal) !=
    native_lookup_source_receipt_binding(run, 0),
  )
  let first = enter(0)
  assert_true(
    journal.transaction(() => {
      stage(
        {
          ..second,
          entry: { ..second.entry, revision: start.observed_revision, },
        },
        _ => true,
        authorized,
      )
    })
    is Err(CustodyLost),
  )
  start.observed_revision = journal
    .transaction(() => stage(second, _ => true, authorized))
    .unwrap()
  guard journal.lookup(request, true).unwrap() is Retained(saved) &&
    saved.source_progress is Some(wire) else {
    fail("the Source body and Run receipt must both commit")
  }
  let positions = @host.read_client_run_source_progress(
    wire,
    decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  assert_eq(
    positions.observe(decisions.at(0).unwrap().occurrence_address()),
    Ok(@host.StartedUnconfirmed(first.entry.revision)),
  )
  assert_eq(
    positions.observe(decisions.at(1).unwrap().occurrence_address()),
    Ok(@host.Received(captures[1].cid)),
  )
  start.observed_revision = journal
    .transaction(() => stage(first, _ => true, authorized))
    .unwrap()
  guard journal.lookup(request, true).unwrap() is Retained(received_run) &&
    received_run.source_progress is Some(source_progress) else {
    fail("the Run must own both Source receipts")
  }
  assert_eq(
    original_run_source_body_inventory(received_run.source_progress, (_, _, _) => {
      true
    }).unwrap(),
    Some(source_progress),
  )
  assert_true(
    original_run_source_body_inventory(received_run.source_progress, (_, _, _) => {
      false
    })
    is Err(CapacityExceeded),
  )
  let progress = @host.read_client_run_source_progress(
    source_progress,
    decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  let absent = source_progress.replace(
    old="\"received\",\"" +
      captures[0].cid +
      "\",\"" +
      received_run.revision.to_string() +
      "\"",
    new="\"not_started\"",
  )
  let mismatched = @host.read_client_run_source_progress(
    absent,
    decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  let failed = store
    .with_publication_read(read => {
      Ok(
        read_native_run_source_bodies(read, run, mismatched, crypto, key, _ => {
          true
        }),
      )
    })
    .unwrap()
  assert_true(failed is Err(PublicationObservation(StateCollision)))
  let usage = store.capacity_usage().unwrap()
  assert_eq(usage.reserved_objects, 2L)
  assert_eq(
    usage.reserved_bytes,
    captures[0].extent.to_int64() + captures[1].extent.to_int64(),
  )
  let (cancel_request, cancel_prepared, cancel_compiled, cancel_run) = journal_test_prepared_run(
    whole_publication_task_fixture(true),
    "cancel-source-request",
    "cancel-source-run",
  )
  journal
  .bind_run(cancel_request, cancel_prepared, cancel_compiled, cancel_run, true)
  .unwrap()
  |> ignore
  let cancel_decisions = journal_test_two_source_decisions(cancel_prepared)
  let cancel_start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    cancel_request,
    () => Ok(()),
    FirstStartSourceInventory(cancel_request, cancel_run, cancel_decisions),
    operations~,
  ).unwrap()
  let state_only_entry = journal
    .enter_bound_source_acquisition(
      FirstValuesStart(cancel_start),
      cancel_decisions,
      0,
      NoSourceReadGrant,
      operations,
      authorized,
    )
    .unwrap()
  cancel_start.observed_revision = state_only_entry.revision
  let body_quotes = Ref(0)
  let stage_state_only = current => {
    journal.stage_bound_source_receipt(
      FirstValuesStart(cancel_start),
      cancel_decisions,
      { entry: state_only_entry, capture: None, },
      store,
      write,
      crypto,
      None,
      operations,
      _ => {
        body_quotes.val += 1
        false
      },
      current,
    )
  }
  assert_true(
    journal.transaction(() => stage_state_only(() => Err(AuthorizationDenied)))
    is Err(AuthorizationDenied),
  )
  guard journal.lookup(cancel_request, true).unwrap() is Retained(still_entered) else {
    fail("the failed receipt must leave the original Run")
  }
  assert_eq(still_entered.revision, state_only_entry.revision)
  cancel_start.observed_revision = journal
    .transaction(() => stage_state_only(authorized))
    .unwrap()
  assert_eq(body_quotes.val, 0)
  guard journal.lookup(cancel_request, true).unwrap()
    is Retained(committed_state) &&
    committed_state.source_progress is Some(state_only_wire) else {
    fail("the acknowledged receipt must survive without a body")
  }
  let state_only = @host.read_client_run_source_progress(
    state_only_wire,
    cancel_decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  assert_eq(
    state_only.observe(state_only_entry.address),
    Ok(@host.ReceivedWithoutBody),
  )
  assert_eq(
    original_run_source_body_inventory(committed_state.source_progress, (
      _,
      _,
      _,
    ) => true).unwrap(),
    None,
  )
  assert_true(
    store.with_publication_read(read => {
      read.require_unopened_source_slot(cancel_run, 0)
    })
    is Ok(_),
  )
  let restored_state = store
    .with_publication_read(read => {
      Ok(
        read_native_run_source_bodies(
          read,
          cancel_run,
          state_only,
          crypto,
          key,
          _ => true,
        ).unwrap(),
      )
    })
    .unwrap()
  assert_true(
    restored_state.observe_source(state_only_entry.address) is Err(CustodyLost),
  )
  assert_true(
    restored_state.observe_source(
      cancel_decisions.at(1).unwrap().occurrence_address(),
    )
    is Ok(UnopenedSource),
  )
  let cancelled_entry = journal
    .enter_bound_source_acquisition(
      FirstValuesStart(cancel_start),
      cancel_decisions,
      1,
      NoSourceReadGrant,
      operations,
      () => Ok(()),
    )
    .unwrap()
  cancel_start.observed_revision = cancelled_entry.revision
  guard journal.lookup(cancel_request, true).unwrap() is Retained(entered) else {
    fail("the cancelled Source must have a recorded entry")
  }
  journal.accept_fixture_cancellation(entered)
  assert_true(
    journal.transaction(() => {
      journal.stage_bound_source_receipt(
        FirstValuesStart(cancel_start),
        cancel_decisions,
        { entry: cancelled_entry, capture: Some(captures[1]), },
        store,
        write,
        crypto,
        Some(key),
        operations,
        _ => true,
        authorized,
      )
    })
    is Err(ForeignRun),
  )
  guard journal.lookup(cancel_request, true).unwrap() is Retained(cancelled) &&
    cancelled.cancellation_requested() &&
    cancelled.source_progress is Some(unconfirmed) else {
    fail("the original cancellation must leave the Source entry unconfirmed")
  }
  let stopped = @host.read_client_run_source_progress(
    unconfirmed,
    cancel_decisions,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    64,
    (_, _, _) => true,
  ).unwrap()
  assert_eq(
    stopped.observe(cancelled_entry.address),
    Ok(@host.StartedUnconfirmed(cancelled_entry.revision)),
  )
  assert_eq(
    store.capacity_usage().unwrap().reserved_objects,
    usage.reserved_objects,
  )
  assert_true(store.close(recover_private_results=false).unwrap())
  database.close_checked().unwrap()

  let mut lose_commit_reply = false
  let open_pinned = () => {
    let registration = @local_journal.registration()
    let (connection, initialize) = (registration.connect)(
      path + "/" + journal_name,
      Existing,
      None,
    ).unwrap()
    assert_false(initialize)
    @sqlite.use_pinned_local_journal(
      {
        ..connection,
        transaction_step: step => {
          let observed = (connection.transaction_step)(step)
          if lose_commit_reply &&
            step is @host.Commit &&
            observed.result is Ok(_) &&
            observed.state is Some(Ok(@host.NoActiveTransaction)) {
            lose_commit_reply = false
            {
              ..observed,
              result: Err({
                reply: @host.StepReplyLost,
                cause: @sqlite.Physical("test lost the original COMMIT reply"),
              }),
            }
          } else {
            observed
          }
        },
      },
      65536L,
    )
  }
  let database = open_pinned()
  let store = open_store(database, true)
  let read = (definition, occurrence, cid, fund) => {
    store.with_publication_read(original => {
      original.read_captured_model_source(
        definition, occurrence, cid, crypto, key, fund,
      )
    })
  }
  assert_eq(
    read(run, 0, captures[0].cid, _ => true).unwrap(),
    b"first captured Source",
  )
  assert_eq(
    read(run, 1, captures[1].cid, _ => true).unwrap(),
    b"second captured Source",
  )
  assert_true(
    read(other, 0, captures[0].cid, _ => true)
    is Err(Database(@sqlite.NotFound)),
  )
  assert_true(
    read(run, 2, captures[0].cid, _ => true) is Err(Database(@sqlite.NotFound)),
  )
  let read_work = 7L * captures[0].extent.to_int64() + 512L
  assert_true(
    read(run, 0, captures[0].cid, work => work < read_work)
    is Err(InvalidConfiguration),
  )
  assert_eq(
    read(run, 0, captures[0].cid, work => work == read_work).unwrap(),
    b"first captured Source",
  )
  assert_true(read(run, 0, captures[1].cid, _ => true) is Err(StateCollision))

  let write = database.enter_store_operation(None).unwrap()
  database.begin_immediate().unwrap()
  let holdings = store
    .stage_invocation_waiting_holdings_in_journal_write(
      write,
      artifact,
      review,
      continuation,
      crypto,
      key,
      _ => true,
    )
    .unwrap()
  assert_eq(holdings.length(), 2)
  let plan : @host.ClientJournalPhysicalWritePlan = {
    guards: [],
    mutations: FixedArray::from_array(holdings),
    exact_replacement: None,
  }
  lose_commit_reply = true
  assert_true(
    database.commit_journal_write()
    is Err(
      {
        outcome: @sqlite.CommitUnknown,
        primary: { reply: @sqlite.SqlReplyLost, .. },
        ..
      },
    ),
  )
  assert_false(lose_commit_reply)
  assert_true(database.transaction_fenced())
  assert_true(store.observe_journal_plan_commit(database, plan).unwrap())

  let (signed, bodies, wrong_order, missing, late_bodies, wrong_cut) = store
    .with_publication_read(read => {
      let (body, _) = read
        .read_invocation_waiting_holdings(artifact, crypto, key, _ => true)
        .unwrap()
      let reference = @host.admit_client_model_review_continuation(
        artifact,
        body,
        65536,
        (_, _, _) => true,
        "2026-10-10T00:30:00.000Z",
        () => true,
      ).unwrap()
      let bodies = read_native_waiting_source_bodies(
        read,
        run,
        progress,
        (received_run.revision, received_run.revision),
        reference.source_captures(),
        crypto,
        key,
        _ => true,
      ).unwrap()
      let after_late_receipt = read_native_waiting_source_bodies(
        read,
        run,
        progress,
        (saved.revision, received_run.revision),
        [inherited[1]],
        crypto,
        key,
        _ => true,
      ).unwrap()
      let wrong_cut = read_native_waiting_source_bodies(
        read,
        run,
        progress,
        (saved.revision, received_run.revision),
        [inherited[0]],
        crypto,
        key,
        _ => true,
      )
      let wrong_order = read_native_waiting_source_bodies(
        read,
        run,
        progress,
        (received_run.revision, received_run.revision),
        [inherited[1], inherited[0]],
        crypto,
        key,
        _ => true,
      )
      let missing = read_native_waiting_source_bodies(
        read,
        run,
        progress,
        (received_run.revision, received_run.revision),
        inherited[:1],
        crypto,
        key,
        _ => true,
      )
      Ok(
        (
          reference.source_captures(),
          bodies,
          wrong_order,
          missing,
          after_late_receipt,
          wrong_cut,
        ),
      )
    })
    .unwrap()
  assert_eq(signed, inherited[:])
  assert_eq(bodies.received.map(item => item.source.cid), inherited)
  assert_eq(
    bodies.received.map(item => item.body),
    captures.map(capture => capture.body),
  )
  assert_true(wrong_order is Err(CustodyLost))
  assert_true(missing is Err(CustodyLost))
  assert_eq(
    late_bodies.received.map(item => item.body),
    captures.map(item => item.body),
  )
  assert_true(wrong_cut is Err(CustodyLost))
  // Confirming the original Commit does not lift its write fence.
  assert_true(database.transaction_fenced())
  assert_true(store.close(recover_private_results=false).unwrap())
  database.close_checked().unwrap()
  let database = open_pinned()
  let store = open_store(database, true)
  let stage_next = write => {
    store.stage_invocation_waiting_holdings_in_journal_write(
      write,
      next,
      review,
      continuation,
      crypto,
      key,
      _ => true,
    )
  }
  let before = store.capacity_usage().unwrap()
  for commit in [false, true] {
    let write = database.enter_store_operation(None).unwrap()
    database.begin_immediate().unwrap()
    let successors = match stage_next(write) {
      Ok(value) => value
      Err(Database(@sqlite.CapacityExceeded)) =>
        fail("Model Source transfer: Store capacity exceeded")
      Err(Database(@sqlite.NotFound)) =>
        fail("Model Source transfer: original row or reservation missing")
      Err(StateCollision) => fail("Model Source transfer: conflicting holding")
      Err(DigestMismatch) => fail("Model Source transfer: different Source CID")
      Err(InvalidConfiguration) =>
        fail("Model Source transfer: invalid geometry")
      Err(_) => fail("Model Source transfer: original write refused")
    }
    assert_eq(successors.length(), 2)
    if commit {
      let successor_plan : @host.ClientJournalPhysicalWritePlan = {
        guards: [],
        mutations: FixedArray::from_array(successors),
        exact_replacement: None,
      }
      lose_commit_reply = true
      assert_true(
        database.commit_journal_write()
        is Err({ outcome: @sqlite.CommitUnknown, .. }),
      )
      assert_false(lose_commit_reply)
      assert_true(
        store.observe_journal_plan_commit(database, successor_plan).unwrap(),
      )
    } else {
      database.rollback().unwrap()
    }
    if commit {
      assert_true(database.transaction_fenced())
    } else {
      let usage = store.capacity_usage().unwrap()
      assert_eq(usage.reserved_objects, before.reserved_objects)
      assert_eq(usage.reserved_bytes, before.reserved_bytes)
    }
  }
  assert_true(store.close(recover_private_results=false).unwrap())
  database.close_checked().unwrap()

  let database = @local_journal.open_host_journal(
    path + "/" + journal_name,
    false,
    65536L,
  ).unwrap()
  let store = open_store(database, true)
  let (restored_continuation, restored_review) = store
    .with_publication_read(read => {
      read.read_invocation_waiting_holdings(next, crypto, key, _ => true)
    })
    .unwrap()
  assert_eq(restored_continuation, continuation)
  assert_eq(restored_review, review_wire)
  for holding in holdings[:2] {
    let exact = database
      .read(holding.target.namespace_name, holding.target.key)
      .unwrap()
    assert_eq(exact.revision, holding.successor_revision())
    assert_eq(exact.body, holding.body)
  }
  let write = database.enter_store_operation(None).unwrap()
  for checkpoint in [artifact, next] {
    for ordinal in 0..<captures.length() {
      assert_true(
        write
        .read_access()
        .observe_body_extent(
          "model_evidence_custody",
          checkpoint.checkpoint_cid + "/source/" + ordinal.to_string(),
        )
        is Err(@sqlite.NotFound),
      )
    }
  }
  let original = store
    .with_publication_read(read => {
      Ok(
        read_native_waiting_source_bodies(
          read,
          run,
          progress,
          (received_run.revision, received_run.revision),
          inherited[:],
          crypto,
          key,
          _ => true,
        ).unwrap(),
      )
    })
    .unwrap()
  assert_eq(
    original.received.map(item => item.body),
    captures.map(capture => capture.body),
  )
  let usage = store.capacity_usage().unwrap()
  assert_eq(usage.reserved_objects, 6L)
  assert_eq(usage.reserved_objects, before.reserved_objects + 2L)
  assert_eq(
    usage.reserved_bytes,
    before.reserved_bytes + continuation_bytes + review_extent(next),
  )
  assert_eq(usage.reserved_bytes, payload_capacity)
  let retire = (definition, source_wire) => {
    store.retire_run_source_receipts_in_journal_write(
      write,
      definition,
      source_wire,
      crypto,
      () => Some(key),
      _ => true,
      (_, _, _) => true,
    )
  }
  database.begin_immediate().unwrap()
  assert_true(retire(other, source_progress) is Err(Database(@sqlite.NotFound)))
  assert_true(retire(run, absent) is Err(StateCollision))
  retire(run, source_progress).unwrap()
  database.rollback().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 6L)
  assert_false(
    store
    .with_publication_read(read => {
      read.run_source_retirement_confirmed(run, source_progress, _ => false)
    })
    .unwrap(),
  )
  assert_true(store.close(recover_private_results=false).unwrap())
  let pending = Ref(false)
  let route = database
    .managed_store_operation({
      route: step => {
        match step {
          0 | 4 => pending.val = true
          3 => pending.val = false
          _ => ()
        }
        0
      },
      read_current: () => true,
      pending: () => pending.val,
      cleanup_only: () => false,
      prepare_publication: (_, _, _, _) => 0,
      prepare_delivery: _ => 0,
      prepare_workspace: (_, _, _, _) => 0,
    })
    .unwrap()
  let original_store = open_store_with_route(database, true, Some(route))
  assert_true(original_store.close(recover_private_results=false).unwrap())
  database.return_pinned_store_operation(route).unwrap()
  assert_false(pending.val)
  let returned = write => {
    original_store.retire_run_source_receipts_in_journal_write(
      write,
      run,
      source_progress,
      crypto,
      () => Some(key),
      _ => true,
      (_, _, _) => true,
    )
  }
  assert_true(returned(write) is Err(InvalidConfiguration))
  let foreign = open_pinned()
  let foreign_write = foreign.enter_store_operation(None).unwrap()
  foreign.begin_immediate().unwrap()
  assert_true(returned(foreign_write) is Err(InvalidConfiguration))
  foreign.rollback().unwrap()
  foreign.close_checked().unwrap()
  database.begin_immediate().unwrap()
  returned(write).unwrap()
  database.commit().unwrap()
  let store = open_store(database, true)
  let remaining = store.capacity_usage().unwrap()
  assert_eq(remaining.reserved_objects, 4L)
  assert_eq(
    remaining.reserved_bytes,
    usage.reserved_bytes -
    captures[0].extent.to_int64() -
    captures[1].extent.to_int64(),
  )
  assert_true(store.close(recover_private_results=false).unwrap())
  database.close_checked().unwrap()

  let database = @local_journal.open_host_journal(
    path + "/" + journal_name,
    false,
    65536L,
  ).unwrap()
  let store = open_store(database, true)
  let writer = @local_journal.open_host_journal(
    path + "/" + journal_name,
    false,
    65536L,
  ).unwrap()
  // The cold observer cannot acquire a writer. It can still read the one
  // retirement marker, without the key or a budget for any Source body.
  writer.begin_immediate().unwrap()
  let quotes = []
  assert_true(
    store
    .with_publication_read(read => {
      read.run_source_retirement_confirmed(run, source_progress, bytes => {
        quotes.push(bytes)
        quotes.length() == 1
      })
    })
    .unwrap(),
  )
  assert_eq(quotes, [3L * source_progress.length().to_int64() + 256L])
  assert_true(
    database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction),
  )
  assert_true(
    store.with_publication_read(read => {
      read.run_source_retirement_confirmed(run, absent, _ => true)
    })
    is Err(StateCollision),
  )
  writer.rollback().unwrap()
  writer.close_checked().unwrap()
  let write = database.enter_store_operation(None).unwrap()
  database.begin_immediate().unwrap()
  assert_true(
    store.retire_run_source_receipts_in_journal_write(
      write,
      run,
      absent,
      crypto,
      () => Some(key),
      _ => true,
      (_, _, _) => true,
    )
    is Err(StateCollision),
  )
  store
  .retire_run_source_receipts_in_journal_write(
    write,
    run,
    source_progress,
    crypto,
    () => Some(key),
    _ => true,
    (_, _, _) => true,
  )
  .unwrap()
  database.commit().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 4L)
  store
  .with_publication_read(read => {
    for ordinal in 0..<captures.length() {
      read.require_unopened_source_slot(run, ordinal).unwrap()
    }
    Ok(())
  })
  .unwrap()
  assert_true(store.close(recover_private_results=false).unwrap())
  database.close_checked().unwrap()
  crypto.close_checked().unwrap()
  root.close().unwrap()
  parent.close().unwrap()
}
