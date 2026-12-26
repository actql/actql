///|
test "an unpublished Model file survives the entry refusal and is removed only at the exact bound" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let run = "sha256:" + "a".repeat(64)
  let database = open_original_model_state_test_database(
    root, run, b"current Run",
  )
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let files = client_prepare_node_original_model_recovery_files(journal, root)
  let key = run + ":sha256:" + "b".repeat(64) + ":sha256:" + "c".repeat(64)
  let name = files.layout.file_name(key).unwrap()
  let body = b"unpublished Model state"
  // Stop after the real hard link but before the Journal references it.
  let writer = files.begin()
  writer.stage(key, body).unwrap() |> ignore
  writer.seal().unwrap()
  let published = node_content_path(files.root, name)
  let pending = node_content_path(files.pending(), name)
  let original = node_content_mark_at(published)
  let usage = original_model_state_test_footprint(database)
  let refused = client_prepare_node_original_model_recovery_files(journal, root)
  guard client_bind_node_original_model_state_files(refused, 4096L, 0L)
    is Err(cause) else {
    abort("An unbudgeted recovery entry was opened")
  }
  assert_eq(
    node_content_file_error_code(cause),
    Some("PublicationStoreBootstrapEntriesLimit"),
  )
  for path in [pending, published] {
    let mark = node_content_mark_at(path)
    assert_eq(
      (mark.device(), mark.inode()),
      (original.device(), original.inode()),
    )
    let fd = node_open_model_evidence_file(path)
    defer node_content_close(fd)
    assert_eq(
      read_model_evidence_file_exact(
        fd,
        body.length(),
        node_model_evidence_file_failure(),
      ),
      body,
    )
  }
  assert_eq(original_model_state_test_footprint(database), usage)
  assert_true(client_close_node_original_model_recovery_directory(refused))
  client_check_node_original_model_recovery_directory(refused).unwrap()
  bind_test_original_model_state_files(journal, root, 4096L, 1L).unwrap()
  |> ignore
  for path in [pending, published] {
    assert_true(
      @node_journal.attempt(() => node_content_mark_at(path)) is Err(missing) &&
      node_content_missing(missing),
    )
  }
  assert_eq(original_model_state_test_footprint(database), usage)
}

///|
// Observe actual Node directory handles. Inject a failure only for the
// selected pending directory, leaving all other Store operations untouched.
extern "js" fn observe_original_model_directory(
  pending : String,
  refusal : @node_journal.HostError,
  opened : () -> Unit,
  refuse_close : (Bool) -> Bool,
) -> () -> Unit =
  #|(pending, refusal, opened, refuseClose) => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const {syncBuiltinESMExports} = process.getBuiltinModule('node:module');
  #|  const original = fs.opendirSync;
  #|  const live = new Set();
  #|  let first;
  #|  fs.opendirSync = (path, ...args) => {
  #|    const handle = original(path, ...args);
  #|    if (path === pending) {
  #|      first ??= handle;
  #|      opened();
  #|      const close = handle.closeSync.bind(handle);
  #|      live.add(close);
  #|      handle.closeSync = () => {
  #|        if (refuseClose(handle === first)) throw refusal;
  #|        close();
  #|        live.delete(close);
  #|      };
  #|    }
  #|    return handle;
  #|  };
  #|  syncBuiltinESMExports();
  #|  return () => {
  #|    fs.opendirSync = original;
  #|    syncBuiltinESMExports();
  #|    for (const close of live) close();
  #|  };
  #|}

///|
test "Model input and retirement both wait for the same failed recovery directory close" {
  for retirement_first in [false, true] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root,
      "sha256:" + "a".repeat(64),
      b"current Run",
    )
    defer close_original_model_state_test_database(database)
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(database, points, "")
    let files = client_prepare_node_original_model_recovery_files(journal, root)
    files.ensure_directories()
    let refusal = @node_journal.coded_error("EIO")
    let opens = Ref(0)
    let attempts = []
    let deny = Ref(true)
    let restore = observe_original_model_directory(
      files.pending(),
      refusal,
      () => opens.val += 1,
      same => {
        attempts.push(same)
        deny.val
      },
    )
    defer restore()
    let retained = []
    let borrow = (retirement : Bool) => {
      if retirement {
        client_borrow_node_original_model_retirement_files(
          files,
          _ => true,
          () => (),
          None,
          original => retained.push(original),
        ).map(ignore)
      } else {
        client_bind_node_original_model_state_files(files, 4096L, 1L).map(original => {
          retained.push(original)
        })
      }
    }
    guard borrow(retirement_first) is Err(first) else {
      abort("A failed recovery directory close cannot return a loan")
    }
    assert_true(physical_equal(first, refusal))
    for entrance in [retirement_first, !retirement_first] {
      guard borrow(entrance) is Err(pending) else {
        abort("A pending recovery directory was replaced")
      }
      assert_eq(
        node_content_file_error_code(pending),
        Some("PublicationStoreCleanupPending"),
      )
    }
    assert_true(retained.is_empty())
    assert_false(client_close_node_original_model_recovery_directory(files))
    assert_true(
      client_check_node_original_model_recovery_directory(files) is Err(_),
    )
    assert_eq(opens.val, 1)
    assert_eq(attempts, [true, true])
    deny.val = false
    assert_true(client_close_node_original_model_recovery_directory(files))
    assert_true(client_close_node_original_model_recovery_directory(files))
    client_check_node_original_model_recovery_directory(files).unwrap()
    assert_eq(attempts, [true, true, true])
    assert_eq(opens.val, 1)
    borrow(retirement_first).unwrap()
    assert_eq(retained.length(), 1)
    assert_true(physical_equal(retained[0], files))
    assert_eq(opens.val, 2)
    assert_eq(attempts, [true, true, true, false])
  }
}
