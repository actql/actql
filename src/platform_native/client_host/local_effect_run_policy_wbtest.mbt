///|
// Finite Effect commands use the same staged operator originals, Account and
// initialisation as the ordinary CLI. Only the input Account differs in the
// denied-publication control.
fn[T] with_effect_finite_policy_fixture(
  fixture : JournalMetadataOriginalReadFixture,
  name : String,
  observe : (NativeLocalJournalCapture, NativeLocalRunPolicyBinding) -> T raise,
  existing~ : Bool = false,
  publish~ : Bool = true,
) -> T raise {
  let files = canonical_finite_policy_files(name)
  let originals = if publish {
    files
  } else {
    files.map(file => {
      if file.0 != @host.client_local_product_sdk_settings().account {
        return file
      }
      let text = @utf8.decode(file.1) catch {
        _ => abort("Expected original Account UTF-8")
      }
      let restricted = text.replace(
        old="\"cancel\",\"publish\",\"read\",\"submit\"",
        new="\"cancel\",\"read\",\"submit\"",
      )
      guard restricted != text else {
        abort("Expected selected finite publish rule")
      }
      (file.0, @utf8.encode(restricted))
    })
  }
  canonical_saved_policy_read(
    fixture,
    name,
    existing,
    capture => {
      let (principal, connection) = @host.client_local_product_default_control()
      let policy = capture
        .bind_run_policy_profile_in_original_read(
          principal, connection, "profile.json", "read.json", "run.json",
        )
        .unwrap()
      observe(capture, policy)
    },
    effect_files=Some(originals),
  )
}

///|
fn finite_policy_effect_input(
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  nonce : String,
  created_at~ : String = "2026-10-10T00:00:00.000Z",
  valid_until~ : String = "2026-10-11T00:00:00.000Z",
) -> (
  NativeClientSubmissionReference,
  NativeClientSubmittedPreparation,
  @host.ClientRequestIdentity,
  @host.ClientEffectAllowedRun,
  @publication.PublicationContract,
  @host.ClientEffectIssuedNormalizationMaterials,
) raise {
  let epoch = capture
    .issue_epoch_in_original_read(
      policy.principal,
      policy.connection,
      policy.scope,
      1000.0,
    )
    .unwrap()
  let reference = prepare_native_client_submission_reference(epoch, nonce).unwrap()
  let account = capture.configuration_in_original_read().unwrap()
  let (intent, preparation, request, allowed, definition, issued) = effect_values_policy_original_test_input(
    reference,
    policy.scope,
    account.configuration_cid(),
    nonce,
    created_at,
    valid_until,
  )
  capture
  .record_submitted_intent_in_original_read(
    policy.principal,
    policy.connection,
    policy.scope,
    reference,
    intent,
    1001.0,
  )
  .unwrap()
  |> ignore
  (reference, preparation, request, allowed, definition, issued)
}

///|
fn finite_policy_saved_row(
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
) -> NativeClientRunRecord? {
  capture
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    host.journal
    .retained(request, reads=Some(operations.reads))
    .map_err(issue => Journal(issue))
  })
  .unwrap()
}

///|
fn finite_policy_submission_row(
  capture : NativeLocalJournalCapture,
  reference : NativeClientSubmissionReference,
) -> NativeClientSubmittedIntentRecord {
  capture
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    host.journal
    .retained_submission(reference, reads=Some(operations.reads))
    .map_err(issue => Journal(issue))
  })
  .unwrap()
  .unwrap()
}

///|
fn finite_policy_accept_effect(
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  issued : @host.ClientEffectIssuedNormalizationMaterials,
  observed_at : String,
  now : Double,
) -> Result[
  NativeClientSubmittedIntentRecord,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  let retention = @host.issue_client_local_run_retention_policy(
    policy.profile,
    observed_at,
  ).unwrap()
  match
    capture.accept_issued_effect_policy_run_in_original_read(
      policy,
      reference,
      preparation,
      request,
      allowed,
      definition,
      issued,
      retention,
      observed_at,
      now,
      source_free=true,
    ) {
    Ok(result) => result
    Err(Journal(issue)) => Err(Journal(issue))
    Err(_) => abort("Original Effect policy Read failed")
  }
}

///|
test "Native Effect finite Policy commits with original material and reopens without issuance" {
  with_canonical_saved_policy_resources(fixture => {
    let name = "effect-finite-policy-original"
    if canonical_saved_policy_retained_phase() {
      with_effect_finite_policy_fixture(
        fixture,
        name,
        (capture, policy) => {
          let selected = observe_canonical_saved_policy_run(
            capture, "finite-original",
          )
          let restored = capture
            .lookup_run_policy_in_original_read(
              policy,
              selected.reference(),
              selected.request(),
              1004.0,
            )
            .unwrap()
          let record = finite_policy_saved_row(capture, selected.request()).unwrap()
          compare_canonical_saved_policy_witness(
            true,
            selected,
            restored,
            record.revision,
          )
        },
        existing=true,
      )
    } else {
      with_effect_finite_policy_fixture(fixture, name, (capture, policy) => {
        let (reference, preparation, request, allowed, definition, issued) = finite_policy_effect_input(
          capture, policy, "finite-original",
        )
        let before_clock = finite_policy_submission_row(capture, reference)
        assert_true(before_clock.run_admission is None)
        assert_true(
          capture.prepare_run_policy_in_original_read(
            policy, reference, preparation, request, "not-a-time", 1002.0,
          )
          is Err(Journal(CustodyLost)),
        )
        let after_clock = finite_policy_submission_row(capture, reference)
        assert_eq(after_clock.revision, before_clock.revision)
        assert_true(after_clock.run_admission is None)
        assert_true(finite_policy_saved_row(capture, request) is None)
        let accepted = finite_policy_accept_effect(
          capture, policy, reference, preparation, request, allowed, definition,
          issued, "2026-10-10T00:00:00.000Z", 1002.0,
        ).unwrap()
        let record = finite_policy_saved_row(capture, request).unwrap()
        assert_true(record.effect_material_originals is Some(_))
        assert_true(record.publication_policy_originals is Some(_))
        assert_true(record.local_run_policy_originals is Some(_))
        assert_eq(accepted.run_admission.unwrap().revision, record.revision)
        assert_false(record.physical_start_claimed)
        assert_false(record.dispatch_reserved)
        guard record.run_observation_originals is Some(observation_wire) &&
          record.observation_original is Some(retained) &&
          retained.matches(
            observation_wire,
            definition,
            Some(@host.client_request_program_cid(request)),
          ) else {
          fail(
            "first Effect admission omitted original Run observation evidence",
          )
        }
        let observation = retained.observation
        assert_eq(
          @publication.run_evidence_value_json(observation.prepared()),
          @publication.run_evidence_value_json(
            @host.client_effect_allowed_run_prepared(allowed),
          ),
        )
        assert_eq(
          @publication.run_evidence_value_json(observation.authorization()),
          @publication.run_evidence_value_json(
            @host.client_effect_allowed_run_authorization(allowed),
          ),
        )
        let saved = capture
          .lookup_run_policy_in_original_read(
            policy, reference, request, 1003.0,
          )
          .unwrap()
        let wire = @host.client_local_run_policy_original_body(saved)
        assert_eq(
          @host.client_local_run_policy_original_issued_at(saved),
          "2026-10-10T00:00:00.000Z",
        )
        assert_eq(
          @host.client_local_run_policy_original_read_expires_at(saved),
          "2026-10-11T00:00:00.000Z",
        )
        assert_true(
          @publication.publication_contract_json(
            @host.client_local_run_policy_original_retention(saved),
          ).contains("\"delete_by\":\"2026-10-12T00:00:00.000Z\""),
        )
        // Lookup precedes any constructor, including an invalid candidate time.
        guard capture.prepare_run_policy_in_original_read(
            policy, reference, preparation, request, "not-a-time", 1003.0,
          )
          is Ok(Accepted({ original: again, .. })) else {
          fail("finite.saved.lookup")
        }
        assert_eq(@host.client_local_run_policy_original_body(again), wire)
        let replayed = capture
          .accept_submitted_effect_material_original_in_original_read(
            policy.principal,
            policy.connection,
            policy.scope,
            reference,
            preparation,
            request,
            allowed,
            definition,
            issued,
            1003.0,
            local_policy=Some((policy, again)),
            source_free_run_file=Some(policy.run_file.name),
          )
          .unwrap()
          .unwrap()
        assert_eq(replayed.revision, accepted.revision)
        let after = finite_policy_saved_row(capture, request).unwrap()
        assert_eq(after.revision, record.revision)
        assert_false(after.physical_start_claimed)
        assert_false(after.dispatch_reserved)
        assert_eq(
          run_record_body(after).unwrap(),
          run_record_body(record).unwrap(),
        )
        record_canonical_saved_policy_witness(
          capture, "finite-original", saved, false,
        )
      })
    }
  })
}

///|
test "Native Effect next-day fresh request keeps the old finite original and separate endpoints" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(fixture, "effect-finite-policy-nextday", (
      capture,
      policy,
    ) => {
      let saved : Array[(@host.ClientRequestIdentity, Bytes)] = []
      for
        (nonce, issued_at, available, deletion, metadata) in [
          (
            "finite-day-one", "2026-10-10T00:00:00.000Z", "2026-10-11T00:00:00.000Z",
            "2026-10-12T00:00:00.000Z", "2026-10-17T00:00:00.000Z",
          ),
          (
            "finite-day-two", "2026-10-11T00:00:00.001Z", "2026-10-12T00:00:00.001Z",
            "2026-10-13T00:00:00.001Z", "2026-10-18T00:00:00.001Z",
          ),
        ] {
        let (reference, preparation, request, allowed, definition, issued) = finite_policy_effect_input(
          capture,
          policy,
          nonce,
          created_at=issued_at,
          valid_until=available,
        )
        finite_policy_accept_effect(
          capture, policy, reference, preparation, request, allowed, definition,
          issued, issued_at, 1002.0,
        ).unwrap()
        |> ignore
        let original = capture
          .lookup_run_policy_in_original_read(
            policy, reference, request, 1003.0,
          )
          .unwrap()
        let retention = @publication.publication_contract_json(
          @host.client_local_run_policy_original_retention(original),
        )
        assert_eq(
          @host.client_local_run_policy_original_issued_at(original),
          issued_at,
        )
        assert_eq(
          @host.client_local_run_policy_original_read_expires_at(original),
          available,
        )
        assert_true(retention.contains("\"delete_by\":\"" + deletion + "\""))
        assert_true(
          retention.contains("\"metadata_delete_by\":\"" + metadata + "\""),
        )
        for (request, wire) in saved {
          assert_eq(
            run_record_body(finite_policy_saved_row(capture, request).unwrap()).unwrap(),
            wire,
          )
        }
        saved.push(
          (
            request,
            run_record_body(finite_policy_saved_row(capture, request).unwrap()).unwrap(),
          ),
        )
      }
      assert_eq(saved.length(), 2)
    })
  })
}

///|
test "Native Effect finite Policy refuses missing accepted custody rather than backfill" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(fixture, "effect-finite-policy-missing", (
      capture,
      policy,
    ) => {
      let (reference, preparation, request, allowed, definition, issued) = finite_policy_effect_input(
        capture, policy, "finite-missing",
      )
      capture
      .accept_submitted_effect_material_original_in_original_read(
        policy.principal,
        policy.connection,
        policy.scope,
        reference,
        preparation,
        request,
        allowed,
        definition,
        issued,
        1002.0,
        source_free_run_file=Some(policy.run_file.name),
      )
      .unwrap()
      .unwrap()
      |> ignore
      let before = run_record_body(
        finite_policy_saved_row(capture, request).unwrap(),
      ).unwrap()
      assert_true(
        finite_policy_saved_row(capture, request).unwrap().local_run_policy_originals
        is None,
      )
      assert_true(
        capture.prepare_run_policy_in_original_read(
          policy, reference, preparation, request, "2026-10-10T00:00:00.000Z", 1003.0,
        )
        is Err(Journal(CustodyLost)),
      )
      assert_eq(
        run_record_body(finite_policy_saved_row(capture, request).unwrap()).unwrap(),
        before,
      )
    })
  })
}

///|
test "Native Effect finite Policy requires independent current publish without a Run side effect" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(
      fixture,
      "effect-finite-policy-denied",
      (capture, policy) => {
        assert_false(
          capture.authorize_in_original_read({
            principal: "local-cli",
            connection: "local",
            resource: "run",
            operation: "publish",
          })
          is Ok(@authorization.Allow(_)),
        )
        let (reference, preparation, request, allowed, definition, issued) = finite_policy_effect_input(
          capture, policy, "finite-denied",
        )
        let before = finite_policy_submission_row(capture, reference)
        assert_true(
          finite_policy_accept_effect(
            capture, policy, reference, preparation, request, allowed, definition,
            issued, "2026-10-10T00:00:00.000Z", 1002.0,
          )
          is Err(Journal(AuthorizationDenied)),
        )
        assert_true(finite_policy_saved_row(capture, request) is None)
        assert_true(
          finite_policy_submission_row(capture, reference).run_admission is None,
        )
        assert_eq(
          finite_policy_submission_row(capture, reference).revision,
          before.revision,
        )
      },
      publish=false,
    )
  })
}

///|
fn[T] with_finite_policy_observed_queries(
  capture : NativeLocalJournalCapture,
  calls : Array[String],
  run : (NativeLocalHostConnection, NativeClientJournalOperationAccess) -> T raise,
) -> T raise {
  let result : Result[T, Error] = capture
    .with_current_adoption_material_in_original_read((host, _, physical) => {
      let reads = physical.reads
      let observed : NativeClientJournalOperationAccess = {
        ..physical,
        reads: {
          ..reads,
          transaction: operation => {
            match operation {
              JournalReadBegin => calls.push("read-begin")
              JournalBegin => calls.push("begin")
              JournalCommit
              | JournalCommitWithOriginalRollback
              | JournalCommitForDelivery(_) => calls.push("commit")
              JournalRollback => calls.push("rollback")
            }
            (reads.transaction)(operation)
          },
        },
        insert: (table, key, body) => {
          calls.push("insert:" + table + ":" + key)
          (physical.insert)(table, key, body)
        },
        compare_exchange: (table, key, revision, body) => {
          calls.push("compare_exchange:" + table + ":" + key)
          (physical.compare_exchange)(table, key, revision, body)
        },
      }
      Ok(Ok(run(host, observed)) catch { issue => Err(issue) })
    })
    .unwrap()
  match result {
    Ok(value) => value
    Err(issue) => raise issue
  }
}

///|
test "saved Run policy joins the command context without a read transaction" {
  with_canonical_saved_policy_resources(fixture => {
    let name = "effect-policy-command-read"
    if canonical_saved_policy_retained_phase() {
      with_effect_finite_policy_fixture(
        fixture,
        name,
        (capture, policy) => {
          let selected = observe_canonical_saved_policy_run(
            capture, "command-read",
          )
          let reference = selected.reference()
          let request = selected.request()
          let calls : Array[String] = []
          with_finite_policy_observed_queries(capture, calls, (host, operations) => {
            let current = () => {
              policy.current_in_original_read(capture, Some(request), false)
            }
            let first = policy
              .lookup_submitted_run_policy_with_operations(
                reference,
                request,
                1003.0,
                current,
                operations~,
              )
              .unwrap()
            // Only the acknowledged epoch clock can write. The restored immutable
            // original adds no transaction to the selected command.
            assert_eq(calls.filter(value => value == "begin").length(), 1)
            assert_eq(calls.filter(value => value == "commit").length(), 1)
            assert_false(calls.contains("read-begin"))
            calls.clear()
            let again = policy
              .lookup_submitted_run_policy_with_operations(
                reference,
                request,
                1003.0,
                current,
                operations~,
              )
              .unwrap()
            assert_eq(
              @host.client_local_run_policy_original_body(first),
              @host.client_local_run_policy_original_body(again),
            )
            assert_false(calls.contains("begin"))
            assert_false(calls.contains("read-begin"))
            assert_false(calls.contains("commit"))
            // Preserve the outstanding-transaction control on this same connection.
            host.journal.transaction_active = true
            let busy = policy.lookup_submitted_run_policy_with_operations(
              reference,
              request,
              1003.0,
              current,
              operations~,
            )
            host.journal.transaction_active = false
            assert_true(busy is Err(Physical(@sqlite.Busy)))
            assert_true(host.journal.operation_record is None)
            assert_true(host.journal.operation_submission is None)
            calls.clear()
            assert_true(
              policy.lookup_submitted_run_policy_with_operations(
                reference,
                request,
                1003.0,
                () => false,
                operations~,
              )
              is Err(AuthorizationDenied),
            )
            assert_false(calls.contains("begin"))
            assert_false(calls.contains("read-begin"))
            let retained_run = host.journal
              .retained(request, reads=Some(operations.reads))
              .unwrap()
              .unwrap()
            compare_canonical_saved_policy_witness(
              true,
              selected,
              again,
              retained_run.revision,
            )
          })
        },
        existing=true,
      )
    } else {
      with_effect_finite_policy_fixture(fixture, name, (capture, policy) => {
        let (reference, preparation, request, allowed, definition, issued) = finite_policy_effect_input(
          capture, policy, "command-read",
        )
        finite_policy_accept_effect(
          capture, policy, reference, preparation, request, allowed, definition,
          issued, "2026-10-10T00:00:00.000Z", 1002.0,
        ).unwrap()
        |> ignore
        let saved = capture
          .lookup_run_policy_in_original_read(
            policy, reference, request, 1002.0,
          )
          .unwrap()
        record_canonical_saved_policy_witness(
          capture, "command-read", saved, false,
        )
      })
    }
  })
}

///|
test "Native ReadAccess preparation keeps the approved Mapping and Account" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(
      fixture,
      "read-access-preparation-original",
      (capture, policy) => {
        let account = capture.configuration_in_original_read().unwrap()
        let intent = @host.prepare_client_submitted_intent(
          "{\"kind\":\"program\",\"input\":" +
          native_client_effect_fixture_document +
          ",\"parameters\":null}",
          65536,
          8192,
          64,
        ).unwrap()
        let prepared = native_client_effect_fixture_preparation(intent)
        let environment = native_client_effect_fixture_environment()
        let original : NativeLocalTargetReadPreparation = {
          capture,
          principal: policy.principal,
          account_cid: account.configuration_cid(),
          intent_cid: @host.client_submitted_intent_cid(intent),
          environment_cid: @checked.checking_environment_cid(environment),
        }
        assert_true(original.confirm_effect_preparation(prepared) is Ok(_))

        // A valid changed Mapping version keeps the same Program, Account,
        // connector, Mapping name, target and resource. Only its CID changes.
        let foreign_evidence = "sha256:2bdf75849eeac0a4b81683f9965f0ba763d155cb663cd118ff0765ae2a2cca94"
        let foreign_environment = @host.admit_client_check_environment(
          native_client_effect_fixture_environment_wire
          .replace(old="salesforce-v1", new="salesforce-v2")
          .replace(
            old="sha256:fb9ba256deb659155010fa77843ee9ea9324b57d77aaf59942eddf64a0559c3f",
            new="sha256:dd2ca4265d06823df0dc050839a7c7eb8f556a93b62cb8b8d52fc1626b769e85",
          )
          .replace(
            old="sha256:e6433204cceaa8b4fc712f099bb6da00dd1b280990f8064978c42a686f602f0e",
            new=foreign_evidence,
          ),
          foreign_evidence,
          { text_time: false, veca: false, },
          {
            rela: true,
            sga: false,
            tea: false,
            calendar: false,
            text_rank: false,
          },
        ).unwrap()
        let foreign = prepare_native_client_submitted_program(
          intent,
          foreign_environment,
          None,
          [],
          @host.client_standard_effect_computation_limits(),
        ).unwrap()
        assert_true(
          original.confirm_effect_preparation(foreign)
          is Err(Journal(ForeignRun)),
        )

        let revoked = { ..original, account_cid: "sha256:" + "0".repeat(64), }
        assert_true(
          revoked.effect_preparation_visibility()
          is Err(Journal(AuthorizationDenied)),
        )
        assert_true(
          revoked.confirm_effect_preparation(prepared)
          is Err(Journal(AuthorizationDenied)),
        )
      },
    )
  })
}
