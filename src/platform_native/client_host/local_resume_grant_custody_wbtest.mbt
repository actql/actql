///|
// The fixture enters the production storage step with the adopted issuer.
// The opaque registered dispatch caller separately supplies its live claim.
#cfg(target="native")
fn resume_scope_storage_append(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  issuer_file : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let binding = host
    .acquire_credential_issuer(
      host.epoch.crypto,
      issuer_file,
      "operator",
      "cli",
      original.operation_cid,
    )
    .unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(host.database, calls)
  let result = host.journal.transaction_with_reads(
    () => {
      append_local_owned_grant_original_locked(
        host,
        host.epoch.crypto,
        original,
        () => {
          binding
          .require_current(host, original.operation_cid)
          .map_err(_ => AuthorizationDenied)
        },
        selected_issuer=Some(binding),
        scoped_resume=true,
        operations~,
      )
    },
    reads=Some(operations.reads),
  )
  if calls.any(call => {
      call.has_prefix("scan:client_local_grant_originals:") ||
      call.has_prefix("scan:client_local_signing_result_originals:") ||
      call.has_prefix("scan:client_local_grant_accounting:")
    }) {
    abort("Scoped Resume accounting scanned prior records")
  }
  result
}

///|
#cfg(target="native")
test "Native Resume grant accounting keeps two interleaved Run scopes after lost COMMIT" {
  let name = "resume-grant-interleaved-unknown"
  let (host, binding, first) = local_grant_storage_fixture(name)
  let issuer_file = binding.file.name
  let other = local_grant_test_original(
    host,
    issuer_file,
    request_id="grant-other-submission",
    run_id="grant-other-run",
  )
  let second = local_owned_grant_original(
    host.epoch.crypto,
    "grant-first-run-second-operation",
    first.request,
    first.issuer_selection_cid,
    first.grant,
  ).unwrap()
  let other_second = local_owned_grant_original(
    host.epoch.crypto,
    "grant-other-run-second-operation",
    other.request,
    other.issuer_selection_cid,
    other.grant,
  ).unwrap()
  let operations = standalone_journal_access(host.database)
  host.journal
  .transaction(() => {
    host.local_grant_custody(host.epoch.crypto, operations~).map(_ => ())
  })
  .unwrap()
  resume_scope_storage_append(host, first, issuer_file).unwrap()
  resume_scope_storage_append(host, other, issuer_file).unwrap()
  assert_eq(
    host.database.read("client_local_grant_custody", "issued").unwrap().body,
    b"2",
  )
  client_test_fail_commit_reply(host.database, 1)
  assert_true(
    resume_scope_storage_append(host, second, issuer_file)
    is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, true),
  )
  assert_true(host.journal.fenced)
  assert_true(
    host.acquire_credential_issuer(
      host.epoch.crypto,
      issuer_file,
      "operator",
      "cli",
      other_second.operation_cid,
    )
    is Err(Adoption(Fenced)),
  )
  let entered = Ref(false)
  assert_true(
    host.journal.transaction(() => {
      entered.val = true
      Ok(())
    })
    is Err(Fenced),
  )
  assert_false(entered.val)
  let adoption = host.adoption_cid
  host.close().unwrap()

  let reopened = policy_host_fixture(name, existing=true, files=[issuer_file])
  defer reopened.close().unwrap()
  assert_eq(reopened.adoption_cid, adoption)
  let operations = standalone_journal_access(reopened.database)
  let custody = reopened.journal
    .transaction_with_reads(
      () => {
        reopened.local_grant_custody(
          reopened.epoch.crypto,
          appending=Some(second),
          operations~,
        )
      },
      reads=Some(operations.reads),
    )
    .unwrap()
  assert_eq(custody.issued_count, 3)
  assert_eq(custody.issued_revision, 3L)
  let used_first = local_grant_original_packet(first)
    .unwrap()
    .length()
    .to_int64() +
    local_grant_original_packet(second).unwrap().length().to_int64()
  assert_eq(local_grant_test_usage(reopened, first), Some((2, used_first)))
  let replay = reopened.journal
    .transaction_with_reads(
      () => {
        reopened.lookup_local_grant_original_locked(
          reopened.epoch.crypto,
          second,
          operations~,
        )
      },
      reads=Some(operations.reads),
    )
    .unwrap()
    .unwrap()
  assert_eq(
    local_grant_original_packet(replay).unwrap(),
    local_grant_original_packet(second).unwrap(),
  )
  resume_scope_storage_append(reopened, second, issuer_file).unwrap()
  assert_eq(
    reopened.database.read("client_local_grant_custody", "issued").unwrap().body,
    b"3",
  )
  resume_scope_storage_append(reopened, other_second, issuer_file).unwrap()
  let after = reopened.journal
    .transaction_with_reads(
      () => {
        reopened.local_grant_custody(
          reopened.epoch.crypto,
          appending=Some(other_second),
          operations~,
        )
      },
      reads=Some(operations.reads),
    )
    .unwrap()
  let used_other = local_grant_original_packet(other)
    .unwrap()
    .length()
    .to_int64() +
    local_grant_original_packet(other_second).unwrap().length().to_int64()
  assert_eq(after.issued_count, 4)
  assert_eq(after.issued_revision, 4L)
  assert_eq(local_grant_test_usage(reopened, other), Some((2, used_other)))
  let total = reopened
    .read_local_grant_balance(
      LOCAL_GRANT_ACCOUNTING_TOTAL,
      Some(operations.reads),
    )
    .unwrap()
    .unwrap().1
  assert_eq(total.originals, 4L)
  assert_eq(total.companions, 0L)
  assert_eq(total.bytes, used_first + used_other)
  assert_eq(total.scopes, 2L)
  let first_balance = reopened
    .read_local_grant_balance(
      local_original_grant_reservation_scope(first),
      Some(operations.reads),
    )
    .unwrap()
    .unwrap().1
  assert_eq(first_balance.originals, 2L)
  assert_eq(first_balance.bytes, used_first)
  let reserved = reopened.database
    .capacity_usage("client_local_grant_originals")
    .unwrap()
  assert_eq(reserved.reserved_objects, 2L)
  assert_eq(reserved.reserved_bytes, 131072L)
  let first_scope = local_original_grant_reservation_scope(first)
  let other_scope = local_original_grant_reservation_scope(other)
  let first_row = reopened.database
    .read(LOCAL_GRANT_ACCOUNTING, first_scope)
    .unwrap()
  let other_row = reopened.database
    .read(LOCAL_GRANT_ACCOUNTING, other_scope)
    .unwrap()
  assert_eq(first_row.revision, other_row.revision)
  assert_true(
    local_grant_accounting_balance(
      reopened,
      first_scope,
      other_row,
      Some(operations.reads),
    )
    is Err(CustodyLost),
  )
  assert_true(
    reopened.journal.transaction(() => {
      let _ = reopened.database
        .compare_exchange(
          LOCAL_GRANT_ACCOUNTING,
          first_scope,
          first_row.revision,
          other_row.body,
        )
        .unwrap()
      reopened.read_local_grant_debit_locked(first, 4, operations).map(_ => ())
    })
    is Err(CustodyLost),
  )
  assert_eq(
    reopened.database.read(LOCAL_GRANT_ACCOUNTING, first_scope).unwrap().body,
    first_row.body,
  )
}
