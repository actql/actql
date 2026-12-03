///|
struct TraversalHop {
  direction : Direction
  types : Array[String]?
  edge_predicate : CheckedPredicate?
  node_predicate : CheckedPredicate?
  edge_fields : @carrier.Knowledge
  node_fields : @carrier.Knowledge
  edge_property_positions : Array[Array[Int32]]
  node_property_positions : Array[Array[Int32]]
}

///|
#derive(Eq, Debug)
pub(all) enum GraphPathMode {
  Walk
  Trail
  Acyclic
}

///|
#derive(Eq, Debug)
pub(all) enum TraverseObligation {
  AdmitTraversalGraph
  RespectTraversalHopBounds
  FilterTraversalLabels
  EnumerateGraphPaths
  DeduplicateExactPaths
  MinimumEligibleNodeDepth
  CanonicalTraversalOrder
  EnforceTraversalOutputGuard
  BindTraversalOutputGuard(String)
  ResolveTraversalResources
  ResolveGraphTraversalProfile
  ShortestRequirement(ShortestObligation)
}

///|
struct CheckedTraverse {
  input : @carrier.Carrier
  source : @decode.Cursor
  start : CheckedSelector
  patterned : Bool
  minimum : Double
  maximum : Double
  hops : Array[TraversalHop]
  emit : PathOutput
  endpoint_properties : TraversalEndpointProperties?
  guard_rows : Count?
  output : @carrier.Carrier
  usage : PredicateUsage
  path_mode : GraphPathMode
  reachable : Bool
  shortest : CheckedShortest?
}

///|
fn traversal_direction(c : @decode.Cursor) -> Direction raise Stop {
  match decoded(@decode.text(c)) {
    "in" => Incoming
    "out" => Outgoing
    "both" => Both
    _ => fail(c, InvalidBody)
  }
}

///|
fn traversal_types(
  b : Budget,
  at : @decode.Cursor?,
) -> Array[String]? raise Stop {
  guard at is Some(at) else { return None }
  let xs = match @decode.view(at) {
    ArrayValue(xs) => xs
    _ => fail(at, InvalidBody)
  }
  spend(b, at, xs.length())
  let types = []
  for x in xs {
    let s = decoded(@decode.text(x))
    if s.is_empty() || @canonical.normalize_nfc_lf(s) != Ok(s) {
      fail(x, InvalidName(s))
    }
    types.push(s)
  }
  Some(types)
}

///|
fn traversal_bound(at : @decode.Cursor, minimum : Double) -> Double raise Stop {
  let n = decoded(@decode.finite_number(at))
  if n < minimum || @scalar.read_integer_number(n) is None {
    fail(at, InvalidCount)
  }
  n
}

///|
pub fn check_traverse(
  source : @decode.Cursor,
  input : @carrier.Carrier,
  selector_relation : @carrier.Carrier?,
  parameters : @parameter.Declarations?,
  limits : PredicateLimits,
) -> Result[CheckedTraverse, MatchIssue] {
  check_traversal_profile(
    source, input, selector_relation, parameters, limits, false,
  )
}

///|
/// Reach shares traversal semantics without accepting authored traversal options.
pub fn check_reach(
  source : @decode.Cursor,
  input : @carrier.Carrier,
  selector_relation : @carrier.Carrier?,
  parameters : @parameter.Declarations?,
  limits : PredicateLimits,
) -> Result[CheckedTraverse, MatchIssue] {
  check_traversal_profile(
    source, input, selector_relation, parameters, limits, true,
  )
}

///|
fn check_traversal_profile(
  source : @decode.Cursor,
  input : @carrier.Carrier,
  selector_relation : @carrier.Carrier?,
  parameters : @parameter.Declarations?,
  limits : PredicateLimits,
  reachable : Bool,
) -> Result[CheckedTraverse, MatchIssue] {
  try {
    if limits.max_work < 0 ||
      limits.max_nodes < 0 ||
      limits.max_depth < 0 ||
      limits.max_text_bytes < 0 ||
      limits.max_tokens < 0 {
      fail(source, InvalidLimits)
    }
    let b : Budget = {
      limits: {
        max_work: limits.max_work,
        max_nodes: limits.max_nodes,
        max_depth: limits.max_depth,
        max_text_bytes: limits.max_text_bytes,
      },
      work: limits.max_work,
      nodes: limits.max_nodes,
      text: limits.max_text_bytes,
    }
    scan(b, source)
    guard input is @carrier.GraphValue(graph) else {
      if @carrier.kind(input) != @carrier.GraphKind {
        fail(source, WrongCarrier(@carrier.kind(input)))
      }
      fail(source, IncompleteGraph)
    }
    let root = decoded(
      @decode.closed_object(
        source,
        if reachable {
          ["start", "direction", "max_depth"]
        } else {
          [
            "start", "hops", "direction", "edge_types", "min_hops", "max_hops", "emit",
            "max_output_rows", "path_mode", "edge_where", "node_where", "endpoint_properties",
          ]
        },
      ),
    )
    let path_mode = if reachable {
      // Removing cycles preserves every minimum eligible depth while reusing
      // the finite path owner. This is not an authored path-mode restriction.
      Acyclic
    } else {
      // A current path mode cannot be interpreted as a historical simple path.
      guard @decode.lookup(root, "path_mode") is Some(at) else {
        fail(source, UnsupportedGraphProfile)
      }
      match decoded(@decode.text(at)) {
        "walk" => Walk
        "trail" => Trail
        "acyclic" => Acyclic
        _ => fail(at, InvalidBody)
      }
    }
    let at = decoded(@decode.required(root, "start"))
    let start_limits = {
      ..limits,
      max_work: b.work,
      max_nodes: b.nodes,
      max_text_bytes: b.text,
    }
    let selection = if reachable {
      check_reach_selector(
        at, input, selector_relation, parameters, start_limits,
      )
    } else {
      check_selector(at, input, selector_relation, parameters, start_limits)
    }
    let start = match selection {
      Ok(s) => s
      Err(e) => raise MatchStop(e)
    }
    b.work -= start.usage.work
    b.nodes -= start.usage.nodes
    b.text -= start.usage.text_bytes
    let at = if reachable {
      source
    } else {
      decoded(@decode.required(root, "emit"))
    }
    let emit = if reachable {
      TraversedNodes
    } else {
      match decoded(@decode.text(at)) {
        "nodes" => TraversedNodes
        "paths" => TraversedPaths
        _ => fail(at, InvalidBody)
      }
    }
    let hops = []
    let mut predicate_tokens = start.usage.tokens
    let patterned = @decode.lookup(root, "hops") is Some(_)
    let (minimum, maximum) = match @decode.lookup(root, "hops") {
      Some(at) => {
        for
          key in [
            "direction", "edge_types", "min_hops", "max_hops", "edge_where", "node_where",
          ] {
          if @decode.lookup(root, key) is Some(c) {
            fail(c, InvalidBody)
          }
        }
        let xs = match @decode.view(at) {
          ArrayValue(xs) => xs
          _ => fail(at, InvalidBody)
        }
        if xs.is_empty() {
          fail(at, InvalidBody)
        }
        spend(b, at, xs.length())
        for hop in xs {
          let o = decoded(
            @decode.closed_object(hop, [
              "direction", "edge_types", "edge_where", "node_where",
            ]),
          )
          let direction = traversal_direction(
            decoded(@decode.required(o, "direction")),
          )
          let types = traversal_types(b, @decode.lookup(o, "edge_types"))
          let (checked, tokens) = match
            check_traversal_hop_predicates(
              graph,
              hop,
              direction,
              types,
              @decode.lookup(o, "edge_where"),
              @decode.lookup(o, "node_where"),
              parameters,
              limits.max_tokens - predicate_tokens,
              b,
            ) {
            Ok(value) => value
            Err(issue) => raise MatchStop(issue)
          }
          predicate_tokens += tokens
          hops.push(checked)
        }
        (xs.length().to_double(), xs.length().to_double())
      }
      None => {
        let direction = traversal_direction(
          decoded(@decode.required(root, "direction")),
        )
        let minimum = if reachable {
          0.0
        } else {
          traversal_bound(decoded(@decode.required(root, "min_hops")), 0.0)
        }
        let maximum = traversal_bound(
          decoded(
            @decode.required(
              root,
              if reachable {
                "max_depth"
              } else {
                "max_hops"
              },
            ),
          ),
          1.0,
        )
        if minimum > maximum {
          fail(source, InvalidCount)
        }
        let types = traversal_types(b, @decode.lookup(root, "edge_types"))
        spend(b, source, 1)
        let (checked, tokens) = match
          check_traversal_hop_predicates(
            graph,
            source,
            direction,
            types,
            @decode.lookup(root, "edge_where"),
            @decode.lookup(root, "node_where"),
            parameters,
            limits.max_tokens - predicate_tokens,
            b,
          ) {
          Ok(value) => value
          Err(issue) => raise MatchStop(issue)
        }
        predicate_tokens += tokens
        hops.push(checked)
        (minimum, maximum)
      }
    }
    let guard_rows = match @decode.lookup(root, "max_output_rows") {
      None => None
      Some(at) => {
        let params : Map[String, @contract.Contract] = Map([])
        if parameters is Some(ds) {
          spend(b, at, @parameter.declaration_count(ds))
          for i in 0..<@parameter.declaration_count(ds) {
            let d = @parameter.declaration_at(ds, i).unwrap()
            charge(b, at, d.name)
            params[d.name] = d.parameter_type.contract
          }
        }
        Some(count(at, params))
      }
    }
    let endpoint_properties = match
      @decode.lookup(root, "endpoint_properties") {
      None => None
      Some(at) => {
        if !patterned || hops.length() != 1 || emit != TraversedPaths {
          fail(at, InvalidBody)
        }
        Some(traversal_endpoint_properties(graph, at, hops[0], b))
      }
    }
    let output = match
      check_path_contract(
        emit,
        source,
        input,
        {
          ..b.limits,
          max_work: b.work,
          max_nodes: b.nodes,
          max_text_bytes: b.text,
        },
        endpoint_properties.map(set => set.properties).unwrap_or([]),
      ) {
      Ok(o) => o
      Err(e) => raise Stop(e)
    }
    b.work -= output.usage.work
    b.nodes -= output.usage.nodes
    b.text -= output.usage.text_bytes
    Ok({
      source,
      input,
      start,
      patterned,
      minimum,
      maximum,
      hops,
      emit,
      endpoint_properties,
      guard_rows,
      output: output.output,
      path_mode,
      reachable,
      shortest: None,
      usage: {
        work: limits.max_work - b.work,
        nodes: limits.max_nodes - b.nodes,
        text_bytes: limits.max_text_bytes - b.text,
        tokens: predicate_tokens,
      },
    })
  } catch {
    Stop(e) => Err(MatchStructure(e))
    MatchStop(e) => Err(e)
    _ => abort("unexpected traversal checker exception")
  }
}

///|
pub fn traverse_source(c : CheckedTraverse) -> @decode.Cursor {
  c.source
}

///|
/// Immutable authored profile; never infer Reach from a coincidental hop shape.
pub fn traverse_is_reach(c : CheckedTraverse) -> Bool {
  c.reachable
}

///|
/// Preserve the authored shortest profile while sharing the finite simple-path
/// representation. This projection does not discharge runtime obligations.
pub fn shortest_traversal(c : CheckedShortest) -> CheckedTraverse {
  let empty = @carrier.rows(
    [],
    field_set=Closed,
    max_fields=0,
    max_name_bytes=0,
  ).unwrap()
  {
    input: c.input,
    source: c.source,
    start: c.starts,
    patterned: false,
    minimum: 0.0,
    maximum: c.maximum_hops,
    hops: [
      {
        direction: c.direction,
        types: c.edge_types,
        edge_predicate: None,
        node_predicate: None,
        edge_fields: empty,
        node_fields: empty,
        edge_property_positions: [],
        node_property_positions: [],
      },
    ],
    emit: ShortestPaths,
    endpoint_properties: None,
    guard_rows: c.guard_rows,
    output: c.output,
    usage: c.usage,
    path_mode: Acyclic,
    reachable: false,
    shortest: Some(c),
  }
}

///|
pub fn traverse_shortest(c : CheckedTraverse) -> CheckedShortest? {
  c.shortest
}

///|
pub fn traverse_graph_path_mode(c : CheckedTraverse) -> GraphPathMode {
  c.path_mode
}

///|
pub fn traverse_start(c : CheckedTraverse) -> CheckedSelector {
  c.start
}

///|
pub fn traverse_patterned(c : CheckedTraverse) -> Bool {
  c.patterned
}

///|
pub fn traverse_bounds(c : CheckedTraverse) -> (Double, Double) {
  (c.minimum, c.maximum)
}

///|
pub fn traverse_hop_count(c : CheckedTraverse) -> Int32 {
  c.hops.length()
}

///|
pub fn traverse_hop_at(c : CheckedTraverse, i : Int32) -> TraversalHop? {
  c.hops.get(i)
}

///|
pub fn hop_direction(h : TraversalHop) -> Direction {
  h.direction
}

///|
pub fn hop_types(h : TraversalHop) -> Array[String]? {
  h.types.map(xs => xs.copy())
}

///|
pub fn hop_type_count(h : TraversalHop) -> Int32? {
  h.types.map(xs => xs.length())
}

///|
pub fn hop_type_at(h : TraversalHop, index : Int32) -> String? {
  match h.types {
    Some(types) => types.get(index)
    None => None
  }
}

///|
pub fn hop_edge_predicate(h : TraversalHop) -> CheckedPredicate? {
  h.edge_predicate
}

///|
pub fn hop_node_predicate(h : TraversalHop) -> CheckedPredicate? {
  h.node_predicate
}

///|
pub fn hop_edge_fields(h : TraversalHop) -> @carrier.Knowledge {
  h.edge_fields
}

///|
pub fn hop_node_fields(h : TraversalHop) -> @carrier.Knowledge {
  h.node_fields
}

///|
pub fn hop_edge_property_position(
  h : TraversalHop,
  definition : Int32,
  field : Int32,
) -> Int32? {
  h.edge_property_positions
  .get(definition)
  .bind(positions => positions.get(field))
}

///|
pub fn hop_node_property_position(
  h : TraversalHop,
  definition : Int32,
  field : Int32,
) -> Int32? {
  h.node_property_positions
  .get(definition)
  .bind(positions => positions.get(field))
}

///|
pub fn traverse_output(c : CheckedTraverse) -> @carrier.Carrier {
  c.output
}

///|
pub fn traverse_emission(c : CheckedTraverse) -> PathOutput {
  c.emit
}

///|
pub fn traverse_usage(c : CheckedTraverse) -> PredicateUsage {
  c.usage
}

///|
pub fn traverse_output_guard(c : CheckedTraverse) -> Count? {
  c.guard_rows
}

///|
pub fn traverse_pending(c : CheckedTraverse) -> Array[TraverseObligation] {
  let out = []
  traverse_pending_each(c, item => out.push(item))
  out
}

///|
// One bounded enumeration rule shared by copied and indexed reads.
fn traverse_pending_each(
  c : CheckedTraverse,
  emit : (TraverseObligation) -> Unit,
) -> Unit {
  if c.shortest is Some(shortest) {
    shortest_pending_each(shortest, item => emit(ShortestRequirement(item)))
    return
  }
  emit(AdmitTraversalGraph)
  emit(RespectTraversalHopBounds)
  emit(FilterTraversalLabels)
  emit(CanonicalTraversalOrder)
  emit(ResolveTraversalResources)
  emit(ResolveGraphTraversalProfile)
  emit(EnumerateGraphPaths)
  if c.emit == TraversedPaths {
    emit(DeduplicateExactPaths)
  } else {
    emit(MinimumEligibleNodeDepth)
  }
  if c.guard_rows is Some(bound) {
    emit(EnforceTraversalOutputGuard)
    if bound is Parameter(name) {
      emit(BindTraversalOutputGuard(name))
    }
  }
}

///|
/// O(1), independent of input data size; no obligation array is materialized.
pub fn traverse_pending_count(c : CheckedTraverse) -> Int32 {
  let mut count = 0
  traverse_pending_each(c, _ => count += 1)
  count
}

///|
/// O(1), without copying the obligation array; invalid indices return None.
pub fn traverse_pending_at(
  c : CheckedTraverse,
  index : Int32,
) -> TraverseObligation? {
  if index < 0 {
    return None
  }
  let mut count = 0
  let mut found = None
  traverse_pending_each(c, item => {
    if count == index {
      found = Some(item)
    }
    count += 1
  })
  found
}

///|
pub fn traverse_input(c : CheckedTraverse) -> @carrier.Carrier {
  c.input
}
