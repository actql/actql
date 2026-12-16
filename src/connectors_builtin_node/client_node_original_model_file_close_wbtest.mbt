///|
extern "js" fn observe_model_original_file_close(
  path : String,
  exercise : (() -> Unit, () -> FixedArray[Int32]) -> Unit,
) -> Unit =
  #|(path, exercise) => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const { syncBuiltinESMExports } = process.getBuiltinModule('node:module');
  #|  const open = fs.openSync;
  #|  const close = fs.closeSync;
  #|  const pending = new Set();
  #|  let opens = 0, closes = 0, refuse = true;
  #|  fs.openSync = function(selected, ...args) {
  #|    const fd = open.call(this, selected, ...args);
  #|    if (selected === path) { opens++; pending.add(fd); }
  #|    return fd;
  #|  };
  #|  fs.closeSync = function(fd) {
  #|    if (pending.has(fd)) {
  #|      closes++;
  #|      if (refuse) throw Object.assign(new Error('original descriptor close refused'), {code: 'EIO'});
  #|      close.call(this, fd);
  #|      pending.delete(fd);
  #|    } else close.call(this, fd);
  #|  };
  #|  syncBuiltinESMExports();
  #|  try { exercise(() => { refuse = false; }, () => [opens, closes, pending.size]); }
  #|  finally {
  #|    fs.openSync = open;
  #|    fs.closeSync = close;
  #|    syncBuiltinESMExports();
  #|    for (const fd of pending) close.call(fs, fd);
  #|  }
  #|}

///|
test "original Model recovery keeps an unconfirmed close with the original Publisher" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let selected : @publication_host.ClientJournalPhysicalRow = {
    key: "sha256:" + "a".repeat(64),
    revision: 0L,
    body: b"current Run",
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
    key: selected.key +
    ":sha256:" +
    "b".repeat(64) +
    ":sha256:" +
    "c".repeat(64),
  }
  let body = b"{\"text\":\"original\"}"
  let cid = "sha256:" + @sha.hex(body)
  let evidence_key = Bytes::make(32, b'\x31')
  let database = open_original_model_state_test_database(
    root,
    selected.key,
    selected.body,
  )
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let writer = original_model_state_test_journal(database, points, "unknown")
  let files = bind_test_original_model_state_files(writer, root, 4096L, 21L).unwrap()
  assert_true(
    retain_node_original_model_state_at(
      files,
      selected,
      target,
      cid,
      evidence_key,
      body,
      4096L,
      _ => true,
      () => (),
    )
    is OutcomeUnknown(_, _),
  )
  let name = files.layout.file_name(target.key).unwrap()
  let physical = node_content_path(files.root, name)
  let pending_path = node_content_path(files.pending(), name)
  assert_eq(
    node_content_mark_at(physical).inode(),
    node_content_mark_at(pending_path).inode(),
  )
  let journal = original_model_state_test_journal(database, points, "")
  let cold = client_prepare_node_original_model_recovery_files(journal, root)
  let observed : Array[Int32] = []
  observe_model_original_file_close(physical, (allow_close, counts) => {
    let read = () => {
      client_bind_node_original_model_state_files(cold, 4096L, 21L)
    }
    let first = read()
    observed.push(if first is Err(_) { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
    let second = read()
    observed.push(if second is Err(_) { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
    allow_close()
    let closed = client_close_node_original_model_recovery_directory(cold)
    observed.push(if closed { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
    let reopened = read()
    observed.push(if reopened is Ok(_) { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
  })
  // The test hook has closed its injected descriptor. Release its test-owned
  // directory now, after observing that the real owner retained the unknown.
  cold.original_file_close = None
  assert_true(client_close_node_original_model_recovery_directory(cold))
  assert_eq(observed, [
    1, 1, 1, 1, // The selected original was opened once, and close was refused.
     1, 1, 1, 1, // The second recovery opened no other descriptor.
     0, 1, 1, 1, // The Publisher retains the same unconfirmed operation.
     0, 1, 1, 1, // No later recovery issues another physical close or open.
  ])
}

///|
test "original Model staging cannot publish or forget an unconfirmed close" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let selected : @publication_host.ClientJournalPhysicalRow = {
    key: "sha256:" + "a".repeat(64),
    revision: 0L,
    body: b"current Run",
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
    key: selected.key +
    ":sha256:" +
    "b".repeat(64) +
    ":sha256:" +
    "c".repeat(64),
  }
  let body = b"{\"text\":\"original\"}"
  let cid = "sha256:" + @sha.hex(body)
  let evidence_key = Bytes::make(32, b'\x31')
  let database = open_original_model_state_test_database(
    root,
    selected.key,
    selected.body,
  )
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let files = client_prepare_node_original_model_recovery_files(journal, root)
  let name = files.layout.file_name(target.key).unwrap()
  let staged = node_content_path(files.pending(), name)
  let published = node_content_path(files.root, name)
  let observed : Array[Int32] = []
  let footprints : Array[FixedArray[Int32]] = []
  observe_model_original_file_close(staged, (allow_close, counts) => {
    let save = () => {
      retain_node_original_model_state_at(
        files,
        selected,
        target,
        cid,
        evidence_key,
        body,
        4096L,
        _ => true,
        () => (),
      )
    }
    let first = save()
    observed.push(if first is DefinitelyNotCommitted(_) { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
    footprints.push(original_model_state_test_footprint(database))
    let second = save()
    observed.push(
      if second is DefinitelyNotCommitted(_) || second is Unavailable(_) {
        1
      } else {
        0
      },
    )
    for value in counts() {
      observed.push(value)
    }
    footprints.push(original_model_state_test_footprint(database))
    allow_close()
    let closed = client_close_node_original_model_recovery_directory(files)
    observed.push(if closed { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
    let saved = save()
    observed.push(if saved is Committed(_) { 1 } else { 0 })
    for value in counts() {
      observed.push(value)
    }
    footprints.push(original_model_state_test_footprint(database))
  })
  assert_eq(footprints[0], [0, 0, 0, 0])
  assert_eq(footprints[1], [0, 0, 0, 0])
  assert_eq(footprints[2], [0, 0, 0, 0])
  assert_true(node_content_mark_at(staged).is_file())
  assert_true(
    @node_journal.attempt(() => node_content_mark_at(published)) is Err(cause) &&
    node_content_missing(cause),
  )
  assert_eq(observed, [
    1, 1, 1, 1, // Rollback after the original staging close was refused.
     1, 1, 1, 1, // Refusal before another staging open.
     0, 1, 1, 1, // Close leaves an unconfirmed original owned by the Publisher.
     0, 1, 1, 1, // Still no publication or new descriptor after the refusal lifts.
  ])
}
