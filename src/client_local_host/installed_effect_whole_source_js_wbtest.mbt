///|
// Actual checked Effect, two complete Direct Source inputs in one task, the
// existing admitted managed parent, two RowRuns and the same physical host.
#cfg(target="js")
test "Effect whole inputs keep distinct Source slots and execute their original same-stage task" {
  let plan = effect_operation_source_plan_fixture(whole_inputs=true)
  assert_eq(plan.captures.length(), 0)
  assert_eq(plan.whole_sources.length(), 2)
  assert_eq(@strategy.graph_captured_prefix(plan.graph), 0)
  let coordinates = plan.direct_occurrences.unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(coordinates, 0),
    Some((0, 0, 0)),
  )
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(coordinates, 1),
    Some((0, 1, 0)),
  )
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  for occurrence in 0..<plan.whole_sources.length() {
    assert_true(
      installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      )
      is Err(ForeignOriginal),
    )
  }
  let initial_ledger = installed_effect_source_acquisition_ledger(
    owner,
    plan.prepared,
    plan.request,
  ).unwrap()
  assert_true(physical_equal(initial_ledger, ledger))
  let sibling = @resources.reserve_capacity(ledger, 0L, 1L).unwrap()
  let sources = []
  let reads = []
  let rows = []
  for occurrence in 0..<2 {
    let (declaration, source) = plan.whole_sources[occurrence].unwrap()
    assert_true(source.provider is None)
    assert_eq(
      installed_effect_managed_source_input_kind(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      ).unwrap(),
      WholeSourceInput,
    )
    let (read, original, acquisition, selected) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      occurrence,
    ).unwrap()
    assert_true(physical_equal(selected, source))
    assert_true(physical_equal(original, source.original))
    assert_true(read.requirement is None && read.acquisition is None)
    assert_true(
      begin_installed_effect_managed_whole_source_read(
        owner,
        plan.prepared,
        plan.request,
        declaration,
        occurrence,
      )
      is Err(AlreadyBound),
    )
    let run = match
      start_installed_whole_source_read_rows(
        read,
        acquisition,
        "effect-whole-" + occurrence.to_string(),
        _ => true,
        1024L,
        2048L,
      ) {
      Ok(value) => value
      Err(Acquisition(Physical(issue))) =>
        fail("WholeSource physical admission: " + @debug.to_string(issue))
      Err(Acquisition(_)) => fail("WholeSource row admission")
      Err(_) => fail("WholeSource managed read")
    }
    @row_source_host.begin_row_run_with_page_limits(
      run,
      { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
      3,
    ).unwrap()
    let body = @utf8.encode("[{\"id\":3}]")
    let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
    @row_source_host.accept_charged_row_run_page(run, charge, body).unwrap()
    |> ignore
    @row_source_host.finish_row_run(run).unwrap()
    @row_source_host.begin_row_capture(run).unwrap()
    let mut complete = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(run, 256).unwrap().0 {
        complete = true
        break
      }
    }
    assert_true(complete)
    let capture = @row_source_host.capture_row_run(run).unwrap()
    let actual = @row_source_host.row_capture_source(capture).unwrap()
    assert_true(
      @query.captured_source_matches_input_acquisition(actual, original),
    )
    if occurrence == 0 {
      assert_true(owner.reads[1] is None)
      let run_ledger = installed_effect_source_acquisition_ledger(
        owner,
        plan.prepared,
        plan.request,
      ).unwrap()
      assert_true(physical_equal(run_ledger, ledger))
      let source_ledger = installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        0,
      ).unwrap()
      assert_true(physical_equal(source_ledger, ledger))
      assert_true(
        installed_effect_received_source_ledger(
          owner,
          plan.prepared,
          plan.request,
          1,
        )
        is Err(ForeignOriginal),
      )
      let limits = original_keyed_content_workspace().export_limits
      let identity = @query.identify_captured_source_relation(
        actual,
        3,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        limits.max_batch_bytes,
      ).unwrap()
      let logical = @publication_host.issue_captured_whole_source_input_logical(
        plan.graph,
        actual,
        identity,
        original,
        task=0,
      ).unwrap()
      let started = "2026-10-10T00:00:00.000Z"
      let completed = "2026-10-10T00:00:01.000Z"
      let evidence = @row_source_host.issue_row_input_source_evidence(
        acquisition,
        capture,
        identity,
        logical,
        @publication_host.client_request_authority_scope_cid(plan.request),
        @row_source_host.row_input_acquisition_facts(acquisition).source_data_policy_cid,
        completed,
      ).unwrap()
      let scratch = @resources.reserve_capacity(source_ledger, 0L, 0L).unwrap()
      let mut peak = 0L
      let wire = capture_client_whole_source_snapshot(
        actual,
        source,
        "first-checked-Effect-Source",
        evidence,
        logical,
        started,
        completed,
        bytes => {
          let next = if bytes > peak { bytes } else { peak }
          if @resources.grow_capacity_reservation(
              source_ledger, scratch, 0L, next,
            )
            is Ok(_) {
            peak = next
            true
          } else {
            false
          }
        },
      ).unwrap()
      assert_true(peak > 0L)
      let saved = read_client_whole_source_snapshot(
        wire,
        source,
        "first-checked-Effect-Source",
        (_, _, _) => Ok(()),
      ).unwrap()
      assert_eq(saved.rows, ["{\"id\":3}"])
      assert_eq(
        saved.source_evidence,
        @publication.run_evidence_value_json(evidence),
      )
      assert_true(owner.reads[1] is None)
      @resources.settle_capacity(source_ledger, scratch).unwrap()
    }
    sources.push(actual)
    reads.push(read)
    rows.push(capture)
  }
  for occurrence in 0..<plan.whole_sources.length() {
    let source_ledger = installed_effect_received_source_ledger(
      owner,
      plan.prepared,
      plan.request,
      occurrence,
    ).unwrap()
    assert_true(physical_equal(source_ledger, ledger))
  }
  let (compilation, allowed, definition, bound) = effect_publication_binding_materials(
    plan.prepared,
  )
  assert_true(
    open_installed_effect_managed_host(owner, bound, [sources[1], sources[0]])
    is Err(ForeignOriginal),
  )
  let (host, captured, _) = open_installed_effect_managed_host(
      owner, bound, sources,
    )
    .unwrap()
    .unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  let first_read = @query.captured_source_original_input_read(sources[0]).unwrap()
  let fresh_read = @query.captured_source_original_input_read(sources[0]).unwrap()
  assert_false(physical_equal(first_read, fresh_read))
  assert_true(
    @execution.supplied_relation_read_same_binding(first_read, fresh_read),
  )
  assert_true(
    @strategy.captured_source_input_original_matches(dag, 0, 0, sources[0]),
  )
  assert_true(
    @strategy.captured_source_input_original_matches(dag, 0, 1, sources[1]),
  )
  assert_false(
    @strategy.captured_source_input_original_matches(dag, 0, 0, sources[1]),
  )
  assert_false(
    @strategy.captured_source_input_original_matches(dag, 0, 1, sources[0]),
  )
  assert_false(
    @strategy.captured_source_input_original_matches(dag, 1, 0, sources[0]),
  )
  assert_false(
    @strategy.captured_source_input_original_matches(dag, 0, 2, sources[0]),
  )
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_false(
    @strategy.captured_source_input_original_matches(
      dag,
      0,
      0,
      sources[0],
      after_completion=true,
    ),
  )
  assert_eq(@strategy.next_captured_task(dag), Some(0))
  let pending = @strategy.captured_supplied_task_input(dag, 0).unwrap()
  assert_true(@execution.supplied_relation_read_available(pending))
  for capture in rows {
    @row_source_host.check_row_input_compute_binding(capture, dag, 0).unwrap()
  }
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ).unwrap()
  let operations : Array[@local_driver.LocalManagedDispatchOperations[Int32]] = []
  let output_live = Ref(true)
  let stop_on_output_check = Ref(false)
  let output_current = () => {
    if stop_on_output_check.val {
      stop_on_output_check.val = false
      @strategy.stop_captured_dag(dag)
    }
    output_live.val
  }
  let mut available : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = [
    @local_driver.local_managed_supplied_relation_input(),
    @local_driver.local_managed_supplied_relation_input(),
  ]
  for task in 0..<2 {
    let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        available,
        @execution.process_managed_obligations(
          @strategy.graph_task_owner(plan.graph, task).unwrap(),
        ),
        0L,
      )
      .unwrap()
      .unwrap()
    @strategy.select_captured_managed_registration(
      dag,
      task,
      @local_driver.local_dispatch_registration(installed),
    ).unwrap()
    let original = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
    if task == 0 {
      assert_true(original.inputs.is_empty())
    }
    for transfer in original.inputs {
      (transfer.append)((operations[task - 1].output_row)(0).unwrap()).unwrap()
      (transfer.finish)().unwrap()
    }
    match (original.execute)() {
      Ok(_) => ()
      Err(Configuration(InputUnavailable)) =>
        fail("Whole Source Compute input unavailable")
      Err(Configuration(ComputeUnsupported)) =>
        fail("Whole Source Compute unsupported")
      Err(Configuration(Execution(InputOwnership))) =>
        fail("Whole Source sequence input ownership")
      Err(Configuration(Execution(InputSet))) =>
        fail("Whole Source sequence input set")
      Err(Configuration(Execution(InputLimit))) =>
        fail("Whole Source sequence input limit")
      Err(Configuration(Execution(MixedExecutionConfiguration))) =>
        fail("Whole Source sequence mixed configuration")
      Err(Configuration(Execution(_))) => fail("Whole Source sequence other")
      Err(Configuration(_)) => fail("Whole Source Compute configuration")
      Err(Execution(Physical(issue))) =>
        fail("Whole Source Compute physical: " + @debug.to_string(issue))
      Err(_) => fail("Whole Source Compute other")
    }
    (original.prepare_finalization)(
      task,
      original.storage_bytes,
      output_current,
    ).unwrap()
    let mut finalized = false
    for _ in 0..<10000 {
      if (original.advance_finalization)(256).unwrap().complete {
        finalized = true
        break
      }
    }
    assert_true(finalized)
    let _ = (original.settle)().unwrap()
    let completed = (original.complete)(
      task,
      original.storage_bytes,
      output_current,
    ).unwrap()
    assert_eq(@execution.managed_completed_output_row_count(completed), 1)
    assert_eq((original.output_row)(0).unwrap(), "{\"id\":3}")
    if task == 0 {
      // This actual Local completion has a managed slot, not a Cells view.
      let target = @lower.preparation_output_target(
        @lower.bound_preparation(
          @strategy.graph_task_owner(plan.graph, 0).unwrap(),
        ),
      ).unwrap()
      assert_true(@strategy.captured_task_output(dag, 0, target) is None)
      // A downstream Result must prove the committed input while its
      // task-local execution read stays closed.
      assert_false(@execution.supplied_relation_read_available(pending))
      let matches = (port, supplied, current) => {
        @strategy.captured_effect_completed_input_matches(
          captured,
          0,
          port,
          supplied,
          custody_current=current,
        )
      }
      let retained = () => {
        @strategy.source_input_dag_retains_completed_read_at(dag, first_read, 0)
      }
      assert_true(matches(0, pending, retained))
      assert_false(matches(1, pending, retained))
      assert_false(
        matches(0, pending, () => {
          @execution.supplied_relation_read_available(pending)
        }),
      )
      assert_false(@execution.supplied_relation_read_available(pending))
      for source in sources {
        let read = @query.captured_source_original_input_read(source).unwrap()
        assert_true(
          @strategy.source_input_dag_retains_completed_read_at(dag, read, 0),
        )
        let receiver = @execution.supplied_relation_read_receiver(read)
        let input_index = @execution.supplied_relation_read_input_index(read)
        // Equal fresh row admission is no Source/custody substitute.
        let equal_rows = @execution.capture_input(
          receiver,
          input_index,
          [funded_value_cursor("{\"id\":3}")],
          max_rows=1,
          {
            max_nodes: 100,
            max_depth: 20,
            max_text_bytes: 100,
            max_work: 1000,
          },
        ).unwrap()
        let foreign = @execution.prepare_supplied_relation_read(
          receiver,
          input_index,
          equal_rows,
          () => true,
        ).unwrap()
        assert_true(
          @execution.supplied_relation_read_cell(read, 0, 0)
          is Some(@admitted.Number(3.0)),
        )
        assert_true(
          @execution.supplied_relation_read_cell(foreign, 0, 0)
          is Some(@admitted.Number(3.0)),
        )
        assert_false(
          @execution.supplied_relation_read_same_binding(read, foreign),
        )
        assert_false(
          @strategy.source_input_dag_retains_completed_read_at(dag, foreign, 0),
        )
        assert_false(matches(input_index, foreign, retained))
        let retired = @execution.restrict_supplied_relation_read(read, () => {
          false
        })
        assert_false(
          @strategy.source_input_dag_retains_completed_read_at(dag, retired, 0),
        )
      }
    }
    operations.push(original)
    available = [@local_driver.local_managed_relation_output(completed)]
  }
  assert_true(@strategy.captured_task_completed(dag, 0))
  assert_true(@strategy.captured_task_completed(dag, 1))
  assert_false(
    @strategy.captured_source_input_original_matches(dag, 0, 0, sources[0]),
  )
  let source_read = @query.captured_source_original_input_read(sources[0]).unwrap()
  assert_false(
    @strategy.source_input_dag_retains_completed_read_at(dag, source_read, 1),
  )
  // A downstream consumer can release the completed producer view while the
  // original Source owner still holds its admitted input for publication.
  output_live.val = false
  assert_false(
    @strategy.source_input_dag_retains_completed_read_at(dag, source_read, 0),
  )
  assert_true(
    @strategy.captured_source_input_original_matches(
      dag,
      0,
      0,
      sources[0],
      after_completion=true,
    ),
  )
  assert_false(
    @strategy.captured_source_input_original_matches(
      dag,
      0,
      0,
      sources[1],
      after_completion=true,
    ),
  )
  output_live.val = true
  let limits = original_keyed_content_workspace().export_limits
  let authority = @publication_host.client_request_authority_scope_cid(
    plan.request,
  )
  let policy = @publication_host.prepared_client_effect_publication_data_policy_cid(
    plan.prepared,
  ).unwrap()
  let started = "2026-11-15T00:00:00.000Z"
  let completed = "2026-11-15T00:00:01.000Z"
  let identities = []
  let logicals = []
  let observations = []
  for slot, source in sources {
    let (_, original) = plan.whole_sources[slot].unwrap()
    let (_, _, task) = @publication_host.client_direct_acquisition_occurrence_at(
      coordinates, slot,
    ).unwrap()
    let identity = @query.identify_captured_source_relation(
      source,
      3,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    ).unwrap()
    let logical = @publication_host.issue_captured_whole_source_input_logical(
      plan.graph,
      source,
      identity,
      original.original,
      task~,
    ).unwrap()
    let facts = @row_source_host.row_input_acquisition_facts(
      original.acquisition,
    )
    observations.push(
      @row_source_host.issue_row_input_source_evidence(
        original.acquisition,
        rows[slot],
        identity,
        logical,
        authority,
        facts.source_data_policy_cid,
        completed,
      ).unwrap(),
    )
    identities.push(identity)
    logicals.push(logical)
  }
  retain_installed_effect_operation_controls_before_construction(
    owner,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  |> ignore
  let before = @resources.ledger_usage(ledger)
  let census = installed_effect_dependency_fixed_capacity(
    sources.length(),
    0,
    64,
  ).unwrap()
  let construction = installed_effect_dependency_construction_capacity(
    sources.length(),
    0,
    64,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_execution_bytes(construction),
    @execution.execution_capacity_execution_bytes(census),
  )
  let available = @resources.ledger_limits(ledger).retained_bytes -
    before.held_bytes -
    before.reserved_retention_bytes
  let issue = () => {
    issue_installed_effect_direct_sources_invocation(
      owner,
      plan.prepared,
      plan.request,
      plan,
      bound,
      captured,
      compilation,
      @publication_host.client_effect_allowed_run_admission(allowed),
      definition,
      sources,
      identities,
      observations,
      logicals,
      authority,
      policy,
      started,
      completed,
      1000000,
      100000,
      64,
      retained_source_metadata=0L,
    )
  }
  let binding = installed_effect_publication_binding_capacity()
  let retained = @execution.execution_capacity_retained_bytes(construction) +
    @execution.execution_capacity_retained_bytes(binding)
  let execution = @execution.execution_capacity_execution_bytes(census) +
    @execution.execution_capacity_execution_bytes(binding)
  let available_execution = @resources.ledger_limits(ledger).execution_bytes -
    before.reserved_execution_bytes
  for
    (r, e, rejection) in [
      (available - retained + 1L, 0L, @resources.RetentionLimit),
      (0L, available_execution - execution + 1L, @resources.ExecutionLimit),
    ] {
    let occupied = @resources.reserve_capacity(ledger, r, e).unwrap()
    guard issue() is Err(Installed(Ledger(reason))) && reason == rejection else {
      fail("publication must refuse before binding the original")
    }
    assert_true(owner.publication_definition is None)
    assert_true(owner.publication_invocation is None)
    @resources.settle_capacity(ledger, occupied).unwrap()
    let restored = @resources.ledger_usage(ledger)
    assert_eq(
      restored.reserved_retention_bytes,
      before.reserved_retention_bytes,
    )
    assert_eq(
      restored.reserved_execution_bytes,
      before.reserved_execution_bytes,
    )
    assert_eq(restored.live_reservations, before.live_reservations)
  }
  let publication = issue()
  let after = @resources.ledger_usage(ledger)
  assert_eq(
    after.reserved_retention_bytes - before.reserved_retention_bytes,
    retained,
  )
  assert_eq(
    after.reserved_execution_bytes - before.reserved_execution_bytes,
    execution,
  )
  assert_true(physical_equal(owner.publication_definition.unwrap(), definition))
  let issued = match publication {
    Ok(value) => value
    Err(ForeignOriginal) =>
      fail("released receiving read rejected the retained Whole original")
    Err(PublicationInvocation(issue)) =>
      fail("Whole Source publication: " + @debug.to_string(issue))
    Err(_) => fail("Whole Source invocation")
  }
  assert_true(
    physical_equal(
      owner.publication_invocation.unwrap(),
      @publication_host.client_effect_direct_sources_publication_invocation(
        issued,
      ),
    ),
  )
  let observation = @publication_host.client_effect_direct_sources_publication_observation(
    issued,
  )
  let observation_json = @publication.run_evidence_value_json(observation)
  for original in observations {
    assert_true(
      observation_json.contains(
        @publication.run_evidence_value_identity(original),
      ),
    )
  }
  // Availability may synchronously stop this exact Run. The original slot
  // cannot remain custody-current after that callback, even if it returns true.
  stop_on_output_check.val = true
  assert_false(
    @strategy.source_input_dag_retains_completed_read_at(dag, source_read, 0),
  )
  assert_false(stop_on_output_check.val)
  assert_false(
    @strategy.captured_effect_completed_input_matches(captured, 0, 0, pending, custody_current=() => {
      abort("a stopped Run must not consult Source custody")
    }),
  )
  assert_false(
    @strategy.captured_source_input_original_matches(
      dag,
      0,
      0,
      sources[0],
      after_completion=true,
    ),
  )
  output_live.val = false
  for original in operations {
    (original.close)()
  }
  let mut retired = false
  for _ in 0..<10000 {
    for original in operations {
      (original.cleanup_refresh)() |> ignore
    }
    if retire_installed_effect_captured_consumers(owner).unwrap() {
      retired = true
      break
    }
  }
  assert_true(retired)
  for read in reads {
    retire_installed_source_read(read).unwrap()
  }
  for occurrence in 0..<plan.whole_sources.length() {
    assert_true(
      installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      )
      is Err(ForeignOriginal),
    )
  }
  @resources.settle_capacity(ledger, sibling).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
#cfg(target="js")
async test "a local Effect root keeps a later Whole Source on its original task and port" {
  let captured_stage =
    #|{"id":"acquire","inputs":{"remote":{"connector":"operation-source","resource":"r"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}}
  let local_stage =
    #|{"id":"acquire","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":4}]},"as":"generated"}],"results":{"rows":{"from":"generated","fields":["id"]}}}
  let plan = effect_operation_source_plan_fixture(
    additional_source=true,
    installed_rows=true,
    whole_source_count=1,
    document_for=Some(document => {
      document.replace(old=captured_stage, new=local_stage)
    }),
  )
  assert_true(plan.graph.source_free_root_value())
  assert_false(@strategy.graph_source_free_inputs_complete(plan.graph))
  assert_eq(@strategy.graph_captured_prefix(plan.graph), 0)
  assert_eq(plan.whole_sources.length(), 1)
  assert_eq(
    @publication_host.client_direct_acquisition_binding_at(
      plan.direct_occurrences.unwrap(),
      0,
    ),
    Some(@publication_host.SupplyPort(1, 0)),
  )
  for permit_first_task in [false, true] {
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (_, _, _, bound) = effect_publication_binding_materials(plan.prepared)
    let (host, captured, _) = open_installed_effect_managed_host(owner, bound, [])
      .unwrap()
      .unwrap()
    let dag = @strategy.captured_effect_run_dag(captured)
    let (declaration, original) = plan.whole_sources[0].unwrap()
    let held = Ref(None)
    let received = []
    let scope = open_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      10000,
      () => true,
      receive_input=(task, acquisition, decision, _) => {
        guard task == 1 &&
          decision.direct_read_index() == Some(0) &&
          @strategy.captured_task_completed(dag, 0) &&
          held.val is None else {
          return Err(UnsupportedGraph)
        }
        received.push(task)
        guard begin_installed_effect_original_source_read(
            owner,
            plan.prepared,
            plan.request,
            declaration,
            0,
            (1, 0, 1),
          )
          is Ok(OriginalWholeRead(read, selected, original_input, material)) &&
          physical_equal(original.original, selected) &&
          physical_equal(material, original) else {
          return Err(UnsupportedGraph)
        }
        let row_run = start_installed_whole_source_read_rows(
          read,
          original_input,
          "effect-whole-after-local",
          _ => true,
          1024L,
          2048L,
        ).unwrap()
        @row_source_host.begin_row_run_with_page_limits(
          row_run,
          { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
          3,
        ).unwrap()
        let page = @utf8.encode("[{\"id\":3}]")
        let charge = @row_source_host.charge_row_run_page(row_run, page).unwrap()
        @row_source_host.accept_charged_row_run_page(row_run, charge, page).unwrap()
        |> ignore
        @row_source_host.finish_row_run(row_run).unwrap()
        @row_source_host.begin_row_capture(row_run).unwrap()
        let complete = for _ in 0..<10000 {
          if @row_source_host.advance_row_capture(row_run, 256).unwrap().0 {
            break true
          }
        } nobreak {
          false
        }
        guard complete &&
          @row_source_host.capture_row_run(row_run) is Ok(capture) &&
          @row_source_host.row_capture_source(capture) is Ok(source) &&
          @query.captured_source_original_input_read(source) is Some(supplied) else {
          return Err(UnsupportedGraph)
        }
        held.val = Some((read, supplied))
        guard @strategy.complete_planned_captured_source(
            dag,
            task,
            acquisition,
            source,
            order_residual=None,
          )
          is Ok(_) &&
          @strategy.source_input_dag_matches_read_at(dag, supplied, 1) &&
          !@strategy.source_input_dag_matches_read_at(dag, supplied, 0) &&
          @strategy.captured_source_input_original_matches(dag, 1, 0, source) &&
          !@strategy.captured_source_input_original_matches(dag, 1, 1, source) &&
          @row_source_host.check_row_input_compute_binding(capture, dag, 1)
          is Ok(_) else {
          return Err(UnsupportedGraph)
        }
        Ok(())
      },
    ).unwrap()
    assert_eq(@strategy.next_captured_task(dag), Some(0))
    assert_true(received.is_empty())
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = task => {
      if task == 0 && !permit_first_task {
        Err(())
      } else {
        Ok(())
      }
    }
    let execution = drive_scheduled_local_tasks(scope, authorize, () => 0.0, () => {
      true
    })
    if permit_first_task {
      let (finished, _) = execution.unwrap()
      assert_eq(received, [1])
      assert_true(@strategy.captured_task_completed(dag, 1))
      assert_true(finished.close())
      let (read, supplied) = held.val.unwrap()
      assert_false(@strategy.source_input_dag_matches_read_at(dag, supplied, 1))
      retire_installed_source_read(read).unwrap()
    } else {
      assert_true(execution is Err((_, Some(_))))
      assert_true(received.is_empty())
      assert_true(held.val is None)
    }
    assert_true(retire_installed_effect_captured_consumers(owner).unwrap())
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "Effect whole read fences reentrant retirement without replacing its sibling input" {
  let plan = effect_operation_source_plan_fixture(whole_inputs=true)
  let selected_owner : Ref[ClientInstalledManagedRun?] = Ref(None)
  let retire_current = Ref(false)
  let retired = Ref(false)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => {
      if retire_current.val &&
        selected_owner.val is Some(owner) &&
        owner.reads[0] is Some(read) {
        retire_installed_source_read(read).unwrap()
        retired.val = true
      }
    },
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  selected_owner.val = Some(owner)
  let declaration = plan.whole_sources[0].unwrap().0
  let (sibling, _, _, _) = begin_installed_effect_managed_whole_source_read(
    owner,
    plan.prepared,
    plan.request,
    declaration,
    1,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  retire_current.val = true
  assert_true(
    begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    )
    is Err(ForeignOriginal),
  )
  retire_current.val = false
  assert_true(retired.val)
  assert_true(
    sibling.ledger is Some(original) && physical_equal(original, ledger),
  )
  assert_true(
    sibling.whole_input is Some(original) &&
    physical_equal(original, plan.whole_sources[1].unwrap().1),
  )
  assert_true(
    owner.reads[1] is Some(original) && physical_equal(original, sibling),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(
    begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    )
    is Err(AlreadyBound),
  )
  retire_installed_source_read(sibling).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
#cfg(target="js")
test "Effect whole input consumes the installed row and page policy without an extra clamp" {
  let policy = installed_row_input_policy(128, 2097152, 10000, 32, 128)
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    whole_policy=Some(policy),
  )
  let declaration = plan.whole_sources[0].unwrap().0
  for over_rows in [false, true] {
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (read, _, acquisition, _) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    ).unwrap()
    assert_eq(@row_source_host.row_input_acquisition_max_rows(acquisition), 128)
    let run = start_installed_whole_source_read_rows(
      read,
      acquisition,
      "configured-whole-policy",
      _ => true,
      2097152L,
      2097152L,
    ).unwrap()
    assert_true(
      @row_source_host.begin_row_run_with_page_limits(run, policy.page, 129)
      is Err(Source(InvalidPage)),
    )
    assert_true(
      @row_source_host.begin_row_run_with_page_limits(
        run,
        { ..policy.page, max_bytes: 2097153, },
        128,
      )
      is Err(Source(InvalidPage)),
    )
    @row_source_host.begin_row_run_with_page_limits(run, policy.page, 128).unwrap()
    let count = if over_rows { 129 } else { 128 }
    let body = @utf8.encode(
      "[" +
      Array::makei(count, index => "{\"id\":" + (index + 1).to_string() + "}").join(
        ",",
      ) +
      "]",
    )
    let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
    let received = @row_source_host.accept_charged_row_run_page(
      run, charge, body,
    )
    if over_rows {
      assert_true(received is Err(_))
      assert_true(@row_source_host.capture_row_run(run) is Err(_))
    } else {
      assert_eq(received.unwrap(), 128)
      @row_source_host.finish_row_run(run).unwrap()
      @row_source_host.begin_row_capture(run).unwrap()
      let mut complete = false
      for _ in 0..<10000 {
        if @row_source_host.advance_row_capture(run, 256).unwrap().0 {
          complete = true
          break
        }
      }
      assert_true(complete)
      let source = @row_source_host.row_capture_source(
        @row_source_host.capture_row_run(run).unwrap(),
      ).unwrap()
      assert_eq(@query.captured_source_row_count(source), Some(128))
    }
    let mut retired = false
    for _ in 0..<10000 {
      match retire_installed_source_read(read) {
        Ok(_) => {
          retired = true
          break
        }
        Err(CleanupPending) => ()
        Err(_) => fail("configured original Source cleanup failed")
      }
    }
    assert_true(retired)
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
test "Effect whole input refuses an absent installed policy rather than selecting defaults" {
  let plan = effect_operation_source_plan_fixture(whole_inputs=true)
  let declaration = plan.whole_sources[0].unwrap().0
  let input = prepare_installed_effect_row_source_input(
    declaration,
    NoRowCapacity,
  ).unwrap()
  assert_true(
    prepare_installed_effect_managed_source_plan(
      plan.prepared,
      plan.request,
      [input, input],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      plan.transport_bytes,
      plan.transport_execution_bytes,
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
      plan.operations,
      provider_factory=_ => [],
    )
    is Err(Unsupported),
  )
}

///|
test "Source and Compute attempt inventory refuses checked Int overflow" {
  assert_eq(installed_source_compute_count(2147483645, 2), Some(2147483647))
  assert_eq(installed_source_compute_count(2147483646, 2), None)
  assert_eq(installed_source_compute_count(2147483647, 1), None)
  assert_eq(installed_source_compute_count(-1, 1), None)
  assert_eq(installed_source_compute_count(1, -1), None)
}

///|
// Actual checked Effect, two complete Direct Source inputs in one task, the
// existing admitted managed parent, two RowRuns and the same physical host.
#cfg(target="js")
async fn retained_effect_whole_source_export_control(
  export_results~ : Bool = false,
  export_public~ : Bool = false,
  verify_provenance~ : Bool = false,
) -> Unit {
  let plan = effect_operation_source_plan_fixture(whole_inputs=true)
  assert_eq(plan.captures.length(), 0)
  assert_eq(plan.whole_sources.length(), 2)
  assert_eq(@strategy.graph_captured_prefix(plan.graph), 0)
  let coordinates = plan.direct_occurrences.unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(coordinates, 0),
    Some((0, 0, 0)),
  )
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(coordinates, 1),
    Some((0, 1, 0)),
  )
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  for occurrence in 0..<plan.whole_sources.length() {
    assert_true(
      installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      )
      is Err(ForeignOriginal),
    )
  }
  let sibling = @resources.reserve_capacity(ledger, 0L, 1L).unwrap()
  let sources = []
  let identities : Array[@query.CapturedSourceRelationIdentity] = []
  let original_reads : Array[@execution.SuppliedRelationRead] = []
  let reads = []
  let rows = []
  for occurrence in 0..<2 {
    let (declaration, source) = plan.whole_sources[occurrence].unwrap()
    assert_true(source.provider is None)
    assert_eq(
      installed_effect_managed_source_input_kind(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      ).unwrap(),
      WholeSourceInput,
    )
    let (read, original, acquisition, selected) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      occurrence,
    ).unwrap()
    assert_true(physical_equal(selected, source))
    assert_true(physical_equal(original, source.original))
    assert_true(read.requirement is None && read.acquisition is None)
    assert_true(
      begin_installed_effect_managed_whole_source_read(
        owner,
        plan.prepared,
        plan.request,
        declaration,
        occurrence,
      )
      is Err(AlreadyBound),
    )
    let run = match
      start_installed_whole_source_read_rows(
        read,
        acquisition,
        "effect-whole-" + occurrence.to_string(),
        _ => true,
        1024L,
        2048L,
      ) {
      Ok(value) => value
      Err(Acquisition(Physical(issue))) =>
        fail("WholeSource physical admission: " + @debug.to_string(issue))
      Err(Acquisition(_)) => fail("WholeSource row admission")
      Err(_) => fail("WholeSource managed read")
    }
    @row_source_host.begin_row_run_with_page_limits(
      run,
      { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
      3,
    ).unwrap()
    let body = @utf8.encode("[{\"id\":3}]")
    let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
    @row_source_host.accept_charged_row_run_page(run, charge, body).unwrap()
    |> ignore
    @row_source_host.finish_row_run(run).unwrap()
    @row_source_host.begin_row_capture(run).unwrap()
    let mut complete = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(run, 256).unwrap().0 {
        complete = true
        break
      }
    }
    assert_true(complete)
    let capture = @row_source_host.capture_row_run(run).unwrap()
    let actual = @row_source_host.row_capture_source(capture).unwrap()
    assert_true(
      @query.captured_source_matches_input_acquisition(actual, original),
    )
    if verify_provenance {
      let original = @query.identify_captured_source_relation(
        actual,
        3,
        {
          max_nodes: 1000,
          max_depth: 20,
          max_text_bytes: 10000,
          max_work: 10000,
        },
        {
          max_columns: 10,
          max_order_work: 10000,
          max_bytes: 10000,
          max_nodes: 1000,
          max_depth: 20,
        },
        {
          max_columns: 10,
          max_order_work: 10000,
          max_bytes: 10000,
          max_nodes: 1000,
          max_depth: 20,
        },
        { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
        128,
      ).unwrap()
      identities.push(original)
      original_reads.push(
        @query.captured_source_original_input_read(actual).unwrap(),
      )
    }
    sources.push(actual)
    reads.push(read)
    rows.push(capture)
  }
  for occurrence in 0..<plan.whole_sources.length() {
    let source_ledger = installed_effect_received_source_ledger(
      owner,
      plan.prepared,
      plan.request,
      occurrence,
    ).unwrap()
    assert_true(physical_equal(source_ledger, ledger))
  }
  let bound = effect_parent_bound_run(plan.prepared)
  assert_true(
    open_installed_effect_managed_host(owner, bound, [sources[1], sources[0]])
    is Err(ForeignOriginal),
  )
  let admitted_sources = if verify_provenance { [] } else { sources }
  let (host, captured, _) = open_installed_effect_managed_host(
      owner, bound, admitted_sources,
    )
    .unwrap()
    .unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_eq(@strategy.next_captured_task(dag), Some(0))
  if !verify_provenance {
    for capture in rows {
      @row_source_host.check_row_input_compute_binding(capture, dag, 0).unwrap()
    }
  }
  let received = []
  let scope = open_retained_effect_local_tasks_guarded(
    host,
    captured,
    256,
    10000,
    () => true,
    receive_input=(task, acquisition, decision, _) => {
      guard task == 0 && decision.direct_read_index() is Some(slot) else {
        return Err(UnsupportedGraph)
      }
      received.push(slot)
      @strategy.complete_planned_captured_source(
        dag,
        task,
        acquisition,
        sources[slot],
        order_residual=None,
      )
      .map_err(_ => UnsupportedGraph)
      .bind(_ => {
        @row_source_host.check_row_input_compute_binding(rows[slot], dag, task).map_err(_ => {
            UnsupportedGraph
          },
        )
      })
    },
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let (execution, _) = drive_scheduled_local_tasks(
    scope,
    authorize,
    () => 0.0,
    () => true,
  ).unwrap()
  assert_eq(received, if verify_provenance { [0, 1] } else { [] })
  assert_true(@strategy.captured_task_completed(dag, 0))
  assert_true(@strategy.captured_task_completed(dag, 1))
  assert_true(@strategy.next_captured_task(dag) is None)
  assert_eq(execution.rows().unwrap(), ["{\"id\":3}"])
  if export_results || export_public || verify_provenance {
    assert_eq(
      @strategy.graph_result_task(@strategy.captured_dag_graph(dag), 0),
      Some(1),
    )
    let inputs = @strategy.pin_captured_effect_sources(captured, 10).unwrap()
    assert_eq(@strategy.captured_effect_local_result_count(inputs), 2)
    assert_true(@strategy.captured_effect_dependency_includes_unit(inputs, 0))
    assert_true(@strategy.captured_effect_dependency_includes_unit(inputs, 1))
    assert_false(@strategy.captured_effect_dependency_includes_unit(inputs, 2))
    let originals : Array[@strategy.CapturedEffectLocalResultExport] = []
    if verify_provenance {
      for index, original in identities {
        assert_true(
          @query.captured_source_relation_identity_has_input_binding(
            original,
            original_reads[index],
          ),
        )
        assert_false(
          @query.captured_source_relation_identity_has_input_binding(
            original,
            original_reads[1 - index],
          ),
        )
        assert_true(
          @strategy.captured_effect_inputs_acquired_source_matches(
            inputs, 0, original,
          ),
          msg="Same whole Source original refused by its computed input slot",
        )
        assert_false(
          @strategy.captured_effect_inputs_acquired_source_matches(
            inputs, 1, original,
          ),
        )
      }
    }
    let row : @execution.RetainedRowDecodeLimits = {
      max_bytes: 1024,
      max_nodes: 100,
      max_depth: 10,
      max_text_bytes: 1024,
    }
    let wire : @execution.RowWireLimits = {
      max_columns: 10,
      max_order_work: 10000,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 20,
    }
    let export_limits : @publication_host.PublicationOutputExportLimits = {
      max_result_fields: 10,
      max_result_mapping_work: 10000,
      max_result_order_work: 10000,
      max_result_workspace_entries: 1000,
      max_rows: 100,
      values: {
        max_nodes: 1000,
        max_text_bytes: 10000,
        max_depth: 20,
        max_work: 10000,
      },
      payload_wire: wire,
      logical_wire: wire,
      schema: {
        max_fields: 10,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 20,
      },
      max_batch_bytes: 128,
    }
    if export_results || verify_provenance {
      for index in 0..<2 {
        let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
        assert_eq(@strategy.captured_effect_local_result_task(result), index)
        let owned = match
          execution.prepare_effect_result_export(
            captured, inputs, index, row, 1000, 10000, export_limits,
          ) {
          Ok(value) => value
          Err(ForeignInput) =>
            fail("Exact original producer Result refused as ForeignInput")
          Err(_) =>
            fail("Original managed export refused before Result conversion")
        }
        let exported = owned.captured_export().unwrap()
        if verify_provenance {
          originals.push(exported)
          let computation = @publication_host.prepared_client_effect_computation_graph(
            plan.prepared,
          )
          let unit = @strategy.captured_effect_local_result_stage(result)
          assert_true(
            @strategy.captured_effect_local_result_export_matches_computed_unit(
              exported, computation, unit,
            ),
          )
          assert_false(
            @strategy.captured_effect_local_result_export_matches_computed_unit(
              exported,
              computation,
              1 - unit,
            ),
          )
          let foreign = effect_operation_source_plan_fixture(whole_inputs=true)
          assert_false(
            @strategy.captured_effect_local_result_export_matches_computed_unit(
              exported,
              @publication_host.prepared_client_effect_computation_graph(
                foreign.prepared,
              ),
              unit,
            ),
          )
        }
        let preparation = @strategy.captured_effect_local_result_export_preparation(
          exported,
        )
        while !@execution.advance_completed_result_relation_export(
                preparation, 31,
              ).unwrap().0 {
          continue
        }
        let stream = @execution.finish_completed_result_relation_export_preparation(
          preparation,
        ).unwrap()
        let actual = StringBuilder()
        while @execution.next_completed_output_export_canonical_row(
                stream, 1000, 20, 10000,
              ).unwrap()
              is Some((_, wire, _)) {
          actual.write_string(wire)
        }
        let (receipt, tail) = @execution.finish_completed_relation_export(
          stream,
        ).unwrap()
        actual.write_string(tail)
        assert_eq(actual.to_string(), "[{\"id\":3}]")
        @execution.cancel_completed_relation_export_receipt(receipt)
        @execution.cancel_completed_output_export(stream)
        owned.close()
        assert_true(owned.captured_export() is None)
      }
    }
    if export_public {
      // Refusal closes only its partial bridge. The original completion and
      // exact Result are still available for the funded caller below.
      let calls = Ref(0)
      assert_true(
        execution.prepare_captured_result_export(
          dag,
          0,
          row,
          1000,
          10000,
          export_limits,
          before_row=Some(_ => {
            calls.val += 1
            false
          }),
        )
        is Err(MissingOutput),
      )
      assert_eq(calls.val, 1)
      assert_eq(execution.rows().unwrap(), ["{\"id\":3}"])
      // The eight-byte original row adds one row slot. Its object and
      // numeric value bound retained values, wire nodes and both decoder
      // views at two nodes each. The empty frame and decoder already
      // reserve one byte each.
      let copied = 64L * (1L + 2L) + 8L * 8L
      let decoder = 64L * (2L + 2L * 2L) + 8L * (4L * 8L - 2L)
      let row_growth = copied + decoder
      let offered : Array[(Int64, Int64)] = []
      assert_true(
        execution.prepare_captured_result_export(
          dag,
          0,
          row,
          1000,
          10000,
          export_limits,
          reserve_row_copy=Some((retained, workspace) => {
            offered.push((retained, workspace))
            offered.length() == 1 || retained + workspace <= row_growth - 1L
          }),
        )
        is Err(MissingOutput),
      )
      assert_eq(offered.length(), 2)
      assert_true(offered[0].0 > 0L)
      assert_eq(offered[0].1, 0L)
      assert_eq(offered[1], (copied, decoder))
      assert_eq(execution.rows().unwrap(), ["{\"id\":3}"])
      let funded : Array[(Int64, Int64)] = []
      let owned = execution
        .prepare_captured_result_export(
          dag,
          0,
          row,
          1000,
          10000,
          export_limits,
          reserve_row_copy=Some((retained, workspace) => {
            funded.push((retained, workspace))
            funded.length() == 1 || retained + workspace <= row_growth
          }),
        )
        .unwrap()
      assert_eq(funded, offered)
      let output = owned.output_export()
      let actual = StringBuilder()
      while output.next().unwrap() is Some(wire) {
        actual.write_string(wire)
      }
      actual.write_string(output.finish().unwrap())
      assert_eq(actual.to_string(), "[{\"id\":3}]")
      owned.close()
    }
    assert_true(@strategy.release_captured_effect_inputs(inputs))
    assert_false(@strategy.captured_effect_dependency_includes_unit(inputs, 0))
    if verify_provenance {
      for original in originals {
        let result = @strategy.captured_effect_local_result_export_result(
          original,
        )
        assert_false(
          @strategy.captured_effect_local_result_export_matches_computed_unit(
            original,
            @publication_host.prepared_client_effect_computation_graph(
              plan.prepared,
            ),
            @strategy.captured_effect_local_result_stage(result),
          ),
        )
      }
    }
  }
  assert_true(execution.close())
  assert_true(retire_installed_effect_captured_consumers(owner).unwrap())
  for read in reads {
    retire_installed_source_read(read).unwrap()
  }
  for occurrence in 0..<plan.whole_sources.length() {
    assert_true(
      installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      )
      is Err(ForeignOriginal),
    )
  }
  @resources.settle_capacity(ledger, sibling).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
#cfg(target="js")
async test "Retained Effect dispatcher preserves whole Source originals through managed Result completion" {
  retained_effect_whole_source_export_control()
}

///|
#cfg(target="js")
async test "managed Effect exports exact producer Results independently of the public Result task" {
  retained_effect_whole_source_export_control(export_results=true)
}

///|
#cfg(target="js")
async test "managed Effect public Result keeps its captured pin after a refused bridge row" {
  retained_effect_whole_source_export_control(export_public=true)
}

///|
#cfg(target="js")
fn publication_bridge_quote_test_limits(
  columns : Int32,
) -> @local.LocalImportLimits {
  {
    max_rows: 17,
    values: {
      max_nodes: 1000,
      max_text_bytes: 10000,
      max_depth: 12,
      max_work: 10000,
    },
    wire: {
      max_columns: columns,
      max_order_work: 10000,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 12,
    },
    row: {
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 12,
      max_text_bytes: 10000,
    },
    max_batch_bytes: 10000,
  }
}

///|
#cfg(target="js")
test "publication bridge quotes complete shallow and nested rows by observed shape" {
  let limits = publication_bridge_quote_test_limits(1)
  let schema = @schema.from_presence_fields(
    [
      (
        Unqualified("k"),
        @contract.primitive(JsonType, nullable=false),
        Required,
      ),
    ],
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  let prefix : @execution.ValueUsage = { nodes: 4, text_bytes: 10, work: 0, }
  let text = "é".repeat(300)
  for
    (wire, observed_nodes) in [
      ("{\"\\u006b\":\"" + text + "\"}", 2),
      ("{\"k\":[{\"n\":\"" + text + "\"}]}", 4),
    ] {
    let bytes = @scalar.admit_utf8_length64(wire, 10000L).unwrap()
    assert_true(bytes > 600L)
    let (_, _, text_bytes, original) = @local.local_import_next_retention_extent(
      limits, 1L, 4L, 10L, bytes,
    ).unwrap()
    let (retained, decoder, measured_nodes, measured_text) = reserve_publication_bridge_row_copy(
      limits,
      schema,
      wire,
      bytes,
      1L,
      prefix,
      0L,
      0L,
      (_, _) => true,
    ).unwrap()
    assert_eq(measured_nodes, 4L + observed_nodes.to_int64())
    assert_eq(measured_text, text_bytes)
    assert_eq(
      original - retained - decoder,
      4L * 64L * (bytes - observed_nodes.to_int64()),
    )
    let (_, expected_nodes, expected_text, expected_retained, expected_decoder) = @local.local_import_next_copy_extent(
      limits,
      1L,
      4L,
      10L,
      bytes + 1L,
    ).unwrap()
    assert_eq(
      reserve_publication_bridge_row_copy(
        limits,
        schema,
        wire,
        bytes + 1L,
        1L,
        prefix,
        0L,
        0L,
        (_, _) => true,
      ),
      Some((expected_retained, expected_decoder, expected_nodes, expected_text)),
    )
  }
}

///|
#cfg(target="js")
test "publication bridge funds a sparse row before copying its nested present Values" {
  let missing_name = "absent_" + "long".repeat(40)
  let nested = @contract.array_contract(
    @contract.object_contract(
      [("x", @contract.primitive(StringType, nullable=false))],
      nullable=false,
      max_fields=1,
      max_name_bytes=1,
    ).unwrap(),
    nullable=false,
  ).unwrap()
  let number = @contract.primitive(NumberType, nullable=false)
  let name_bytes = missing_name.length() + 3
  let schema = @schema.from_presence_fields(
    [
      (Unqualified("id"), number, Required),
      (Unqualified(missing_name), number, Conditional),
      (Unqualified("p"), nested, Required),
    ],
    max_fields=3,
    max_name_bytes=name_bytes,
  ).unwrap()
  let events = @carrier.events(
    @carrier.typed_rows(schema),
    id=Unqualified("id"),
    time=Unqualified("id"),
  ).unwrap()
  let pipeline = @pipeline.check_carriers(
    retained_metadata_test_cursor("[{\"events\":true,\"as\":\"rows\"}]"),
    [("events", events)],
    None,
    None,
    {
      max_steps: 10,
      max_work: 10000,
      max_text_bytes: 10000,
      max_nodes: 1000,
      max_tokens: 1000,
      max_depth: 100,
    },
  ).unwrap()
  let owner = @lower.bind_parameters(
    @lower.prepare(pipeline, {
      max_nodes: 100,
      max_references: 100,
      max_work: 10000,
      max_identifier_bytes: 10000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  let limits = publication_bridge_quote_test_limits(3)
  let wire = "{\"id\":3,\"p\":[{\"x\":\"é\"}]}"
  let bytes = @scalar.admit_utf8_length64(wire, limits.row.max_bytes.to_int64()).unwrap()
  // Five emitted nodes, three possible presence slots, and three views
  // of the five decoder nodes. The two one-byte empty buffers are prepaid.
  let copied = 64L * (1L + 8L) + 8L * (bytes + name_bytes.to_int64())
  let decoder = 64L * (3L * 5L) + 8L * (4L * bytes - 2L)
  let exact = copied + decoder
  for allowance in [exact - 1L, exact] {
    let output = @execution.prepare_admitted_output(
      owner,
      Step(0),
      1,
      limits.values,
    ).unwrap()
    let calls = []
    let funded = reserve_publication_bridge_row_copy(
      limits,
      schema,
      wire,
      bytes,
      0L,
      { nodes: 0, text_bytes: 0, work: 0, },
      0L,
      0L,
      (retained, workspace) => {
        calls.push((retained, workspace))
        retained + workspace <= allowance
      },
    )
    assert_eq(calls, [(copied, decoder)])
    if allowance == exact {
      let (_, _, nodes, text) = funded.unwrap()
      @execution.append_admitted_output_wire(output, wire, limits.row).unwrap()
      let retained = @execution.finish_admitted_output(output).unwrap()
      let observed = @execution.admitted_output_usage(retained)
      assert_eq(@execution.admitted_output_row_count(retained), 1)
      assert_eq(observed.nodes, 6)
      assert_eq(observed.text_bytes, name_bytes + 3)
      assert_true(observed.nodes.to_int64() <= nodes)
      assert_true(observed.text_bytes.to_int64() <= text)
    } else {
      assert_true(funded is None)
      let retained = @execution.finish_admitted_output(output).unwrap()
      assert_eq(@execution.admitted_output_row_count(retained), 0)
    }
  }
}

///|
#cfg(target="js")
async test "whole Source Effect provenance keeps original supplied inputs outside completed Source slots" {
  retained_effect_whole_source_export_control(verify_provenance=true)
}

///|
// Actual Effect Plan and original RowRun; physical Source and Compute-provider
// ports remain explicit. Ordinary Table A/B/C is a separate qualification.
#cfg(target="js")
fn effect_whole_selected_capture_bytes_fixture(
  selected_bytes : Int32,
  max_pages~ : Int32 = 3,
  explicit_small~ : Bool = false,
  initial_only~ : Bool = false,
) -> Unit raise {
  let declaration = @row_source_host.generate_row_declaration(
    "operation-source",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "r",
        resource_kind: "record",
        fields: [
          { name: "id", value_type: "number", nullable: false, },
          { name: "document", value_type: "string", nullable: false, },
        ],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
  ).unwrap()
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    source_declaration=Some(declaration),
    host_artifact_bytes=Some(1000),
    whole_policy=if explicit_small {
      Some(installed_row_input_policy(16, selected_bytes, 400000, 32, 16))
    } else {
      None
    },
    whole_policy_for=if explicit_small {
      None
    } else {
      Some(_ => {
        installed_source_row_input_policy(
          max_pages, 16, selected_bytes, 400000, 32, 16,
        ).unwrap()
      })
    },
  )
  let selected = prepared_installed_effect_managed_requirements(plan)
  if initial_only {
    selected[4] += 10L
    selected[5] += 10L
  } else {
    // The initial quote funds controls, not future received page DATA. This
    // positive policy fixture selects a finite parent with page-growth room;
    // the separate initial-only case retains the genuine memory refusal.
    // No production policy or page/capture limit changes with this selection.
    assert_true(selected[4] + 10L <= 536870912L)
    assert_true(selected[5] + 10L <= 536870912L)
    selected[4] = 536870912L
    selected[5] = 536870912L
  }
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan, selected,
  )
  assert_eq(@resources.ledger_limits(ledger).retained_bytes, selected[4])
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, selected[5])
  let output_policy = installed_source_listing_policy(plan.graph)
  assert_eq(
    @capacity.ceiling_value(
      @capacity.ceiling(output_policy, "max_artifact_bytes").unwrap(),
    ),
    1000L,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (read, original, acquisition, selected) = begin_installed_effect_managed_whole_source_read(
    owner,
    plan.prepared,
    plan.request,
    declaration,
    0,
  ).unwrap()
  assert_true(physical_equal(original, selected.original))
  let policy = @row_source_host.row_input_acquisition_limits(acquisition)
  assert_eq(
    policy.retention.max_text_bytes,
    if explicit_small {
      500000
    } else {
      max_pages * selected_bytes
    },
  )
  assert_eq(policy.page.max_bytes, selected_bytes)
  let initial = @row_source_host.row_input_acquisition_capacity(
    acquisition,
    None,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(initial) <
    policy.retention.max_text_bytes.to_int64(),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(initial) <
    policy.retention.max_text_bytes.to_int64(),
  )
  let run = start_installed_whole_source_read_rows(
    read,
    acquisition,
    "same-original-Effect-Whole-policy",
    _ => true,
    selected_bytes.to_int64(),
    selected_bytes.to_int64(),
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(run, policy.page, 16).unwrap()
  let rows = Array::makei(16, index => {
    "{\"id\":" +
    index.to_string() +
    ",\"document\":\"" +
    "x".repeat(49152 + index) +
    "\"}"
  })
  let body = @utf8.encode("[" + rows.join(",") + "]")
  assert_eq(16 * 49152 + 16 * 15 / 2, 786552)
  assert_eq(body.length() < policy.page.max_bytes, selected_bytes > 786552)
  let mut refused = false
  match @row_source_host.charge_row_run_page(run, body) {
    Err(Physical(TransferLimit)) if selected_bytes < body.length() =>
      refused = true
    Err(_) => fail("unexpected Whole Effect charge refusal")
    Ok(charged) =>
      match @row_source_host.accept_charged_row_run_page(run, charged, body) {
        Ok(count) => assert_eq(count, 16)
        Err(Source(Capture(CaptureLimit))) if explicit_small => refused = true
        Err(PhysicalCapacity(refusal)) if initial_only => {
          assert_true(refusal.dimension is RetentionLimit)
          assert_eq(
            refusal.limit,
            @resources.ledger_limits(ledger).retained_bytes,
          )
          assert_true(
            refusal.available >= 0L && refusal.requested > refusal.available,
          )
          refused = true
        }
        Err(_) => fail("unexpected Whole Effect page refusal")
      }
  }
  let mut ready = false
  if !refused {
    @row_source_host.finish_row_run(run).unwrap()
    @row_source_host.begin_row_capture(run).unwrap()
    for _ in 0..<10000 {
      match @row_source_host.advance_row_capture(run, 256) {
        Ok((done, _)) =>
          if done {
            ready = true
            break
          }
        Err(Source(Capture(CaptureLimit))) => {
          refused = true
          break
        }
        Err(_) => fail("unexpected Whole Effect capture refusal")
      }
    }
  }
  if explicit_small || selected_bytes < 786552 || initial_only {
    assert_true(refused)
    assert_false(ready)
    assert_true(@row_source_host.capture_row_run(run) is Err(_))
  } else {
    assert_true(ready)
    assert_false(refused)
    let captured = @row_source_host.row_capture_source(
      @row_source_host.capture_row_run(run).unwrap(),
    ).unwrap()
    assert_eq(@query.captured_source_row_count(captured), Some(16))
    let original_read = @query.captured_source_original_input_read(captured).unwrap()
    for index in 0..<16 {
      let decoded = @json.parse(
        @execution.supplied_relation_read_row_wire(
          original_read,
          index,
          policy.wire,
        ).unwrap(),
      )
      guard decoded is Object(row) else {
        fail("original Whole Effect row wire")
      }
      assert_eq(row["document"], Json::string("x".repeat(49152 + index)))
      assert_eq(row["id"], Json::number(index.to_double()))
    }
  }
  let mut retired = false
  for _ in 0..<10000 {
    match retire_installed_source_read(read) {
      Ok(_) => {
        retired = true
        break
      }
      Err(CleanupPending) => ()
      Err(_) => fail("Whole Effect Source cleanup")
    }
  }
  assert_true(retired)
  retire_installed_managed_run(owner).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
#cfg(target="js")
test "Effect Whole Source captures 786552 text bytes from its exact selected Host policy" {
  effect_whole_selected_capture_bytes_fixture(4194304)
}

///|
#cfg(target="js")
test "Effect Whole Source preserves selected and explicit small byte refusal and cleanup" {
  effect_whole_selected_capture_bytes_fixture(500000, max_pages=1)
  effect_whole_selected_capture_bytes_fixture(4194304, explicit_small=true)
}

///|
#cfg(target="js")
test "Effect Whole Source refuses actual page growth beyond its original parent memory" {
  effect_whole_selected_capture_bytes_fixture(4194304, initial_only=true)
}

///|
#cfg(target="js")
test "Effect Query and Whole use the original projected File page without prepaying its ceiling" {
  let policy = installed_projected_file_input_policy({
    max_bytes: 1048576,
    max_nodes: 4096,
    max_rows: 4096,
    max_depth: 32,
  })
  let policy = {
    ..policy,
    page: { ..policy.page, max_rows: policy.max_rows, },
  }
  assert_true(policy.max_rows > 4096 && policy.page.max_bytes > 1048576)
  let provider = @execution.execution_capacity(1024L, 2048L).unwrap()
  for whole in [false, true] {
    let base = effect_operation_source_plan_fixture(whole_inputs=whole)
    let declarations = if whole {
      base.whole_sources.map(source => source.unwrap().0)
    } else {
      base.declarations
    }
    let inputs = declarations.map(declaration => {
      prepare_installed_effect_row_source_input(
        declaration,
        RowProviderCapacity(provider),
        input_limits=Some(policy),
        projected_document=true,
      ).unwrap()
    })
    let transport = inputs.map(_ => 0L)
    let plan = prepare_installed_effect_managed_source_plan(
      base.prepared,
      base.request,
      inputs,
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      transport,
      transport,
      base.installed_contracts,
      base.values_body,
      base.fragment_body,
      base.ordered_body,
      base.operations,
      provider_factory=_ => [],
    ).unwrap()
    if whole {
      assert_eq(plan.whole_sources.length(), 2)
      for item in plan.whole_sources {
        let original = item.unwrap().1.acquisition
        assert_true(
          @row_source_host.row_input_projected_document_limits(original)
          is Some(limits) &&
          limits.page == policy.page &&
          limits.max_rows == policy.max_rows,
        )
      }
    } else {
      assert_eq(plan.acquisitions.length(), 1)
      assert_true(
        @row_source_host.row_acquisition_file_page(plan.acquisitions[0]) ==
        Some(policy.page),
      )
    }
  }
}

///|
test "Effect keyed requirements use packed Query positions and never borrow a neighbouring requirement" {
  let verify = (
    plan : ClientInstalledEffectManagedPlan,
    positions : Array[Int32],
  ) => {
    assert_eq(plan.captures.length(), positions.length())
    for occurrence in 0..<plan.transport_bytes.length() {
      let requirement = prepared_installed_effect_managed_query_requirement(
        plan, occurrence,
      )
      match positions.search(occurrence) {
        Some(packed) => {
          assert_true(plan.whole_sources[occurrence] is None)
          assert_true(
            physical_equal(
              requirement.unwrap(),
              plan.captures[packed].requirement,
            ),
          )
        }
        None => {
          assert_true(plan.whole_sources[occurrence] is Some(_))
          assert_true(requirement is Err(ForeignOriginal))
        }
      }
    }
    assert_true(
      prepared_installed_effect_managed_query_requirement(
        plan,
        plan.transport_bytes.length(),
      )
      is Err(ForeignOriginal),
    )
  }
  let without_filter = (document : String, whole : Int32) => {
    let parsed = try! @json.parse(document)
    guard parsed is Object(fields) &&
      fields["stages"] is Array(stages) &&
      stages[whole] is Object(stage) &&
      stage["steps"] is Array([_, select]) else {
      abort("expected the original Filter and Select")
    }
    stage["steps"] = Json::array([select])
    parsed
  }
  for slot in 0..<2 {
    let plan = effect_operation_source_plan_fixture(
      additional_source=true,
      installed_rows=true,
      document_for=Some(document => {
        without_filter(document, 1 - slot).stringify()
      }),
    )
    assert_eq(plan.transport_bytes.length(), 2)
    verify(plan, [slot])
  }
  let three = effect_operation_source_plan_fixture(
    additional_source=true,
    installed_rows=true,
    whole_source_count=3,
    document_for=Some(document => {
      let parsed = without_filter(document, 1)
      guard parsed is Object(fields) &&
        fields["stages"] is Array(stages) &&
        stages[2] is Object(apply) &&
        apply["inputs"] is Object(inputs) &&
        apply["steps"] is Array(steps) &&
        steps[1] is Object(filter) else {
        abort("expected the original two-input Effect producer")
      }
      let third =
        #|{"id":"acquire_last","inputs":{"remote":{"connector":"operation-source","resource":"r"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}}
      stages.insert(2, try! @json.parse(third))
      inputs["last"] = try! @json.parse(
        "{\"result\":{\"stage\":\"acquire_last\",\"result\":\"rows\"}}",
      )
      let join =
        #|{"from":"both","cross_join":{"with":"last","max_output_rows":10,"select":{"id":"left.id"}},"as":"three"}
      steps.insert(1, try! @json.parse(join))
      filter["from"] = Json::string("three")
      parsed.stringify()
    }),
  )
  assert_eq(three.transport_bytes.length(), 3)
  verify(three, [0, 2])
  let first = three.captures[0]
  let last = three.captures[1]
  assert_false(physical_equal(first.requirement, last.requirement))
  let swapped = { ..three, captures: [last, first], }
  for slot in [0, 2] {
    assert_true(
      prepared_installed_effect_managed_query_requirement(swapped, slot)
      is Err(ForeignOriginal),
    )
  }
}

///|
#cfg(target="js")
test "Effect prices the Whole page but preserves the admitted transfer" {
  let page = 3
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    whole_policy=Some(installed_row_input_policy(100001, 2048, 1000, 20, page)),
  )
  let initial = Int32::max(
    client_local_owner_sequence_limits(Effect(plan.prepared)).max_rows,
    page,
  )
  assert_true(initial < 100001)
  assert_eq(plan.capacity_plan.admitted_rows, initial)
  assert_eq(plan.capacity_plan.imports.max_rows, 100001)
  assert_eq(plan.capacity_plan.exports.max_rows, 100001)
}
