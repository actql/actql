///|
/// Preparation is not an executable fragment: expression lowering, parameter
/// binding and operation-parameter admission still have to succeed.
struct Prepared {
  owner : @pipeline.CheckedPipeline
  nodes : Array[PreparedNode]
  serialization_steps : Array[Int32]
  input_ids : Array[String]
  input_schemas : Array[@schema.Schema?]
  input_carriers : Array[@carrier.Carrier]
  usage : Usage
}

///|
struct PreparedNode {
  id : String
  projection_id : String?
  order_id : String?
  aggregation_id : String?
  nest_expansion : Array[PreparedNestExpansionNode]?
  vector_expansion : Array[PreparedVectorExpansionNode]?
  payload : Payload
  inputs : Array[String]
  input_targets : Array[@pipeline.Target]
  output_schema : @schema.Schema?
  output_carrier : @carrier.Carrier
  managed_operation : CheckedManagedOperation
  source : @decode.Cursor
}

///|
/// Retain checked payloads rather than reinterpreting source JSON. These are
/// not a second semantic IR, and must not be passed to an execution engine.
pub enum Payload {
  Infer(@infer.CheckedInfer)
  Serialize(@pipeline.CheckedSerialization)
  Values(@values.CheckedValues)
  TimeSeriesValue(@series.CheckedSeries)
  CalendarValue(@calendar.CheckedCalendar)
  RowWindow(@window.CheckedWindow)
  Derive(@relation.CheckedOperation)
  Where(@relation.CheckedOperation)
  Select(@relation.CheckedOperation)
  Limit(@relation.CheckedOperation)
  TopK(@relation.CheckedOperation)
  TopKBy(@relation.CheckedOperation)
  Pivot(@relation.CheckedOperation)
  Unnest(@relation.CheckedOperation)
  Unpivot(@relation.CheckedOperation)
  Distinct(@relation.CheckedOperation)
  Dedupe(@relation.CheckedOperation)
  Sort(@relation.CheckedOperation)
  CountGroup(@relation.CheckedOperation)
  WindowGroup(@relation.CheckedOperation)
  Lag(@relation.CheckedOperation)
  Watermark(@relation.CheckedOperation)
  Analytic(@relation.CheckedOperation)
  AssertRows(@relation.CheckedOperation)
  JsonPick(@relation.CheckedOperation)
  InnerJoin(@join.CheckedJoin)
  IntervalJoinRows(@join.CheckedIntervalJoin)
  AsOfJoinRows(@asof.CheckedAsOf)
  SequenceRows(@relation.CheckedSequence)
  CrossJoinRows(@join.CheckedCrossJoin)
  AppendRows(@append.CheckedAppend)
  SetRows(@set.CheckedSet)
  NestRows(@nest.CheckedNest)
  GraphMatchRows(@graph.CheckedMatch)
  GraphBoundsRows(@graph.CheckedGraphBounds)
  GraphDegreeRows(@graph.CheckedDegree)
  GraphEqualityRows(@graph.CheckedGraphEquality)
  GraphNormalizeValue(@graph.CheckedNormalize)
  GraphDeltaValue(@graph.CheckedDelta)
  GraphUnionValue(@graph.CheckedUnion)
  GraphMeanValue(@graph.CheckedMean)
  GraphSubtractionValue(@graph.CheckedSubtraction)
  GraphComponentsRows(@graph.CheckedComponents)
  GraphSubgraphValue(@graph.CheckedSubgraph)
  GraphTraverseRows(@graph.CheckedTraverse)
  GraphConstructionValue(@graph.CheckedGraphConstruction)
  VectorValue(@vector.CheckedVector)
  NearestValue(@vector.CheckedNearest)
  PoolValue(@vector.CheckedPool)
  RankingValue(@vector.CheckedRanking)
  EventValue(@event.CheckedEvent)
  CarrierProjection(@projection.CheckedProjection)
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_nodes : Int32
  max_references : Int32
  max_work : Int32
  max_identifier_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct Usage {
  nodes : Int32
  references : Int32
  work : Int32
  identifier_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  OperationNotImplemented
  InvalidCheckedWiring
  IdentifierCollision
}

///|
pub struct Issue {
  kind : IssueKind
  source : @decode.Cursor
}

///|
pub fn pipeline(value : Prepared) -> @pipeline.CheckedPipeline {
  value.owner
}

///|
pub fn usage(value : Prepared) -> Usage {
  value.usage
}

///|
pub fn node_count(value : Prepared) -> Int32 {
  value.nodes.length()
}

///|
pub fn node_at(value : Prepared, index : Int32) -> PreparedNode? {
  value.nodes.get(index)
}

///|
pub fn node_id(value : PreparedNode) -> String {
  value.id
}

///|
/// Canonical keyed-distinct prefix, reserved by the same collision allocator.
pub fn projection_node_id(value : PreparedNode) -> String? {
  value.projection_id
}

///|
pub fn order_node_id(value : PreparedNode) -> String? {
  value.order_id
}

///|
pub fn payload(value : PreparedNode) -> Payload {
  value.payload
}

///|
pub fn source(value : PreparedNode) -> @decode.Cursor {
  value.source
}

///|
pub fn input_ids(value : PreparedNode) -> Array[String] {
  value.inputs.copy()
}

///|
pub fn input_id(value : Prepared, index : Int32) -> String? {
  value.input_ids.get(index)
}

///|
pub fn operation(value : PreparedNode) -> String {
  match value.payload {
    Infer(_) => "MODEL.infer"
    Serialize(_) => "Content.serialize"
    Values(_) => "REL.values"
    TimeSeriesValue(_) => "TEA.time_series"
    CalendarValue(value) =>
      if @calendar_options.operation(@calendar.options(value)) ==
        @calendar_options.Series {
        "TEA.calendar.series"
      } else {
        "TEA.calendar.bucket"
      }
    RowWindow(value) =>
      match
        (
          @carrier.kind(@window.output(value)),
          @window.kind(@window.options(value)),
        ) {
        (@carrier.EventsKind, @window.Fixed) => "TEA.window.fixed_label"
        (@carrier.EventsKind, @window.Sliding) => "TEA.window.sliding_assign"
        (_, @window.Fixed) => "REL.window.fixed"
        (_, @window.Sliding) => "REL.window.sliding"
      }
    Derive(_) => "REL.derive"
    Where(_) => "REL.where"
    Select(_) => "REL.select"
    Limit(_) => "REL.limit"
    TopK(_) => "REL.topk"
    TopKBy(_) => "REL.topk_partitioned"
    Pivot(_) => "REL.pivot"
    Unnest(_) => "REL.unnest"
    Unpivot(_) => "REL.unpivot"
    Distinct(_) => "REL.distinct"
    Dedupe(_) => "REL.dedupeRows"
    Sort(_) => "REL.orderByStable"
    CountGroup(_) => "REL.groupBy"
    WindowGroup(_) => "REL.window.project"
    Lag(_) => "REL.window.lag"
    Watermark(_) => "REL.watermark"
    Analytic(_) => "REL.analytic"
    AssertRows(op) =>
      match @relation.row_operation(op) {
        Some(@relation.AssertWhere) => "REL.assert_all"
        Some(@relation.AssertUnique(_)) => "REL.assert_unique"
        _ => "REL.assert_all"
      }
    JsonPick(_) => "REL.json.pick"
    InnerJoin(_) => "REL.join"
    IntervalJoinRows(_) => "TEA.join.interval"
    AsOfJoinRows(_) => "TEA.join.asof"
    SequenceRows(_) => "TEA.sequence.match"
    CrossJoinRows(_) => "REL.cross_join"
    AppendRows(_) => "REL.unionAll"
    // Nest lowers to a registered multi-node expansion whose final node is a
    // projection. There is no REL.nest operation in the AoA registry.
    NestRows(_) => "REL.select"
    GraphMatchRows(value) =>
      match @graph.match_entity(value) {
        @graph.Nodes => "SGA.match_nodes"
        @graph.Edges => "SGA.match_edges"
      }
    GraphBoundsRows(_) => "SGA.bounds_check"
    GraphDegreeRows(_) => "SGA.degree_metrics"
    GraphEqualityRows(_) => "SGA.equal"
    GraphNormalizeValue(_) => "SGA.normalize"
    GraphUnionValue(value) =>
      if @graph.union_is_graft(value) {
        "SGA.graft"
      } else {
        "SGA.union_structural"
      }
    GraphMeanValue(_) => "SGA.mean_structural"
    GraphSubtractionValue(_) => "SGA.diff_structural"
    GraphDeltaValue(value) =>
      match @graph.delta_operation(value) {
        Difference => "SGA.diff"
        Application(_) => "SGA.apply_delta"
      }
    GraphComponentsRows(_) => "SGA.components"
    GraphSubgraphValue(_) => "SGA.subgraph"
    GraphTraverseRows(checked) => graph_traverse_operation(checked)
    GraphConstructionValue(_) => "BRIDGE.rows.to_graph"
    VectorValue(value) =>
      match @vector.operation(value) {
        @vector.ToVectors => "BRIDGE.rows.to_vectors"
        @vector.NormalizeVectors => "VEC.normalize_l2"
        @vector.ScoreVectors => "VEC.score_sort"
      }
    NearestValue(_) => "VEC.knn_join"
    PoolValue(_) => "VEC.pool"
    RankingValue(_) => "VEC.merge_rankings"
    EventValue(value) =>
      match @event.options(value) {
        @event.ToEvents => "BRIDGE.rows.to_events"
        @event.Watermark(_, _) => "TEA.watermark.label"
        @event.Dedupe(_) => "TEA.dedupe"
        @event.Session(_) => "TEA.window.session_assign"
      }
    CarrierProjection(value) =>
      match @projection.operation(value) {
        @projection.Events => "BRIDGE.events.to_rows"
        @projection.Vectors => "BRIDGE.vectors.to_rows"
        @projection.NodeRows => "BRIDGE.graph.to_node_rows"
        @projection.EdgeRows => "BRIDGE.graph.to_edge_rows"
      }
    SetRows(checked) =>
      match @set.operation(checked) {
        @set.Except => "REL.except_rows"
        @set.Intersect => "REL.intersect_rows"
      }
  }
}

///|
fn classify(op : @pipeline.CheckedOperation) -> Payload? {
  match op {
    // Retain the checked barrier. It has no pure AoA Compute encoding.
    Serialize(value) => Some(Serialize(value))
    Infer(value) => Some(Infer(value))
    Values(v) => Some(Values(v))
    TimeSeries(v) => Some(TimeSeriesValue(v))
    Window(value) => Some(RowWindow(value))
    Unary(v) =>
      match @relation.operation(v) {
        Derive => Some(Derive(v))
        Filter => Some(Where(v))
        Select | Rename | Drop => Some(Select(v))
        Take => Some(Limit(v))
        TopK => Some(TopK(v))
        TopKBy => Some(TopKBy(v))
        Pivot => Some(Pivot(v))
        Unnest => Some(Unnest(v))
        Unpivot => Some(Unpivot(v))
        Distinct => Some(Distinct(v))
        DedupeRows => Some(Dedupe(v))
        Sort => Some(Sort(v))
        Group => Some(CountGroup(v))
        AssertRows => Some(AssertRows(v))
        JsonPick => Some(JsonPick(v))
        Lag => Some(Lag(v))
        WatermarkRows => Some(Watermark(v))
        Analytic => Some(Analytic(v))
      }
    Join(checked~, ..) => Some(InnerJoin(checked))
    CrossJoin(checked~, ..) => Some(CrossJoinRows(checked))
    Append(checked~, ..) => Some(AppendRows(checked))
    Set(checked~, ..) => Some(SetRows(checked))
    WindowGroup(v) => Some(WindowGroup(v))
    Nest(checked~, ..) => Some(NestRows(checked))
    IntervalJoin(checked~, ..) => Some(IntervalJoinRows(checked))
    AsOfJoin(checked~, ..) => Some(AsOfJoinRows(checked))
    Sequence(value) => Some(SequenceRows(value))
    Calendar(value) => Some(CalendarValue(value))
    Projection(value) => Some(CarrierProjection(value))
    GraphMatch(value) => Some(GraphMatchRows(value))
    GraphBounds(value) => Some(GraphBoundsRows(value))
    GraphDegree(value) => Some(GraphDegreeRows(value))
    GraphEquality(checked~, ..) => Some(GraphEqualityRows(checked))
    GraphNormalize(value) => Some(GraphNormalizeValue(value))
    GraphDelta(checked~, ..) => Some(GraphDeltaValue(checked))
    GraphUnion(checked~, ..) => Some(GraphUnionValue(checked))
    GraphMean(checked~, ..) => Some(GraphMeanValue(checked))
    GraphSubtraction(checked~, ..) => Some(GraphSubtractionValue(checked))
    GraphComponents(value) => Some(GraphComponentsRows(value))
    Subgraph(checked~, ..) => Some(GraphSubgraphValue(checked))
    Traverse(checked~, ..) => Some(GraphTraverseRows(checked))
    Pool(value) => Some(PoolValue(value))
    Nearest(checked~, ..) => Some(NearestValue(checked))
    Ranking(value) => Some(RankingValue(value))
    GraphConstruction(checked~, ..) => Some(GraphConstructionValue(checked))
    TextRank(..) => None
    Vector(value) => Some(VectorValue(value))
    Event(value) =>
      match @event.options(value) {
        @event.ToEvents
        | @event.Watermark(_, _)
        | @event.Dedupe(_)
        | @event.Session(_) => Some(EventValue(value))
      }
  }
}

///|
pub fn prepare(
  checked : @pipeline.CheckedPipeline,
  limits : Limits,
) -> Result[Prepared, Issue] {
  let root = @pipeline.source(checked)
  if limits.max_nodes < 0 ||
    limits.max_references < 0 ||
    limits.max_work < 0 ||
    limits.max_identifier_bytes < 0 {
    return Err({ kind: InvalidLimits, source: root, })
  }
  let count = @pipeline.step_count(checked)
  let inputs = @pipeline.input_count(checked)
  if count > limits.max_nodes || inputs > limits.max_nodes - count {
    return Err({ kind: BudgetExceeded, source: root, })
  }
  let nodes : Array[PreparedNode] = []
  let serialization_steps = []
  let input_ids : Array[String] = []
  let input_schemas : Array[@schema.Schema?] = []
  let input_carriers : Array[@carrier.Carrier] = []
  let used : Map[String, Bool] = Map([])
  let mut work = 0
  let mut references = 0
  let mut bytes = 0
  let mut expansions = 0
  for i = 0; i < inputs; i = i + 1 {
    if work >= limits.max_work {
      return Err({ kind: BudgetExceeded, source: root, })
    }
    work += 1
    let id = "input_" + i.to_string()
    if id.length() > limits.max_identifier_bytes - bytes {
      return Err({ kind: BudgetExceeded, source: root, })
    }
    bytes += id.length() // Generated identifiers are ASCII, on every target.
    used[id] = true
    input_ids.push(id)
    guard @pipeline.carrier_at(checked, @pipeline.Input(i)) is Some(carrier) else {
      return Err({ kind: InvalidCheckedWiring, source: root, })
    }
    input_carriers.push(carrier)
    let schema = @pipeline.schema_at(checked, @pipeline.Input(i))
    if @carrier.kind(carrier) == @carrier.RelationKind && schema is None {
      return Err({ kind: InvalidCheckedWiring, source: root, })
    }
    input_schemas.push(schema)
  }
  for i = 0; i < count; i = i + 1 {
    if work >= limits.max_work {
      return Err({ kind: BudgetExceeded, source: root, })
    }
    work += 1
    guard @pipeline.step_at(checked, i) is Some(step) else {
      return Err({ kind: InvalidCheckedWiring, source: root, })
    }
    guard classify(step.operation) is Some(payload) else {
      return Err({ kind: OperationNotImplemented, source: step.source, })
    }
    guard @pipeline.carrier_at(checked, @pipeline.Step(i))
      is Some(output_carrier) else {
      return Err({ kind: InvalidCheckedWiring, source: step.source, })
    }
    let output_schema = @pipeline.step_schema(step)
    if @carrier.kind(output_carrier) == @carrier.RelationKind &&
      output_schema is None {
      return Err({ kind: InvalidCheckedWiring, source: step.source, })
    }
    let (preferred, arity) = match payload {
      Infer(_) => ("infer", 1)
      Serialize(_) => ("serialize", 1)
      Values(_) => ("values", 0)
      TimeSeriesValue(_) => ("time_series", 0)
      CalendarValue(value) =>
        if @calendar_options.operation(@calendar.options(value)) ==
          @calendar_options.Series {
          ("calendar_series", 0)
        } else {
          ("calendar_bucket", 1)
        }
      RowWindow(_) => ("window", 1)
      Derive(_) => ("derive", 1)
      Where(_) => ("where", 1)
      Select(_) => ("select", 1)
      Limit(_) => ("limit", 1)
      TopK(_) => ("top_k", 1)
      TopKBy(_) => ("top_k_by", 1)
      Pivot(_) => ("pivot", 1)
      Unnest(_) => ("unnest", 1)
      Unpivot(_) => ("unpivot", 1)
      Distinct(_) => ("distinct", 1)
      Dedupe(_) => ("dedupe", 1)
      Sort(_) => ("sort", 1)
      CountGroup(_) => ("group", 1)
      WindowGroup(_) => ("window_group", 1)
      Lag(_) => ("lag", 1)
      Watermark(_) => ("watermark", 1)
      Analytic(_) => ("analytic", 1)
      AssertRows(_) => ("assert", 1)
      JsonPick(_) => ("json_pick", 1)
      InnerJoin(_) => ("join", 2)
      IntervalJoinRows(_) => ("interval_join", 2)
      AsOfJoinRows(_) => ("asof_join", 2)
      SequenceRows(_) => ("sequence", 1)
      CrossJoinRows(_) => ("cross_join", 2)
      AppendRows(_) => ("append", 2)
      NestRows(_) => ("nest", 2)
      GraphMatchRows(value) =>
        (
          match @graph.match_entity(value) {
            @graph.Nodes => "match_nodes"
            @graph.Edges => "match_edges"
          },
          1,
        )
      GraphBoundsRows(_) => ("graph_bounds", 1)
      GraphDegreeRows(_) => ("degree", 1)
      GraphEqualityRows(_) => ("graphs_equal", 2)
      GraphUnionValue(value) =>
        (
          if @graph.union_is_graft(value) {
            "graft_graph"
          } else {
            "union_graphs"
          },
          @graph.union_input_count(value),
        )
      GraphMeanValue(value) =>
        (
          "mean_graphs",
          @graph.mean_sample_count(@graph.checked_mean_options(value)),
        )
      GraphSubtractionValue(_) => ("subtract_graphs", 2)
      GraphNormalizeValue(_) => ("normalize_graph", 1)
      GraphDeltaValue(value) =>
        (
          if @graph.delta_operation(value) is Difference {
            "graph_diff"
          } else {
            "apply_graph_delta"
          },
          2,
        )
      GraphComponentsRows(_) => ("components", 1)
      GraphSubgraphValue(checked) =>
        (
          "subgraph",
          if @graph.selector_form(@graph.subgraph_nodes(checked))
            is @graph.RelationIds(..) {
            2
          } else {
            1
          },
        )
      GraphTraverseRows(checked) =>
        (
          if @graph.traverse_is_reach(checked) {
            "reach"
          } else if @graph.traverse_shortest(checked) is Some(_) {
            "shortest_path"
          } else {
            "traverse"
          },
          1 +
          (if @graph.selector_form(@graph.traverse_start(checked))
            is @graph.RelationIds(..) {
            1
          } else {
            0
          }) +
          (if @graph.traverse_shortest(checked).map(@graph.shortest_targets)
            is Some(target) &&
            @graph.selector_form(target) is @graph.RelationIds(..) {
            1
          } else {
            0
          }),
        )
      GraphConstructionValue(checked) =>
        (
          "graph",
          @graph.construction_node_count(checked) +
          @graph.construction_edge_count(checked),
        )
      VectorValue(value) =>
        (
          match @vector.operation(value) {
            @vector.ToVectors => "to_vectors"
            @vector.NormalizeVectors => "normalize_vectors"
            @vector.ScoreVectors => "score_vectors"
          },
          1,
        )
      NearestValue(_) => ("nearest", 2)
      PoolValue(_) => ("pool_vectors", 1)
      RankingValue(value) =>
        ("merge_rankings", @vector.merged_ranking_input_count(value))
      EventValue(value) =>
        (
          match @event.options(value) {
            @event.ToEvents => "to_events"
            @event.Watermark(_, _) => "watermark_events"
            @event.Dedupe(_) => "dedupe_events"
            @event.Session(_) => "session"
          },
          1,
        )
      CarrierProjection(value) =>
        (
          match @projection.operation(value) {
            @projection.Events => "events"
            @projection.Vectors => "vectors"
            @projection.NodeRows => "node_rows"
            @projection.EdgeRows => "edge_rows"
          },
          1,
        )
      SetRows(checked) =>
        (
          match @set.operation(checked) {
            @set.Except => "except"
            @set.Intersect => "intersect"
          },
          2,
        )
    }
    let id = preferred + "_" + i.to_string()
    let nest_expansion = match payload {
      NestRows(nest) => Some(prepare_source_nest_expansion(checked, i, nest))
      _ => None
    }
    let vector_expansion = match payload {
      NearestValue(nearest) => Some(prepare_nearest_expansion(nearest))
      PoolValue(pool) => Some(prepare_pool_expansion(pool))
      _ => None
    }
    if nest_expansion is Some(expansion) {
      let expanded_nodes = expansion.length()
      let expanded_references = nest_expansion_reference_count(expansion)
      let added_nodes = expanded_nodes - 1
      let added_references = expanded_references - arity
      if added_nodes > limits.max_nodes - count - inputs - expansions ||
        added_references > limits.max_references - references ||
        added_nodes > limits.max_work - work ||
        added_references > limits.max_work - work - added_nodes {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      for expansion_node in expansion {
        if expansion_node.source_node {
          continue
        }
        let generated = nest_generated_role_id(i, expansion_node.role)
        if used.contains(generated) || generated == id {
          return Err({ kind: IdentifierCollision, source: step.source, })
        }
        if generated.length() > limits.max_identifier_bytes - bytes {
          return Err({ kind: BudgetExceeded, source: step.source, })
        }
        bytes += generated.length()
        used[generated] = true
      }
      expansions += added_nodes
      references += added_references
      work += added_nodes + added_references
    }
    if vector_expansion is Some(expansion) {
      let expanded_nodes = expansion.length()
      let expanded_references = vector_expansion_reference_count(expansion)
      let added_nodes = expanded_nodes - 1
      let added_references = expanded_references - arity
      if added_nodes > limits.max_nodes - count - inputs - expansions ||
        added_references > limits.max_references - references ||
        added_nodes > limits.max_work - work ||
        added_references > limits.max_work - work - added_nodes {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      for expansion_node in expansion {
        if expansion_node.source_node {
          continue
        }
        let generated = vector_generated_role_id(i, expansion_node.role)
        if used.contains(generated) || generated == id {
          return Err({ kind: IdentifierCollision, source: step.source, })
        }
        if generated.length() > limits.max_identifier_bytes - bytes {
          return Err({ kind: BudgetExceeded, source: step.source, })
        }
        bytes += generated.length()
        used[generated] = true
      }
      expansions += added_nodes
      references += added_references
      work += added_nodes + added_references
    }
    let projection_id = match payload {
      Infer(_) | Serialize(_) => None
      InnerJoin(_) => {
        if expansions >= limits.max_nodes - count - inputs ||
          references >= limits.max_references ||
          work >= limits.max_work {
          return Err({ kind: BudgetExceeded, source: step.source, })
        }
        let prefix = "join_raw_" + i.to_string()
        if used.contains(prefix) || prefix == id {
          return Err({ kind: IdentifierCollision, source: step.source, })
        }
        if prefix.length() > limits.max_identifier_bytes - bytes {
          return Err({ kind: BudgetExceeded, source: step.source, })
        }
        bytes += prefix.length()
        expansions += 1
        references += 1
        work += 1
        used[prefix] = true
        Some(prefix)
      }
      IntervalJoinRows(_) => None
      AsOfJoinRows(_) => None
      SequenceRows(_) => None
      Distinct(op) => {
        let width = @schema.field_count(@relation.output_schema(op))
        if width > limits.max_work - work {
          return Err({ kind: BudgetExceeded, source: step.source, })
        }
        work += width
        if @relation.projection(op).is_empty() {
          None
        } else {
          if expansions >= limits.max_nodes - count - inputs ||
            references >= limits.max_references ||
            work >= limits.max_work {
            return Err({ kind: BudgetExceeded, source: step.source, })
          }
          let prefix = "select_" + i.to_string()
          if used.contains(prefix) || prefix == id {
            return Err({ kind: IdentifierCollision, source: step.source, })
          }
          if prefix.length() > limits.max_identifier_bytes - bytes {
            return Err({ kind: BudgetExceeded, source: step.source, })
          }
          bytes += prefix.length()
          expansions += 1
          references += 1
          work += 1
          used[prefix] = true
          Some(prefix)
        }
      }
      Values(_)
      | TimeSeriesValue(_)
      | CalendarValue(_)
      | RowWindow(_)
      | Derive(_)
      | Where(_)
      | Select(_)
      | Limit(_)
      | TopK(_)
      | TopKBy(_)
      | Pivot(_)
      | Unnest(_)
      | Unpivot(_)
      | Dedupe(_)
      | Sort(_)
      | CountGroup(_)
      | WindowGroup(_)
      | Lag(_)
      | Watermark(_)
      | Analytic(_) => None
      AssertRows(_) => None
      JsonPick(_) => None
      AppendRows(_) => None
      SetRows(_) => None
      CrossJoinRows(_) => None
      NestRows(_) => None
      GraphMatchRows(_) => None
      GraphBoundsRows(_)
      | GraphDegreeRows(_)
      | GraphEqualityRows(_)
      | GraphComponentsRows(_) => None
      GraphSubgraphValue(_) => None
      GraphNormalizeValue(_) => None
      GraphDeltaValue(_) => None
      GraphUnionValue(_) => None
      GraphMeanValue(_) => None
      GraphSubtractionValue(_) => None
      GraphTraverseRows(_) => None
      GraphConstructionValue(_) => None
      VectorValue(_) => None
      NearestValue(_) => None
      PoolValue(_) => None
      RankingValue(_) => None
      EventValue(_) => None
      CarrierProjection(_) => None
    }
    let order_id = if payload is Limit(_) &&
      take_completion(checked, i) is Some(_) {
      if expansions >= limits.max_nodes - count - inputs ||
        references >= limits.max_references ||
        work >= limits.max_work {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      let prefix = "sort_" + i.to_string()
      if used.contains(prefix) || prefix == id {
        return Err({ kind: IdentifierCollision, source: step.source, })
      }
      if prefix.length() > limits.max_identifier_bytes - bytes {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      bytes += prefix.length()
      expansions += 1
      references += 1
      work += 1
      used[prefix] = true
      Some(prefix)
    } else {
      None
    }
    if used.contains(id) {
      return Err({ kind: IdentifierCollision, source: step.source, })
    }
    let aggregation_id = if payload is CountGroup(_) {
      if expansions >= limits.max_nodes - count - inputs ||
        references >= limits.max_references ||
        work >= limits.max_work {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      let prefix = "aggregate_" + i.to_string()
      if used.contains(prefix) || prefix == id {
        return Err({ kind: IdentifierCollision, source: step.source, })
      }
      if prefix.length() > limits.max_identifier_bytes - bytes {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      bytes += prefix.length()
      expansions += 1
      references += 1
      work += 1
      used[prefix] = true
      Some(prefix)
    } else {
      None
    }
    if id.length() > limits.max_identifier_bytes - bytes {
      return Err({ kind: BudgetExceeded, source: step.source, })
    }
    bytes += id.length()
    let refs : Array[String] = []
    let input_targets : Array[@pipeline.Target] = []
    let mut relation_ports = @carrier.kind(output_carrier) ==
      @carrier.RelationKind
    let occurrences = @pipeline.input_occurrence_count(step)
    if occurrences != arity {
      return Err({ kind: InvalidCheckedWiring, source: step.source, })
    }
    for j = 0; j < occurrences; j = j + 1 {
      if work >= limits.max_work || references >= limits.max_references {
        return Err({ kind: BudgetExceeded, source: step.source, })
      }
      work += 1
      references += 1
      guard @pipeline.input_occurrence_at(step, j) is Some(occurrence) else {
        return Err({ kind: InvalidCheckedWiring, source: step.source, })
      }
      guard @pipeline.carrier_at(checked, occurrence.target)
        is Some(input_carrier) else {
        return Err({ kind: InvalidCheckedWiring, source: step.source, })
      }
      relation_ports = relation_ports &&
        @carrier.kind(input_carrier) == @carrier.RelationKind
      let resolved = match occurrence.target {
        Input(index) => input_ids.get(index)
        Step(index) => nodes.get(index).map(node => node.id)
      }
      guard resolved is Some(ref_) else {
        return Err({ kind: InvalidCheckedWiring, source: step.source, })
      }
      refs.push(ref_)
      input_targets.push(occurrence.target)
    }
    used[id] = true
    if payload is Serialize(_) {
      serialization_steps.push(i)
    }
    nodes.push({
      id,
      projection_id,
      order_id,
      aggregation_id,
      nest_expansion,
      vector_expansion,
      payload,
      inputs: refs,
      input_targets,
      output_schema,
      output_carrier,
      managed_operation: checked_managed_operation(
        payload, occurrences, relation_ports,
      ),
      source: step.source,
    })
  }
  Ok({
    owner: checked,
    nodes,
    serialization_steps,
    input_ids,
    input_schemas,
    input_carriers,
    usage: {
      nodes: count + inputs + expansions,
      references,
      work,
      identifier_bytes: bytes,
    },
  })
}
