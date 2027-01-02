///|
// Original checked Row Source and Local Task owners. The byte-only pressure
// reproduces a fixed ordinary Host prefix, not an execution/permission grant.
#derive(Eq)
priv enum ManagedImportDataCase {
  Complete
  RefuseImport
  CancelImport
  RefuseCapture
}

///|
// Both JOIN inputs refer to the same completed Seed Result through distinct
// declared inputs. Stage boundaries keep those imports in the checked graph.
let managed_alias_import_program : String =
  #|{"version":"actql/0.1","id":"managed-alias-import","stages":[{"id":"acquire","inputs":{"records":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"records","select":["amount","id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["amount","id"]}}},{"id":"seed","inputs":{"rows":{"result":{"stage":"acquire","result":"rows"}}},"steps":[{"from":"rows","select":["amount","id"],"as":"seed_rows"}],"results":{"rows":{"from":"seed_rows","fields":["amount","id"]}}},{"id":"paired","inputs":{"left_rows":{"result":{"stage":"seed","result":"rows"}},"right_rows":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"amount":"left.id","id":"left.amount"},"max_output_rows":4},"as":"joined"},{"from":"joined","derive":{"order_key":"amount + 1"},"as":"keyed"},{"from":"keyed","sort":[{"order_key":"asc"}],"as":"ordered"},{"from":"ordered","select":["amount","id"],"as":"copied"}],"results":{"rows":{"from":"copied","fields":["amount","id"]}}}],"results":{"copied_rows":{"from":{"stage":"paired","result":"rows"}}}}

///|
fn managed_import_data_chain(
  mode : ManagedImportDataCase,
  source_wire~ : String = "[{\"id\":2,\"amount\":10},{\"id\":1,\"amount\":20}]",
  source_rows~ : Int32 = 2,
  source_current~ : (@resources.Ledger) -> Bool = _ => true,
  check_capture_workspace~ : Bool = false,
  refusal_after_workspace~ : Bool = false,
  two_input_task~ : Int32? = Some(2),
  parameter_declarations~ : String? = None,
  parameter_values~ : String? = None,
  format~ : @frontend.Format = @frontend.Text,
  numeric_profile_cid~ : String? = None,
  query~ : String = "WITH paired AS (WITH seed AS (FROM records |> SELECT amount, id) SELECT l.id AS amount, l.amount AS id FROM seed AS l JOIN seed AS r ON l.id = r.id ORDER BY amount + 1) FROM paired |> RESULT copied_rows",
  expected_tasks~ : Int32? = Some(8),
  result_name~ : String = "copied_rows",
  expected_rows~ : Array[String] = [
    "{\"amount\":1,\"id\":20}", "{\"amount\":2,\"id\":10}",
  ],
  prior_execution~ : Int64 = 261216696L,
  host_preparation_execution~ : Int64? = None,
  expected_policy~ : String? = Some(
    "sha256:0ab54a0637544a1b96c511cd698af0b3356ccbf0f3da626cfbbbd5fe17a2a589",
  ),
  ledger_factory~ : (
    @publication_host.PreparedClientProgram,
    @resources.LedgerLimits,
  ) -> @resources.Ledger = (_, limits) => {
    @resources.create_ledger(limits).unwrap()
  },
  before_append~ : (
    Int32,
    Int32,
    Int32,
    String,
    @local_driver.LocalManagedDispatchOperations[Int32],
  ) -> Unit = (_, _, _, _, _) => (),
  append_observation~ : () -> Bool = () => true,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ] = _ => [],
  expect_budget_refusal~ : Bool = false,
  checked_alias_result~ : String? = None,
) -> Unit raise {
  let prepared = before_limit_standard_prepared(
    query,
    format,
    numeric_profile_cid~,
    parameter_declarations~,
    parameter_values=parameter_values.map(funded_value_cursor),
  )
  let publication_policy = @publication_host.prepared_client_publication_data_policy_cid(
    prepared,
  )
  let graph = @publication_host.prepared_client_graph(prepared)
  let task_count = @strategy.graph_task_count(graph)
  assert_true(task_count > 0 && task_count <= 100)
  if expected_tasks is Some(expected) {
    assert_eq(task_count, expected)
  }
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
  assert_eq(
    @publication_host.prepared_client_captured_prefix_count(prepared),
    1,
  )
  assert_eq(@strategy.graph_result_count(graph), 1)
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "cte-join-alias-original",
  ).unwrap()
  guard test_select_installed_source_input(prepared, request, 0, 0)
    is @sourceviews.WholeInputRoute(original) else {
    fail("the original request selects Whole Source")
  }
  let policy = installed_row_input_policy(10000, 10000000, 110101, 2, 10000)
  let source = prepare_installed_catalog_whole_source_capacity(
    prepared, original, contracts, "duckdb", policy,
  ).unwrap()
  let plan = prepare_installed_managed_whole_source_plan(
    prepared,
    request,
    source,
    10000000L,
    239908928L,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    retained_output=false,
    provider_factory~,
  ).unwrap()
  let limits = {
    ..plan.limits,
    retained_bytes: client_local_retained_byte_ceiling(),
    execution_bytes: client_local_execution_byte_ceiling(),
  }
  let ledger = ledger_factory(prepared, limits)
  let source_baseline = @resources.ledger_usage(ledger)
  let rows = @row_source_host.start_accounted_row_input_acquisition(
    source.acquisition,
    source.provider,
    "cte-join-alias-source",
    _ => source_current(ledger),
    ledger,
    10000000L,
    239908928L,
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(rows, policy.page, 10000).unwrap()
  let wire = @utf8.encode(source_wire)
  let charged = @row_source_host.charge_row_run_page(rows, wire).unwrap()
  assert_eq(
    @row_source_host.accept_charged_row_run_page(rows, charged, wire).unwrap(),
    source_rows,
  )
  @row_source_host.finish_row_run(rows).unwrap()
  @row_source_host.begin_row_capture(rows).unwrap()
  let mut captured = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
      captured = true
      break
    }
  }
  assert_true(captured)
  let before_capture = @resources.ledger_usage(ledger)
  let capture_result = @row_source_host.capture_row_run(rows)
  if mode == RefuseCapture {
    assert_true(
      capture_result is Err(@row_source_host.Evidence(UnverifiedTransport)),
    )
    let failed = @resources.ledger_usage(ledger)
    assert_true(failed.held_bytes > before_capture.held_bytes)
    if refusal_after_workspace {
      assert_eq(
        failed.reserved_execution_bytes,
        source_baseline.reserved_execution_bytes +
        failed.held_bytes -
        before_capture.held_bytes,
      )
      assert_true(
        before_capture.reserved_execution_bytes >
        failed.reserved_execution_bytes,
      )
    } else {
      assert_eq(
        failed.reserved_execution_bytes,
        before_capture.reserved_execution_bytes,
      )
    }
    // The same partially captured original owns its holding and cleanup.
    // Re-entering capture cannot create a second holding or return bytes.
    assert_true(@row_source_host.capture_row_run(rows) is Err(_))
    assert_eq(@resources.ledger_usage(ledger), failed)
    @row_source_host.close_accounted_row_run(rows).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
    return
  }
  let capture = capture_result.unwrap()
  if check_capture_workspace {
    let after = @resources.ledger_usage(ledger)
    assert_eq(
      after.reserved_execution_bytes,
      source_baseline.reserved_execution_bytes +
      after.held_bytes -
      before_capture.held_bytes,
    )
    assert_true(
      before_capture.reserved_execution_bytes > after.reserved_execution_bytes,
    )
    assert_eq(after.attempts, before_capture.attempts)
    assert_eq(after.transferred_bytes, before_capture.transferred_bytes)
    assert_eq(
      after.reserved_transfer_bytes,
      before_capture.reserved_transfer_bytes,
    )
    assert_true(after.held_bytes > before_capture.held_bytes)
    assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
    let current = @resources.ledger_usage(ledger)
    assert_true(@row_source_host.capture_row_run(rows) is Err(_))
    assert_eq(@resources.ledger_usage(ledger), current)
  }
  let actual_source = @row_source_host.row_capture_source(capture).unwrap()
  let source_matches = Array::makei(
    @publication_host.prepared_client_captured_prefix_count(prepared),
    task => {
      @publication_host.prepared_client_captured_task_source_matches(
        prepared, actual_source, task,
      )
    },
  )
  assert_eq(source_matches, [true])
  let dag = @strategy.open_source_inputs_dag(
    plan.graph,
    [@row_source_host.row_capture_source(capture).unwrap()],
    ledger,
  ).unwrap()
  @row_source_host.check_row_input_compute_binding(capture, dag, 0).unwrap()
  let host = bind_client_local_configuration(
    dag,
    plan.configuration.unwrap(),
    1L,
    1L,
    1L,
    1L,
  ).unwrap()
  // The managed task below selects its exact installed registration.
  // Legacy materializing estimates are invoked only by legacy dispatch.
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ).unwrap()
  // Keep the original preparation and every real parent output live alongside
  // an independent workspace. The finite fixture total leaves the same startup
  // headroom as the ordinary Host, without changing its 512 MiB limits.
  let original_prior = @resources.ledger_usage(ledger).reserved_execution_bytes
  assert_true(original_prior <= prior_execution)
  let host_context = @resources.reserve_capacity(
    ledger,
    0L,
    host_preparation_execution.unwrap_or(prior_execution - original_prior),
  ).unwrap()
  let count = @strategy.graph_task_count(plan.graph)
  let source_receivers : Array[@strategy.DataEdge] = []
  let alias_receivers : Array[@strategy.DataEdge] = []
  let source_task = if mode == RefuseImport || mode == CancelImport {
    let decisions = plan.graph.bound_source_decisions().unwrap()
    assert_eq(decisions.occurrences().count(), 1)
    let original = decisions.at(0).unwrap()
    match original.delivery {
      @graph.Completed(port, _) => Some(port.task)
      @graph.Supply(ports) => {
        guard ports is [port] else {
          fail("expected one original supplied Source port")
        }
        assert_true(
          @strategy.captured_source_input_original_matches(
            dag,
            port.consumer,
            port.input,
            actual_source,
          ),
        )
        Some(port.consumer)
      }
      _ => fail("expected the captured Source's actual delivery")
    }
  } else {
    None
  }
  let alias_task = checked_alias_result.map(name => {
    for index in 0..<@strategy.graph_result_count(plan.graph) {
      if @strategy.graph_result_name(plan.graph, index) == Some(name) {
        return @strategy.graph_result_task(plan.graph, index).unwrap()
      }
    }
    abort("missing checked alias Result")
  })
  for index in 0..<@strategy.graph_data_count(plan.graph) {
    let edge = @strategy.graph_data_at(plan.graph, index).unwrap()
    if source_task == Some(edge.producer) {
      assert_true(@graph.graph_data_producer_target_matches(plan.graph, edge))
      source_receivers.push(edge)
    }
    if alias_task == Some(edge.consumer) {
      alias_receivers.push(edge)
    }
  }
  if alias_task is Some(_) {
    assert_eq(alias_receivers.length(), 2)
    assert_eq(alias_receivers[0].producer, alias_receivers[1].producer)
    assert_eq(alias_receivers[0].target, alias_receivers[1].target)
    assert_true(alias_receivers[0].input != alias_receivers[1].input)
    assert_true(
      @strategy.data_edge_input_origin(alias_receivers[0]) !=
      @strategy.data_edge_input_origin(alias_receivers[1]),
    )
    for edge in alias_receivers {
      assert_eq(
        @strategy.graph_task_input_origin_at(
          plan.graph,
          edge.consumer,
          edge.input,
        ),
        Some(@strategy.data_edge_input_origin(edge)),
      )
    }
  }
  let source_receiver = if mode == RefuseImport || mode == CancelImport {
    guard source_receivers is [edge] else {
      fail("expected one import of the original Source receiver's completion")
    }
    Some(edge)
  } else {
    None
  }
  let tasks : Array[LocalValuesTaskExecution?] = Array::make(count, None)
  let output_live = Ref(true)
  let refused_import : Ref[@resources.CapacityReservation?] = Ref(None)
  let mut control_observed = false
  let mut failure : @local_driver.LocalDispatchIssue? = None
  let mut selection_missing = false
  for _ in 0..<count {
    let task = @strategy.next_captured_task(dag).unwrap()
    let producers = @strategy.captured_next_managed_producers(dag)
    let available = producers.map(producer => {
      if producer == -1 {
        @local_driver.local_managed_supplied_relation_input()
      } else {
        @local_driver.local_managed_relation_output(
          tasks[producer].unwrap().completed.unwrap(),
        )
      }
    })
    let dispatch = match
      @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        available,
        @strategy.captured_next_managed_obligations(dag, 100000).unwrap(),
        0L,
      ) {
      Ok(Some(value)) => value
      Ok(None) => {
        selection_missing = true
        break
      }
      Err(issue) => {
        failure = Some(issue)
        break
      }
    }
    @strategy.select_captured_managed_registration(
      dag,
      task,
      @local_driver.local_dispatch_registration(installed),
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let observed_prior_execution = before.reserved_execution_bytes
    if parameter_values is Some(_) || expected_tasks is None {
      let selected = plan.sequences[task]
      println(
        "acquired UNNEST task=\{task} selected-steps=\{@execution.generated_sequence_step_count(selected)}",
      )
      for slot in 0..<@execution.generated_sequence_step_count(selected) {
        let step = @execution.generated_sequence_step_index_at(selected, slot).unwrap()
        let owner = @execution.generated_sequence_owner(selected)
        let node = @lower.node_at(@lower.bound_preparation(owner), step).unwrap()
        println(
          "acquired UNNEST task=\{task} slot=\{slot} operation=\{@lower.operation(node)}",
        )
        if @execution.generated_sequence_step_at(selected, slot)
          is Some(@lower.RowStep(kernel)) &&
          @lower.kernel_count_group(kernel) is Some(group) {
          println(
            "managed COUNT slot=\{slot} keys=\{@lower.count_group_key_count(group)} aggregates=\{@lower.count_group_aggregate_count(group)}",
          )
        }
        if @execution.generated_sequence_step_at(selected, slot)
          is Some(@lower.RowStep(kernel)) &&
          @lower.kernel_pivot(kernel) is Some(_) {
          for
            schema in [
              @lower.kernel_input_schema(kernel),
              @lower.kernel_output_schema(kernel),
            ] {
            println(
              "pivot required=\{@schema.all_fields_required(schema)} fields=\{@schema.field_count(schema)}",
            )
            for field in 0..<@schema.field_count(schema) {
              let kind = match
                @schema.field_at(schema, field).unwrap().contract.shape {
                @contract.Number => "number"
                @contract.Boolean => "boolean"
                @contract.Text(_) => "text"
                @contract.Array(_, ..) => "array"
                @contract.Object(_) => "object"
                _ => "other"
              }
              println("pivot field=\{field} shape=\{kind}")
            }
          }
        }
        if expected_tasks is None &&
          @execution.generated_sequence_step_count(selected) > 1 {
          let child = @execution.select_generated_sequence_step(selected, step).unwrap()
          let provider = @local.local_bounded_relation_provider(
            plan.capacity_plan.execution,
            plan.capacity_plan.measurement,
            child,
          ).unwrap()
          let quote = @local.managed_provider_capacity(provider, child).unwrap()
          println(
            "managed child slot=\{slot} R=\{quote.retained_bytes} E=\{quote.execution_bytes}",
          )
        }
      }
    }
    if expected_tasks is None {
      println(
        "managed DISTINCT task=\{task} execution=\{@local_driver.local_managed_dispatch_site_capacity(dispatch).unwrap().1} prior=\{observed_prior_execution}",
      )
    }
    let operations = match
      @local_driver.start_local_managed_dispatch_node(dispatch) {
      Ok(value) => value
      Err(issue) => {
        failure = Some(issue)
        break
      }
    }
    // Actual started Task reservations coexist with every retained parent.
    // A provider's maximum future envelope is not an upfront reservation.
    let started_usage = @resources.ledger_usage(ledger)
    assert_true(
      started_usage.reserved_execution_bytes <= limits.execution_bytes,
    )
    assert_true(
      started_usage.reserved_retention_bytes + started_usage.held_bytes <=
      limits.retained_bytes,
    )
    let current : LocalValuesTaskExecution = {
      operations,
      settled: false,
      completed: None,
    }
    tasks[task] = Some(current)
    if alias_task == Some(task) || two_input_task == Some(task) {
      assert_eq(operations.inputs.length(), 2)
      assert_false(
        @execution.managed_producer_read_same_binding(
          operations.inputs[0].input,
          operations.inputs[1].input,
        ),
      )
    }
    if source_receiver is Some(edge) && task == edge.consumer {
      assert_eq(producers.get(edge.input), Some(edge.producer))
      assert_eq(
        @strategy.graph_task_input_origin_at(plan.graph, task, edge.input),
        Some(@strategy.data_edge_input_origin(edge)),
      )
      assert_eq(operations.inputs.length(), 1)
      assert_true(
        @execution.managed_producer_read_matches_reference(
          operations.inputs[0].input,
          @execution.managed_completed_reference(
            tasks[edge.producer].unwrap().completed.unwrap(),
          ),
        ),
      )
      if mode == RefuseImport {
        // A malformed row must fail at funding BEFORE the parser can observe
        // it. The existing byte-only reservation consumes no attempt credit.
        refused_import.val = Some(
          @resources.reserve_capacity(
            ledger,
            0L,
            @resources.ledger_limits(ledger).execution_bytes -
            @resources.ledger_usage(ledger).reserved_execution_bytes,
          ).unwrap(),
        )
        let before = @resources.ledger_usage(ledger).reserved_execution_bytes
        guard (operations.inputs[0].append)("{")
          is Err(
            @local_driver.ExecutionCapacityRefusal(
              ExecutionLimit,
              needed,
              available,
              ceiling,
            ),
          ) else {
          fail(
            "the original import must refuse funding before malformed row decode",
          )
        }
        assert_true(needed > 0L)
        assert_eq(available, 0L)
        assert_eq(ceiling, @resources.ledger_limits(ledger).execution_bytes)
        assert_eq(
          @resources.ledger_usage(ledger).reserved_execution_bytes,
          before,
        )
        assert_true((operations.request_cancel)())
      } else {
        assert_true((operations.request_cancel)())
        let before = @resources.ledger_usage(ledger).reserved_execution_bytes
        assert_true((operations.inputs[0].append)("{") is Err(_))
        assert_eq(
          @resources.ledger_usage(ledger).reserved_execution_bytes,
          before,
        )
      }
      assert_false(@strategy.captured_task_completed(dag, task))
      assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
      control_observed = true
      break
    }
    // Physical task input slots and operation-local port ordinals can differ
    // when a source-free left branch precedes an independent captured Source.
    // Transfers retain physical managed-input order; supplied Source ports do
    // not allocate a managed transfer. Check each exact completed occurrence.
    let mut transfer_index = 0
    for input, producer_task in producers {
      if producer_task < 0 {
        continue
      }
      let transfer = operations.inputs[transfer_index]
      transfer_index += 1
      let producer = tasks[producer_task].unwrap()
      let original_output = producer.completed.unwrap()
      assert_true(
        @execution.managed_producer_read_matches_reference(
          transfer.input,
          @execution.managed_completed_reference(original_output),
        ),
      )
      for
        row in 0..<@execution.managed_completed_output_row_count(
          original_output,
        ) {
        let wire = (producer.operations.output_row)(row).unwrap()
        before_append(task, input, row, wire, operations)
        let appended = (transfer.append)(wire)
        assert_true(append_observation())
        appended.unwrap()
      }
      (transfer.finish)().unwrap()
    }
    assert_eq(transfer_index, operations.inputs.length())
    match (operations.execute)() {
      Ok(_) => ()
      Err(issue) => {
        failure = Some(issue)
        break
      }
    }
    (operations.prepare_finalization)(task, operations.storage_bytes, () => {
      output_live.val
    }).unwrap()
    let mut finalized = false
    for _ in 0..<10000 {
      if (operations.advance_finalization)(256).unwrap().complete {
        finalized = true
        break
      }
    }
    assert_true(finalized)
    let _ = (operations.settle)().unwrap()
    current.settled = true
    current.completed = Some(
      (operations.complete)(task, operations.storage_bytes, () => {
        output_live.val
      }).unwrap(),
    )
  }
  if mode == Complete && failure is None && !selection_missing {
    assert_eq(@strategy.graph_result_count(plan.graph), 1)
    assert_eq(@strategy.graph_result_name(plan.graph, 0), Some(result_name))
    let result = tasks[@strategy.graph_result_task(plan.graph, 0).unwrap()].unwrap()
    let expected = expected_rows
    assert_eq(
      @execution.managed_completed_output_row_count(result.completed.unwrap()),
      expected.length(),
    )
    for row in 0..<expected.length() {
      assert_eq(
        @json.parse((result.operations.output_row)(row).unwrap()),
        @json.parse(expected[row]),
      )
    }
  }
  output_live.val = false
  let mut cleaned = false
  for _ in 0..<10000 {
    if close_local_values_tasks(dag, tasks) {
      cleaned = true
      break
    }
  }
  assert_true(cleaned)
  if refused_import.val is Some(reservation) {
    @resources.settle_capacity(ledger, reservation).unwrap()
  }
  @resources.settle_capacity(ledger, host_context).unwrap()
  @row_source_host.close_accounted_row_run(rows).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_true(mode == Complete || control_observed)
  if expect_budget_refusal {
    assert_true(
      failure
      is Some(
        @local_driver.Execution(@strategy.Physical(@resources.ExecutionLimit)),
      ),
    )
  } else {
    assert_true(failure is None)
  }
  assert_false(selection_missing)
  // Every route retains its SAME admitted original policy through import,
  // execution and cleanup. The original alias fixture also pins its exact CID.
  assert_eq(
    @publication_host.prepared_client_publication_data_policy_cid(prepared),
    publication_policy,
  )
  if expected_policy is Some(expected) {
    assert_eq(publication_policy, Some(expected))
  }
}

///|
test "managed input DATA funds all original alias JOIN parents at bounded startup" {
  managed_import_data_chain(
    Complete,
    query=managed_alias_import_program,
    format=@frontend.Json,
    expected_tasks=None,
    checked_alias_result=Some("copied_rows"),
    two_input_task=None,
  )
}

///|
test "managed input growth refusal precedes decode and retains the original Source" {
  managed_import_data_chain(
    RefuseImport,
    query=managed_alias_import_program,
    format=@frontend.Json,
    expected_tasks=None,
    checked_alias_result=Some("copied_rows"),
    two_input_task=None,
  )
}

///|
test "cancelled managed input cannot grow or decode a later row" {
  managed_import_data_chain(
    CancelImport,
    query=managed_alias_import_program,
    format=@frontend.Json,
    expected_tasks=None,
    checked_alias_result=Some("copied_rows"),
    two_input_task=None,
  )
}

///|
test "managed DISTINCT equal aliases fit original limits with retained parents" {
  managed_import_data_chain(
    Complete,
    query="WITH seed AS (SELECT id AS x, amount AS y FROM records) SELECT DISTINCT l.x + 1 AS a, l.x + 1 AS b FROM seed AS l JOIN seed AS r ON l.x = r.x ORDER BY l.x + 1",
    expected_tasks=None,
    result_name="main",
    expected_rows=["{\"a\":2,\"b\":2}", "{\"a\":3,\"b\":3}"],
    prior_execution=261345424L,
  )
}

///|
fn managed_group_star_import(mode : ManagedImportDataCase) -> Unit raise {
  managed_import_data_chain(
    mode,
    query="SELECT * FROM records GROUP BY id, amount ORDER BY id",
    expected_tasks=None,
    result_name="main",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    two_input_task=None,
    expected_rows=[
      "{\"amount\":null,\"id\":1}", "{\"amount\":20,\"id\":2}", "{\"amount\":30,\"id\":3}",
    ],
    prior_execution=259702694L,
    expected_policy=None,
  )
}

///|
test "unmetered grouped task funds original import independently of output retention" {
  managed_group_star_import(Complete)
}

///|
test "unmetered grouped import refusal precedes decoding and retains its original Source" {
  managed_group_star_import(RefuseImport)
}

///|
test "cancelled unmetered grouped import cannot grow or decode a later row" {
  managed_group_star_import(CancelImport)
}

///|
fn managed_group_star_count_import(mode : ManagedImportDataCase) -> Unit raise {
  managed_import_data_chain(
    mode,
    query="SELECT *, COUNT(*) AS n FROM records GROUP BY id, amount ORDER BY id",
    expected_tasks=None,
    result_name="main",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    two_input_task=None,
    expected_rows=[
      "{\"amount\":null,\"id\":1,\"n\":1}", "{\"amount\":20,\"id\":2,\"n\":1}", "{\"amount\":30,\"id\":3,\"n\":2}",
    ],
    prior_execution=259814088L,
    expected_policy=None,
  )
}

///|
test "grouped scalar count borrows original input with retained parents and complete output" {
  managed_group_star_count_import(Complete)
}

///|
test "grouped scalar count import refusal precedes decode and preserves original Source" {
  managed_group_star_count_import(RefuseImport)
}

///|
test "cancelled grouped scalar count cannot grow or decode later input" {
  managed_group_star_count_import(CancelImport)
}

///|
test "captured Whole Source returns completed transport scratch before its CTE consumers" {
  managed_import_data_chain(
    Complete,
    query="WITH chosen AS (SELECT id, amount FROM records) SELECT *, COUNT(*) AS n FROM chosen GROUP BY amount, id ORDER BY id",
    expected_tasks=None,
    result_name="main",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    two_input_task=None,
    expected_rows=[
      "{\"amount\":null,\"id\":1,\"n\":1}", "{\"amount\":20,\"id\":2,\"n\":1}", "{\"amount\":30,\"id\":3,\"n\":2}",
    ],
    // Same observed non-Row preparation remains alongside the actual RowRun.
    // Unlike a fixed total floor, it cannot refill returned transport scratch.
    host_preparation_execution=Some(19950040L),
    check_capture_workspace=true,
    expected_policy=None,
  )
}

///|
test "captured input current refusal keeps original holding and scratch until cleanup" {
  managed_import_data_chain(RefuseCapture, expected_tasks=None, source_current=ledger => {
    @resources.ledger_usage(ledger).held_bytes == 0L
  })
}

///|
test "post-return current refusal cannot restore workspace or recapture the original input" {
  managed_import_data_chain(
    RefuseCapture,
    expected_tasks=None,
    source_current=ledger => {
      let usage = @resources.ledger_usage(ledger)
      // This isolated Source owns the captured holding and its execution
      // overlap. Revoke current exactly when only that DATA remains funded.
      usage.reserved_execution_bytes > usage.held_bytes
    },
    refusal_after_workspace=true,
  )
}

///|
fn managed_group_direct_count_import(
  mode : ManagedImportDataCase,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    query="SELECT *, COUNT(amount) AS n FROM records GROUP BY id, amount ORDER BY id",
    expected_tasks=None,
    result_name="main",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    two_input_task=None,
    expected_rows=[
      "{\"amount\":null,\"id\":1,\"n\":0}", "{\"amount\":20,\"id\":2,\"n\":1}", "{\"amount\":30,\"id\":3,\"n\":2}",
    ],
    prior_execution=259814088L,
    expected_policy=None,
  )
}

///|
test "direct field count borrows nullable original input with retained parents" {
  managed_group_direct_count_import(Complete)
}

///|
test "direct field count import refusal precedes decoding on the original Source" {
  managed_group_direct_count_import(RefuseImport)
}

///|
test "cancelled direct field count cannot grow or decode its next input" {
  managed_group_direct_count_import(CancelImport)
}

///|
fn managed_correlated_unnest_import(mode : ManagedImportDataCase) -> Unit raise {
  managed_import_data_chain(
    mode,
    query="SELECT r.id, element, position FROM records r CROSS JOIN UNNEST(@items) element WITH OFFSET position ORDER BY r.id, position",
    parameter_declarations=Some(
      "{\"items\":{\"type\":\"array\",\"nullable\":true,\"max_items\":3,\"items\":{\"type\":\"number\",\"nullable\":true}}}",
    ),
    parameter_values=Some("{\"items\":[2,null,2]}"),
    expected_tasks=None,
    result_name="main",
    source_wire="[{\"id\":2,\"amount\":20},{\"id\":1,\"amount\":null}]",
    source_rows=2,
    two_input_task=None,
    expected_rows=[
      "{\"id\":1,\"element\":2,\"position\":0}", "{\"id\":1,\"element\":null,\"position\":1}",
      "{\"id\":1,\"element\":2,\"position\":2}", "{\"id\":2,\"element\":2,\"position\":0}",
      "{\"id\":2,\"element\":null,\"position\":1}", "{\"id\":2,\"element\":2,\"position\":2}",
    ],
    prior_execution=21170378L,
    expected_policy=None,
  )
}

///|
test "acquired correlated UNNEST keeps original Source parameter scope and all parent outputs" {
  managed_correlated_unnest_import(Complete)
}

///|
test "acquired correlated UNNEST refuses import growth before original row decode" {
  managed_correlated_unnest_import(RefuseImport)
}

///|
test "acquired correlated UNNEST cancellation retains original Source and parents" {
  managed_correlated_unnest_import(CancelImport)
}

///|
test "runtime optional estimate cannot start an injected over-budget provider" {
  let starts = Ref(0)
  let currents = Ref(0)
  managed_import_data_chain(
    Complete,
    expected_tasks=None,
    expected_policy=None,
    prior_execution=21170378L,
    source_current=_ => {
      currents.val += 1
      true
    },
    expect_budget_refusal=true,
    provider_factory=_ => {
      [
        @local.managed_provider_with_inputs(
          _ => true,
          _ => @execution.execution_capacity(0L, 733600000L),
          (_, _, _, _, _) => {
            starts.val += 1
            Err(@connector.InvalidLimits)
          },
        ),
      ]
    },
  )
  assert_true(currents.val > 0)
  assert_eq(starts.val, 0)
}

///|
fn managed_source_free_expanded_import(
  mode : ManagedImportDataCase,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    query="SELECT p.id, element, position FROM UNNEST(@parents) p CROSS JOIN UNNEST(p.items) element WITH OFFSET position CROSS JOIN records r MAX_OUTPUT_ROWS 10 ORDER BY p.id, position",
    parameter_declarations=Some(
      "{\"parents\":{\"type\":\"array\",\"max_items\":4,\"items\":{\"type\":\"object\",\"fields\":{\"id\":{\"type\":\"number\",\"nullable\":false},\"items\":{\"type\":\"array\",\"nullable\":true,\"max_items\":3,\"items\":{\"type\":\"number\",\"nullable\":true}}}}}}",
    ),
    parameter_values=Some(
      "{\"parents\":[{\"id\":2,\"items\":[2,null,2]},{\"id\":1,\"items\":[1]},{\"id\":3,\"items\":[]},{\"id\":4,\"items\":null}]}",
    ),
    source_wire="[{\"id\":1,\"amount\":10},{\"id\":2,\"amount\":20}]",
    source_rows=2,
    expected_tasks=None,
    result_name="main",
    two_input_task=None,
    expected_rows=[
      "{\"id\":1,\"element\":1,\"position\":0}", "{\"id\":1,\"element\":1,\"position\":0}",
      "{\"id\":2,\"element\":2,\"position\":0}", "{\"id\":2,\"element\":2,\"position\":0}",
      "{\"id\":2,\"element\":null,\"position\":1}", "{\"id\":2,\"element\":null,\"position\":1}",
      "{\"id\":2,\"element\":2,\"position\":2}", "{\"id\":2,\"element\":2,\"position\":2}",
    ],
    prior_execution=21170378L,
    expected_policy=None,
  )
}

///|
test "source-free expanded parent and acquired right execute on the original finite Ledger" {
  managed_source_free_expanded_import(Complete)
}

///|
test "expanded left import refusal precedes decoding with its independent Source retained" {
  managed_source_free_expanded_import(RefuseImport)
}

///|
test "cancelled expanded left import cannot grow or decode a later original row" {
  managed_source_free_expanded_import(CancelImport)
}

///|
fn managed_joined_object_import(mode : ManagedImportDataCase) -> Unit raise {
  managed_import_data_chain(
    mode,
    query="WITH parents AS (FROM UNNEST(@parents) p |> SELECT id, items), expanded AS (FROM parents p |> JOIN records r ON p.id = r.id MAX_OUTPUT_ROWS 4 |> CROSS JOIN UNNEST(p.items) e WITH OFFSET position |> SELECT p.id, e.*, position |> ORDER BY p.id, position) FROM expanded |> RESULT answer",
    parameter_declarations=Some(
      "{\"parents\":{\"type\":\"array\",\"max_items\":4,\"items\":{\"type\":\"object\",\"fields\":{\"id\":{\"type\":\"number\",\"nullable\":false},\"items\":{\"type\":\"array\",\"nullable\":true,\"max_items\":3,\"items\":{\"type\":\"object\",\"nullable\":true,\"fields\":{\"code\":{\"type\":\"number\",\"nullable\":false},\"label\":{\"type\":\"string\",\"nullable\":true}}}}}}}}",
    ),
    parameter_values=Some(
      "{\"parents\":[{\"id\":2,\"items\":[{\"code\":20,\"label\":null},null,{\"code\":20,\"label\":null}]},{\"id\":1,\"items\":[{\"code\":10,\"label\":\"a\"}]},{\"id\":3,\"items\":[]},{\"id\":4,\"items\":null}]}",
    ),
    source_wire="[{\"id\":2,\"amount\":null},{\"id\":1,\"amount\":10}]",
    source_rows=2,
    expected_tasks=None,
    result_name="answer",
    two_input_task=None,
    expected_rows=[
      "{\"id\":1,\"code\":10,\"label\":\"a\",\"position\":0}", "{\"id\":2,\"code\":20,\"label\":null,\"position\":0}",
      "{\"id\":2,\"code\":null,\"label\":null,\"position\":1}", "{\"id\":2,\"code\":20,\"label\":null,\"position\":2}",
    ],
    prior_execution=26641742L,
    expected_policy=None,
  )
}

///|
test "joined object UNNEST star preserves its acquired original task budget" {
  managed_joined_object_import(Complete)
}

///|
test "joined recursive carried data refuses import before decoding on the same Source" {
  managed_joined_object_import(RefuseImport)
}

///|
test "cancelled joined recursive data cannot grow or decode a later original row" {
  managed_joined_object_import(CancelImport)
}

///|
test "coalesced USING target keeps original right and left values within the same Ledger" {
  managed_import_data_chain(
    Complete,
    query="FROM records AS l |> RIGHT JOIN records AS r USING (id) MAX_OUTPUT_ROWS 10 |> SET id = -id |> SELECT id AS `current`, l.id AS left_original, r.id AS right_original |> ORDER BY right_original",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"current\":-1,\"left_original\":1,\"right_original\":1}", "{\"current\":-2,\"left_original\":2,\"right_original\":2}",
      "{\"current\":-3,\"left_original\":3,\"right_original\":3}", "{\"current\":-3,\"left_original\":3,\"right_original\":3}",
      "{\"current\":-3,\"left_original\":3,\"right_original\":3}", "{\"current\":-3,\"left_original\":3,\"right_original\":3}",
    ],
    prior_execution=20770160L,
    expected_policy=None,
  )
}

///|
test "coalesced USING import refusal precedes decode and preserves the same Source" {
  managed_import_data_chain(
    RefuseImport,
    query="FROM records AS l |> RIGHT JOIN records AS r USING (id) MAX_OUTPUT_ROWS 10 |> SET id = -id |> SELECT id AS `current`, l.id AS left_original, r.id AS right_original |> ORDER BY right_original",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"current\":-1,\"left_original\":1,\"right_original\":1}", "{\"current\":-2,\"left_original\":2,\"right_original\":2}",
      "{\"current\":-3,\"left_original\":3,\"right_original\":3}", "{\"current\":-3,\"left_original\":3,\"right_original\":3}",
      "{\"current\":-3,\"left_original\":3,\"right_original\":3}", "{\"current\":-3,\"left_original\":3,\"right_original\":3}",
    ],
    prior_execution=20770160L,
    expected_policy=None,
  )
}

///|
test "cancelled coalesced USING chain cannot import a later original row" {
  managed_import_data_chain(
    CancelImport,
    query="FROM records AS l |> RIGHT JOIN records AS r USING (id) MAX_OUTPUT_ROWS 10 |> SET id = -id |> SELECT id AS `current`, l.id AS left_original, r.id AS right_original |> ORDER BY right_original",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"current\":-1,\"left_original\":1,\"right_original\":1}", "{\"current\":-2,\"left_original\":2,\"right_original\":2}",
      "{\"current\":-3,\"left_original\":3,\"right_original\":3}", "{\"current\":-3,\"left_original\":3,\"right_original\":3}",
      "{\"current\":-3,\"left_original\":3,\"right_original\":3}", "{\"current\":-3,\"left_original\":3,\"right_original\":3}",
    ],
    prior_execution=20770160L,
    expected_policy=None,
  )
}

///|
test "empty original Source global aggregate retains its singleton through ordering" {
  managed_import_data_chain(
    Complete,
    query="SELECT 1 AS marker FROM records ORDER BY COUNT(*) + 1",
    source_wire="[]",
    source_rows=0,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=["{\"marker\":1}"],
    prior_execution=20400678L,
    expected_policy=None,
  )
}

///|
test "empty Source count import refusal precedes decode and preserves original parents" {
  managed_import_data_chain(
    RefuseImport,
    query="SELECT 1 AS marker FROM records ORDER BY COUNT(*) + 1",
    source_wire="[]",
    source_rows=0,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=["{\"marker\":1}"],
    prior_execution=20400678L,
    expected_policy=None,
  )
}

///|
test "cancelled empty Source count cannot decode a new row or publish its singleton" {
  managed_import_data_chain(
    CancelImport,
    query="SELECT 1 AS marker FROM records ORDER BY COUNT(*) + 1",
    source_wire="[]",
    source_rows=0,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=["{\"marker\":1}"],
    prior_execution=20400678L,
    expected_policy=None,
  )
}

///|
fn window_group_original_data_chain(mode : ManagedImportDataCase) -> Unit raise {
  managed_import_data_chain(
    mode,
    format=@frontend.Sql,
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    query="WITH raw AS (SELECT id, COALESCE(amount,0) AS occurred_ms, IF(id <= 2,'a','b') AS cohort, amount FROM records) FROM raw AS r |> row_window(kind:'fixed',time:r.occurred_ms,size:'1m')|> window_group(by:[r.cohort],aggregates:{n:{fn:'count'},total:{fn:'sum',field:r.amount}}) |> SELECT window_start,window_end,cohort,n,total |> ORDER BY window_start,window_end,cohort",
    source_wire="[{\"id\":3,\"amount\":30},{\"id\":1,\"amount\":null},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":30}]",
    source_rows=4,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"window_start\":0,\"window_end\":60000,\"cohort\":\"a\",\"n\":2,\"total\":20}",
      "{\"window_start\":0,\"window_end\":60000,\"cohort\":\"b\",\"n\":2,\"total\":60}",
    ],
    prior_execution=21807504L,
    expected_policy=None,
  )
}

///|
test "window group fields preserve original grouped rows and ordering on the same Ledger" {
  window_group_original_data_chain(Complete)
}

///|
test "window group import refusal preserves original task without decoding a row" {
  window_group_original_data_chain(RefuseImport)
}

///|
test "window group cancellation preserves original input and cleanup without publishing rows" {
  window_group_original_data_chain(CancelImport)
}

///|
fn opposing_analytic_original_data_chain(
  mode : ManagedImportDataCase,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    format=@frontend.Sql,
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    query="SELECT 0 AS a, 0 AS b, 0 AS c UNION ALL (FROM records |> SELECT id AS first, amount AS second, -id |> SELECT * REPLACE (ROW_NUMBER() OVER (ORDER BY first DESC) AS first, ROW_NUMBER() OVER (ORDER BY second) AS second)) ORDER BY a, b, c",
    source_wire="[{\"id\":2,\"amount\":20},{\"id\":1,\"amount\":10}]",
    source_rows=2,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"a\":0,\"b\":0,\"c\":0}", "{\"a\":1,\"b\":2,\"c\":-2}", "{\"a\":2,\"b\":1,\"c\":-1}",
    ],
    prior_execution=23769376L,
    expected_policy=None,
  )
}

///|
test "opposing analytic replacements preserve original ranks and union rows on the same Ledger" {
  opposing_analytic_original_data_chain(Complete)
}

///|
test "opposing analytic import refusal precedes decode and retains original ranks and Source" {
  opposing_analytic_original_data_chain(RefuseImport)
}

///|
test "opposing analytic cancellation cannot decode later input or publish replacement ranks" {
  opposing_analytic_original_data_chain(CancelImport)
}

///|
fn renamed_unpivot_original_data_chain(
  mode : ManagedImportDataCase,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    format=@frontend.Text,
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    query="SELECT 0 AS a, 0 AS b, 'anchor' AS c UNION ALL (FROM records |> SELECT id AS kept, -amount |> SET kept = 7 |> RENAME kept AS renamed |> UNPIVOT INCLUDE NULLS(value FOR label IN(renamed)) AS fresh |> SELECT *) ORDER BY a NULLS LAST, b NULLS LAST, c",
    source_wire="[{\"id\":1,\"amount\":10},{\"id\":2,\"amount\":20}]",
    source_rows=2,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"a\":-20,\"b\":7,\"c\":\"renamed\"}", "{\"a\":-10,\"b\":7,\"c\":\"renamed\"}",
      "{\"a\":0,\"b\":0,\"c\":\"anchor\"}",
    ],
    prior_execution=23116774L,
    expected_policy=None,
  )
}

///|
test "renamed unpivot label preserves original current columns union and ordering on the same Ledger" {
  renamed_unpivot_original_data_chain(Complete)
}

///|
test "renamed unpivot import refusal precedes decode and keeps original label and Source" {
  renamed_unpivot_original_data_chain(RefuseImport)
}

///|
test "renamed unpivot cancellation cannot decode new input or publish a later label" {
  renamed_unpivot_original_data_chain(CancelImport)
}

///|
fn unpivot_borrowed_original_data_chain(
  mode : ManagedImportDataCase,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    format=@frontend.Sql,
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    query="SELECT 'anchor' AS a, 0 AS b, 0 AS c, 'anchor' AS d UNION ALL (FROM records |> SELECT id AS kept, 'user' AS extra, -amount |> UNPIVOT INCLUDE NULLS(value FOR extra IN(kept)) |> SELECT *) ORDER BY a, b NULLS LAST, c, d",
    source_wire="[{\"id\":1,\"amount\":10},{\"id\":2,\"amount\":20}]",
    source_rows=2,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"a\":\"anchor\",\"b\":0,\"c\":0,\"d\":\"anchor\"}", "{\"a\":\"user\",\"b\":-20,\"c\":2,\"d\":\"kept\"}",
      "{\"a\":\"user\",\"b\":-10,\"c\":1,\"d\":\"kept\"}",
    ],
    prior_execution=23647512L,
    expected_policy=None,
  )
}

///|
test "unpivot name collision preserves borrowed current text and complete positional rows on the same Ledger" {
  unpivot_borrowed_original_data_chain(Complete)
}

///|
test "borrowed unpivot import refusal precedes decode and retains original current fields" {
  unpivot_borrowed_original_data_chain(RefuseImport)
}

///|
test "borrowed unpivot cancellation cannot decode later input or publish copied cells" {
  unpivot_borrowed_original_data_chain(CancelImport)
}

///|
fn pivot_original_binding_data_chain(
  mode : ManagedImportDataCase,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    query="SELECT 0 AS a, 0 AS b, 0 AS c UNION ALL (FROM records |> SELECT id AS value, -amount, 'A' AS axis |> AS r |> SET value = 7 |> PIVOT(SUM(r.value) AS total FOR axis IN('A')) |> SELECT *) ORDER BY a, b NULLS LAST, c NULLS LAST",
    source_wire="[{\"id\":1,\"amount\":10},{\"id\":2,\"amount\":20},{\"id\":3,\"amount\":10}]",
    source_rows=3,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=[
      "{\"a\":0,\"b\":0,\"c\":0}", "{\"a\":7,\"b\":-20,\"c\":2}", "{\"a\":7,\"b\":-10,\"c\":4}",
    ],
    prior_execution=23313268L,
    expected_policy=None,
  )
}

///|
test "pivot retains immutable aggregate and current key on the same Ledger" {
  pivot_original_binding_data_chain(Complete)
}

///|
test "pivot original binding import refusal precedes decode" {
  pivot_original_binding_data_chain(RefuseImport)
}

///|
test "pivot original binding cancellation cannot publish later input" {
  pivot_original_binding_data_chain(CancelImport)
}

///|
fn set_join_original_operands_data_chain(
  mode : ManagedImportDataCase,
  distinct~ : Bool = false,
) -> Unit raise {
  managed_import_data_chain(
    mode,
    format=@frontend.Sql,
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    query="SELECT l.id AS id, r.amount AS amount FROM records AS l JOIN records AS r ON l.id = r.id MAX_OUTPUT_ROWS 10 WHERE l.id = 1 " +
      (if distinct { "UNION DISTINCT" } else { "UNION ALL" }) +
      " SELECT l.id AS id, r.amount AS amount FROM records AS l JOIN records AS r ON l.id = r.id MAX_OUTPUT_ROWS 10 WHERE l.id >= 2 ORDER BY amount NULLS LAST, id",
    source_wire="[{\"id\":3,\"amount\":null},{\"id\":1,\"amount\":10},{\"id\":2,\"amount\":20},{\"id\":2,\"amount\":20}]",
    source_rows=4,
    expected_tasks=None,
    two_input_task=None,
    result_name="main",
    expected_rows=if distinct {
      [
        "{\"id\":1,\"amount\":10}", "{\"id\":2,\"amount\":20}", "{\"id\":3,\"amount\":null}",
      ]
    } else {
      [
        "{\"id\":1,\"amount\":10}", "{\"id\":2,\"amount\":20}", "{\"id\":2,\"amount\":20}",
        "{\"id\":2,\"amount\":20}", "{\"id\":2,\"amount\":20}", "{\"id\":3,\"amount\":null}",
      ]
    },
    // The related DISTINCT control keeps the existing fixture's stricter
    // retained-prefix pressure, not an inferred ordinary runtime quantity.
    prior_execution=if distinct { 261216696L } else { 22532982L },
    expected_policy=None,
  )
}

///|
test "set JOIN preserves both original operands duplicates and nullable output on the same Ledger" {
  set_join_original_operands_data_chain(Complete)
}

///|
test "set JOIN original operands import refusal precedes decode" {
  set_join_original_operands_data_chain(RefuseImport)
}

///|
test "set JOIN original operands cancellation cannot publish later input" {
  set_join_original_operands_data_chain(CancelImport)
}

///|
test "set JOIN distinct merge preserves original nullable identity and duplicate comparison" {
  set_join_original_operands_data_chain(Complete, distinct=true)
}
