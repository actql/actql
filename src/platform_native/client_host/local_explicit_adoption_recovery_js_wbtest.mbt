///|
// Explicit adopt selects the already staged source in a new Read. It must not
// run the SDK installer again or borrow the interrupted installation's holder.
#cfg(target="js")
fn retry_explicit_initial_adoption(
  path : String,
  filesystem : @filesystem.LocalRootPrimitives,
  expected_intent : String,
) -> Result[Unit, NativeLocalAdoptionCaptureIssue] raise {
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let roles = @host.client_local_product_sdk_settings()
  let crypto = epoch_test_crypto()
  let original = native_local_journal_original_resources(host, pair, read, 0L)
  let construction = Some(units => original.prepare_account_construction(units))
  let adoption = original
    .stage(@arena.HostRead, () => {
      prepare_native_local_initial_adoption_capture_in_current_read_context(
        native_local_sdk_adoption_input(path, path + "/source", roles),
        crypto,
        4096,
        root_primitives=filesystem,
        construction~,
      )
    })
    .unwrap()
  defer close_original_local_host(
    () => (None, Some(adoption)),
    () => None,
    Some(resources),
    issue => issue,
    crypto~,
    with_read_cleanup=close => {
      original.stage(@arena.HostRead, () => Ok(close()), cleanup=true).unwrap()
    },
  ).unwrap()
  let reply = original
    .stage(@arena.HostRead, () => {
      Ok(
        adoption.open(
          construction~,
          canonical_journal=true,
          journal_open=Some(@local_journal.open_host_journal),
          journal_adoption_open=Some(
            @local_journal.reopen_host_journal_for_adoption,
          ),
          read_effective_account=filesystem.read_effective_account,
          initialization=SharedGenesis,
        ),
      )
    })
    .unwrap()
  if reply.issue() is Some(issue) {
    return Err(issue)
  }
  assert_eq(adoption.original_session().unwrap().intent_cid(), expected_intent)
  let journal = adoption
    .capture_journal_with_original_resources(
      host,
      pair,
      read,
      roles.journal_ttl_ms,
      roles.journal_record_limit,
      roles.journal_snapshot_bytes,
      metadata_retained=original.metadata_retained(),
    )
    .unwrap()
  if journal.open().issue() is Some(issue) {
    return Err(AdoptionJournal(issue))
  }
  Ok(())
}

///|
// Make a valid, byte-distinct Account on the same inode, then restore the
// actual original before retrying. Never change the adopted private copy.
#cfg(target="js")
extern "js" fn change_adoption_source_bytes(path : String) -> () -> Unit =
  #| path => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const original = fs.readFileSync(path);
  #|   const changed = Buffer.concat([original, Buffer.from(' ')]);
  #|   fs.writeFileSync(path, changed);
  #|   return () => {
  #|     const current = fs.readFileSync(path);
  #|     fs.writeFileSync(path, original);
  #|     if (!current.equals(changed)) throw new Error('adopt rewrote the selected source');
  #|   };
  #| }

///|
// Never initialize a missing schema while observing the interrupted COMMIT.
// A physical start needs a retained Run. Neither an intent nor a Run may exist.
#cfg(target="js")
extern "js" fn initial_adoption_receipt(
  path : String,
  scope : String,
  key : String,
) -> Bytes =
  #| (path, namespace, key) => {
  #|   const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|   const db = new DatabaseSync(path, {readOnly: true});
  #|   try {
  #|     if (!db.prepare("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='actql_records'").get()) return new Uint8Array();
  #|     const runs = db.prepare("SELECT 1 FROM actql_records WHERE namespace IN ('client_submitted_intents', 'client_runs', 'client_run_id_index', 'client_run_execution_decisions')").get();
  #|     if (runs) throw new Error('adoption published Run state');
  #|     const rows = db.prepare('SELECT record_key, revision, body FROM actql_records WHERE namespace=?').all(namespace);
  #|     if (!rows.length) return new Uint8Array();
  #|     const [row] = rows;
  #|     if (rows.length !== 1 || row.record_key !== key || row.revision !== 0 || !row.body.length) {
  #|       throw new Error('expected exactly one first adoption receipt at revision zero');
  #|     }
  #|     return row.body;
  #|   } finally { db.close(); }
  #| }

///|
#cfg(target="js")
test "only explicit adopt with the same intent and source can finish an interrupted first COMMIT" {
  let (parent, root_opening, custody) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let _ = {
    let interrupted = Ref(0)
    let restore : Ref[() -> Unit] = Ref(() => ())
    defer (restore.val)()
    let open_journal = (filename, fresh, limit) => {
      if interrupted.val == 0 && fresh {
        restore.val = interrupt_initial_journal_commit(filename, false, () => {
          interrupted.val += 1
        })
      }
      @local_journal.open_host_journal(filename, fresh, limit)
    }
    exercise_initial_recovery_open(path, parent, filesystem, open_journal, (
      result,
      journal,
      _,
      _,
    ) => {
      assert_eq(interrupted.val, 1)
      assert_true(
        result
        is Err(
          AdoptedSdkJournal(
            AdoptionJournal(
              JournalAdoption(
                DatabasePending(
                  _,
                  JournalStepFailed(SqlStep(@sqlite.Commit, _), None),
                ),
              ),
            ),
          ),
        ),
      )
      assert_true(journal is None)
    })
  }
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  let directory = @host.client_local_journal_state_directory()
  let state = root.open_child(directory).unwrap()
  defer state.close().unwrap()
  let source = root.open_child("source").unwrap()
  defer source.close().unwrap()
  let database = @host.client_local_journal_database_filename()
  let db_path = path + "/" + directory + "/" + database
  let original = state.inspect_generation(database).unwrap().unwrap()
  let originals = () => {
    (
      local_adoption_read(state, "initialization.json", 8192L).unwrap(),
      local_adoption_read(state, "journal-initializing.json", 8192L).unwrap(),
      local_adoption_read(state, "account.json", 65536L).unwrap(),
      local_adoption_read(state, @host.ContentKeyMaterial.filename(), 4096L).unwrap(),
      local_adoption_read(state, @host.ContentKeyBinding.filename(), 4096L).unwrap(),
      local_adoption_read(source, "account.json", 65536L).unwrap(),
    )
  }
  let retained = originals()
  assert_true(retained.2.0 == retained.5.0)
  let key = @host.client_local_journal_adoption_point().key
  let nonce = @host.client_local_initialization_record_nonce(retained.0.0).unwrap()
  let verify = (committed : Bool) => {
    assert_true(originals() == retained)
    let file = state.inspect_generation(database).unwrap().unwrap()
    assert_eq((file.device, file.inode), (original.device, original.inode))
    let receipt = initial_adoption_receipt(db_path, key.namespace_name, key.key)
    if !committed {
      assert_eq(file, original)
      assert_eq(receipt.length(), 0)
    } else {
      let fields = @host.client_local_original_record_fields(receipt, [
        "custody_cid", "device", "inode", "store_id", "version",
      ]).unwrap()
      assert_eq(fields, [
        "sha256:" + @sha.hex(retained.1.0),
        original.device.to_string(),
        original.inode.to_string(),
        "sha256:" +
        @sha.hex(@utf8.encode("actql-local-state-store\u0000" + nonce)),
        "actql-native-local-journal-custody/0.1",
      ])
    }
  }
  verify(false)
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (result, journal, _, _) => {
      assert_true(result is Err(AdoptedSdkObservation(_)))
      assert_true(journal is None)
    },
  )
  verify(false)
  let uncommitted = local_adoption_read(state, database, original.size).unwrap()
  let intent = "sha256:" + @sha.hex(retained.0.0)
  let refused = {
    let put_back = change_adoption_source_bytes(path + "/source/account.json")
    defer put_back()
    retry_explicit_initial_adoption(path, filesystem, intent)
  }
  verify(false)
  assert_true(
    local_adoption_read(state, database, original.size).unwrap() == uncommitted,
  )
  assert_true(refused is Err(AdoptionOriginal(SourceChanged)))
  match retry_explicit_initial_adoption(path, filesystem, intent) {
    Ok(_) => ()
    Err(
      AdoptionJournal(
        JournalAdoption(DatabasePending(_, Physical(@sqlite.Physical(reason)))),
      ),
    ) => fail("explicit adopt did not complete the first COMMIT: " + reason)
    Err(_) => fail("explicit adopt refused the original intent and bytes")
  }
  verify(true)
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (result, journal, _, _) => {
      assert_true(result is Ok(None))
      assert_true(journal is Some(_))
    },
  )
  verify(true)
  assert_true(
    retry_explicit_initial_adoption(path, filesystem, intent) is Ok(_),
  )
  verify(true)
}
