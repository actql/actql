///|
// Independent authored Resource envelope; only this fixture issuer accepts it.
fn keyed_work_resource() -> String {
  "{\"$actql_ref\":\"resource\",\"authority_scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"boundary_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"identity_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"provider_identity_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"provider_namespace\":\"content-fixture\",\"resource_kind\":\"file\",\"version\":\"actql-resource-ref/0.1\"}"
}

///|
fn keyed_work_original_sequence(
  prepared : PreparedClientEffectComputation,
  plan : ClientEffectKeyedPlanGraph,
) -> @execution.GeneratedSequence raise {
  let assets = client_local_product_assets()
  let (stage, task, step) = client_effect_keyed_plan_graph_coordinates(plan)
  let fragment = Some(assets.fragment)
  let contracts = @local_query_time.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    fragment,
    assets.ordered,
  ).unwrap()
  let sequences = @local_query_time.prepare_client_effect_local_sequences(
    prepared,
    contracts,
    assets.values,
    fragment,
    assets.ordered,
  ).unwrap()
  let graph = @strategy.checked_effect_computation_graph(prepared.graph)
  assert_eq(
    @strategy.graph_stage_operation_task(graph, stage, step),
    Some(task),
  )
  sequences[task]
}

///|
// Use the same bound receiving port as the installed Source-only Effect.
fn prepare_keyed_work_bound_left(
  parent : ClientEffectKeyedOriginal,
  allowed : ClientEffectAllowedRun,
  original : @acquisition.SourceAcquisition,
  row : @row_host.RowCapturedInput,
  generated : @execution.GeneratedSequence,
) -> (ClientKeyedLeftRead, @strategy.CapturedEffectRunDAG) raise {
  let prepared = parent.prepared
  let graph = @strategy.checked_effect_computation_graph(prepared.graph)
  let direct = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  guard client_direct_acquisition_occurrence_at(direct, 0)
    is Some((_, _, source_task)) else {
    fail("original Whole Source occurrence")
  }
  let owner = @strategy.graph_task_owner(graph, source_task).unwrap()
  let assessment = @planning.assess_checked_source_pushdown(
    WholeInputRoute(original),
    owner,
    None,
    {
      work: 1000000,
      bindings: 100,
      name_bytes: 20000,
      expression: client_standard_values_sequence_limits().expressions,
    },
  ).unwrap()
  let reads : Array[@strategy_view.PlannedSourceRead] = [
    OriginalRead(original, assessment),
  ]
  let physical = plan_client_source_decisions(direct, reads[:], 1000000)
    .unwrap()
    .bind()
    .unwrap()
  let source = @row_host.row_captured_input_source(row).unwrap()
  let bound = bind_client_effect_compiled_run(
    prepared,
    allowed,
    parent.definition,
  ).unwrap()
  let host = @strategy.open_source_inputs_effect_run_dag(
    prepared_client_effect_run_graph(bound),
    physical,
    [source],
    parent.ledger,
  ).unwrap()
  let captures = @row_host.borrow_dag_row_captured_inputs(
    [row],
    parent.ledger,
    10000,
  ).unwrap()
  (
    prepare_client_effect_bound_keyed_left(
      parent,
      host,
      captures,
      generated,
      10000,
      10000,
      None,
    ).unwrap(),
    host,
  )
}

///|
// Actual checked generic Source capture and Request/lookup originals. This
// component has no provider send, durable Store or physical stop acceptance.
fn keyed_work_original_fixture(
  rows_wire : String,
  max_rows : Int32,
  max_work : Int32,
  completion~ : Bool = false,
  lookup_total_bytes? : Int32,
  lookup_decoded_bytes? : Int32,
  nullable_path~ : Bool = false,
  source_run? : Ref[@row_host.RowRun?],
  resources~ : Array[String]? = None,
) -> (ClientKeyedLookupInput, () -> Bool, @row_host.RowDeclaration) raise {
  let (prepared, keyed, declaration) = generic_file_effect_fixture(
    whole=true,
    lookup_bytes=lookup_total_bytes.unwrap_or(
      if completion {
        1000000
      } else {
        32768
      },
    ),
    lookup_decoded_bytes?,
    nullable_path~,
  )
  let measured = measure_client_effect_generic_keyed_plan_construction(
    prepared,
    keyed,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let graph = issue_client_effect_keyed_plan_graph(
    measured, 1000000, 100000, 100,
  ).unwrap()
  let generated = keyed_work_original_sequence(prepared, graph)
  let limits = run_materials_limits()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "generic-scope", "generic-original", "2026-11-15T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let compiled = client_effect_allowed_keyed_run(allowed, graph, definition).unwrap()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "generic-whole",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: if completion {
      1024
    } else {
      100
    },
    holdings: if completion {
      1024
    } else {
      100
    },
    // The Source still owns its 1MiB transfer reservation while the 101
    // component children each retain their existing 8192-byte envelope.
    transfer_bytes: if completion {
      2000000L
    } else {
      1000000L
    },
    retained_bytes: if completion {
      536870912L
    } else {
      67108864L
    },
    execution_bytes: if completion {
      536870912L
    } else {
      67108864L
    },
  }).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 100000L, 100000L).unwrap()
  let inventory = @resources.begin_original_ledger_inventory(
    ledger,
    bootstrap,
    if completion {
      1024
    } else {
      50
    },
    if completion {
      1024
    } else {
      50
    },
    0,
  ).unwrap()
  let parent = bind_client_effect_keyed_original(
    prepared, compilation, compiled, definition, request, graph, keyed, ledger, inventory,
  ).unwrap()
  let original = prepare_client_effect_source_acquisition(prepared, 0, 0).unwrap()
  let owner = @strategy.graph_task_owner(
    @strategy.checked_effect_computation_graph(prepared.graph),
    0,
  ).unwrap()
  let sequence = @lower.prepare_sequence_prefix(owner, 0, limits.sequence).unwrap()
  let selected = @row_host.prepare_row_input_acquisition(
    original,
    @checked.source_identity(
      @strategy.graph_program(
        @strategy.checked_effect_computation_graph(prepared.graph),
      ),
    ),
    sequence,
    whole_source_capture_contracts(),
    declaration,
    {
      max_rows,
      page: { max_bytes: 1000000, max_nodes: 100000, max_depth: 20, max_rows, },
      retention: {
        max_nodes: 10000,
        max_text_bytes: 1000000,
        max_depth: 20,
        max_work: 1000000,
      },
      wire: {
        max_columns: 10,
        max_order_work: 10000,
        max_bytes: 1000000,
        max_nodes: 10000,
        max_depth: 20,
      },
    },
  ).unwrap()
  let settled = Ref(false)
  let stopped = Ref(false)
  let run = @row_host.start_accounted_row_input_acquisition(
    selected,
    None,
    "generic-source",
    _ => settled.val,
    ledger,
    1000000L,
    1000000L,
  ).unwrap()
  @row_host.begin_row_run_with_page_limits(
    run,
    { max_bytes: 1000000, max_nodes: 100000, max_depth: 20, max_rows, },
    max_rows,
    reference_issuer=Some(
      @values.bind_reference_issuer(
        (_, wire) => {
          resources
          .map(values => values.contains(wire))
          .unwrap_or(wire == keyed_work_resource())
        },
        _ => true,
      ),
    ),
  ).unwrap()
  let responses = @row_host.borrow_row_input_run_responses(run, selected).unwrap()
  @row_host.bind_row_run_response_borrow_cleanup(responses, () => stopped.val).unwrap()
  let bytes = @utf8.encode(rows_wire)
  let charge = @row_host.charge_row_run_page(run, bytes).unwrap()
  assert_eq(
    @row_host.accept_charged_row_run_page(run, charge, bytes).unwrap(),
    max_rows,
  )
  @row_host.finish_row_run(run).unwrap()
  settled.val = true
  assert_true(whole_row_validate(run))
  if source_run is Some(original) {
    original.val = Some(run)
  }
  let capture = @row_host.capture_row_run(run).unwrap()
  let source = @row_host.row_capture_source(capture).unwrap()
  let rows = @row_host.row_capture_input(capture).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 1000000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let identity = @query.identify_captured_source_relation(
    source,
    max_rows,
    {
      max_nodes: 10000,
      max_text_bytes: 1000000,
      max_depth: 20,
      max_work: 1000000,
    },
    wire,
    wire,
    { max_fields: 10, max_bytes: 1000000, max_nodes: 10000, max_depth: 20, },
    1000000,
    retain_body_bytes=1000000,
  ).unwrap()
  let logical = issue_captured_whole_source_input_logical(
    @strategy.checked_effect_computation_graph(prepared.graph),
    source,
    identity,
    original,
    task=0,
  ).unwrap()
  let observation = @row_host.issue_row_input_source_evidence(
    selected,
    capture,
    identity,
    logical,
    client_request_authority_scope_cid(request),
    @planning.source_acquisition_evidence_facts(original).unwrap().source_data_policy_cid,
    "2026-11-15T00:00:01.000Z",
  ).unwrap()
  let (left, host) = prepare_keyed_work_bound_left(
    parent, allowed, original, rows, generated,
  )
  let lookup = start_client_effect_keyed_prefix_lookup_input(
    parent, left, 1000000, max_work, max_work,
  ).unwrap()
  if completion {
    prepare_client_effect_keyed_generic_source_metadata(
      parent,
      lookup,
      identity,
      logical,
      observation,
      generic_keyed_retention_fixture(),
      1000000,
      100000,
      100,
      retained_source_metadata=0L,
    ).unwrap()
    |> ignore
  }
  let closed = Ref(false)
  let cleanup = fn() {
    if closed.val {
      return true
    }
    stop_client_keyed_lookup_input(lookup)
    let mut complete = false
    for _ in 0..<100000 {
      if cleanup_client_keyed_lookup_input(lookup, 64).unwrap() {
        complete = true
        break
      }
    }
    if !complete {
      return false
    }
    let dag = @strategy.captured_effect_run_dag(host)
    @strategy.stop_captured_dag(dag)
    if !@strategy.retire_captured_task_outputs(dag) {
      return false
    }
    stopped.val = true
    @row_host.close_accounted_row_run(run).unwrap()
    let finished = @resources.finish_original_ledger_inventory(ledger, true).unwrap()
    let usage = @resources.ledger_usage(ledger)
    closed.val = finished &&
      usage.reserved_retention_bytes == 0L &&
      usage.reserved_execution_bytes == 0L
    closed.val
  }
  (lookup, cleanup, declaration)
}

///|
test "keyed canonical request search fits original finite work for 101 distinct versions" {
  // Resource envelope is an independently authored fixture, not execution
  // authority. Versions are distinct and their physical requests are never sent.
  let resource = keyed_work_resource()
  let rows = Array::makei(101, index => {
    "{\"path\":\"same.txt\",\"resource\":" +
    resource +
    ",\"version\":\"v" +
    index.to_string() +
    "\"}"
  })
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    "[" + rows.join(",") + "]",
    101,
    1000000,
  )
  defer cleanup() |> ignore
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  for row in 0..<101 {
    let preparation = start_client_keyed_lookup_request(lookup, row).unwrap()
    let mut original = None
    for _ in 0..<10000 {
      match advance_client_keyed_lookup_request(lookup, preparation) {
        ClientKeyedRequestContinue(..) => ()
        ClientKeyedRequestComplete(request, ..) => {
          original = Some(request)
          break
        }
        ClientKeyedRequestFailed(_, ..) => fail("request construction failed")
      }
    }
    let request = original.unwrap()
    let retained = retain_client_keyed_lookup_planned_request(lookup, request)
    if retained is Err(_) {
      println(
        "KEYED_WORK row=\{row} allowance=\{lookup.max_work} spent=\{client_keyed_lookup_input_work(lookup)} charged=\{lookup.work}",
      )
    }
    retained.unwrap()
  }
  assert_eq(lookup.known.length(), 101)
  assert_true(client_keyed_lookup_input_work(lookup) <= 1000000L)
  println(
    "KEYED_WORK complete allowance=\{lookup.max_work} spent=\{client_keyed_lookup_input_work(lookup)}",
  )
  let original_order = lookup.key_order
  assert_true(cleanup())
  assert_true(lookup.key_order.is_empty())
  assert_false(physical_equal(lookup.key_order, original_order))
}

///|
fn keyed_work_request(
  lookup : ClientKeyedLookupInput,
  row : Int32,
) -> ClientKeyedRequest raise {
  let preparation = start_client_keyed_lookup_request(lookup, row).unwrap()
  for _ in 0..<10000 {
    match advance_client_keyed_lookup_request(lookup, preparation) {
      ClientKeyedRequestContinue(..) => ()
      ClientKeyedRequestComplete(request, ..) => return request
      ClientKeyedRequestFailed(_, ..) => fail("actual keyed Request failed")
    }
  }
  fail("actual keyed Request did not complete")
}

///|
fn keyed_work_rows(count : Int32) -> String {
  "[" +
  Array::makei(count, index => {
    "{\"path\":\"same.txt\",\"resource\":" +
    keyed_work_resource() +
    ",\"version\":\"v" +
    index.to_string() +
    "\"}"
  }).join(",") +
  "]"
}

///|
test "keyed request planning keeps canonically equivalent versions in separate slots" {
  let versions = ["étag", "e\u{0301}tag", "étag"]
  let listing = versions.map(version => {
    "{\"path\":\"same.txt\",\"resource\":" +
    keyed_work_resource() +
    ",\"version\":\"" +
    version +
    "\"}"
  })
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    "[" + listing.join(",") + "]",
    versions.length(),
    1000000,
  )
  defer cleanup() |> ignore
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  for row, version in versions {
    let request = keyed_work_request(lookup, row)
    let wire = client_keyed_request_wire(request, 4096, 256, 16).unwrap()
    assert_true(
      @json.parse(wire) is Object(fields) &&
      fields.get("version") == Some(Json::string(version)),
    )
    retain_client_keyed_lookup_planned_request(lookup, request).unwrap()
  }
  let identity = finish_client_keyed_lookup_request_plan(
    lookup, 16384, 1024, 20,
  ).unwrap()
  let (keys, _, _, _) = client_keyed_lookup_request_identity_parts(identity)
  assert_eq(@publication.lookup_request_key_set_tuple_count(keys), Some(2))
  assert_eq(client_keyed_lookup_usage(lookup.left), (0L, 0L, 0L, 0L, 0L, 0L))
  assert_true(cleanup())
}

///|
test "keyed lookup retains the attempted fourth send and stops before a fifth" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  for clock in [1L, 2L, 3L] {
    observe_client_keyed_request_attempt(request, 1L, clock).unwrap()
  }
  assert_eq(client_keyed_lookup_usage(lookup.left), (1L, 3L, 3L, 0L, 0L, 2L))
  assert_true(
    observe_client_keyed_request_attempt(request, 1L, 4L)
    is Err(LookupLimit("network_attempts")),
  )
  assert_eq(client_keyed_lookup_usage(lookup.left), (1L, 4L, 4L, 0L, 0L, 3L))
  assert_true(
    observe_client_keyed_request_attempt(request, 1L, 5L)
    is Err(LookupLimit("network_attempts")),
  )
  assert_eq(client_keyed_lookup_usage(lookup.left), (1L, 4L, 4L, 0L, 0L, 3L))
  assert_true(cleanup())
}

///|
test "keyed canonical slot comparison preserves one-short original work refusal" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(2),
    2,
    1000000,
  )
  defer cleanup() |> ignore
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  let first = keyed_work_request(lookup, 0)
  retain_client_keyed_lookup_planned_request(lookup, first).unwrap()
  let second = keyed_work_request(lookup, 1)
  // Independently authored canonical request body. Planning encodes it once
  // and charges those bytes before its actual slot comparison.
  let wire = "{\"resource\":" + keyed_work_resource() + ",\"version\":\"v1\"}"
  // The fixed canonical versions first differ at the digit before the final
  // two delimiters. Length is compared once; each inspected UTF-16 pair costs2.
  let probe = 1 + 2 * (wire.length() - 2)
  let spent = client_keyed_lookup_input_work(lookup).to_int()
  assert_true(
    charge_keyed_lookup_input_work(
      lookup,
      lookup.max_work - spent - (wire.length() + probe - 1),
    ),
  )
  let before = client_keyed_lookup_input_work(lookup)
  assert_true(
    retain_client_keyed_lookup_planned_request(lookup, second)
    is Err(LookupLimit("work")),
  )
  assert_eq(
    client_keyed_lookup_input_work(lookup),
    before + wire.length().to_int64() + probe.to_int64() - 2L,
  )
  assert_eq(lookup.known.length(), 1)
  assert_eq(lookup.key_order, [0])
  assert_true(find_client_keyed_lookup_response(lookup, second) is Err(_))
  assert_true(cleanup())
}

///|
test "keyed canonical slot insertion requires original retained backing before mutation" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  let request = keyed_work_request(lookup, 0)
  let usage = @resources.ledger_usage(lookup.ledger)
  let available = @resources.ledger_limits(lookup.ledger).retained_bytes -
    usage.held_bytes -
    usage.reserved_retention_bytes
  let blocker = @resources.reserve_capacity(lookup.ledger, available, 0L).unwrap()
  defer @resources.settle_capacity(lookup.ledger, blocker) |> ignore
  assert_true(
    retain_client_keyed_lookup_planned_request(lookup, request)
    is Err(Physical(@resources.RetentionLimit)),
  )
  assert_true(lookup.known.is_empty() && lookup.key_order.is_empty())
  assert_eq(lookup.planned_requests.unwrap().length(), 0)
}

///|
test "keyed canonical slot index cannot admit foreign or stopped Request originals" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let (foreign, cleanup_foreign, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup_foreign() |> ignore
  let original = keyed_work_request(lookup, 0)
  let other = keyed_work_request(foreign, 0)
  assert_true(
    find_client_keyed_lookup_response(lookup, other)
    is Err(Assembly("foreign_or_unavailable_request")),
  )
  assert_true(lookup.known.is_empty() && lookup.key_order.is_empty())
  stop_client_keyed_lookup_input(lookup)
  assert_true(
    find_client_keyed_lookup_response(lookup, original)
    is Err(Assembly("foreign_or_unavailable_request")),
  )
  assert_true(cleanup())
  assert_true(cleanup_foreign())
}

///|
test "cooperative keyed selection seals the original request set before exposing a read" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(2),
    2,
    1000000,
  )
  defer cleanup() |> ignore
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  let mut planned = 0
  let mut yielded = false
  let mut dispatched = false
  for _ in 0..<10000 {
    match next_client_keyed_lookup_read(lookup, 1, 4096, 1024, 32).unwrap() {
      LookupYield => yielded = true
      LookupPlanProgress => {
        planned += 1
        assert_true(lookup.publication_identity is None)
      }
      LookupRead(request, -1) => {
        assert_eq(planned, 2)
        assert_true(lookup.publication_identity is Some(_))
        assert_true(
          lookup.planned_requests is Some(requests) &&
          physical_equal(requests[0].0, request),
        )
        assert_eq(request.attempts, 0L)
        dispatched = true
        break
      }
      _ => fail("request schedule did not select the original first read")
    }
  }
  assert_true(yielded)
  assert_true(dispatched)
}

///|
test "keyed I/O completion without an observed send preserves zero usage" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  assert_true(
    finish_client_keyed_request_io(request, 100L) is Err(InvalidObservation),
  )
  assert_false(request.io_complete)
  assert_true(finish_client_keyed_lookup_input(lookup) is Err(_))
  assert_true(
    observe_client_keyed_request_attempt(request, 7L, 101L)
    is Err(InvalidObservation),
  )
  assert_eq(client_keyed_lookup_usage(lookup.left), (0L, 0L, 0L, 0L, 0L, 0L))
  assert_true(cleanup())
}

///|
test "keyed request byte observations outside the safe integer domain preserve zero usage" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  assert_true(
    observe_client_keyed_request_attempt(request, 9007199254740992L, 100L)
    is Err(InvalidObservation),
  )
  assert_true(
    observe_client_keyed_request_attempt(request, 1L, 100L)
    is Err(InvalidObservation),
  )
  assert_eq(client_keyed_lookup_usage(lookup.left), (0L, 0L, 0L, 0L, 0L, 0L))
  assert_true(cleanup())
}

///|
fn keyed_work_original_listing(
  lookup : ClientKeyedLookupInput,
) -> (@query.CapturedInputSource, @execution.SuppliedRelationRead) {
  let original = lookup.left.composed.unwrap()
  let captured = @row_host.row_captured_input_at(original.captures, 0).unwrap()
  (original.sources[0], @row_host.row_capture_original_read(captured).unwrap())
}

///|
test "keyed file locator borrows exact original metadata under bounded lookup work" {
  // Decomposed e + accent and a literal %2F must survive the metadata borrow.
  let path = "cafe\u0301%2Finvoice.pdf"
  let listing = "[{\"path\":\"" +
    path +
    "\",\"resource\":" +
    keyed_work_resource() +
    ",\"version\":\"v0\"}]"
  let source_run = Ref(None)
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    listing,
    1,
    1000000,
    source_run~,
  )
  defer cleanup() |> ignore
  let (foreign, cleanup_foreign, _) = keyed_work_original_fixture(
    listing, 1, 1000000,
  )
  defer cleanup_foreign() |> ignore
  let (source, read) = keyed_work_original_listing(lookup)
  let (foreign_source, foreign_read) = keyed_work_original_listing(foreign)
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  let before = client_keyed_lookup_input_work(lookup)
  assert_true(
    start_client_keyed_file_locator(lookup, request, [foreign_source], [
      Some(foreign_read),
    ])
    is Err(Assembly("invalid_file_locator_request")),
  )
  assert_eq(client_keyed_lookup_input_work(lookup), before)
  let locator = start_client_keyed_file_locator(lookup, request, [source], [
    Some(read),
  ]).unwrap()
  // Start, three columns, one resource row, two version units, version
  // completion, path borrow, and final completion each cost one unit.
  for _ in 0..<8 {
    assert_eq(advance_client_keyed_file_locator(locator).unwrap(), None)
  }
  assert_eq(advance_client_keyed_file_locator(locator).unwrap(), Some(path))
  assert_eq(client_keyed_lookup_input_work(lookup), before + 10L)
  assert_eq(client_keyed_lookup_usage(lookup.left), (0L, 0L, 0L, 0L, 0L, 0L))
  let pending = start_client_keyed_file_locator(lookup, request, [source], [
    Some(read),
  ]).unwrap()
  assert_eq(advance_client_keyed_file_locator(pending).unwrap(), None)
  let before_close = client_keyed_lookup_input_work(lookup)
  @row_host.close_row_run(source_run.val.unwrap())
  assert_false(@query.captured_source_available(source))
  assert_false(lookup.closed)
  assert_true(
    advance_client_keyed_file_locator(pending)
    is Err(Assembly("invalid_file_locator_request")),
  )
  assert_eq(client_keyed_lookup_input_work(lookup), before_close)
  assert_true(cleanup())
  assert_true(cleanup_foreign())
}

///|
test "keyed file locator refuses missing path before send and releases its capacity" {
  let listing = "[{\"path\":null,\"resource\":" +
    keyed_work_resource() +
    ",\"version\":\"v0\"}]"
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    listing,
    1,
    1000000,
    nullable_path=true,
  )
  defer cleanup() |> ignore
  let (source, read) = keyed_work_original_listing(lookup)
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  let locator = start_client_keyed_file_locator(lookup, request, [source], [
    Some(read),
  ]).unwrap()
  for _ in 0..<6 {
    assert_eq(advance_client_keyed_file_locator(locator).unwrap(), None)
  }
  assert_true(
    advance_client_keyed_file_locator(locator)
    is Err(Assembly("file_locator_unavailable")),
  )
  assert_true(
    observe_client_keyed_request_attempt(request, 1L, 100L)
    is Err(Assembly("file_locator_unavailable")),
  )
  assert_eq(client_keyed_lookup_usage(lookup.left), (0L, 0L, 0L, 0L, 0L, 0L))
  assert_true(cleanup())
  let usage = @resources.ledger_usage(lookup.ledger)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_transfer_bytes, 0L)
}

///|
test "keyed verification charges only the active sent original request" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let (foreign, cleanup_foreign, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup_foreign() |> ignore
  let request = keyed_work_request(lookup, 0)
  let other = keyed_work_request(foreign, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  assert_eq(find_client_keyed_lookup_response(foreign, other).unwrap(), -1)
  let before = client_keyed_lookup_input_work(lookup)
  assert_true(
    charge_client_keyed_lookup_verification(lookup, request, 9)
    is Err(Assembly("invalid_verification_observation")),
  )
  assert_eq(client_keyed_lookup_input_work(lookup), before)
  observe_client_keyed_request_attempt(request, 1L, 100L).unwrap()
  observe_client_keyed_request_attempt(other, 1L, 100L).unwrap()
  charge_client_keyed_lookup_verification(lookup, request, 9).unwrap()
  for (observed, bytes) in [(other, 1), (request, 0), (request, -1)] {
    assert_true(
      charge_client_keyed_lookup_verification(lookup, observed, bytes)
      is Err(Assembly("invalid_verification_observation")),
    )
  }
  finish_client_keyed_request_io(request, 101L).unwrap()
  assert_true(
    charge_client_keyed_lookup_verification(lookup, request, 1)
    is Err(Assembly("invalid_verification_observation")),
  )
  assert_eq(client_keyed_lookup_input_work(lookup), before + 9L)
  assert_true(cleanup())
  assert_true(cleanup_foreign())
}

///|
test "keyed verification work refusal survives attempted completion and cleanup" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let request = keyed_work_request(lookup, 0)
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  let before = client_keyed_lookup_input_work(lookup)
  observe_client_keyed_request_attempt(request, 1L, 100L).unwrap()
  charge_client_keyed_lookup_verification(lookup, request, 9).unwrap()
  assert_true(
    charge_client_keyed_lookup_verification(lookup, request, 1000000)
    is Err(LookupLimit("work")),
  )
  assert_eq(client_keyed_lookup_input_work(lookup), before + 9L)
  assert_true(
    finish_client_keyed_request_io(request, 101L) is Err(LookupLimit("work")),
  )
  assert_false(request.io_complete)
  assert_true(finish_client_keyed_lookup_input(lookup) is Err(_))
  assert_true(cleanup())
  assert_eq(client_keyed_lookup_input_work(lookup), before + 9L)
}
