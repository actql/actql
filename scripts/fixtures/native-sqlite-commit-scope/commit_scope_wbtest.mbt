///|
type OriginalRead

///|
extern "C" fn prepare_read() -> OriginalRead = "actql_test_commit_scope_prepare_read"

///|
#borrow(read)
extern "C" fn enter_read(read : OriginalRead) -> Int32 = "actql_test_commit_scope_enter_read"

///|
#borrow(read)
extern "C" fn leave_read(read : OriginalRead) -> Int32 = "actql_test_commit_scope_leave_read"

///|
#borrow(read)
extern "C" fn retire_read(read : OriginalRead) -> Unit = "actql_test_commit_scope_retire_read"

///|
struct ScopeReturnControl {
  read : OriginalRead
  mut sql_entries : Int32
  mut refuse_return : Bool
  mut return_pending : Bool
}

///|
#borrow(library, control)
extern "C" fn raw_prepare_store_operation(
  library : @sqlite.Library,
  control : ScopeReturnControl,
  route : FuncRef[(ScopeReturnControl, @sqlite.Library, Int32) -> Int32],
) -> @operation_ports.ScopedStoreOperation = "actql_native_sqlite_prepare_store_operation"

///|
fn prepare_store_operation(
  library : @sqlite.Library,
  control : ScopeReturnControl,
  route : FuncRef[(ScopeReturnControl, @sqlite.Library, Int32) -> Int32],
) -> @sqlite.NativeStoreOperationOriginal {
  @sqlite.scoped_store_operation(
    raw_prepare_store_operation(library, control, route),
    @scoped_operation.ports,
  )
}

///|
test "stock SQLite confirms COMMIT when the original SQL scope return fails" {
  let read = prepare_read()
  assert_eq(enter_read(read), 0)
  let library = @sqlite.load_current_component_with_custody(
    @env.get_env_var("ACTQL_TEST_STOCK_SQLITE_COMPONENT").unwrap(),
    524288L,
    256,
  ).unwrap()
  assert_eq(leave_read(read), 0)
  let control = {
    read,
    sql_entries: 0,
    refuse_return: false,
    return_pending: false,
  }
  let original = prepare_store_operation(library, control, fn(control, _, tag) {
    match tag {
      -1 | 0 | 3 => 0
      1 => {
        control.sql_entries += 1
        enter_read(control.read)
      }
      2 if control.refuse_return => {
        control.refuse_return = false
        control.return_pending = true
        33
      }
      2 => leave_read(control.read)
      4 if control.return_pending => {
        let code = leave_read(control.read)
        if code == 0 {
          control.return_pending = false
        }
        code
      }
      _ => -1
    }
  })
  original.activate().unwrap()
  original.enter_store().unwrap()
  let path = @env.get_env_var("ACTQL_TEST_STOCK_SQLITE_DATABASE").unwrap()
  let database = library
    .open_original_remote_database_with_custody(original, path, 1024L)
    .unwrap()
  database.begin_immediate().unwrap()
  database.insert("original", "key", b"committed").unwrap() |> ignore
  control.refuse_return = true
  let committed = database.observe_transaction_step(@sqlite.Commit)
  guard committed.result is Err(failure) else {
    fail("expected failure returning from the original SQL scope")
  }
  assert_true(failure.step is @sqlite.Commit)
  assert_true(failure.reply is @sqlite.SqlConfirmed)
  assert_true(failure.issue is @sqlite.OperationRoutingAfter(None, 33))
  assert_true(committed.state is Some(Ok(@sqlite.NoActiveSqliteTransaction)))
  assert_true(control.return_pending)
  let before = control.sql_entries
  let refused = database.observe_transaction_step(@sqlite.BeginImmediate)
  guard refused.result is Err(failure) else {
    fail("expected refusal to begin another transaction")
  }
  assert_true(failure.reply is @sqlite.SqlNotIssued)
  assert_true(failure.issue is @sqlite.OperationRoutingBefore(_))
  assert_true(refused.state is None)
  assert_eq(control.sql_entries, before)
  assert_true(original.close_checked() is Err(_))
  original.enter_cleanup_work().unwrap()
  assert_false(control.return_pending)
  database.close_checked().unwrap()
  original.leave_store().unwrap()
  assert_true(database.matches_original_store_operation(original))
  original.close_checked().unwrap()
  assert_true(
    database.close_checked() is Err(@sqlite.OperationRoutingBefore(_)),
  )
  assert_eq(original.primary_code(), 33)
  assert_eq(original.cleanup_code(), 0)
  assert_eq(enter_read(read), 0)
  let retained = library
    .open_existing_database_with_custody(path, 1024L)
    .unwrap()
  assert_eq(retained.read("original", "key").unwrap().body, b"committed")
  retained.close_checked().unwrap()
  library.close_checked().unwrap()
  assert_eq(leave_read(read), 0)
  retire_read(read)
}
