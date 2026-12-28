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
      max_bytes: 327155742,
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
  let interval =
    #|[{"from":"l","interval_join":{"kind":"left","mode":"point_in_interval","on":[],"left":{"time":"at"},"right":{"start":"start","end":"end"},"select":{"id":"left.id","label":"right.label"},"with":"r"}}]
  let set =
    #|[{"from":"l","except":{"with":"r","duplicates":"all"}}]
  let (execution, measurement) = prepaid_relation_limits()
  for
    (program, max_rows, fields, temporal) in [
      (interval, 4, 2, true),
      (set, 2, 5, false),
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
    let registrants = if temporal {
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
    let request = prepaid_capacity_request(
      owner,
      source,
      [output, output],
      @local_connector.local_module_managed_capacity(installed),
    )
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
    let priced = (if temporal {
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
    let standing = @local_connector.local_module_capacity_for_sequence(
      installed, 0, sequence,
    ).unwrap()
    assert_true(standing.retained_bytes > 536870912L)
    assert_eq(capacity.retained_bytes, priced.retained_bytes)
    assert_eq(capacity.execution_bytes, priced.execution_bytes)
    assert_true(capacity.retained_bytes + capacity.execution_bytes < 536870912L)
  }
}
