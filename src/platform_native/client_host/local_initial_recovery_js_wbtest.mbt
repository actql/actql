///|
#cfg(target="js")
extern "js" fn interrupt_initial_journal_commit(
  path : String,
  committed : Bool,
  on_interrupt : () -> Unit,
) -> () -> Unit =
  #| (path, committed, interrupted) => {
  #|   const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|   const {realpathSync} = process.getBuiltinModule('node:fs');
  #|   const selected = realpathSync(path);
  #|   const descriptor = Object.getOwnPropertyDescriptor(DatabaseSync.prototype, 'exec');
  #|   let pending = true;
  #|   Object.defineProperty(DatabaseSync.prototype, 'exec', {...descriptor, value(sql) {
  #|     const location = this.location();
  #|     if (!pending || sql !== 'COMMIT' || !location || realpathSync(location) !== selected) {
  #|       return descriptor.value.call(this, sql);
  #|     }
  #|     pending = false;
  #|     if (committed) descriptor.value.call(this, sql);
  #|     interrupted();
  #|     throw new Error('Original installation COMMIT interrupted');
  #|   }});
  #|   return () => Object.defineProperty(DatabaseSync.prototype, 'exec', descriptor);
  #| }

///|
#cfg(target="js")
fn exercise_initial_recovery_open(
  path : String,
  parent : String,
  filesystem : @filesystem.LocalRootPrimitives,
  journal_open : NativeLocalJournalOpen,
  observe : (
    Result[String?, NativeLocalAdoptedSdkOpenIssue],
    NativeLocalJournalCapture?,
    () -> Result[Unit, NativeLocalHostCloseIssue],
    () -> Bool,
  ) -> Unit raise,
  return_read_children~ : () -> Result[Unit, NativeLocalHostCloseIssue] = () => {
    Ok(())
  },
  request_preparation? : @resources.LedgerLimits,
  crypto~ : @crypto.Library = epoch_test_crypto(),
) -> Unit raise {
  let (result, journal, close, live) = open_initial_recovery_fixture(
    path, parent, filesystem, journal_open, return_read_children, request_preparation,
    crypto,
  )
  defer close().unwrap()
  observe(result, journal, close, live)
}

///|
#cfg(target="js")
fn open_initial_recovery_fixture(
  path : String,
  parent : String,
  filesystem : @filesystem.LocalRootPrimitives,
  journal_open : NativeLocalJournalOpen,
  return_read_children : () -> Result[Unit, NativeLocalHostCloseIssue],
  request_preparation : @resources.LedgerLimits?,
  crypto : @crypto.Library,
) -> (
  Result[String?, NativeLocalAdoptedSdkOpenIssue],
  NativeLocalJournalCapture?,
  () -> Result[Unit, NativeLocalHostCloseIssue],
  () -> Bool,
) {
  let resources = open_fixed_test_read_resources(request_preparation?)
  let (host, read, pair) = resources.originals().unwrap()
  let opening = prepare_native_local_retained_product_opening(
    path,
    4096,
    host,
    pair,
    read,
    crypto,
    0L,
    journal_open~,
    root_primitives=filesystem,
    shared=true,
  )
  let adoption = Ref(None)
  let journal = Ref(None)
  let close_host = () => {
    close_original_local_host(
      () => (Some(opening), adoption.val),
      () => None,
      Some(resources),
      issue => issue,
      return_read_children~,
    )
  }
  let closed = Ref(false)
  let close = () => {
    if closed.val {
      Ok(())
    } else {
      close_host().map(_ => closed.val = true)
    }
  }
  let result = opening.open_adopted_sdk_journal(
    filesystem.read_effective_account,
    value => adoption.val = Some(value),
    value => journal.val = Some(value),
    operator_home=parent,
    source_profile=None,
    require_mock=false,
    https=None,
    fresh_at=Some("1970-01-01T00:00:01.000Z"),
  )
  (result, journal.val, close, () => resources.originals() is Some(_))
}

///|
#cfg(target="js")
test "SDK installation COMMIT interruption reopens only a committed adoption receipt" {
  let filesystem = @node_filesystem.node_local_filesystem()
  for committed in [false, true] {
    let (parent, root_opening, custody) = product_staging_test_roots()
    let path = parent + "/sdk-installation"
    let opens : Array[Bool] = []
    let interruptions = Ref(0)
    let restore : Ref[() -> Unit] = Ref(() => ())
    defer (restore.val)()
    let open_journal = (filename, fresh, max_body) => {
      opens.push(fresh)
      if opens.length() == 1 && fresh {
        restore.val = interrupt_initial_journal_commit(filename, committed, () => {
          interruptions.val += 1
        })
      }
      @local_journal.open_host_journal(filename, fresh, max_body)
    }
    exercise_initial_recovery_open(path, parent, filesystem, open_journal, (
      result,
      journal,
      _,
      _,
    ) => {
      assert_eq(interruptions.val, 1)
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

    let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
    defer root.close().unwrap()
    let state = root
      .open_child(@host.client_local_journal_state_directory())
      .unwrap()
    defer state.close().unwrap()
    let filename = @host.client_local_journal_database_filename()
    let original = state.inspect_generation(filename).unwrap().unwrap()
    let marker = local_adoption_read(state, "journal-initializing.json", 8192L).unwrap()
    let key_name = @host.ContentKeyMaterial.filename()
    let key_original = state.inspect_generation(key_name).unwrap().unwrap()
    let read_adoption_receipt = () => {
      let database = @local_journal.open_host_journal(
        path +
        "/" +
        @host.client_local_journal_state_directory() +
        "/" +
        filename,
        false,
        65536L,
      ).unwrap()
      defer database.close_checked().unwrap()
      let point = @host.client_local_journal_adoption_point()
      let row = database
        .read_with_body_limit(
          point.key.namespace_name,
          point.key.key,
          point.max_body_bytes,
        )
        .unwrap()
      (row.revision, row.body)
    }
    let receipt = if committed { Some(read_adoption_receipt()) } else { None }
    exercise_initial_recovery_open(path, parent, filesystem, open_journal, (
      result,
      journal,
      _,
      _,
    ) => {
      if committed {
        assert_true(result is Ok(None))
        assert_true(journal is Some(_))
      } else {
        assert_true(result is Err(AdoptedSdkObservation(_)))
        assert_true(journal is None)
      }
    })
    assert_eq(opens, [true, false])
    if receipt is Some(original_receipt) {
      assert_eq(original_receipt.0, 0L)
      assert_eq(read_adoption_receipt(), original_receipt)
    }
    let reopened = state.inspect_generation(filename).unwrap().unwrap()
    assert_eq(
      (reopened.device, reopened.inode),
      (original.device, original.inode),
    )
    assert_eq(
      local_adoption_read(state, "journal-initializing.json", 8192L).unwrap(),
      marker,
    )
    assert_eq(state.inspect_generation(key_name).unwrap(), Some(key_original))
  }
}

///|
#cfg(target="js")
test "SDK installation refuses to regenerate an interrupted Content key on reopen" {
  let (parent, root_opening, custody) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let stage = "/" + @host.ContentKeyMaterial.filename() + ".stage"
  let creates = Ref(0)
  let opens = Ref(0)
  let primitives = {
    ..filesystem,
    ordinary_file_write: None,
    create_exclusive: (target, mode) => {
      if target.has_suffix(stage) {
        creates.val += 1
        if creates.val == 1 {
          return Err(
            @filesystem.WriterCreate(
              "Original Content key creation interrupted",
            ),
          )
        }
      }
      (filesystem.create_exclusive)(target, mode)
    },
  }
  let open_journal = (filename, fresh, max_body) => {
    opens.val += 1
    @local_journal.open_host_journal(filename, fresh, max_body)
  }
  exercise_initial_recovery_open(path, parent, primitives, open_journal, (
    result,
    journal,
    _,
    _,
  ) => {
    assert_true(
      result
      is Err(
        AdoptedSdkJournal(
          AdoptionOriginal(
            Filesystem(
              @filesystem.WriterCreate(
                "Original Content key creation interrupted",
              ),
            ),
          ),
        ),
      ),
    )
    assert_true(journal is None)
  })
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  let state = root
    .open_child(@host.client_local_journal_state_directory())
    .unwrap()
  defer state.close().unwrap()
  let binding = @host.ContentKeyBinding.filename()
  let original = local_adoption_read(state, binding, 4096L).unwrap()
  exercise_initial_recovery_open(path, parent, primitives, open_journal, (
    result,
    journal,
    _,
    _,
  ) => {
    assert_true(result is Err(AdoptedSdkObservation(_)))
    assert_true(journal is None)
  })
  assert_eq(creates.val, 1)
  assert_eq(opens.val, 0)
  assert_eq(local_adoption_read(state, binding, 4096L).unwrap(), original)
  assert_eq(
    state.inspect_generation(@host.ContentKeyMaterial.filename()).unwrap(),
    None,
  )
  assert_eq(
    state
    .inspect_generation(@host.client_local_journal_database_filename())
    .unwrap(),
    None,
  )
}
