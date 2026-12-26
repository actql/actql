///|
fn epoch_cursor(wire : String) -> @decode.Cursor? {
  let value = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 4096,
    max_nodes: 32,
    max_depth: 4,
  }).to_option()
  value.bind(value => {
    @decode.admit(value, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: 1024,
      max_total_string_bytes: 4096,
    }).to_option()
  })
}

///|
#cfg(target="native")
fn epoch_test_database(name : String) -> @sqlite.Database {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  library.open_database(root + "/" + name + ".sqlite3", 65536L).unwrap()
}

///|
#cfg(target="native")
fn epoch_test_crypto() -> @crypto.Library {
  @crypto.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
}

///|
#cfg(target="js")
extern "js" fn create_epoch_test_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const os = process.getBuiltinModule('node:os');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'actql-epoch-test-'));
  #|   process.once('exit', () => fs.rmSync(directory, { recursive: true, force: true }));
  #|   return directory;
  #| }

///|
#cfg(target="js")
let epoch_test_directory : Ref[String?] = Ref(None)

///|
#cfg(target="js")
extern "js" fn create_epoch_test_database_file(filename : String) -> Bool =
  #| filename => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   try {
  #|     fs.writeFileSync(filename, '', { flag: 'wx', mode: 0o600 });
  #|     return true;
  #|   } catch (error) {
  #|     if (error.code === 'EEXIST') return false;
  #|     throw error;
  #|   }
  #| }

///|
#cfg(target="js")
fn epoch_test_database(name : String) -> @sqlite.Database {
  let directory = match epoch_test_directory.val {
    Some(directory) => directory
    None => {
      let directory = create_epoch_test_directory()
      epoch_test_directory.val = Some(directory)
      directory
    }
  }
  let filename = directory + "/" + name + ".sqlite3"
  let fresh = create_epoch_test_database_file(filename)
  let database = @local_journal.open_host_journal(filename, fresh, 65536L).unwrap()
  if fresh {
    initialize_test_pinned_journal_catalog(database)
  }
  database
}

///|
#cfg(target="js")
#module("node:crypto")
extern "js" fn epoch_test_random_bytes(count : Int32) -> Bytes = "randomBytes"

///|
#cfg(target="js")
#module("node:crypto")
extern "js" fn epoch_test_timing_safe_equal(
  left : Bytes,
  right : Bytes,
) -> Bool = "timingSafeEqual"

///|
#cfg(target="js")
fn epoch_test_crypto() -> @crypto.Library {
  @crypto.bind_local_crypto({
    random: count => Ok(epoch_test_random_bytes(count)),
    equal_tag: (left, right) => {
      Ok(
        left.length() == right.length() &&
        epoch_test_timing_safe_equal(left, right),
      )
    },
    verify_ed25519: None,
    ed25519_public_key_raw32: None,
    generate_ed25519_private_pem: None,
    sign_original_ed25519: None,
    project_original_ed25519: None,
    private_cipher: None,
  }).unwrap()
}

///|
test "Native epoch authentication and expiry watermark survive SQLite reopen" {
  let first = epoch_test_database("client-epoch-reopen")
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(first, crypto).unwrap()
  let authority = open_native_client_epoch_authority(first, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let wire = native_client_submission_epoch_wire(epoch)
  assert_eq(
    authority
    .verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1001.0,
      operations=standalone_journal_access(authority.database),
    )
    .unwrap(),
    @scope.Admissible,
  )
  assert_eq(
    authority
    .verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1100.0,
      operations=standalone_journal_access(authority.database),
    )
    .unwrap(),
    @scope.Expired,
  )
  first.close_checked().unwrap()
  let second = epoch_test_database("client-epoch-reopen")
  let restored = open_native_client_epoch_authority(second, crypto, 100.0).unwrap()
  let epoch = admit_native_client_submission_epoch(wire).unwrap()
  // Wall-clock rollback cannot renew admission. Authenticated lookup may still
  // use the original expired identity without issuing another Submission.
  assert_eq(
    restored
    .verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1001.0,
      operations=standalone_journal_access(restored.database),
    )
    .unwrap(),
    @scope.Expired,
  )
  assert_true(
    initialize_native_client_epoch_authority(second, crypto)
    is Err(AlreadyInitialized),
  )
  second.close_checked().unwrap()
}

///|
test "retained HTTPS issues and reopens a seven-day epoch in the fixed Journal" {
  let day = 86400000.0
  let ttl = 7.0 * day
  let profile = @host.ConfiguredHttpsHost
  assert_true(valid_local_journal_options(day, 8, 65536L))
  assert_false(valid_local_journal_options(day + 1.0, 8, 65536L))
  assert_false(
    valid_local_journal_options(
      day + 1.0,
      8,
      65536L,
      epoch_profile=@host.ConfiguredHost,
    ),
  )
  assert_true(
    valid_local_journal_options(ttl, 8, 65536L, epoch_profile=profile),
  )
  assert_false(
    valid_local_journal_options(ttl + 1.0, 8, 65536L, epoch_profile=profile),
  )

  let path = retained_https_epoch_test_path()
  let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
  let crypto = epoch_test_crypto()
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  initialize_native_client_epoch_in_transaction(database, crypto).unwrap()
  database.commit().unwrap()
  assert_true(
    open_native_client_epoch_authority(database, crypto, ttl)
    is Err(InvalidInput),
  )
  assert_true(
    open_native_client_epoch_authority_with_reads(
      database,
      crypto,
      ttl + 1.0,
      profile~,
    )
    is Err(InvalidInput),
  )
  let authority = open_native_client_epoch_authority_with_reads(
    database,
    crypto,
    ttl,
    profile~,
  ).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let start = 1000.0
  let issued = authority.issue_epoch(scope, true, start).unwrap()
  let wire = native_client_submission_epoch_wire(issued)
  database.close_checked().unwrap()

  let database = @local_journal.open_host_journal(path, false, 65536L).unwrap()
  let restored = open_native_client_epoch_authority_with_reads(
    database,
    crypto,
    ttl,
    profile~,
  ).unwrap()
  let epoch = admit_native_client_submission_epoch(wire).unwrap()
  let operations = standalone_journal_access(database)
  assert_eq(
    restored
    .verify_epoch_with_operations(
      epoch,
      scope,
      true,
      start + day + 1.0,
      operations~,
    )
    .unwrap(),
    @scope.Admissible,
  )
  assert_eq(
    restored
    .verify_epoch_with_operations(epoch, scope, true, start + ttl, operations~)
    .unwrap(),
    @scope.Expired,
  )
  let last = 9007199254740991.0 - ttl
  let (_, before, revision) = read_epoch_custody(database).unwrap()
  assert_true(
    restored.issue_epoch(scope, true, last + 1.0) is Err(InvalidInput),
  )
  let (_, observed, after) = read_epoch_custody(database).unwrap()
  assert_eq((observed, after), (before, revision))
  restored.issue_epoch(scope, true, last).unwrap() |> ignore
  database.close_checked().unwrap()
  crypto.close_checked().unwrap()
}

///|
test "Native epoch authentication binds every body field and current authority" {
  let database = epoch_test_database("client-epoch-binding")
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let wire = native_client_submission_epoch_wire(epoch)
  let changed_scope = "sha256:" + "b".repeat(64)
  let body = @decode.open_object(
    epoch_cursor(@scope.submission_epoch_wire(epoch.body)).unwrap(),
  ).unwrap()
  let nonce = epoch_text(body, "epoch_nonce").unwrap()
  let nonce_bytes = epoch_hex_bytes(nonce).unwrap()
  let changed_nonce = epoch_hex(
    Bytes::makei(32, i => {
      if i == 0 {
        nonce_bytes[i] ^ 1
      } else {
        nonce_bytes[i]
      }
    }),
  )
  let changed_tag = epoch_hex(
    Bytes::makei(32, i => if i == 0 { epoch.tag[i] ^ 1 } else { epoch.tag[i] }),
  )
  for
    changed in [
      wire.replace(old=scope, new=changed_scope),
      wire.replace(old=nonce, new=changed_nonce),
      wire.replace(old=epoch_hex(epoch.tag), new=changed_tag),
      wire.replace(old="\"expiresAt\":1100", new="\"expiresAt\":1200"),
      wire.replace(old="\"notBefore\":1000", new="\"notBefore\":999"),
    ] {
    let altered = admit_native_client_submission_epoch(changed).unwrap()
    assert_true(
      authority.verify_epoch_with_operations(
        altered,
        scope,
        true,
        1001.0,
        operations=standalone_journal_access(authority.database),
      )
      is Err(Unverifiable),
    )
  }
  assert_true(
    authority.verify_epoch_with_operations(
      epoch,
      changed_scope,
      true,
      1001.0,
      operations=standalone_journal_access(authority.database),
    )
    is Err(ScopeMismatch),
  )
  assert_true(
    authority.verify_epoch_with_operations(
      epoch,
      scope,
      false,
      1001.0,
      operations=standalone_journal_access(authority.database),
    )
    is Err(AuthorizationDenied),
  )
  assert_true(
    authority.issue_epoch(scope, false, 1001.0) is Err(AuthorizationDenied),
  )
  assert_true(
    admit_native_client_submission_epoch(
      wire.replace(old="\"version\":", new="\"foreign\":0,\"version\":"),
    )
    is Err(Unverifiable),
  )
  assert_true(
    admit_native_client_submission_epoch(
      wire.replace(
        old="\"notBefore\":1000",
        new="\"notBefore\":1000,\"notBefore\":1000",
      ),
    )
    is Err(Unverifiable),
  )
  let altered = admit_native_client_submission_epoch(
    wire.replace(old=epoch_hex(epoch.tag), new=changed_tag),
  ).unwrap()
  assert_true(
    authority.verify_epoch_with_operations(
      altered,
      scope,
      true,
      1200.0,
      operations=standalone_journal_access(authority.database),
    )
    is Err(Unverifiable),
  )
  assert_eq(
    authority
    .verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1001.0,
      operations=standalone_journal_access(authority.database),
    )
    .unwrap(),
    @scope.Expired,
  )
  database.close_checked().unwrap()
}

///|
test "Native epoch custody loss is refused and never creates replacement keys" {
  let database = epoch_test_database("client-epoch-custody")
  let crypto = epoch_test_crypto()
  assert_true(
    open_native_client_epoch_authority(database, crypto, 100.0)
    is Err(CustodyLost),
  )
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let retained = database.read("client_submission_epoch", "authority").unwrap()
  ignore(
    database
    .compare_exchange(
      "client_submission_epoch",
      "authority",
      retained.revision,
      b"{\"version\":\"actql-native-submission-epoch-custody/0.1\"}",
    )
    .unwrap(),
  )
  assert_true(
    authority.verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1001.0,
      operations=standalone_journal_access(authority.database),
    )
    is Err(CustodyLost),
  )
  assert_true(
    open_native_client_epoch_authority(database, crypto, 100.0)
    is Err(CustodyLost),
  )
  assert_true(
    initialize_native_client_epoch_authority(database, crypto)
    is Err(AlreadyInitialized),
  )
  database.close_checked().unwrap()
}

///|
test "epoch verification consumes one custody read and preserves a no-op durable watermark" {
  let database = epoch_test_database("epoch-once-watermark")
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let original = database.read("client_submission_epoch", "authority").unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  assert_eq(
    authority
    .verify_epoch_with_operations(epoch, scope, true, 1000.0, operations~)
    .unwrap(),
    @scope.Admissible,
  )
  assert_eq(
    calls
    .filter(value => value == "read:client_submission_epoch:authority")
    .length(),
    1,
  )
  assert_false(calls.any(value => value.has_prefix("compare_exchange:")))
  let retained = database.read("client_submission_epoch", "authority").unwrap()
  assert_eq(retained.revision, original.revision)
  assert_eq(retained.body, original.body)
  calls.clear()
  assert_eq(
    authority
    .verify_epoch_with_operations(epoch, scope, true, 1100.0, operations~)
    .unwrap(),
    @scope.Expired,
  )
  assert_eq(
    calls
    .filter(value => value == "read:client_submission_epoch:authority")
    .length(),
    1,
  )
  assert_eq(
    calls
    .filter(value => {
      value == "compare_exchange:client_submission_epoch:authority"
    })
    .length(),
    1,
  )
  let advanced = database.read("client_submission_epoch", "authority").unwrap()
  assert_eq(advanced.revision, original.revision + 1L)
  calls.clear()
  // An earlier caller clock cannot renew this already expired original.
  assert_eq(
    authority
    .verify_epoch_with_operations(epoch, scope, true, 1001.0, operations~)
    .unwrap(),
    @scope.Expired,
  )
  assert_false(calls.any(value => value.has_prefix("compare_exchange:")))
  assert_eq(
    database.read("client_submission_epoch", "authority").unwrap().revision,
    advanced.revision,
  )
  calls.clear()
  assert_true(
    authority.verify_epoch_with_operations(
      epoch,
      scope,
      false,
      1001.0,
      operations~,
    )
    is Err(AuthorizationDenied),
  )
  assert_eq(calls.length(), 0)
  database.close_checked().unwrap()
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "no-op watermark commit loss remains Unknown and fences its original handle" {
  let database = epoch_test_database("epoch-noop-commit-unknown")
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let original = database.read("client_submission_epoch", "authority").unwrap()
  submitted_test_fail_commit_after(database, 0, true)
  guard authority.verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1000.0,
      operations=standalone_journal_access(authority.database),
    )
    is Err(JournalStepFailed(SqlStep(@sqlite.Commit, observed), None)) &&
    observed.result is Err(failure) else {
    fail("expected the original Epoch COMMIT observation")
  }
  assert_true(failure.reply is @sqlite.SqlReplyLost)
  assert_true(observed.state is Some(Ok(@sqlite.NoActiveSqliteTransaction)))
  assert_true(database.transaction_fenced())
  assert_true(
    authority.verify_epoch_with_operations(
      epoch,
      scope,
      true,
      1000.0,
      operations=standalone_journal_access(authority.database),
    )
    is Err(Fenced),
  )
  database.close_checked().unwrap()
  let retained = epoch_test_database("epoch-noop-commit-unknown")
  let restored = retained.read("client_submission_epoch", "authority").unwrap()
  assert_eq(restored.revision, original.revision)
  assert_eq(restored.body, original.body)
  retained.close_checked().unwrap()
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
fn retained_https_epoch_test_path() -> String {
  let directory = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_private_root(directory).unwrap()
  let name = "retained-https-epoch.sqlite3"
  root
  .create_writer("retained-https-epoch-stage", 0L)
  .unwrap()
  .seal(name)
  .unwrap()
  |> ignore
  root.close().unwrap()
  directory + "/" + name
}

///|
#cfg(target="js")
fn retained_https_epoch_test_path() -> String {
  let path = create_epoch_test_directory() + "/retained-https-epoch.sqlite3"
  guard create_epoch_test_database_file(path) else { panic() }
  path
}
