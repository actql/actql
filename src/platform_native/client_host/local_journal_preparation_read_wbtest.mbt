///|
test "Effect task turns borrow the original Request once at start and completion" {
  for task in [0, 1] {
    let active = Ref(false)
    let borrows = Ref(0)
    let entered : Array[Bool] = []
    let boundaries : Array[Bool] = []
    let (turn, boundary) = file_effect_task_request_turns(index => index == 1, action => {
      borrows.val += 1
      guard !active.val else { return false }
      active.val = true
      action()
      active.val = false
      true
    })
    for _ in 0..<2 {
      assert_true(
        turn(task, () => {
          entered.push(active.val)
          boundaries.push(boundary(task, () => entered.push(active.val)))
        }),
      )
      assert_false(active.val)
    }
    assert_eq(borrows.val, 2)
    assert_eq(boundaries, [true, true])
    let turn_has_request = task == 0
    assert_eq(entered, [turn_has_request, true, turn_has_request, true])
  }
}

///|
// An ordinary legacy Library fixture cannot acquire the original Read route.
// These are actual Journal/descriptor refusal tests, not a funded pair positive.
#cfg(target="native")
fn preparation_read_refusal_without_pair() -> (@sqlite.Library, @crypto.Library) raise {
  let capture = journal_capture_fixture("preparation-without-original-read")
  assert_eq(capture.open().issue_family(), 0)
  let calls = Ref(0)
  // Counterfeit callback metadata is only a refusal test. It cannot construct
  // an entered Read, and nested entry must not touch a physical original.
  capture.read_operation = capture.read_operation
    .try_enter()
    .unwrap()
    .invalidate()
  assert_true(
    capture.with_original_read(fn(_host) { calls.val += 1 })
    is Err(OriginalResourceScopePending),
  )
  assert_eq(calls.val, 0)
  capture.read_operation = @host.client_journal_read_operation_idle()
  assert_true(
    read_binding_in_original_read(capture, fn(_host, _operations) {
      calls.val += 1
      Ok(())
    })
    is Err(OriginalRead(None, OriginalResourceScopePending)),
  )
  assert_eq(calls.val, 0)
  assert_true(
    capture.with_original_read(fn(_host) {
      calls.val += 1
      "must not run"
    })
    is Err(InvalidInput),
  )
  assert_eq(calls.val, 0)
  assert_true(
    capture.submission_originals_in_original_read()
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.check_current_in_original_read()
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.selected_configuration_in_original_read("config.json")
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.configuration_in_original_read()
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.lookup_submitted_run_original_by_id_in_original_read(
      "principal", "connection", "selector-only",
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.lookup_submitted_run_state_by_id_in_original_read(
      "principal", "connection", "selector-only",
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.lookup_submitted_intent_by_request_id_in_original_read(
      "principal",
      "connection",
      "scope",
      "sha256:" + "a".repeat(64),
      0.0,
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.authority_scope_cid_in_original_read("principal", "connection")
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.authorize_in_original_read({
      principal: "principal",
      connection: "connection",
      resource: "run",
      operation: "submit",
    })
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.issue_epoch_in_original_read(
      "principal", "connection", "scope", 0.0,
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.submission_nonce_in_original_read(
      "principal", "connection", "scope",
    )
    is Err(OriginalResourceScopePending),
  )
  let (cancel_request, _, _, _) = journal_test_run(
    "unentered-cancel-request", "unentered-cancel-run",
  )
  assert_true(
    capture.lookup_cancellation_in_original_read(
      "principal",
      "connection",
      "scope",
      cancel_request,
      "namespace",
      "cancel",
      0,
      None,
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.cancel_operation_in_original_read(
      "principal",
      "connection",
      "scope",
      cancel_request,
      "namespace",
      "cancel",
      0,
      {
        binding: None,
        reference: None,
        observe: (_, _) => {
          calls.val += 1
          Ok(false)
        },
      },
      None,
    )
    is Err(OriginalResourceScopePending),
  )
  assert_eq(calls.val, 0)
  let runtime = local_runtime_empty(None)
  assert_true(
    capture.bind_packaged_runtime_in_original_read(
      runtime, "principal", "connection", "environment.json", "run.json", "runtime.json",
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.require_packaged_runtime_upgrade_in_original_read()
    is Err(OriginalResourceScopePending),
  )
  assert_true(capture.original_host().unwrap().packaged_runtime is None)
  runtime.close().unwrap()
  // Refusing an unrelated operational route does not rewrite the original
  // ordinary Host's current checks or turn it into a scoped original.
  assert_eq(capture.check_current().issue_family(), 0)
  assert_true(capture.original_resources is None)
  assert_false(capture.descriptor_cleanup_acknowledged())
  assert_eq(capture.close().issue_family(), 0)
  assert_true(
    capture.issue_epoch_in_original_read(
      "principal", "connection", "scope", 0.0,
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.submission_nonce_in_original_read(
      "principal", "connection", "scope",
    )
    is Err(OriginalResourceScopePending),
  )
  let library = capture.library.unwrap()
  // The explicit legacy Library is not the selected-component checked-close
  // route. A descriptor ACK cannot promote it to that separate physical ACK.
  assert_true(library.close_checked() is Err(Physical(_)))
  (library, capture.crypto)
}

///|
#cfg(target="native")
fn preparation_read_scope_stop() -> (@sqlite.Library, @crypto.Library) raise {
  let capture = journal_capture_fixture("preparation-scope-stop")
  assert_eq(capture.open().issue_family(), 0)
  let host = capture.original_host().unwrap()
  let database = host.database
  let before = database.read("client_local_adoption", "adoption").unwrap()
  capture.finish_pending_original_scope().unwrap()
  assert_true(capture.closing)
  assert_false(capture.descriptor_cleanup_acknowledged())
  assert_eq(capture.open().issue_family(), 3)
  assert_true(
    capture.with_original_read(fn(_host) { "must not run" })
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.require_packaged_runtime_upgrade_in_original_read()
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.authority_scope_cid_in_original_read("principal", "connection")
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.lookup_submitted_intent_by_request_id_in_original_read(
      "principal",
      "connection",
      "scope",
      "sha256:" + "a".repeat(64),
      0.0,
    )
    is Err(OriginalResourceScopePending),
  )
  assert_true(
    capture.authorize_in_original_read({
      principal: "principal",
      connection: "connection",
      resource: "run",
      operation: "submit",
    })
    is Err(OriginalResourceScopePending),
  )
  assert_eq(
    database.read("client_local_adoption", "adoption").unwrap().body,
    before.body,
  )
  adoption_open_require_locked(host.session.parent)
  assert_eq(capture.close().issue_family(), 0)
  assert_true(capture.descriptor_cleanup_acknowledged())
  assert_true(
    database.read("client_local_adoption", "adoption")
    is Err(@sqlite.DatabaseClosed),
  )
  assert_eq(capture.close().issue_family(), 0)
  let library = capture.library.unwrap()
  assert_true(library.close_checked() is Err(Physical(_)))
  (library, capture.crypto)
}

///|
#cfg(target="native")
test "preparation read refuses an ordinary Host before the callback or selected getters" {
  let (library, crypto) = preparation_read_refusal_without_pair()
  // Returning the helper's aliases cannot turn this legacy fixture into an
  // original selected component or manufacture its missing Library ACK.
  assert_true(library.close_checked() is Err(Physical(_)))
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "finishing a captured scope fences new work without acknowledging original DB or lock retirement" {
  let (library, crypto) = preparation_read_scope_stop()
  assert_true(library.close_checked() is Err(Physical(_)))
  crypto.close_checked().unwrap()
}

///|
// Actual inactive routing metadata can precede open. A legacy Library still
// cannot acquire the paired Read or initialize a Journal through this entrance.
#cfg(target="native")
test "prepared read refuses a missing pair and retires inactive routing without opening" {
  let capture = journal_capture_fixture("read-unopened-routing")
  let session = capture.original_session()
  // The existing-only fixture already owns a seeded Journal. Refusal must
  // preserve that original; it cannot make an existing file disappear.
  let database_original = session.root
    .inspect_generation("client.sqlite3")
    .unwrap()
  assert_true(database_original is Some(_))
  let library = capture.library.unwrap()
  let runtime = local_runtime_empty(None)
  let routing = prepare_native_local_original_store_operation(
    capture,
    runtime,
    ScopedLibrary(library),
  ).unwrap()
  assert_false(routing.pending_scope().unwrap())
  let calls = Ref(0)
  assert_true(
    capture.with_original_read(fn(_host) { calls.val += 1 })
    is Err(InvalidInput),
  )
  assert_eq(calls.val, 0)
  assert_true(capture.original_host() is None)
  assert_true(capture.original_failure() is None)
  assert_eq(capture.check_current().issue_family(), 1)
  assert_eq(
    session.root.inspect_generation("client.sqlite3").unwrap(),
    database_original,
  )
  routing.close_checked().unwrap()
  assert_false(session.closed)
  adoption_open_require_locked(session.parent)
  assert_eq(capture.close().issue_family(), 0)
  runtime.close().unwrap()
  assert_true(library.close_checked() is Err(Physical(_)))
  capture.crypto.close_checked().unwrap()
}

///|
test "a volatile or returned Journal never enters the durable pre-Run hold Write" {
  let writes = Ref(0)
  let save = () => {
    writes.val += 1
    Ok(())
  }
  let hold = storage => {
    with_durable_preparation_hold(storage, () => "refused", save)
  }
  assert_eq(hold(Some(Volatile)), Err("refused"))
  assert_eq(hold(None), Err("refused"))
  assert_eq(writes.val, 0)
  hold(Some(Durable)).unwrap()
  assert_eq(writes.val, 1)
}

///|
#cfg(target="js")
async test "retained Run observation shares the original snapshot while another Journal writer is active" {
  with_published_values_for_read_test((capture, _, _, policy, reference) => {
    let session = capture.original_host().unwrap().session
    let path = session.state_path + "/" + session.journal_filename()
    let writer = @local_journal.open_host_journal(path, false, 65536L).unwrap()
    defer writer.close_checked().unwrap()
    let (principal, connection) = policy.subjects()
    let run_id = native_client_submission_request_id(reference)
    let observe = () => {
      capture
      .with_original_read(_ => {
        capture.lookup_submitted_run_state_by_id_in_original_read(
          principal, connection, run_id,
        )
      })
      .unwrap()
      .unwrap()
      .unwrap()
    }
    let before = observe()
    writer.begin_immediate().unwrap()
    let locked = observe()
    assert_eq(
      native_client_submission_reference_wire(locked.reference()),
      native_client_submission_reference_wire(reference),
    )
    assert_eq(locked.state().wire(), before.state().wire())
    assert_eq(
      locked.state().control_revision(),
      before.state().control_revision(),
    )
    assert_true(locked.state().has_published_manifest())
    let selected = capture
      .with_original_read(_ => {
        let authority = capture
          .admit_run_read_in_original_read(principal, connection)
          .unwrap()
        capture.observe_saved_run_in_original_read(authority, locked.original())
      })
      .unwrap()
      .unwrap()
      .unwrap()
    assert_eq(selected.wire(), locked.state().wire())
    assert_eq(selected.control_revision(), locked.state().control_revision())
    let denied = capture.with_original_read(_ => {
      capture.lookup_submitted_run_state_by_id_in_original_read(
        "foreign-principal", connection, run_id,
      )
    })
    assert_true(denied is Ok(Ok(Err(Journal(AuthorizationDenied)))))
    let missing = capture.with_original_read(_ => {
      capture.lookup_submitted_run_state_by_id_in_original_read(
        principal, connection, "never-admitted",
      )
    })
    assert_true(missing is Ok(Ok(Err(Unavailable))))
    writer.rollback().unwrap()
    assert_eq(observe().state().wire(), before.state().wire())
  })
}
