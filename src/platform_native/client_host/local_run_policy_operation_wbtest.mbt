///|
// Observe the policy against the original Product Read and SQLite connection.
fn local_policy_operation_input(
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  name : String,
) -> (
  NativeClientSubmissionReference,
  NativeClientSubmittedPreparation,
  @host.ClientRequestIdentity,
  @host.ClientCompiledRun,
) raise {
  let epoch = capture
    .issue_epoch_in_original_read(
      policy.principal,
      policy.connection,
      policy.scope,
      1000.0,
    )
    .unwrap()
  let reference = prepare_native_client_submission_reference(epoch, name).unwrap()
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    preparation_values_document() +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = submitted_prepare(intent).unwrap()
  guard preparation.preparation is Computation(prepared) else {
    fail("expected original computation")
  }
  let (request, _, compiled, _) = journal_test_prepared_run(
    prepared,
    reference.request_id,
    name + "-run",
    scope=policy.scope,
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
  (reference, preparation, request, compiled)
}

///|
// A checked two-stage Effect lies outside the former one-task execution
// profile. Preparing its finite lifetime must not accept/start that Program.
test "finite Effect lifetime preparation does not require a one-task execution profile" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(
      fixture,
      "policy-composed-effect-preparation",
      (capture, policy) => {
        let epoch = capture
          .issue_epoch_in_original_read(
            policy.principal,
            policy.connection,
            policy.scope,
            1000.0,
          )
          .unwrap()
        let reference = prepare_native_client_submission_reference(
          epoch, "composed-effect-policy",
        ).unwrap()
        let document =
          #|{"version":"actql/0.1","id":"composed-effect-policy","stages":[{"id":"capture","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"string","nullable":false}},"rows":[{"value":"policy-only"}]},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["value"]}}},{"id":"apply","inputs":{"input":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"select":["value"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"apply","result":"out"}}}}
        let intent = @host.prepare_client_submitted_intent(
          "{\"kind\":\"program\",\"input\":" +
          document +
          ",\"parameters\":null}",
          65536,
          8192,
          64,
        ).unwrap()
        let preparation = native_client_effect_fixture_preparation(intent)
        guard preparation.preparation is EffectComputation(prepared) else {
          fail("original checked composed Effect required")
        }
        let graph = @strategy.checked_effect_computation_graph(
          @host.prepared_client_effect_computation_graph(prepared),
        )
        assert_eq(@strategy.graph_task_count(graph), 2)
        let request = @host.prepare_client_effect_request_identity(
          prepared,
          policy.scope,
          reference.request_id,
          @host.source_free_caller_input_intent_cid(),
        ).unwrap()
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
        let before = finite_policy_submission_row(capture, reference)
        assert_true(before.run_admission is None)
        assert_true(finite_policy_saved_row(capture, request) is None)
        let observed_at = "2026-10-13T00:00:00.001Z"
        guard capture.prepare_run_policy_in_original_read(
            policy, reference, preparation, request, observed_at, 1002.0,
          )
          is Ok(Pending(retention, issued_at)) else {
          fail(
            "checked Effect lifetime preparation must precede execution support",
          )
        }
        assert_eq(issued_at, observed_at)
        assert_eq(
          @publication.result_retention_interval_state(retention, observed_at),
          Ok("available"),
        )
        let after = finite_policy_submission_row(capture, reference)
        assert_eq(after.revision, before.revision)
        assert_true(after.run_admission is None)
        assert_true(finite_policy_saved_row(capture, request) is None)
      },
    )
  })
}

///|
test "finite Policy original routing retains its first issuance without resampling" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(fixture, "policy-original-route", (
      capture,
      policy,
    ) => {
      let (reference, preparation, request, compiled) = local_policy_operation_input(
        capture, policy, "original-policy",
      )
      let calls : Array[String] = []
      with_finite_policy_observed_queries(capture, calls, (host, operations) => {
        let current_read = () => {
          policy.current_in_original_read(capture, Some(request), false)
        }
        let current_submission = () => {
          policy.current_in_original_read(capture, Some(request), true)
        }
        let observed_at = "2026-10-13T00:00:00.001Z"
        let candidate = policy
          .prepare_submission_policy_with_operations(
            reference,
            preparation,
            request,
            observed_at,
            1002.0,
            current_read,
            current_submission,
            current_submission,
            operations~,
          )
          .unwrap()
        guard candidate is Pending(retention, issued_at) else {
          fail("missing first original candidate")
        }
        let definition = @host.issue_client_compiled_run_definition(
          compiled, "local", "original-policy-run", observed_at, "2026-10-14T00:00:00.001Z",
        ).unwrap()
        let original = @host.bind_client_local_run_policy_original(
          policy.profile,
          @host.admit_client_submission_reference_record(reference.wire).unwrap(),
          request,
          definition,
          retention,
          issued_at,
          host.adoption_cid(),
          policy.read_selection_cid,
        ).unwrap()
        policy
        .accept_submitted_run_with_operations(
          reference,
          preparation,
          request,
          compiled,
          definition,
          original,
          1003.0,
          current_submission,
          operations~,
        )
        .unwrap()
        |> ignore
        let saved = host.journal
          .retained(request, reads=Some(operations.reads))
          .unwrap()
          .unwrap()
        assert_eq(
          saved.local_run_policy_originals,
          Some(
            @utf8.decode(@host.client_local_run_policy_original_body(original)),
          ),
        )
        assert_true(
          calls.contains("compare_exchange:client_run_custody:issued"),
        )
        assert_true(
          calls.contains(
            "insert:client_runs:" + @host.client_request_scope_cid(request),
          ),
        )
        let saved_intent = (operations.reads.read)(
          "client_submitted_intents",
          reference.request_id,
        ).unwrap()
        let saved_count = (operations.reads.read)(
          "client_run_custody", "issued",
        ).unwrap()
        calls.clear()
        let restored = policy
          .prepare_submission_policy_with_operations(
            reference,
            preparation,
            request,
            "not-a-new-time",
            1004.0,
            current_read,
            current_submission,
            current_submission,
            operations~,
          )
          .unwrap()
        guard restored is Accepted({ original: packet, .. }) else {
          fail("saved original was not reused")
        }
        assert_eq(
          @host.client_local_run_policy_original_body(packet),
          @host.client_local_run_policy_original_body(original),
        )
        host.journal.invalidate_operation_submission()
        host.journal.invalidate_operation_record()
        let run_reads = Ref(0)
        let reads = operations.reads
        let observe : NativeClientJournalOperationAccess = {
          ..operations,
          reads: {
            ..reads,
            read: (table, key) => {
              if table == "client_runs" {
                run_reads.val += 1
              }
              (reads.read)(table, key)
            },
          },
        }
        let withheld = policy.prepare_submission_policy_with_operations(
          reference,
          preparation,
          request,
          "not-a-new-time",
          1005.0,
          () => false,
          current_submission,
          () => false,
          operations=observe,
        )
        assert_true(withheld is Err(AuthorizationDenied))
        assert_eq(run_reads.val, 0)
        calls.clear()
        guard policy.prepare_submission_policy_with_operations(
            reference,
            preparation,
            request,
            "not-a-new-time",
            1006.0,
            current_read,
            current_submission,
            current_submission,
            operations~,
          )
          is Ok(Accepted(_)) else {
          fail("Expected the same admitted Run after RunRead was restored")
        }
        // Authentication still advances the original monotonic epoch clock. It
        // cannot issue another Run, replace its intent or resample the saved Policy.
        assert_true(
          calls.contains("compare_exchange:client_submission_epoch:authority"),
        )
        for value in calls {
          if value.has_prefix("insert:") ||
            value.has_prefix("compare_exchange:") {
            assert_eq(
              value, "compare_exchange:client_submission_epoch:authority",
            )
          }
        }
        let after_intent = (operations.reads.read)(
          "client_submitted_intents",
          reference.request_id,
        ).unwrap()
        let after_count = (operations.reads.read)(
          "client_run_custody", "issued",
        ).unwrap()
        assert_eq(after_intent.body, saved_intent.body)
        assert_eq(after_intent.revision, saved_intent.revision)
        assert_eq(after_count.body, saved_count.body)
        assert_eq(after_count.revision, saved_count.revision)
        let after = host.journal
          .retained(request, reads=Some(operations.reads))
          .unwrap()
          .unwrap()
        assert_eq(after.revision, saved.revision)
        assert_false(after.physical_start_claimed)
      })
    })
  })
}

///|
test "finite Policy original routing refuses changed current before Run admission" {
  with_canonical_saved_policy_resources(fixture => {
    with_effect_finite_policy_fixture(fixture, "policy-original-current", (
      capture,
      policy,
    ) => {
      let (reference, preparation, request, compiled) = local_policy_operation_input(
        capture, policy, "policy-current",
      )
      let calls : Array[String] = []
      with_finite_policy_observed_queries(capture, calls, (host, operations) => {
        let current = Ref(true)
        let authorized = () => {
          current.val &&
          policy.current_in_original_read(capture, Some(request), true)
        }
        let observed_at = "2026-10-13T00:00:00.001Z"
        let candidate = policy
          .prepare_submission_policy_with_operations(
            reference,
            preparation,
            request,
            observed_at,
            1002.0,
            authorized,
            authorized,
            authorized,
            operations~,
          )
          .unwrap()
        guard candidate is Pending(retention, issued_at) else {
          fail("missing first candidate")
        }
        let definition = @host.issue_client_compiled_run_definition(
          compiled, "local", "policy-current-run", observed_at, "2026-10-14T00:00:00.001Z",
        ).unwrap()
        let original = @host.bind_client_local_run_policy_original(
          policy.profile,
          @host.admit_client_submission_reference_record(reference.wire).unwrap(),
          request,
          definition,
          retention,
          issued_at,
          host.adoption_cid(),
          policy.read_selection_cid,
        ).unwrap()
        current.val = false
        calls.clear()
        assert_true(
          policy.prepare_submission_policy_with_operations(
            reference,
            preparation,
            request,
            observed_at,
            1003.0,
            () => false,
            authorized,
            authorized,
            operations~,
          )
          is Err(AuthorizationDenied),
        )
        assert_true(
          policy.accept_submitted_run_with_operations(
            reference,
            preparation,
            request,
            compiled,
            definition,
            original,
            1003.0,
            authorized,
            operations~,
          )
          is Err(AuthorizationDenied),
        )
        assert_false(
          calls.any(value => {
            value.has_prefix("insert:") || value.has_prefix("compare_exchange:")
          }),
        )
        assert_true(
          host.journal.retained(request, reads=Some(operations.reads)).unwrap()
          is None,
        )
        assert_true(
          host.journal
          .retained_submission(reference, reads=Some(operations.reads))
          .unwrap()
          .unwrap().run_admission
          is None,
        )
      })
    })
  })
}

///|
test "Local Source preparation saves the original refusal without granting RunRead" {
  with_canonical_saved_policy_resources(fixture => {
    let name = "local-source-preparation-write"
    let originals = canonical_finite_policy_files(name).map(file => {
      if file.0 != @host.client_local_product_sdk_settings().account {
        return file
      }
      let wire = @utf8.decode(file.1) catch {
        _ => abort("Expected original Account UTF-8")
      }
      let restricted = wire.replace(
        old="\"cancel\",\"publish\",\"read\",\"submit\"",
        new="\"cancel\",\"publish\",\"submit\"",
      )
      guard restricted != wire else { abort("Expected original RunRead grant") }
      (file.0, @utf8.encode(restricted))
    })
    canonical_saved_policy_read(
      fixture,
      name,
      false,
      capture => {
        let (principal, connection) = @host.client_local_product_default_control()
        assert_true(
          capture.bind_run_policy_profile_in_original_read(
            principal, connection, "profile.json", "read.json", "run.json",
          )
          is Err(Journal(AuthorizationDenied)),
        )
        let policy = capture
          .bind_run_policy_profile_for_submission_in_original_read(
            principal, connection, "profile.json", "read.json", "run.json",
          )
          .unwrap()
        let sdk = capture
          .bind_adopted_sdk_run_policy_for_submission_in_original_read(
            local_source_answer=None,
          )
          .unwrap()
        assert_eq(sdk.scope, policy.scope)
        assert_true(sdk.sdk_publication_store() is Some(_))
        let (intent, preparation, prepared) = source_policy_preparation()
        let epoch = capture
          .issue_epoch_in_original_read(
            principal,
            connection,
            policy.scope,
            1000.0,
          )
          .unwrap()
        let reference = prepare_native_client_submission_reference(epoch, name).unwrap()
        let original = capture
          .record_submitted_intent_in_original_read(
            principal,
            connection,
            policy.scope,
            reference,
            intent,
            1001.0,
            preparing_attempt=Some(("local", "original-selection")),
          )
          .unwrap()
        let request = prepare_native_local_values_submission_identity(
          prepared,
          policy.scope,
          reference,
        ).unwrap()
        let selection : NativeLocalCompiledRunSelection = {
          original,
          preparation,
          request,
          namespace_id: "local",
          result_policy: Source,
        }
        let compilation = source_policy_compilation(prepared, policy.scope)
        let problem = NativeLocalFilePreparationIssue::AcquisitionDeferred
          .submission_refusal()
          .unwrap()
        let ports : NativeLocalCompiledRunPorts[NativeLocalCompiledRunIssue] = {
          issue_time: "2026-10-13T00:00:00.001Z",
          clock: () => 1002.0,
          compile: _ => Ok(compilation.compilation),
          adopt: _ => Ok(None),
          selection_current: None,
          model_http_installations: [][:],
          refuse: issue => issue,
        }
        assert_true(
          capture.prepare_original_compiled_admission(
            policy,
            prepared,
            selection,
            ports,
            (_, _, _, _) => abort("unexpected hold"),
            false,
          )
          is Err(Acceptance(Journal(AuthorizationDenied))),
        )
        assert_eq(
          finite_policy_submission_row(capture, reference).revision,
          original.revision,
        )
        let refused = capture.prepare_original_compiled_admission(
          policy,
          prepared,
          selection,
          { ..ports, adopt: _ => Err(AcquisitionRefused(problem)), },
          (_, _, _, _) => abort("unexpected hold"),
          false,
        )
        guard refused is Err(SourcePreparationRefused(saved)) else {
          fail("Expected confirmed original Source refusal")
        }
        assert_eq(saved.revision, original.revision + 1L)
        assert_eq(saved.reference.wire, reference.wire)
        assert_eq(saved.preparation_problem, Some(problem))
        assert_eq(
          @host.client_submitted_intent_wire(saved.intent),
          @host.client_submitted_intent_wire(intent),
        )
        assert_true(saved.run_admission is None)
        assert_true(finite_policy_saved_row(capture, request) is None)
        assert_true(
          capture.read_policy_preparation_refusal_in_original_read(
            sdk,
            policy.scope,
            saved,
          )
          is Err(Journal(AuthorizationDenied)),
        )
      },
      effect_files=Some(originals),
    )
  })
}
