///|
fn prepaid_relation_limits() -> (
  @execution.SequenceExecutionLimits,
  @execution.FixedInputGuardMeasureLimits,
) {
  let base = compute_test_limits()
  let values = {
    ..base.rows.output_values,
    max_nodes: 41943040,
    max_text_bytes: 500000,
  }
  (
    {
      ..base,
      rows: {
        ..base.rows,
        max_rows: 2097152,
        input_values: values,
        output_values: values,
      },
    },
    {
      max_nodes: 41943040,
      max_bytes: 1000000,
      max_depth: 100,
      max_work: 20000000,
    },
  )
}

///|
test "prepaid Local Interval and Text SET use the original received Relation rows" {
  let parse_limits : @pipeline.Limits = {
    max_steps: 10,
    max_work: 100000,
    max_text_bytes: 100000,
    max_nodes: 1000,
    max_tokens: 1000,
    max_depth: 100,
  }
  let checked_source = @pipeline.check(
    input_cursor(
      (
        #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"at":{"type":"number","nullable":false},"start":{"type":"number","nullable":false},"end":{"type":"number","nullable":false},"label":{"type":"string","nullable":false}},"rows":[{"id":1,"at":10,"start":5,"end":15,"label":"matched"},{"id":2,"at":30,"start":20,"end":25,"label":"unmatched"}]},"as":"out"}]
      ),
    ),
    [],
    None,
    None,
    parse_limits,
  )
  let source = match checked_source {
    Ok(checked) => ranking_name_bind(checked)
    Err(issue) => fail(@debug.to_string(issue.kind))
  }
  let values = task_test_generated(source)
  let output = @execution.completed_output(
    @execution.execute_generated_sequence(values, [], compute_test_limits()).unwrap(),
    @pipeline.Step(0),
  ).unwrap()
  let produced = @pipeline.ProducedInput(
    @pipeline.produced_input(
      @lower.pipeline(@lower.bound_preparation(source)),
      @pipeline.Step(0),
    ).unwrap(),
  )
  let asof =
    #|[{"from":"l","asof_join":{"with":"r","kind":"left","by":[{"left":"start","right":"start"}],"left_id":"id","left_time":"at","right_time":"at","direction":"backward","tolerance":20,"right_tie_break":["end"],"select":{"id":"left.id","label":"right.label"}}}]
  let interval =
    #|[{"from":"l","interval_join":{"kind":"left","mode":"point_in_interval","on":[],"left":{"time":"at"},"right":{"start":"start","end":"end"},"select":{"id":"left.id","label":"right.label"},"with":"r"}}]
  let bounded_interval_chain =
    #|[{"from":"l","take":2,"as":"bounded_left"},{"from":"r","take":2,"as":"bounded_right"},{"from":"bounded_left","interval_join":{"kind":"left","mode":"point_in_interval","on":[],"left":{"time":"at"},"right":{"start":"start","end":"end"},"select":{"id":"left.id","label":"right.label"},"with":"bounded_right","max_output_rows":4},"as":"matched"},{"from":"matched","sort":[{"field":"id","dir":"asc","nulls":"first"}]}]
  let set =
    #|[{"from":"l","except":{"with":"r","duplicates":"all"}}]
  let set_and_sort =
    #|[{"from":"l","except":{"with":"r","duplicates":"all"},"as":"kept"},{"from":"kept","sort":[{"field":"label","dir":"asc","nulls":"first"}]}]
  let (execution, measurement) = prepaid_relation_limits()
  for
    (program, max_rows, fields, temporal) in [
      (asof, 2, 2, true),
      (interval, 4, 2, true),
      (bounded_interval_chain, 4, 2, true),
      (set, 2, 5, false),
      (set_and_sort, 2, 5, false),
    ] {
    let owner = ranking_name_bind(
      @pipeline.check_with_evidence(
        input_cursor(program),
        [("l", produced), ("r", produced)],
        None,
        None,
        parse_limits,
      ).unwrap(),
    )
    let sequence = task_test_generated(owner)
    let original = @execution.generated_sequence_capacity(
      sequence, execution, measurement,
    ).unwrap()
    let storage = carrier_events_storage_limits()
    let registrants = if program == asof {
      [
        @local_tea_provider.asof_join_provider(
          storage,
          original,
          bounded_constructor=true,
        ),
      ]
    } else if temporal {
      [
        @local_tea_provider.interval_join_provider(
          storage,
          original,
          bounded_constructor=true,
        ),
      ]
    } else {
      []
    }
    let registry = search_registry()
    let installed = @local_connector.prepare_local_compute_module(
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      [sequence],
      execution,
      measurement,
      100000,
      1,
      managed_providers=registrants,
    ).unwrap()
    let capacity = @local_connector.local_module_managed_capacity(installed)
    let request = if program == bounded_interval_chain {
      let bindings = Array::makei(2, index => {
        let read = @execution.prepare_producer_read(
          owner,
          @execution.bind_completed_input(owner, index, source, output).unwrap(),
          1000,
          10000,
        ).unwrap()
        @execution.ordinary_relation_input_binding(read)
      })
      let obligations = @execution.prepare_managed_obligations(
        owner,
        [],
        ManagedUse,
        MaterialBinding,
        0,
      ).unwrap()
      @connector.prepare_managed_fixed_compute_request_for_bindings(
        owner,
        [@execution.DeclaredInput(0), @execution.DeclaredInput(1)][:],
        bindings,
        capacity,
        obligations,
      ).unwrap()
    } else {
      prepaid_capacity_request(owner, source, [output, output], capacity)
    }
    let capacity = @local_connector.local_module_prepaid_capacity(
      installed, 0, sequence, request,
    ).unwrap()
    let limits = {
      ..execution,
      rows: {
        ..execution.rows,
        output_values: {
          ..execution.rows.output_values,
          max_nodes: 1 + max_rows * (fields + 1),
        },
      },
    }
    let standing = @local_connector.local_module_capacity_for_sequence(
      installed, 0, sequence,
    ).unwrap()
    if program == bounded_interval_chain {
      assert_true(capacity.retained_bytes < standing.retained_bytes)
      assert_true(
        capacity.retained_bytes + capacity.execution_bytes < 536870912L,
        msg="bounded Interval chain: retained=\{capacity.retained_bytes} execution=\{capacity.execution_bytes}",
      )
      continue
    }
    let priced = (if program == asof {
      // A larger acquisition envelope changes registration, not the same
      // two received occurrences on the original ports.
      let wider_values = {
        ..execution.rows.output_values,
        max_nodes: 83886080,
      }
      let wider = {
        ..execution,
        rows: {
          ..execution.rows,
          max_rows: 4194304,
          input_values: wider_values,
          output_values: wider_values,
        },
      }
      let full = @execution.generated_sequence_capacity(
        sequence, wider, measurement,
      ).unwrap()
      let changed = @local_connector.prepare_local_compute_module(
        registry,
        @connector.capability_registration_at(registry, 0).unwrap(),
        [sequence],
        wider,
        measurement,
        100000,
        1,
        managed_providers=[
          @local_tea_provider.asof_join_provider(
            storage,
            full,
            bounded_constructor=true,
          ),
        ],
      ).unwrap()
      let same = @local_connector.local_module_prepaid_capacity(
        changed,
        0,
        sequence,
        prepaid_capacity_request(
          owner,
          source,
          [output, output],
          @local_connector.local_module_managed_capacity(changed),
        ),
      ).unwrap()
      assert_true(full.retained_bytes > standing.retained_bytes)
      assert_eq(same.retained_bytes, capacity.retained_bytes)
      assert_eq(same.execution_bytes, capacity.execution_bytes)

      // Both ports borrow the two five-field rows. The left bounds output
      // to two two-field rows, even when no right row matches.
      let nodes = 2 * (1 + 2 * (5 + 1)) + (1 + 2 * (2 + 1))
      @execution.generated_sequence_capacity(
        sequence,
        {
          ..limits,
          rows: {
            ..limits.rows,
            input_values: { ..limits.rows.input_values, max_nodes: nodes, },
          },
        },
        { ..measurement, max_nodes: nodes, },
      )
    } else if temporal {
      @execution.generated_bounded_interval_capacity(
        sequence,
        limits,
        measurement,
        storage.max_workspace_slots,
      )
    } else {
      @execution.generated_bounded_sequence_capacity(
        sequence, limits, measurement,
      )
    }).unwrap()
    assert_true(standing.retained_bytes > 536870912L)
    assert_eq(capacity.retained_bytes, priced.retained_bytes)
    if program != set_and_sort {
      assert_eq(capacity.execution_bytes, priced.execution_bytes)
    } else {
      assert_true(capacity.execution_bytes < standing.execution_bytes)
    }
    assert_true(
      capacity.retained_bytes + capacity.execution_bytes < 536870912L,
      msg="quote must fit the original ledger: retained=\{capacity.retained_bytes} execution=\{capacity.execution_bytes}",
    )
  }
}

///|
test "prepaid Local GROUP uses its original receiving rows for the contributor staging" {
  let parse_limits : @pipeline.Limits = {
    max_steps: 10,
    max_work: 100000,
    max_text_bytes: 100000,
    max_nodes: 1000,
    max_tokens: 1000,
    max_depth: 100,
  }
  let group =
    #|{"from":"input","group":{"by":[],"aggregates":{"total":{"fn":"sum","expr":{"cast":{"value":{"field":"id"},"target":{"type":"int64"}}}}}}}
  let chain =
    #|{"from":"input","take":1,"as":"prefix"},{"from":"prefix","group":{"by":[],"aggregates":{"total":{"fn":"sum","expr":{"cast":{"value":{"field":"id"},"target":{"type":"int64"}}}}}}}
  let (execution, measurement) = prepaid_relation_limits()
  let registry = search_registry()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let quotes = []
  let chain_quotes = []
  for rows in ["{\"id\":1}", "{\"id\":1},{\"id\":2}"] {
    let source = ranking_name_bind(
      @pipeline.check(
        input_cursor(
          "[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[" +
          rows +
          "]},\"as\":\"out\"}]",
        ),
        [],
        None,
        None,
        parse_limits,
      ).unwrap(),
    )
    let values = task_test_generated(source)
    let output = @execution.completed_output(
      @execution.execute_generated_sequence(values, [], compute_test_limits()).unwrap(),
      @pipeline.Step(0),
    ).unwrap()
    let input = @pipeline.ProducedInput(
      @pipeline.produced_input(
        @lower.pipeline(@lower.bound_preparation(source)),
        @pipeline.Step(0),
      ).unwrap(),
    )
    for (body, received_quotes) in [(group, quotes), (chain, chain_quotes)] {
      let owner = ranking_name_bind(
        @pipeline.check_with_evidence(
          input_cursor("[" + body + "]"),
          [("input", input)],
          None,
          None,
          parse_limits,
        ).unwrap(),
      )
      let sequence = task_test_generated(owner)
      let installed = @local_connector.prepare_local_compute_module(
        registry,
        registration,
        [sequence],
        execution,
        measurement,
        100000,
        1,
      ).unwrap()
      let standing = @local_connector.local_module_capacity_for_sequence(
        installed, 0, sequence,
      ).unwrap()
      let request = prepaid_capacity_request(
        owner,
        source,
        [output],
        @local_connector.local_module_managed_capacity(installed),
      )
      let observed = @local_connector.local_module_prepaid_capacity(
        installed, 0, sequence, request,
      ).unwrap()
      assert_true(observed.retained_bytes < standing.retained_bytes)
      assert_true(observed.execution_bytes < standing.execution_bytes)
      received_quotes.push(observed.execution_bytes - observed.retained_bytes)
    }
  }
  assert_eq(quotes[1] - quotes[0], @execution.execution_capacity_node_bytes())
  // TAKE remains the checked producer in the chain. Its single output
  // reaches GROUP even when the original external receipt contains two rows.
  assert_eq(chain_quotes[0], chain_quotes[1])
}
