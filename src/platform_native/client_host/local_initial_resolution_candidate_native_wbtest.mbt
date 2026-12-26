///|
// Real initialized key/SQLite/physical signature and the existing explicit
// storage fixture. Its Checkpoint/subject is test DATA, not a genuine paired
// Source capture, public Reviewer current gate, Host attestation or CLI approval.
#cfg(target="native")
fn initial_candidate_fixture(
  name : String,
  tight~ : Bool = false,
) -> (
  NativeLocalInitialReviewerSigningKey,
  NativeLocalGrantOriginal,
  @credential.LocalSigningCredentialUse,
  @crypto.OriginalKeySigningAttempt,
  String,
  @checkpoint.PreparedResolutionProof,
  String,
) raise {
  let (key, request, base) = initial_issue_storage_fixture(name)
  let definition = key.original.host.journal.retained(request).unwrap().unwrap().definition
  let checkpoint = checkpoint_test_artifact(definition)
  let unsigned = @utf8.decode(
    local_adoption_record([
      ("version", "actql-checkpoint-resolution/0.1"),
      ("actor", key.installed.reviewer.reviewer_id),
      ("checkpoint_id", checkpoint.checkpoint.checkpoint_id),
      ("checkpoint_cid", checkpoint.checkpoint_cid),
      ("decided_at", "2026-10-10T00:00:00.000Z"),
      ("decision", "rejected"),
      ("required_artifact_cid", "sha256:" + "3".repeat(64)),
      ("review_projection_cid", "sha256:" + "4".repeat(64)),
      ("resolution_id", "original-durable-resolution"),
      ("run_id", @publication.run_definition_run_id(definition).unwrap()),
      (
        "run_definition_cid",
        @publication.publication_contract_identity(definition),
      ),
    ]).unwrap(),
  )
  let limits = if tight {
    {
      ..native_checkpoint_limits(),
      max_wire_bytes: @utf8.encode(unsigned).length(),
    }
  } else {
    native_checkpoint_limits()
  }
  let proof = @checkpoint.prepare_resolution_proof(checkpoint, unsigned, limits).unwrap()
  let scope = {
    ..base,
    checkpoint_id: checkpoint.checkpoint.checkpoint_id,
    checkpoint_cid: checkpoint.checkpoint_cid,
    preimage: proof.preimage(),
  }
  let physical = prepare_local_initial_resolution_physical(key, scope).unwrap()
  guard initial_issue_storage_transaction(key, request, scope, () => 10000L).unwrap()
    is InitialStorageClaim(original, signing_use) else {
    fail("fresh claim required")
  }
  let transport = physical.sign_once().unwrap()
  assert_true(
    key.original.host.epoch.crypto
    .verify_ed25519(
      key.original.public_key_pem,
      @utf8.encode(proof.preimage()),
      transport,
    )
    .unwrap(),
  )
  let signature = local_initial_resolution_signature_standard(transport).unwrap()
  let wire = if tight {
    ""
  } else {
    @checkpoint.seal_prepared_resolution_proof(proof, scope.key_id, signature).unwrap()
  }
  (key, original, signing_use, physical, signature, proof, wire)
}

///|
#cfg(target="native")
test "restored original body keeps Core subject self identity and distinct cancellation decisions" {
  let (key, original, _, physical, signature, proof, wire) = initial_candidate_fixture(
    "candidate-body-current",
  )
  guard original.grant is SigningGrant(grant) else { fail("Signing required") }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  assert_true(
    local_initial_resolution_candidate_proof(
      proof.checkpoint(),
      wire,
      scope,
      signature,
      false,
    )
    is Ok(_),
  )
  assert_true(
    local_initial_resolution_candidate_proof(
      proof.checkpoint(),
      wire,
      scope,
      signature,
      true,
    )
    is Ok(_),
  )
  assert_true(
    local_initial_resolution_candidate_proof(
      proof.checkpoint(),
      wire + "\n",
      scope,
      signature,
      false,
    )
    is Err(CustodyLost),
  )
  assert_true(
    local_initial_resolution_candidate_proof(
      proof.checkpoint(),
      wire,
      { ..scope, checkpoint_cid: "sha256:" + "f".repeat(64), },
      signature,
      false,
    )
    is Err(CustodyLost),
  )
  // Pure codec/decision control only: these proof bytes are not authenticated
  // as an approved signature. The real caller independently verifies them.
  let value = @canonical.from_source(
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: 65536,
      max_nodes: 4096,
      max_depth: 64,
    }).unwrap(),
    4096,
    64,
    65536,
    data_keys=true,
  )
  let body = @canonical.object_without_field(
    @canonical.object_without_field(value, "proof").unwrap(),
    "resolution_cid",
  ).unwrap()
  let unsigned = @canonical.stringify_value(body, 65536, 4096, 64).replace_all(
    old="\"decision\":\"rejected\"",
    new="\"approval_evidence_cid\":\"sha256:" +
      "5".repeat(64) +
      "\",\"decision\":\"approved\"",
  )
  let approved = @checkpoint.prepare_resolution_proof(
    proof.checkpoint(),
    unsigned,
    native_checkpoint_limits(),
  ).unwrap()
  let approved_wire = @checkpoint.seal_prepared_resolution_proof(
    approved,
    scope.key_id,
    signature,
  ).unwrap()
  let approved_scope = { ..scope, preimage: approved.preimage(), }
  assert_true(
    local_initial_resolution_candidate_proof(
      proof.checkpoint(),
      approved_wire,
      approved_scope,
      signature,
      false,
    )
    is Ok(_),
  )
  assert_true(
    local_initial_resolution_candidate_proof(
      proof.checkpoint(),
      approved_wire,
      approved_scope,
      signature,
      true,
    )
    is Err(Checkpoint(NeedsOriginalContinuation)),
  )
  physical.close_checked().unwrap()
  key.original.host.close().unwrap()
}

///|
#cfg(target="native")
test "complete original Resolution shares signature outcome TX and existing grant capacity" {
  let (key, original, signing_use, physical, signature, proof, wire) = initial_candidate_fixture(
    "candidate-confirmed",
  )
  let host = key.original.host
  let scope = local_original_grant_reservation_scope(original)
  let result_table = "client_local_signing_result_originals"
  let candidate_table = "client_local_signing_candidate_originals"
  let operations = standalone_journal_access(host.database)
  host.journal
  .transaction(() => {
    host.local_grant_custody(
      host.epoch.crypto,
      appending=Some(original),
      operations~,
    )
  })
  .unwrap()
  |> ignore
  let grant_bytes = local_grant_original_packet(original)
    .unwrap()
    .length()
    .to_int64()
  assert_eq(local_grant_test_usage(host, original), Some((1, grant_bytes)))

  // A physical peer Read keeps its original snapshot while the adopted
  // writer completes the existing Signing use. The peer owns no Host grant.
  let peer = local_journal_test_library()
    .open_existing_database(
      host.session.state_path + "/" + host.session.journal_filename(),
      131072L,
    )
    .unwrap()
  peer.begin_deferred().unwrap()
  let opening_issued = peer
    .read("client_local_grant_custody", "issued")
    .unwrap()
  let opening_capacity = peer
    .read_capacity("client_local_grant_originals", scope)
    .unwrap()
  let opening_balance = peer.read(LOCAL_GRANT_ACCOUNTING, scope).unwrap()
  assert_true(
    peer.read(result_table, original.operation_cid) is Err(@sqlite.NotFound),
  )
  assert_true(
    peer.read(candidate_table, original.operation_cid) is Err(@sqlite.NotFound),
  )
  let write_calls : Array[String] = []
  let write = journal_test_operation_access(host.database, write_calls)
  host.journal
  .transaction_with_reads(
    () => {
      store_local_initial_resolution_signature_locked(
        host,
        original,
        signing_use,
        signature,
        prepared=Some(proof),
        operations=write,
      )
    },
    reads=Some(write.reads),
  )
  .unwrap()
  assert_false(
    write_calls.any(call => {
      call.has_prefix("scan:client_local_grant_originals:") ||
      call.has_prefix("scan:client_local_signing_result_originals:") ||
      call.has_prefix("scan:client_local_signing_candidate_originals:") ||
      call.has_prefix("scan:client_local_grant_accounting:")
    }),
  )
  assert_true(
    write_calls.contains("read:client_local_grant_accounting:" + scope),
  )
  assert_true(
    peer.read(result_table, original.operation_cid) is Err(@sqlite.NotFound),
  )
  assert_true(
    peer.read(candidate_table, original.operation_cid) is Err(@sqlite.NotFound),
  )
  assert_eq(
    peer.read(LOCAL_GRANT_ACCOUNTING, scope).unwrap().body,
    opening_balance.body,
  )
  peer.rollback().unwrap()
  peer.begin_deferred().unwrap()
  let after_issued = peer.read("client_local_grant_custody", "issued").unwrap()
  let after_capacity = peer
    .read_capacity("client_local_grant_originals", scope)
    .unwrap()
  assert_eq(
    (after_issued.revision, after_issued.body),
    (opening_issued.revision, opening_issued.body),
  )
  assert_eq(
    (after_capacity.reserved_bytes, after_capacity.reserved_objects),
    (opening_capacity.reserved_bytes, opening_capacity.reserved_objects),
  )
  let raw = peer.read(candidate_table, original.operation_cid).unwrap()
  let packet = peer.read(result_table, original.operation_cid).unwrap()
  let after_balance = peer.read(LOCAL_GRANT_ACCOUNTING, scope).unwrap()
  assert_eq(after_balance.revision, opening_balance.revision + 1L)
  peer.rollback().unwrap()
  peer.close_checked().unwrap()
  assert_eq(
    host.journal
    .transaction(() => {
      local_initial_resolution_result_locked(host, original, signing_use)
    })
    .unwrap(),
    (signature, Some(wire)),
  )
  assert_eq(raw.body, @utf8.encode(wire))
  let calls : Array[String] = []
  let access = journal_test_operation_access(host.database, calls)
  let custody = host.journal
    .transaction_with_reads(
      () => {
        host.local_grant_custody(
          host.epoch.crypto,
          appending=Some(original),
          operations=access,
        )
      },
      reads=Some(access.reads),
    )
    .unwrap()
  assert_eq(custody.issued_count, 1)
  let (entries, used) = local_grant_test_usage(host, original).unwrap()
  assert_eq(entries, 1)
  assert_eq(
    used,
    grant_bytes + packet.body.length().to_int64() + raw.body.length().to_int64(),
  )
  let debit = host.journal
    .transaction(() => {
      host.read_local_grant_debit_locked(original, 1, operations)
    })
    .unwrap()
  assert_eq(debit.scoped.unwrap().1.bytes, used)
  assert_eq(debit.total.1.companions, 2L)
  assert_eq(debit.total.1.bytes, used)
  let point = "read:" + result_table + ":" + original.operation_cid
  assert_eq(calls.iter().filter(call => call == point).count(), 1)
  assert_true(physical.sign_once() is Err(@crypto.Signing(_)))
  physical.close_checked().unwrap()
  host.close().unwrap()

  // Legacy signature-only metadata is still readable, never a full candidate.
  let (key, original, signing_use, physical, signature) = initial_resolution_physical_fixture(
    "candidate-legacy",
  )
  let host = key.original.host
  host.journal
  .transaction(() => {
    store_local_initial_resolution_signature_locked(
      host,
      original,
      signing_use,
      signature,
      operations=standalone_journal_access(host.database),
    )
  })
  .unwrap()
  assert_eq(
    host.journal
    .transaction(() => {
      local_initial_resolution_result_locked(host, original, signing_use)
    })
    .unwrap(),
    (signature, None),
  )
  assert_true(
    host.database.read(
      "client_local_signing_candidate_originals",
      original.operation_cid,
    )
    is Err(@sqlite.NotFound),
  )
  physical.close_checked().unwrap()
  host.close().unwrap()
}

///|
#cfg(target="native")
test "candidate exact bytes missing rows and tighter original limits cannot be repaired" {
  let (key, original, signing_use, physical, signature, proof, _) = initial_candidate_fixture(
    "candidate-tamper",
  )
  let host = key.original.host
  host.journal
  .transaction(() => {
    store_local_initial_resolution_signature_locked(
      host,
      original,
      signing_use,
      signature,
      prepared=Some(proof),
      operations=standalone_journal_access(host.database),
    )
  })
  .unwrap()
  let row = host.database
    .read("client_local_signing_candidate_originals", original.operation_cid)
    .unwrap()
  let changed = @utf8.encode(@utf8.decode(row.body) + "\n")
  for variant in 0..<4 {
    let refused = Ref(false)
    let rolled_back : Result[Unit, NativeClientRunJournalIssue] = host.journal.transaction(() => {
        if variant < 2 {
          host.database
          .remove_exact(
            "client_local_signing_candidate_originals",
            original.operation_cid,
            row.revision,
            row.body,
          )
          .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
          .unwrap()
          if variant == 0 {
            // Still JSON-equivalent; exact retained bytes and HMAC digest differ.
            host.database
            .insert(
              "client_local_signing_candidate_originals",
              original.operation_cid,
              changed,
            )
            .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
            .unwrap()
            |> ignore
          }
          refused.val = local_initial_resolution_result_locked(
              host, original, signing_use,
            )
            is Err(CustodyLost)
        } else {
          host.database
          .insert(
            if variant == 2 {
              "client_local_signing_candidate_originals"
            } else {
              "client_local_host_attestation_prepared_originals"
            },
            "orphan",
            b"{}",
          )
          .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
          .unwrap()
          |> ignore
          refused.val = host.local_grant_custody(
              host.epoch.crypto,
              operations=standalone_journal_access(host.database),
            )
            is Err(CustodyLost)
        }
        Err(CustodyLost)
      },
    )
    assert_true(refused.val && rolled_back is Err(CustodyLost))
  }
  assert_eq(
    host.database
    .read("client_local_signing_candidate_originals", original.operation_cid)
    .unwrap().body,
    row.body,
  )
  physical.close_checked().unwrap()
  host.close().unwrap()

  let (key, original, signing_use, physical, signature, proof, _) = initial_candidate_fixture(
    "candidate-tight",
    tight=true,
  )
  let host = key.original.host
  assert_true(
    host.journal.transaction(() => {
      store_local_initial_resolution_signature_locked(
        host,
        original,
        signing_use,
        signature,
        prepared=Some(proof),
        operations=standalone_journal_access(host.database),
      )
    })
    is Err(Encoding),
  )
  assert_true(
    host.database.read(
      "client_local_signing_result_originals",
      original.operation_cid,
    )
    is Err(@sqlite.NotFound),
  )
  guard original.grant is SigningGrant(grant) else { fail("Signing required") }
  assert_true(
    @credential_resource.prepare_native_local_original_signing_history_candidate(
      host.database,
      grant,
    )
    .unwrap()
    .observed_outcome()
    is @credential_resource.Claimed,
  )
  assert_true(physical.sign_once() is Err(@crypto.Signing(_)))
  physical.close_checked().unwrap()
  host.close().unwrap()
}

///|
#cfg(target="native")
test "lost candidate COMMIT return preserves full original wire without another proof or signing" {
  let name = "candidate-commit-return"
  let (key, original, signing_use, physical, signature, proof, wire) = initial_candidate_fixture(
    name,
  )
  let host = key.original.host
  client_test_fail_commit_reply(host.database, 1)
  assert_true(
    host.journal.transaction(() => {
      store_local_initial_resolution_signature_locked(
        host,
        original,
        signing_use,
        signature,
        prepared=Some(proof),
        operations=standalone_journal_access(host.database),
      )
    })
    is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, true),
  )
  let crypto = host.epoch.crypto
  physical.close_checked().unwrap()
  host.close().unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/" +
    name
  let session = begin_native_local_host_adoption(
    path,
    "store",
    path,
    "account.json",
    "operator",
    crypto,
    configuration_files=["host.json"],
    existing_only=true,
  ).unwrap()
  let reopened = session
    .open_journal(local_journal_test_library(), crypto, 10001.0, 8, 8388608L)
    .unwrap()
  // No original proof object, decision clock or physical signer enters readback.
  assert_eq(
    reopened.journal
    .transaction(() => {
      local_initial_resolution_result_locked(reopened, original, signing_use)
    })
    .unwrap(),
    (signature, Some(wire)),
  )
  let custody = reopened.journal
    .transaction(() => {
      reopened.local_grant_custody(
        crypto,
        appending=Some(original),
        operations=standalone_journal_access(reopened.database),
      )
    })
    .unwrap()
  assert_eq(custody.issued_count, 1)
  assert_true(local_grant_test_usage(reopened, original) is Some((1, _)))
  assert_eq(
    reopened.database.capacity_usage("client_local_grant_originals").unwrap().reserved_objects,
    1L,
  )
  assert_true(physical.sign_once() is Err(@crypto.Signing(_)))
  reopened.close().unwrap()
}
