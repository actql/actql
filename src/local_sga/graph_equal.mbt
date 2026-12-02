///|
#derive(Eq)
priv enum GraphEqualityPhase {
  CompareCounts
  FindNode
  CompareNodeKey
  CompareNodeProperty
  FindEdge
  CompareEdgeKey
  CompareEdgeSource
  CompareEdgeTarget
  CompareEdgeProperty
  EmitResult
  FinishResult
}

///|
priv struct GraphEqualityState {
  left : GraphReadSource
  right : GraphReadSource
  left_nodes : Int32
  right_nodes : Int32
  left_edges : Int32
  right_edges : Int32
  schema : @schema.Schema
  mut output : @execution.AdmittedOutput?
  rows : Ref[@execution.AdmittedOutputRows?]
  live : Ref[Bool]
  accepted : Ref[Bool]
  port : @execution.TrustedOutputPort[Unit]
  mut phase : GraphEqualityPhase
  mut equal : Bool
  mut record : Int32
  mut candidate : Int32
  mut matched : Int32
  mut position : Int32
  mut property : Int32
  mut comparison : @value.CompleteEquality?
  mut work_remaining : Int32
  value_nodes : Int32
  value_depth : Int32
  value_text_bytes : Int32
}

///|
struct GraphEqualityExecution {
  session : @bounded.Session[
    GraphEqualityState,
    @execution.CompletedOutput,
    GraphEqualityIssue,
  ]
  mut token : @bounded.Token?
  accepted : Ref[Bool]
}

///|
#derive(Eq, Debug)
pub(all) enum GraphEqualityIssue {
  InvalidGraphEqualityKernel
  GraphEqualityInputUnavailable
  GraphEqualityWorkspaceLimit
  GraphEqualityWorkLimit
  GraphEqualityValue(@value.CompleteEqualityIssue)
  GraphEqualityOutput(@execution.CaptureIssue)
  GraphEqualityCompletion(@execution.TrustedOutputIssue)
  GraphEqualityExecutionIssue(@bounded.Issue)
}

///|
pub enum GraphEqualityPoll {
  GraphEqualityContinue(progress~ : Int64, work~ : Int64)
  GraphEqualityComplete(
    @execution.CompletedOutput,
    progress~ : Int64,
    work~ : Int64,
  )
  GraphEqualityFailed(GraphEqualityIssue, progress~ : Int64, work~ : Int64)
  GraphEqualityStopped(@bounded.StopReason, progress~ : Int64, work~ : Int64)
}

///|
fn graph_equality_count(
  source : GraphReadSource,
  record : Int32,
  edge : Bool,
) -> Int32? {
  guard graph_read_definition(source) is Some(graph) else { return None }
  let definition = if edge {
    graph_read_edge_definition(source, record).bind(index => {
      @carrier.graph_edge_at(graph, index).map(@carrier.graph_edge_element)
    })
  } else {
    graph_read_node_definition(source, record).bind(index => {
      @carrier.graph_node_at(graph, index)
    })
  }
  definition.map(value => {
    @carrier.field_count(@carrier.graph_element_definition_properties(value))
  })
}

///|
fn graph_equality_field(
  source : GraphReadSource,
  record : Int32,
  property : Int32,
  edge : Bool,
) -> @value.CheckedValue? {
  if edge {
    graph_read_edge_property(source, record, property)
  } else {
    graph_read_node_property(source, record, property)
  }
}

///|
fn graph_equality_endpoint_key(
  source : GraphReadSource,
  edge : Int32,
  target : Bool,
) -> String? {
  graph_read_edge_endpoints(source, edge).bind(pair => {
    let (from, to) = pair
    graph_read_node_identity_order_key(source, if target { to } else { from })
  })
}

///|
fn graph_equality_keys(state : GraphEqualityState) -> (String, String)? {
  let edge = match state.phase {
    CompareEdgeKey | CompareEdgeSource | CompareEdgeTarget => true
    _ => false
  }
  if state.phase == CompareEdgeSource || state.phase == CompareEdgeTarget {
    let target = state.phase == CompareEdgeTarget
    guard graph_equality_endpoint_key(state.left, state.record, target)
      is Some(left) &&
      graph_equality_endpoint_key(state.right, state.candidate, target)
      is Some(right) else {
      return None
    }
    return Some((left, right))
  }
  let left = if edge {
    graph_read_edge_identity_order_key(state.left, state.record)
  } else {
    graph_read_node_identity_order_key(state.left, state.record)
  }
  let right = if edge {
    graph_read_edge_identity_order_key(state.right, state.candidate)
  } else {
    graph_read_node_identity_order_key(state.right, state.candidate)
  }
  match (left, right) {
    (Some(left), Some(right)) => Some((left, right))
    _ => None
  }
}

///|
fn graph_equality_step(
  state : GraphEqualityState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[@execution.CompletedOutput, GraphEqualityIssue] {
  let mut used = 0
  let mut progress = 0
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if !graph_read_available(state.left) || !graph_read_available(state.right) {
      return @bounded.Failed(GraphEqualityInputUnavailable, progress, used)
    }
    if used >= state.work_remaining {
      return @bounded.Failed(GraphEqualityWorkLimit, progress, used)
    }
    guard state.output is Some(output) &&
      @execution.admitted_output_charge_control_work(output, 1) else {
      return @bounded.Failed(GraphEqualityWorkLimit, progress, used)
    }
    used += 1
    match state.phase {
      CompareCounts =>
        if state.left_nodes != state.right_nodes ||
          state.left_edges != state.right_edges {
          state.equal = false
          state.phase = EmitResult
        } else {
          state.phase = FindNode
        }
      FindNode =>
        if state.record >= state.left_nodes {
          state.record = 0
          state.candidate = 0
          state.phase = FindEdge
        } else if state.candidate >= state.right_nodes {
          state.equal = false
          state.phase = EmitResult
        } else {
          state.position = 0
          state.phase = CompareNodeKey
        }
      CompareNodeKey | CompareEdgeKey | CompareEdgeSource | CompareEdgeTarget => {
        guard graph_equality_keys(state) is Some((left, right)) else {
          return @bounded.Failed(GraphEqualityInputUnavailable, progress, used)
        }
        let (order, next) = graph_identity_compare_unit(
          left,
          right,
          state.position,
        )
        state.position = next
        match order {
          None => ()
          Some(value) if value != 0 =>
            if state.phase == CompareNodeKey || state.phase == CompareEdgeKey {
              state.candidate += 1
              state.phase = if state.phase == CompareNodeKey {
                FindNode
              } else {
                FindEdge
              }
            } else {
              state.equal = false
              state.phase = EmitResult
            }
          Some(_) => {
            state.position = 0
            match state.phase {
              CompareNodeKey => {
                state.matched = state.candidate
                state.property = 0
                state.phase = CompareNodeProperty
              }
              CompareEdgeKey => state.phase = CompareEdgeSource
              CompareEdgeSource => state.phase = CompareEdgeTarget
              CompareEdgeTarget => {
                state.matched = state.candidate
                state.property = 0
                state.phase = CompareEdgeProperty
              }
              _ =>
                return @bounded.Failed(
                  InvalidGraphEqualityKernel,
                  progress,
                  used,
                )
            }
          }
        }
      }
      CompareNodeProperty | CompareEdgeProperty => {
        let edge = state.phase == CompareEdgeProperty
        guard graph_equality_count(state.left, state.record, edge)
          is Some(count) &&
          graph_equality_count(state.right, state.matched, edge)
          is Some(other_count) else {
          return @bounded.Failed(GraphEqualityInputUnavailable, progress, used)
        }
        if count != other_count {
          state.equal = false
          state.phase = EmitResult
        } else if state.property >= count {
          state.record += 1
          state.candidate = 0
          state.phase = if edge { FindEdge } else { FindNode }
        } else if state.comparison is None {
          guard graph_equality_field(
              state.left,
              state.record,
              state.property,
              edge,
            )
            is Some(left) &&
            graph_equality_field(
              state.right,
              state.matched,
              state.property,
              edge,
            )
            is Some(right) else {
            return @bounded.Failed(
              GraphEqualityInputUnavailable,
              progress,
              used,
            )
          }
          let limits : @value.Limits = {
            max_nodes: state.value_nodes,
            max_depth: state.value_depth,
            max_text_bytes: state.value_text_bytes,
          }
          match @value.start_complete_equality(left, right, limits) {
            Ok(comparison) => state.comparison = Some(comparison)
            Err(issue) =>
              return @bounded.Failed(GraphEqualityValue(issue), progress, used)
          }
        } else {
          guard state.comparison is Some(comparison) else {
            return @bounded.Failed(InvalidGraphEqualityKernel, progress, used)
          }
          match @value.advance_complete_equality(comparison, 1) {
            @value.EqualityContinue(_) => ()
            @value.EqualityComplete(equal~, ..) => {
              state.comparison = None
              if equal {
                state.property += 1
              } else {
                state.equal = false
                state.phase = EmitResult
              }
            }
            @value.EqualityFailed(issue, ..) =>
              return @bounded.Failed(GraphEqualityValue(issue), progress, used)
          }
        }
      }
      FindEdge =>
        if state.record >= state.left_edges {
          state.phase = EmitResult
        } else if state.candidate >= state.right_edges {
          state.equal = false
          state.phase = EmitResult
        } else {
          state.position = 0
          state.phase = CompareEdgeKey
        }
      EmitResult => {
        guard @schema.field_count(state.schema) == 1 &&
          @schema.field_at(state.schema, 0) is Some(field) &&
          field.name == @schema.Unqualified("equal") &&
          @value.checked_boolean_value(state.equal, field.contract)
          is Some(result) else {
          return @bounded.Failed(InvalidGraphEqualityKernel, progress, used)
        }
        match @execution.append_admitted_output(output, [result]) {
          Ok(_) => {
            state.phase = FinishResult
            progress += 1
          }
          Err(issue) =>
            return @bounded.Failed(GraphEqualityOutput(issue), progress, used)
        }
      }
      FinishResult => {
        state.output = None
        let rows = match @execution.finish_admitted_output(output) {
          Ok(rows) => rows
          Err(issue) =>
            return @bounded.Failed(GraphEqualityOutput(issue), progress, used)
        }
        state.rows.val = Some(rows)
        return match @execution.complete_trusted_output(state.port, ()) {
          Ok(completed) => @bounded.Complete(completed, progress, used)
          Err(issue) =>
            @bounded.Failed(GraphEqualityCompletion(issue), progress, used)
        }
      }
    }
  }
  state.work_remaining -= used
  @bounded.Continue(progress, used)
}

///|
fn cleanup_graph_equality_state(state : GraphEqualityState) -> Bool {
  if state.output is Some(output) {
    @execution.cancel_admitted_output(output) |> ignore
    state.output = None
  }
  if !state.accepted.val {
    state.rows.val = None
    state.live.val = false
  }
  state.comparison = None
  true
}

///|
pub fn start_graph_equality_views(
  control : @bounded.Control,
  preparation : @execution.CompletionPreparation,
  sequence : @lower.PreparedSequence,
  step : Int32,
  left : @lifecycle.ProducerView,
  right : @lifecycle.ProducerView,
  max_rows : Int32,
  limits : @execution.ValueLimits,
  max_workspace_slots : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  control_work_limit : Int32,
) -> Result[GraphEqualityExecution, GraphEqualityIssue] {
  let owner = @lower.sequence_owner(sequence)
  guard physical_equal(
      @execution.completion_preparation_owner(preparation),
      owner,
    ) &&
    @lower.sequence_step(sequence, step)
    is Some(@lower.GraphEqualityStep(checked)) &&
    @lifecycle.producer_view_kind(left) == @carrier.GraphKind &&
    @lifecycle.producer_view_kind(right) == @carrier.GraphKind &&
    @lifecycle.producer_read_reference_matches_operation_input(
      @lifecycle.producer_view_read_reference(left),
      owner,
      step,
      0,
    ) &&
    @lifecycle.producer_read_reference_matches_operation_input(
      @lifecycle.producer_view_read_reference(right),
      owner,
      step,
      1,
    ) else {
    return Err(InvalidGraphEqualityKernel)
  }
  let first = Viewed(left)
  let second = Viewed(right)
  guard graph_read_available(first) &&
    graph_read_available(second) &&
    graph_read_node_count(first) is Some(left_nodes) &&
    graph_read_node_count(second) is Some(right_nodes) &&
    graph_read_edge_count(first) is Some(left_edges) &&
    graph_read_edge_count(second) is Some(right_edges) &&
    graph_read_definition(first) is Some(first_definition) &&
    graph_read_definition(second) is Some(second_definition) &&
    @graph_type.graph_equality_input(
      @lower.graph_equality_checked(checked),
      right=false,
    )
    is @carrier.GraphValue(checked_left) &&
    @graph_type.graph_equality_input(
      @lower.graph_equality_checked(checked),
      right=true,
    )
    is @carrier.GraphValue(checked_right) &&
    @carrier.graph_domain(first_definition) ==
    @carrier.graph_domain(@carrier.graph_definition(checked_left)) &&
    @carrier.graph_domain(second_definition) ==
    @carrier.graph_domain(@carrier.graph_definition(checked_right)) else {
    return Err(GraphEqualityInputUnavailable)
  }
  // Matching is a bounded scan of the retained identity indexes. No complete
  // key or record is copied at start; a live comparison holds one cursor.
  if max_workspace_slots < 1 || max_rows < 1 {
    return Err(GraphEqualityWorkspaceLimit)
  }
  if control_work_limit < 0 {
    return Err(GraphEqualityWorkLimit)
  }
  let output = match
    @execution.prepare_admitted_output(
      owner,
      @pipeline.Step(step),
      max_rows,
      limits,
    ) {
    Ok(output) => output
    Err(issue) => return Err(GraphEqualityOutput(issue))
  }
  let rows : Ref[@execution.AdmittedOutputRows?] = Ref(None)
  let live = Ref(true)
  let accepted = Ref(false)
  let port = match
    @execution.prepare_trusted_output_port_with_inputs(
      preparation,
      @pipeline.Step(step),
      max_entries,
      max_name_bytes,
      fn(_) { if live.val { rows.val } else { None } },
      inputs=[
        @execution.trusted_output_carrier_input(
          @lifecycle.producer_view_read_reference(left),
        ),
        @execution.trusted_output_carrier_input(
          @lifecycle.producer_view_read_reference(right),
        ),
      ],
    ) {
    Ok(port) => port
    Err(issue) => {
      @execution.cancel_admitted_output(output) |> ignore
      return Err(GraphEqualityCompletion(issue))
    }
  }
  let state : GraphEqualityState = {
    left: first,
    right: second,
    left_nodes,
    right_nodes,
    left_edges,
    right_edges,
    schema: @lower.graph_equality_output_schema(checked),
    output: Some(output),
    rows,
    live,
    accepted,
    port,
    phase: CompareCounts,
    equal: true,
    record: 0,
    candidate: 0,
    matched: 0,
    position: 0,
    property: 0,
    comparison: None,
    work_remaining: control_work_limit,
    value_nodes: limits.max_nodes,
    value_depth: limits.max_depth,
    value_text_bytes: limits.max_text_bytes,
  }
  let (session, token) = @bounded.start(
    control,
    state,
    graph_equality_step,
    cleanup_graph_equality_state,
    _output => {
      state.live.val = false
      true
    },
  )
  Ok({ session, token: Some(token), accepted, })
}

///|
pub fn advance_graph_equality(
  value : GraphEqualityExecution,
  quantum : Int32,
) -> Result[GraphEqualityPoll, GraphEqualityIssue] {
  guard value.token is Some(token) else {
    return Err(GraphEqualityExecutionIssue(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(GraphEqualityExecutionIssue(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(GraphEqualityContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      value.token = None
      value.accepted.val = true
      Ok(GraphEqualityComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      value.token = None
      Ok(GraphEqualityFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      value.token = None
      Ok(GraphEqualityStopped(reason, progress~, work~))
    }
  }
}

///|
pub fn graph_equality_cleanup_pending(value : GraphEqualityExecution) -> Bool {
  @bounded.cleanup_pending(value.session)
}

///|
pub fn cleanup_graph_equality(
  value : GraphEqualityExecution,
) -> Result[Bool, GraphEqualityIssue] {
  @bounded.cleanup(value.session).map_err(issue => {
    GraphEqualityExecutionIssue(issue)
  })
}
