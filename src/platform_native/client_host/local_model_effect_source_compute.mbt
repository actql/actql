///|
fn[T] Result::require_model_effect_source_compute(
  self : Result[T, @connector.FixedComputeIssue],
) -> T raise NativeLocalFileEffectModelIssue {
  match self {
    Ok(value) => value
    Err(issue) =>
      raise NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelSourceComputeUnavailable",
        Model(@infer.Input(@local.Local(issue))),
      )
  }
}

///|
// Run the original checked Source SELECT tasks once, then bind their genuine
// Results to the Model receiver. Raw Source rows cannot stand in for a Result.
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_model_effect_source_results(
  self : Self,
  journal : NativeLocalJournalCapture,
  held : NativeLocalEffectModelRead,
  plan : @local.ClientInstalledEffectManagedPlan,
  work : NativeClientMockModelWork,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Array[@compute_local.ManagedProviderInput] raise Error {
  let limits = self.first._retained_models[0]._retained_limits
  for index in 0..<self.acquisition.captured_inputs.length() {
    let (task, sequence) = @local.prepared_installed_effect_source_sequence(
      plan, index,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
    })
    // Several Source inputs can feed one producer, for example the two
    // originals of a JOIN. Only that producer's completed Result feeds INFER.
    if held.roots.iter().any(root => root.task == task) {
      continue
    }
    let (root, child) = ports.with_request(journal, () => {
      let execution = {
        ..limits.input,
        max_work: limits.input.max_work - held.root_work.to_int(),
      }
      guard @compute_local.local_bounded_relation_provider(
          execution,
          limits.measurement,
          sequence,
        )
        is Some(provider) &&
        @compute_local.managed_provider_capacity(provider, sequence)
        is Some(capacity) &&
        @local.client_composed_source_root_control_bytes(sequence)
        is Some(controls) else {
        refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
      }
      let retained = @execution.checked_preparation_add_product(
          held.retained,
          controls,
          1L,
        )
        .bind(base => {
          @execution.checked_preparation_add_product(
            base,
            @execution.execution_capacity_retained_bytes(capacity),
            1L,
          )
        })
        .unwrap_or_else(() => {
          refuse_model_effect_input(
            "LocalOriginalModelSourceComputeUnavailable",
          )
        })
      let peak = @execution.checked_preparation_add_product(
          held.execution,
          controls,
          1L,
        )
        .bind(base => {
          @execution.checked_preparation_add_product(
            base,
            @execution.execution_capacity_execution_bytes(capacity),
            1L,
          )
        })
        .unwrap_or_else(() => {
          refuse_model_effect_input(
            "LocalOriginalModelSourceComputeUnavailable",
          )
        })
      held.grow(self, retained, peak)
      let root : NativeLocalEffectModelRoot = {
        task,
        sequence,
        inputs: [],
        bindings: [],
        child: None,
        output: None,
        completed: None,
      }
      held.roots.push(root)
      let owner = @execution.generated_sequence_owner(sequence)
      for position in 0..<@execution.generated_sequence_step_count(sequence) {
        let step = @execution.generated_sequence_step_index_at(
          sequence, position,
        ).unwrap()
        let node = @lowering_relation.node_at(
          @lowering_relation.bound_preparation(owner),
          step,
        ).unwrap()
        for port in 0..<@lowering_relation.node_input_count(node) {
          if @lowering_relation.node_input_target(node, port)
            is Some(@pipeline_typing.Step(previous)) &&
            previous < step {
            continue
          }
          guard self.acquisition.captured_inputs
            .iter()
            .find_first(captured => {
              @rows.row_captured_input_source(captured)
              .bind(@execution_query.captured_source_original_input_read)
              .map(read => {
                @execution.supplied_relation_read_matches_operation_input(
                  read, owner, step, port,
                )
              })
              .unwrap_or(false)
            })
            is Some(original) &&
            @rows.row_captured_input_source(original) is Some(source) else {
            refuse_model_effect_input(
              "LocalOriginalModelSourceComputeUnavailable",
            )
          }
          let bound = @execution_query.bind_captured_source_operation(
            source, owner, step, port,
          ).unwrap_or_else(() => {
            refuse_model_effect_input(
              "LocalOriginalModelSourceComputeUnavailable",
            )
          })
          let read = @execution.prepare_producer_read(
            owner,
            bound,
            limits.input.rows.operation_entries,
            limits.measurement.max_bytes,
          ).unwrap_or_else(() => {
            refuse_model_effect_input(
              "LocalOriginalModelSourceComputeUnavailable",
            )
          })
          root.bindings.push((step, port, read))
          root.inputs.push(@compute_local.managed_provider_relation_input(read))
        }
      }
      let child = @compute_local.start_managed_provider_with_inputs_and_execution(
        provider,
        sequence,
        root.inputs,
        execution.rows.max_rows,
        limits.measurement.max_bytes,
        execution,
      ).require_model_effect_source_compute()
      root.child = Some(child)
      (root, child)
    })
    let mut done = false
    while !done {
      match work.observe_step_in_original_read() {
        Ok(_) => ()
        Err(issue) =>
          raise NativeLocalFileEffectModelIssue::Step(
            "LocalOriginalModelSourceComputeUnavailable", issue,
          )
      }
      let poll = ports.with_request(journal, () => {
        let poll = @compute_local.advance_managed_provider(child, 31).require_model_effect_source_compute()
        if poll is @compute_local.Complete(output, ..) {
          root.output = Some(output)
          root.completed = Some(
            @execution.retain_completed_segment_inputs(
              output,
              root.sequence,
              root.bindings,
              limits.output_work,
            ).unwrap_or_else(() => {
              refuse_model_effect_input(
                "LocalOriginalModelSourceComputeUnavailable",
              )
            }),
          )
          let used = @compute_local.managed_provider_cumulative_work(child).unwrap_or_else(() => {
              refuse_model_effect_input(
                "LocalOriginalModelSourceComputeUnavailable",
              )
            },
          )
          if used < 0L ||
            used > limits.input.max_work.to_int64() - held.root_work {
            refuse_model_effect_input(
              "LocalOriginalModelSourceComputeUnavailable",
            )
          }
          held.root_work += used
        }
        poll
      })
      match poll {
        @compute_local.Complete(_, ..) => done = true
        @compute_local.Continue(..)
        | @compute_local.Settling(_, ..)
        | @compute_local.Waiting(..) => ()
        @compute_local.Failed(issue, ..) =>
          Err(issue).require_model_effect_source_compute()
        _ =>
          refuse_model_effect_input(
            "LocalOriginalModelSourceComputeUnavailable",
          )
      }
    }
  }
  ports.with_request(journal, () => {
    let model_sequence = @local.prepared_installed_effect_model_sequence(
      plan,
      self.model_graph(),
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
    })
    let controls = @local.client_composed_source_root_control_bytes(
      model_sequence,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
    })
    let retained = @execution.checked_preparation_add_product(
      held.retained,
      controls,
      1L,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
    })
    let peak = @execution.checked_preparation_add_product(
      held.execution,
      controls,
      1L,
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
    })
    held.grow(self, retained, peak)
    let inputs = []
    let model_owner = @host.client_infer_occurrence_preparation(
      self.model_graph().occurrence,
    )
    let graph = @strategy.checked_effect_computation_graph(
      @host.prepared_client_effect_computation_graph(self._retained_prepared),
    )
    let (task, _, _) = @host.client_infer_occurrence_coordinates(
      self.model_graph().occurrence,
    )
    for index in 0..<@strategy.graph_data_count(graph) {
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      if @strategy.data_edge_consumer(edge) != task {
        continue
      }
      let producer = @strategy.data_edge_producer(edge)
      let input = @strategy.data_edge_input(edge)
      let bound = if self.acquisition.catalog_captures.is_empty() {
        guard held.roots.iter().find_first(root => root.task == producer)
          is Some(root) &&
          @execution.completed_segment_inputs_output(
            root.completed.unwrap(),
            root.sequence,
            root.bindings,
          )
          is Some(output) else {
          refuse_model_effect_input(
            "LocalOriginalModelSourceComputeUnavailable",
          )
        }
        @execution.bind_completed_input(
          model_owner,
          input,
          @execution.generated_sequence_owner(root.sequence),
          output,
        ).to_option()
      } else {
        // The acquired Query already completed this producer. Its original
        // output and current capture are the binding for the checked DAG edge.
        held.captures
        .get(producer)
        .bind(source => {
          @execution_query.bind_captured_source(source, model_owner, input).to_option()
        })
      }
      let bound = bound.unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
      })
      let read = @execution.prepare_producer_read(
        model_owner,
        bound,
        limits.input.rows.operation_entries,
        limits.measurement.max_bytes,
      ).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalModelSourceComputeUnavailable")
      })
      inputs.push(@compute_local.managed_provider_relation_input(read))
    }
    inputs
  })
}
