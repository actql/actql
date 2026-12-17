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
  assert_true(store.close(recover_private_results=false).unwrap())

  let (_, finish_write_attempt) = database.read_data_version().unwrap()
  assert_true(finish_write_attempt > start_write_attempt)
  assert_eq(database.read_local_journal_catalog().unwrap(), 0L)
  database.close_checked().unwrap()
  root.close().unwrap()
  parent.close().unwrap()
}
