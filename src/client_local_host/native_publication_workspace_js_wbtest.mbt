///|
// Existing observed JSON Request preparation and explicit selected row profile.
// No Native Host, Account, Store, durable Run or physical backing is supplied.
fn native_publication_workspace_fixture(
  rows : Int32,
  expanded_text~ : Bool = false,
  two_results~ : Bool = false,
  program~ : String? = None,
  current~ : () -> Bool = () => true,
) -> (
  ClientRequestPreparation[Array[Int32]],
  Array[Int32],
  @publication_host.PreparedClientProgram,
) raise {
  let document = match program {
    Some(program) => program
    None =>
      if expanded_text {
        original_cross_text_working_program()
      } else {
        request_native_numeric_public_program(rows)
      }
  }
  let document = if two_results {
    let source = @json.parse(document)
    guard source is Object(object) && object["results"] is Object(results) else {
      fail("missing named Results")
    }
    results["answer1"] = results["answer0"]
    source.stringify()
  } else {
    document
  }
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input, current~),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_native_intake_wire(
    parent,
    input,
    document.length() * 6 + 4096,
  ).unwrap()
  let wire = request_numeric_local_environment(
    @publication_host.client_local_product_assets().environment,
    if expanded_text {
      1024
    } else {
      rows
    },
  )
  let wire = if expanded_text || program is Some(_) {
    // Match the existing Native operator's separately selected artifact bound.
    let parsed = @json.parse(wire)
    guard parsed is Object(base) &&
      base["host_policy_profile"] is Object(profile) &&
      profile["capacity"] is Object(capacity) else {
      fail("original resource-shape Environment")
    }
    base.remove("evidence_bundle_cid")
    capacity["max_artifact_bytes"] = Json::number(16777216.0)
    if program is Some(_) {
      capacity["max_graph_output_rows"] = Json::number(rows.to_double())
    }
    let body = @identity.stringify_value(
      @identity.from_json(parsed, 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    base["evidence_bundle_cid"] = @json.parse(
      "\"sha256:" + @sha.hex(@utf8.encode(body)) + "\"",
    )
    @identity.stringify_value(
      @identity.from_json(parsed, 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
  } else {
    wire
  }
  let environment = @publication_host.admit_client_check_environment(
    wire,
    request_numeric_environment_cid(wire),
    { text_time: true, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let publication = @source_publication.prepare_published_query_environment(
    environment,
    "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}",
  ).unwrap()
  let writer = @encode.writer(document.length() * 6 + 1024, 4, 2)
  @encode.string_value(writer, document)
  let intent = @publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"text\":" +
    @encode.finish(writer) +
    ",\"format\":\"json\"},\"parameters\":null}",
    document.length() * 6 + 1024,
    8192,
    64,
  ).unwrap()
  finish_request_native_intake_wire(parent, input, intent).unwrap()
  retain_request_submitted_intent(parent, input, intent).unwrap()
  reserve_request_retained_intent_source(parent, input).unwrap() |> ignore
  prepare_request_default_source_computation_check(
    parent,
    input,
    request_document_test_source(document, "json"),
    native_json_reader,
    environment,
    publication,
    [],
    None,
    @publication_host.client_standard_effect_computation_limits(),
  )
  finish_request_checked_computation(parent, input, environment, publication)
  |> ignore
  prepare_request_program_module_body(
    parent,
    input,
    request_program_module_contracts(),
    manifests=request_program_module_manifests(),
    compilation_limits=request_program_compilation_limits(parent, input),
    retained_output=false,
    provider_factory=_ => [],
  )
  (parent, input, parent.compiled_program.unwrap())
}

///|
fn native_publication_workspace_component(
  rows : Int32,
  check_legacy : Bool,
  batch~ : Bool = false,
  snapshot~ : Bool = false,
  chain~ : Bool = false,
  only_foreign~ : Bool = false,
  second_bridge_refusal~ : Bool = false,
  expanded_text~ : Bool = false,
  read_validation~ : Int32 = 0,
  program~ : String? = None,
  check_equal_output_owner~ : Bool = false,
  inventory_content_growth~ : @publication.BoundContentGeneration? = None,
  peer~ : (
    ClientProgramPublication,
    LocalValuesExecution,
    @publication_host.PublicationOutputExport,
  )? = None,
) -> Unit raise {
  let publication_current : Ref[(() -> Unit)?] = Ref(None)
  let (parent, _input, prepared) = native_publication_workspace_fixture(
    rows,
    expanded_text~,
    two_results=second_bridge_refusal,
    program~,
    current=() => {
      if publication_current.val is Some(observe) {
        publication_current.val = None
        observe()
      }
      true
    },
  )
  let assets = @publication_host.client_local_product_assets()
  guard parent.program_source_free is Some(original) else {
    fail("Native request did not retain its original preparation")
  }
  let contracts = original.installed_contracts
  let requirements = if program is Some(_) {
    prepare_source_free_runtime_requirements_result(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
  } else {
    prepare_source_free_local_requirements(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
  }
  let before = requirements.maximum_limits()
  let (bridge_entries, evidence_entries) = requirements
    .publication_entry_limits(prepared)
    .unwrap()
  assert_eq(bridge_entries, 10000)
  assert_eq(evidence_entries, 10000)
  let (row_limits, limits) = requirements
    .publication_limits(prepared, 16777216)
    .unwrap()
  assert_true(limits.max_result_workspace_entries >= rows)
  assert_eq(requirements.maximum_limits(), before)
  // Use the existing prepared managed route selected by the ordinary caller;
  // the legacy raw Host would retain another output allowance alongside this
  // live Request. No policy increase or separate Ledger repairs that mismatch.
  let request_name = if peer is Some(_) {
    "publication-workspace-peer"
  } else {
    "publication-workspace-component"
  }
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    request_name,
  ).unwrap()
  let run = begin_request_program_managed_run(parent, request).unwrap()
  if expanded_text {
    let ledger = run.ledger.unwrap()
    assert_eq(@resources.ledger_limits(ledger).retained_bytes, 536870912L)
    assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  }
  let mut original_compilation : @publication_host.ClientCompiledRun? = None
  let mut original_observation : @publication.RunEvidenceValue? = None
  let sealed_replay = check_equal_output_owner || peer is Some(_)
  if snapshot || sealed_replay {
    let plan = run.source_free_preparation.unwrap()
    let compiled = match plan.compilation.unwrap() {
      @publication_host.Values(artifact) =>
        @publication_host.issue_client_values_compiled_run(
          prepared,
          artifact,
          "sha256:" + "a".repeat(64),
          "sha256:" + "b".repeat(64),
          "2099-01-01T00:00:00.000Z",
        ).unwrap()
      @publication_host.Tasks(artifact) =>
        @publication_host.issue_client_task_compiled_run(
          prepared,
          artifact,
          "sha256:" + "a".repeat(64),
          "sha256:" + "b".repeat(64),
          "2099-01-01T00:00:00.000Z",
        ).unwrap()
      _ => fail("pure original compilation required")
    }
    original_compilation = Some(compiled)
    let definition = @publication_host.issue_client_compiled_run_definition(
      compiled, "snapshot-component", request_name, "2026-10-30T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let (observation, _) = issue_program_publication_invocation(
      run, prepared, compiled, definition, "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563",
      65536, 8192, 64,
    ).unwrap()
    original_observation = Some(observation)
  }
  let setup = open_installed_managed_source_free_host(
      run,
      prepared,
      request,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      false,
    )
    .unwrap()
    .unwrap()
  let execution = match
    execute_source_free_local_tasks_guarded(
      setup,
      256,
      requirements.finalization_round_limit(prepared).unwrap(),
      () => true,
    ) {
    Ok(value) => value
    Err(failure) => {
      let issue = local_values_execution_failure_issue(failure)
      retry_local_values_execution_failure_cleanup(failure) |> ignore
      retire_installed_managed_run(run) |> ignore
      let detail = match issue {
        InvalidLimits => "InvalidLimits"
        Fenced => "Fenced"
        ModelApprovalPending(_) => "Model approval pending"
        ModelActivationRefused => "Model activation refused"
        ModelDispatchRefused(_) => "Model dispatch refused"
        Compute(_) => "Compute"
        UnsupportedGraph => "UnsupportedGraph"
        MissingLocalModule => "MissingLocalModule"
        FinalizationLimit => "FinalizationLimit"
        MissingOutput => "MissingOutput"
        Estimate(_) => "Estimate"
        Driver(original) =>
          match original {
            Configuration(InvalidLimits) => "Driver.Configuration.InvalidLimits"
            Configuration(LogicalIdentityUnsupported) =>
              "Driver.Configuration.LogicalIdentityUnsupported"
            Configuration(ComputeUnsupported) =>
              "Driver.Configuration.ComputeUnsupported"
            ManagedValues(Guard(_)) => "Driver.ManagedValues.Guard"
            ManagedValues(Admission(_)) => "Driver.ManagedValues.Admission"
            IdentityExport(ResultView(Limit)) =>
              "Driver.IdentityExport.ResultView.Limit"
            Execution(Physical(original)) =>
              "Driver.Execution.Physical." + @debug.to_string(original)
            Execution(ActivationNotAuthorized) =>
              "Driver.Execution.ActivationNotAuthorized"
            Execution(Compute(_)) => "Driver.Execution.Compute"
            Execution(_) => "Driver.Execution.Other"
            _ => "Driver.Other"
          }
      }
      fail("Component completed-output setup: " + detail)
    }
  }
  let original_publication = if snapshot || sealed_replay {
    Some(reserve_program_publication(run, prepared, sealed_replay~).unwrap())
  } else {
    None
  }
  if peer is Some((foreign, _, foreign_output)) {
    let before = @resources.ledger_usage(parent.ledger)
    assert_true(
      execution.prepare_result_export(
        0,
        row_limits,
        bridge_entries,
        65536,
        limits,
        publication=Some(foreign),
        borrow_original=true,
      )
      is Err(Transformation(@publication_host.ForeignSelection)),
    )
    assert_false(foreign_output.matches_captured_run(execution.run))
    assert_eq(@resources.ledger_usage(parent.ledger), before)
  }
  if only_foreign {
    let original = original_publication.unwrap()
    let copied = { ..original, }
    let before = @resources.ledger_usage(parent.ledger)
    assert_true(
      execution.prepare_result_export(
        0,
        row_limits,
        bridge_entries,
        65536,
        limits,
        publication=Some(copied),
      )
      is Err(Transformation(@publication_host.ForeignSelection)),
    )
    let after = @resources.ledger_usage(parent.ledger)
    assert_eq(after.held_bytes, before.held_bytes)
    assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
    assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
    assert_true(publication_export_original_matches(original, execution.run))
    assert_true(execution.close())
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    return
  }
  // The old, tighter request refuses the projection without revoking the
  // existing completed output. No business operation is replayed below.
  if check_legacy {
    let old = { ..limits, max_result_workspace_entries: evidence_entries, }
    assert_true(
      execution.prepare_result_export(0, row_limits, bridge_entries, 65536, old)
      is Err(
        Export(
          @publication_host.Output(@execution.ResultView(@execution.Limit)),
        ),
      ),
    )
  }
  let output = execution
    .prepare_result_export(
      0,
      row_limits,
      bridge_entries,
      65536,
      limits,
      publication=original_publication,
      borrow_original=sealed_replay,
    )
    .unwrap()
  let stream = output.output_export()
  if second_bridge_refusal {
    let publication = original_publication.unwrap()
    let graph = @strategy.captured_dag_graph(execution.run)
    assert_eq(@strategy.graph_result_count(graph), 2)
    assert_eq(@strategy.graph_result_name(graph, 0), Some("answer0"))
    assert_eq(@strategy.graph_result_name(graph, 1), Some("answer1"))
    let ledger = parent.ledger
    let limits_before = @resources.ledger_limits(ledger)
    let before = @resources.ledger_usage(ledger)
    let pressure = @resources.reserve_capacity(
      ledger,
      limits_before.retained_bytes -
      before.held_bytes -
      before.reserved_retention_bytes,
      0L,
    ).unwrap()
    let full = @resources.ledger_usage(ledger)
    assert_true(
      execution.prepare_result_export(
        1,
        row_limits,
        bridge_entries,
        65536,
        limits,
        publication=Some(publication),
        fund_additional_bridge=true,
      )
      is Err(
        Preparation(
          PublicationCapacityExceeded(
            { dimension: RetentionLimit, available: 0L, .. },
          ),
        ),
      ),
    )
    assert_eq(@resources.ledger_usage(ledger), full)
    assert_false(publication.capture_started)
    assert_true(publication.completed_snapshots.is_empty())
    assert_true(stream.definition() is Ok(_))
    assert_false(output.closed)
    output.close()
    assert_true(output.closed)
    assert_true(stream.next() is Err(_))
    @resources.settle_capacity(ledger, pressure).unwrap()
    assert_true(execution.close())
    retire_installed_managed_run(run).unwrap()
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.attempts, before.attempts)
    assert_eq(after.live_reservations, 0)
    assert_eq(after.holdings, 0)
    return
  }
  let mut streamed_bytes = 0
  let mut batches = 0
  while true {
    match stream.next(batch~) {
      Ok(Some(chunk)) => {
        let bytes = @utf8.encode(chunk).length()
        assert_true(bytes <= limits.max_batch_bytes)
        streamed_bytes += bytes
        batches += 1
      }
      Ok(None) => break
      Err(issue) => {
        let cause = match issue {
          @publication_host.Output(
            @execution.Wire(@execution.Encoding(@encode.OutputLimit)),
          ) => "Wire.Encoding.OutputLimit"
          @publication_host.Output(@execution.Wire(@execution.InvalidLimits)) =>
            "Wire.InvalidLimits"
          @publication_host.Output(@execution.ResultView(@execution.Limit)) =>
            "ResultView.Limit"
          _ => "OtherCompletedExport"
        }
        output.close()
        let closed = execution.close()
        retire_installed_managed_run(run) |> ignore
        fail(
          "Same completed-output stream: " +
          cause +
          "; emitted=" +
          streamed_bytes.to_string() +
          "; payload bytes/nodes=" +
          limits.payload_wire.max_bytes.to_string() +
          "/" +
          limits.payload_wire.max_nodes.to_string() +
          "; logical bytes/nodes=" +
          limits.logical_wire.max_bytes.to_string() +
          "/" +
          limits.logical_wire.max_nodes.to_string() +
          "; managed close=" +
          closed.to_string(),
        )
      }
    }
  }
  streamed_bytes += @utf8.encode(stream.finish().unwrap()).length()
  assert_eq(stream.row_count().unwrap(), rows)
  if batch {
    assert_true(batches > 0 && batches < rows)
  }
  if !check_legacy {
    // Native persistence reopens the exact identified stream. This is a
    // second stream traversal, not re-execution or another submission.
    let replay = stream.replay().unwrap()
    let mut replayed_bytes = 0
    while replay.next().unwrap() is Some(chunk) {
      replayed_bytes += @utf8.encode(chunk).length()
    }
    replayed_bytes += @utf8.encode(replay.finish().unwrap()).length()
    assert_eq(replayed_bytes, streamed_bytes)
  }
  if check_equal_output_owner {
    native_publication_workspace_component(
      rows,
      false,
      peer=Some((original_publication.unwrap(), execution, stream)),
    )
  }
  if peer is Some((_, foreign, foreign_output)) {
    assert_true(stream.matches_captured_run(execution.run))
    assert_false(stream.matches_captured_run(foreign.run))
    assert_true(foreign_output.matches_captured_run(foreign.run))
    assert_eq(
      stream.content_cid().unwrap(),
      foreign_output.content_cid().unwrap(),
    )
    assert_eq(
      stream.logical_relation_cid().unwrap(),
      foreign_output.logical_relation_cid().unwrap(),
    )
    assert_eq(
      stream.result_schema_cid().unwrap(),
      foreign_output.result_schema_cid().unwrap(),
    )
  }
  if snapshot {
    let publication = original_publication.unwrap()
    stream
    .issue_result_evidence(
      if chain {
        @publication.publication_contract_identity(
          @publication_host.client_compiled_run_plan(
            original_compilation.unwrap(),
          ),
        )
      } else {
        "sha256:" + "1".repeat(64)
      },
      [],
      @publication.publication_contract_identity(
        run.publication_definition.unwrap(),
      ),
      if chain {
        "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
      } else {
        "sha256:" + "4".repeat(64)
      },
      if chain {
        "sha256:" + "a".repeat(64)
      } else {
        "sha256:" + "5".repeat(64)
      },
      65536,
      8192,
      64,
    )
    .unwrap()
    |> ignore
    let retention = @publication.seal_publication_contract(
      "result_retention_policy",
      "{\"version\":\"actql-result-retention-policy/0.1\",\"retention_contract_cid\":\"sha256:" +
      "8".repeat(64) +
      "\",\"effective_data_policy_cid\":\"sha256:" +
      (if chain {
        "470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
      } else {
        "4".repeat(64)
      }) +
      "\",\"available_until\":\"2099-01-01T00:00:00.000Z\",\"delete_by\":\"2099-01-02T00:00:00.000Z\",\"extension_ceiling_at\":\"2099-01-03T00:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:" +
      "9".repeat(64) +
      "\",\"metadata_delete_by\":\"2099-01-04T00:00:00.000Z\",\"clock_contract_cid\":\"sha256:" +
      "a".repeat(64) +
      "\"}",
      65536,
      8192,
      64,
    ).unwrap()
    let artifact = stream
      .issue_artifact(
        run.publication_invocation.unwrap(),
        retention,
        65536,
        8192,
        64,
      )
      .unwrap()
    // Metadata bounds are not a full-row snapshot allowance. Refusal leaves
    // the same identified original available to its funded continuation.
    if read_validation == 0 && inventory_content_growth is None {
      assert_true(stream.admit_captured_snapshot(65536, 8192, 64) is Err(_))
    }
    if program is Some(_) {
      assert_eq(publication.next_snapshot_index, 0)
      assert_eq(
        @resources.ledger_limits(parent.ledger).execution_bytes,
        536870912L,
      )
    }
    let cursor = match begin_program_snapshot(publication, stream) {
      Ok(value) => value
      Err(issue) => {
        let detail = match issue {
          ForeignOriginal => "ForeignOriginal"
          WrongPhase => "WrongPhase"
          Policy => "Policy"
          Capacity(_) => "Capacity"
          PublicationSnapshot(InvalidState) => "Snapshot.InvalidState"
          PublicationSnapshot(Output(_)) => "Snapshot.Output"
          _ => "Other"
        }
        fail("Original funded snapshot: " + detail)
      }
    }
    let mut done = false
    while !done {
      let (ready, work) = advance_program_snapshot(cursor, 256).unwrap()
      assert_true(work <= 256)
      done = ready
    }
    let captured = finish_program_snapshot(cursor).unwrap()
    assert_true(physical_equal(publication.completed_snapshots[0], captured))
    assert_true(begin_program_snapshot(publication, stream) is Err(WrongPhase))
    if chain {
      let compiled = original_compilation.unwrap()
      let definition = run.publication_definition.unwrap()
      let invocation = run.publication_invocation.unwrap()
      let observation = original_observation.unwrap()
      let result_definition = stream.definition().unwrap()
      let manifest = @publication.issue_result_manifest(
        definition,
        invocation,
        [result_definition],
        [artifact],
        65536,
        8192,
        64,
      ).unwrap()
      let normalization = @publication_host.issue_prepared_client_local_normalization(
        prepared,
      ).unwrap()
      let journal = @publication_host.prepared_client_local_normalization_evidence(
        prepared, normalization,
      ).unwrap()
      let receipt = @publication.issue_effect_free_run_receipt(
        @publication_host.client_compiled_run_admission(compiled),
        definition,
        invocation,
        observation,
        [result_definition],
        [artifact],
        manifest,
        journal,
        [],
        [],
        [],
        [],
        [],
        65536,
        8192,
        64,
      ).unwrap()
      let authoring = @publication.seal_run_evidence_value(
        "authoring_context",
        "{\"version\":\"actql-authoring-context/0.1\",\"program_definition_cid\":\"" +
        @publication_host.client_request_program_cid(request) +
        "\",\"annotations\":[]}",
        65536,
        8192,
        64,
      ).unwrap()
      let definitions = [result_definition]
      let contents : Array[@publication.BoundContentGeneration] = []
      let retained_before = publication.retained_quote
      if inventory_content_growth is Some(content) {
        publication_current.val = Some(() => {
          definitions.clear()
          contents.push(content)
        })
      }
      let capture = prepare_program_capture(
        publication,
        definition,
        invocation,
        definitions,
        [artifact],
        manifest,
        receipt,
        [captured],
        authoring,
        [],
        content=contents,
      )
      if inventory_content_growth is Some(_) {
        assert_true(publication_current.val is None)
        assert_eq((definitions.length(), contents.length()), (0, 1))
        assert_true(capture is Err(WrongPhase))
        assert_true(publication.capture is None)
        // The three original slots were funded. The additional Content
        // wrapper, the copy, and the constructor were not admitted.
        assert_eq(publication.retained_quote, retained_before + 528L)
        output.close()
        assert_true(execution.close())
        retire_installed_managed_run(run).unwrap()
        assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
        return
      }
      let capture = capture.unwrap()
      start_program_capture(capture).unwrap() |> ignore
      while !advance_program_capture(capture, 256).unwrap().0 {
        ()
      }
      let recorded = finish_program_capture(capture).unwrap()
      if read_validation == 0 {
        // The Capture now carries Result references and its entire context
        // can be revalidated within the original metadata budget.
        assert_eq(@publication.captured_run_payload_count(recorded), Some(1))
        assert_true(
          @publication.captured_run_snapshot_reference_matches(
            recorded, captured,
          ),
        )
        let check = @publication.start_effect_free_run_evidence_check(
          definition,
          invocation,
          [result_definition],
          [artifact],
          manifest,
          receipt,
          recorded,
          65536,
          8192,
          64,
          @publication.publication_evidence_workspace(8192),
        )
        while !check.advance(256).unwrap().0 {
          ()
        }
        check.finish().unwrap()
      }
      // Independently recheck the actual complete contract through the existing
      // measured Core plan, without reusing the capture issuer's completed fact.
      // This component control supplies no physical Host/Store grant.
      let independent = @publication.prepare_original_effect_free_chain_validation(
        definition,
        invocation,
        [result_definition],
        [artifact],
        manifest,
        receipt,
        recorded,
      ).unwrap()
      assert_eq(
        @publication.publication_validation_plan_reuses_capture(independent),
        Some(false),
      )
      let independent_check = @publication.start_planned_chain_validation(
        independent,
      ).unwrap()
      while !independent_check.advance(256).unwrap().0 {
        ()
      }
      independent_check.finish().unwrap()
      let validation = prepare_program_chain_validation(
        capture,
        definition,
        invocation,
        [result_definition],
        [artifact],
        manifest,
        receipt,
        recorded,
      ).unwrap()
      start_program_validation(validation).unwrap() |> ignore
      while !advance_program_validation(validation, 256).unwrap().0 {
        ()
      }
      finish_program_validation(validation).unwrap()
      // Durable-location facts below are synthetic component DATA, not a
      // physical payload/COMMIT/cleanup acknowledgement or a publication grant.
      let ordering = stream.ordering().unwrap()
      let derivation = stream.derivation().unwrap()
      let physical_cid = stream.content_cid().unwrap()
      assert_true(physical_cid.has_prefix("sha256:"))
      let binding = @publication.issue_durable_result_binding(
        definition,
        result_definition,
        invocation,
        artifact,
        ordering,
        retention,
        stream.codec_contract_cid().unwrap(),
        stream.result_fields().unwrap(),
        stream.result_schema_wire().unwrap(),
        "sha256:" + "6".repeat(64),
        "sha256:" + "7".repeat(64),
        rows.to_int64(),
        stream.content_bytes().unwrap().to_int64(),
        physical_cid[7:].to_owned(),
        65536,
        8192,
        64,
      ).unwrap()
      let request_contract = @publication.issue_publication_request(
        definition,
        [result_definition],
        "snapshot-component",
        "sha256:" + "a".repeat(64),
        "sha256:" + "8".repeat(64),
        "sha256:" + "7".repeat(64),
        "2026-10-30T00:00:00.000Z",
        65536,
        8192,
        64,
      ).unwrap()
      let attempt = @publication.issue_publication_attempt(
        request_contract,
        definition,
        "original-attempt",
        "sha256:" + "9".repeat(64),
        None,
        "2026-10-30T00:00:00.000Z",
        65536,
        8192,
        64,
      ).unwrap()
      let index = @publication.issue_public_index_entry(
        definition,
        invocation,
        manifest,
        receipt,
        recorded,
        [binding],
        request_contract,
        attempt,
        "2026-10-30T00:00:00.000Z",
        65536,
        8192,
        64,
      ).unwrap()
      if expanded_text {
        // Native closes this completed export bridge after persistence and
        // capture, before pending.commit revalidates the retained originals.
        output.close()
      }
      if read_validation != 0 {
        native_publication_read_funding_component(
          parent.ledger,
          capture,
          definition,
          invocation,
          [result_definition],
          [artifact],
          [derivation],
          [ordering],
          [retention],
          [binding],
          manifest,
          receipt,
          recorded,
          request_contract,
          attempt,
          index,
          rows,
          read_validation,
        )
        output.close()
        assert_true(execution.close())
        retire_installed_managed_run(run).unwrap()
        assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
        return
      }
      check_program_commit_validation(
        capture,
        definition,
        invocation,
        [result_definition],
        [artifact],
        [derivation],
        [ordering],
        [retention],
        [binding],
        manifest,
        receipt,
        recorded,
        request_contract,
        attempt,
        index,
      ).unwrap()
      let foreign_attempt = @publication.issue_publication_attempt(
        request_contract,
        definition,
        "foreign-attempt",
        "sha256:" + "9".repeat(64),
        None,
        "2026-10-30T00:00:00.000Z",
        65536,
        8192,
        64,
      ).unwrap()
      assert_true(
        check_program_commit_validation(
          capture,
          definition,
          invocation,
          [result_definition],
          [artifact],
          [derivation],
          [ordering],
          [retention],
          [binding],
          manifest,
          receipt,
          recorded,
          request_contract,
          foreign_attempt,
          index,
        )
        is Err(Commit(_)),
      )
      assert_true(capture.validation is None)
      let observed = prepare_program_commit_validation(
        capture,
        definition,
        invocation,
        [result_definition],
        [artifact],
        [derivation],
        [ordering],
        [retention],
        [binding],
        manifest,
        receipt,
        recorded,
        request_contract,
        attempt,
        index,
      ).unwrap()
      start_program_validation(observed, max_workspace=Some(10000)).unwrap()
      |> ignore
      let mut ready = false
      for _ in 0..<1000 {
        if advance_program_validation(observed, 16).unwrap().0 {
          ready = true
          break
        }
      }
      assert_true(ready)
      let checker = borrow_program_commit_validation(observed).unwrap()
      let view = checker.finish_view().unwrap()
      checker
      .begin_observed_commit(view, request_contract, attempt, index)
      .unwrap()
      let mut ready = false
      for _ in 0..<1000 {
        if checker.advance_observed_commit(view, 16).unwrap().0 {
          ready = true
          break
        }
      }
      assert_true(ready)
      assert_true(
        physical_equal(checker.finish_observed_commit(view).unwrap(), index),
      )
      checker.release_observed_commit(view).unwrap()
      checker.release_view(view).unwrap()
      cancel_program_validation(observed)
      assert_true(borrow_program_commit_validation(observed) is None)
      assert_true(checker.finish() is Err(_))
      // Equal immutable bytes do not replace the exact original observation.
      let copied_attempt = @publication.admit_publication_contract(
        "publication_attempt",
        @publication.publication_contract_json(attempt),
        65536,
        8192,
        64,
      ).unwrap()
      assert_true(!physical_equal(copied_attempt, attempt))
      assert_eq(
        @publication.publication_contract_identity(copied_attempt),
        @publication.publication_contract_identity(attempt),
      )
      let copied_observation = prepare_program_commit_validation(
        capture,
        definition,
        invocation,
        [result_definition],
        [artifact],
        [derivation],
        [ordering],
        [retention],
        [binding],
        manifest,
        receipt,
        recorded,
        request_contract,
        attempt,
        index,
      ).unwrap()
      start_program_validation(copied_observation, max_workspace=Some(10000)).unwrap()
      |> ignore
      while !advance_program_validation(copied_observation, 256).unwrap().0 {
        ()
      }
      let copied_checker = borrow_program_commit_validation(copied_observation).unwrap()
      let copied_view = copied_checker.finish_view().unwrap()
      copied_checker
      .begin_observed_commit(
        copied_view, request_contract, copied_attempt, index,
      )
      .unwrap()
      assert_true(
        !copied_checker.advance_observed_commit(copied_view, 1).unwrap().0,
      )
      assert_true(copied_checker.finish_observed_commit(copied_view) is Err(_))
      copied_checker.release_observed_commit(copied_view).unwrap()
      copied_checker.release_view(copied_view).unwrap()
      cancel_program_validation(copied_observation)
      assert_true(borrow_program_commit_validation(copied_observation) is None)
      // The caller's independent small workspace remains a real refusal.
      let tight = prepare_program_commit_validation(
        capture,
        definition,
        invocation,
        [result_definition],
        [artifact],
        [derivation],
        [ordering],
        [retention],
        [binding],
        manifest,
        receipt,
        recorded,
        request_contract,
        attempt,
        index,
      ).unwrap()
      start_program_validation(tight, max_workspace=Some(1)).unwrap() |> ignore
      assert_true(advance_program_validation(tight, 16) is Err(Commit(_)))
      cancel_program_validation(tight)
      assert_true(capture.validation is None)
    }
  }
  output.close()
  assert_true(execution.close())
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Native publication row indices use original quoted workspace independently of evidence entries" {
  native_publication_workspace_component(20000, true)
}

///|
test "same original 100000 completed output streams under its unchanged publication plan" {
  native_publication_workspace_component(100000, false)
}

///|
test "same original 100000 physical batches use the funded Run and preserve exact replay and cleanup" {
  native_publication_workspace_component(100000, false, batch=true)
}

///|
test "Native publication phase entry bounds refuse foreign preparation without changing limits" {
  let prepared = source_free_requirements_prepared()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = prepare_source_free_local_requirements(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let before = requirements.maximum_limits()
  assert_eq(
    requirements.publication_entry_limits(prepared),
    Some((10000, 10000)),
  )
  assert_true(
    requirements.publication_entry_limits(source_free_requirements_prepared())
    is None,
  )
  assert_eq(requirements.maximum_limits(), before)
}

///|
test "same original 100000 Result snapshot uses its funded continuation instead of metadata limits" {
  native_publication_workspace_component(100000, false, snapshot=true)
}

///|
extern "js" fn two_column_snapshot_program() -> String =
  #|() => JSON.stringify({version:'actql/0.1',id:'snapshot-scale',
  #| stages:[{id:'main',inputs:{},steps:[
  #|   {as:'a',values:{schema:{x:{type:'number',nullable:false},g:{type:'number',nullable:false}},
  #|     rows:Array.from({length:100},(_,i)=>({x:99-i,g:(99-i)%10}))}},
  #|   {as:'b',values:{schema:{y:{type:'number',nullable:false}},
  #|     rows:Array.from({length:1000},(_,i)=>({y:999-i}))}},
  #|   {as:'joined',from:'a',cross_join:{with:'b',select:{x:'left.x',y:'right.y',g:'left.g'}}}
  #| ],results:{answer0:{from:'joined',fields:['x','y']}}}],
  #| results:{answer0:{from:{stage:'main',result:'answer0'}}}})

///|
test "completed 100000 two-column Result enters its original snapshot under the existing capacity" {
  native_publication_workspace_component(
    100000,
    false,
    snapshot=true,
    program=Some(two_column_snapshot_program()),
  )
}

///|
test "original numeric publication snapshot capture and chain validation share exact compiled evidence" {
  native_publication_workspace_component(
    100000,
    false,
    snapshot=true,
    chain=true,
  )
}

///|
test "ordinary export refuses copied publication continuation before bridge construction" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    only_foreign=true,
  )
}

///|
test "sealed exports reject foreign live owners and occurrences with equal content" {
  native_publication_workspace_component(
    2,
    false,
    check_equal_output_owner=true,
  )
}

///|
test "second named bridge out of quote leaves no publication and retires the first bridge" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    second_bridge_refusal=true,
  )
}

///|
test "original expanded Text snapshot capture and commit validate under the same owner" {
  native_publication_workspace_component(
    512,
    false,
    snapshot=true,
    chain=true,
    expanded_text=true,
  )
}

///|
// Actual compiled/snapshot/capture/index fixtures above supply semantic originals.
// This independent Resource ledger exercises the Read-funding port, not a
// physical Native Read/Store acknowledgement or an extra business Run grant.
fn native_publication_read_funding_component(
  business : @resources.Ledger,
  capture : ClientProgramCapture,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  derivations : Array[@publication.PublicationContract],
  orderings : Array[@publication.PublicationContract],
  retentions : Array[@publication.PublicationContract],
  bindings : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  recorded : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  rows : Int32,
  mode : Int32,
) -> Unit raise {
  // Count the actual typed metadata occurrences independently. Captured rows
  // are deliberately excluded; the six owned list copies each contain one.
  let mut metadata_nodes = 0
  for
    contract in [
      definition,
      invocation,
      definitions[0],
      artifacts[0],
      derivations[0],
      orderings[0],
      retentions[0],
      bindings[0],
      manifest,
      receipt,
      request,
      attempt,
      index,
    ] {
    let (_, nodes, _) = @publication.publication_contract_wire_usage(contract).unwrap()
    metadata_nodes += nodes
  }
  assert_true(metadata_nodes > 6 && metadata_nodes != rows)
  // Cover every nominal contract occurrence in the explicit observer
  // workspace, including captured metadata. This structural allowance is
  // independent of the SAME Read's unchanged retained/execution budgets.
  let (_, captured_nodes, _) = @publication.publication_contract_wire_usage(
    recorded,
  ).unwrap()
  let visitor_workspace = @publication.publication_evidence_workspace(
    metadata_nodes + captured_nodes,
  )
  let old_quotes = (
    capture.publication.retained_quote,
    capture.publication.execution_quote,
    capture.validation_retained,
  )
  let limits = @resources.ledger_limits(business)
  let before_pressure = @resources.ledger_usage(business)
  let pressure = @resources.reserve_capacity(
    business,
    limits.retained_bytes -
    before_pressure.held_bytes -
    before_pressure.reserved_retention_bytes,
    limits.execution_bytes - before_pressure.reserved_execution_bytes,
  ).unwrap()
  let business_before = @resources.ledger_usage(business)
  assert_true(
    @resources.reserve_capacity(business, 1L, 0L) is Err(RetentionLimit),
  )
  assert_true(
    @resources.reserve_capacity(business, 0L, 1L) is Err(ExecutionLimit),
  )
  let read = @resources.create_ledger({
    ..limits,
    execution_bytes: if mode == 2 || mode == 8 {
      publication_projection_execution - 1L
    } else {
      limits.execution_bytes
    },
  }).unwrap()
  let reservation = @resources.reserve_capacity(read, 0L, 0L).unwrap()
  let retained = Ref(0L)
  let execution = Ref(0L)
  let phases : Array[Int32] = []
  let inventory_slots = Ref(-1)
  let inventory_arrays = Ref(-1)
  let plan_nodes = Ref(-1)
  let controller_before_scaffold = Ref(false)
  let controller : Ref[ClientProgramValidation?] = Ref(None)
  let read_current = Ref(true)
  let visited = Ref(0)
  let escaped : Ref[
    (
      @publication.PublicationCommitPreparation,
      @publication.PublicationCommitReadView,
    )?,
  ] = Ref(None)
  let fund = fn(demand : ClientProgramValidationReadDemand) {
    if !read_current.val {
      return Err(Owner(ForeignOriginal))
    }
    let phase = match demand.phase {
      Scaffold => 0
      Inventory => 1
      Plan => 2
      Fence => 3
    }
    phases.push(phase)
    if phase == 0 {
      controller_before_scaffold.val = capture.validation is Some(_)
    }
    let r = Int64::max(retained.val, demand.retained_bytes)
    let e = Int64::max(execution.val, demand.execution_bytes)
    match @resources.grow_capacity_reservation(read, reservation, r, e) {
      Err(issue) => return Err(Owner(Capacity(@resources.Resource(issue))))
      Ok(_) => ()
    }
    retained.val = r
    execution.val = e
    if phase == 1 {
      inventory_slots.val = demand.copied_slots
      inventory_arrays.val = demand.copied_arrays
      controller.val = capture.validation
      if mode == 3 {
        cancel_program_capture(capture)
      }
      if mode == 4 {
        definitions.push(definitions[0])
      }
    }
    if phase == 2 {
      plan_nodes.val = demand.metadata_nodes
    }
    Ok(())
  }
  let same_consumer_owner = Ref(false)
  let same_consumer_checker = Ref(false)
  let reentrant_consumer_refused = Ref(false)
  let consumer_view_count = Ref(0)
  let consumer_view_released = Ref(false)
  let checked = if mode >= 5 {
    let result = with_program_commit_validation_view_in_read(
      capture,
      definition,
      invocation,
      definitions,
      artifacts,
      derivations,
      orderings,
      retentions,
      bindings,
      manifest,
      receipt,
      recorded,
      request,
      attempt,
      index,
      visitor_workspace,
      if mode == 9 {
        1
      } else {
        16
      },
      if mode == 9 {
        1
      } else {
        1000
      },
      fund,
      fn(owner, checker) {
        visited.val += 1
        same_consumer_owner.val = capture.validation is Some(original) &&
          physical_equal(original, owner)
        same_consumer_checker.val = borrow_program_commit_validation(owner)
          is Some(original) &&
          physical_equal(original, checker)
        reentrant_consumer_refused.val = new_program_validation(capture, true)
          is Err(Owner(WrongPhase))
        let view = match checker.finish_view() {
          Ok(value) => value
          Err(_) => return Err("consumer-view-unavailable")
        }
        escaped.val = Some((checker, view))
        consumer_view_count.val = checker.view_count(view).unwrap_or(0)
        consumer_view_released.val = checker.release_view(view) is Ok(_)
        if mode == 6 || mode == 7 {
          read_current.val = false
        }
        if mode == 7 {
          Err("original-consumer-error")
        } else {
          Ok(17)
        }
      },
    )
    match mode {
      5 => {
        assert_true(result is Ok(Some(Ok(17))))
        assert_eq(visited.val, 1)
      }
      6 => {
        assert_true(result is Err(Owner(ForeignOriginal)))
        assert_eq(visited.val, 1)
      }
      7 => {
        assert_true(result is Ok(Some(Err("original-consumer-error"))))
        assert_eq(visited.val, 1)
      }
      8 => {
        assert_true(
          result is Err(Owner(Capacity(@resources.Resource(ExecutionLimit)))),
        )
        assert_eq(visited.val, 0)
      }
      9 => {
        assert_true(result is Ok(None))
        assert_eq(visited.val, 0)
      }
      _ => fail("unknown actual Read visitor case")
    }
    if visited.val > 0 {
      assert_true(same_consumer_owner.val)
      assert_true(same_consumer_checker.val)
      assert_true(reentrant_consumer_refused.val)
      assert_true(consumer_view_count.val > 0)
      assert_true(consumer_view_released.val)
    }
    if escaped.val is Some((checker, view)) {
      assert_true(checker.view_count(view) is Err(_))
    }
    match result {
      Err(issue) if mode == 8 => Err(issue)
      _ => Ok(())
    }
  } else {
    check_program_commit_validation_in_read(
      capture, definition, invocation, definitions, artifacts, derivations, orderings,
      retentions, bindings, manifest, receipt, recorded, request, attempt, index,
      fund,
    )
  }
  assert_false(controller_before_scaffold.val)
  assert_true(capture.validation is None)
  assert_eq(@resources.ledger_usage(business), business_before)
  assert_eq(
    (
      capture.publication.retained_quote,
      capture.publication.execution_quote,
      capture.validation_retained,
    ),
    old_quotes,
  )
  match mode {
    2 | 8 => {
      assert_true(
        checked is Err(Owner(Capacity(@resources.Resource(ExecutionLimit)))),
      )
      assert_eq(phases, [0])
      assert_eq(retained.val, 0L)
      assert_eq(execution.val, 0L)
      assert_true(controller.val is None)
    }
    3 => {
      assert_true(checked is Err(Owner(ForeignOriginal)))
      assert_eq(phases, [0, 1])
      assert_true(capture.issuer is None)
      let value = controller.val.unwrap()
      assert_true(value.closed && value.plan is None && value.commit is None)
    }
    4 => {
      assert_true(checked is Err(Owner(Policy)))
      assert_eq(phases, [0, 1])
      assert_eq(definitions.length(), 2)
      let value = controller.val.unwrap()
      assert_true(value.closed && value.plan is None && value.commit is None)
    }
    _ => {
      checked.unwrap()
      assert_true(phases.length() > 3)
      assert_eq([phases[0], phases[1], phases[2]], [0, 1, 2])
      for i in 3..<phases.length() {
        assert_eq(phases[i], 3)
      }
      assert_eq(plan_nodes.val, metadata_nodes)
      assert_true(retained.val > 0L && execution.val > 0L)
      let value = controller.val.unwrap()
      assert_true(value.closed && value.plan is None && value.commit is None)
    }
  }
  if mode != 2 && mode != 8 {
    assert_eq(inventory_slots.val, 6)
    assert_eq(inventory_arrays.val, 6)
  }
  let paid = @resources.ledger_usage(read)
  assert_eq(paid.reserved_retention_bytes, retained.val)
  assert_eq(paid.reserved_execution_bytes, execution.val)
  assert_eq(paid.attempts, 0)
  assert_eq(paid.transferred_bytes, 0L)
  @resources.settle_capacity(read, reservation).unwrap()
  assert_eq(@resources.ledger_usage(read).live_reservations, 0)
  assert_eq(@resources.ledger_usage(read).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(read).reserved_execution_bytes, 0L)
  @resources.settle_capacity(business, pressure).unwrap()
  assert_eq(
    @resources.ledger_usage(business).reserved_retention_bytes,
    before_pressure.reserved_retention_bytes,
  )
  assert_eq(
    @resources.ledger_usage(business).reserved_execution_bytes,
    before_pressure.reserved_execution_bytes,
  )
}

///|
test "original publication commit uses independent funded Read with no remaining business capacity" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=1,
  )
}

///|
test "publication Read funding refusal precedes controller and preserves original business reservation" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=2,
  )
}

///|
test "publication Read current cancellation and copied-array growth stop before plan construction" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=3,
  )
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=4,
  )
}

///|
test "expanded 512-row Text publication validates metadata on independent Read without business growth" {
  native_publication_workspace_component(
    512,
    false,
    snapshot=true,
    chain=true,
    expanded_text=true,
    read_validation=1,
  )
}

///|
test "publication Read visitor keeps same original loan through consumer then invalidates all views" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=5,
  )
}

///|
test "publication Read visitor refuses lost Read but preserves consumer primary and exact prefix" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=6,
  )
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=7,
  )
}

///|
test "publication Read visitor low execution and unfinished bounded validation never enter consumer" {
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=8,
  )
  native_publication_workspace_component(
    2,
    false,
    snapshot=true,
    chain=true,
    read_validation=9,
  )
}
