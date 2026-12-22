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
  let operations = standalone_journal_access(host.database)
  host.journal.transaction_with_reads(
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
        operations~,
      )
    },
    reads=Some(operations.reads),
  )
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
  assert_eq(custody.selected_usage, Some((2, used_first)))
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
  assert_eq(after.selected_usage, Some((2, used_other)))
  let reserved = reopened.database
    .capacity_usage("client_local_grant_originals")
    .unwrap()
  assert_eq(reserved.reserved_objects, 2L)
  assert_eq(reserved.reserved_bytes, 131072L)
}
