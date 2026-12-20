///|
#cfg(target="native")
fn borrowed_publication_test_root() -> (
  String,
  @filesystem.Root,
  @filesystem.LocalRootPrimitives?,
) {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  (path, @filesystem.open_root(path).unwrap(), None)
}

///|
#cfg(target="js")
fn borrowed_publication_test_root() -> (
  String,
  @filesystem.Root,
  @filesystem.LocalRootPrimitives?,
) {
  let path = create_epoch_test_directory()
  let primitives = @node_filesystem.node_local_filesystem()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=false,
    primitives~,
  ).unwrap()
  (path, root, Some(primitives))
}

///|
test "combined publication borrows the fixed Journal without a native Store route" {
  let (top, parent, root_primitives) = borrowed_publication_test_root()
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
    (database, root, { device: generation.device, inode: generation.inode, }),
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
    database, root, store, authority,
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
  let payload = @payload.prepare_publication_payload_request(
    authority,
    cid(b"transfer-attempt"),
    cid(b"transfer-material"),
    cid(b"definition"),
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
  let request = @transfer.prepare_request(
    "coordinator",
    "output",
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
  let advance = (now, operation) => {
    @transfer_client.advance_direct_destination(
      transfer_journal,
      root,
      admitted,
      Some(now),
      operation,
    )
  }
  assert_true(
    advance(expires, @transfer_client.AdmitDirectDestination(6L, 2L))
    is Err(@transfer_client.DirectDestinationExpired),
  )
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    0L,
  )
  let now = expires - 1L
  let receive = operation => {
    guard advance(now, operation)
      is Ok(@transfer_client.DirectDestinationBody(body)) else {
      fail("expected the original Direct destination reply")
    }
    body
  }
  ignore(receive(@transfer_client.AdmitDirectDestination(6L, 2L)))
  for index, chunk in bytes {
    ignore(receive(@transfer_client.WriteDirectDestinationChunk(index, chunk)))
  }
  ignore(receive(@transfer_client.CommitDirectDestination))
  let receipt_wire = receive(
    @transfer_client.ObserveDirectDestinationReceipt(true),
  )
  let receipt = @transfer_client.observe_committed_direct_destination_receipt(
    transfer_journal, request,
  ).unwrap()
  assert_eq(
    receipt_wire,
    @utf8.encode(@transfer.destination_receipt_json(receipt).unwrap()),
  )
  let material = @transfer_client.pin_durable_direct_destination_material(
    transfer_journal,
    root,
    request,
    "publish",
    @transfer.destination_receipt_cid(receipt),
  ).unwrap()
  assert_true(
    @transfer_client.destination_material_use_matches_transfer(
      material, transfer_journal, request,
    ),
  )
  @transfer_client.validate_destination_material_use(material).unwrap()
  let writer = store.begin_payload(payload).unwrap()
  append_placed_transfer_payload(writer, material, 2).unwrap()
  let seal = writer.seal().unwrap()
  let reader = store.open_payload_reader(seal.material_generation_cid).unwrap()
  assert_eq(reader.next(6).unwrap().bytes, b"42\n41\n")
  reader.finish().unwrap()
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    6L,
  )
  @transfer_client.release_destination_material_use(material).unwrap() |> ignore
  @transfer_client.reclaim_durable_destination_material(material).unwrap()
  |> ignore
  guard advance(expires, @transfer_client.ObserveDirectDestinationReceipt(true))
    is Ok(@transfer_client.DirectDestinationReleased(released)) else {
    fail("the durable receipt must still confirm material release")
  }
  assert_eq(released, receipt_wire)
  assert_true(
    advance(expires, @transfer_client.ObserveDirectDestinationReceipt(false))
    is Err(@transfer_client.DirectDestinationExpired),
  )
  assert_eq(
    transfer_journal.destination_capacity_usage().unwrap().reserved_bytes,
    0L,
  )
  store.reclaim_payload(seal.material_generation_cid).unwrap() |> ignore
}
