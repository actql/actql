///|
// Borrow complete checked record fields from the original carrier. Event
// payloads in a captured suffix have the same immutable field contracts; they are not converted to
// Relations or evidence. Their container/clock storage keeps its own provider
// quote and the existing row/item limits remain unchanged. Source-free closed
// Carrier paths keep their earlier independent item-count proof selection.
fn client_local_record_value_schema(
  carrier : @carrier.Carrier,
  capture_suffix : Bool,
) -> @schema.Schema? {
  match carrier {
    @carrier.Relation(records) => @carrier.complete_schema(records)
    @carrier.EventValue(events) if capture_suffix =>
      @carrier.complete_schema(@carrier.event_records(events))
    _ => None
  }
}

///|
/// One work-bounded inventory per original prepared owner. Shared task views
/// reuse checked schema facts, never storage: repeated ports remain counted.
// `_observed_*` fields retain exact bound observations for white-box tests;
// production consumes the admitted totals, not these diagnostic projections.
priv struct ClientLocalSchemaProofInventory {
  original_count : Int32
  _observed_owner_count : Int32
  _observed_work_used : Int32
  max_node_width : Int64
  // Same contextual owner: actual per-node cardinalities, not global rows.
  closed_value_nodes : Int64?
  max_name_width : Int64
  fields : Int32
  names : Int32
  ports : Int32
  bindings : Int32
  // Complete-node bound by default. The explicit original Effect-source
  // mode selects member Result endpoints ONLY for operation multiplicity;
  // that scoped value must not replace Compute/input demand.
  closed_rows : Int32?
  // Carrier storage is still priced by its original provider. This marks the
  // separate closed-item proof, not a synthetic Relation schema for that value.
  carrier_values : Bool
  // Accumulated while the SAME existing contract-node visitor reads roots.
  // Recursive/Decimal/reference proofs never imply a flat JSON wire bound.
  flat_json_leaves : Bool
}

///|
// Constructor-local observations of simultaneously retained work arrays. The
// optional observer records extents even when a schema proof returns None;
// visits/comparisons are not storage and never become array-slot allowances.
priv struct ClientLocalSchemaProofWorkspace {
  mut owners : Int32
  mut rows : Int32
  mut input_rows : Int32
  mut row_bounds : Int32
}

///|
fn client_local_schema_proof_work() -> Int32 {
  // This proof phase has its own counter, like the existing graph preparation
  // phase. It is not represented as aggregate compiler/Run work consumption.
  @publication_host.client_standard_program_preparation_limits().max_graph_work
}

///|
/// Read each checked consumer port from its own input or producing Step.
fn client_local_schema_step_row_bound(
  node : @lower.PreparedNode,
  rows_at : (@pipeline.Target) -> Int32?,
  workspace~ : ClientLocalSchemaProofWorkspace? = None,
) -> Int32? {
  let ports = @lower.node_input_count(node)
  let inputs : Array[Int32] = []
  for port in 0..<ports {
    if @lower.node_input_target(node, port).bind(rows_at) is Some(rows) {
      inputs.push(rows)
    }
  }
  if workspace is Some(actual) {
    actual.input_rows = Int32::max(actual.input_rows, inputs.length())
  }
  if inputs.length() == ports {
    @lower.node_row_count_bound(node, inputs)
  } else {
    @lower.node_input_independent_row_count_bound(node)
  }
}

///|
priv enum ClientLocalSchemaSerializationScope {
  CompleteOwner
  CheckedSerializationPrefix(@lower.PreparedSerialization)
}

///|
fn client_local_schema_proof_inventory(
  sequences : Array[@execution.GeneratedSequence],
  max_work~ : Int32 = client_local_schema_proof_work(),
  graph~ : @strategy.CheckedDAG? = None,
  graph_offset~ : Int32 = 0,
  scalar_only~ : Bool = true,
  leaf_only~ : Bool = false,
  workspace~ : ClientLocalSchemaProofWorkspace? = None,
  effect_sources~ : @strategy.CheckedEffectComputationDAG? = None,
  closed_carriers~ : Bool = false,
  content~ : ClientInstalledContentSchemaBounds? = None,
  serialization_scope~ : ClientLocalSchemaSerializationScope = CompleteOwner,
) -> ClientLocalSchemaProofInventory? {
  if sequences.is_empty() || max_work < 1 || sequences.length() > max_work {
    return None
  }
  if graph_offset < 0 {
    return None
  }
  match graph {
    Some(original) => {
      let count = @strategy.graph_task_count(original)
      if graph_offset > count || sequences.length() != count - graph_offset {
        return None
      }
    }
    None => if graph_offset != 0 { return None }
  }
  if effect_sources is Some(effect) &&
    (
      graph_offset != 0 ||
      !(graph is Some(original) &&
      physical_equal(
        original,
        @strategy.checked_effect_computation_graph(effect),
      ))
    ) {
    return None
  }
  if content is Some(selected) {
    let component = selected.component
    guard graph is Some(original) &&
      @strategy.graph_task_owner(original, component.task) is Some(owner) &&
      physical_equal(owner, @lower.serialization_owner(component.barrier)) &&
      @strategy.graph_task_target(original, component.task) ==
      Some(@pipeline.Step(component.step)) else {
      return None
    }
  }
  let mut remaining = max_work
  let carrier_bound = if closed_carriers &&
    graph_offset == 0 &&
    effect_sources is None &&
    graph is Some(original) {
    let work = Ref(remaining)
    let bound = client_local_closed_carrier_bound(sequences, original, work)
    remaining = work.val
    guard bound is Some(_) else { return None }
    bound
  } else {
    None
  }
  // Snapshot the original compilation depth once for the optional checked
  // value proof. This does not change the Run value-depth policy.
  let value_depth = if leaf_only {
    client_local_value_node_proof_depth()
  } else {
    0
  }
  let seen : Array[@lower.BoundPrepared] = []
  let mut nodes = 1L
  let mut flat_json_leaves = leaf_only
  let mut names_total = 0L
  let mut fields = 0
  let mut names = 0
  let mut ports = 0
  let mut bindings = 0
  let mut closed_rows : Int32? = Some(0)
  let closed_scalar = scalar_only && graph_offset == 0 && effect_sources is None
  let mut weighted_total : Int64? = if closed_scalar ||
    (content is Some(_) && leaf_only) {
    Some(0L)
  } else {
    None
  }
  let mut selected_sources = 0
  let mut event_records = false
  for index, sequence in sequences {
    if remaining < 1 {
      return None
    }
    remaining -= 1
    let owner = @execution.generated_sequence_owner(sequence)
    if graph is Some(original) &&
      !(@strategy.graph_task_owner(original, index + graph_offset)
      is Some(expected) &&
      physical_equal(owner, expected)) {
      return None
    }
    let mut found = false
    for previous in seen {
      if remaining < 1 {
        return None
      }
      remaining -= 1
      if physical_equal(previous, owner) {
        found = true
        break
      }
    }
    if found {
      continue
    }
    seen.push(owner)
    if workspace is Some(actual) {
      actual.owners = Int32::max(actual.owners, seen.length())
    }
    let prepared = @lower.bound_preparation(owner)
    let content_nodes = match content {
      None => None
      Some(selected) =>
        match installed_content_schema_node_bound(selected, owner, remaining) {
          None => return None
          Some((contract, nodes, used)) => {
            remaining -= used
            Some((contract, nodes))
          }
        }
    }
    let inputs = @lower.preparation_input_count(prepared)
    let rows : Array[Int32?] = []
    let mut row_bounds = 0
    if inputs != 0 && effect_sources is None {
      closed_rows = None
    }
    ports = Int32::max(ports, inputs)
    bindings = Int32::max(bindings, inputs)
    let mut input_nodes = 0L
    let mut output_nodes = 0L
    let mut input_names = 0L
    let mut output_names = 0L
    let mut weighted_inputs : Int64? = if weighted_total is Some(_) &&
      inputs == 0 {
      Some(0L)
    } else {
      None
    }
    let mut weighted_outputs : Int64? = weighted_inputs
    for input in 0..<inputs {
      let carrier = @lower.preparation_input_carrier(prepared, input)
      event_records = event_records || carrier is Some(@carrier.EventValue(_))
      guard carrier.bind(value => {
          client_local_record_value_schema(value, graph_offset > 0)
        })
        is Some(schema) else {
        if carrier_bound is Some(_) {
          continue
        } else {
          return None
        }
      }
      let width = @schema.field_count(schema)
      if remaining < 1 || width > remaining - 1 {
        return None
      }
      remaining -= width + 1
      if scalar_only && client_local_scalar_schema_width(schema) is None {
        return None
      }
      let node_width = if leaf_only {
        guard client_local_json_schema_nodes(schema, remaining, value_depth)
          is Some((nodes, used, flat)) else {
          return None
        }
        remaining -= used
        flat_json_leaves = flat_json_leaves && flat
        nodes
      } else {
        width.to_int64() + 1L
      }
      let name_bytes = @schema.field_reference_name_bytes(schema)
      if name_bytes < 0 {
        return None
      }
      fields = Int32::max(fields, width)
      names = Int32::max(names, name_bytes)
      input_nodes += node_width
      output_nodes += node_width
      input_names += name_bytes.to_int64()
      output_names += name_bytes.to_int64()
    }
    let node_count = match serialization_scope {
      CheckedSerializationPrefix(barrier) => {
        guard physical_equal(owner, @lower.serialization_owner(barrier)) else {
          return None
        }
        // The prefix produces the checked Relation below this barrier. The
        // ContentRef is built by the separately funded Serialization child.
        @lower.serialization_step(barrier)
      }
      CompleteOwner => @lower.node_count(prepared)
    }
    for node_index in 0..<node_count {
      guard @lower.node_at(prepared, node_index) is Some(node) else {
        return None
      }
      let count = @lower.node_input_count(node)
      ports = Int32::max(ports, count)
      bindings = Int32::max(bindings, count)
      let row_ports = @lower.node_input_count(node)
      if row_ports > remaining {
        return None
      }
      remaining -= row_ports
      let bound = client_local_schema_step_row_bound(
        node,
        target => {
          match target {
            @pipeline.Step(index) => rows.get(index).bind(value => value)
            _ => None
          }
        },
        workspace~,
      )
      rows.push(bound)
      if bound is Some(_) {
        row_bounds += 1
      }
      if workspace is Some(actual) {
        actual.rows = Int32::max(actual.rows, rows.length())
        actual.row_bounds = Int32::max(actual.row_bounds, row_bounds)
      }
      if effect_sources is None {
        closed_rows = match (closed_rows, bound) {
          (Some(previous), Some(count)) => Some(Int32::max(previous, count))
          _ => None
        }
      }
      let output_carrier = @lower.node_output_carrier(node)
      event_records = event_records || output_carrier is @carrier.EventValue(_)
      if client_local_record_value_schema(output_carrier, graph_offset > 0)
        is Some(schema) {
        let width = @schema.field_count(schema)
        if remaining < 1 || width > remaining - 1 {
          return None
        }
        remaining -= width + 1
        if scalar_only && client_local_scalar_schema_width(schema) is None {
          return None
        }
        let node_width = if leaf_only {
          guard client_local_json_schema_nodes(
              schema,
              remaining,
              value_depth,
              content=if content is Some(original) &&
                node_index >= original.component.step {
                content_nodes
              } else {
                None
              },
            )
            is Some((nodes, used, flat)) else {
            return None
          }
          remaining -= used
          flat_json_leaves = flat_json_leaves && flat
          nodes
        } else {
          width.to_int64() + 1L
        }
        let name_bytes = @schema.field_reference_name_bytes(schema)
        if name_bytes < 0 {
          return None
        }
        fields = Int32::max(fields, width)
        names = Int32::max(names, name_bytes)
        output_nodes += node_width
        weighted_outputs = match (weighted_outputs, bound) {
          (Some(total), Some(count)) =>
            @execution.checked_preparation_add_product(
              total,
              node_width,
              count.to_int64(),
            )
          _ => None
        }
        output_names += name_bytes.to_int64()
      } else if carrier_bound is None {
        return None
      } else {
        // The separate original Carrier proof is not a JSON-node quantity.
        // Keep the weighted JSON proof unresolved, never fabricate zero.
        weighted_outputs = None
      }
      for port in 0..<count {
        guard @lower.node_input_target(node, port) is Some(target) else {
          return None
        }
        let carrier = @lower.preparation_carrier_at(prepared, target)
        event_records = event_records || carrier is Some(@carrier.EventValue(_))
        guard carrier.bind(value => {
            client_local_record_value_schema(value, graph_offset > 0)
          })
          is Some(input_schema) else {
          if carrier_bound is Some(_) {
            continue
          } else {
            return None
          }
        }
        let width = @schema.field_count(input_schema)
        if remaining < 1 || width > remaining - 1 {
          return None
        }
        remaining -= width + 1
        if scalar_only && client_local_scalar_schema_width(input_schema) is None {
          return None
        }
        let node_width = if leaf_only {
          guard client_local_json_schema_nodes(
              input_schema,
              remaining,
              value_depth,
              content=if content is Some(original) &&
                target is @pipeline.Step(input_step) &&
                input_step >= original.component.step {
                content_nodes
              } else {
                None
              },
            )
            is Some((nodes, used, flat)) else {
            return None
          }
          remaining -= used
          flat_json_leaves = flat_json_leaves && flat
          nodes
        } else {
          width.to_int64() + 1L
        }
        let name_bytes = @schema.field_reference_name_bytes(input_schema)
        if name_bytes < 0 {
          return None
        }
        input_nodes += node_width
        let count = match target {
          @pipeline.Step(step) => rows.get(step).bind(value => value)
          _ => None
        }
        weighted_inputs = match (weighted_inputs, count) {
          (Some(total), Some(count)) =>
            @execution.checked_preparation_add_product(
              total,
              node_width,
              count.to_int64(),
            )
          _ => None
        }
        input_names += name_bytes.to_int64()
      }
    }
    weighted_total = match (weighted_total, weighted_inputs, weighted_outputs) {
      (Some(previous), Some(inputs), Some(outputs)) =>
        Some(Int64::max(previous, Int64::max(inputs, outputs)))
      _ => None
    }
    nodes = Int64::max(nodes, Int64::max(input_nodes, output_nodes))
    names_total = Int64::max(names_total, Int64::max(input_names, output_names))
    if effect_sources is Some(effect) && graph is Some(original) {
      // This SAME owner was traversed once above. Resolve only the original
      // checked member Result endpoints, without another lowering/schema walk.
      // Different members still contribute their occurrences to the Plan fold.
      for effect_member in effect.graph_value().effect_members() {
        if remaining < 1 {
          return None
        }
        remaining -= 1
        match effect_member.input {
          @graph.NoRelation | @graph.TablePort(_) => closed_rows = None
          @graph.ResultPort(source) => {
            let task = @strategy.checked_effect_source_task(source)
            guard @strategy.graph_task_owner(original, task) is Some(expected) else {
              return None
            }
            if physical_equal(owner, expected) {
              selected_sources += 1
              let bound = match @strategy.graph_task_target(original, task) {
                Some(@pipeline.Step(step)) =>
                  rows.get(step).bind(value => value)
                _ => None
              }
              closed_rows = match (closed_rows, bound) {
                (Some(previous), Some(count)) =>
                  Some(Int32::max(previous, count))
                _ => None
              }
            }
          }
        }
      }
    }
  }
  if effect_sources is Some(effect) &&
    selected_sources != effect.graph_value().effect_members().length() {
    closed_rows = None
  }
  Some({
    original_count: sequences.length(),
    _observed_owner_count: seen.length(),
    _observed_work_used: max_work - remaining,
    max_node_width: nodes,
    closed_value_nodes: weighted_total,
    max_name_width: names_total,
    fields,
    names,
    ports,
    bindings,
    closed_rows: match carrier_bound {
      Some(bound) => Some(bound)
      None => closed_rows
    },
    carrier_values: carrier_bound is Some(_) || event_records,
    flat_json_leaves,
  })
}

///|
fn client_local_inventory_nodes(
  inventory : ClientLocalSchemaProofInventory,
  max_rows : Int32,
) -> Int32? {
  let ordinary = client_local_scalar_product(
    inventory.max_node_width,
    max_rows,
    3,
  )
  match (ordinary, inventory.closed_value_nodes) {
    (Some(previous), Some(total)) if total >= 0L && total <= 2147483644L =>
      Some(Int32::min(previous, total.to_int()))
    _ => ordinary
  }
}
