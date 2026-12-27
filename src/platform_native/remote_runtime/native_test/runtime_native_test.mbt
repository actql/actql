///|
fn runtime_test_cid(character : String) -> String {
  "sha256:" + character
}

///|
fn required_env(name : String) -> String? {
  @env.get_env_var(name)
}

///|
test "native remote runtime owns success failure and cleanup progression" {
  guard required_env("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(sqlite_path) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(crypto_path) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_REMOTE_RUNTIME_ROOT") is Some(root_path) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET") is Some(target) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY")
    is Some(public_key) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY")
    is Some(bundle_body) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID")
    is Some(bundle_cid) else {
    return
  }
  guard required_env("ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE")
    is Some(signature) else {
    return
  }
  let sqlite = @sqlite.load_library(sqlite_path).unwrap()
  let crypto = @signature.load_library(crypto_path).unwrap()
  let root = @filesystem.open_root(root_path).unwrap()
  let component = b"native-runtime"
  let writer = root
    .create_writer("runtime-stage", component.length().to_int64())
    .unwrap()
  writer.append(component).unwrap()
  let generation = writer.seal("runtime-component").unwrap()
  let bundles = @bundle.open_runtime_bundle_store(
    sqlite,
    crypto,
    root_path,
    [
      {
        issuer_authority: "bundle-authority-a",
        key_id: "key-a",
        public_key_pem: public_key,
      },
    ],
    target,
    component.length().to_int64(),
    4,
    8,
    262144L,
  ).unwrap()
  bundles
  .adopt(
    "actql-remote-runtime-bundle-signature/0.1", "key-a", bundle_cid, bundle_body,
    signature, "runtime-component", generation,
  )
  .unwrap()
  |> ignore
  bundles.activate(bundle_cid).unwrap() |> ignore
  let active_runtime = bundles
    .acquire_active_component(
      "sha256:" + @sha.hex(component),
      target,
      "runtime-process:native-runtime-test",
    )
    .unwrap()
  let site = @site.create_site(
    "native-runtime-site", 1, bundle_cid, 2, 2, 1024L, 1024L,
  ).unwrap()
  let control = @remote.create_site_dispatch_journal(
    site, "actql-remote-site/0.1",
  ).unwrap()
  let journal = @journal.open_journal(
    sqlite,
    root_path + "/runtime-journal.sqlite3",
    262144L,
    control,
  ).unwrap()
  let budget = @remote.prepare_remote_dispatch_budget(128L, 128L).unwrap()
  let operation_capability = runtime_test_cid(
    "4444444444444444444444444444444444444444444444444444444444444444",
  )
  let issuer_capability = runtime_test_cid(
    "5555555555555555555555555555555555555555555555555555555555555555",
  )
  let executions = [0]
  let released = [0]
  let requested_output_files : Map[String, String] = Map([])
  let closing_output_generations : Map[String, @filesystem.NativeFileGeneration] = Map([],
  )
  let stopped = [0]
  let observed_budget = [(0L, 0L)]
  let oversized_reads = [false]
  let file_handoffs = Ref(0)
  let handoff_was_durable = Ref(false)
  let file_readers_opened = Ref(0)
  let file_readers_returned = Ref(0)
  let executor = @runtime.install_native_remote_task_executor(
    runtime_test_cid(
      "0000000000000000000000000000000000000000000000000000000000000000",
    ),
    "task-a",
    (execution_request, binding, admitted_budget) => {
      observed_budget[0] = @remote.remote_dispatch_budget_capacity(
        admitted_budget,
      )
      if @remote.remote_input_binding_body(binding) == "{}" {
        executions[0] += 1
      } else {
        executions[0] += 1000
      }
      if executions[0] == 2 {
        return @runtime.prepare_native_remote_failure(
          "native-stop-pending",
          false,
          true,
          false,
          () => {
            stopped[0] += 1
            true
          },
        ).unwrap()
      }
      let measurement = @remote.prepare_remote_managed_output_measurement(
        1,
        1,
        1,
        1,
        [1],
        [1],
        [1],
        [1],
        [0],
        [1],
      ).unwrap()
      let output_release_attempts = [0]
      let retained_bytes = if executions[0] == 3 { 129L } else { 1L }
      let physical_bytes = if retained_bytes == 1L {
        b"x"
      } else {
        Bytes::from_array(Array::make(129, (120 : Byte)))
      }
      let output_file = requested_output_files
        .get(@remote.dispatch_request_identity(execution_request))
        .map(name => {
          let stage = root
            .create_writer(name + "-stage", retained_bytes)
            .unwrap()
          stage.append(physical_bytes).unwrap()
          let generation = stage.seal(name).unwrap()
          closing_output_generations[name] = generation
          (name, generation)
        })
      let schema_cid = runtime_test_cid(
        "8888888888888888888888888888888888888888888888888888888888888888",
      )
      let view_cid = runtime_test_cid(
        "9999999999999999999999999999999999999999999999999999999999999999",
      )
      let codec_cid = runtime_test_cid(
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      )
      let physical_manifest = @manifest.admit(
        "actql-managed-physical-manifest/0.1",
        schema_cid,
        view_cid,
        codec_cid,
        1,
        ["sha256:" + @sha.hex(physical_bytes)],
        [retained_bytes],
        [1],
        1,
        1024,
        retained_bytes,
      ).unwrap()
      @runtime.prepare_native_remote_output(
        {
          material_generation: "native-material-a",
          managed_profile_cid: runtime_test_cid(
            "7777777777777777777777777777777777777777777777777777777777777777",
          ),
          result_schema_cid: schema_cid,
          logical_view_cid: view_cid,
          representation_codec_cid: codec_cid,
          physical_manifest,
          row_count: 1,
          retained_bytes,
          measurement,
        },
        () => {
          if output_file is Some((name, generation)) {
            guard root.open_reader(name, generation) is Ok(physical) else {
              return Err("open-output-original")
            }
            file_readers_opened.val += 1
            let close_attempted = Ref(false)
            return Ok(
              @runtime.prepare_native_remote_physical_reader(
                max_bytes => {
                  physical
                  .next(max_bytes)
                  .map(chunk => @runtime.NativeRemoteOutputChunk::{
                    bytes: chunk.bytes,
                    eof: chunk.eof,
                  })
                  .map_err(_ => "read-output-original")
                },
                () => physical.finish().map_err(_ => "finish-output-original"),
                () => {
                  if !close_attempted.val {
                    close_attempted.val = true
                    return Err("close-pending")
                  }
                  physical
                  .close()
                  .map(_ => file_readers_returned.val += 1)
                  .map_err(_ => "close-output-original")
                },
              ),
            )
          }
          let emitted = [false]
          let close_attempts = [0]
          Ok(
            @runtime.prepare_native_remote_physical_reader(
              max_bytes => {
                if max_bytes < 1 {
                  Err("invalid-read-size")
                } else if oversized_reads[0] {
                  emitted[0] = true
                  Ok({ bytes: b"xx", eof: true, })
                } else if emitted[0] {
                  Ok({ bytes: b"", eof: true, })
                } else {
                  emitted[0] = true
                  Ok({ bytes: b"x", eof: true, })
                }
              },
              () => if emitted[0] { Ok(()) } else { Err("incomplete") },
              () => {
                close_attempts[0] += 1
                if close_attempts[0] > 1 {
                  Ok(())
                } else {
                  Err("close-pending")
                }
              },
            ),
          )
        },
        () => {
          let emitted = [false]
          Ok(
            @runtime.prepare_native_remote_physical_manifest_reader(
              index => {
                if index != 0 || emitted[0] {
                  Err("invalid-manifest-read")
                } else {
                  emitted[0] = true
                  Ok(physical_bytes)
                }
              },
              () => if emitted[0] { Ok(()) } else { Err("incomplete") },
              () => Ok(()),
            ),
          )
        },
        () => {
          released[0] += 1
          output_release_attempts[0] += 1
          if output_release_attempts[0] == 1 {
            return false
          }
          match output_file {
            Some((name, generation)) =>
              root.reclaim_generation(name, generation) is Ok(_)
            None => true
          }
        },
        file_custody=if executions[0] == 1 {
          Some(
            @journal.prepare_native_output_file_custody(
              execution_request,
              "runtime-handoff-fixture",
              { device: 1UL, inode: 2UL, size: retained_bytes, },
              "sha256:" + @sha.hex(physical_bytes),
              "native-material-a",
              physical_manifest,
            ).unwrap(),
          )
        } else {
          None
        },
        file_handoff_committed=if executions[0] == 1 {
          Some(() => {
            file_handoffs.val += 1
            handoff_was_durable.val = match
              journal.observation(execution_request) {
              Ok(saved) =>
                @journal.recovered_site_dispatch_file_custody(saved) is Some(_) &&
                @journal.recovered_site_dispatch_evidence(saved) is Some(_)
              Err(_) => false
            }
          })
        } else {
          None
        },
      ).unwrap()
    },
  ).unwrap()
  let registration = @runtime.install_native_remote_runtime_registry_registration(
    site,
    active_runtime,
    operation_capability,
    issuer_capability,
    [executor],
  ).unwrap()
  let runtime = @runtime.open_native_remote_runtime(
    journal,
    bundles,
    [registration],
    [budget],
  ).unwrap()
  assert_false(runtime.retains_dispatch_resources())
  let current_authority = [true]
  let start_checks = [0]
  runtime
  .guard_executor_start(() => {
    start_checks[0] += 1
    current_authority[0]
  })
  .unwrap()
  runtime.claim_starts_as("native-runtime-test-holder").unwrap()
  assert_true(
    runtime.guard_executor_start(() => true)
    is Err(@runtime.InvalidConfiguration),
  )
  // Acceptance evidence: every pre-call boundary of the physical executor.
  let entries : Array[String] = []
  let record_entries = [true]
  runtime
  .observe_executor_entry(key => {
    if !record_entries[0] {
      return false
    }
    entries.push(key)
    true
  })
  .unwrap()
  assert_true(
    runtime.observe_executor_entry(_ => true)
    is Err(@runtime.InvalidConfiguration),
  )
  let request = fn(dispatch_id : String) {
    @remote.prepare_dispatch_request(
      "native-coordinator",
      runtime_test_cid(
        "0000000000000000000000000000000000000000000000000000000000000000",
      ),
      "task-a",
      match dispatch_id {
        "dispatch-a" => 1
        "dispatch-b" => 2
        "dispatch-c" => 3
        "dispatch-over-budget" => 4
        "dispatch-d" => 5
        "dispatch-unrecorded" => 7
        "dispatch-expired" => 8
        "dispatch-borrow-original" => 10
        _ => 6
      },
      dispatch_id,
      "native-runtime-site",
      1,
      bundle_cid,
      "local",
      "local/1",
      "strategy/1",
      runtime_test_cid(
        "44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a",
      ),
      runtime_test_cid(
        "2222222222222222222222222222222222222222222222222222222222222222",
      ),
      @remote.remote_dispatch_budget_cid(budget),
      issuer_capability,
      operation_capability,
    ).unwrap()
  }
  let input_binding = @remote.prepare_remote_input_binding("{}", 16).unwrap()
  let closing_active_runtime = bundles
    .acquire_active_component(
      "sha256:" + @sha.hex(component),
      target,
      "runtime-process:close-admission-test",
    )
    .unwrap()
  let closing_registration = @runtime.install_native_remote_runtime_borrowed_task_registration(
    site, closing_active_runtime, operation_capability, issuer_capability,
  ).unwrap()
  let closing_runtime = @runtime.open_native_remote_runtime(
    journal,
    bundles,
    [closing_registration],
    [budget],
  ).unwrap()
  closing_runtime
  .claim_starts_as("native-runtime-test-borrowed-holder")
  .unwrap()
  let borrowed = request("dispatch-borrow-original")
  let (borrowed_definition, borrowed_task) = @remote.dispatch_request_task_scope(
    borrowed,
  )
  let borrowed_starts = Ref(0)
  let borrowed_executor = @runtime.install_native_remote_task_executor(
    borrowed_definition,
    borrowed_task,
    (_, _, _) => {
      borrowed_starts.val += 1
      @runtime.prepare_native_remote_failure(
        "borrowed-stopped",
        false,
        false,
        true,
        () => true,
      ).unwrap()
    },
  ).unwrap()
  let foreign_executor = @runtime.install_native_remote_task_executor(
    borrowed_definition,
    "foreign-task",
    (_, _, _) => abort("foreign physical executor"),
  ).unwrap()
  assert_true(
    closing_runtime.start(borrowed, input_binding)
    is Err(@runtime.RuntimeUnsupported),
  )
  assert_true(
    closing_runtime.start_borrowed_task(
      borrowed,
      input_binding,
      foreign_executor,
      _ => abort("foreign acceptance"),
    )
    is Err(@runtime.RuntimeUnsupported),
  )
  assert_true(journal.require(borrowed) is Err(@journal.MissingDispatch))
  assert_true(
    runtime.start_borrowed_task(borrowed, input_binding, borrowed_executor, _ => {
      abort("registry replaced")
    })
    is Err(@runtime.RuntimeUnsupported),
  )
  assert_true(journal.require(borrowed) is Err(@journal.MissingDispatch))
  assert_true(
    closing_runtime.start_borrowed_task(
      borrowed,
      input_binding,
      borrowed_executor,
      record => {
        @remote.dispatch_record_revision(record) == 0 &&
        borrowed_starts.val == 0
      },
    )
    is Err(@runtime.Physical("borrowed-stopped")),
  )
  assert_true(closing_runtime.cleanup(borrowed).unwrap())
  assert_true(
    closing_runtime.start_borrowed_task(
      borrowed,
      input_binding,
      borrowed_executor,
      _ => abort("terminal admission repeated"),
    )
    is Err(@runtime.DispatchAlreadyStarted),
  )
  assert_eq(borrowed_starts.val, 1)

  let closing_request = request("dispatch-close-during-acceptance")
  let close_observations = [0]
  let close_blocked_by_admission = [false]
  assert_true(
    closing_runtime.start_borrowed_task(
      closing_request,
      input_binding,
      executor,
      _record => {
        close_observations[0] += 1
        close_blocked_by_admission[0] = closing_runtime.close()
          is Err(@runtime.CleanupPending("runtime"))
        true
      },
    )
    is Err(@runtime.Closed),
  )
  assert_eq(close_observations[0], 1)
  assert_true(close_blocked_by_admission[0])
  assert_eq(executions[0], 0)
  let closed_site_status = @site.site_status(site)
  assert_eq(closed_site_status[2], 0L)
  assert_eq(closed_site_status[4], 0L)
  assert_true(closing_runtime.close().unwrap())
  assert_false(bundles.release("runtime-process:close-admission-test").unwrap())
  let unsupported = @remote.prepare_dispatch_request(
    "native-coordinator",
    runtime_test_cid(
      "0000000000000000000000000000000000000000000000000000000000000000",
    ),
    "task-unsupported",
    9,
    "dispatch-unsupported",
    "native-runtime-site",
    1,
    bundle_cid,
    "local",
    "local/1",
    "strategy/1",
    @remote.remote_input_binding_cid(input_binding),
    runtime_test_cid(
      "2222222222222222222222222222222222222222222222222222222222222222",
    ),
    @remote.remote_dispatch_budget_cid(budget),
    issuer_capability,
    operation_capability,
  ).unwrap()
  assert_true(
    runtime.start(unsupported, input_binding)
    is Err(@runtime.RuntimeUnsupported),
  )
  assert_eq(executions[0], 0)
  assert_true(journal.require(unsupported) is Err(@journal.MissingDispatch))
  // Acceptance succeeds, but authority expires while starting. The mandatory
  // guard runs only after the durable claim and Running transition; neither
  // the evidence hook nor the real executor may be called on rejection.
  let expired = request("dispatch-expired")
  current_authority[0] = false
  assert_true(
    runtime.start(expired, input_binding)
    is Err(@runtime.StartAuthorizationRejected),
  )
  assert_eq(start_checks[0], 1)
  assert_eq(executions[0], 0)
  assert_eq(entries.length(), 0)
  assert_false(
    @remote.remote_runtime_record_startable(journal.require(expired).unwrap()),
  )
  assert_true(runtime.cleanup(expired).unwrap())
  assert_false(runtime.cleanup_pending())
  assert_false(runtime.retains_dispatch_resources())
  let expired_status = @site.site_status(site)
  assert_eq(expired_status[2], 0L)
  assert_eq(expired_status[4], 0L)
  assert_false(runtime.cleanup(expired).unwrap())
  current_authority[0] = true
  let first = request("dispatch-a")
  let accepted = [0]
  let accepted_execution = [-1]
  let accepted_revision = [-1]
  let same_request_reentry_rejected = [false]
  let other_request_reentry_rejected = [false]
  assert_true(
    runtime.start_after_acceptance(first, input_binding, record => {
      accepted[0] += 1
      accepted_execution[0] = executions[0]
      accepted_revision[0] = @remote.dispatch_record_revision(record)
      false
    })
    is Err(@runtime.AcceptanceUnconfirmed),
  )
  assert_eq(accepted_execution[0], 0)
  assert_eq(accepted_revision[0], 0)
  assert_eq(executions[0], 0)
  let completion = runtime
    .start_after_acceptance(first, input_binding, _record => {
      accepted[0] += 1
      accepted_execution[0] = executions[0]
      same_request_reentry_rejected[0] = runtime.start_after_acceptance(
          first,
          input_binding,
          _ => true,
        )
        is Err(@runtime.DispatchAlreadyStarted)
      other_request_reentry_rejected[0] = runtime.start_after_acceptance(
          request("dispatch-reentrant-other"),
          input_binding,
          _ => true,
        )
        is Err(@runtime.DispatchAlreadyStarted)
      true
    })
    .unwrap()
  assert_eq(accepted_execution[0], 0)
  assert_true(same_request_reentry_rejected[0])
  assert_true(other_request_reentry_rejected[0])
  let local_status = runtime.current_output_status(first).unwrap()
  assert_eq(
    @remote.remote_dispatch_response_revision(local_status),
    completion.revision,
  )
  let local_evidence = @remote.remote_dispatch_response_evidence(local_status).unwrap()
  assert_eq(
    @remote.remote_execution_evidence_cid(local_evidence),
    completion.evidence_cid,
  )
  assert_eq(
    completion.dispatch_request_cid,
    @remote.dispatch_request_identity(first),
  )
  assert_eq(accepted[0], 2)
  assert_eq(executions[0], 1)
  assert_eq(file_handoffs.val, 1)
  assert_true(handoff_was_durable.val)
  assert_eq(entries, [@remote.remote_dispatch_attempt_key(first)])
  assert_true(runtime.retains_dispatch_resources())
  assert_eq(observed_budget[0], (128L, 128L))
  let reconciled_completion = runtime.observed_completion(first).unwrap()
  assert_eq(
    reconciled_completion.dispatch_request_cid,
    completion.dispatch_request_cid,
  )
  assert_eq(reconciled_completion.evidence_cid, completion.evidence_cid)
  assert_true(
    runtime.start_after_acceptance(first, input_binding, _record => {
      accepted[0] += 1
      false
    })
    is Err(@runtime.AcceptanceUnconfirmed),
  )
  assert_eq(accepted[0], 3)
  assert_eq(executions[0], 1)
  assert_eq(file_handoffs.val, 1)
  let cached = runtime
    .start_after_acceptance(first, input_binding, record => {
      accepted[0] += 1
      @remote.dispatch_record_matches_request(record, first)
    })
    .unwrap()
  assert_eq(cached.evidence_cid, completion.evidence_cid)
  assert_eq(accepted[0], 4)
  assert_eq(executions[0], 1)
  assert_eq(file_handoffs.val, 1)
  assert_true(
    runtime.open_output_reader(first, "foreign-material", 1)
    is Err(@runtime.OutputReaderUnavailable),
  )
  assert_true(
    runtime.open_output_reader(first, "native-material-a", 0)
    is Err(@runtime.OutputReaderUnavailable),
  )
  let reader = runtime
    .open_output_reader(first, "native-material-a", 1)
    .unwrap()
  assert_false(runtime.release(first).unwrap())
  let chunk = reader.next().unwrap()
  assert_eq(chunk.bytes, b"x")
  assert_true(chunk.eof)
  assert_true(reader.finish().unwrap())
  assert_false(reader.finish().unwrap())
  assert_true(
    runtime.open_output_manifest_reader(first, "native-material-a", 0)
    is Err(@runtime.OutputReaderUnavailable),
  )
  let manifest_reader = runtime
    .open_output_manifest_reader(first, "native-material-a", 1)
    .unwrap()
  assert_eq(manifest_reader.material_generation().unwrap(), "native-material-a")
  let retained_manifest = manifest_reader.physical_manifest().unwrap()
  let inspected = runtime
    .inspect_output_facts(first, "native-material-a")
    .unwrap()
  assert_eq(inspected.material_generation, "native-material-a")
  assert_eq(
    @manifest.manifest_cid(inspected.physical_manifest),
    @manifest.manifest_cid(retained_manifest),
  )
  assert_eq(retained_manifest.row_count, 1)
  assert_eq(retained_manifest.referenced_bytes, 1L)
  assert_false(runtime.release(first).unwrap())
  let manifest_chunk = manifest_reader.next().unwrap().unwrap()
  assert_eq(manifest_chunk.index, 0)
  assert_eq(manifest_chunk.bytes, b"x")
  assert_true(manifest_reader.next().unwrap() is None)
  assert_true(manifest_reader.finish().unwrap())
  assert_false(manifest_reader.finish().unwrap())
  oversized_reads[0] = true
  let cancelled_reader = runtime
    .open_output_reader(first, "native-material-a", 1)
    .unwrap()
  assert_true(
    cancelled_reader.next() is Err(@runtime.OutputReaderChunkExceeded),
  )
  assert_true(
    cancelled_reader.close()
    is Err(@runtime.OutputReaderPhysical("close-pending")),
  )
  assert_false(runtime.release(first).unwrap())
  assert_true(cancelled_reader.close().unwrap())
  assert_true(runtime.release(first) is Err(@runtime.CleanupPending("output")))
  assert_true(runtime.release(first).unwrap())
  assert_false(runtime.retains_dispatch_resources())
  assert_true(
    runtime.observed_completion(first) is Err(@runtime.OutputReaderUnavailable),
  )
  assert_eq(released[0], 2)
  let second = request("dispatch-b")
  assert_true(
    runtime.start(second, input_binding)
    is Err(@runtime.Physical("native-stop-pending")),
  )
  assert_true(runtime.cleanup_pending())
  assert_true(runtime.retains_dispatch_resources())
  assert_true(runtime.cleanup(second).unwrap())
  assert_false(runtime.retains_dispatch_resources())
  assert_eq(stopped[0], 1)
  assert_false(runtime.cleanup_pending())
  let status = @site.site_status(site)
  assert_eq(status[2], 0L)
  assert_eq(status[4], 0L)
  assert_eq(status[6], 0L)
  assert_eq(status[7], 0L)
  assert_eq(status[8], 0L)
  let over_budget = request("dispatch-over-budget")
  assert_true(
    runtime.start(over_budget, input_binding) is Err(@runtime.OutputRejected),
  )
  assert_true(runtime.cleanup_pending())
  assert_true(
    runtime.cleanup(over_budget) is Err(@runtime.CleanupPending("output")),
  )
  assert_true(runtime.cleanup(over_budget).unwrap())
  assert_false(runtime.cleanup_pending())
  assert_eq(entries.length(), 3)
  assert_eq(executions[0], 3)
  // An unrecorded entry never reaches the executor.
  record_entries[0] = false
  let unrecorded = request("dispatch-unrecorded")
  assert_true(
    runtime.start(unrecorded, input_binding)
    is Err(@runtime.ExecutorEntryUnrecorded),
  )
  assert_eq(executions[0], 3)
  assert_eq(entries.length(), 3)
  record_entries[0] = true
  let cleaned = [false]
  for _attempt in 0..<3 {
    if runtime.cleanup(unrecorded).unwrap() {
      cleaned[0] = true
      break
    }
  }
  assert_true(cleaned[0])
  assert_false(runtime.cleanup_pending())
  let closing_c = request("dispatch-c")
  let closing_d = request("dispatch-d")
  let first_output_name = "runtime-closing-c"
  let second_output_name = "runtime-closing-d"
  requested_output_files[@remote.dispatch_request_identity(closing_c)] = first_output_name
  requested_output_files[@remote.dispatch_request_identity(closing_d)] = second_output_name
  runtime.start(closing_c, input_binding).unwrap() |> ignore
  runtime.start(closing_d, input_binding).unwrap() |> ignore
  let first_generation = closing_output_generations[first_output_name]
  let second_generation = closing_output_generations[second_output_name]
  assert_true(runtime.retains_dispatch_resources())
  let prior_release_calls = released[0]
  let readers = [closing_c, closing_d].map(request => {
    runtime.open_output_reader(request, "native-material-a", 1).unwrap()
  })
  for reader in readers {
    assert_eq(reader.next().unwrap().bytes, b"x")
    assert_true(
      reader.close() is Err(@runtime.OutputReaderPhysical("close-pending")),
    )
  }
  assert_eq(file_readers_opened.val, 2)
  assert_eq(file_readers_returned.val, 0)
  assert_false(runtime.release(closing_c).unwrap())
  assert_eq(released[0], prior_release_calls)
  assert_eq(
    root.inspect_generation(first_output_name).unwrap(),
    Some(first_generation),
  )
  assert_eq(
    root.inspect_generation(second_output_name).unwrap(),
    Some(second_generation),
  )
  bundles.drain(bundle_cid).unwrap() |> ignore
  let executions_before_draining_process = executions[0]
  assert_true(
    runtime.start(request("dispatch-after-process-drain"), input_binding)
    is Err(@runtime.RuntimeUnsupported),
  )
  assert_eq(executions[0], executions_before_draining_process)
  assert_true(runtime.close() is Err(@runtime.CleanupPending("runtime")))
  assert_eq(released[0], prior_release_calls)
  assert_eq(file_readers_returned.val, 0)
  for
    (name, generation) in [
      (first_output_name, first_generation),
      (second_output_name, second_generation),
    ] {
    assert_eq(root.inspect_generation(name).unwrap(), Some(generation))
  }
  for reader in readers {
    assert_true(reader.close().unwrap())
    assert_false(reader.close().unwrap())
  }
  assert_eq(file_readers_opened.val, 2)
  assert_eq(file_readers_returned.val, 2)
  assert_true(
    runtime.release(closing_c) is Err(@runtime.CleanupPending("output")),
  )
  assert_eq(released[0], prior_release_calls + 1)
  assert_true(runtime.close() is Err(@runtime.CleanupPending("output")))
  assert_eq(released[0], prior_release_calls + 3)
  assert_true(runtime.retains_dispatch_resources())
  assert_true(root.inspect_generation(first_output_name).unwrap() is None)
  assert_eq(
    root.inspect_generation(second_output_name).unwrap(),
    Some(second_generation),
  )
  let first_settled = journal.require(closing_c).unwrap()
  assert_true(@remote.remote_runtime_record_released(first_settled))
  assert_false(
    @remote.remote_runtime_record_released(journal.require(closing_d).unwrap()),
  )
  assert_false(runtime.release(closing_c).unwrap())
  assert_eq(released[0], prior_release_calls + 3)
  let refused_cached_observations = Ref(0)
  let refused_cached_executions = executions[0]
  let refused_cached_handoffs = file_handoffs.val
  for original in [closing_c, closing_d] {
    assert_true(
      runtime.start_after_acceptance(original, input_binding, _record => {
        refused_cached_observations.val += 1
        true
      })
      is Err(@runtime.Closed),
    )
  }
  assert_eq(refused_cached_observations.val, 0)
  assert_eq(executions[0], refused_cached_executions)
  assert_eq(file_handoffs.val, refused_cached_handoffs)
  assert_true(runtime.close().unwrap())
  assert_false(runtime.retains_dispatch_resources())
  assert_true(root.inspect_generation(second_output_name).unwrap() is None)
  assert_true(
    @remote.remote_runtime_record_released(journal.require(closing_d).unwrap()),
  )
  assert_eq(
    @remote.dispatch_record_revision(journal.require(closing_c).unwrap()),
    @remote.dispatch_record_revision(first_settled),
  )
  assert_eq(released[0], prior_release_calls + 4)
  assert_eq(file_readers_returned.val, 2)
  assert_false(bundles.release("runtime-process:native-runtime-test").unwrap())
  assert_true(journal.close())
  assert_true(bundles.close().unwrap())
}
