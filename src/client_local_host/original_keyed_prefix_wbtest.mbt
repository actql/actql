///|
async test "original keyed left prefix executes unique sort take and binds the actual join port without reacquisition" {
  drive_original_versioned_keyed_left()
}

///|
async test "original keyed left prefix cancellation retires only its provider reservation after positive work" {
  let (root, access, admission, parent, input) = backed_request_fixture()
  let root_before = @resources.ledger_usage(root)
  let frame = @resources.backed_preparation_original_frame(admission, input).unwrap()
  let (owner, plan, declaration, keyed) = install_original_versioned_keyed_parent(
    parent, input,
  )
  let (setup, run, _) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let graph = @strategy.captured_dag_graph(run)
  let path = original_versioned_keyed_path(graph, keyed)
  let direct_index = path.source_read
  let predecessor = path.predecessor
  let (page, issuer) = original_versioned_keyed_page(plan, direct_index)
  let opened : Ref[
    (
      ClientInstalledSourceRead,
      @row_source_host.RowRun,
      @row_source_host.RowSourceCapture,
    )?,
  ] = Ref(None)
  let before_work : Ref[@resources.LedgerUsage?] = Ref(None)
  let at_cancellation : Ref[(Int64, @resources.LedgerUsage)?] = Ref(None)
  let lookup_calls = Ref(0)
  let ledger = parent.ledger
  let (compiled, definition) = keyed_capture_parent_compiled(plan.prepared)
  let scope = prepare_installed_pending_source_scope(
    owner,
    plan.prepared,
    plan.request,
    setup,
    64,
    1000,
    () => true,
    fn(slot, original, original_ledger) {
      guard slot.occurrence == direct_index &&
        physical_equal(original, owner) &&
        physical_equal(original_ledger, ledger) &&
        opened.val is None else {
        return Err(Fenced)
      }
      let rows = capture_keyed_parent_rows(
        owner, plan, declaration, page, issuer, 3,
      ) catch {
        _ => return Err(Fenced)
      }
      opened.val = Some(rows)
      Ok((OriginalRows(rows.2), ()))
    },
    _ => Fenced,
    capture_received=(_, _) => {
      before_work.val = Some(@resources.ledger_usage(ledger))
      Ok(())
    },
    keyed=Some({
      acquisition: keyed,
      compiled,
      definition,
      original: index => {
        installed_pending_source_capture_original(owner, index).bind(
          @row_source_host.row_capture_input,
        )
      },
      receive: (_, _, _) => {
        lookup_calls.val += 1
        Err(Fenced)
      },
      refuse: _ => Fenced,
    }),
    scheduled_model=Some((selected, operations) => {
      if selected != predecessor {
        return None
      }
      Some(quantum => {
        let progress = match (operations.advance)(quantum) {
          Ok(value) => value
          Err(issue) => return Err(Driver(issue))
        }
        guard (operations.cumulative_provider_work)() is Ok(work) else {
          return Err(MissingOutput)
        }
        guard !progress.complete &&
          !progress.waiting &&
          !progress.await_io &&
          progress.settlement is None else {
          return Err(MissingOutput)
        }
        if work > 0L {
          at_cancellation.val = Some((work, @resources.ledger_usage(ledger)))
        }
        Ok(ModelYield)
      })
    }),
    prepare_source_predecessors=None,
    prepare_task=None,
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let result = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => at_cancellation.val is None,
  )
  guard result is Err((failure, None)) else {
    fail("the live provider must stop before the original Lookup opens")
  }
  assert_true(local_values_execution_failure_issue(failure).primary() is Fenced)
  let (work, active) = at_cancellation.val.unwrap()
  let before = before_work.val.unwrap()
  assert_true(work > 0L)
  assert_true(active.reserved_execution_bytes > before.reserved_execution_bytes)
  assert_eq(lookup_calls.val, 0)
  assert_false(@strategy.captured_task_completed(run, predecessor))
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.holdings, before.holdings)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  let (read, rows, capture) = opened.val.unwrap()
  assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read).unwrap()
  assert_true(retire_installed_managed_run(owner) is Err(Resource(Unavailable)))
  assert_true(@row_source_host.row_capture_source(capture) is Err(_))
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(root), root_before)
  @resources.report_imported_child_ledger(frame).unwrap()
  @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
test "original keyed left prefix refuses a foreign Scope and a closing original before provider reservation" {
  let (root, access, admission, parent, input) = backed_request_fixture()
  let root_before = @resources.ledger_usage(root)
  let frame = @resources.backed_preparation_original_frame(admission, input).unwrap()
  let (owner, plan, declaration, keyed) = install_original_versioned_keyed_parent(
    parent, input,
  )
  let (_, run, _) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let graph = @strategy.captured_dag_graph(run)
  let path = original_versioned_keyed_path(graph, keyed)
  let (lookup, _, _) = @publication_host.bound_client_keyed_source_port(
    keyed, graph,
  ).unwrap()
  let (page, issuer) = original_versioned_keyed_page(plan, path.source_read)
  let (read, rows, capture) = capture_keyed_parent_rows(
    owner, plan, declaration, page, issuer, 3,
  )
  let (_, _, capture_task) = installed_managed_source_occurrence(
    owner,
    plan.prepared,
    plan.request,
    path.source_read,
  ).unwrap()
  complete_installed_pending_source_capture(
    owner,
    run,
    capture_task,
    path.source_decision,
    OriginalRows(capture),
  ).unwrap()
  assert_true(@strategy.captured_task_completed(run, capture_task))
  let (other_root, other_access, other_admission, other_parent, other_input) = backed_request_fixture()
  let other_root_before = @resources.ledger_usage(other_root)
  let other_frame = @resources.backed_preparation_original_frame(
    other_admission, other_input,
  ).unwrap()
  let (foreign, foreign_plan, _, _) = install_original_versioned_keyed_parent(
    other_parent, other_input,
  )
  let ledger = parent.ledger
  let before = @resources.ledger_usage(ledger)
  let other = @resources.ledger_usage(other_parent.ledger)
  let foreign_open = Ok(
    open_installed_managed_pending_capture_host(
      foreign,
      plan.prepared,
      plan.request,
      keyed=Some(keyed),
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(foreign_open is Err(Managed(ForeignOriginal)))
  let foreign_acquisition = Ok(
    open_installed_managed_pending_capture_host(
      foreign,
      foreign_plan.prepared,
      foreign_plan.request,
      keyed=Some(keyed),
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(foreign_acquisition is Err(Managed(ForeignOriginal)))
  assert_true(foreign.source_free_captured is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_eq(@resources.ledger_usage(other_parent.ledger), other)

  let source = @row_source_host.row_capture_source(capture).unwrap()
  let original_source = slot => {
    if slot == path.source_read {
      Some(source)
    } else {
      None
    }
  }
  assert_eq(@strategy.next_captured_task(run), Some(path.predecessor))
  assert_true(
    @strategy.borrow_bound_keyed_left_input(
      run,
      lookup,
      original_source,
      100,
      4096,
      borrow_managed=None,
    )
    is Err(NotReady),
  )
  @strategy.stop_captured_dag(run)
  assert_true(
    @strategy.borrow_bound_keyed_left_input(
      run,
      lookup,
      original_source,
      100,
      4096,
      borrow_managed=None,
    )
    is Err(Stopped),
  )
  // Stopping this task scope revokes its use of the original Source. The
  // independent Row remains charged until its own close acknowledges it.
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
  assert_true(
    retire_installed_managed_run(foreign) is Err(Resource(Unavailable)),
  )
  assert_eq(@resources.ledger_usage(other_parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(other_root), other_root_before)
  @resources.report_imported_child_ledger(other_frame).unwrap()
  @resources.retire_backed_execution_live_child_after_owner_ack(
    other_access, other_input,
  ).unwrap()
  retire_installed_managed_run(foreign).unwrap()
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read).unwrap()
  assert_true(retire_installed_managed_run(owner) is Err(Resource(Unavailable)))
  assert_true(@row_source_host.row_capture_source(capture) is Err(_))
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(root), root_before)
  @resources.report_imported_child_ledger(frame).unwrap()
  @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
test "original keyed left prefix refuses workspace one above remaining retention before provider allocation" {
  let (root, access, admission, parent, input) = backed_request_fixture()
  let root_before = @resources.ledger_usage(root)
  let frame = @resources.backed_preparation_original_frame(admission, input).unwrap()
  let (owner, plan, declaration, keyed) = install_original_versioned_keyed_parent(
    parent, input,
  )
  let (setup, run, _) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let graph = @strategy.captured_dag_graph(run)
  let path = original_versioned_keyed_path(graph, keyed)
  let (page, issuer) = original_versioned_keyed_page(plan, path.source_read)
  let (read, rows, capture) = capture_keyed_parent_rows(
    owner, plan, declaration, page, issuer, 3,
  )
  let (_, _, capture_task) = installed_managed_source_occurrence(
    owner,
    plan.prepared,
    plan.request,
    path.source_read,
  ).unwrap()
  complete_installed_pending_source_capture(
    owner,
    run,
    capture_task,
    path.source_decision,
    OriginalRows(capture),
  ).unwrap()
  assert_true(@strategy.captured_task_completed(run, capture_task))
  assert_eq(@strategy.next_captured_task(run), Some(path.predecessor))
  assert_eq(@strategy.captured_next_managed_producers(run), [capture_task])
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(setup),
  ).unwrap()
  let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      [@local_driver.local_managed_captured_relation_input()],
      configured_local_next_managed_obligations(setup).unwrap(),
      0L,
    )
    .unwrap()
    .unwrap()
  let (retained, _) = @local_driver.local_managed_dispatch_site_capacity(
    dispatch,
  ).unwrap()
  let ledger = parent.ledger
  assert_true(physical_equal(ledger, @strategy.captured_dag_ledger(run)))
  let before = @resources.ledger_usage(ledger)
  let available = @resources.ledger_admission_limits(ledger).retained_bytes -
    before.held_bytes -
    before.reserved_retention_bytes
  assert_true(retained > 0L && available >= retained)
  // Occupy all but the exact quote minus one byte on the unchanged Ledger.
  let competing = @resources.reserve_capacity(
    ledger,
    available - retained + 1L,
    0L,
  ).unwrap()
  let blocked = @resources.ledger_usage(ledger)
  assert_eq(
    @resources.ledger_admission_limits(ledger).retained_bytes -
    blocked.held_bytes -
    blocked.reserved_retention_bytes,
    retained - 1L,
  )
  @strategy.select_captured_managed_registration(
    run,
    path.predecessor,
    @local_driver.local_dispatch_registration(installed),
  ).unwrap()
  assert_true(
    @local_driver.start_local_managed_dispatch_node(dispatch)
    is Err(Execution(Physical(RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(ledger), blocked)
  assert_eq(@strategy.next_captured_task(run), Some(path.predecessor))
  assert_false(@strategy.captured_task_completed(run, path.predecessor))
  assert_eq(before.attempts, 1)
  assert_eq(before.holdings, 1)
  assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
  @resources.settle_capacity(ledger, competing).unwrap()
  // The restriction itself raised the historical peak. Releasing it returns
  // every live field to the original values and leaves that peak intact.
  assert_true(blocked.peak_retention_bytes >= before.peak_retention_bytes)
  assert_eq(@resources.ledger_usage(ledger), {
    ..before,
    peak_retention_bytes: blocked.peak_retention_bytes,
  })
  ignore(reject_client_local_run(run))
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read).unwrap()
  assert_true(retire_installed_managed_run(owner) is Err(Resource(Unavailable)))
  assert_true(@row_source_host.row_capture_source(capture) is Err(_))
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(root), root_before)
  @resources.report_imported_child_ledger(frame).unwrap()
  @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
async test "borrowed original capture inventory keeps failed prefix cleanup identities" {
  let (root, access, admission, parent, input) = backed_request_fixture()
  let root_before = @resources.ledger_usage(root)
  let frame = @resources.backed_preparation_original_frame(admission, input).unwrap()
  let (owner, plan, declaration, keyed) = install_original_versioned_keyed_parent(
    parent, input,
  )
  let (setup, run, sequences) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let graph = @strategy.captured_dag_graph(run)
  let path = original_versioned_keyed_path(graph, keyed)
  let (lookup, _, _) = @publication_host.bound_client_keyed_source_port(
    keyed, graph,
  ).unwrap()
  let (page, issuer) = original_versioned_keyed_page(plan, path.source_read)
  let ledger = parent.ledger
  let opened : Ref[
    (
      ClientInstalledSourceRead,
      @row_source_host.RowRun,
      @row_source_host.RowSourceCapture,
    )?,
  ] = Ref(None)
  let received_attempts : Ref[Int32?] = Ref(None)
  let predecessor_attempts : Ref[Int32?] = Ref(None)
  let lookup_calls = Ref(0)
  let (compiled, definition) = keyed_capture_parent_compiled(plan.prepared)
  let source_at = index => {
    installed_pending_source_capture_original(owner, index).bind(
      @row_source_host.row_capture_input,
    )
  }
  let scope = prepare_installed_pending_source_scope(
    owner,
    plan.prepared,
    plan.request,
    setup,
    64,
    1000,
    () => true,
    fn(slot, original, original_ledger) {
      guard slot.occurrence == path.source_read &&
        physical_equal(original, owner) &&
        physical_equal(original_ledger, ledger) &&
        opened.val is None else {
        return Err(Fenced)
      }
      let value = capture_keyed_parent_rows(
        owner, plan, declaration, page, issuer, 3,
      ) catch {
        _ => return Err(Fenced)
      }
      opened.val = Some(value)
      Ok((OriginalRows(value.2), ()))
    },
    _ => Fenced,
    capture_received=(_, _) => {
      received_attempts.val = Some(@resources.ledger_usage(ledger).attempts)
      Ok(())
    },
    keyed=Some({
      acquisition: keyed,
      compiled,
      definition,
      original: source_at,
      receive: (_, _, _) => {
        lookup_calls.val += 1
        Err(Fenced)
      },
      refuse: _ => Fenced,
    }),
    scheduled_model=None,
    prepare_source_predecessors=Some((task, preparation) => {
      if task != path.consumer {
        return Ok(())
      }
      guard opened.val is Some((_, rows, capture)) &&
        source_at(path.source_read) is Some(original) else {
        return Err(MissingOutput)
      }
      let supplied = [original]
      guard @row_source_host.borrow_dag_row_captured_inputs(supplied, ledger, 2)
        is Some(inventory) else {
        return Err(MissingOutput)
      }
      supplied.clear()
      guard @row_source_host.row_captured_inputs_count(inventory) == 1 &&
        @row_source_host.row_captured_input_at(inventory, 0) is Some(saved) &&
        physical_equal(saved, capture) &&
        @row_source_host.row_captured_input_at(inventory, 1) is None &&
        @row_source_host.dag_row_captured_inputs_available(inventory, ledger) &&
        @row_source_host.borrow_dag_row_captured_inputs([original], ledger, 1)
        is None else {
        return Err(MissingOutput)
      }
      guard preparation.borrow_predecessors(run, task) is Some(borrow) else {
        return Err(MissingOutput)
      }
      let supply = index => {
        source_at(index).bind(@row_source_host.row_captured_input_source)
      }
      let prepare = inputs => {
        @publication_host.prepare_client_query_bound_keyed_left(
          plan.prepared,
          compiled,
          definition,
          keyed,
          run,
          lookup,
          inputs,
          supply,
          sequences[task],
          100,
          4096,
          borrow,
        )
      }
      let before = @resources.ledger_usage(ledger)
      guard received_attempts.val is Some(received) &&
        @strategy.captured_task_completed(run, path.predecessor) &&
        before.attempts == received + 1 &&
        prepare([original]) is Ok(left) &&
        @publication_host.client_keyed_left_read_rows(left) == Some(3) &&
        prepare([original, original]) is Err(ForeignLeft) &&
        @resources.ledger_usage(ledger) == before else {
        return Err(MissingOutput)
      }
      guard @row_source_host.close_accounted_row_run(rows) is Ok(_) &&
        !@row_source_host.dag_row_captured_inputs_available(inventory, ledger) &&
        @row_source_host.row_captured_input_at(inventory, 0) is Some(retired) &&
        physical_equal(retired, capture) else {
        return Err(MissingOutput)
      }
      let after_close = @resources.ledger_usage(ledger)
      guard @publication_host.start_client_keyed_lookup_input(
          left, ledger, 4096, 100000,
        )
        is Err(Assembly("unavailable")) &&
        @resources.ledger_usage(ledger) == after_close else {
        return Err(MissingOutput)
      }
      predecessor_attempts.val = Some(before.attempts)
      Err(Fenced)
    }),
    prepare_task=None,
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let result = drive_scheduled_local_task_execution(
    scope,
    128,
    authorize,
    () => 0.0,
    () => true,
  )
  guard result is Err((failure, None)) else {
    fail("the original Row must close before any Lookup attempt")
  }
  assert_eq(received_attempts.val, Some(1))
  let attempts_before_close = predecessor_attempts.val.unwrap()
  assert_true(local_values_execution_failure_issue(failure).primary() is Fenced)
  assert_eq(lookup_calls.val, 0)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  let (read, _, capture) = opened.val.unwrap()
  assert_true(@row_source_host.row_capture_source(capture) is Err(_))
  retire_installed_source_read(read).unwrap()
  assert_true(retire_installed_managed_run(owner) is Err(Resource(Unavailable)))
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.attempts, attempts_before_close)
  assert_eq(after.holdings, 0)
  assert_eq(after.held_bytes, 0L)
  assert_eq(after.live_reservations, 0)
  assert_eq(@resources.ledger_usage(root), root_before)
  @resources.report_imported_child_ledger(frame).unwrap()
  @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
fn install_prepared_keyed_capture_parent(
  parent : ClientRequestPreparation[Array[Int32]],
  input : Array[Int32],
  prepared : @publication_host.PreparedClientProgram,
  declaration : @row_source_host.RowDeclaration,
) -> (
  ClientInstalledManagedRun,
  ClientInstalledManagedCapturePlan,
  @publication_host.ClientKeyedAcquisition,
) {
  reserve_request_program_plan(parent, input).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "keyed-parent",
  ).unwrap()
  let keyed = @publication_host.select_client_installed_keyed_source(prepared)
    .unwrap()
    .unwrap()
  let direct = @publication_host.select_client_direct_acquisition_occurrences(
    prepared,
    @publication_host.client_standard_program_preparation_limits().max_graph_work,
  ).unwrap()
  let (stage, source, _) = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 0,
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let requirement = prepare_local_query_requirement(
    prepared,
    stage,
    source,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let acquisition = @row_source_host.prepare_row_acquisition(
    declaration,
    requirement,
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    read_limits=None,
  ).unwrap()
  let capacity = installed_row_capture_capacity(acquisition).unwrap()
  let plan = prepare_installed_managed_capture_plan(
    prepared,
    request,
    [capacity],
    [4096L],
    [2048L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    retained_output=false,
    provider_factory=_ => [],
  ).unwrap()
  complete_request_capture_preparation(parent, input, plan).unwrap()
  let owner = begin_request_capture_managed_run(parent, request).unwrap()
  (owner, plan, keyed)
}

///|
fn keyed_capture_parent_compiled(
  prepared : @publication_host.PreparedClientProgram,
) -> (@publication_host.ClientCompiledRun, @publication.PublicationContract) {
  let limits = @publication_host.client_standard_pure_compilation_limits()
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let compilation = @publication_host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @publication_host.prepared_client_values_sequence_limits(prepared),
    limits.max_facts,
    limits.max_witnesses,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "local", "keyed-parent", "2026-12-30T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  (compiled, definition)
}

///|
fn capture_keyed_parent_rows(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  declaration : @row_source_host.RowDeclaration,
  bytes : Bytes,
  issuer : @admitted.ReferenceIssuer,
  expected_rows : Int32,
) -> (
  ClientInstalledSourceRead,
  @row_source_host.RowRun,
  @row_source_host.RowSourceCapture,
) raise {
  let (read, _, acquisition, _) = begin_installed_managed_capture_source_read(
    owner,
    plan.prepared,
    plan.request,
    declaration,
    0,
  ).unwrap()
  let rows = start_component_query_rows(
    read,
    acquisition,
    "keyed-parent-empty",
    _ => true,
    4096L,
    2048L,
  ).unwrap()
  // This fixture selected 2048 execution bytes above. Its page cannot borrow
  // the separate 4096-byte transfer allowance as execution backing.
  @row_source_host.begin_row_run(
    rows,
    2048,
    3,
    3,
    reference_issuer=Some(issuer),
  ).unwrap()
  let charged = @row_source_host.charge_row_run_page(rows, bytes).unwrap()
  assert_eq(
    @row_source_host.accept_charged_row_run_page(rows, charged, bytes).unwrap(),
    expected_rows,
  )
  @row_source_host.finish_row_run(rows).unwrap()
  @row_source_host.begin_row_capture(rows).unwrap()
  let mut complete = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(rows, 1).unwrap().0 {
      complete = true
      break
    }
  }
  assert_true(complete)
  let capture = @row_source_host.capture_row_run(rows).unwrap()
  (read, rows, capture)
}

///|
fn original_keyed_join_document(authored : String) -> String raise {
  // The original test ends at the JOIN's left input. Keep the authored
  // scan, filtering, sort, take, JOIN keys and Source contracts. The
  // successor Content and Model work is outside this test.
  guard @json.parse(authored) is Object(program) &&
    program.get("stages") is Some(Array([Object(stage)])) &&
    stage.get("steps") is Some(Array(steps)) else {
    fail("the original version history stage")
  }
  let prefix_through_join = []
  let mut has_join = false
  for step in steps {
    prefix_through_join.push(step)
    if step is Object(operation) && operation.get("join") is Some(_) {
      has_join = true
      break
    }
  }
  assert_true(has_join)
  stage["steps"] = Json::array(prefix_through_join)
  let result =
    #|{"rows":{"from":"captured","fields":["name","content"]}}
  stage["results"] = @json.parse(result)
  Json::object(program).stringify()
}

///|
fn prepare_original_keyed_join_request(
  parent : ClientRequestPreparation[Array[Int32]],
  input : Array[Int32],
  authored : String,
  environment_wire : String,
) -> @publication_host.PreparedClientProgram raise {
  guard @json.parse(environment_wire) is Object(body) &&
    body.get("evidence_bundle_cid") is Some(String(environment_cid)) else {
    fail("the checked Source environment must retain its original identity")
  }
  let environment = @publication_host.admit_client_check_environment(
    environment_wire,
    environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let publication = @source_publication.prepare_published_query_environment(
    environment,
    "{\"environmentCid\":\"" + environment_cid + "\",\"aliases\":[]}",
  ).unwrap()
  let envelope : Json = { "format": "json", "text": Json::string(authored) }
  let wire = envelope.stringify()
  let bytes = @utf8.encode(wire).length().to_int64()
  reserve_request_snapshot(parent, input, bytes, bytes).unwrap()
  let captured = @source.parse_json_literal(wire, {
      max_input_bytes: 100000,
      max_nodes: 1000,
      max_depth: 100,
    }).unwrap().node
  assert_eq(
    prepare_request_native_source_computation(
      parent,
      input,
      Some(captured),
      submitted_request_source_reader,
      environment,
      publication,
      [],
      @publication_host.client_standard_program_preparation_limits(),
      @publication_host.client_standard_effect_computation_limits(),
    ),
    Pure,
  )
  parent.compiled_program.unwrap()
}

///|
fn install_original_versioned_keyed_parent(
  parent : ClientRequestPreparation[Array[Int32]],
  input : Array[Int32],
) -> (
  ClientInstalledManagedRun,
  ClientInstalledManagedCapturePlan,
  @row_source_host.RowDeclaration,
  @publication_host.ClientKeyedAcquisition,
) raise {
  let authored = original_keyed_join_document(
    original_keyed_run_document(false, true, false, 4096),
  )
  let (declaration, environment) = original_keyed_declaration_environment(
    relation_versions=true,
  )
  let prepared = prepare_original_keyed_join_request(
    parent, input, authored, environment,
  )
  let (owner, plan, keyed) = install_prepared_keyed_capture_parent(
    parent, input, prepared, declaration,
  )
  (owner, plan, declaration, keyed)
}

///|
async fn drive_original_versioned_keyed_left() -> Unit {
  let (root, access, admission, parent, input) = backed_request_fixture()
  let root_before = @resources.ledger_usage(root)
  let frame = @resources.backed_preparation_original_frame(admission, input).unwrap()
  let (owner, plan, declaration, keyed) = install_original_versioned_keyed_parent(
    parent, input,
  )
  let (setup, run, _) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let graph = @strategy.captured_dag_graph(run)
  let path = original_versioned_keyed_path(graph, keyed)
  let direct_index = path.source_read
  let task = path.consumer
  let edge_index = path.edge
  let slot = path.input
  let predecessor = path.predecessor
  let producer = @strategy.graph_task_owner(graph, predecessor).unwrap()
  let target = @strategy.data_edge_target(
    @strategy.graph_data_at(graph, edge_index).unwrap(),
  )
  let (page, issuer) = original_versioned_keyed_page(plan, direct_index)
  let ledger = parent.ledger
  let opened : Ref[
    (
      ClientInstalledSourceRead,
      @row_source_host.RowRun,
      @row_source_host.RowSourceCapture,
    )?,
  ] = Ref(None)
  let selected : Ref[@execution.ProducerRead?] = Ref(None)
  let reached = Ref(false)
  let (compiled, definition) = keyed_capture_parent_compiled(plan.prepared)
  let scope = prepare_installed_pending_source_scope(
    owner,
    plan.prepared,
    plan.request,
    setup,
    64,
    1000,
    () => true,
    fn(selected_slot, original, selected_ledger) {
      guard selected_slot.occurrence == direct_index &&
        physical_equal(original, owner) &&
        physical_equal(ledger, selected_ledger) &&
        opened.val is None else {
        return Err(Fenced)
      }
      let read = capture_keyed_parent_rows(
        owner, plan, declaration, page, issuer, 3,
      ) catch {
        _ => return Err(Fenced)
      }
      opened.val = Some(read)
      Ok((OriginalRows(read.2), ()))
    },
    _ => Fenced,
    capture_received=(_, _) => Ok(()),
    keyed=Some({
      acquisition: keyed,
      compiled,
      definition,
      original: index => {
        installed_pending_source_capture_original(owner, index).bind(
          @row_source_host.row_capture_input,
        )
      },
      receive: fn(left, captures, original_ledger) {
        guard selected.val is Some(read) &&
          @execution.producer_read_available(read) &&
          @publication_host.client_keyed_left_read_rows(left) == Some(3) &&
          captures is [capture] &&
          opened.val is Some((_, _, original)) &&
          @row_source_host.row_captured_input_live_capture(capture)
          is Some(current) &&
          physical_equal(current, original) &&
          physical_equal(original_ledger, ledger) else {
          return Err(MissingOutput)
        }
        reached.val = true
        // Stop at the original checked left input. No Lookup IO is opened.
        Err(Fenced)
      },
      refuse: _ => Fenced,
    }),
    scheduled_model=None,
    prepare_source_predecessors=Some((next, preparation) => {
      if next != task {
        return Ok(())
      }
      guard selected.val is None &&
        preparation.tasks.get(predecessor) is Some(Some(active)) &&
        (active.operations.cumulative_provider_work)() is Ok(work) &&
        work > 0L else {
        return Err(MissingOutput)
      }
      let borrow = preparation.borrow_predecessors(run, task)
      let read = @strategy.captured_task_input(
        run,
        task,
        100,
        4096,
        input_index=slot,
        data_index=edge_index,
        borrow_managed=borrow,
      )
      guard read is Ok(read) &&
        @execution.producer_read_original_output(read) is Some(result) &&
        @execution.completed_output_matches_port(result, producer, target) &&
        @execution.completed_row_count(result) == 3 else {
        return Err(MissingOutput)
      }
      let before = @resources.ledger_usage(ledger)
      for index in 0..<3 {
        guard @execution.completed_output_row_wire(
            result, index, 10000, 1000, 100,
          )
          is Ok(wire) &&
          wire ==
          original_keyed_version_row(index, ["name", "resource", "version"]) else {
          return Err(MissingOutput)
        }
      }
      // A second observation is a borrow of the same output, not another
      // producer admission or a new physical Source attempt.
      guard @strategy.captured_task_input(
          run,
          task,
          100,
          4096,
          input_index=slot,
          data_index=edge_index,
          borrow_managed=borrow,
        )
        is Ok(same) &&
        @execution.producer_read_same_binding(read, same) &&
        @resources.ledger_usage(ledger) == before else {
        return Err(Fenced)
      }
      selected.val = Some(read)
      Ok(())
    }),
    prepare_task=None,
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let result = drive_scheduled_local_task_execution(
    scope,
    128,
    authorize,
    () => 0.0,
    () => true,
  )
  guard result is Err((failure, _)) else {
    fail("the selected left input must stop before Lookup IO")
  }
  assert_true(reached.val)
  assert_true(local_values_execution_failure_issue(failure).primary() is Fenced)
  assert_false(@strategy.captured_task_completed(run, task))
  assert_eq(
    @resources.ledger_usage(ledger).transferred_bytes,
    page.length().to_int64(),
  )
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  let (read, rows, capture) = opened.val.unwrap()
  assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read).unwrap()
  assert_true(retire_installed_managed_run(owner) is Err(Resource(Unavailable)))
  assert_true(@row_source_host.row_capture_source(capture) is Err(_))
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.held_bytes, 0L)
  assert_eq(after.reserved_retention_bytes, 0L)
  assert_eq(after.reserved_execution_bytes, 0L)
  assert_eq(after.live_reservations, 0)
  assert_eq(@resources.ledger_usage(root), root_before)
  @resources.report_imported_child_ledger(frame).unwrap()
  @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
// Authored version-history rows in an ordinary Relation Source. No FILES
// listing receipt admits contradictory observations for the same Resource.
fn original_keyed_version_row(index : Int32, columns : Array[String]) -> String {
  let fields = columns.map(name => {
    let value = match name {
      "name" => "\"" + ["a", "b", "c"][index] + "\""
      "resource" => original_keyed_child_resource(0)
      "version" => if index == 1 { "\"v2\"" } else { "\"v1\"" }
      "media_type" => "\"application/pdf\""
      "modified_at" => "null"
      "path" => "\"same.pdf\""
      "size_bytes" => "8"
      _ => abort("unexpected authored version Source column")
    }
    "\"" + name + "\":" + value
  })
  "{" + fields.join(",") + "}"
}

///|
fn original_versioned_keyed_page(
  plan : ClientInstalledManagedCapturePlan,
  direct_index : Int32,
) -> (Bytes, @admitted.ReferenceIssuer) {
  let acquisition = prepared_installed_managed_capture_acquisition(
    plan, direct_index,
  ).unwrap()
  let columns = @row_source_host.row_acquisition_columns(acquisition)
  let page = @utf8.encode(
    "[" +
    [2, 0, 1].map(index => original_keyed_version_row(index, columns)).join(",") +
    "]",
  )
  let permits = wire => wire == original_keyed_child_resource(0)
  let issuer = @admitted.bind_reference_issuer(
    (_, wire) => permits(wire),
    permits,
  )
  (page, issuer)
}

///|
priv struct OriginalVersionedKeyedPath {
  source_decision : Int32
  source_read : Int32
  predecessor : Int32
  consumer : Int32
  edge : Int32
  input : Int32
}

///|
fn original_versioned_keyed_path(
  graph : @strategy.CheckedDAG,
  keyed : @publication_host.ClientKeyedAcquisition,
) -> OriginalVersionedKeyedPath raise {
  let (lookup, right, decisions) = @publication_host.bound_client_keyed_source_port(
    keyed, graph,
  ).unwrap()
  guard decisions.lookup_left_acquisitions(lookup) is Some([source_decision]) &&
    decisions.at(source_decision) is Some(source) &&
    source.direct_read_index() is Some(source_read) else {
    fail("the Lookup must receive the original Direct Source lineage")
  }
  let (_, consumer, join) = @publication_host.client_keyed_acquisition_coordinates(
    keyed,
  ).unwrap()
  assert_eq(consumer, right.consumer)
  let operand = @graph.checked_operand_provenance(graph, consumer, join, 0).unwrap()
  let edge = operand.operand_edge(graph, consumer).unwrap()
  let input = operand.operand_slot().unwrap()
  let data = @strategy.graph_data_at(graph, edge).unwrap()
  assert_eq(@strategy.data_edge_input(data), input)
  assert_not_eq(input, right.input)
  {
    source_decision,
    source_read,
    predecessor: @strategy.data_edge_producer(data),
    consumer,
    edge,
    input,
  }
}
