///|
using @local {type ManagedProviderPoll}

///|
priv enum Phase {
  StartConstruction
  Construction
  StartTransform
  Transform
  StartNormalize
  Normalizing
  StartUnion
  Unioning
  StartMean
  Meaning
  ApplyingDelta
  StartProjection
  Projection
  Terminal
}

///|
priv enum RelationExecution {
  MatchNodesExecution(@sga.MatchNodesExecution)
  MatchEdgesExecution(@sga.MatchEdgesExecution)
  TraverseExecution(@sga.TraverseExecution)
  GraphRowsExecution(@bridge.EventsToRowsExecution)
  GraphBoundsExecution(@sga.GraphBoundsExecution)
  GraphDegreeExecution(@sga.GraphDegreeExecution)
  GraphEqualityExecution(@sga.GraphEqualityExecution)
  DeltaDiffExecution(@sga.DeltaDiffExecution)
  ComponentsExecution(@sga.ComponentsExecution)
}

///|
priv enum RelationPoll {
  RelationContinue(Int64, Int64)
  RelationComplete(@execution.CompletedOutput, Int64, Int64)
  RelationFailed(Int64, Int64)
  RelationStopped(Int64, Int64)
}

///|
priv struct Execution {
  generated : @execution.GeneratedSequence
  sequence : @lower.PreparedSequence
  inputs : Array[@execution.ProducerRead]
  carrier_inputs : Array[@lifecycle.ProducerView]
  control : @bounded.Control
  limits : @storage.Limits
  storage_bytes : Int64
  snapshot_policy : SnapshotPolicy?
  mut reference_issuer : @value.ReferenceIssuer?
  max_rows : Int32
  max_value_bytes : Int32
  selected_step : Int32?
  projection_step : Int32
  construction_steps : Int32
  mut phase : Phase
  constructions : Array[@bridge.RowsToGraphExecution]
  mut normalization : @sga.NormalizeExecution?
  mut union : @sga.UnionExecution?
  mean_policy : MeanPolicy?
  mean_comparison_limits : @value.Limits
  mut mean : @sga.MeanExecution?
  mut graph : @graph.Completed?
  mut transform : @sga.SubgraphExecution?
  mut delta_apply : @sga.DeltaApplyExecution?
  mut relation : RelationExecution?
  progress : @bounded.StageProgress
  mut reclaimed : Bool
}

///|
/// Installed serialization/read bounds and advertised private workspace.
/// They are not supplied by a Program or a persisted header and do not claim
/// a machine-independent heap-size theorem for the Graph implementation.
pub(all) struct SnapshotPolicy {
  serialization : @snapshot.Limits
  read : @decode.Limits
  maximum_bytes : Int32
  maximum_frame_bytes : Int32
  workspace_bytes : Int64
}

///|
/// Installed input/action limits and private workspace reservation. This is
/// configuration of the existing provider, not a resource receipt or a proof of
/// total heap use. Plan obligations still require their checked derivation.
pub(all) struct DeltaPolicy {
  limits : @delta_kernel.Limits
  workspace_bytes : Int64
}

///|
/// Installed union cursor ceiling and its private execution reservation. This
/// does not increase input/value quotas or prove a physical Graph heap bound.
pub(all) struct UnionPolicy {
  max_workspace_slots : Int32
  workspace_bytes : Int64
}

///|
/// Separate installed scratch from the unchanged retained output quota.
/// Workspace bytes include logical cursor slots and temporary value/number
/// roots. This reservation is not a compiler allocator/heap-size theorem.
pub(all) struct MeanPolicy {
  limits : @sga.MeanLimits
  max_workspace_slots : Int32
  workspace_bytes : Int64
}

///|
fn valid_mean_policy(value : MeanPolicy) -> Bool {
  @sga.mean_limits_valid(value.limits) &&
  value.max_workspace_slots >= 0 &&
  value.workspace_bytes >=
  value.max_workspace_slots.to_int64() * 16L +
  value.limits.max_temporary_bytes.to_int64()
}

///|
fn mean_material(sequence : @execution.GeneratedSequence) -> Bool {
  let selected = @execution.completion_preparation_selected_step(
    @execution.generated_completion_preparation(sequence),
  )
  if selected is None && @execution.generated_sequence_step_count(sequence) != 1 {
    return false
  }
  @lower.sequence_step(
    @execution.generated_prepared_sequence(sequence),
    selected.unwrap_or(0),
  )
  is Some(@lower.GraphMeanStep(_))
}

///|
fn valid_delta_policy(value : DeltaPolicy) -> Bool {
  let limits = value.limits
  value.workspace_bytes >= 0L &&
  limits.max_workspace_slots >= 0 &&
  limits.max_output_nodes >= 0 &&
  limits.max_output_text_bytes >= 0 &&
  limits.max_output_depth >= 0 &&
  limits.max_identity_bytes >= 0 &&
  limits.max_identity_nodes >= 0 &&
  limits.max_identity_depth >= 0 &&
  limits.value_limits.max_nodes >= 0 &&
  limits.value_limits.max_depth >= 0 &&
  limits.value_limits.max_text_bytes >= 0
}

///|
fn delta_material(sequence : @execution.GeneratedSequence) -> Bool {
  let selected = @execution.completion_preparation_selected_step(
    @execution.generated_completion_preparation(sequence),
  )
  if selected is None && @execution.generated_sequence_step_count(sequence) != 1 {
    return false
  }
  @lower.sequence_step(
    @execution.generated_prepared_sequence(sequence),
    selected.unwrap_or(0),
  )
  is Some(@lower.GraphDeltaStep(delta)) &&
  @graph_type.delta_operation(@lower.graph_delta_checked(delta))
  is @graph_type.Application(_)
}

///|
fn delta_diff_material(sequence : @execution.GeneratedSequence) -> Bool {
  let selected = @execution.completion_preparation_selected_step(
    @execution.generated_completion_preparation(sequence),
  )
  if selected is None && @execution.generated_sequence_step_count(sequence) != 1 {
    return false
  }
  @lower.sequence_step(
    @execution.generated_prepared_sequence(sequence),
    selected.unwrap_or(0),
  )
  is Some(@lower.GraphDeltaStep(delta)) &&
  @graph_type.delta_operation(@lower.graph_delta_checked(delta))
  is @graph_type.Difference
}

///|
fn valid_snapshot_policy(value : SnapshotPolicy) -> Bool {
  value.maximum_bytes > 0 &&
  value.maximum_frame_bytes > 0 &&
  value.maximum_frame_bytes <= value.maximum_bytes &&
  value.maximum_frame_bytes <= 16777216 &&
  value.workspace_bytes >= value.maximum_bytes.to_int64() * 4L &&
  value.serialization.max_workspace_slots >= 0 &&
  value.serialization.max_identity_bytes >= 0 &&
  value.serialization.max_identity_nodes >= 0 &&
  value.serialization.max_identity_depth >= 0 &&
  value.serialization.value_limits.max_nodes >= 0 &&
  value.serialization.value_limits.max_depth >= 0 &&
  value.serialization.value_limits.max_text_bytes >= 0 &&
  value.read.max_nodes > 0 &&
  value.read.max_depth > 0 &&
  value.read.max_string_bytes >= 0 &&
  value.read.max_total_string_bytes >= 0
}

///|
fn constructor_material(sequence : @execution.GeneratedSequence) -> Bool {
  let selected = @execution.completion_preparation_selected_step(
    @execution.generated_completion_preparation(sequence),
  )
  if selected is None && @execution.generated_sequence_step_count(sequence) != 1 {
    return false
  }
  match
    @lower.sequence_step(
      @execution.generated_prepared_sequence(sequence),
      selected.unwrap_or(0),
    ) {
    Some(@lower.GraphConstructionStep(_))
    | Some(@lower.GraphNormalizeStep(_))
    | Some(@lower.GraphUnionStep(_))
    | Some(@lower.GraphMeanStep(_))
    | Some(@lower.GraphSubtractionStep(_)) => true
    _ => false
  }
}

///|
fn graph_material(sequence : @execution.GeneratedSequence) -> Bool {
  if constructor_material(sequence) || delta_material(sequence) {
    return true
  }
  let selected = @execution.completion_preparation_selected_step(
    @execution.generated_completion_preparation(sequence),
  )
  let step = selected.unwrap_or(
    @execution.generated_sequence_step_count(sequence) - 1,
  )
  @lower.sequence_step(@execution.generated_prepared_sequence(sequence), step)
  is Some(@lower.GraphSubgraphStep(_))
}

///|
fn issue() -> @connector.FixedComputeIssue {
  @connector.Execution(@execution.InputSet)
}

///|
fn union_failure(cause : @sga.UnionIssue) -> @connector.FixedComputeIssue {
  match cause {
    @sga.UnionEndpointConflict => @connector.GraphEndpointConflict
    @sga.UnionFoldProperty(@sga.UnionPropertyConflict) =>
      @connector.GraphPropertyConflict
    @sga.UnionFoldProperty(@sga.UnionPropertyNumericInput) =>
      @connector.GraphNumericPropertyInput
    @sga.UnionFoldWorkLimit => @connector.GraphWorkLimit
    @sga.UnionFoldWorkspaceLimit => @connector.GraphWorkspaceLimit
    _ => issue()
  }
}

///|
fn delta_apply_failure(
  cause : @sga.DeltaApplyIssue,
) -> @connector.FixedComputeIssue {
  match cause {
    @sga.DeltaApplyInvalidInput
    | @sga.DeltaApplyKernel(
      @delta_kernel.InvalidDelta
      | @delta_kernel.InvalidDeltaContract,
    ) => @connector.GraphDeltaRejected(Malformed)
    @sga.DeltaApplyKernel(@delta_kernel.WrongBase) =>
      @connector.GraphDeltaRejected(WrongBase)
    @sga.DeltaApplyKernel(@delta_kernel.BeforeMismatch) =>
      @connector.GraphDeltaRejected(BeforeMismatch)
    @sga.DeltaApplyKernel(@delta_kernel.TargetMismatch) =>
      @connector.GraphDeltaRejected(WrongTarget)
    @sga.DeltaApplyControlWorkLimit => @connector.GraphWorkLimit
    @sga.DeltaApplyWorkspaceLimit
    | @sga.DeltaApplyKernel(@delta_kernel.WorkspaceLimit) =>
      @connector.GraphWorkspaceLimit
    @sga.DeltaApplyKernel(@delta_kernel.OutputLimit) =>
      @connector.GraphOutputLimit
    _ => issue()
  }
}

///|
fn accepts_traverse(value : @lower.PreparedGraphTraverse) -> Bool {
  let hop_count = @lower.graph_traverse_hop_count(value)
  let bounds = if @lower.graph_traverse_patterned(value) {
    Some((hop_count.to_int64(), hop_count.to_int64()))
  } else {
    @lower.graph_traverse_bounds(value)
  }
  bounds is Some((minimum, maximum)) &&
  minimum <= 2147483647L &&
  maximum <= 2147483647L &&
  (
    @lower.graph_traverse_start_id_count(value) > 0 ||
    @lower.graph_traverse_start_relation_field(value) is Some(_) ||
    @lower.graph_traverse_start_predicate(value) is Some(_)
  ) &&
  hop_count > 0 &&
  ({
    let mut valid = true
    for hop in 0..<hop_count {
      if @lower.graph_traverse_hop_direction(value, hop) is None {
        valid = false
      }
    }
    valid
  })
}

///|
fn fail_execution(
  value : Execution,
  cause~ : @connector.FixedComputeIssue = issue(),
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  value.phase = Terminal
  Ok(@local.managed_provider_failed(cause, 0L, 0L))
}

///|
fn accepts(sequence : @execution.GeneratedSequence) -> Bool {
  let owner = @execution.generated_sequence_owner(sequence)
  let prepared = @lower.bound_preparation(owner)
  let selected = @execution.completion_preparation_selected_step(
    @execution.generated_completion_preparation(sequence),
  )
  let accepts_step = fn(index, operation) {
    guard @lower.node_at(prepared, index) is Some(node) else { return false }
    // The prepared owner's typed ports, not wire spelling or a legacy module
    // claim, select the one current Graph representation.
    let current_graph = fn(carrier) {
      match carrier {
        @carrier.GraphValue(_) => true
        _ => false
      }
    }
    match operation {
      @lower.GraphConstructionStep(_) =>
        @lower.operation(node) == "BRIDGE.rows.to_graph" &&
        current_graph(@lower.node_output_carrier(node))
      @lower.GraphMatchStep(matched) => {
        guard @lower.node_input_target(node, 0) is Some(input) &&
          @lower.preparation_carrier_at(prepared, input) is Some(carrier) else {
          return false
        }
        current_graph(carrier) &&
        @lower.operation(node) ==
        (if @lower.graph_match_nodes(matched) {
          "SGA.match_nodes"
        } else {
          "SGA.match_edges"
        })
      }
      @lower.GraphTraverseStep(traverse) => {
        guard @lower.node_input_target(node, 0) is Some(input) &&
          @lower.preparation_carrier_at(prepared, input) is Some(carrier) else {
          return false
        }
        current_graph(carrier) &&
        @lower.operation(node) ==
        (if @lower.graph_traverse_shortest(traverse) is Some(_) {
          "SGA.shortest_path"
        } else if @lower.graph_traverse_is_reach(traverse) {
          "SGA.reachable"
        } else {
          "SGA.traverse"
        }) &&
        accepts_traverse(traverse)
      }
      @lower.GraphSubgraphStep(subgraph) => {
        guard @lower.node_input_target(node, 0) is Some(input) &&
          @lower.preparation_carrier_at(prepared, input) is Some(carrier) else {
          return false
        }
        current_graph(carrier) &&
        @lower.operation(node) == "SGA.subgraph" &&
        (
          @lower.graph_subgraph_literal_id_count(subgraph) is Some(_) ||
          @lower.graph_subgraph_relation_selector_field(subgraph) is Some(_)
        ) &&
        (
          @lower.graph_subgraph_literal_edge_predicate(subgraph) is Some(_) ||
          @lower.graph_subgraph_edge_predicate(subgraph) is Some(_)
        )
      }
      @lower.CarrierProjectionStep(_) =>
        (
          @lower.operation(node) == "BRIDGE.graph.to_node_rows" ||
          @lower.operation(node) == "BRIDGE.graph.to_edge_rows"
        ) &&
        @lower.node_input_target(node, 0)
        .bind(target => @lower.preparation_carrier_at(prepared, target))
        .map(current_graph)
        .unwrap_or(false)
      @lower.GraphDiagnosticStep(diagnostic) => {
        guard @lower.node_input_target(node, 0) is Some(input) &&
          @lower.preparation_carrier_at(prepared, input) is Some(carrier) else {
          return false
        }
        current_graph(carrier) &&
        @lower.operation(node) ==
        (match @lower.graph_diagnostic_kind(diagnostic) {
          @lower.BoundsDiagnostic => "SGA.bounds_check"
          @lower.IncomingDegreeDiagnostic
          | @lower.OutgoingDegreeDiagnostic
          | @lower.TotalDegreeDiagnostic => "SGA.degree_metrics"
          @lower.WeakComponentsDiagnostic | @lower.StrongComponentsDiagnostic =>
            "SGA.components"
        })
      }
      @lower.GraphEqualityStep(_) => {
        guard @lower.node_input_target(node, 0) is Some(left) &&
          @lower.node_input_target(node, 1) is Some(right) &&
          @lower.preparation_carrier_at(prepared, left) is Some(left_carrier) &&
          @lower.preparation_carrier_at(prepared, right) is Some(right_carrier) else {
          return false
        }
        current_graph(left_carrier) &&
        current_graph(right_carrier) &&
        @lower.operation(node) == "SGA.equal"
      }
      @lower.GraphNormalizeStep(_) =>
        @lower.operation(node) == "SGA.normalize" &&
        @lower.node_input_target(node, 0)
        .bind(target => @lower.preparation_carrier_at(prepared, target))
        .map(current_graph)
        .unwrap_or(false)
      @lower.GraphUnionStep(union) | @lower.GraphSubtractionStep(union) => {
        let count = @graph_type.union_input_count(
          @lower.graph_union_checked(union),
        )
        (
          @lower.operation(node) == "SGA.union_structural" ||
          (@lower.operation(node) == "SGA.graft" && count == 2) ||
          (@lower.operation(node) == "SGA.diff_structural" && count == 2)
        ) &&
        count >= 2 &&
        @lower.node_input_count(node) == count &&
        ({
          let mut valid = true
          for input in 0..<count {
            if !@lower.node_input_target(node, input)
              .bind(target => @lower.preparation_carrier_at(prepared, target))
              .map(current_graph)
              .unwrap_or(false) {
              valid = false
            }
          }
          valid
        })
      }
      @lower.GraphMeanStep(mean) => {
        let count = @graph_type.mean_sample_count(
          @graph_type.checked_mean_options(@lower.graph_mean_checked(mean)),
        )
        @lower.operation(node) == "SGA.mean_structural" &&
        count >= 1 &&
        @lower.node_input_count(node) == count &&
        ({
          let mut valid = true
          for input in 0..<count {
            if !@lower.node_input_target(node, input)
              .bind(target => @lower.preparation_carrier_at(prepared, target))
              .map(current_graph)
              .unwrap_or(false) {
              valid = false
            }
          }
          valid
        })
      }
      @lower.GraphDeltaStep(delta) => {
        guard @lower.node_input_target(node, 0) is Some(base) &&
          @lower.node_input_target(node, 1) is Some(changes) &&
          @lower.preparation_carrier_at(prepared, base) is Some(base_carrier) &&
          @lower.preparation_carrier_at(prepared, changes)
          is Some(changes_carrier) else {
          return false
        }
        current_graph(base_carrier) &&
        (match @graph_type.delta_operation(@lower.graph_delta_checked(delta)) {
          @graph_type.Application(_) =>
            @lower.operation(node) == "SGA.apply_delta" &&
            @carrier.kind(changes_carrier) == @carrier.RelationKind &&
            current_graph(@lower.graph_delta_output_carrier(delta))
          @graph_type.Difference =>
            @lower.operation(node) == "SGA.diff" &&
            current_graph(changes_carrier) &&
            @carrier.kind(@lower.graph_delta_output_carrier(delta)) ==
            @carrier.RelationKind
        })
      }
      // No tuple Graph constructor/projection or legacy SGA execution fallback.
      // Other new-profile operations remain explicit unsupported selections.
      _ => false
    }
  }
  if selected is Some(step) {
    return match
      @lower.sequence_step(
        @execution.generated_prepared_sequence(sequence),
        step,
      ) {
      Some(operation) => accepts_step(step, operation)
      None => false
    }
  }
  let count = @execution.generated_sequence_step_count(sequence)
  if count < 1 || count > 2 {
    return false
  }
  let index = Ref(0)
  let accepted = @execution.generated_sequence_all_steps(sequence, fn(step) {
    let current = index.val
    index.val += 1
    accepts_step(current, step)
  })
  if !accepted || index.val != count {
    return false
  }
  if count == 2 {
    // Multi-operation execution owns one constructor and one consumer. Longer
    // Programs use the existing selected-step task composition instead.
    match
      @lower.sequence_step(@execution.generated_prepared_sequence(sequence), 0) {
      Some(@lower.GraphConstructionStep(_)) => ()
      _ => return false
    }
    match
      @lower.sequence_step(@execution.generated_prepared_sequence(sequence), 1) {
      Some(@lower.GraphMatchStep(_))
      | Some(@lower.GraphTraverseStep(_))
      | Some(@lower.GraphSubgraphStep(_))
      | Some(@lower.GraphDiagnosticStep(_)) => ()
      _ => return false
    }
  }
  true
}

///|
fn provider_capacity(
  base : @execution.ExecutionCapacity,
  storage_bytes : Int64,
  generation_count : Int32,
  private_scratch_bytes : Int64,
) -> @execution.ExecutionCapacity? {
  if generation_count < 1 {
    return None
  }
  // Graph generations and private scratch remain distinct domain
  // occurrences. Their shared quoted-byte fold does not price them twice.
  guard @execution.execution_capacity_inventory_add(
      @execution.execution_capacity_execution_bytes(base),
      QuotedBytes,
      storage_bytes,
      generation_count,
    )
    is Some(generations) &&
    @execution.execution_capacity_inventory_add(
      generations,
      QuotedBytes,
      private_scratch_bytes,
      1,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(
    @execution.execution_capacity_retained_bytes(base),
    execution,
  )
}

///|
fn input_at(
  value : Execution,
  step : Int32,
  edge : Int32,
) -> @execution.ProducerRead? {
  let owner = @execution.generated_sequence_owner(value.generated)
  for input in value.inputs {
    if @execution.producer_read_matches_operation_input(
        input, owner, step, edge,
      ) {
      return Some(input)
    }
  }
  None
}

///|
fn discard(value : @graph.Completed?) -> Bool {
  match value {
    Some(output) => @graph.discard_completed(output)
    None => false
  }
}

///|
fn complete_graph_poll(
  value : Execution,
  output : @graph.Completed,
  step : Int32,
  progress : Int64,
  work : Int64,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  guard value.progress.difference(progress, work)
    is Some((progress_delta, work_delta)) else {
    @graph.discard_completed(output) |> ignore
    return fail_execution(value)
  }
  let material = match value.snapshot_policy {
    None => @graph.completed_material(output).map_err(_ => issue())
    Some(policy) =>
      @bridge.completed_graph_snapshot_material(
        value.control,
        @execution.generated_sequence_owner(value.generated),
        @pipeline.Step(step),
        output,
        value.limits,
        policy.serialization,
        policy.read,
        policy.maximum_bytes,
        policy.maximum_frame_bytes,
        policy.workspace_bytes,
        () => true,
        reference_issuer=value.reference_issuer,
      ).map_err(_ => issue())
  }
  let material = match material {
    Ok(material) => material
    Err(_) => {
      @graph.discard_completed(output) |> ignore
      return fail_execution(value)
    }
  }
  discard(value.graph) |> ignore
  value.graph = None
  value.phase = Terminal
  Ok(
    @local.managed_provider_carrier_complete(
      material, progress_delta, work_delta,
    ),
  )
}

///|
fn advance_execution(
  value : Execution,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  if quantum <= 0 || value.phase is Terminal {
    return Err(@connector.InvalidLimits)
  }
  while true {
    match value.phase {
      StartUnion => {
        match
          @sga.start_graph_composition_views(
            value.control,
            value.sequence,
            value.selected_step.unwrap_or(0),
            value.carrier_inputs,
            value.limits,
            value.storage_bytes,
            () => true,
            Some(value.limits.max_work),
          ) {
          Ok(active) => value.union = Some(active)
          Err(_) => return fail_execution(value)
        }
        value.phase = Unioning
        value.progress.reset()
      }
      Unioning => {
        guard value.union is Some(active) else { return fail_execution(value) }
        match @sga.advance_union(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@sga.UnionContinue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@sga.UnionComplete(output, progress~, work~)) =>
            return complete_graph_poll(
              value,
              output,
              value.selected_step.unwrap_or(0),
              progress,
              work,
            )
          Ok(@sga.UnionFailed(cause, progress~, work~)) => {
            let failure = union_failure(cause)
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(failure),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@sga.UnionStopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      StartMean => {
        guard value.mean_policy is Some(policy) else {
          return fail_execution(value)
        }
        match
          @sga.start_mean_views(
            value.control,
            value.sequence,
            value.selected_step.unwrap_or(0),
            value.carrier_inputs,
            value.limits,
            value.mean_comparison_limits,
            policy.limits,
            value.storage_bytes,
            () => true,
            control_work_limit=Some(value.limits.max_work),
          ) {
          Ok(active) => value.mean = Some(active)
          Err(_) => return fail_execution(value)
        }
        value.phase = Meaning
        value.progress.reset()
      }
      Meaning => {
        guard value.mean is Some(active) else { return fail_execution(value) }
        match @sga.advance_mean(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@sga.MeanContinue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@sga.MeanComplete(output, progress~, work~)) =>
            return complete_graph_poll(
              value,
              output,
              value.selected_step.unwrap_or(0),
              progress,
              work,
            )
          Ok(@sga.MeanFailed(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(issue()),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@sga.MeanStopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      StartNormalize => {
        guard value.carrier_inputs.length() == 1 else {
          return fail_execution(value)
        }
        let step = value.selected_step.unwrap_or(0)
        match
          @sga.start_normalize_view(
            value.control,
            value.sequence,
            step,
            value.carrier_inputs[0],
            value.limits,
            value.storage_bytes,
            fn() { true },
            control_work_limit=Some(value.limits.max_work),
          ) {
          Ok(active) => value.normalization = Some(active)
          Err(_) => return fail_execution(value)
        }
        value.phase = Normalizing
        value.progress.reset()
      }
      Normalizing => {
        guard value.normalization is Some(active) else {
          return fail_execution(value)
        }
        match @sga.advance_normalize(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@sga.NormalizeContinue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@sga.NormalizeComplete(output, progress~, work~)) =>
            return complete_graph_poll(
              value,
              output,
              value.selected_step.unwrap_or(0),
              progress,
              work,
            )
          Ok(@sga.NormalizeFailed(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(issue()),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@sga.NormalizeStopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      ApplyingDelta => {
        guard value.delta_apply is Some(active) else {
          return fail_execution(value)
        }
        match @sga.advance_delta_apply(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@sga.DeltaApplyContinue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@sga.DeltaApplyComplete(output, progress~, work~)) =>
            return complete_graph_poll(
              value,
              output,
              value.projection_step,
              progress,
              work,
            )
          Ok(@sga.DeltaApplyFailed(cause, progress~, work~)) => {
            let failure = delta_apply_failure(cause)
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(failure),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@sga.DeltaApplyStopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      StartConstruction => {
        let step = value.selected_step.unwrap_or(0)
        if value.selected_step is None && step >= value.construction_steps {
          return fail_execution(value)
        }
        // The keyed contract uses the existing bounded construction session;
        // completion and cleanup stay with the same provider and lifecycle.
        let started = match @lower.sequence_step(value.sequence, step) {
          Some(@lower.GraphConstructionStep(graph)) => {
            let count = @lower.graph_construction_node_count(graph) +
              @lower.graph_construction_edge_count(graph)
            let inputs = []
            for edge in 0..<count {
              guard input_at(value, step, edge) is Some(input) else {
                return fail_execution(value)
              }
              inputs.push(input)
            }
            @bridge.start_rows_to_graph(
              value.control,
              value.sequence,
              step,
              inputs,
              value.limits,
              value.storage_bytes,
              value.limits.max_workspace_slots,
              fn() { true },
              control_work_limit=Some(value.limits.max_work),
            )
          }
          _ => return fail_execution(value)
        }
        let started = match started {
          Ok(execution) => execution
          Err(_) => return fail_execution(value)
        }
        value.constructions.push(started)
        value.phase = Construction
        value.progress.reset()
      }
      Construction => {
        guard value.constructions.last() is Some(active) else {
          return fail_execution(value)
        }
        match @bridge.advance_rows_to_graph(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@bridge.Continue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@bridge.Complete(output, progress~, work~)) => {
            if constructor_material(value.generated) {
              guard value.progress.difference(progress, work)
                is Some((progress_delta, work_delta)) else {
                @graph.discard_completed(output) |> ignore
                return fail_execution(value)
              }
              let prepared_material = match value.snapshot_policy {
                None => @graph.completed_material(output).map_err(_ => issue())
                Some(policy) =>
                  @bridge.completed_graph_snapshot_material(
                    value.control,
                    @execution.generated_sequence_owner(value.generated),
                    @pipeline.Step(value.selected_step.unwrap_or(0)),
                    output,
                    value.limits,
                    policy.serialization,
                    policy.read,
                    policy.maximum_bytes,
                    policy.maximum_frame_bytes,
                    policy.workspace_bytes,
                    // Restored output belongs to its own completion owner.
                    // Releasing this provider's scratch must not revoke that
                    // generation. The snapshot port checks source availability
                    // and the restored lifecycle still enforces reclamation.
                    () => true,
                    reference_issuer=value.reference_issuer,
                  ).map_err(_ => issue())
              }
              let material = match prepared_material {
                Ok(value) => value
                Err(_) => {
                  @graph.discard_completed(output) |> ignore
                  return fail_execution(value)
                }
              }
              value.phase = Terminal
              return Ok(
                @local.managed_provider_carrier_complete(
                  material, progress_delta, work_delta,
                ),
              )
            }
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.graph = Some(output)
            value.phase = if @lower.sequence_step(
                value.sequence,
                value.projection_step,
              )
              is Some(@lower.GraphSubgraphStep(_)) {
              StartTransform
            } else {
              StartProjection
            }
            if poll is @local.Continue(work=work_delta, ..) && work_delta > 0L {
              return Ok(poll)
            }
          }
          Ok(@bridge.Failed(cause, progress~, work~)) => {
            let failure = match cause {
              @bridge.DuplicateGraphNodeKey(_) =>
                @connector.GraphDuplicateNodeKey
              @bridge.DuplicateGraphEdgeKey(_) =>
                @connector.GraphDuplicateEdgeKey
              _ => issue()
            }
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(failure),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@bridge.Stopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      StartTransform => {
        let direct_view = if value.graph is None &&
          value.carrier_inputs.length() == 1 {
          Some(value.carrier_inputs[0])
        } else {
          None
        }
        let selector = match
          @lower.sequence_step(value.sequence, value.projection_step) {
          Some(@lower.GraphSubgraphStep(subgraph)) =>
            if @lower.graph_subgraph_relation_selector_field(subgraph)
              is Some(_) {
              input_at(value, value.projection_step, 1)
            } else {
              None
            }
          _ => return fail_execution(value)
        }
        let started = if direct_view is Some(view) {
          @sga.start_subgraph_view(
            value.control,
            value.sequence,
            value.projection_step,
            view,
            selector,
            value.limits,
            value.storage_bytes,
            fn() { true },
            control_work_limit=Some(value.limits.max_work),
          )
        } else {
          guard value.graph is Some(graph) &&
            @graph.prepare_step_read(
              @execution.generated_sequence_owner(value.generated),
              value.projection_step,
              0,
              graph,
            )
            is Ok(read) else {
            return fail_execution(value)
          }
          @sga.start_subgraph(
            value.control,
            value.sequence,
            value.projection_step,
            read,
            selector,
            value.limits,
            value.storage_bytes,
            fn() { true },
            control_work_limit=Some(value.limits.max_work),
          )
        }
        value.transform = match started {
          Ok(execution) => Some(execution)
          Err(_) => return fail_execution(value)
        }
        value.phase = Transform
        value.progress.reset()
      }
      Transform => {
        guard value.transform is Some(active) else {
          return fail_execution(value)
        }
        match @sga.advance_subgraph(active, quantum) {
          Err(_) => return fail_execution(value)
          Ok(@sga.SubgraphContinue(progress~, work~)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(@sga.SubgraphComplete(output, progress~, work~)) =>
            return complete_graph_poll(
              value,
              output,
              value.projection_step,
              progress,
              work,
            )
          Ok(@sga.SubgraphFailed(cause, progress~, work~)) => {
            let failure = match cause {
              @sga.MissingSubgraphNodeIdentity(_) | @sga.SubgraphIdentity =>
                @connector.GraphSubgraphSelectionRejected
              _ => issue()
            }
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(failure),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(@sga.SubgraphStopped(_, progress~, work~)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      StartProjection => {
        let equality_views = match
          @lower.sequence_step(value.sequence, value.projection_step) {
          Some(@lower.GraphEqualityStep(_)) if value.graph is None &&
            value.carrier_inputs.length() == 2 => true
          _ => false
        }
        let direct_view = if value.graph is None &&
          value.carrier_inputs.length() == 1 {
          Some(value.carrier_inputs[0])
        } else {
          None
        }
        let input = if direct_view is Some(_) || equality_views {
          None
        } else {
          guard value.graph is Some(output) else {
            return fail_execution(value)
          }
          match
            @graph.prepare_step_read(
              @execution.generated_sequence_owner(value.generated),
              value.projection_step,
              0,
              output,
            ) {
            Ok(read) => Some(read)
            Err(_) => return fail_execution(value)
          }
        }
        let started = match
          @lower.sequence_step(value.sequence, value.projection_step) {
          Some(@lower.GraphMatchStep(matched)) =>
            if @lower.graph_match_nodes(matched) {
              let started = if direct_view is Some(view) {
                @sga.start_match_nodes_view(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  view,
                  value.max_rows,
                  {
                    max_nodes: value.limits.max_value_nodes,
                    max_text_bytes: value.max_value_bytes,
                    max_depth: value.limits.max_value_depth,
                    max_work: value.limits.max_work,
                  },
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              } else {
                guard input is Some(read) else { return fail_execution(value) }
                @sga.start_match_nodes(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  read,
                  value.max_rows,
                  {
                    max_nodes: value.limits.max_value_nodes,
                    max_text_bytes: value.max_value_bytes,
                    max_depth: value.limits.max_value_depth,
                    max_work: value.limits.max_work,
                  },
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              }
              match started {
                Ok(execution) => MatchNodesExecution(execution)
                Err(_) => return fail_execution(value)
              }
            } else {
              let started = if direct_view is Some(view) {
                @sga.start_match_edges_view(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  view,
                  value.max_rows,
                  {
                    max_nodes: value.limits.max_value_nodes,
                    max_text_bytes: value.max_value_bytes,
                    max_depth: value.limits.max_value_depth,
                    max_work: value.limits.max_work,
                  },
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              } else {
                guard input is Some(read) else { return fail_execution(value) }
                @sga.start_match_edges(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  read,
                  value.max_rows,
                  {
                    max_nodes: value.limits.max_value_nodes,
                    max_text_bytes: value.max_value_bytes,
                    max_depth: value.limits.max_value_depth,
                    max_work: value.limits.max_work,
                  },
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              }
              match started {
                Ok(execution) => MatchEdgesExecution(execution)
                Err(_) => return fail_execution(value)
              }
            }
          Some(@lower.GraphTraverseStep(traverse)) => {
            // The checked search envelope is independent of output cardinality.
            // Public dispatch always binds it from the captured limit owner.
            let ceilings = @execution.generated_traversal_ceilings(
              value.generated,
              value.projection_step,
            )
            if @lower.graph_traverse_shortest(traverse) is Some(_) &&
              ceilings is None {
              return fail_execution(value)
            }
            let (paths, rows) = ceilings.unwrap_or(
              (
                value.limits.max_workspace_slots.to_int64(),
                value.max_rows.to_int64(),
              ),
            )
            let max_paths = if paths < 2147483647L {
              paths.to_int()
            } else {
              2147483647
            }
            let max_rows = if rows < value.max_rows.to_int64() {
              rows.to_int()
            } else {
              value.max_rows
            }
            let started = if direct_view is Some(view) {
              @sga.start_traverse_view(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                value.projection_step,
                view,
                max_rows,
                {
                  max_nodes: value.limits.max_value_nodes,
                  max_text_bytes: value.max_value_bytes,
                  max_depth: value.limits.max_value_depth,
                  max_work: value.limits.max_work,
                },
                value.limits.max_workspace_slots,
                value.limits.max_value_bytes,
                value.limits.max_value_bytes,
                value.inputs,
                max_paths~,
              )
            } else {
              guard input is Some(input) else { return fail_execution(value) }
              @sga.start_traverse(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                value.projection_step,
                input,
                max_rows,
                {
                  max_nodes: value.limits.max_value_nodes,
                  max_text_bytes: value.max_value_bytes,
                  max_depth: value.limits.max_value_depth,
                  max_work: value.limits.max_work,
                },
                value.limits.max_workspace_slots,
                value.limits.max_value_bytes,
                value.limits.max_value_bytes,
                value.inputs,
                max_paths~,
              )
            }
            match started {
              Ok(execution) => TraverseExecution(execution)
              Err(_) => return fail_execution(value)
            }
          }
          Some(@lower.CarrierProjectionStep(_)) => {
            let limits : @execution.ValueLimits = {
              max_nodes: value.limits.max_value_nodes,
              max_text_bytes: value.max_value_bytes,
              max_depth: value.limits.max_value_depth,
              max_work: value.limits.max_work,
            }
            let started = if direct_view is Some(view) {
              @bridge.start_graph_view_to_rows(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                value.projection_step,
                view,
                value.max_rows,
                limits,
                value.limits.max_workspace_slots,
                value.limits.max_value_bytes,
                control_work_limit=Some(value.limits.max_work),
              )
            } else {
              guard input is Some(read) else { return fail_execution(value) }
              @bridge.start_graph_to_rows(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                value.projection_step,
                read,
                value.max_rows,
                limits,
                value.limits.max_workspace_slots,
                value.limits.max_value_bytes,
                value.inputs,
                control_work_limit=Some(value.limits.max_work),
              )
            }
            match started {
              Ok(execution) => GraphRowsExecution(execution)
              Err(_) => return fail_execution(value)
            }
          }
          Some(@lower.GraphDiagnosticStep(diagnostic)) => {
            let limits : @execution.ValueLimits = {
              max_nodes: value.limits.max_value_nodes,
              max_text_bytes: value.max_value_bytes,
              max_depth: value.limits.max_value_depth,
              max_work: value.limits.max_work,
            }
            if @lower.graph_diagnostic_kind(diagnostic) ==
              @lower.BoundsDiagnostic {
              let started = if direct_view is Some(view) {
                @sga.start_graph_bounds_view(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  view,
                  value.max_rows,
                  limits,
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              } else {
                guard input is Some(read) else { return fail_execution(value) }
                @sga.start_graph_bounds(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  read,
                  value.max_rows,
                  limits,
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              }
              match started {
                Ok(execution) => GraphBoundsExecution(execution)
                Err(_) => return fail_execution(value)
              }
            } else if @lower.graph_diagnostic_kind(diagnostic) ==
              @lower.WeakComponentsDiagnostic ||
              @lower.graph_diagnostic_kind(diagnostic) ==
              @lower.StrongComponentsDiagnostic {
              let started = if direct_view is Some(view) {
                @sga.start_components_view(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  view,
                  value.max_rows,
                  limits,
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              } else {
                guard input is Some(read) else { return fail_execution(value) }
                @sga.start_components(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  read,
                  value.max_rows,
                  limits,
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              }
              match started {
                Ok(execution) => ComponentsExecution(execution)
                Err(@sga.ComponentsOutputLimit) =>
                  return fail_execution(
                    value,
                    cause=@connector.GraphOutputLimit,
                  )
                Err(_) => return fail_execution(value)
              }
            } else {
              let started = if direct_view is Some(view) {
                @sga.start_graph_degree_view(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  view,
                  value.max_rows,
                  limits,
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              } else {
                guard input is Some(read) else { return fail_execution(value) }
                @sga.start_graph_degree(
                  value.control,
                  @execution.generated_completion_preparation(value.generated),
                  value.sequence,
                  value.projection_step,
                  read,
                  value.max_rows,
                  limits,
                  value.limits.max_workspace_slots,
                  value.limits.max_value_bytes,
                  value.limits.max_value_bytes,
                  value.inputs,
                  control_work_limit=Some(value.limits.max_work),
                )
              }
              match started {
                Ok(execution) => GraphDegreeExecution(execution)
                Err(_) => return fail_execution(value)
              }
            }
          }
          Some(@lower.GraphEqualityStep(_)) => {
            guard equality_views && value.inputs.is_empty() else {
              return fail_execution(value)
            }
            match
              @sga.start_graph_equality_views(
                value.control,
                @execution.generated_completion_preparation(value.generated),
                value.sequence,
                value.projection_step,
                value.carrier_inputs[0],
                value.carrier_inputs[1],
                value.max_rows,
                {
                  max_nodes: value.limits.max_value_nodes,
                  max_text_bytes: value.max_value_bytes,
                  max_depth: value.limits.max_value_depth,
                  max_work: value.limits.max_work,
                },
                value.limits.max_workspace_slots,
                value.limits.max_value_bytes,
                value.limits.max_value_bytes,
                value.limits.max_work,
              ) {
              Ok(execution) => GraphEqualityExecution(execution)
              Err(_) => return fail_execution(value)
            }
          }
          _ => return fail_execution(value)
        }
        value.relation = Some(started)
        value.phase = Projection
        value.progress.reset()
      }
      Projection => {
        guard value.relation is Some(active) else {
          return fail_execution(value)
        }
        let poll = match active {
          MatchNodesExecution(execution) =>
            match @sga.advance_match_nodes(execution, quantum) {
              Ok(@sga.MatchNodesContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.MatchNodesComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.MatchNodesFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.MatchNodesStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          MatchEdgesExecution(execution) =>
            match @sga.advance_match_edges(execution, quantum) {
              Ok(@sga.MatchEdgesContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.MatchEdgesComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.MatchEdgesFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.MatchEdgesStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          TraverseExecution(execution) =>
            match @sga.advance_traverse(execution, quantum) {
              Ok(@sga.TraverseContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.TraverseComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.TraverseFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.TraverseStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          GraphRowsExecution(execution) =>
            match @bridge.advance_events_to_rows(execution, quantum) {
              Ok(@bridge.Continue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@bridge.Complete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@bridge.Failed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@bridge.Stopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          GraphBoundsExecution(execution) =>
            match @sga.advance_graph_bounds(execution, quantum) {
              Ok(@sga.GraphBoundsContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.GraphBoundsComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.GraphBoundsFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.GraphBoundsStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          GraphDegreeExecution(execution) =>
            match @sga.advance_graph_degree(execution, quantum) {
              Ok(@sga.GraphDegreeContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.GraphDegreeComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.GraphDegreeFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.GraphDegreeStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          GraphEqualityExecution(execution) =>
            match @sga.advance_graph_equality(execution, quantum) {
              Ok(@sga.GraphEqualityContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.GraphEqualityComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.GraphEqualityFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.GraphEqualityStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          DeltaDiffExecution(execution) =>
            match @sga.advance_delta_diff(execution, quantum) {
              Ok(@sga.DeltaDiffContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.DeltaDiffComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.DeltaDiffFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.DeltaDiffStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
          ComponentsExecution(execution) =>
            match @sga.advance_components(execution, quantum) {
              Ok(@sga.ComponentsContinue(progress~, work~)) =>
                Ok(RelationContinue(progress, work))
              Ok(@sga.ComponentsComplete(output, progress~, work~)) =>
                Ok(RelationComplete(output, progress, work))
              Ok(@sga.ComponentsFailed(_, progress~, work~)) =>
                Ok(RelationFailed(progress, work))
              Ok(@sga.ComponentsStopped(_, progress~, work~)) =>
                Ok(RelationStopped(progress, work))
              Err(_) => Err(issue())
            }
        }
        match poll {
          Err(_) => return fail_execution(value)
          Ok(RelationContinue(progress, work)) => {
            guard ManagedProviderPoll::continue_stage(
                value.progress,
                progress,
                work,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            return Ok(poll)
          }
          Ok(RelationComplete(output, progress, work)) => {
            guard value.progress.difference(progress, work)
              is Some((progress_delta, work_delta)) else {
              return fail_execution(value)
            }
            discard(value.graph) |> ignore
            value.graph = None
            value.phase = Terminal
            return Ok(
              @local.managed_provider_complete(
                output, progress_delta, work_delta,
              ),
            )
          }
          Ok(RelationFailed(progress, work)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressFailed(issue()),
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
          Ok(RelationStopped(progress, work)) => {
            guard ManagedProviderPoll::terminate_stage(
                value.progress,
                progress,
                work,
                @local.ProgressStopped,
              )
              is Some(poll) else {
              return fail_execution(value)
            }
            value.phase = Terminal
            return Ok(poll)
          }
        }
      }
      Terminal => return Err(@connector.InvalidLimits)
    }
  }
  Err(issue())
}

///|
fn cleanup_execution(
  value : Execution,
) -> Result[Bool, @connector.FixedComputeIssue] {
  if !(value.phase is Terminal) {
    return Ok(false)
  }
  if value.reclaimed {
    return Ok(true)
  }
  let mut failed = false
  if value.normalization is Some(active) {
    match @sga.cleanup_normalize(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  for active in value.constructions {
    match @bridge.cleanup_rows_to_graph(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.relation is Some(active) {
    match active {
      MatchNodesExecution(execution) =>
        match @sga.cleanup_match_nodes(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      MatchEdgesExecution(execution) =>
        match @sga.cleanup_match_edges(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      TraverseExecution(execution) =>
        match @sga.cleanup_traverse(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      GraphRowsExecution(execution) =>
        match @bridge.cleanup_events_to_rows(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      GraphBoundsExecution(execution) =>
        match @sga.cleanup_graph_bounds(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      GraphDegreeExecution(execution) =>
        match @sga.cleanup_graph_degree(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      GraphEqualityExecution(execution) =>
        match @sga.cleanup_graph_equality(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      DeltaDiffExecution(execution) =>
        match @sga.cleanup_delta_diff(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
      ComponentsExecution(execution) =>
        match @sga.cleanup_components(execution) {
          Ok(_) => ()
          Err(_) => failed = true
        }
    }
  }
  if value.transform is Some(active) {
    match @sga.cleanup_subgraph(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.delta_apply is Some(active) {
    match @sga.cleanup_delta_apply(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.union is Some(active) {
    match @sga.cleanup_union(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  if value.mean is Some(active) {
    match @sga.cleanup_mean(active) {
      Ok(_) => ()
      Err(_) => failed = true
    }
  }
  discard(value.graph) |> ignore
  value.graph = None
  let mut construction_pending = false
  for active in value.constructions {
    if @bridge.rows_to_graph_cleanup_pending(active) {
      construction_pending = true
    }
  }
  let projection_pending = match value.relation {
    Some(MatchNodesExecution(active)) =>
      @sga.match_nodes_cleanup_pending(active)
    Some(MatchEdgesExecution(active)) =>
      @sga.match_edges_cleanup_pending(active)
    Some(TraverseExecution(active)) => @sga.traverse_cleanup_pending(active)
    Some(GraphRowsExecution(active)) =>
      @bridge.events_to_rows_cleanup_pending(active)
    Some(GraphBoundsExecution(active)) =>
      @sga.graph_bounds_cleanup_pending(active)
    Some(GraphDegreeExecution(active)) =>
      @sga.graph_degree_cleanup_pending(active)
    Some(GraphEqualityExecution(active)) =>
      @sga.graph_equality_cleanup_pending(active)
    Some(DeltaDiffExecution(active)) => @sga.delta_diff_cleanup_pending(active)
    Some(ComponentsExecution(active)) => @sga.components_cleanup_pending(active)
    None => false
  }
  let transform_pending = match value.transform {
    Some(active) => @sga.subgraph_cleanup_pending(active)
    None => false
  }
  let normalization_pending = value.normalization
    .map(@sga.normalize_cleanup_pending)
    .unwrap_or(false)
  let delta_pending = value.delta_apply
    .map(@sga.delta_apply_cleanup_pending)
    .unwrap_or(false)
  let union_pending = value.union
    .map(@sga.union_cleanup_pending)
    .unwrap_or(false)
  let mean_pending = value.mean.map(@sga.mean_cleanup_pending).unwrap_or(false)
  if failed {
    return Err(issue())
  }
  if construction_pending ||
    projection_pending ||
    transform_pending ||
    normalization_pending ||
    delta_pending ||
    union_pending ||
    mean_pending {
    return Ok(false)
  }
  value.reference_issuer = None
  value.reclaimed = true
  Ok(true)
}

///|
/// Reference-bearing snapshots require the installing Host's current issuer.
/// Stored envelopes and provider availability cannot supply that authority.
pub fn provider(
  limits : @storage.Limits,
  storage_bytes : Int64,
  capacity : @execution.ExecutionCapacity,
  snapshot_policy~ : SnapshotPolicy? = None,
  delta_policy~ : DeltaPolicy? = None,
  union_policy~ : UnionPolicy? = None,
  mean_policy~ : MeanPolicy? = None,
  reference_issuer~ : @value.ReferenceIssuer? = None,
) -> @local.ManagedProvider {
  // Both quoting and borrowed input use the selected snapshot value policy.
  // The builder still owns its distinct encoded output and generation limits.
  let storage_values = @sga.mean_storage_value_limits(limits)
  let mean_comparison_limits : @value.Limits = match snapshot_policy {
    Some(snapshot) =>
      {
        max_nodes: Int32::min(
          storage_values.max_nodes,
          snapshot.serialization.value_limits.max_nodes,
        ),
        max_depth: Int32::min(
          storage_values.max_depth,
          snapshot.serialization.value_limits.max_depth,
        ),
        max_text_bytes: Int32::min(
          storage_values.max_text_bytes,
          snapshot.serialization.value_limits.max_text_bytes,
        ),
      }
    None => storage_values
  }
  let eligible = fn(sequence) {
    accepts(sequence) &&
    (
      (!delta_material(sequence) && !delta_diff_material(sequence)) ||
      (delta_policy is Some(policy) && valid_delta_policy(policy))
    ) &&
    (
      !mean_material(sequence) ||
      (mean_policy is Some(policy) && valid_mean_policy(policy))
    )
  }
  let capacity_for = fn(sequence) {
    if eligible(sequence) &&
      (
        snapshot_policy is None ||
        (snapshot_policy is Some(policy) && valid_snapshot_policy(policy))
      ) {
      let snapshot_workspace = if graph_material(sequence) {
        snapshot_policy.map(policy => policy.workspace_bytes).unwrap_or(0L)
      } else {
        0L
      }
      let delta_workspace = if delta_material(sequence) ||
        delta_diff_material(sequence) {
        delta_policy.map(policy => policy.workspace_bytes).unwrap_or(0L)
      } else {
        0L
      }
      let mut union_workspace = 0L
      let mut union_accumulator = false
      let mut union_selected = false
      let prepared = @execution.generated_prepared_sequence(sequence)
      // The prepared sequence also contains other tasks' steps. Only the
      // selected steps can construct generations against this reservation.
      let generations = @execution.generated_sequence_step_count(sequence)
      for position in 0..<generations {
        guard @execution.generated_sequence_step_index_at(sequence, position)
          is Some(step) else {
          return None
        }
        let composition = match @lower.sequence_step(prepared, step) {
          Some(@lower.GraphUnionStep(union))
          | Some(@lower.GraphSubtractionStep(union)) => Some(union)
          _ => None
        }
        if composition is Some(union) {
          let checked = @lower.graph_union_checked(union)
          union_selected = true
          guard @sga.union_order_workspace_bytes(checked, limits) is Some(bytes) else {
            return None
          }
          union_workspace = Int64::max(union_workspace, bytes.to_int64())
          union_accumulator = union_accumulator ||
            @graph_type.union_input_count(checked) > 2
        }
      }
      if union_selected && union_policy is Some(policy) {
        if policy.max_workspace_slots < limits.max_workspace_slots ||
          policy.workspace_bytes < 0L ||
          union_workspace > 9223372036854775807L - policy.workspace_bytes {
          return None
        }
        union_workspace += policy.workspace_bytes
      }
      if delta_workspace > 9223372036854775807L - snapshot_workspace {
        return None
      }
      let mean_workspace = if mean_material(sequence) {
        guard mean_policy is Some(policy) &&
          valid_mean_policy(policy) &&
          @lower.sequence_step(
            @execution.generated_prepared_sequence(sequence),
            @execution.completion_preparation_selected_step(
              @execution.generated_completion_preparation(sequence),
            ).unwrap_or(0),
          )
          is Some(@lower.GraphMeanStep(mean)) &&
          @sga.prepare_mean_reservation(
            @lower.graph_mean_checked(mean),
            { ..limits, max_workspace_slots: policy.max_workspace_slots, },
            mean_comparison_limits,
            policy.limits,
          )
          is Ok(_) else {
          return None
        }
        policy.workspace_bytes
      } else {
        0L
      }
      if mean_workspace >
        9223372036854775807L - snapshot_workspace - delta_workspace {
        return None
      }
      let private_workspace = snapshot_workspace +
        delta_workspace +
        mean_workspace
      if union_workspace > 9223372036854775807L - private_workspace {
        return None
      }
      if union_accumulator && generations == 2147483647 {
        return None
      }
      provider_capacity(
        capacity,
        storage_bytes,
        generations + (if union_accumulator { 1 } else { 0 }),
        private_workspace + union_workspace,
      )
    } else {
      None
    }
  }
  @local.managed_provider_with_inputs(
    eligible,
    sequence => capacity_for(sequence),
    fn(sequence, inputs, max_rows, max_value_bytes, execution) {
      let value_work_limit = limits.max_work
      let control_work_limit = Int32::min(value_work_limit, execution.max_work)
      let limits = { ..limits, max_work: control_work_limit, }
      if !eligible(sequence) ||
        storage_bytes < 0L ||
        (
          (
            delta_material(sequence) ||
            delta_diff_material(sequence) ||
            mean_material(sequence)
          ) &&
          capacity_for(sequence) is None
        ) ||
        (snapshot_policy is Some(policy) && !valid_snapshot_policy(policy)) {
        return Err(@connector.InvalidLimits)
      }
      let relations = []
      let carriers = []
      let selected_step = @execution.completion_preparation_selected_step(
        @execution.generated_completion_preparation(sequence),
      )
      for input in inputs {
        match input {
          @local.RelationInput(value) => relations.push(value)
          @local.SuppliedRelationInput(_) =>
            return Err(@connector.Execution(@execution.InputSet))
          @local.CarrierInput(value) => carriers.push(value)
        }
      }
      let direct_traverse = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphTraverseStep(_)) => selected_step is Some(_)
        _ => false
      }
      let direct_subgraph = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphSubgraphStep(_)) => selected_step is Some(_)
        _ => false
      }
      let direct_delta = delta_material(sequence)
      let direct_diff = delta_diff_material(sequence)
      let direct_subgraph_relation_count = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphSubgraphStep(subgraph)) =>
          if @lower.graph_subgraph_relation_selector_field(subgraph) is Some(_) {
            1
          } else {
            0
          }
        _ => 0
      }
      let direct_traverse_relation_count = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphTraverseStep(traverse)) => {
          let source_count = if @lower.graph_traverse_start_relation_field(
              traverse,
            )
            is Some(_) {
            1
          } else {
            0
          }
          let target_count = if @lower.graph_traverse_target_selector(traverse)
            .map(selector => {
              @graph_type.selector_form(selector) is @graph_type.RelationIds(..)
            })
            .unwrap_or(false) {
            1
          } else {
            0
          }
          source_count + target_count
        }
        _ => 1
      }
      let direct_match = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphMatchStep(_)) => selected_step is Some(_)
        Some(@lower.CarrierProjectionStep(_)) => selected_step is Some(_)
        _ => false
      }
      let direct_diagnostic = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphDiagnosticStep(_)) => selected_step is Some(_)
        _ => false
      }
      let direct_equality = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphEqualityStep(_)) => selected_step is Some(_)
        _ => false
      }
      let direct_normalize = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphNormalizeStep(_)) => true
        _ => false
      }
      let direct_union_inputs = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphUnionStep(union))
        | Some(@lower.GraphSubtractionStep(union)) =>
          Some(@graph_type.union_input_count(@lower.graph_union_checked(union)))
        _ => None
      }
      let direct_mean_inputs = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphMeanStep(mean)) =>
          Some(
            @graph_type.mean_sample_count(
              @graph_type.checked_mean_options(@lower.graph_mean_checked(mean)),
            ),
          )
        _ => None
      }
      let limits = if direct_mean_inputs is Some(_) &&
        mean_policy is Some(policy) {
        guard capacity_for(sequence) is Some(_) else {
          return Err(@connector.InvalidLimits)
        }
        { ..limits, max_workspace_slots: policy.max_workspace_slots, }
      } else if direct_union_inputs is Some(_) && union_policy is Some(policy) {
        guard capacity_for(sequence) is Some(_) else {
          return Err(@connector.InvalidLimits)
        }
        { ..limits, max_workspace_slots: policy.max_workspace_slots, }
      } else {
        limits
      }
      let property_inputs = match
        @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          selected_step.unwrap_or(0),
        ) {
        Some(@lower.GraphConstructionStep(graph)) =>
          Some(
            @lower.graph_construction_node_count(graph) +
            @lower.graph_construction_edge_count(graph),
          )
        _ => None
      }
      if property_inputs is Some(count) {
        // A selected task has one read per checked operation occurrence. A
        // fused prefix instead has one read per pipeline input, which can be
        // reused by several definitions. Construction still checks every
        // occurrence through input_at; no producer identity is inferred.
        let expected = if selected_step is Some(_) {
          count
        } else {
          @lower.preparation_input_count(
            @lower.bound_preparation(
              @execution.generated_sequence_owner(sequence),
            ),
          )
        }
        if relations.length() != expected || !carriers.is_empty() {
          return Err(@connector.Execution(@execution.InputSet))
        }
      } else if direct_match ||
        direct_traverse ||
        direct_subgraph ||
        direct_diagnostic ||
        direct_equality ||
        direct_diff ||
        direct_normalize ||
        direct_mean_inputs is Some(_) ||
        direct_union_inputs is Some(_) ||
        direct_delta {
        if carriers.length() !=
          direct_mean_inputs.unwrap_or(
            direct_union_inputs.unwrap_or(
              if direct_equality || direct_diff {
                2
              } else {
                1
              },
            ),
          ) ||
          relations.length() !=
          (if direct_traverse {
            direct_traverse_relation_count
          } else if direct_subgraph {
            direct_subgraph_relation_count
          } else if direct_delta {
            1
          } else {
            0
          }) {
          return Err(@connector.Execution(@execution.InputSet))
        }
      } else if !carriers.is_empty() {
        return Err(@connector.Execution(@execution.InputSet))
      }
      let construction_steps = if property_inputs is Some(_) { 1 } else { 0 }
      let state : Execution = {
        generated: sequence,
        sequence: @execution.generated_prepared_sequence(sequence),
        inputs: relations,
        carrier_inputs: carriers,
        control: @bounded.control(),
        limits,
        storage_bytes,
        snapshot_policy: if graph_material(sequence) {
          snapshot_policy
        } else {
          None
        },
        reference_issuer,
        max_rows,
        max_value_bytes,
        selected_step,
        projection_step: selected_step.unwrap_or(
          @execution.generated_sequence_step_count(sequence) - 1,
        ),
        construction_steps,
        phase: if direct_mean_inputs is Some(_) {
          StartMean
        } else if direct_union_inputs is Some(_) {
          StartUnion
        } else if direct_normalize {
          StartNormalize
        } else if direct_delta {
          ApplyingDelta
        } else if construction_steps == 1 {
          StartConstruction
        } else if direct_subgraph {
          StartTransform
        } else {
          StartProjection
        },
        constructions: [],
        normalization: None,
        union: None,
        mean_policy,
        mean_comparison_limits,
        mean: None,
        graph: None,
        transform: None,
        delta_apply: None,
        relation: None,
        progress: @bounded.stage_progress(),
        reclaimed: false,
      }
      if direct_delta {
        guard delta_policy is Some(policy) else {
          return Err(@connector.InvalidLimits)
        }
        state.delta_apply = match
          @sga.start_delta_apply_inputs(
            state.control,
            state.sequence,
            state.projection_step,
            carriers[0],
            relations[0],
            policy.limits,
            limits,
            storage_bytes,
            () => true,
            control_work_limit=Some(control_work_limit),
          ) {
          Ok(active) => Some(active)
          Err(cause) => return Err(delta_apply_failure(cause))
        }
      }
      if direct_diff {
        guard delta_policy is Some(policy) else {
          return Err(@connector.InvalidLimits)
        }
        let active = match
          @sga.start_delta_diff_views(
            state.control,
            @execution.generated_completion_preparation(sequence),
            state.sequence,
            state.projection_step,
            carriers[0],
            carriers[1],
            max_rows,
            {
              max_nodes: limits.max_value_nodes,
              max_depth: limits.max_value_depth,
              max_text_bytes: max_value_bytes,
              // Value admission charges nodes and UTF-8 bytes. The separate
              // control ceiling below charges the kernel and bounded polls.
              max_work: value_work_limit,
            },
            policy.limits,
            limits.max_value_bytes,
            limits.max_value_bytes,
            control_work_limit,
          ) {
          Ok(active) => active
          Err(_) => return Err(issue())
        }
        state.relation = Some(DeltaDiffExecution(active))
        state.phase = Projection
      }
      Ok(
        @local.managed_provider_execution(
          quantum => advance_execution(state, quantum),
          fn() { @bounded.request_cancel(state.control) },
          fn() { state.phase is Terminal },
          fn() { cleanup_execution(state) },
        ),
      )
    },
  )
}
