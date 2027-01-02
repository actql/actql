///|
fn whole_serialization_bound_fixture(
  text : String,
) -> (
  ClientRequestPreparation[Array[Int32]],
  @publication_host.PreparedClientProgram,
  ClientInstalledSequenceContracts,
  Int32,
  @execution.GeneratedSequence,
) raise {
  let (parent, _, prepared, _) = request_whole_source_fixture(
    text~,
    reserve_plan=false,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("the checked Whole Serialization occurrence")
  }
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let original = contracts.original
  let sequence = prepare_serialization_prefix_sequence(
    prepared,
    task,
    step,
    contracts,
    original.values_body,
    original.fragment_body,
    original.ordered_body,
    true,
    true,
    None,
  ).unwrap()
  (parent, prepared, contracts, task, sequence)
}

///|
fn whole_serialization_settled_input(
  sequence : @execution.GeneratedSequence,
  port : Int32,
  count : Int32,
  first~ : Int32 = 1,
) -> @local.ManagedProviderInput {
  let owner = @execution.generated_sequence_owner(sequence)
  let captured = @execution.capture_input(
    owner,
    port,
    Array::makei(count, row => {
      funded_value_cursor("{\"id\":" + (row + first).to_string() + "}")
    }),
    max_rows=count,
    {
      max_nodes: 10000,
      max_depth: 20,
      max_text_bytes: 10000,
      max_work: 100000,
    },
  ).unwrap()
  @local.managed_provider_supplied_relation_input(
    @execution.prepare_supplied_relation_read(owner, port, captured, () => true).unwrap(),
  )
}

///|
fn settled_whole_serialization_row_bound(
  sequence : @execution.GeneratedSequence,
  upstream : Array[ClientSerializationUpstream],
  inputs : Array[Array[@local.ManagedProviderInput]],
) -> (Int32, Bool)? {
  let prepared = @lower.bound_preparation(
    @execution.generated_sequence_owner(sequence),
  )
  let count = @lower.preparation_input_count(prepared)
  let ports : Array[Int32?] = Array::make(count, None)
  let bound_ports = Array::make(count, false)
  let mut peak = 0
  let mut complete = true
  if upstream.is_empty() {
    guard inputs is [direct] else { return None }
    for input in direct {
      guard input is @local.SuppliedRelationInput(read) else { return None }
      let rows = @execution.supplied_relation_read_row_count(read)
      let port = @execution.supplied_relation_read_input_index(read)
      guard bound_ports.get(port) == Some(false) else { return None }
      bound_ports[port] = true
      ports[port] = Some(rows)
      peak = Int32::max(peak, rows)
    }
  } else {
    guard inputs.length() == upstream.length() else { return None }
    for index, producer in upstream {
      let (input_peak, row_at) = match inputs[index] {
        [@local.SuppliedRelationInput(read)] => {
          let port = @execution.supplied_relation_read_input_index(read)
          let rows = @execution.supplied_relation_read_row_count(read)
          (rows, input => if input == port { Some(rows) } else { None })
        }
        [] => (0, _ => None)
        _ => return None
      }
      let (source_peak, source_complete, bound) = terminal_serialization_prefix_row_bound(
        producer.sequence,
        row_at,
        input_peak,
        output=Some(producer.target),
      )
      complete = complete && source_complete && bound is Some(_)
      peak = Int32::max(peak, source_peak)
      guard bound_ports.get(producer.input) == Some(false) else { return None }
      bound_ports[producer.input] = true
      ports[producer.input] = bound
    }
  }
  let (peak, terminal_complete, _) = terminal_serialization_prefix_row_bound(
    sequence,
    port => ports.get(port).bind(value => value),
    peak,
  )
  Some((peak, complete && terminal_complete))
}

///|
let whole_unpivot_serialization_document : String =
  #|{"version":"actql/0.1","id":"whole-unpivot","stages":[{"id":"main","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"from":"remote","derive":{"first":{"field":"id"},"second":{"field":"id"}},"as":"selected"},{"unpivot":{"columns":["first","second"],"keep":["id"],"name_column":"metric","value_column":"value"},"as":"reshaped"},{"assert_rows":{"unique_by":["id","metric"]}},{"serialize":{"format":"jsonl","fields":["id","metric","value"],"name":"rows.jsonl","order_by":[{"id":"asc"},{"metric":"asc"}],"bounds":{"max_rows":100,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}

///|
async fn assert_whole_unpivot_jsonl(
  input : @publication_host.ClientSerializationInput,
  source_rows : Int32,
) -> Unit {
  let bytes : Array[Byte] = []
  let (written, _) : (
    Result[
      @publication.ContentByteCompletion,
      @publication_host.ClientSerializationWriteIssue[Unit],
    ],
    Int32,
  ) = @publication_host.write_client_serialization_input(
    input,
    100000,
    () => false,
    chunk => {
      for byte in chunk {
        bytes.push(byte)
      }
      Ok(())
    },
  )
  let original = whole_unpivot_expected_jsonl(source_rows)
  assert_eq(Bytes::from_array(bytes), original)
  let generated = written.unwrap()
  assert_eq(generated.row_count, source_rows * 2)
  assert_eq(generated.content_cid, "sha256:" + @sha.hex(original))
}

///|
fn whole_unpivot_expected_jsonl(rows : Int32) -> Bytes {
  let expected = StringBuilder()
  for row in 1..<=rows {
    expected.write_string(
      "{\"id\":\{row},\"metric\":\"first\",\"value\":\{row}}\n",
    )
    expected.write_string(
      "{\"id\":\{row},\"metric\":\"second\",\"value\":\{row}}\n",
    )
  }
  @utf8.encode(expected.to_string())
}

///|
async test "Whole Serialization bounds both sides of the original 100-row UNPIVOT ceiling" {
  let text = whole_unpivot_serialization_document
  let (parent, prepared, _, task, sequence) = whole_serialization_bound_fixture(
    text,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(_, step)] else {
    fail("the original serializer")
  }
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    100,
    8192,
    100000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  for (count, expected) in [(50, 100), (51, 102)] {
    let input = whole_serialization_settled_input(sequence, 0, count)
    let (admitted_rows, complete) = settled_whole_serialization_row_bound(
      sequence,
      [],
      [[input]],
    ).unwrap()
    assert_true(complete)
    assert_eq(admitted_rows, expected)
    let plan = client_local_capacity_plan(
      [sequence],
      admitted_rows,
      scalar_values=true,
      metered_rows=Some(admitted_rows),
      serialization_prefix=Some(component.barrier),
    )
    let provider = @local.local_bounded_relation_provider(
      plan.execution,
      plan.measurement,
      sequence,
    ).unwrap()
    let capacity = @local.managed_provider_capacity(provider, sequence).unwrap()
    let ledger = @resources.create_ledger({
      planning_work: 10000,
      attempts: 1,
      holdings: 0,
      transfer_bytes: 0L,
      retained_bytes: 536870912L,
      execution_bytes: 536870912L,
    }).unwrap()
    let prefix = start_serialization_prefix_provider(
      sequence,
      provider,
      capacity,
      [input],
      plan.execution,
      plan.measurement,
      ledger,
      None,
    ).unwrap()
    let completion = finish_serialization_prefix_for_test(prefix)
    assert_eq(@execution.completed_row_count(completion), expected)
    let encoder = @publication_host.start_client_serialization_encoder(
      component.barrier,
      max_rows=100,
      max_bytes=8192,
      max_value_nodes=4096,
      max_value_depth=16,
      max_frames=100,
    ).unwrap()
    let encoding = @publication_host.bind_client_serialization_input_read(
      component.barrier,
      @execution.prepare_serialization_input_read(component.barrier, completion).unwrap(),
      encoder,
      None,
    )
    if count == 50 {
      let input = encoding.unwrap()
      assert_eq(@publication_host.client_serialization_input_rows(input), 100)
      assert_whole_unpivot_jsonl(input, count)
    } else {
      assert_true(encoding is Err(RowLimit))
    }
    @publication.cancel_content_byte_encoder(encoder)
    assert_true(cleanup_client_serialization_prefix(prefix).unwrap())
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  assert_true(
    terminal_serialization_prefix_row_bound(sequence, _ => None, 0)
    is (_, false, None),
  )
  assert_true(
    terminal_serialization_prefix_row_bound(
      sequence,
      _ => Some(1073741824),
      1073741824,
    )
    is (1073741824, false, None),
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
async fn assert_scheduled_whole_content(
  text : String,
  expected : Bytes,
  adopted_rows~ : Int32,
  source_rows~ : Int32,
  expected_rows~ : Int32,
  name~ : String,
  environment_wire~ : String = source_query_original_environment,
  one_short~ : Bool = false,
) -> Unit {
  let text = text.replace(
    old="\"resource\":\"records\"",
    new="\"resource\":\"records\",\"request\":{\"dataset\":\"bounds\"}",
  )
  // Use a bounded Source request whose checked policy already retains the
  // unknown provenance that authored relation operations can introduce.
  let schema =
    #|{"id":{"nullable":false,"type":"number"}}
  let declaration = @row_source_host.generate_relation_row_declaration(
    "pure-provider",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        schema_wire: schema,
        schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema)),
        request_schema_wire: Some(
          (
            #|{"additional_properties":false,"fields":{"dataset":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"}
          ),
        ),
        facts_wire: None,
        acquisition_wire: None,
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 1,
    },
  ).unwrap()
  let program_limits = @publication_host.client_standard_program_preparation_limits()
  let (parent, child, _, input) = registration_parent_fixture(
    text~,
    environment=Some(pure_provider_environment(declaration, environment_wire~)),
    computation_limits=Some(
      (
        program_limits,
        @publication_host.client_standard_effect_computation_limits(),
      ),
    ),
  )
  match finish_program_check_preparation(child) {
    @checked.Checked(_) => ()
    @checked.NeedsInputs(_) =>
      fail("the checked Whole Source requires another input")
    @checked.Rejected(diagnostic) => {
      let cause : Error = @checked.diagnostic_cause(diagnostic)
      fail(
        "the original scoped Whole Source was rejected: " +
        @debug.render(Repr(cause), max_depth=20),
      )
    }
  }
  let prepared = compile_program_check_preparation(child, program_limits)
  continue_request_program_preparation(parent, input).unwrap() |> ignore
  let compilation_limits = request_program_compilation_limits(parent, input)
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "whole-serialization-growth",
  ).unwrap()
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("the original serializer")
  }
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    102,
    8192,
    100000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    contracts,
    manifests=request_program_module_manifests(),
    compilation_limits~,
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    @publication_host.client_request_authority_scope_cid(request),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "whole-serialization", "same-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let content : Ref[(ClientLocalContentStep, ClientSerializationOutputDemand)?] = Ref(
    None,
  )
  let returns = Ref(0)
  let ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => {
        returns.val += 1
        Ok(true)
      },
    },
    retain: (step, demand) => {
      guard content.val is None else { return false }
      content.val = Some((step, demand))
      true
    },
  }
  let ledger = parent.ledger
  let capacity = parent.program_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  // Fund only the scheduled demand construction here. The original Run
  // owns the later Source and Task reservations once this blocker is returned.
  let demand_execution = request_serialization_output_execution_controls +
    terminal_result_construction
  let execution_limit = @resources.ledger_limits(ledger).execution_bytes
  let available = demand_execution - (if one_short { 1L } else { 0L })
  let reservation = @resources.reserve_capacity(
    ledger,
    0L,
    execution_limit - before.1 - available,
  ).unwrap()
  let funded = @resources.ledger_usage(ledger)
  assert_eq(execution_limit - funded.reserved_execution_bytes, available)
  let selected : Result[
    ClientInstalledContentProvider,
    ClientRequestCapturePlanIssue,
  ] = Ok(
    prepare_request_terminal_content_provider(
      parent,
      input,
      prepared,
      (request, compiled, definition),
      contracts,
      ports,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_eq(@resources.ledger_usage(ledger).attempts, funded.attempts)
  assert_true(content.val is None)
  assert_eq(returns.val, 0)
  @resources.settle_capacity(ledger, reservation).unwrap()
  let extents = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  if one_short {
    assert_true(
      selected is Err(Module(Preparation(Capacity(Resource(ExecutionLimit))))),
    )
    assert_eq(extents, before)
    assert_true(parent.phase == ContentPlanReserved)
    assert_true(parent.program_captured is None)
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    return
  }
  let terminal = selected.unwrap()
  assert_eq(extents.1, before.1 + demand_execution)
  guard reserve_request_file_source_inputs(parent, input, request).unwrap()
    is (selection, [@sourceviews.WholeInputRoute(whole)]) else {
    fail("the scheduled Content must use the original Whole Read")
  }
  let source = prepare_installed_whole_source_capacity(
    prepared,
    whole,
    declaration,
    contracts,
    installed_row_input_policy(adopted_rows, 8192, 8192, 2, 5000),
    None,
    selection=Some(selection),
  ).unwrap()
  let (values, fragment, ordered) = installed_sequence_bodies(contracts)
  prepare_request_installed_capture_inventory(
    parent,
    input,
    prepared,
    request,
    contracts,
    values,
    fragment,
    ordered,
    selection,
    () => Ok(({ queries: [], whole: [source], }, [8192L], [8192L])),
    manifests=request_program_module_manifests(),
    retained_output=false,
    provider_factory=_ => [],
    original_run=Some((request, compiled, definition)),
    terminal_content=Some(terminal),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  let run = begin_request_program_managed_run(parent, request).unwrap()
  let (read, original, acquisition, selected_source) = begin_installed_managed_whole_source_read(
    run, prepared, request, declaration,
  ).unwrap()
  assert_true(physical_equal(original, whole))
  assert_true(physical_equal(selected_source, source))
  let rows = start_installed_whole_source_read_rows(
    read,
    acquisition,
    "scheduled-whole-content",
    _ => true,
    8192L,
    8192L,
  ).unwrap()
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  @row_source_host.begin_row_run_with_page_limits(
    rows,
    limits.page,
    limits.max_rows,
  ).unwrap()
  let payload = @utf8.encode(
    "[" +
    Array::makei(source_rows, index => {
      "{\"id\":" + (index + 1).to_string() + "}"
    }).join(",") +
    "]",
  )
  let charge = @row_source_host.charge_row_run_page(rows, payload).unwrap()
  assert_eq(
    @row_source_host.accept_charged_row_run_page(rows, charge, payload).unwrap(),
    source_rows,
  )
  @row_source_host.finish_row_run(rows).unwrap()
  @row_source_host.begin_row_capture(rows).unwrap()
  let mut ready = false
  for _ in 0..<1000 {
    if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
      ready = true
      break
    }
  }
  assert_true(ready)
  let receipt = capture_installed_whole_source_read(read).unwrap()
  let original_source = @row_source_host.row_capture_source(receipt).unwrap()
  let export_limits = original_keyed_content_workspace().export_limits
  let authority = @publication_host.client_request_authority_scope_cid(request)
  let started_at = "2026-10-31T00:00:00.000Z"
  let completed_at = "2026-10-31T00:00:01.000Z"
  let identity = @query.identify_captured_source_relation(
    original_source,
    source_rows,
    export_limits.values,
    export_limits.payload_wire,
    export_limits.logical_wire,
    export_limits.schema,
    export_limits.max_batch_bytes,
  ).unwrap()
  let logical = @publication_host.issue_captured_whole_source_input_logical(
    @publication_host.prepared_client_graph(prepared),
    original_source,
    identity,
    original,
  ).unwrap()
  let facts = @row_source_host.row_input_acquisition_facts(acquisition)
  let source_evidence = @row_source_host.issue_row_input_source_evidence(
    acquisition,
    receipt,
    identity,
    logical,
    authority,
    facts.source_data_policy_cid,
    completed_at,
  ).unwrap()
  let (setup, _, _) = open_installed_managed_capture_host(
    run,
    prepared,
    request,
    [original_source],
  )
  let foreign_compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "c".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let foreign_definition = @publication_host.issue_client_compiled_run_definition(
    foreign_compiled, "whole-serialization", "same-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let observed : Ref[Error?] = Ref(None)
  let settlements = Ref(0)
  let scope = prepare_retained_file_fixture_scope(
    run,
    prepared,
    request,
    setup,
    256,
    100000,
    () => true,
    scheduled_model=Some((selected, operations) => {
      if selected != task {
        return None
      }
      Some(quantum => {
        let progress = match (operations.advance)(quantum) {
          Ok(value) => value
          Err(issue) => return Err(Driver(issue))
        }
        if progress.complete {
          return Ok(ModelComplete)
        }
        if progress.settlement is Some(1) {
          return Ok(
            ModelAwaitPhysical(() => {
              settlements.val += 1
              try {
                let (step, demand) = content.val.unwrap()
                assert_eq(demand.generation_rows, 102)
                let publication_policy = @publication_host.client_compiled_run_publication_policy_cid(
                  compiled,
                ).unwrap()
                let captured = prepare_program_captured_serialization_sources(
                  run,
                  prepared,
                  compiled,
                  definition,
                  [original_source],
                  [identity],
                  [],
                  [source_evidence],
                  [logical],
                  None,
                  authority,
                  publication_policy,
                  started_at,
                  completed_at,
                  demand.limits.contract_bytes,
                  demand.limits.contract_nodes,
                  demand.limits.contract_depth,
                  retained_source_metadata=0L,
                ).unwrap()
                settle_terminal_content_for_test(
                  step,
                  demand,
                  compiled,
                  definition,
                  foreign_definition,
                  authority,
                  name,
                  expected_rows,
                  expected,
                  captured=Some(captured),
                )
                Ok(())
              } catch {
                issue => {
                  observed.val = Some(issue)
                  Err(Fenced)
                }
              }
            }),
          )
        }
        if progress.waiting ||
          progress.await_io ||
          progress.settlement is Some(_) {
          return Err(UnsupportedGraph)
        }
        Ok(ModelYield)
      })
    }),
  ).unwrap()
  let completed : Result[
    (LocalValuesExecution, Array[(Int32, Double)]),
    (LocalValuesExecutionFailure, Unit?),
  ] = drive_scheduled_local_tasks(scope, _ => Ok(()), () => 0.0, () => true)
  if observed.val is Some(issue) {
    raise issue
  }
  let (execution, _) = completed.unwrap()
  assert_eq(settlements.val, 1)
  assert_true(@strategy.captured_task_completed(execution.run, task))
  assert_true(execution.close())
  assert_eq(returns.val, 1)
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
async test "scheduled Whole Content writes all 102 admitted rows from 51 Source rows" {
  let text = whole_unpivot_serialization_document.replace(
    old="\"max_rows\":100",
    new="\"max_rows\":102",
  )
  assert_scheduled_whole_content(
    text,
    whole_unpivot_expected_jsonl(51),
    adopted_rows=100,
    source_rows=51,
    expected_rows=102,
    name="rows.jsonl",
  )
}

///|
async fn assert_whole_lag_serialization(
  text : String,
  expected_body : String,
  adopted_rows~ : Int32,
  captured_rows~ : Int32,
  proven_peak~ : Int32,
  name~ : String,
) -> Unit {
  let original = @json.parse(source_query_original_environment)
  let window = @json.parse(before_limit_standard_environment)
  guard original is Object(root) &&
    root["host_policy_profile"] is Object(original_profile) &&
    original_profile["capacity"] is Object(capacity) &&
    window is Object(standard) &&
    standard["host_policy_profile"] is Object(window_profile) &&
    window_profile["capacity"] is Object(window_capacity) else {
    fail("the existing finite Whole and analytic fixture policies")
  }
  for
    name in [
      "max_analytic_input_wire_bytes", "max_analytic_output_wire_bytes", "max_analytic_partition_wire_bytes",
      "max_analytic_frame_memberships",
    ] {
    capacity[name] = window_capacity[name]
  }
  for one_short in [false, true] {
    assert_scheduled_whole_content(
      text,
      @utf8.encode(expected_body),
      adopted_rows~,
      source_rows=captured_rows,
      expected_rows=proven_peak,
      name~,
      environment_wire=original.stringify(),
      one_short~,
    )
  }
}

///|
async test "scheduled Whole Content writes the Lag results and refuses a byte-short demand" {
  let text =
    #|{"version":"actql/0.1","id":"whole-window","stages":[{"id":"main","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"from":"remote","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","analytic":{"partition_by":[],"order_by":[{"field":"id","dir":"asc","nulls":"last"}],"functions":{"previous":{"fn":"lag","expr":{"field":"id"}}}},"as":"shifted"},{"serialize":{"format":"jsonl","fields":["id","previous"],"name":"lag.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":102,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let expected = StringBuilder()
  expected.write_string("{\"id\":1,\"previous\":null}\n")
  for row in 2..<=101 {
    expected.write_string("{\"id\":\{row},\"previous\":\{row - 1}}\n")
  }
  assert_whole_lag_serialization(
    text,
    expected.to_string(),
    adopted_rows=128,
    captured_rows=101,
    proven_peak=101,
    name="lag.jsonl",
  )
  let lag =
    #|{"analytic":{"partition_by":[],"order_by":[{"field":"id","dir":"asc","nulls":"last"},{"field":"metric","dir":"asc","nulls":"last"}],"functions":{"previous":{"fn":"lag","expr":{"field":"value"}}}}}
  let expanded = whole_unpivot_serialization_document
    .replace(old="\"max_rows\":100", new="\"max_rows\":102")
    .replace(old="{\"serialize\"", new=lag + ",{\"serialize\"")
    .replace(
      old="[\"id\",\"metric\",\"value\"]",
      new="[\"id\",\"metric\",\"previous\",\"value\"]",
    )
  let expected = StringBuilder()
  for id in 1..<=51 {
    let previous = if id == 1 { "null" } else { (id - 1).to_string() }
    expected.write_string(
      "{\"id\":\{id},\"metric\":\"first\",\"previous\":\{previous},\"value\":\{id}}\n",
    )
    expected.write_string(
      "{\"id\":\{id},\"metric\":\"second\",\"previous\":\{id},\"value\":\{id}}\n",
    )
  }
  assert_whole_lag_serialization(
    expanded,
    expected.to_string(),
    adopted_rows=100,
    captured_rows=51,
    proven_peak=102,
    name="rows.jsonl",
  )
}

///|
let whole_join_ports_document =
  #|{"version":"actql/0.1","id":"whole-join-ports","stages":[{"id":"left","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"right","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"joined","inputs":{"right":{"result":{"stage":"right","result":"rows"}},"left":{"result":{"stage":"left","result":"rows"}}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"max_output_rows":10000},"as":"selected"},{"serialize":{"format":"jsonl","fields":["id"],"name":"rows.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":100,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"joined","result":"file"}}}}

///|
test "captured equality JOIN keeps ordered rows across polls and rejects exhausted work without output" {
  let count = 100000
  let (parent, _, _, _, original) = whole_serialization_bound_fixture(
    whole_join_ports_document.replace(
      old="\"max_output_rows\":10000",
      new="\"max_output_rows\":100000",
    ),
  )
  let owner = @execution.generated_sequence_owner(original)
  let (values, limits, _) = client_local_execution_limits(
    max_rows=count,
    scalar_sequences=Some([original]),
  )
  let values = materialized_local_value_limits(values)
  let step = @execution.generated_sequence_step_index_at(original, 0).unwrap()
  let node = @lower.node_at(@lower.bound_preparation(owner), step).unwrap()
  let sequence = @execution.select_generated_sequence_step(original, step).unwrap()
  assert_true(
    @execution.generated_sequence_step_at(sequence, 0) is Some(JoinStep(_)),
  )
  let input = fn(edge : Int32) {
    guard @lower.node_input_target(node, edge) is Some(@pipeline.Input(port)) else {
      abort("expected two captured JOIN inputs")
    }
    let rows = @execution.capture_input(
      owner,
      port,
      Array::makei(count, i => {
        let key = if edge == 0 { i } else { count - i - 1 }
        funded_value_cursor("{\"id\":" + key.to_string() + "}")
      }),
      max_rows=count,
      values,
    ).unwrap()
    @execution.trusted_output_supplied_relation_input(
      @execution.prepare_supplied_relation_read(owner, port, rows, () => true).unwrap(),
    )
  }
  let left = input(0)
  let right = input(1)
  let restricted = count * 10
  for work in [restricted, limits.max_work] {
    let join = @execution.start_bounded_join(
      @bounded.control(),
      sequence,
      left,
      right,
      count,
      values,
      values,
      work,
      limits.max_frames,
      10 * count,
      10000,
    ).unwrap()
    for _ in 0..<10000 {
      match @execution.advance_bounded_join(join, 16384).unwrap() {
        BoundedJoinContinue(..) => continue
        BoundedJoinFailed(Rows(RowLimit), ..) => assert_eq(work, restricted)
        BoundedJoinComplete(output, ..) => {
          assert_eq(work, limits.max_work)
          assert_eq(@execution.completed_row_count(output), count)
          for i in 0..<count {
            guard @execution.completed_cell(output, i, 0) is Some(Number(id)) else {
              fail("missing numeric key")
            }
            assert_eq(id, i.to_double())
          }
        }
        _ => fail("unexpected join outcome")
      }
      break
    } nobreak {
      fail("join did not settle")
    }
    assert_true(@execution.cleanup_bounded_join(join).unwrap())
  }
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "Whole Serialization uses each checked JOIN producer and receiving port" {
  let text = whole_join_ports_document
  let (parent, prepared, contracts, task, sequence) = whole_serialization_bound_fixture(
    text,
  )
  let (_, step) = @publication_host.prepared_client_serialization_occurrences(
      prepared,
    )[0]
  let bindings = @publication_host.prepared_client_serialization_upstream_inputs(
    prepared, task, step, 2, 100000,
  ).unwrap()
  let left = bindings
    .iter()
    .find_first(binding => binding.receiver.producer == 0)
    .unwrap().receiver
  let right = bindings
    .iter()
    .find_first(binding => binding.receiver.producer == 1)
    .unwrap().receiver
  let upstream = [
    prepare_terminal_serialization_upstream(
      prepared,
      task,
      1,
      (right.source_input.unwrap(), right.target),
      contracts,
    ).unwrap(),
    prepare_terminal_serialization_upstream(
      prepared,
      task,
      0,
      (left.source_input.unwrap(), left.target),
      contracts,
    ).unwrap(),
  ]
  assert_not_eq(upstream[0].input, upstream[1].input)
  for (left, right) in [(100, 1), (1, 100)] {
    let inputs = [
      whole_serialization_settled_input(upstream[0].sequence, 0, right),
      whole_serialization_settled_input(upstream[1].sequence, 0, left),
    ]
    assert_eq(
      settled_whole_serialization_row_bound(
        sequence,
        upstream,
        inputs.map(input => [input]),
      ),
      Some((100, true)),
    )
  }
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
async test "Whole Serialization keeps three checked upstream results on their original receiving ports" {
  let text =
    #|{"version":"actql/0.1","id":"whole-append-ports","stages":[{"id":"first","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"second","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"third","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"joined","inputs":{"third":{"result":{"stage":"third","result":"rows"}},"second":{"result":{"stage":"second","result":"rows"}},"first":{"result":{"stage":"first","result":"rows"}}},"steps":[{"from":"first","append":{"with":"second"},"as":"pair"},{"from":"pair","append":{"with":"third"}},{"assert_rows":{"unique_by":["id"]}},{"serialize":{"format":"jsonl","fields":["id"],"name":"rows.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":100,"max_bytes":8192}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"joined","result":"file"}}}}
  let (parent, prepared, contracts, task, sequence) = whole_serialization_bound_fixture(
    text,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(_, step)] else {
    fail("the checked Content occurrence")
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  guard graph
    .data_iter()
    .find_first(edge => {
      edge.consumer == task && edge.operation_input == Some((step, 0))
    })
    is Some(terminal_edge) else {
    fail("the Content operand must receive its checked prefix")
  }
  assert_true(terminal_edge.source_input is None)
  let prefix_task = terminal_edge.producer
  assert_true(
    terminal_edge.target is @pipeline.Step(previous) &&
    @strategy.graph_task_interval(graph, prefix_task) is Some(prefix) &&
    @strategy.graph_task_interval(graph, task) is Some(terminal) &&
    prefix.unit == terminal.unit &&
    previous >= prefix.first &&
    previous < prefix.end &&
    step >= terminal.first &&
    step < terminal.end,
  )
  assert_eq(
    @strategy.graph_task_unit_index(graph, prefix_task),
    @strategy.graph_task_unit_index(graph, task),
  )
  assert_eq(@strategy.graph_task_input_count(graph, task), Some(1))
  assert_eq(@strategy.graph_task_input_count(graph, prefix_task), Some(3))
  let with_side = text.replace(
    old="\"id\":\"second\"",
    new=(
      #| "id":"side","inputs":{"copy":{"result":{"stage":"first","result":"rows"}}},"steps":[{"select":["id"],"as":"copied"}],"results":{"rows":{"from":"copied","fields":["id"]}}},{"id":"second"
    ),
  )
  let (side_parent, _, side_owner, _) = request_whole_source_fixture(
    text=with_side,
    reserve_plan=false,
  )
  let side_graph = @publication_host.prepared_client_graph(side_owner)
  let side_task = @strategy.graph_stage_operation_task(side_graph, 1, 0).unwrap()
  assert_eq(
    @strategy.graph_task_count(side_graph),
    @strategy.graph_task_count(graph) + 1,
  )
  assert_eq(
    @strategy.graph_data_count(side_graph),
    @strategy.graph_data_count(graph) + 1,
  )
  assert_true(side_graph.data_iter().any(edge => edge.consumer == side_task))
  let (side_terminal, side_step) = @publication_host.prepared_client_serialization_occurrences(
      side_owner,
    )[0]
  let side_inputs = @publication_host.prepared_client_serialization_upstream_inputs(
    side_owner, side_terminal, side_step, 3, 100000,
  ).unwrap()
  assert_eq(side_inputs.length(), 3)
  for binding in side_inputs {
    assert_not_eq(binding.receiver.producer, side_task)
    assert_not_eq(binding.receiver.consumer, side_task)
  }
  abort_request_preparation_after_cleanup(side_parent).unwrap()
  let shared = text
    .replace(
      old="\"second\":{\"result\":{\"stage\":\"second\",\"result\":\"rows\"}}",
      new="\"second\":{\"result\":{\"stage\":\"first\",\"result\":\"rows\"}}",
    )
    .replace(
      old=(
        #|{"id":"second","inputs":{"external":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},
      ),
      new="",
    )
  let missing = text.replace(
    old="\"third\":{\"result\":{\"stage\":\"third\",\"result\":\"rows\"}}",
    new="\"third\":{\"connector\":\"pure-provider\",\"resource\":\"records\"}",
  )
  let (shared_parent, _, shared_owner, _) = request_whole_source_fixture(
    text=shared,
    reserve_plan=false,
  )
  guard @publication_host.prepared_client_serialization_occurrences(
      shared_owner,
    )
    is [(shared_task, shared_step)] else {
    fail("the shared Result's checked Content occurrence")
  }
  let shared_inputs = @publication_host.prepared_client_serialization_upstream_inputs(
    shared_owner, shared_task, shared_step, 3, 100000,
  ).unwrap()
  guard shared_inputs
    .iter()
    .find_first(binding => binding.interface.input_name == "first")
    is Some(first) &&
    shared_inputs
    .iter()
    .find_first(binding => binding.interface.input_name == "second")
    is Some(second) else {
    fail("both declarations must borrow the original shared Result")
  }
  assert_eq(shared_inputs.length(), 3)
  assert_eq(first.receiver.producer, second.receiver.producer)
  assert_eq(first.receiver.target, second.receiver.target)
  assert_not_eq(first.receiver.source_input, second.receiver.source_input)
  assert_not_eq(first.receiver.input, second.receiver.input)
  assert_true(physical_equal(first.port, second.port))
  let shared_component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    shared_owner,
    shared_task,
    shared_step,
    100,
    8192,
    100000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let shared_direct = @publication_host.client_serialization_plan_direct_occurrences(
    shared_component, shared_owner,
  ).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(shared_direct),
    2,
  )
  let shared_demand = installed_serialization_source_requirement(
    shared_owner, shared_component, shared_direct,
  )
  assert_true(shared_demand is CheckedRoute)
  let shared_selection = select_installed_capture_sources(
    shared_owner,
    Some(shared_component),
    () => panic(),
  ).unwrap()
  let shared_sources = []
  for index in 0..<2 {
    guard select_request_source_input_at(
        shared_owner,
        shared_direct,
        index,
        shared_demand,
        None,
        _ => (),
      )
      is @sourceviews.WholeInputRoute(original) else {
      fail("the checked Source must supply its original Whole input")
    }
    shared_sources.push(
      prepare_installed_whole_source_capacity(
        shared_owner,
        original,
        pure_provider_declaration(),
        contracts,
        installed_row_input_policy(100, 4096, 4096, 2, 5000),
        None,
        selection=Some(shared_selection),
      ).unwrap(),
    )
  }
  let reissued = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    shared_owner,
    shared_task,
    shared_step,
    100,
    8192,
    100000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(
    @publication_host.client_serialization_plan_graph_wire(shared_component),
    @publication_host.client_serialization_plan_graph_wire(reissued),
  )
  let bind_shared = serialization => {
    plan_installed_pure_source_inventory(
      shared_owner,
      shared_direct,
      [],
      shared_sources,
      None,
      serialization~,
    )
  }
  assert_true(bind_shared(None) is Err(ForeignOriginal))
  assert_true(bind_shared(Some(reissued)) is Err(ForeignOriginal))
  let bound_shared = bind_shared(Some(shared_component))
    .unwrap()
    .bind()
    .unwrap()
  let selected_reads = bound_shared.bound_source_decisions().unwrap()
  for index, source in shared_sources {
    let read = selected_reads.direct(index).unwrap()
    assert_eq(read.direct_read_index(), Some(index))
    assert_false(read.whole_read_ports(source.original).unwrap().is_empty())
  }
  abort_request_preparation_after_cleanup(shared_parent).unwrap()
  // The downstream Direct declaration leaves the authored import missing.
  // Its graph refuses the new incoming Source before any Content can run.
  let declaration = pure_provider_declaration()
  let (missing_parent, missing_child, _, _) = registration_parent_fixture(
    text=missing,
    environment=Some(pure_provider_environment(declaration)),
  )
  guard finish_program_check_preparation(missing_child)
    is @checked.Checked(checked) else {
    fail("the missing import control must reach graph compilation")
  }
  let missing_unit = @checked.unit_count(checked) - 1
  let missing_graph = Ok(
    compile_program_check_preparation(
      missing_child,
      @publication_host.client_standard_program_preparation_limits(),
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    missing_graph
    is Err(
      ClientProgramCheckPreparationIssue::Compilation(
        Graph(UnsupportedIncoming(unit)),
      ),
    ) &&
    unit == missing_unit,
  )
  abort_request_preparation_after_cleanup(missing_parent).unwrap()
  // A valid graph also refuses a request for an import beyond its three actual Results.
  assert_true(
    @publication_host.prepared_client_serialization_upstream_inputs(
      prepared, task, step, 4, 100000,
    )
    is None,
  )
  let component = @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    100,
    8192,
    100000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let direct = @publication_host.client_serialization_plan_direct_occurrences(
    component, prepared,
  ).unwrap()
  let upstream_inputs = @publication_host.client_serialization_plan_upstream_inputs(
    component, prepared,
  ).unwrap()
  let mut bindings = 0
  for upstream_input in upstream_inputs {
    let (producer, binding) = upstream_input
    let (slot, target, occurrence) = binding
    assert_true(
      graph
      .data_iter()
      .any(edge => {
        edge.consumer == prefix_task &&
        edge.producer == producer &&
        edge.source_input == Some(slot) &&
        edge.target == target
      }),
    )
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_at(
        direct,
        occurrence.unwrap(),
      ).map(original => original.2),
      Some(producer),
    )
    bindings += 1
  }
  assert_eq(bindings, 3)
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(direct),
    3,
  )
  assert_true(
    @publication_host.client_serialization_plan_upstream_input(
      component, prepared, task,
    )
    is None,
  )
  let declaration = pure_provider_declaration()
  let limits = installed_row_input_policy(100, 4096, 4096, 2, 5000)
  let demand = installed_serialization_source_requirement(
    prepared, component, direct,
  )
  let sources = []
  for index in 0..<3 {
    guard select_request_source_input_at(
        prepared,
        direct,
        index,
        demand,
        None,
        _ => (),
      )
      is @sourceviews.WholeInputRoute(original) else {
      fail("the checked Source must select the Whole route")
    }
    sources.push(
      prepare_installed_whole_source_capacity(
        prepared,
        original,
        declaration,
        contracts,
        limits,
        None,
      ).unwrap(),
    )
  }
  let bind = sources => {
    plan_installed_pure_source_inventory(
      prepared,
      direct,
      [],
      sources,
      None,
      serialization=None,
    )
  }
  let physical = bind(sources).unwrap().bind().unwrap()
  let decisions = physical.bound_source_decisions().unwrap()
  for index, source in sources {
    let (stage, input, _) = @publication_host.client_direct_acquisition_occurrence_at(
      direct, index,
    ).unwrap()
    let decision = decisions.direct(index).unwrap()
    assert_eq(decision.direct_read_index(), Some(index))
    let ports = decision.whole_read_ports(source.original).unwrap()
    assert_false(ports.is_empty())
    for port in ports {
      assert_eq(
        @strategy.graph_task_unit_index(physical, port.consumer),
        Some(stage),
      )
      assert_eq(port.source_input, input)
      let origin : @execution.TaskInputOrigin = match port.operation_input {
        None => DeclaredInput(input)
        Some((step, operand)) => OperationOperand(step, operand)
      }
      assert_eq(
        @strategy.graph_task_input_origin_at(
          physical,
          port.consumer,
          port.input,
        ),
        Some(origin),
      )
    }
    let different_read = @publication_host.prepare_client_source_acquisition(
      prepared, stage, input,
    ).unwrap()
    assert_true(decision.whole_read_ports(different_read) is None)
  }
  let before_refusal = @resources.ledger_usage(parent.ledger)
  assert_true(
    bind([sources[0], sources[0], sources[2]]) is Err(ForeignOriginal),
  )
  assert_true(bind([sources[0], sources[2]]) is Err(ForeignOriginal))
  let (foreign_parent, _, foreign, _) = request_whole_source_fixture(
    text~,
    reserve_plan=false,
  )
  assert_true(
    @publication_host.client_serialization_plan_upstream_inputs(
      component, foreign,
    )
    is None,
  )
  let (stage, input, _) = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 1,
  ).unwrap()
  let foreign_original = @publication_host.prepare_client_source_acquisition(
    foreign, stage, input,
  ).unwrap()
  let foreign_source = prepare_installed_whole_source_capacity(
    foreign,
    foreign_original,
    declaration,
    contracts,
    limits,
    None,
  ).unwrap()
  assert_true(
    bind([sources[0], foreign_source, sources[2]]) is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before_refusal)
  abort_request_preparation_after_cleanup(foreign_parent).unwrap()
  let upstream = Array::makei(3, index => {
    let (_, _, producer) = @publication_host.client_direct_acquisition_occurrence_at(
      direct, index,
    ).unwrap()
    guard @publication_host.client_serialization_plan_upstream_input(
        component, prepared, producer,
      )
      is Some((input, target, Some(acquisition))) else {
      fail("the checked producer must retain its original capture position")
    }
    assert_eq(acquisition, index)
    prepare_terminal_serialization_upstream(
      prepared,
      task,
      producer,
      (input, target),
      contracts,
    ).unwrap()
  })
  let inputs = Array::makei(3, producer => {
    whole_serialization_settled_input(
      upstream[producer].sequence,
      0,
      1,
      first=3 - producer,
    )
  })
  assert_eq(
    settled_whole_serialization_row_bound(
      sequence,
      upstream,
      inputs.map(input => [input]),
    ),
    Some((3, true)),
  )
  let plan = client_local_capacity_plan(
    [sequence],
    3,
    metered_rows=Some(3),
    serialization_prefix=Some(component.barrier),
  )
  let provider = @local.local_bounded_relation_provider(
    plan.execution,
    plan.measurement,
    sequence,
  ).unwrap()
  let capacity = @local.managed_provider_capacity(provider, sequence).unwrap()
  let (priced, capacity) = price_terminal_serialization_upstreams(
    upstream,
    inputs.map(input => [input]),
    capacity,
    plan.execution,
    plan.measurement,
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let reservation = @resources.reserve_attempt(
    ledger,
    0L,
    capacity.retained_bytes,
    capacity.execution_bytes,
    quantities=@resources.quantity_neutral_amounts(ledger),
  ).unwrap()
  let prefix = serialization_prefix_reservation(ledger, reservation)
  assert_true(
    start_retained_serialization_upstream(
      prefix,
      priced,
      sequence,
      provider,
      [[inputs[0]], [inputs[1]]],
      plan.execution,
      plan.measurement,
    )
    is Err(Unavailable),
  )
  start_retained_serialization_upstream(
    prefix,
    priced,
    sequence,
    provider,
    inputs.map(input => [input]),
    plan.execution,
    plan.measurement,
  ).unwrap()
  let completed = finish_serialization_prefix_for_test(prefix)
  let encoder = @publication_host.start_client_serialization_encoder(
    component.barrier,
    max_rows=100,
    max_bytes=8192,
    max_value_nodes=1024,
    max_value_depth=16,
    max_frames=100,
  ).unwrap()
  let input = @publication_host.bind_client_serialization_input_read(
    component.barrier,
    @execution.prepare_serialization_input_read(component.barrier, completed).unwrap(),
    encoder,
    None,
  ).unwrap()
  let bytes : Array[Byte] = []
  let (written, _) : (
    Result[
      @publication.ContentByteCompletion,
      @publication_host.ClientSerializationWriteIssue[Unit],
    ],
    Int32,
  ) = @publication_host.write_client_serialization_input(
    input,
    100000,
    () => false,
    chunk => {
      for byte in chunk {
        bytes.push(byte)
      }
      Ok(())
    },
  )
  let expected = b"{\"id\":1}\n{\"id\":2}\n{\"id\":3}\n"
  assert_eq(Bytes::from_array(bytes), expected)
  assert_eq(written.unwrap().content_cid, "sha256:" + @sha.hex(expected))
  assert_true(cleanup_client_serialization_prefix(prefix).unwrap())
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  abort_request_preparation_after_cleanup(parent).unwrap()
}
