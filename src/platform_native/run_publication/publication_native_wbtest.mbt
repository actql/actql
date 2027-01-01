///|
fn publication_test_cid(value : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(value))
}

///|
fn publication_test_contract(
  name : String,
  body : String,
) -> @publication.PublicationContract {
  @publication.seal_publication_contract(name, body, 65536, 4096, 32).unwrap()
}

///|
fn publication_test_evidence(
  name : String,
  body : String,
) -> @publication.RunEvidenceValue {
  @publication.seal_run_evidence_value(name, body, 65536, 4096, 32).unwrap()
}

///|
fn publication_test_logical_cid(rows_wire : String) -> String {
  let source = @source.parse_json(rows_wire, {
    max_input_bytes: 65536,
    max_nodes: 4096,
    max_depth: 32,
  }).unwrap()
  let rows = @json.from_source(source, 4096, 32, 65536) catch {
    _ => abort("invalid publication rows")
  }
  let writer = @encode.hashing_writer(65536, 4096, 32) catch {
    _ => abort("invalid Relation writer")
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "sort")
    @encode.string_value(writer, "relation")
    @encode.key(writer, "value")
    @json.emit_value(rows, writer)
    @encode.end_object(writer)
    let (digest, _, _) = @encode.finish_hash_usage(writer)
    "sha256:" + digest
  } catch {
    _ => abort("invalid Relation identity")
  }
}

///|
let publication_test_rows_wire : String = "[{\"value\":7}]"

///|
let publication_test_schema_wire : String = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"

///|
priv struct PublicationTestResultOriginal {
  definition : @publication.PublicationContract
  artifact : @publication.PublicationContract
  derivation : @publication.PublicationContract
  ordering : @publication.PublicationContract
  retention : @publication.PublicationContract
  logical_cid : String
  schema_cid : String
  authority_scope_cid : String
}

///|
fn publication_test_record_inputs(
  token : String,
) -> (NativeEffectFreeRunContext, PublicationTestResultOriginal) {
  let program_cid = publication_test_cid(token + "-program")
  let template = publication_test_evidence(
    "bound_invocation_template",
    "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    program_cid +
    "\",\"parameter_values_cid\":\"" +
    publication_test_cid(token + "-parameters") +
    "\",\"invocation_bindings_cid\":\"" +
    publication_test_cid(token + "-bindings") +
    "\",\"check_environment_cid\":\"" +
    publication_test_cid(token + "-environment") +
    "\",\"grammar_manifest_cid\":\"" +
    publication_test_cid(token + "-grammar") +
    "\",\"required_profile_contracts\":[]," +
    "\"barrier_contract_manifest_cid\":\"" +
    publication_test_cid(token + "-barriers") +
    "\",\"source_evidence\":\"unbound\"}",
  )
  let plan = publication_test_contract(
    "compiled_plan",
    "{\"version\":\"actql-compiled-plan/0.1\"," +
    "\"compiler_version\":\"compiler-0.1\"," +
    "\"aoa_ir_version\":\"aoa-ir-0.1\"," +
    "\"executable_plan_cid\":\"" +
    publication_test_cid(token + "-executable") +
    "\",\"program_definition_cid\":\"" +
    program_cid +
    "\",\"program_semantics_cid\":\"" +
    publication_test_cid(token + "-semantics") +
    "\",\"aoa_contract_cid\":\"" +
    publication_test_cid(token + "-aoa-contract") +
    "\",\"aoa_logical_cid\":\"" +
    publication_test_cid(token + "-aoa-logical") +
    "\"}",
  )
  let execution_context_cid = publication_test_cid(token + "-execution")
  let host_policy_cid = publication_test_cid(token + "-host-policy")
  let prepared = publication_test_evidence(
    "prepared_invocation",
    "{\"version\":\"actql-prepared-invocation/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @publication.run_evidence_value_identity(template) +
    "\",\"compiled_plan_cid\":\"" +
    @publication.publication_contract_identity(plan) +
    "\",\"execution_context_cid\":\"" +
    execution_context_cid +
    "\",\"host_policy_cid\":\"" +
    host_policy_cid +
    "\",\"policy_decision\":\"allow\"," +
    "\"expires_at\":\"2026-09-21T04:00:00.000Z\"}",
  )
  let authorization = publication_test_evidence(
    "run_authorization",
    "{\"version\":\"actql-run-authorization/0.1\"," +
    "\"prepared_invocation_cid\":\"" +
    @publication.run_evidence_value_identity(prepared) +
    "\",\"execution_context_cid\":\"" +
    execution_context_cid +
    "\",\"host_policy_cid\":\"" +
    host_policy_cid +
    "\",\"decision\":\"allowed\"}",
  )
  let admission = @publication.admit_run_publication(
    template, prepared, authorization, plan,
  ).unwrap()
  let run_definition = @publication.issue_run_definition(
    admission,
    "scope",
    token + "-run",
    publication_test_cid(token + "-inputs"),
    "2026-09-20T00:00:00.000Z",
    "2026-09-21T04:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let observation = publication_test_evidence(
    "observation_set",
    "{\"version\":\"actql-observation-set/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @publication.run_evidence_value_identity(template) +
    "\",\"source_evidence_cids\":[]," +
    "\"captured_input_artifact_cids\":[]," +
    "\"consistency\":\"no_external_sources\"," +
    "\"capture_started_at\":null,\"capture_completed_at\":null," +
    "\"replayability\":{\"materialized\":false," +
    "\"availability_evidence_cids\":[]},\"data_policy_cid\":\"" +
    publication_test_cid(token + "-observation-policy") +
    "\"}",
  )
  let invocation = @publication.issue_run_invocation_from_originals(
    template,
    observation,
    @publication.NoModelSlots,
    @publication.NoContentGenerations,
    65536,
    4096,
    32,
  ).unwrap()
  let definition = @publication.result_definition_contract(
    @publication.prepare_result_definition(program_cid, "answer").unwrap(),
  )
  let logical_cid = publication_test_logical_cid(publication_test_rows_wire)
  let schema_cid = publication_test_cid(publication_test_schema_wire)
  let data_policy_cid = publication_test_cid(token + "-data-policy")
  let authority_scope_cid = publication_test_cid(token + "-authority-scope")
  let result_evidence = @publication.issue_result_occurrence_evidence(
    definition,
    logical_cid,
    schema_cid,
    publication_test_cid(token + "-compute"),
    [],
    publication_test_cid(token + "-result-scope"),
    data_policy_cid,
    "actql-native-host",
    authority_scope_cid,
    65536,
    4096,
    32,
  ).unwrap()
  let ordering = @publication.result_ordering_evidence_contract(result_evidence)
  let derivation = @publication.result_ordering_derivation_contract(
    result_evidence,
  )
  let retention = publication_test_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    publication_test_cid(token + "-retention") +
    "\",\"effective_data_policy_cid\":\"" +
    data_policy_cid +
    "\",\"available_until\":\"2026-09-21T00:00:00.000Z\"," +
    "\"delete_by\":\"2026-09-22T00:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-22T00:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    publication_test_cid(token + "-metadata-policy") +
    "\",\"metadata_delete_by\":\"2026-09-23T00:00:00.000Z\"," +
    "\"clock_contract_cid\":\"" +
    publication_test_cid(token + "-clock") +
    "\"}",
  )
  let artifact = @publication.issue_complete_result_artifact(
    definition, invocation, result_evidence, retention, 1, 65536, 4096, 32,
  ).unwrap()
  let journal = publication_test_evidence(
    "normalization_journal",
    "{\"version\":\"actql-normalization-journal/0.1\"," +
    "\"rule_catalog_cid\":\"" +
    publication_test_cid(token + "-rules") +
    "\",\"entries\":[]}",
  )
  let authoring = publication_test_evidence(
    "authoring_context",
    "{\"version\":\"actql-authoring-context/0.1\"," +
    "\"program_definition_cid\":\"" +
    program_cid +
    "\",\"annotations\":[]}",
  )
  (
    {
      admission,
      run_definition,
      invocation,
      observation,
      normalization_journal: journal,
      binding_names: [],
      binding_digests: [],
      source_evidence: [],
      model_evidence: [],
      barrier_attempt_receipt_cids: [],
      source_advances: [],
      authoring,
    },
    {
      definition,
      artifact,
      derivation,
      ordering,
      retention,
      logical_cid,
      schema_cid,
      authority_scope_cid,
    },
  )
}

///|
test "shared publication record issuance preserves exact refusal and forgets it before retry" {
  let (context, output) = publication_test_record_inputs("record-capacity")
  let definitions = [output.definition]
  let artifacts = [output.artifact]
  let (original_manifest, original_receipt) = issue_native_effect_free_publication_records(
    context,
    definitions,
    artifacts,
    65536,
    4096,
    32,
    [],
    None,
  ).unwrap()
  for manifest in [true, false] {
    for inventory in [true, false] {
      let capacity_refusal : Ref[@local.ClientClosedValuesPreparationIssue?] = Ref(
        None,
      )
      let refuse = Ref(true)
      let report_capacity = Ref(true)
      let requested = if inventory { 31L } else { 41L }
      let limit = if manifest { 100L } else { 200L }
      let reject = () => {
        if !refuse.val {
          return true
        }
        if report_capacity.val {
          capacity_refusal.val = Some(
            PublicationCapacityExceeded({
              dimension: if manifest {
                RetentionLimit
              } else {
                ExecutionLimit
              },
              requested,
              available: requested - 1L,
              limit,
            }),
          )
        }
        false
      }
      let funding : NativePublicationRecordFunding = {
        manifest: (
          _ => if manifest && inventory { reject() } else { true },
          (_, _, _, _, _) => {
            if manifest && !inventory {
              reject()
            } else {
              true
            }
          },
        ),
        receipt: (
          _ => if !manifest && inventory { reject() } else { true },
          (_, _, _, _, _) => {
            if !manifest && !inventory {
              reject()
            } else {
              true
            }
          },
        ),
        capacity_refusal,
      }
      let issue = (selected, results) => {
        issue_native_effect_free_publication_records(
          selected,
          definitions,
          results,
          65536,
          4096,
          32,
          [],
          Some(funding),
        )
      }
      guard issue(context, artifacts)
        is Err(Preparation(PublicationCapacityExceeded(actual))) else {
        fail("the selected record lost its original capacity refusal")
      }
      assert_eq(actual.requested, requested)
      assert_eq(actual.available, requested - 1L)
      assert_eq(actual.limit, limit)
      assert_eq(
        actual.dimension,
        if manifest {
          RetentionLimit
        } else {
          ExecutionLimit
        },
      )

      // Return false without writing a capacity reason to the reused slot.
      report_capacity.val = false
      if manifest {
        assert_true(
          issue(context, artifacts) is Err(Manifest(ManifestIssuanceEncoding)),
        )
      } else {
        assert_true(
          issue(context, artifacts) is Err(Receipt(ReceiptIssuanceEncoding)),
        )
      }
      assert_true(capacity_refusal.val is None)

      // A distinct contract error may occur before the next funding callback.
      report_capacity.val = true
      assert_true(
        issue(context, artifacts)
        is Err(Preparation(PublicationCapacityExceeded(_))),
      )
      refuse.val = false
      if manifest {
        assert_true(
          issue(context, []) is Err(Manifest(ManifestIssuanceInventoryMismatch)),
        )
      } else {
        assert_true(
          issue(
            { ..context, normalization_journal: context.authoring, },
            artifacts,
          )
          is Err(Receipt(ReceiptIssuanceWrongContract("normalization_journal"))),
        )
      }
      assert_true(capacity_refusal.val is None)

      let (retry_manifest, retry_receipt) = issue(context, artifacts).unwrap()
      for
        (current, original) in [
          (retry_manifest, original_manifest),
          (retry_receipt, original_receipt),
        ] {
        assert_eq(
          @publication.publication_contract_identity(current),
          @publication.publication_contract_identity(original),
        )
        assert_eq(
          @publication.publication_contract_json(current),
          @publication.publication_contract_json(original),
        )
      }
    }
  }
}

///|
fn publication_test_fixture(
  store : @store.Store,
  authority : String,
  token : String,
  replay_capture~ : Bool = false,
) -> (
  NativeEffectFreePublicationEvidence,
  NativeRunPublicationIntent,
  NativeRunPublicationOccurrence,
) {
  let (context, output) = publication_test_record_inputs(token)
  let { run_definition, invocation, authoring, .. } = context
  let {
    definition,
    artifact,
    derivation,
    ordering,
    retention,
    logical_cid,
    schema_cid,
    authority_scope_cid,
  } = output
  let (manifest, receipt) = issue_native_effect_free_publication_records(
    context,
    [definition],
    [artifact],
    65536,
    4096,
    32,
    [],
    None,
  ).unwrap()
  let snapshot = @publication.admit_captured_result_snapshot(
    definition,
    artifact,
    publication_test_rows_wire,
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let captured_run = @publication.issue_effect_free_captured_run(
    run_definition,
    invocation,
    [definition],
    [artifact],
    manifest,
    receipt,
    [snapshot],
    [],
    authoring,
    [],
    65536,
    4096,
    32,
  ).unwrap()
  let codec_cid = if replay_capture {
    @execution.ordered_rows_canonical_contract_cid()
  } else {
    publication_test_cid(token + "-codec")
  }
  let payload_request = @payload.prepare_publication_payload_request(
    authority,
    publication_test_cid(token + "-payload-attempt"),
    publication_test_cid(token + "-material"),
    @publication.publication_contract_identity(definition),
    logical_cid,
    schema_cid,
    @publication.publication_contract_identity(ordering),
    codec_cid,
    64L,
    1L,
  ).unwrap()
  let writer = store.begin_payload(payload_request).unwrap()
  writer.append(@utf8.encode(publication_test_rows_wire)).unwrap()
  let payload = writer.seal().unwrap()
  let captured_run = if replay_capture {
    let (bytes, nodes, depth) = @publication.captured_result_snapshot_payload_extent(
      snapshot,
    )
    let replayed = @publication.prepare_captured_result_replay_snapshot(
      definition,
      artifact,
      ["value"],
      (bytes, nodes, 1, depth),
      @publication.captured_result_replay(
        () => (),
        stream_wire=store.supports_capture_wire_replay(),
      ),
      physical_sha256=Some(payload.physical_digest[7:].to_owned()),
    ).unwrap()
    let streamed = @publication.issue_effect_free_captured_run(
      run_definition,
      invocation,
      [definition],
      [artifact],
      manifest,
      receipt,
      [replayed],
      [],
      authoring,
      [],
      65536,
      4096,
      32,
    ).unwrap()
    guard @publication.publication_contract_json(streamed) ==
      @publication.publication_contract_json(captured_run) &&
      @publication.publication_contract_identity(streamed) ==
      @publication.publication_contract_identity(captured_run) else {
      abort("bounded capture changed the original bytes or identity")
    }
    streamed
  } else {
    captured_run
  }
  let binding = @publication.issue_durable_result_binding(
    run_definition,
    definition,
    invocation,
    artifact,
    ordering,
    retention,
    codec_cid,
    ["value"],
    publication_test_schema_wire,
    payload.material_generation_cid,
    authority,
    1,
    payload.generation.size,
    payload.physical_digest[7:].to_owned(),
    65536,
    4096,
    32,
  ).unwrap()
  (
    {
      run_definition,
      invocation,
      definitions: [definition],
      artifacts: [artifact],
      derivations: [derivation],
      orderings: [ordering],
      retentions: [retention],
      bindings: [binding],
      binding_schema_wires: [publication_test_schema_wire],
      manifest,
      receipt,
      captured_run,
    },
    {
      namespace_id: "namespace_id",
      authority_scope_cid,
      publication_policy_cid: publication_test_cid(token + "-policy"),
      publication_target_cid: publication_test_cid(token + "-target"),
      requested_at: "2026-09-20T00:00:00.000Z",
    },
    {
      attempt_id: token + "-attempt",
      fence_cid: publication_test_cid(token + "-fence"),
      external_idempotency_key: None,
      started_at: "2026-09-20T00:00:01.000Z",
      committed_at: "2026-09-20T00:00:02.000Z",
    },
  )
}

///|
test "Native publication commits and reopens the exact bounded Captured Run wire" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY") is Some(library) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let token = "sealed-capture-store-" + @env.now().to_string()
  let authority = publication_test_cid(token + "-authority")
  let store = @store.open_store(
    @sqlite.load_library(library).unwrap(),
    sealed_replay_test_store_path(parent, token),
    authority,
    262144L,
    8L,
    65536L,
  ).unwrap()
  assert_true(store.supports_capture_wire_replay())
  let (evidence, intent, occurrence) = publication_test_fixture(
    store,
    authority,
    token,
    replay_capture=true,
  )
  let streamed = @publication.start_publication_contract_wire_replay(
    evidence.captured_run,
  ).unwrap()
  streamed.cancel()
  let expected = @publication.publication_contract_json(evidence.captured_run)
  let service = install_native_run_publication_service(
    store,
    install_native_run_publication_authority(_ => true),
    65536,
    4096,
    32,
  ).unwrap()
  let preparation = prepare_effect_free_run_publication_native(
    service,
    evidence.run_definition,
    evidence.definitions,
    intent,
    occurrence,
  ).unwrap()
  let commit = () => {
    commit_prepared_effect_free_run_publication_native(
      service, evidence, intent, occurrence, preparation,
    )
  }
  assert_true(commit().unwrap().committed)
  assert_true(commit().unwrap().idempotent)
  let saved = store
    .read_publication_contract(
      "captured_run",
      @publication.publication_contract_identity(evidence.captured_run),
    )
    .unwrap()
  assert_eq(@publication.publication_contract_json(saved), expected)
  assert_true(store.close().unwrap())
}

///|
test "standard native publication reconciles one durable Run commit" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(root) else {
    return
  }
  let token = "standard-publication-" + @env.now().to_string()
  let authority = publication_test_cid(token + "-store-authority")
  let library = @sqlite.load_library(library_path).unwrap_or_else(() => {
    abort("publication fixture SQLite load")
  })
  let store = @store.open_store(library, root, authority, 1024L, 8L, 65536L).unwrap_or_else(() => {
      abort("publication fixture Store open")
    },
  )
  let authorization_stages : Array[String] = []
  let publication_authority = install_native_run_publication_authority(fn(
    authorization,
  ) {
    authorization_stages.push(authorization.stage)
    true
  })
  let service = install_native_run_publication_service(
    store, publication_authority, 65536, 4096, 32,
  ).unwrap()
  let (evidence, intent, occurrence) = publication_test_fixture(
    store, authority, token,
  )
  // SAME checked snapshot serializer used by the Effectful caller. This is
  // physical payload/cleanup coverage, not a fabricated Effect completion.
  let preparation = prepare_effect_free_run_publication_native(
    service,
    evidence.run_definition,
    evidence.definitions,
    intent,
    occurrence,
  ).unwrap()
  let snapshot = @publication.admit_captured_result_snapshot(
    evidence.definitions[0],
    evidence.artifacts[0],
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    32,
  ).unwrap()
  let context : NativeEffectfulSnapshotOutputContext = {
    run_definition: evidence.run_definition,
    invocation: evidence.invocation,
    retention: evidence.retentions[0],
    publication_attempt: preparation.publication_attempt(),
    store_authority_cid: authority,
    material_generation_cid: publication_test_cid(token + "-restored-material"),
    max_payload_bytes: 13L,
  }
  assert_true(
    persist_effectful_result_snapshot_native(
      store,
      snapshot,
      {
        ..context,
        material_generation_cid: publication_test_cid(
          token + "-bad-schema-material",
        ),
      },
      evidence.orderings[0],
      "{}",
      publication_test_cid(token + "-codec"),
      65536,
      4096,
      32,
    )
    is Err(Binding(_)),
  )
  let (_, _, schema_cid, _, _) = @publication.captured_result_snapshot_payload_identity(
    snapshot,
  )
  let schema_original = @publication.admit_hashed_effect_dependency_body(
    "relation_schema",
    schema_cid,
    evidence.binding_schema_wires[0],
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    persist_effectful_result_snapshot_native(
      store,
      snapshot,
      { ..context, max_payload_bytes: 12L, },
      evidence.orderings[0],
      evidence.binding_schema_wires[0],
      publication_test_cid(token + "-codec"),
      65536,
      4096,
      32,
      schema_original=Some(schema_original),
    )
    is Err(InvalidOutputConfiguration),
  )
  // The same generation remains available at the exact size.
  let restored = persist_effectful_result_snapshot_native(
    store,
    snapshot,
    context,
    evidence.orderings[0],
    evidence.binding_schema_wires[0],
    publication_test_cid(token + "-codec"),
    65536,
    4096,
    32,
    schema_original=Some(schema_original),
  ).unwrap()
  assert_eq(restored.payload.row_count, 1L)
  assert_eq(restored.payload.generation.size, 13L)
  let evidence = {
    ..evidence,
    bindings: [restored.binding],
    binding_schema_wires: [restored.binding_schema_wire],
  }
  let first = commit_prepared_effect_free_run_publication_native(
    service, evidence, intent, occurrence, preparation,
  ).unwrap()
  assert_true(first.committed)
  assert_false(first.idempotent)
  let retry_occurrence : NativeRunPublicationOccurrence = {
    attempt_id: token + "-retry-attempt",
    fence_cid: publication_test_cid(token + "-retry-fence"),
    external_idempotency_key: Some("retry-key"),
    started_at: "2026-09-20T00:00:03.000Z",
    committed_at: "2026-09-20T00:00:04.000Z",
  }
  // Reconciliation must never issue this intentionally invalid candidate.
  let invalid_attempt = { ..retry_occurrence, fence_cid: "invalid", }
  let retry_result = publish_effect_free_run_native(
    service, evidence, intent, invalid_attempt,
  )
  guard retry_result is Ok(retry) else { fail("retry should reconcile") }
  assert_false(retry.committed)
  assert_true(retry.idempotent)
  assert_eq(retry.public_index_entry_cid, first.public_index_entry_cid)
  assert_eq(retry.publication_attempt_cid, first.publication_attempt_cid)
  assert_eq(authorization_stages, [
    "request", "request", "commit", "request", "return_committed",
  ])
  let prepared_retry = commit_prepared_effect_free_run_publication_native(
    service, evidence, intent, invalid_attempt, preparation,
  ).unwrap()
  assert_true(prepared_retry.idempotent)
  assert_eq(
    prepared_retry.publication_attempt_cid,
    first.publication_attempt_cid,
  )
  let return_stages : Array[String] = []
  let blocked_return = install_native_run_publication_service(
    store,
    install_native_run_publication_authority(fact => {
      return_stages.push(fact.stage)
      fact.stage != "return_committed"
    }),
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    publish_effect_free_run_native(
      blocked_return, evidence, intent, invalid_attempt,
    )
    is Err(AccessDenied),
  )
  assert_eq(return_stages, ["request", "return_committed"])
  let conflicting_intent : NativeRunPublicationIntent = {
    ..intent,
    publication_policy_cid: publication_test_cid(token + "-other-policy"),
  }
  assert_true(
    publish_effect_free_run_native(
      service, evidence, conflicting_intent, retry_occurrence,
    )
    is Err(CommitConflict),
  )
  let denied = install_native_run_publication_service(
    store,
    install_native_run_publication_authority(fn(_) { false }),
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    publish_effect_free_run_native(denied, evidence, intent, retry_occurrence)
    is Err(AccessDenied),
  )
  assert_true(store.close().unwrap())
  let reopened = @store.open_store(library, root, authority, 1024L, 8L, 65536L).unwrap()
  let reopened_service = install_native_run_publication_service(
    reopened, publication_authority, 65536, 4096, 32,
  ).unwrap()
  let after_restart = publish_effect_free_run_native(
    reopened_service, evidence, intent, invalid_attempt,
  ).unwrap()
  assert_true(after_restart.idempotent)
  assert_eq(after_restart.public_index_entry_cid, first.public_index_entry_cid)
  assert_eq(
    after_restart.publication_attempt_cid,
    first.publication_attempt_cid,
  )
  let close_ack = Ref(false)
  let closing_service = install_native_run_publication_service(
    reopened,
    install_native_run_publication_authority(fact => {
      if fact.stage == "return_committed" {
        close_ack.val = reopened.close() is Ok(true)
      }
      true
    }),
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    publish_effect_free_run_native(
      closing_service, evidence, intent, invalid_attempt,
    )
    is Err(Store(@store.Closed)),
  )
  assert_true(close_ack.val)
}

///|
test "Native Store confirms one winning index and an unreturned Journal commit stays unacknowledged" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let root = @filesystem.open_root(parent).unwrap()
  root.create_directory("publication-outcomes").unwrap() |> ignore
  root.close().unwrap()
  let path = parent + "/publication-outcomes"
  let token = "physical-outcomes-" + @env.now().to_string()
  let authority = publication_test_cid(token + "-store")
  let library = @sqlite.load_library(library_path).unwrap()
  let store = @store.open_store(library, path, authority, 1024L, 8L, 65536L).unwrap()
  let publisher = install_native_run_publication_authority(_ => true)
  let ordinary = install_native_run_publication_service(
    store, publisher, 65536, 4096, 32,
  ).unwrap()
  let (evidence, intent, winning_occurrence) = publication_test_fixture(
    store,
    authority,
    token + "-winner",
  )
  let competing_occurrence = {
    ..winning_occurrence,
    attempt_id: token + "-competitor",
    fence_cid: publication_test_cid(token + "-competitor-fence"),
  }
  let winner : Ref[NativeRunPublicationResult?] = Ref(None)
  let conflict_stages : Array[String] = []
  // A genuine same-Store publication wins after the competing Request's empty
  // probe and before the competing commit. Both use the original public entry.
  let competing = install_native_run_publication_service(
    store,
    install_native_run_publication_authority(fact => {
      conflict_stages.push(fact.stage)
      true
    }),
    65536,
    4096,
    32,
    commit_guard=work => {
      match
        publish_effect_free_run_native(
          ordinary, evidence, intent, winning_occurrence,
        ) {
        Ok(result) => {
          winner.val = Some(result)
          work(native_run_publication_store_commit_access(store))
        }
        Err(issue) => Err(issue)
      }
    },
  ).unwrap()
  let recovered = publish_effect_free_run_native(
    competing, evidence, intent, competing_occurrence,
  ).unwrap()
  let winning = winner.val.unwrap()
  assert_true(winning.committed)
  assert_true(recovered.idempotent && !recovered.committed)
  assert_eq(recovered.public_index_entry_cid, winning.public_index_entry_cid)
  assert_eq(recovered.publication_attempt_cid, winning.publication_attempt_cid)
  assert_eq(conflict_stages, ["request", "commit", "return_committed"])

  let (other_evidence, other_intent, other_occurrence) = publication_test_fixture(
    store,
    authority,
    token + "-unreturned",
  )
  let refused_stages = []
  let refused = install_native_run_publication_service(
    store,
    install_native_run_publication_authority(fact => {
      refused_stages.push(fact.stage)
      true
    }),
    65536,
    4096,
    32,
    commit_guard=commit => {
      commit(
        native_run_publication_refused_commit_access(CommitFenceUnavailable),
      )
    },
  ).unwrap()
  assert_true(
    publish_effect_free_run_native(
      refused, other_evidence, other_intent, other_occurrence,
    )
    is Err(CommitFenceUnavailable),
  )
  assert_eq(refused_stages, ["request", "commit"])
  let retained : Ref[NativeRunPublicationResult?] = Ref(None)
  let stages : Array[String] = []
  let unavailable_return = install_native_run_publication_service(
    store,
    install_native_run_publication_authority(fact => {
      stages.push(fact.stage)
      true
    }),
    65536,
    4096,
    32,
    // Inject loss only at the Journal return, after recording real Store success.
    commit_guard=work => {
      match work(native_run_publication_store_commit_access(store)) {
        Ok(result) => {
          retained.val = Some(result)
          Err(CommitFenceUnavailable)
        }
        Err(issue) => Err(issue)
      }
    },
  ).unwrap()
  assert_true(
    publish_effect_free_run_native(
      unavailable_return, other_evidence, other_intent, other_occurrence,
    )
    is Err(CommitFenceUnavailable),
  )
  let physically_written = retained.val.unwrap()
  assert_true(physically_written.committed)
  assert_eq(stages, ["request", "commit"])
  assert_true(store.close().unwrap())

  let reopened = @store.open_store(library, path, authority, 1024L, 8L, 65536L).unwrap()
  let readback = install_native_run_publication_service(
    reopened, publisher, 65536, 4096, 32,
  ).unwrap()
  let saved = publish_effect_free_run_native(
    readback,
    other_evidence,
    other_intent,
    { ..other_occurrence, fence_cid: "invalid", },
  ).unwrap()
  assert_true(saved.idempotent && !saved.committed)
  assert_eq(
    saved.public_index_entry_cid,
    physically_written.public_index_entry_cid,
  )
  assert_eq(
    saved.publication_attempt_cid,
    physically_written.publication_attempt_cid,
  )
  assert_true(reopened.close().unwrap())
}

///|
test "Native publisher preserves a conflict inside unconfirmed Store return" {
  let (run, request, intent) = context_authority_fixture()
  let attempt = @publication.issue_publication_attempt(
    request,
    run,
    "attempt",
    intent.authority_scope_cid,
    None,
    "2026-10-12T00:00:01.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let physical = @store.OperationRouting(
    Some(@store.PublicationCommitConflict),
    @sqlite.OperationRoutingAfter(None, 19),
  )
  assert_true(
    native_publication_physical_commit(Err(physical), request, attempt)
    is @publication.Unknown(
      Store(
        @store.OperationRouting(
          Some(@store.PublicationCommitConflict),
          @sqlite.OperationRoutingAfter(None, 19),
        ),
      ),
    ),
  )
}

///|
test "Native cancelled save observes 65536 written bytes before stopping a large batch" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(parent) else {
    return
  }
  let token = "cancel-bounded-write-" + @env.now().to_string()
  // The other publication cases keep committed generations in the shared root.
  let original_parent = @filesystem.open_root(parent).unwrap()
  original_parent.create_directory(token).unwrap() |> ignore
  original_parent.close().unwrap()
  let path = parent + "/" + token
  let authority = publication_test_cid(token + "-authority")
  let library = @sqlite.load_library(library_path).unwrap_or_else(() => {
    abort("failed to load SQLite fixture")
  })
  let store = @store.open_store(library, path, authority, 262144L, 8L, 65536L).unwrap_or_else(() => {
      abort("open test Store")
    },
  )
  let physical = @filesystem.open_root(path).unwrap_or_else(() => {
    abort("open staging observation root")
  })
  let request = @payload.prepare_publication_payload_request(
    authority,
    publication_test_cid(token + "-attempt"),
    publication_test_cid(token + "-generation"),
    publication_test_cid(token + "-definition"),
    publication_test_cid(token + "-relation"),
    publication_test_cid(token + "-schema"),
    publication_test_cid(token + "-order"),
    publication_test_cid(token + "-codec"),
    150000L,
    1L,
  ).unwrap_or_else(() => abort("invalid bounded payload fixture"))
  let staging = @payload.publication_payload_staging_name(request)
  let writer = store
    .begin_payload(request)
    .unwrap_or_else(() => abort("failed to create staged payload fixture"))
  let observed : Array[Int64] = []
  let cancellation = {
    observe: Some(() => {
      let original = physical
        .inspect_generation(staging)
        .unwrap_or_else(() => abort("failed to observe staged file"))
        .unwrap_or_else(() => abort("staged file missing"))
      observed.push(original.size)
      Ok(observed.length() == 2)
    }),
    cadence: @publication_host.client_save_cancellation_cadence(),
  }
  cancellation
  .observe_now()
  .unwrap_or_else(() => abort("initial observation refused"))
  let reads = Ref(0)
  let tails = Ref(0)
  let appended = append_cancellable_result_stream(
    writer,
    cancellation,
    () => {
      reads.val += 1
      Ok(Some("x".repeat(150000)))
    },
    () => {
      tails.val += 1
      Ok("tail")
    },
    issue => issue,
  )
  assert_true(appended is Ok(Err(SaveCancelled)))
  assert_eq(observed, [0L, 65536L])
  assert_eq(reads.val, 1)
  assert_eq(tails.val, 0)
  assert_true(writer.cancel() is Ok(_))
  assert_true(physical.inspect_generation(staging) is Ok(None))
  assert_eq(
    store.capacity_usage().unwrap_or_else(() => abort("capacity unavailable")).reserved_bytes,
    0L,
  )
  assert_true(physical.close() is Ok(_))
  assert_true(store.close() is Ok(true))
  println(
    "save cancellation file offsets: " +
    observed[0].to_string() +
    ", " +
    observed[1].to_string(),
  )
}
