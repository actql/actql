///|
fn full_sequence_local_prepared() -> @publication_host.PreparedClientProgram {
  let assets = @publication_host.client_local_product_assets()
  let body = @json.parse(assets.environment) catch {
    _ => abort("original bundled Environment JSON invalid")
  }
  guard body is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    abort("original bundled Environment identity missing")
  }
  let environment = @publication_host.admit_client_check_environment(
    assets.environment,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  @publication_host.prepare_effect_free_client_program(
    (
      #|{"version":"actql/0.1","id":"full-sequence-original","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1},{"id":2}]},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"source","result":"rows"}}}}
    ),
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
test "Local generated execution consumes the original compilation full sequence" {
  let prepared = full_sequence_local_prepared()
  let limits = @publication_host.prepared_client_values_sequence_limits(
    prepared,
  )
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  ignore(
    @publication_host.issue_prepared_client_task_compilation(
      prepared, manifests, limits, 1000, 1000, 1000000, 100000, 100,
    ).unwrap(),
  )
  let original = @publication_host.prepare_prepared_client_full_sequence(
    prepared, 0, limits,
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let asset_contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequences = prepare_client_local_sequences(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_eq(sequences.length(), 1)
  assert_true(
    physical_equal(
      original,
      @execution.generated_prepared_sequence(sequences[0]),
    ),
  )
  let foreign = full_sequence_local_prepared()
  let other = prepare_client_local_sequences(
    foreign,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_false(
    physical_equal(original, @execution.generated_prepared_sequence(other[0])),
  )
  let tighter = @publication_host.with_prepared_client_values_row_limit(
    prepared, 1,
  ).unwrap()
  assert_true(
    prepare_client_local_sequences(
      tighter,
      asset_contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    )
    is None,
  )
}

///|
test "split Local tasks prepare each original Fragment once and retain just the result" {
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  for count in [10, 20, 50] {
    let stages = [
      (
        #|{"id":"left","inputs":{},"steps":[{"as":"a","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]}}],"results":{"rows":{"from":"a","fields":["id"]}}}
      ),
      (
        #|{"id":"right","inputs":{},"steps":[{"as":"b","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2}]}}],"results":{"rows":{"from":"b","fields":["id"]}}}
      ),
      (
        #|{"id":"s0","inputs":{"a":{"result":{"stage":"left","result":"rows"}},"b":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"a","append":{"with":"b"},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id"]}}}
      ),
    ]
    let fields = ["\"id\""]
    let mut field = "id"
    for index in 1..<=count {
      let previous = index - 1
      let operation = if index % 2 == 1 {
        let output = "n\{index}"
        let operation = "{\"from\":\"r\",\"derive\":{\"\{output}\":\"\{field} + 1\"},\"as\":\"out\"}"
        field = output
        fields.push("\"\{field}\"")
        operation
      } else {
        "{\"from\":\"r\",\"filter\":\"\{field} >= 0\",\"as\":\"out\"}"
      }
      let projection = if index == count {
        "\"\{field}\""
      } else {
        fields.join(",")
      }
      stages.push(
        "{\"id\":\"s\{index}\",\"inputs\":{\"r\":{\"result\":{\"stage\":\"s\{previous}\",\"result\":\"rows\"}}},\"steps\":[\{operation}],\"results\":{\"rows\":{\"from\":\"out\",\"fields\":[\{projection}]}}}",
      )
    }
    let units = stages.join(",")
    let program = "{\"version\":\"actql/0.1\",\"id\":\"fragment-generation-count\",\"stages\":[\{units}],\"results\":{\"answer\":{\"from\":{\"stage\":\"s\{count}\",\"result\":\"rows\"}}}}"
    let prepared = single_installed_task_inventory_prepared(
      program,
      stages.length(),
    )
    let graph = @publication_host.prepared_client_graph(prepared)
    assert_eq(@strategy.graph_task_count(graph), count + 3)
    let mut created = 0
    let sequences = prepare_client_local_sequences_owned(
      Pure(prepared),
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      observe_fragments=Some(fragments => created += fragments),
      complete_input_rows=None,
    ).unwrap()
    assert_eq(sequences.length(), @strategy.graph_task_count(graph))
    assert_eq(created, count)
    let requirements = prepare_source_free_runtime_requirements_result(
      prepared,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
    let setup = open_source_free_local_retained_host_on_ledger(
      prepared,
      ledger,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      requirements=Some(requirements),
    ).unwrap()
    let mut peak_holdings = 0
    let result = execute_source_free_local_tasks_guarded(setup, 64, 100000, () => {
      peak_holdings = Int32::max(
        peak_holdings,
        @resources.ledger_usage(ledger).holdings,
      )
      true
    }).unwrap()
    let rows = result.rows().unwrap()
    assert_eq(rows.length(), 2)
    for row in 0..<rows.length() {
      let seed = row + 1
      let expected : Map[String, Json] = {
        "id": Json::number(seed.to_double()),
      }
      for index = 1; index <= count; index = index + 2 {
        expected["n\{index}"] = Json::number(
          (seed + (index + 1) / 2).to_double(),
        )
      }
      assert_eq(@json.parse(rows[row]), Json::object(expected))
    }
    let (lookup, _) = result.tasks
    let final_task = @strategy.graph_result_task(graph, 0).unwrap()
    let live = []
    for task in 0..<@strategy.graph_task_count(graph) {
      if lookup(task) is Some(_) {
        live.push(task)
      }
    }
    assert_eq(live, [final_task])
    // APPEND briefly owns its output alongside both inputs. Later tasks
    // each own an output alongside a single input.
    assert_eq(peak_holdings, 3)
    assert_eq(@resources.ledger_usage(ledger).holdings, 1)
    assert_true(result.close())
    assert_eq(@resources.ledger_usage(ledger).holdings, 0)
  }
}
