///|
// Each case keeps the actual component bound until both the initial and
// retained Session have returned their own Journal Read and closed.
fn[T] with_canonical_saved_policy_resources(
  observe : (JournalMetadataOriginalReadFixture) -> T raise,
) -> T raise {
  let mib = 1048576L
  let policy = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let fixture = journal_metadata_original_read_resources(
    Int64::min(policy.retained_bytes, 32L * mib),
    shared_wal_bytes=mib,
    workspace=16L * mib,
    // The original Run constructions quote up to 82,123,312 execution bytes.
    // Keep the finite fixture under its 128-MiB Read domain and normal policy.
    read_execution_limit=Int64::min(policy.execution_bytes, 96L * mib),
  )
  let result : Result[T, Error] = Ok(observe(fixture)) catch {
    issue => Err(issue)
  }
  close_journal_metadata_read_resources(fixture)
  match result {
    Ok(value) => value
    Err(issue) => raise issue
  }
}

///|
fn canonical_saved_policy_retained_phase() -> Bool raise {
  match @env.get_env_var("ACTQL_TEST_NATIVE_SAVED_POLICY_PHASE") {
    Some("admit") => false
    Some("retained") => true
    _ =>
      fail(
        "Saved Policy fixture requires the selected admit or retained process",
      )
  }
}

///|
fn canonical_finite_policy_files(name : String) -> Array[(String, Bytes)] {
  let fixture = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_FINITE_PRODUCT_RUNTIME_ROOT").unwrap()
  let source = @env.get_env_var(
    "ACTQL_TEST_NATIVE_FINITE_PRODUCT_RUNTIME_SOURCE",
  ).unwrap()
  let platform = @env.get_env_var(
    "ACTQL_TEST_NATIVE_FINITE_PRODUCT_RUNTIME_PLATFORM",
  ).unwrap()
  let digest = @env.get_env_var(
    "ACTQL_TEST_NATIVE_FINITE_PRODUCT_RUNTIME_SHA256",
  ).unwrap()
  let runtime = open_native_local_packaged_runtime(
    root, source, platform, digest,
  ).unwrap()
  let (sqlite, crypto) = runtime.library_paths().unwrap()
  guard @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT") == Some(sqlite) &&
    @env.get_env_var("ACTQL_TEST_CRYPTO_COMPONENT") == Some(crypto) else {
    runtime.close().unwrap()
    abort("Finite Policy must use the packaged Runtime's actual components")
  }
  let originals = @host.client_native_local_finite_product_originals(
    fixture + "/" + name,
    sqlite,
    crypto,
    "2026-10-10T00:00:00.000Z",
    runtime.assets().unwrap(),
    runtime.manifest().unwrap(),
    shared_journal=true,
    query_contracts=runtime.query_contract_assets().unwrap(),
  )
  runtime.close().unwrap()
  originals.unwrap()
}

///|
// The test witness stays outside the adopted installation. Its bytes are
// comparison data only. Both processes select the Run and Policy themselves.
fn compare_canonical_saved_policy_witness(
  retained : Bool,
  selected : NativeClientOriginalRunSelection,
  original : @host.ClientLocalRunPolicyOriginal,
  revision : Int64,
) -> Unit raise {
  let witness = @utf8.encode(
    @sha.hex(@utf8.encode(selected.reference().wire)) +
    "\n" +
    @host.client_request_scope_cid(selected.request()) +
    "\n" +
    @publication.publication_contract_identity(selected.definition()) +
    "\n" +
    @sha.hex(@host.client_local_run_policy_original_body(original)) +
    "\n" +
    revision.to_string(),
  )
  let top = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
  guard @filesystem.open_root_in_current_read_context_with_custody(
      top,
      256,
      private_root=true,
    )
    is Ok(root) else {
    fail("Unable to open the Saved Policy test witness root")
  }
  let name = "saved-policy-witness"
  if retained {
    let (before, _) = local_adoption_read(root, name, 512L).unwrap()
    root.close().unwrap()
    assert_eq(witness, before)
  } else {
    local_adoption_write(root, name, witness).unwrap() |> ignore
    root.close().unwrap()
  }
}

///|
fn observe_canonical_saved_policy_run(
  capture : NativeLocalJournalCapture,
  run_id : String,
) -> NativeClientOriginalRunSelection {
  let (principal, connection) = @host.client_local_product_default_control()
  capture
  .lookup_submitted_run_original_by_id_in_original_read(
    principal, connection, run_id,
  )
  .unwrap()
  .unwrap()
}

///|
fn record_canonical_saved_policy_witness(
  capture : NativeLocalJournalCapture,
  run_id : String,
  original : @host.ClientLocalRunPolicyOriginal,
  retained : Bool,
) -> Unit raise {
  let selected = observe_canonical_saved_policy_run(capture, run_id)
  let record = finite_policy_saved_row(capture, selected.request()).unwrap()
  compare_canonical_saved_policy_witness(
    retained,
    selected,
    original,
    record.revision,
  )
}

///|
// Exercise the same installed Product, adopted state and publication pair as
// the ordinary Native commands. No Journal rows are written by the fixture.
fn[T] canonical_saved_policy_read(
  fixture : JournalMetadataOriginalReadFixture,
  name : String,
  existing : Bool,
  observe : (NativeLocalJournalCapture) -> T raise,
  effect_files~ : Array[(String, Bytes)]? = None,
) -> T raise {
  let top = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
  let parent = top + "/" + name
  let source = parent + "/source"
  let roles = @host.client_local_product_sdk_settings()
  let crypto = epoch_test_crypto()
  let (account_id, _) = @host.client_local_product_default_control()
  let configuration_files = match effect_files {
    Some(files) =>
      files.filter_map(file => {
        if file.0 == roles.account {
          None
        } else {
          Some(file.0)
        }
      })
    None => roles.file_names()
  }
  let input : NativeLocalExistingAdoptionInput = {
    parent_path: parent,
    state_name: @host.client_local_journal_state_directory(),
    source_path: source,
    source_name: roles.account,
    account_id,
    configuration_files,
    managed_root_path: Some(
      parent + "/" + @host.client_local_publication_results_directory(),
    ),
  }
  let retained = if existing {
    let original = prepare_native_local_retained_product_opening(
      parent,
      256,
      fixture.host,
      fixture.pair,
      fixture.read,
      crypto,
      0L,
      journal_open=@local_journal.open_host_journal,
    )
    match (effect_files, original.observe().unwrap()) {
      (None, @host.SdkProduct(_))
      | (Some(_), @host.OperatorProduct("config.json")) => ()
      _ => fail("Unexpected admitted Saved Policy fixture configuration")
    }
    Some(original)
  } else {
    None
  }
  let (product, adoption) = fixture.original
    .stage(@arena.HostRead, fn() {
      let product = if !existing {
        let staged = prepare_native_local_product_configuration_capture_in_current_read_context(
          top, name, 256,
        ).unwrap()
        let originals = match effect_files {
          Some(files) => files
          None =>
            @host.client_local_product_sdk_bootstrap_originals(
              source, "2026-10-10T00:00:00.000Z",
            )
            .unwrap()
            .source_files()
        }
        staged.stage_installation_configuration(originals).unwrap()
        Some(staged)
      } else {
        None
      }
      let construction = Some(value => {
        fixture.original.prepare_account_construction(value)
      })
      let adoption = if existing {
        prepare_native_local_existing_adoption_capture_in_current_read_context(
          input,
          crypto,
          256,
          construction~,
        ).unwrap()
      } else {
        prepare_native_local_initial_adoption_capture_in_current_read_context(
          input,
          crypto,
          256,
          construction~,
        ).unwrap()
      }
      guard adoption
        .open(
          product~,
          construction~,
          canonical_journal=true,
          journal_open=Some(@local_journal.open_host_journal),
          retained_sdk_read=existing && effect_files is None,
          read_effective_account=@effective_account.read_native_effective_account,
          retained_product=retained,
          initialization=if effect_files is None {
            SharedGenesis
          } else {
            WithOperationCustody
          },
        )
        .issue()
        is None else {
        return Err(CustodyLost)
      }
      Ok((product, adoption))
    })
    .unwrap()
  let capture = adoption
    .capture_command_journal_with_original_resources(
      fixture.host,
      fixture.pair,
      fixture.read,
      roles.journal_ttl_ms,
      roles.journal_record_limit,
      roles.journal_snapshot_bytes,
      metadata_retained=fixture.original.metadata_retained(),
    )
    .unwrap()
  let output : Result[T, Error] = capture
    .with_original_read(_ => Ok(observe(capture)) catch { issue => Err(issue) })
    .unwrap()
  assert_true(capture.close().issue() is None)
  fixture.original
  .stage(
    @arena.HostRead,
    fn() {
      guard adoption.close().issue() is None else { return Err(CustodyLost) }
      if product is Some(original) {
        original.close().unwrap()
      }
      Ok(())
    },
    cleanup=true,
  )
  .unwrap()
  if retained is Some(original) {
    original.close().unwrap()
  }
  crypto.close_checked().unwrap()
  match output {
    Ok(value) => value
    Err(issue) => raise issue
  }
}

///|
test "Native canonical Saved restores the exact accepted SDK policy across close and reopen" {
  with_canonical_saved_policy_resources(fixture => {
    let name = "saved-sdk-policy"
    let issued_at = "2026-10-10T00:00:00.000Z"
    if canonical_saved_policy_retained_phase() {
      canonical_saved_policy_read(fixture, name, true, capture => {
        let binding = capture
          .bind_adopted_sdk_run_policy_in_original_read()
          .unwrap()
        let selected = observe_canonical_saved_policy_run(
          capture, "saved-sdk-original",
        )
        let reference = selected.reference()
        let request = selected.request()
        let original = capture
          .lookup_run_policy_in_original_read(
            binding, reference, request, 1004.0,
          )
          .unwrap()
        let record = finite_policy_saved_row(capture, request).unwrap()
        assert_true(
          capture.lookup_run_policy_in_original_read_for_sink(
            binding,
            reference,
            request,
            1004.0,
            Some(Stdout),
          )
          is Err(Journal(PublicationObservation(RecoveryRequired))),
        )
        compare_canonical_saved_policy_witness(
          true,
          selected,
          original,
          record.revision,
        )
      })
    } else {
      canonical_saved_policy_read(fixture, name, false, capture => {
        let (principal, connection) = @host.client_local_product_default_control()
        let scope = capture
          .authority_scope_cid_in_original_read(principal, connection)
          .unwrap()
        let epoch = capture
          .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
          .unwrap()
        let reference = prepare_native_client_submission_reference(
          epoch, "saved-sdk-original",
        ).unwrap()
        let (intent, preparation, request, compiled, _) = submitted_run_test_input(
          reference,
          "saved-sdk-original",
          scope~,
        ) catch {
          _ => abort("Saved SDK test preparation unavailable")
        }
        let submitted = capture
          .record_submitted_intent_in_original_read(
            principal, connection, scope, reference, intent, 1001.0,
          )
          .unwrap()
        let binding = capture
          .bind_adopted_sdk_run_policy_in_original_read()
          .unwrap()
        let retention = @host.issue_client_local_run_retention_policy(
          binding.profile,
          issued_at,
        ).unwrap()
        let valid_until = @publication.result_retention_available_until(
          retention,
        ).unwrap()
        let definition = @host.issue_client_compiled_run_definition(
          compiled, "local", "saved-sdk-original", issued_at, valid_until,
        ).unwrap()
        assert_true(
          capture.accept_local_compiled_run_in_original_read(
            binding,
            reference,
            preparation,
            request,
            compiled,
            definition,
            retention,
            issued_at,
            () => 1002.0,
          )
          is Ok(AcceptedCompiledRun(_)),
        )
        let refused_after_acceptance : NativeLocalPreparedSubmission = {
          authority: SelectedSubjects(principal, connection, () => true),
          scope,
          reference,
          preparation,
          intent,
          preparing_attempt: ("local", "model-refusal-after-acceptance"),
        }
        let no_recovery : NativeLocalCancelledSaveRecovery[Unit] = {
          clock: () => {
            abort("An accepted Run only lends its original observation")
          },
          bind_publisher: (_, _) => {
            abort("An accepted Run must not open another Store")
          },
          read_error: _ => (),
          save_error: _ => (),
        }
        let problem = ("ACTQL_E_EGRESS_POLICY_DENIED", "operation_failed")
        let observed_refusals = [
          (refused_after_acceptance.authority, PreparedInput(binding, problem)),
          (
            AdoptedPolicy(binding, { name: None, restart: None, }),
            InitialInput(binding, problem),
          ),
        ]
        for (authority, refusal) in observed_refusals {
          guard capture.begin_prepared_local_submission(
              { ..refused_after_acceptance, authority, },
              () => 1003.0,
              no_recovery,
              preparation_refusal=Some(refusal),
            )
            is Ok(ExistingRun(existing, same, None)) else {
            abort("Later preparation refusal replaced the accepted Model input")
          }
          assert_eq(same.wire, reference.wire)
          assert_eq(
            existing.run_definition_cid,
            @publication.publication_contract_identity(definition),
          )
        }
        // The accepted Write has retained its Policy, but no dispatch or
        // physical-start claim yet. Both readers can observe this exact Run.
        let (accepted, run, state) = capture
          .with_original_journal_queries((host, queries) => {
            let reads = queries.access()
            Ok(
              host.journal.transaction_with_reads(
                () => {
                  host.journal
                  .saved_run_state_locked(reference, request, reads=Some(reads))
                  .bind(pair => {
                    let (submitted, run) = pair
                    host.journal
                    .observe_unpublished_accepted_run(
                      submitted,
                      run,
                      reads,
                      ObserveSavedStart,
                    )
                    .map(state => (submitted, run, state))
                  })
                },
                reads=Some(reads),
              ),
            )
          })
          .unwrap()
          .unwrap()
        assert_false(run.dispatch_reserved)
        assert_false(run.physical_start_claimed)
        assert_true(accepted.can_replay_unstarted_run(run))
        assert_false(
          accepted.can_replay_unstarted_run({
            ..run,
            physical_start_claimed: true,
          }),
        )
        assert_true(supports_unstarted_computation_replay(preparation))
        let state = state.unwrap()
        assert_true(state.wire().contains("\"status\":\"preparing\""))
        assert_eq(state.control_revision(), run.revision)
        guard capture.prepare_run_policy_in_original_read(
            binding,
            reference,
            preparation,
            request,
            issued_at,
            1003.0,
            replay_unstarted=true,
          )
          is Ok(Accepted({ unstarted: Some((selected, _)), .. })) else {
          abort("The unstarted computation must reopen its accepted Definition")
        }
        assert_eq(
          @publication.publication_contract_identity(selected),
          @publication.publication_contract_identity(definition),
        )
        guard preparation.preparation is Computation(prepared) else {
          abort("Saved SDK test preparation unavailable")
        }
        // Unstarted Runs can replay only inside the original retention interval.
        let expired_at = @publication.result_retention_delete_by(retention).unwrap()
        assert_true(
          capture.prepare_original_compiled_admission(
            binding,
            prepared,
            {
              original: submitted,
              preparation,
              request,
              namespace_id: "local",
              result_policy: SourceFree("", ""),
            },
            {
              clock: () => 1003.0,
              issue_time: expired_at,
              compile: _ => abort("Expired Run must not compile"),
              adopt: _ => abort("Expired Run must not acquire a new Request"),
              model_http_installations: [][:],
              selection_current: None,
              refuse: issue => issue,
            },
            (_, _, _, _) => abort("Expired Run must not open a Checkpoint"),
            false,
          )
          is Err(RetentionUnavailable),
        )
        let original = capture
          .lookup_run_policy_in_original_read(
            binding, reference, request, 1003.0,
          )
          .unwrap()
        guard capture.prepare_run_policy_in_original_read(
            binding, reference, preparation, request, "unused", 1003.0,
          )
          is Ok(Accepted({ original: repeated, .. })) else {
          abort(
            "Known Run did not restore its original Policy during preparation",
          )
        }
        if @host.client_local_run_policy_original_body(repeated) !=
          @host.client_local_run_policy_original_body(original) {
          abort("Saved Policy lookups disagreed")
        }
        record_canonical_saved_policy_witness(
          capture, "saved-sdk-original", original, false,
        )
      })
    }
  })
}

///|
test "Native canonical Saved preserves authorised Effect compiler evidence and finite policy" {
  with_canonical_saved_policy_resources(fixture => {
    let name = "saved-effect-policy"
    let issued_at = "2026-10-10T00:00:00.000Z"
    let files = canonical_finite_policy_files(name)
    let (principal, connection) = @host.client_local_product_default_control()
    if canonical_saved_policy_retained_phase() {
      canonical_saved_policy_read(
        fixture,
        name,
        true,
        capture => {
          let binding = capture
            .bind_run_policy_profile_in_original_read(
              principal, connection, "profile.json", "read.json", "run.json",
            )
            .unwrap()
          let selected = observe_canonical_saved_policy_run(
            capture, "saved-effect-original",
          )
          let reference = selected.reference()
          let request = selected.request()
          let saved = capture
            .lookup_run_policy_in_original_read(
              binding, reference, request, 1004.0,
            )
            .unwrap()
          let record = finite_policy_saved_row(capture, request).unwrap()
          for sink in [Stdout, File] {
            assert_true(
              capture.lookup_run_policy_in_original_read_for_sink(
                binding,
                reference,
                request,
                1004.0,
                Some(sink),
              )
              is Err(Journal(PublicationObservation(RecoveryRequired))),
            )
          }
          compare_canonical_saved_policy_witness(
            true,
            selected,
            saved,
            record.revision,
          )
        },
        effect_files=Some(files),
      )
    } else {
      canonical_saved_policy_read(
        fixture,
        name,
        false,
        capture => {
          let scope = capture
            .authority_scope_cid_in_original_read(principal, connection)
            .unwrap()
          let account = capture.configuration_in_original_read().unwrap()
          let epoch = capture
            .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
            .unwrap()
          let nonce = "saved-effect-original"
          let reference = prepare_native_client_submission_reference(
            epoch, nonce,
          ).unwrap()
          let (intent, preparation, request, allowed, definition, issued) = effect_values_policy_original_test_input(
            reference,
            scope,
            account.configuration_cid(),
            nonce,
            issued_at,
            "2026-10-11T00:00:00.000Z",
          ) catch {
            _ => abort("Saved Effect test preparation unavailable")
          }
          capture
          .record_submitted_intent_in_original_read(
            principal, connection, scope, reference, intent, 1001.0,
          )
          .unwrap()
          |> ignore
          let binding = capture
            .bind_run_policy_profile_in_original_read(
              principal, connection, "profile.json", "read.json", "run.json",
            )
            .unwrap()
          let retention = @host.issue_client_local_run_retention_policy(
            binding.profile,
            issued_at,
          ).unwrap()
          capture
          .accept_issued_effect_policy_run_in_original_read(
            binding,
            reference,
            preparation,
            request,
            allowed,
            definition,
            issued,
            retention,
            issued_at,
            1002.0,
            project_source_selection=None,
            source_free=true,
          )
          .unwrap()
          .unwrap()
          |> ignore
          let saved = capture
            .lookup_run_policy_in_original_read(
              binding, reference, request, 1003.0,
            )
            .unwrap()
          record_canonical_saved_policy_witness(
            capture, "saved-effect-original", saved, false,
          )
        },
        effect_files=Some(files),
      )
    }
  })
}

///|
test "Native canonical Journal reopens preparing intent and refuses a changed commit stop" {
  with_canonical_saved_policy_resources(fixture => {
    let name = "preparing-originals"
    let retained = canonical_saved_policy_retained_phase()
    canonical_saved_policy_read(fixture, name, retained, capture => {
      let (principal, connection) = @host.client_local_product_default_control()
      let scope = capture
        .authority_scope_cid_in_original_read(principal, connection)
        .unwrap()
      let ordinary = @host.prepare_client_submitted_intent(
        "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1 AS id\\n\"},\"parameters\":null}",
        65536, 8192, 64,
      ).unwrap()
      let restricted = @host.prepare_client_submitted_intent(
        "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1 AS id\\n\"},\"parameters\":null,\"stopBefore\":\"commit\"}",
        65536, 8192, 64,
      ).unwrap()
      let top = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
      let witness = @filesystem.open_root_in_current_read_context_with_custody(
        top,
        256,
        private_root=true,
      ).unwrap()
      let epoch = if retained {
        None
      } else {
        Some(
          capture
          .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
          .unwrap(),
        )
      }
      for
        (nonce, intent, changed) in [
          ("preparing-without-stop", ordinary, restricted),
          ("preparing-with-stop", restricted, ordinary),
        ] {
        let reference = match epoch {
          None => {
            let (wire, _) = local_adoption_read(witness, nonce, 4096L).unwrap()
            admit_native_client_submission_reference(@utf8.decode_lossy(wire)).unwrap()
          }
          Some(original) => {
            let reference = prepare_native_client_submission_reference(
              original, nonce,
            ).unwrap()
            let submitted = capture
              .record_submitted_intent_in_original_read(
                principal, connection, scope, reference, intent, 1001.0,
              )
              .unwrap()
            assert_true(
              native_client_submitted_run_admission(submitted) is None,
            )
            local_adoption_write(witness, nonce, @utf8.encode(reference.wire)).unwrap()
            |> ignore
            reference
          }
        }
        let request_id = native_client_submission_request_id(reference)
        guard capture.lookup_submitted_intent_by_request_id_in_original_read(
            principal, connection, scope, request_id, 1002.0,
          )
          is Ok(Some(selected)) else {
          abort("Missing preparing Submission original")
        }
        let original = selected.record
        let body = native_client_submitted_intent(original)
        if @host.client_submitted_intent_wire(body) !=
          @host.client_submitted_intent_wire(intent) ||
          native_client_submitted_intent_reference(original).wire !=
          reference.wire ||
          native_client_submitted_run_admission(original) is Some(_) {
          abort("Preparing Submission original changed")
        }
        if retained &&
          !(capture.record_submitted_intent_in_original_read(
            principal, connection, scope, reference, changed, 1002.0,
          )
          is Err(Journal(ChangedIntent))) {
          abort("Changed preparing intent was accepted")
        }
      }
      witness.close().unwrap()
    })
  })
}

///|
test "Native preparation refusal settles only the exact original preparing revision" {
  with_canonical_saved_policy_resources(fixture => {
    canonical_saved_policy_read(fixture, "preparation-refused", false, capture => {
      let (principal, connection) = @host.client_local_product_default_control()
      let scope = capture
        .authority_scope_cid_in_original_read(principal, connection)
        .unwrap()
      let epoch = capture
        .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "source-preparation-refused",
      ).unwrap()
      let (intent, preparation, _, _, _) = submitted_run_test_input(
        reference,
        "source-preparation-refused",
        scope~,
      ) catch {
        _ => abort("Refusal test preparation unavailable")
      }
      let input : NativeLocalPreparedSubmission = {
        authority: SelectedSubjects(principal, connection, () => true),
        scope,
        reference,
        preparation,
        intent,
        preparing_attempt: ("local", "preparation-first-attempt"),
      }
      let recovery : NativeLocalCancelledSaveRecovery[Unit] = {
        clock: () => abort("Unexpected Save recovery clock"),
        bind_publisher: (_, _) => abort("Unexpected Save recovery Store"),
        read_error: _ => (),
        save_error: _ => (),
      }
      guard capture.begin_prepared_local_submission(
          input,
          () => 1001.0,
          recovery,
        )
        is Ok(PrepareRun(preparing)) else {
        abort("The original Submission did not enter preparation")
      }
      let policy = capture
        .bind_adopted_sdk_run_policy_in_original_read()
        .unwrap()
      let unsupported = NativeLocalEffectCompilationIssue::NormalizationProfileNotInstalled
      let problem = unsupported.submission_refusal().unwrap()
      assert_eq(problem, ("ClientProgramUnsupported", "implementation_limit"))
      let refused_input : NativeLocalPreparedSubmission = {
        ..input,
        preparing_attempt: ("local", "preparation-refusal-attempt"),
        authority: AdoptedPolicy(policy, { name: None, restart: None, }),
      }
      guard capture.begin_prepared_local_submission(
          refused_input,
          () => 1002.0,
          recovery,
          preparation_refusal=Some(InitialInput(policy, problem)),
        )
        is Ok(RefusedPreparation(refused, true)) else {
        abort("The refusal was not recorded on the original Submission")
      }
      assert_true(
        native_local_submission_record_phase(refused) is PreparationRefused,
      )
      assert_true(
        capture.record_local_preparation_refusal_in_original_read(
          policy,
          preparing,
          ("ClientProgramRejected", "invalid_input"),
          () => 1003.0,
          unclaimed=None,
        )
        is Err(Journal(CustodyLost)),
      )
      guard capture.begin_prepared_local_submission(
          refused_input,
          () => 1003.0,
          recovery,
        )
        is Ok(RefusedPreparation(replayed, false)) else {
        abort("The original preparation refusal was not observed on repeat")
      }
      assert_eq(replayed.revision, refused.revision)
      guard capture.lookup_submitted_intent_in_original_read(
          principal, connection, scope, reference, 1004.0,
        )
        is Ok(Submitted(saved)) else {
        abort("Original refusal not retained")
      }
      assert_true(
        native_local_submission_record_phase(saved) is PreparationRefused,
      )
      assert_eq(saved.revision, preparing.revision + 1L)
      assert_eq(saved.reference.wire, preparing.reference.wire)
      assert_eq(
        @host.client_submitted_intent_wire(saved.intent),
        @host.client_submitted_intent_wire(preparing.intent),
      )
      assert_eq(saved.preparation_problem, Some(problem))
      assert_true(saved.run_admission is None)
    })
  })
}

///|
test "Native named submission replays its original Values refusal without starting a Run" {
  with_canonical_saved_policy_resources(fixture => {
    canonical_saved_policy_read(
      fixture,
      "named-initial-values-refusal",
      false,
      capture => {
        let policy = capture
          .bind_adopted_sdk_run_policy_in_original_read()
          .unwrap()
        let (principal, connection) = policy.subjects()
        let scope = capture
          .authority_scope_cid_in_original_read(principal, connection)
          .unwrap()
        let epoch = capture
          .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
          .unwrap()
        let name = "named-values-limit"
        let reference = prepare_native_client_submission_reference(epoch, name).unwrap()
        let (intent, preparation, _, _, _) = submitted_run_test_input(
          reference,
          name,
          scope~,
        ) catch {
          _ => abort("Refusal test preparation unavailable")
        }
        let input : NativeLocalPreparedSubmission = {
          authority: AdoptedPolicy(policy, { name: Some(name), restart: None, }),
          scope,
          reference,
          preparation,
          intent,
          preparing_attempt: ("local", "named-values-attempt"),
        }
        let recovery : NativeLocalCancelledSaveRecovery[Unit] = {
          clock: () => abort("Unexpected Save recovery clock"),
          bind_publisher: (_, _) => abort("Unexpected Save recovery Store"),
          read_error: _ => (),
          save_error: _ => (),
        }
        let problem = @local.ClientLocalInitialRequirementsRefusal::ValuesLimit.problem()
        guard capture.begin_prepared_local_submission(
            input,
            () => 1001.0,
            recovery,
            preparation_refusal=Some(InitialInput(policy, problem)),
          )
          is Ok(RefusedPreparation(original, true)) else {
          abort("The initial named refusal was not stored")
        }
        assert_eq(original.revision, 1L)
        assert_eq(original.preparation_problem, Some(problem))
        guard capture.begin_prepared_local_submission(
            input,
            () => 1002.0,
            recovery,
          )
          is Ok(ExistingName(NamedSubmission(false, repeated))) else {
          abort("The named refusal was not returned on re-submission")
        }
        assert_eq(repeated.reference.wire, reference.wire)
        assert_eq(repeated.revision, original.revision)
        assert_eq(repeated.preparation_problem, Some(problem))
        assert_true(repeated.run_admission is None)
        guard capture.opening is JournalAcquired(host) else {
          abort("Original Journal was not retained")
        }
        for
          namespace_name in [
            "client_runs", "client_run_execution_decisions", "public_index",
          ] {
          assert_true(
            host.database.scan_after(namespace_name, "")
            is Err(@sqlite.NotFound),
          )
        }
      },
    )
  })
}

///|
test "Native selected subjects retain definite Model preparation refusal on the exact Submission" {
  with_canonical_saved_policy_resources(fixture => {
    canonical_saved_policy_read(fixture, "model-preparation-refused", false, capture => {
      let (principal, connection) = @host.client_local_product_default_control()
      let scope = capture
        .authority_scope_cid_in_original_read(principal, connection)
        .unwrap()
      let epoch = capture
        .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "model-preparation-refused",
      ).unwrap()
      let (intent, preparation, _, _, _) = submitted_run_test_input(
        reference,
        "model-preparation-refused",
        scope~,
      ) catch {
        _ => abort("Refusal test preparation unavailable")
      }
      let input : NativeLocalPreparedSubmission = {
        authority: SelectedSubjects(principal, connection, () => true),
        scope,
        reference,
        preparation,
        intent,
        preparing_attempt: ("local", "model-preparation-first-attempt"),
      }
      let recovery : NativeLocalCancelledSaveRecovery[Unit] = {
        clock: () => abort("Preparation refusal must not start Run recovery"),
        bind_publisher: (_, _) => {
          abort("Preparation refusal must not open the Store")
        },
        read_error: _ => (),
        save_error: _ => (),
      }
      let policy = capture
        .bind_adopted_sdk_run_policy_in_original_read()
        .unwrap()
      let code = NativeClientModelHttpIssue::Egress(ClassificationDenied)
        .egress_refusal_code()
        .unwrap()
      let problem = (code, @host.client_submit_problem_classification(code))
      let refusal = Some(PreparedInput(policy, problem))
      guard capture.begin_prepared_local_submission(
          input,
          () => 1001.0,
          recovery,
          preparation_refusal=refusal,
        )
        is Ok(RefusedPreparation(saved, true)) else {
        abort("The preparation refusal was not recorded")
      }
      assert_eq(
        native_client_submitted_preparation_refusal_phase(saved),
        "preparation_failed",
      )
      assert_eq(saved.revision, 1L)
      assert_eq(saved.preparation_problem, Some(problem))
      assert_eq(saved.reference.wire, reference.wire)
      assert_true(saved.run_admission is None)
      let changed_intent = @host.prepare_client_submitted_intent(
        "{\"kind\":\"program\",\"input\":" +
        preparation_values_document() +
        ",\"parameters\":null,\"readOnly\":true}",
        65536,
        8192,
        64,
      ).unwrap()
      assert_true(
        capture.begin_prepared_local_submission(
          { ..input, intent: changed_intent, },
          () => 1002.0,
          recovery,
          preparation_refusal=refusal,
        )
        is Err(Recording(Journal(Journal(ChangedIntent)))),
      )
      guard capture.lookup_submitted_intent_in_original_read(
          principal, connection, scope, reference, 1003.0,
        )
        is Ok(Submitted(replayed)) else {
        abort("The original Submission was not found")
      }
      assert_eq(replayed.reference.wire, reference.wire)
      assert_eq(replayed.revision, saved.revision)
      assert_eq(replayed.preparation_problem, Some(problem))
      assert_eq(
        @host.client_submitted_intent_wire(replayed.intent),
        @host.client_submitted_intent_wire(intent),
      )
      assert_true(replayed.run_admission is None)
    })
  })
}

///|
test "Native canonical Journal commits response and counted witness in one Write" {
  let retained = canonical_saved_policy_retained_phase()
  with_canonical_saved_policy_resources(fixture => {
    canonical_saved_policy_read(fixture, "effect-response-write", retained, capture => {
      let commit = (plan : @host.ClientJournalPhysicalWritePlan) => {
        compare_exchange_native_journal_plan(
          write => write(capture),
          plan,
          () => Ok(()),
          issue => issue,
          _ => None,
        )
      }
      let write = fn(
        namespace_name : String,
        key : String,
        body : Bytes,
      ) -> @host.ClientJournalPhysicalMutation {
        { target: { namespace_name, key, }, expected_revision: None, body, }
      }
      let observe = (namespace_name, key) => {
        capture
        .with_original_journal_queries((_, queries) => {
          Ok((queries.access().read)(namespace_name, key))
        })
        .unwrap()
      }
      let old : @host.ClientJournalPhysicalRow = {
        key: "original",
        revision: 0L,
        body: b"original witness",
      }
      let namespace_name = "client_effect_custody"
      let meta = "client_effect_response_meta"
      let bodies = "client_effect_response_bytes"
      if retained {
        let witness = observe(namespace_name, old.key).unwrap()
        assert_eq(witness.revision, 2L)
        assert_eq(witness.body, b"two responses witnessed")
        assert_eq(observe(bodies, "payload").unwrap().revision, 0L)
        assert_eq(observe(bodies, "payload").unwrap().body, b"rows")
        assert_eq(observe(meta, "entry").unwrap().body, b"200")
        return
      }
      assert_true(
        commit({
          guards: [],
          mutations: [
            write(namespace_name, old.key, old.body),
            write(meta, "occupied", b"preexisting"),
          ],
          exact_replacement: None,
        })
        is @host.Committed(_),
      )
      let replacement : @host.ClientJournalPhysicalExactReplacement = {
        original: { namespace_name, row: old, },
        revision: 2L,
        body: b"two responses witnessed",
      }
      let response : @host.ClientJournalPhysicalWritePlan = {
        guards: [],
        mutations: [
          write(bodies, "payload", b"rows"),
          write(meta, "entry", b"200"),
        ],
        exact_replacement: Some(replacement),
      }
      let untrusted = {
        ..replacement,
        original: { namespace_name, row: { ..old, body: b"wrong witness", }, },
      }
      assert_true(
        commit({ ..response, exact_replacement: Some(untrusted), })
        is @host.Conflict(_),
      )
      assert_true(
        commit({
          ..response,
          mutations: [response.mutations[0], write(meta, "occupied", b"new")],
        })
        is @host.Conflict(_),
      )
      let witness = observe(namespace_name, old.key).unwrap()
      assert_eq(witness.revision, old.revision)
      assert_eq(witness.body, old.body)
      assert_true(observe(bodies, "payload") is Err(@sqlite.NotFound))
      assert_eq(observe(meta, "occupied").unwrap().body, b"preexisting")
      assert_true(commit(response) is @host.Committed(_))
      assert_true(commit(response) is @host.Conflict(_))
      let witness = observe(namespace_name, old.key).unwrap()
      assert_eq(witness.revision, 2L)
      assert_eq(witness.body, replacement.body)
      assert_eq(observe(bodies, "payload").unwrap().revision, 0L)
      assert_eq(observe(bodies, "payload").unwrap().body, b"rows")
      assert_eq(observe(meta, "entry").unwrap().body, b"200")
    })
  })
}

///|
test "Native canonical adoption binds the installed GitHub Effect originals" {
  with_canonical_saved_policy_resources(fixture => {
    let top = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
    let crypto = epoch_test_crypto()
    let connection = "github:github.fixture.invalid/fixture/repository"
    let account =
      #|{"account_id":"github-fixture","entries":[{"connection":{"any_of":["local"]},"entry_id":"issuer","exclusions":[],"operation":{"any_of":["issue"]},"outcome":"allow","principal":{"any_of":["operator"]},"resource":{"any_of":["credential/fixture-issuer"]}},{"connection":{"any_of":["github:github.fixture.invalid/fixture/repository"]},"entry_id":"repo","exclusions":[],"operation":{"any_of":["effect"]},"outcome":"allow","principal":{"any_of":["operator"]},"resource":{"any_of":["issue_comments"]}}],"version":"actql-execution-account-config/0.1"}
    // The installed gh-fixture declaration over GitHub source-views.json.
    let publication =
      #|{"version":"actql-github-publication/0.1","apiOrigin":"https://github.fixture.invalid","owner":"fixture","repo":"repository","connectorId":"gh-fixture","catalogCid":"sha256:d3718dd7f7d689bf404349669cf664ebea6ac78deb48bc7e29b374fd05da008a","repository":{"id":1729,"node_id":"R_fixture"}}
    let issuer =
      #|{"version":"actql-config/0.1","native":{"credential_issuer":{"enabled":true,"issuer_authority":"fixture-issuer","principal":"operator","connection":"local","max_uses":1,"expires_at":"2026-10-12T00:00:00.000Z"}}}
    let effect : NativeLocalHttpEffectFiles = {
      profile: "effect.json",
      site: "site.json",
      publication: "publication.json",
      issuer: Some("issuer.json"),
    }
    let alternate : NativeLocalHttpEffectFiles = {
      profile: "alternate-effect.json",
      site: "alternate-site.json",
      publication: "alternate-publication.json",
      issuer: Some("alternate-issuer.json"),
    }
    for
      (case, account_wire, publication_wire, issuer_wire) in [
        ("original", account, publication, issuer),
        ("plural", account, publication, issuer),
        ("plural-foreign-issuer", account, publication, issuer),
        (
          "foreign-publication",
          account,
          publication.replace(old="\"repository\"", new="\"other-repository\""),
          issuer,
        ),
        (
          "foreign-account",
          account.replace(old="github-fixture", new="another-account"),
          publication,
          issuer,
        ),
        (
          "foreign-issuer",
          account,
          publication,
          issuer.replace(old="fixture-issuer", new="other-issuer"),
        ),
      ] {
      let name = "github-effect-" + case
      let parent = top + "/" + name
      let source = parent + "/source"
      let account_json = Json::string(account_wire).stringify()
      let profile =
        $|{"version":"actql-installed-github-effect/0.1","connectorId":"gh-fixture","accountConfigurationWire":\{account_json},"siteProfilePath":"\{source}/site.json","publicationPath":"\{source}/publication.json","writes":[{"resource":"issue_comments","sources":[{"target":"subject_id","field":"node_id","null_behavior":"reject"},{"target":"body","field":"comment","null_behavior":"reject"}]}]}
      let site =
        $|{"version":"actql-installed-github-site/0.1","apiOrigin":"https://github.fixture.invalid","owner":"fixture","repo":"repository","namespaceId":"fixture","environment":"test","siteKey":"fixture-site","siteGeneration":1,"credentialAuthorityId":"fixture-issuer","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"\{parent}/absent.key","journalRoot":"\{parent}/absent-credential-journal","tokenEnvironment":"ACTQL_TEST_UNUSED_PROVIDER_TOKEN"}
      let files = [
        ("account.json", @utf8.encode(account)),
        (effect.profile, @utf8.encode(profile)),
        (effect.site, @utf8.encode(site)),
        (effect.publication, @utf8.encode(publication_wire)),
        (effect.issuer.unwrap(), @utf8.encode(issuer_wire)),
      ]
      let selected = [effect]
      if case.has_prefix("plural") {
        let second_profile = profile
          .replace(old="/site.json", new="/alternate-site.json")
          .replace(old="/publication.json", new="/alternate-publication.json")
          .replace(old="gh-fixture", new="gh-alternate")
        let second_site = site.replace(
          old="fixture-issuer",
          new="alternate-issuer",
        )
        let second_publication = publication.replace(
          old="gh-fixture",
          new="gh-alternate",
        )
        let second_issuer = if case == "plural" {
          issuer.replace(old="fixture-issuer", new="alternate-issuer")
        } else {
          issuer
        }
        files.push((alternate.profile, @utf8.encode(second_profile)))
        files.push((alternate.site, @utf8.encode(second_site)))
        files.push((alternate.publication, @utf8.encode(second_publication)))
        files.push((alternate.issuer.unwrap(), @utf8.encode(second_issuer)))
        selected.push(alternate)
      }
      let staged : Result[Result[Unit, Error], NativeLocalAdoptionIssue] = fixture.original.stage(
        @arena.HostRead,
        () => {
          let product = prepare_native_local_product_configuration_capture_in_current_read_context(
            top, name, 256,
          ).unwrap()
          product
          .stage_installation_configuration(files, effect_http=Some(selected))
          .unwrap()
          let construction = Some(value => {
            fixture.original.prepare_account_construction(value)
          })
          let capture = prepare_native_local_initial_adoption_capture_in_current_read_context(
            {
              parent_path: parent,
              state_name: @host.client_local_journal_state_directory(),
              source_path: source,
              source_name: "account.json",
              account_id: "github-fixture",
              configuration_files: files[1:].to_owned().map(file => file.0),
              managed_root_path: Some(
                parent +
                "/" +
                @host.client_local_publication_results_directory(),
              ),
            },
            crypto,
            256,
            effect_http=Some(selected),
            construction~,
          ).unwrap()
          let reply = capture.open(
            product=Some(product),
            construction~,
            canonical_journal=true,
            journal_open=Some(@local_journal.open_host_journal),
          )
          let result : Result[Unit, Error] = try {
            if case == "original" || case == "plural" {
              assert_true(reply.issue() is None)
              guard capture.original_session() is Some(session) else {
                fail(
                  "The matching GitHub declaration did not adopt its original",
                )
              }
              assert_true(session.canonical_journal is Some(_))
              assert_true(
                session.root.verify_generation(
                  "initialization.json",
                  session.intent_generation,
                ),
              )
              for file in files[1:] {
                assert_eq(
                  session.selected_configuration(file.0).unwrap(),
                  file.1,
                )
              }
              let loan = NativeRegisteredEffectDocumentLoan::open()
              let owner : NativeLocalReadMetadata = { retained: 0L, }
              let preparations = Ref(0)
              let fund = (retained, execution) => {
                preparations.val += 1
                fixture.original.prepare_account_construction({
                  retained: {
                    ..local_account_construction_zero,
                    owned_wire_bytes: retained,
                  },
                  execution: {
                    ..local_account_construction_zero,
                    owned_wire_bytes: execution,
                  },
                })
              }
              let load = () => {
                loan_local_sdk_https_effects(
                  selected,
                  session.settings,
                  "operator",
                  fund,
                )
              }
              let original = session.settings.original
              let documents = loan
                .documents(OperationOwner(owner), original, load)
                .unwrap()
              let prepared = preparations.val
              assert_true(prepared > 0)
              assert_eq(
                documents.map(original => original.document.profile_file),
                selected.map(item => item.profile),
              )
              let reused = loan
                .documents(OperationOwner(owner), original, load)
                .unwrap()
              assert_true(physical_equal(reused, documents))
              assert_eq(preparations.val, prepared)
              let other : NativeLocalReadMetadata = { retained: 0L, }
              assert_true(
                loan.documents(OperationOwner(other), original, load)
                is Err(CustodyLost),
              )
              assert_eq(preparations.val, prepared)
              for index, original in documents {
                let document = original.document
                let effect = selected[index]
                assert_eq(
                  @utf8.encode(document.profile),
                  session.selected_configuration(effect.profile).unwrap(),
                )
                assert_eq(
                  document.site,
                  session.selected_configuration(effect.site).unwrap(),
                )
                assert_eq(
                  document.publication,
                  session.selected_configuration(effect.publication).unwrap(),
                )
                let profile = original
                  .account_profile(session.source_body)
                  .unwrap()
                assert_true(physical_equal(profile, original.cursor.unwrap()))
                assert_true(original.account_profile(b"{}") is None)
                let issuer = effect.issuer.unwrap()
                assert_eq(
                  document.issuer,
                  Some(
                    (issuer, session.selected_configuration(issuer).unwrap()),
                  ),
                )
              }
              let configuration = session.configuration
              assert_true(
                configuration.retains_original_bytes(@utf8.encode(account)),
              )
              let access : @authorization.AccessTuple = {
                principal: "operator",
                connection,
                resource: "issue_comments",
                operation: "effect",
              }
              assert_true(
                @authorization.evaluate_account(configuration, access)
                is Allow("repo"),
              )
              for other in ["github", "local", connection + "-other"] {
                assert_true(
                  @authorization.evaluate_account(configuration, {
                    ..access,
                    connection: other,
                  })
                  is Deny(NoMatch),
                )
              }
              assert_true(
                @authorization.evaluate_account(configuration, {
                  ..access,
                  connection: "local",
                  resource: "credential/fixture-issuer",
                  operation: "issue",
                })
                is Allow("issuer"),
              )
            } else {
              assert_true(reply.issue() is Some(AdoptionOriginal(CustodyLost)))
              assert_true(capture.original_session() is None)
            }
            Ok(())
          } catch {
            issue => Err(issue)
          }
          guard capture.close().issue() is None else { return Err(CustodyLost) }
          product.close().map(_ => result)
        },
      )
      match staged {
        Ok(Ok(_)) => ()
        Ok(Err(issue)) => raise issue
        Err(OriginalResourceLeave(_, _)) =>
          fail(case + ": original Read did not return")
        Err(OriginalResources(_)) => fail(case + ": original Read unavailable")
        Err(ConfigurationLimit) => fail(case + ": construction budget refused")
        Err(CustodyLost) => fail(case + ": adoption cleanup refused")
        Err(_) => fail(case + ": adoption stage failed")
      }
    }
    crypto.close_checked().unwrap()
  })
}

///|
fn[T] with_named_submission_witness(observe : (@filesystem.Root) -> T) -> T {
  let top = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
  let root = @filesystem.open_root_in_current_read_context_with_custody(
    top,
    256,
    private_root=true,
  ).unwrap()
  defer root.close().unwrap()
  observe(root)
}

///|
fn named_fixture_foreign_reference() -> NativeClientSubmissionReference {
  with_named_submission_witness(root => {
    let (wire, _) = local_adoption_read(root, "named-foreign-reference", 4096L).unwrap()
    admit_native_client_submission_reference(@utf8.decode_lossy(wire)).unwrap()
  })
}

///|
test "Native installed named submission uses its adopted actor and survives an expired original Read" {
  with_canonical_saved_policy_resources(fixture => {
    canonical_saved_policy_read(fixture, "named-foreign-installation", false, capture => {
      let (principal, connection) = @host.client_local_product_default_control()
      let scope = capture
        .authority_scope_cid_in_original_read(principal, connection)
        .unwrap()
      let epoch = capture
        .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "foreign",
      ).unwrap()
      with_named_submission_witness(root => {
        local_adoption_write(
          root,
          "named-foreign-reference",
          @utf8.encode(reference.wire),
        ).unwrap()
        |> ignore
      })
    })
    let name = "public-name"
    let intent = submitted_test_intent("SELECT 1 AS n")
    let changed = submitted_test_intent("SELECT 2 AS n")
    let expired_at = @host.client_local_product_sdk_settings().journal_ttl_ms +
      2000.0
    canonical_saved_policy_read(fixture, "named-original-installation", false, capture => {
      let policy = capture
        .bind_adopted_sdk_run_policy_for_submission_in_original_read(
          local_source_answer=None,
        )
        .unwrap()
      let (actor, connection) = policy.subjects()
      let namespace_id = policy.sdk_publication_store().unwrap().namespace_id
      let scope = policy.scope
      let database = capture.original_host().unwrap().database
      let epoch = capture
        .issue_epoch_in_original_read(actor, connection, scope, 1000.0)
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "candidate",
      ).unwrap()
      let before = database
        .read("client_submission_epoch", "authority")
        .unwrap()
      assert_true(
        capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          intent,
          Some(reference),
          "sha256:" + "0".repeat(64),
          1001.0,
        )
        is Err(Journal(AuthorizationDenied)),
      )
      let denied = database
        .read("client_submission_epoch", "authority")
        .unwrap()
      assert_true(
        denied.revision == before.revision && denied.body == before.body,
      )
      assert_true(
        database.scan_after("client_submission_names", "")
        is Err(@sqlite.NotFound),
      )
      let foreign = named_fixture_foreign_reference()
      assert_true(
        capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          intent,
          Some(foreign),
          scope,
          1001.0,
        )
        is Err(Journal(Epoch(Unverifiable))),
      )
      assert_true(
        database.scan_after("client_submission_names", "")
        is Err(@sqlite.NotFound),
      )
      guard capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          intent,
          Some(reference),
          scope,
          1002.0,
        )
        is Ok(NamedSubmission(true, original)) else {
        abort("the adopted name did not bind its original")
      }
      let stored = database.scan_after("client_submission_names", "").unwrap()
      let row = @host.decode_client_submitted_name_row(stored.body).unwrap()
      let (key, stored_scope, request_id, intent_cid) = @host.client_submitted_name_binding_fields(
        row.binding,
      )
      assert_eq(
        @host.client_submitted_name_key_fields(key),
        (namespace_id, actor, name),
      )
      assert_eq(stored_scope, scope)
      assert_eq(request_id, reference.request_id)
      assert_eq(intent_cid, @host.client_submitted_intent_cid(intent))
      assert_true(
        capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          changed,
          Some(foreign),
          scope,
          1003.0,
        )
        is Err(Journal(ChangedIntent)),
      )
      with_named_submission_witness(root => {
        let witness = @utf8.encode(
          reference.wire + "\n" + original.revision.to_string(),
        )
        local_adoption_write(root, "named-original-reference", witness).unwrap()
        |> ignore
      })
      // Advance the installed Journal past the original epoch before close.
      capture
      .issue_epoch_in_original_read(actor, connection, scope, expired_at)
      .unwrap()
      |> ignore
      assert_true(
        @scope.submission_epoch_validity(reference.epoch.body, expired_at)
        is Ok(@scope.Expired),
      )
    })
    canonical_saved_policy_read(fixture, "named-original-installation", true, capture => {
      let policy = capture
        .bind_adopted_sdk_run_policy_for_submission_in_original_read(
          local_source_answer=None,
        )
        .unwrap()
      let scope = policy.scope
      let database = capture.original_host().unwrap().database
      let before = database
        .read("client_submission_epoch", "authority")
        .unwrap()
      guard capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          intent,
          None,
          scope,
          expired_at + 1.0,
        )
        is Ok(NamedSubmission(false, observed)) else {
        abort("the adopted Read did not recover the original name")
      }
      let after = database.read("client_submission_epoch", "authority").unwrap()
      assert_true(
        after.revision == before.revision && after.body == before.body,
      )
      let foreign = named_fixture_foreign_reference()
      guard capture.resolve_local_submission_name_in_original_read(
          policy,
          name,
          intent,
          Some(foreign),
          scope,
          expired_at + 2.0,
        )
        is Ok(NamedSubmission(false, submitted)) else {
        abort("a foreign candidate displaced the original name")
      }
      with_named_submission_witness(root => {
        let (expected, _) = local_adoption_read(
          root, "named-original-reference", 4096L,
        ).unwrap()
        for original in [observed, submitted] {
          let witness = @utf8.encode(
            original.reference.wire + "\n" + original.revision.to_string(),
          )
          guard witness == expected && original.run_admission is None else {
            abort("the retained reference or revision changed")
          }
        }
      })
      assert_true(
        database.scan_after("client_runs", "") is Err(@sqlite.NotFound),
      )
      let stored = database.scan_after("client_submission_names", "").unwrap()
      assert_true(
        database.scan_after("client_submission_names", stored.key)
        is Err(@sqlite.NotFound),
      )
    })
  })
}
