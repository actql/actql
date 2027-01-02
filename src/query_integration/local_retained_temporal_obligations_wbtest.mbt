///|
priv enum RetainedTemporalFixture {
  Series
  Interval
  AsOf
}

///|
fn check_retained_temporal_offer(
  kind : RetainedTemporalFixture,
  suffix~ : Bool = false,
) -> Unit raise {
  let (run, issuer) = captured_graph_fixture(
    local_time_series_chain=kind is Series,
    local_values_interval_chain=kind is Interval,
    local_values_asof_chain=kind is AsOf,
    local_relation_family_suffix=suffix,
  )
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let generated = dispatch_test_generated(run)
  let mut occurrence = None
  for slot, sequence in generated {
    for position in 0..<@execution.generated_sequence_step_count(sequence) {
      let matches = match
        (@execution.generated_sequence_step_at(sequence, position), kind) {
        (Some(@lower.TimeSeriesStep(_)), Series)
        | (Some(@lower.IntervalJoinStep(_)), Interval)
        | (Some(@lower.AsOfJoinStep(_)), AsOf) => true
        _ => false
      }
      if matches {
        assert_true(occurrence is None)
        occurrence = Some((slot, position))
      }
    }
  }
  let (slot, position) = occurrence.unwrap()
  let task = @strategy.captured_compute_first_task(run) + slot
  let sequence = generated[slot]
  let step = @execution.generated_sequence_step_index_at(sequence, position).unwrap()
  let capacity = @execution.generated_sequence_capacity(
    sequence,
    limits.local_execution,
    limits.guards,
  ).unwrap()
  let provider = match kind {
    Series =>
      @local_tea_provider.time_series_provider(
        carrier_events_storage_limits(),
        capacity,
      )
    Interval =>
      @local_tea_provider.interval_join_provider(
        carrier_events_storage_limits(),
        capacity,
      )
    AsOf =>
      @local_tea_provider.asof_join_provider(
        carrier_events_storage_limits(),
        capacity,
      )
  }
  for registered in [false, true] {
    let prepared = @local_driver.prepare_local_dispatch_module(
      @host_driver.open_dispatch_driver(run),
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      generated,
      limits.local_execution,
      limits.guards,
      limits.candidate_work,
      managed_providers=if registered { [provider] } else { [] },
    )
    let implementation = @local_connector.prepare_local_compute_module(
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      generated,
      limits.local_execution,
      limits.guards,
      limits.candidate_work,
      generated.length(),
      managed_providers=if registered { [provider] } else { [] },
    ).unwrap()
    if registered && suffix {
      let selected = @execution.select_generated_sequence_step(sequence, step).unwrap()
      assert_true(@local_connector.managed_provider_accepts(provider, selected))
      assert_true(
        @local_connector.managed_provider_capacity(provider, selected)
        is Some(_),
      )
      assert_true(
        @local_connector.local_module_managed_sequence_supported(
          implementation, slot,
        ),
      )
    }
    let check = match kind {
      Series => @local_connector.TimeSeries
      Interval => @local_connector.IntervalJoin
      AsOf => @local_connector.AsOfJoin
    }
    let wrong_check = if kind is Series {
      @local_connector.IntervalJoin
    } else {
      @local_connector.TimeSeries
    }
    assert_false(
      @local_connector.local_module_bounded_temporal_relation_obligation(
        implementation,
        slot,
        step + 1,
        check,
      ),
    )
    assert_false(
      @local_connector.local_module_bounded_temporal_relation_obligation(
        implementation, slot, step, wrong_check,
      ),
    )
    assert_eq(
      @local_connector.local_module_bounded_temporal_relation_obligation(
        implementation, slot, step, check,
      ),
      registered,
    )
    if registered {
      let installed = prepared.unwrap()
      let wire = {
        ..retained_attempt_wire_limits(),
        max_bytes: 10000,
        max_columns: 10,
      }
      @local_driver.configure_local_retained_inputs(
        installed,
        {
          max_rows: 100,
          values: limits.local_execution.rows.input_values,
          wire,
          row: {
            max_bytes: 10000,
            max_nodes: 1000,
            max_depth: 10,
            max_text_bytes: 1000,
          },
          max_batch_bytes: 1024,
        },
        None,
      ).unwrap()
      @local_driver.configure_local_retained_output(
        installed,
        {
          max_rows: 100,
          values: limits.local_execution.rows.output_values,
          wire,
          max_batch_bytes: 1024,
        },
        None,
      ).unwrap()
      assert_eq(@local_driver.local_dispatch_rejection(installed, task), None)
    } else {
      match prepared {
        Err(UnsupportedManagedTask(refused_task, refused_step)) => {
          assert_eq(refused_task, task)
          assert_eq(refused_step, step)
        }
        _ => fail("The temporal Task must refuse an unregistered provider")
      }
    }
  }
  @strategy.stop_captured_dag(run)
  @mock.close_mock_query_issuer(issuer)
}

///|
test "retained time series requires its registered bounded provider" {
  check_retained_temporal_offer(Series)
}

///|
test "retained interval join requires its registered bounded provider" {
  check_retained_temporal_offer(Interval)
}

///|
test "retained as-of join requires its registered bounded provider" {
  check_retained_temporal_offer(AsOf)
}

///|
test "retained temporal Relation chains require their exact bounded children" {
  check_retained_temporal_offer(Series, suffix=true)
  check_retained_temporal_offer(Interval, suffix=true)
  check_retained_temporal_offer(AsOf, suffix=true)
}
