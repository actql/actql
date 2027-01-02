///|
fn split_expression_document(steps : Int32) -> String {
  let program = [
    (
      #|{"as":"s0","values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":1}]}}
    ),
    (
      #|{"as":"s1","values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":2}]}}
    ),
    (
      #|{"from":"s0","append":{"with":"s1"},"as":"s2"}
    ),
  ]
  let mut field = "n"
  for index in 3..<steps {
    let previous = index - 1
    if index % 2 == 1 {
      program.push(
        (
          $|{"from":"s\{previous}","derive":{"n\{index}":"\{field} + 1"},"as":"s\{index}"}
        ),
      )
      field = "n\{index}"
    } else {
      program.push(
        (
          $|{"from":"s\{previous}","filter":"\{field} >= 0","as":"s\{index}"}
        ),
      )
    }
  }
  let operations = program.join(",")
  let last = steps - 1
  (
    $|{"version":"actql/0.1","id":"split-expression-operations","stages":[{"id":"main","inputs":{},"steps":[\{operations}],"results":{"rows":{"from":"s\{last}","fields":["\{field}"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  )
}

///|
test "split FILTER and derive tasks prepare one full fragment inventory per original owner" {
  let assets = client_local_product_assets()
  let environment = @decode.open_object(
    scalar_profile_cursor(assets.environment),
  ).unwrap()
  let cid = @decode.text(
    @decode.required(environment, "evidence_bundle_cid").unwrap(),
  ).unwrap()
  let environment = admit_local_relation_check_environment(
    assets.environment,
    cid,
  ).unwrap()
  let physical : @execution.RegistryLimits = {
    max_body_bytes: 65536,
    max_body_nodes: 8192,
    max_body_depth: 64,
  }
  let contracts = @execution.admit_relation_registry(
    product_asset_value(assets.registry).unwrap(),
    product_asset_value(assets.values).unwrap(),
    physical,
  ).unwrap()
  let fragment = @execution.admit_fragment_contract(
    contracts,
    product_asset_value(assets.fragment).unwrap(),
    physical,
  ).unwrap()
  let ordered = assets.ordered.map(wire => {
    @execution.admit_ordered_contract(
      contracts,
      product_asset_value(wire).unwrap(),
      physical,
    ).unwrap()
  })
  let fragments : @execution.SequenceFragmentLimits = {
    roots: { max_roots: 100, max_pointer_bytes: 10000, max_work: 100000, },
    demands: {
      max_roots: 100,
      max_nodes: 10000,
      max_work: 100000,
      max_text_bytes: 100000,
      max_links: 10000,
    },
    physical,
    logical: {
      max_input_rows: 10L,
      max_value_bytes: 1000L,
      max_live_value_bytes: 10000L,
      max_work: 100000L,
    },
    max_input_rows: 10L,
    max_value_bytes: 1000L,
  }
  let values : @execution.ValueLimits = {
    max_nodes: 1000,
    max_text_bytes: 1000,
    max_depth: 10,
    max_work: 10000,
  }
  let base = run_materials_limits().sequence
  let limits : ClientTaskRuntimeSequenceLimits = {
    sequence: {
      ..base,
      max_steps: 100,
      max_bindings: 10000,
      max_name_bytes: 100000,
      expressions: { ..base.expressions, max_nodes: 1000, max_work: 10000, },
    },
    execution: {
      rows: {
        max_rows: 10,
        retained_entries: 100,
        metadata_entries: 10000,
        operation_entries: 1000,
        input_values: values,
        output_values: values,
      },
      max_work: 100000,
      max_frames: 1000,
    },
    measurement: {
      max_work: 10000,
      max_bytes: 10000,
      max_nodes: 10000,
      max_depth: 100,
    },
    max_work: 1000000,
    max_entries: 100000,
  }
  for depth in [10, 20, 50] {
    let prepared = prepare_effect_free_client_program(
      split_expression_document(depth),
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
    let graph = prepared_client_graph(prepared)
    let task_count = @strategy.graph_task_count(graph)
    let owner = @strategy.graph_task_owner(graph, 0).unwrap()
    for task in 0..<task_count {
      assert_true(
        physical_equal(owner, @strategy.graph_task_owner(graph, task).unwrap()),
      )
    }
    let lowered = Ref(0)
    let inventories = Ref(0)
    let contexts_count = Ref(0)
    let capacity_checks = Ref(0)
    let sequences = client_task_runtime_sequences(
      prepared,
      contracts,
      limits,
      sequence => {
        inventories.val += 1
        @execution.prepare_sequence_runtime_fragments(
          sequence,
          Some(fragment),
          ordered,
          fragments,
        ).map(contexts => {
          contexts_count.val += contexts.length()
          contexts
        })
      },
      lower=(original, limits) => {
        lowered.val += 1
        @lower.prepare_sequence(original, limits)
      },
      capacity=(sequence, execution, measurement) => {
        capacity_checks.val += 1
        @execution.generated_sequence_capacity(sequence, execution, measurement)
      },
    )
    let sequences = match sequences {
      Ok(value) => value
      Err(Task(Sequence(SequenceLimit))) =>
        fail("Sequence limit for \{depth} tasks")
      Err(Task(Sequence(KernelFailure(step, _)))) =>
        fail("Kernel \{step} of \{depth}")
      Err(Fragments(MissingContract(step))) =>
        fail("Missing contract at \{step}")
      Err(Fragments(Roots(step, _))) => fail("Fragment roots at \{step}")
      Err(Fragments(Request(step, _))) => fail("Fragment request at \{step}")
      Err(Fragments(Runtime(step, _))) => fail("Fragment runtime at \{step}")
      Err(InvalidCapacity) => fail("Capacity for \{depth} tasks")
      Err(Task(Generated(MissingFragmentContext(step)))) =>
        fail("Missing context at \{step}")
      Err(Task(_)) =>
        fail(
          "Task sequence for \{depth}; lowered \{lowered.val}, fragments \{inventories.val}",
        )
    }
    assert_eq(sequences.length(), task_count)
    for step in 0..<depth {
      let task = @strategy.graph_stage_operation_task(graph, 0, step).unwrap()
      let sequence = sequences[task]
      let interval = @strategy.graph_task_interval(graph, task).unwrap()
      assert_true(
        physical_equal(@execution.generated_sequence_owner(sequence), owner),
      )
      assert_true(interval.first <= step && step < interval.end)
    }
    assert_eq(
      (lowered.val, inventories.val, contexts_count.val, capacity_checks.val),
      (1, 1, depth - 3, 1),
    )
  }
}

///|
enum ClientTaskRuntimeSequenceIssue {
  Task(ClientTaskSequenceIssue)
  Fragments(@execution.SequenceFragmentIssue)
  InvalidCapacity
}

///|
struct ClientTaskRuntimeSequenceLimits {
  sequence : @lower.SequenceLimits
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
  max_work : Int32
  max_entries : Int32
}

///|
fn client_task_runtime_sequences(
  value : PreparedClientProgram,
  contracts : @execution.RegisteredRelationContracts,
  limits : ClientTaskRuntimeSequenceLimits,
  prepare_fragments : (@lower.PreparedSequence) -> Result[
    Array[@execution.FragmentRuntimeContext],
    @execution.SequenceFragmentIssue,
  ],
  lower~ : (@lower.BoundPrepared, @lower.SequenceLimits) -> Result[
    @lower.PreparedSequence,
    @lower.SequenceIssue,
  ] = @lower.prepare_sequence,
  capacity~ : (
    @execution.GeneratedSequence,
    @execution.SequenceExecutionLimits,
    @execution.FixedInputGuardMeasureLimits,
  ) -> @execution.ExecutionCapacity? = @execution.generated_sequence_capacity,
) -> Result[Array[@execution.GeneratedSequence], ClientTaskRuntimeSequenceIssue] {
  let sequences = []
  let originals : Array[
    (@lower.PreparedSequence, Array[@execution.FragmentRuntimeContext]),
  ] = []
  for task in 0..<@strategy.graph_task_count(value.graph) {
    let lowered = match
      prepared_client_full_sequence(value, task, limits.sequence, prepare=lower) {
      Ok(lowered) => lowered
      Err(Sequence(issue)) => return Err(Task(Sequence(issue)))
      Err(_) => return Err(Task(MissingTask))
    }
    let mut retained = None
    for (prepared, contexts) in originals {
      if physical_equal(prepared, lowered) {
        retained = Some(contexts)
        break
      }
    }
    let contexts = match retained {
      Some(contexts) => contexts
      None =>
        match prepare_fragments(lowered) {
          Ok(contexts) => contexts
          Err(issue) => return Err(Fragments(issue))
        }
    }
    let sequence = match
      prepare_client_task_sequence(
        value,
        task,
        contracts,
        contexts,
        limits.sequence,
        limits.max_work,
        limits.max_entries,
        prepared_sequence=Some(lowered),
      ) {
      Ok(sequence) => sequence
      Err(issue) => return Err(Task(issue))
    }
    // Before a task's physical range is selected, capacity depends on the
    // shared fragment inventory and these limits. The retained ID affects
    // wiring only. Local dispatch still prices each selected physical range.
    if retained is None {
      guard capacity(sequence, limits.execution, limits.measurement) is Some(_) else {
        return Err(InvalidCapacity)
      }
      originals.push((lowered, contexts))
    }
    sequences.push(sequence)
  }
  Ok(sequences)
}
