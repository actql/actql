///|
test "An issued epoch is unverifiable on another Host or with an invalid interval shape or version" {
  let issuer_db = epoch_test_database("epoch-issuer")
  let other_db = epoch_test_database("epoch-foreign")
  let crypto = epoch_test_crypto()
  for db in [issuer_db, other_db] {
    initialize_native_client_epoch_authority(db, crypto).unwrap()
  }
  let issuer = open_native_client_epoch_authority(issuer_db, crypto, 100.0).unwrap()
  let other = open_native_client_epoch_authority(other_db, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let epoch = issuer.issue_epoch(scope, true, 1000.0).unwrap()
  let wire = native_client_submission_epoch_wire(epoch)
  let verify = (host : NativeClientEpochAuthority) => {
    host.verify_epoch_with_operations(
      admit_native_client_submission_epoch(wire).unwrap(),
      scope,
      true,
      1001.0,
      operations=standalone_journal_access(host.database),
    )
  }
  assert_true(verify(issuer) is Ok(@scope.Admissible))
  assert_true(verify(other) is Err(Unverifiable))
  for
    altered in [
      wire.replace(old="\"notBefore\":1000", new="\"notBefore\":\"1000\""),
      wire.replace(old="\"expiresAt\":1100", new="\"expiresAt\":null"),
      wire.replace(old="actql-submission-epoch/0.1", new="unknown"),
    ] {
    assert_true(
      admit_native_client_submission_epoch(altered) is Err(Unverifiable),
    )
  }
  other_db.close_checked().unwrap()
  issuer_db.close_checked().unwrap()
}

///|
test "Two admissible epochs keep one authority, no Runs and exact request identity after SQLite reopen" {
  let path = "epoch-request-reopen"
  let db = epoch_test_database(path)
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(db, crypto).unwrap()
  let issuer = open_native_client_epoch_authority(db, crypto, 100.0).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let first = issuer.issue_epoch(scope, true, 1000.0).unwrap()
  let second = issuer.issue_epoch(scope, true, 1000.0).unwrap()
  let nonce = "original-request"
  let identity = @scope.submission_request_id(first.body, nonce).unwrap()
  assert_true(
    issuer.verify_epoch_with_operations(
      first,
      scope,
      true,
      1001.0,
      operations=standalone_journal_access(db),
    )
    is Ok(@scope.Admissible),
  )
  let wires = [
    native_client_submission_epoch_wire(first),
    native_client_submission_epoch_wire(second),
  ]
  db.close_checked().unwrap()
  let cold = epoch_test_database(path)
  let restored = open_native_client_epoch_authority(cold, crypto, 100.0).unwrap()
  for index, wire in wires {
    let token = admit_native_client_submission_epoch(wire).unwrap()
    assert_true(
      restored.verify_epoch_with_operations(
        token,
        scope,
        true,
        1001.0,
        operations=standalone_journal_access(cold),
      )
      is Ok(@scope.Admissible),
    )
    let request = @scope.submission_request_id(token.body, nonce).unwrap()
    if index == 0 {
      assert_eq(request, identity)
      assert_not_eq(
        @scope.submission_request_id(token.body, "another-request").unwrap(),
        identity,
      )
      assert_eq(
        @scope.submission_request_id(token.body, "e\u0301"),
        Err(InvalidSubmissionNonce),
      )
    } else {
      assert_not_eq(request, identity)
    }
  }
  assert_eq(
    cold.scan_after("client_submission_epoch", "").unwrap().key,
    "authority",
  )
  assert_true(
    cold.scan_after("client_submission_epoch", "authority")
    is Err(@sqlite.NotFound),
  )
  assert_true(cold.scan_after("client_runs", "") is Err(@sqlite.NotFound))
  cold.close_checked().unwrap()
}
