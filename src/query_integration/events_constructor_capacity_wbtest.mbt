///|
test "owned numeric Events constructor keeps full DATA and both record generations" {
  let source = carrier_events_source_owner()
  let owner = carrier_events_owner(source)
  let generated = task_test_generated(owner)
  let values : @execution.ValueLimits = {
    max_nodes: 28,
    max_text_bytes: 20000000,
    max_depth: 100,
    max_work: 20000000,
  }
  let limits : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: 2,
      input_values: values,
      output_values: values,
      operation_entries: 10000,
      retained_entries: 10000,
      metadata_entries: 10000,
    },
    max_frames: 100,
    max_work: 20000000,
  }
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_bytes: 120000845,
    max_nodes: 20000,
    max_depth: 100,
    max_work: 20000000,
  }
  let full = @execution.generated_sequence_capacity(
    generated, limits, measurement,
  ).unwrap()
  assert_eq(full.retained_bytes, 165127168L)
  let more_input = @execution.generated_sequence_capacity(
    generated,
    {
      ..limits,
      rows: { ..limits.rows, input_values: { ..values, max_nodes: 29, }, },
    },
    measurement,
  ).unwrap()
  assert_eq(more_input.execution_bytes - full.execution_bytes, 256L)
  let more_measurement = @execution.generated_sequence_capacity(
    generated,
    limits,
    { ..measurement, max_nodes: 20001, },
  ).unwrap()
  assert_eq(more_measurement.execution_bytes - full.execution_bytes, 256L)
  let records : @record_storage.Limits = {
    max_input_records: 100,
    max_records: 100,
    max_fields_per_record: 100,
    max_value_bytes: 10000,
    max_total_value_bytes: 100000,
    max_retained_value_bytes: 100000,
    max_value_nodes: 10000,
    max_value_depth: 100,
    max_contract_work: 10000,
    max_work: 100000,
    max_workspace_slots: 10000,
  }
  let storage_bytes = 100000L
  let provider = @local_tea_provider.provider(records, storage_bytes, full)
  assert_false(@local_connector.managed_provider_accepts(provider, generated))
  assert_true(
    @local_connector.managed_provider_capacity_for_execution(
      provider, generated, limits, measurement,
    )
    is None,
  )
  let tasks = Array::makei(3, step => {
    @execution.select_generated_sequence_step(generated, step).unwrap()
  })
  for task in tasks {
    assert_true(@local_connector.managed_provider_accepts(provider, task))
    let quote = @local_connector.managed_provider_capacity_for_execution(
      provider, task, limits, measurement,
    ).unwrap()
    assert_eq(quote.retained_bytes, full.retained_bytes)
    assert_eq(quote.execution_bytes, full.execution_bytes + 2L * storage_bytes)
  }
  let source_output = carrier_events_source_output(source)
  let input = @execution.prepare_producer_read(
    owner,
    @execution.bind_completed_input(owner, 0, source, source_output).unwrap(),
    100,
    1000,
  ).unwrap()
  let mut prior : @carrier_runtime.Material? = None
  for step, task in tasks {
    let inputs = match prior {
      None => [@local_connector.managed_provider_relation_input(input)]
      Some(material) => {
        let view = @carrier_runtime.material_prepare_operation_view(
          material, owner, step, 0, owner,
        ).unwrap()
        [@local_connector.managed_provider_carrier_input(view)]
      }
    }
    let active = @local_connector.start_managed_provider_with_inputs_and_execution(
      provider, task, inputs, 2, 100000, limits,
    ).unwrap()
    let mut completion = None
    for _ in 0..<10000 {
      let observed = @local_connector.advance_managed_provider(active, 1).unwrap()
      match observed {
        Continue(..) => ()
        Complete(_, ..) | CarrierComplete(_, ..) => {
          completion = Some(observed)
          break
        }
        _ => fail("original stepped Events Task did not complete")
      }
    }
    assert_true(@local_connector.managed_provider_stopped(active))
    assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
    if prior is Some(material) {
      assert_true(@carrier_runtime.material_available(material))
      assert_true(@carrier_runtime.reclaim_material(material))
    }
    match completion.unwrap() {
      CarrierComplete(material, ..) => {
        assert_true(
          @carrier_runtime.completion_reference_matches_port(
            @carrier_runtime.material_reference(material),
            owner,
            @pipeline.Step(step),
          ),
        )
        prior = Some(material)
      }
      Complete(output, ..) => {
        assert_eq(step, 2)
        assert_eq(@execution.completed_row_count(output), 2)
        let expected = [
          (
            #|{"event_id":1,"occurred_at":11,"payload":"first","watermark_ms":10,"late":false,"watermark_decision":"keep"}
          ),
          (
            #|{"event_id":2,"occurred_at":9,"payload":"late","watermark_ms":10,"late":true,"watermark_decision":"mark"}
          ),
        ]
        for index, body in expected {
          let wire = @execution.completed_output_row_wire(
            output, index, 4096, 256, 10,
          ).unwrap()
          assert_eq(@json.parse(wire), @json.parse(body))
        }
        assert_true(
          @execution.completed_output_matches_port(
            output,
            owner,
            @pipeline.Step(step),
          ),
        )
        assert_true(@execution.completed_output_available(output))
        prior = None
      }
      _ => fail("the checked Events completion")
    }
    assert_true(@execution.producer_read_available(input))
  }
  assert_true(prior is None)
}
