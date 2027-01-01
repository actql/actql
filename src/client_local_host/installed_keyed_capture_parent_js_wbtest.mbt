///|
// Actual Request check/compiler/adoption and unknown-row Source declaration.
// Currentness and physical installation are component ports, not public ACKs.
fn keyed_capture_parent_fixture(
  current~ : () -> Bool = () => true,
  computed_left~ : Bool = false,
  named_left~ : Bool = false,
) -> (
  ClientRequestPreparation[Array[Int32]],
  ClientInstalledManagedRun,
  ClientInstalledManagedCapturePlan,
  @row_source_host.RowDeclaration,
  @publication_host.ClientKeyedAcquisition,
) raise {
  let (declaration, wire) = original_keyed_declaration_environment(
    relation_versions=true,
  )
  guard @json.parse(wire) is Object(body) &&
    body.get("evidence_bundle_cid") is Some(String(environment_cid)) else {
    fail("original environment identity")
  }
  let environment = @publication_host.admit_client_check_environment(
    wire,
    environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"keyed-parent","stages":[{"id":"read","inputs":{"contents":{"connector":"content-fixture","resource":"contents"},"files":{"connector":"content-fixture","resource":"files"}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"selected"},{"join":{"left":"selected","with":"contents","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"name":"left.name","content":"right.content"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["name","content"]}}}],"results":{"rows":{"from":{"stage":"read","result":"rows"}}}}
  let document = if named_left {
    (
      #|{"version":"actql/0.1","id":"keyed-parent-named-left","stages":[{"id":"listing","inputs":{"files":{"connector":"content-fixture","resource":"files"}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["name","resource","version"]}}},{"id":"read","inputs":{"selected":{"result":{"stage":"listing","result":"rows"}},"contents":{"connector":"content-fixture","resource":"contents"}},"steps":[{"join":{"left":"selected","with":"contents","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"name":"left.name","content":"right.content"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["name","content"]}}}],"results":{"rows":{"from":{"stage":"read","result":"rows"}}}}
    )
  } else if computed_left {
    document.replace(
      old="{\"join\":{\"left\":\"selected\"",
      new="{\"from\":\"selected\",\"derive\":{\"resource_key\":{\"field\":\"resource\"}},\"as\":\"derived\"},{\"join\":{\"left\":\"derived\"",
    )
  } else {
    document
  }
  let (parent, child, _, input) = registration_parent_fixture(
    current~,
    text=document,
    environment=Some(environment),
  )
  guard finish_program_check_preparation(child) is @checked.Checked(_) else {
    fail("unknown-row keyed Source must check")
  }
  let prepared = compile_program_check_preparation(
    child,
    @publication_host.client_standard_program_preparation_limits(),
  )
  assert_true(
    physical_equal(
      continue_request_program_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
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
  (parent, owner, plan, declaration, keyed)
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
test "managed keyed Source borrows its original Request Ledger without another whole-budget quote" {
  let (parent, owner, plan, declaration, keyed) = keyed_capture_parent_fixture()
  assert_true(
    @publication_host.client_keyed_lookup_capacity(keyed, 4096, 100000).unwrap().0
    is None,
  )
  let (read, _, acquisition, capacity) = begin_installed_managed_capture_source_read(
    owner,
    plan.prepared,
    plan.request,
    declaration,
    0,
  ).unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  let ledger = prepare_installed_managed_run_ledger(
    owner,
    plan.prepared,
    plan.request,
    [capacity],
    [4096L],
    [2048L],
    plan.installed_contracts,
    plan.values_body,
    plan.fragment_body,
    plan.ordered_body,
  ).unwrap()
  assert_true(physical_equal(ledger, parent.ledger))
  assert_eq(@resources.ledger_usage(ledger), before)
  let foreign = installed_row_capture_capacity(acquisition).unwrap()
  assert_true(
    prepare_installed_managed_run_ledger(
      owner,
      plan.prepared,
      plan.request,
      [foreign],
      [4096L],
      [2048L],
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    )
    is Err(ForeignOriginal),
  )
  let other_request = @publication_host.prepare_source_free_client_request_identity(
    plan.prepared,
    "sha256:" + "b".repeat(64),
    "foreign-keyed-parent",
  ).unwrap()
  assert_true(
    prepare_installed_managed_run_ledger(
      owner,
      plan.prepared,
      other_request,
      [capacity],
      [4096L],
      [2048L],
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    @resources.reserve_capacity(
      ledger,
      @resources.ledger_limits(ledger).retained_bytes + 1L,
      0L,
    )
    is Err(_),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
fn capture_keyed_parent_listing(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  declaration : @row_source_host.RowDeclaration,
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
  let issuer = @admitted.bind_reference_issuer((_, _) => false, _ => false)
  // This fixture selected 2048 execution bytes above. Its page cannot borrow
  // the separate 4096-byte transfer allowance as execution backing.
  @row_source_host.begin_row_run(
    rows,
    2048,
    3,
    3,
    reference_issuer=Some(issuer),
  ).unwrap()
  let bytes = @utf8.encode("[]")
  let charged = @row_source_host.charge_row_run_page(rows, bytes).unwrap()
  @row_source_host.accept_charged_row_run_page(rows, charged, bytes).unwrap()
  |> ignore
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
test "managed keyed Host retains the original configuration and rejects a foreign Ledger" {
  let (parent, owner, plan, declaration, keyed) = keyed_capture_parent_fixture()
  let (_, dag, sequences) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let graph = @strategy.captured_dag_graph(dag)
  assert_true(physical_equal(graph, plan.graph))
  assert_true(physical_equal(@strategy.captured_dag_ledger(dag), parent.ledger))
  assert_true(physical_equal(sequences, plan.sequences))
  assert_true(
    owner.source_free_captured is Some(original) &&
    physical_equal(original, dag),
  )
  let (lookup_index, slot, decisions) = @publication_host.bound_client_keyed_source_port(
    keyed, graph,
  ).unwrap()
  let left_inputs = decisions.lookup_left_acquisitions(lookup_index).unwrap()
  guard left_inputs is [left_index] &&
    decisions.at(left_index) is Some({ delivery: Completed(port, _), .. }) else {
    fail("expected the bound Direct input of the original Lookup")
  }
  let pending = () => {
    @publication_host.client_pending_bound_lookup_ports(dag, slot.consumer)
  }
  assert_true(
    pending().collect() is [(original, receiving)] &&
    original == lookup_index &&
    physical_equal(receiving, slot),
  )
  assert_true(
    @publication_host.client_pending_bound_lookup_ports(dag, port.task).next()
    is None,
  )
  assert_true(
    @strategy.borrow_bound_keyed_left_input(
      dag,
      lookup_index,
      _ => None,
      1000,
      4096,
      borrow_managed=None,
    )
    is Err(NotReady),
  )
  assert_true(
    @strategy.borrow_bound_keyed_left_input(
      dag,
      left_index,
      _ => None,
      1000,
      4096,
      borrow_managed=None,
    )
    is Err(ForeignCapture),
  )
  let (read, rows, capture) = capture_keyed_parent_listing(
    owner, plan, declaration,
  )
  complete_installed_pending_source_capture(
    owner,
    dag,
    port.task,
    left_index,
    OriginalRows(capture),
  ).unwrap()
  assert_true(@strategy.captured_task_completed(dag, port.task))
  let borrowed = @strategy.borrow_bound_keyed_left_input(
    dag,
    lookup_index,
    _ => None,
    1000,
    4096,
    borrow_managed=None,
  ).unwrap()
  let same = @strategy.borrow_bound_keyed_left_input(
    dag,
    lookup_index,
    _ => None,
    1000,
    4096,
    borrow_managed=None,
  ).unwrap()
  assert_true(@execution.producer_read_same_binding(borrowed, same))
  let (_, task, join) = @publication_host.client_keyed_acquisition_coordinates(
    keyed,
  ).unwrap()
  assert_true(
    @strategy.captured_keyed_prefix_input_matches(dag, task, join, 0, borrowed),
  )
  assert_false(
    @strategy.captured_keyed_prefix_input_matches(dag, task, join, 1, borrowed),
  )
  let (compiled, definition) = keyed_capture_parent_compiled(plan.prepared)
  let make_left = () => {
    @publication_host.prepare_client_query_bound_keyed_left(
      plan.prepared,
      compiled,
      definition,
      keyed,
      dag,
      lookup_index,
      [@row_source_host.row_capture_input(capture).unwrap()],
      _ => None,
      sequences[slot.consumer],
      1000,
      4096,
      _ => None,
    ).unwrap()
  }
  let foreign = @resources.create_ledger(
    @resources.ledger_limits(parent.ledger),
  ).unwrap()
  let wrong = @publication_host.start_client_keyed_lookup_input(
    make_left(),
    foreign,
    4096,
    100000,
  ).unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    @publication_host.complete_client_keyed_lookup_dag_input(
      wrong, dag, lookup_index,
    )
    is Err(ForeignLeft),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  assert_true(
    pending().collect() is [(original, receiving)] &&
    original == lookup_index &&
    physical_equal(receiving, slot),
  )
  assert_false(
    @strategy.captured_task_has_prepared_supplied_input(
      dag,
      slot.consumer,
      slot.input,
    ),
  )
  @publication_host.stop_client_keyed_lookup_input(wrong)
  while !@publication_host.cleanup_client_keyed_lookup_input(wrong, 10).unwrap() {

  }
  assert_eq(@resources.ledger_usage(foreign).live_reservations, 0)
  let lookup = @publication_host.start_client_keyed_lookup_input(
    make_left(),
    parent.ledger,
    4096,
    100000,
  ).unwrap()
  @publication_host.complete_client_keyed_lookup_dag_input(
    lookup, dag, lookup_index,
  ).unwrap()
  assert_true(pending().next() is None)
  assert_true(
    @strategy.captured_task_has_prepared_supplied_input(
      dag,
      slot.consumer,
      slot.input,
    ),
  )
  let repeated_open = Ok(
    open_installed_managed_pending_capture_host(
      owner,
      plan.prepared,
      plan.request,
      keyed=Some(keyed),
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(repeated_open is Err(Managed(AlreadyBound)))
  @strategy.stop_captured_dag(dag)
  assert_true(
    @strategy.borrow_bound_keyed_left_input(
      dag,
      lookup_index,
      _ => None,
      1000,
      4096,
      borrow_managed=None,
    )
    is Err(Stopped),
  )
  @publication_host.stop_client_keyed_lookup_input(lookup)
  while !@publication_host.cleanup_client_keyed_lookup_input(lookup, 10).unwrap() {

  }
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
async test "installed task scope awaits the original keyed input before starting Compute" {
  drive_keyed_capture_parent(computed_left=false)
}

///|
async test "installed Pure Lookup borrows its completed Compute left without another Direct receipt" {
  drive_keyed_capture_parent(computed_left=true)
}

///|
async test "installed Pure Lookup and the consumer share the named Result handoff Reader" {
  drive_keyed_capture_parent(computed_left=false, named_left=true)
}

///|
async fn drive_keyed_capture_parent(
  computed_left~ : Bool,
  named_left~ : Bool = false,
) -> Unit {
  let (parent, owner, plan, declaration, keyed) = keyed_capture_parent_fixture(
    computed_left~,
    named_left~,
  )
  let (setup, run, _) = open_installed_managed_pending_capture_host(
    owner,
    plan.prepared,
    plan.request,
    keyed=Some(keyed),
  )
  let events : Array[String] = []
  let opened = Ref(None)
  let lookup = Ref(None)
  let graph = @strategy.captured_dag_graph(run)
  let (lookup_index, slot, decisions) = @publication_host.bound_client_keyed_source_port(
    keyed, graph,
  ).unwrap()
  let task = slot.consumer
  guard decisions.lookup_left_acquisitions(lookup_index) is Some([left_index]) &&
    decisions.at(left_index) is Some({ delivery: Completed(source, _), .. }) else {
    fail("expected the original Direct receipt")
  }
  let direct_index = decisions
    .at(left_index)
    .unwrap()
    .direct_read_index()
    .unwrap()
  let (_, _, join) = @publication_host.client_keyed_acquisition_coordinates(
    keyed,
  ).unwrap()
  let provenance = @graph.checked_operand_provenance(graph, task, join, 0).unwrap()
  let left_edge_index = provenance.operand_edge(graph, task).unwrap()
  let left_slot = provenance.operand_slot().unwrap()
  let left_edge = @strategy.graph_data_at(graph, left_edge_index).unwrap()
  assert_eq(@strategy.data_edge_input(left_edge), left_slot)
  let predecessor = @strategy.data_edge_producer(left_edge)
  if computed_left {
    assert_true(source.task < predecessor)
  } else if !named_left {
    assert_eq(predecessor, source.task)
  }
  let incoming = @graph.graph_result_input_port(graph, left_edge_index)
    .unwrap()
    .map(port => {
      guard provenance.result_imports() is [original] else {
        fail("expected the original Result import at the Lookup operand")
      }
      assert_eq(original.edge_index, left_edge_index)
      assert_true(physical_equal(original.port, port))
      assert_eq(
        @publication_host.client_whole_unit_result_import_edge(
          run,
          task,
          original.ordinal,
        ),
        Some(left_edge_index),
      )
      left_edge_index
    })
  assert_eq(incoming is Some(_), named_left)
  let ledger = parent.ledger
  let reservation = @resources.reserve_capacity(ledger, 0L, 0L).unwrap()
  let reserved = Ref((0L, 0L))
  let loan : Ref[
    (
      @strategy.CapturedCompletedUnitResults,
      LocalWholeUnitResultExport,
      @strategy.CapturedCompletedUnitResultHandoff,
      Int32,
      @execution.ProducerRead,
    )?,
  ] = Ref(None)
  let check_reader = fn(
    edge : Int32,
  ) -> Result[Unit, LocalValuesExecutionIssue] {
    guard loan.val is Some((_, _, handoff, input, registered)) &&
      @strategy.captured_task_input(run, task, 128, 4096, input_index=input)
      is Ok(read) &&
      physical_equal(read, registered) &&
      @strategy.captured_completed_unit_result_input_matches(
        handoff, edge, read,
      ) else {
      return Err(MissingOutput)
    }
    Ok(())
  }
  let (compiled, definition) = keyed_capture_parent_compiled(plan.prepared)
  let receive : async (
    @publication_host.ClientKeyedLeftRead,
    Array[@row_source_host.RowCapturedInput],
    @resources.Ledger,
  ) -> Result[
    @publication_host.ClientKeyedLookupInput,
    LocalValuesExecutionIssue,
  ] noraise = async fn(left, captures, ledger) noraise {
    @async.pause()
    guard events == ["direct"] &&
      @strategy.captured_task_completed(run, source.task) &&
      @strategy.captured_task_completed(run, predecessor) &&
      @strategy.next_captured_task(run) == Some(task) &&
      physical_equal(@strategy.captured_dag_ledger(run), ledger) &&
      captures is [input] &&
      @row_source_host.row_captured_input_live_capture(input) is Some(capture) &&
      installed_pending_source_capture_original(owner, direct_index)
      is Some(expected) &&
      physical_equal(capture, expected) &&
      @row_source_host.row_capture_source(capture) is Ok(_) else {
      return Err(Fenced)
    }
    if incoming is Some(edge) && check_reader(edge) is Err(_) {
      return Err(MissingOutput)
    }
    let assembled = @publication_host.start_client_keyed_lookup_input(
      left, ledger, 4096, 100000,
    ).map_err(_ => Fenced)
    if assembled is Ok(original) {
      lookup.val = Some(original)
      events.push("keyed")
    }
    assembled
  }
  let scope = prepare_installed_pending_source_scope(
    owner,
    plan.prepared,
    plan.request,
    setup,
    64,
    1000,
    () => true,
    async fn(slot, original, ledger) noraise {
      @async.pause()
      guard slot.task == source.task &&
        physical_equal(original, owner) &&
        physical_equal(parent.ledger, ledger) else {
        return Err(Fenced)
      }
      let value = capture_keyed_parent_listing(owner, plan, declaration) catch {
        _ => return Err(Fenced)
      }
      opened.val = Some((value.0, value.1))
      events.push("direct")
      Ok((OriginalRows(value.2), ()))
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
      receive,
      refuse: _ => Fenced,
    }),
    scheduled_model=None,
    prepare_source_predecessors=incoming.map(edge => {
      (next, selected) => {
        if next != task {
          return Ok(())
        }
        guard loan.val is None &&
          @strategy.pin_captured_completed_unit_results(run, 0, 1, 128)
          is Ok(pins) else {
          return Err(MissingOutput)
        }
        let exported = prepare_local_unit_result_export(
          selected,
          owner,
          plan.request,
          0,
          pins,
          0,
          64,
          1000,
          quote => {
            grow_unit_export_fixture_capacity(
              ledger, reservation, reserved, quote,
            )
            is Ok(_)
          },
        )
        guard exported is Ok(view) &&
          view.handoff() is Some(handoff) &&
          @strategy.retain_captured_completed_unit_result_input(
            handoff, edge, 128, 4096,
          )
          is Ok((input, read)) &&
          input == left_slot else {
          return Err(MissingOutput)
        }
        loan.val = Some((pins, view, handoff, input, read))
        Ok(())
      }
    }),
    prepare_task=incoming.map(edge => {
      (next, _) => if next == task { check_reader(edge) } else { Ok(()) }
    }),
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let (executed, _) = drive_scheduled_local_task_execution(
    scope,
    128,
    authorize,
    () => 0.0,
    () => true,
  ).unwrap()
  assert_eq(executed.rows().unwrap(), [])
  assert_eq(events, ["direct", "keyed"])
  assert_true(@strategy.captured_task_completed(run, task))
  assert_true(
    @publication_host.complete_client_keyed_lookup_dag_input(
      lookup.val.unwrap(),
      run,
      lookup_index,
    )
    is Err(_),
  )
  assert_true(executed.close())
  if loan.val is Some((pins, view, handoff, _, read)) {
    view.close()
    assert_true(@strategy.release_captured_completed_unit_results(pins))
    assert_false(
      @strategy.captured_completed_unit_result_input_retained(
        handoff,
        incoming.unwrap(),
        read,
      ),
    )
  }
  @resources.settle_capacity(ledger, reservation).unwrap()
  @publication_host.stop_client_keyed_lookup_input(lookup.val.unwrap())
  while !@publication_host.cleanup_client_keyed_lookup_input(
          lookup.val.unwrap(),
          10,
        ).unwrap() {

  }
  let (read, rows) = opened.val.unwrap()
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}
