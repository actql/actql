///|
/// A completed Graph can be read from its producing task or through an exact
/// managed handoff. Neither form transfers ownership of the retained graph.
priv enum GraphReadSource {
  Stored(@graph.ProducerRead)
  Viewed(@lifecycle.ProducerView)
  // A private intermediate of a multi-input kernel. No producer reference or
  // external read permission is minted from this storage.
  Accumulated(@storage.Storage)
}

///|
fn graph_read_available(source : GraphReadSource) -> Bool {
  match source {
    Stored(read) => @graph.producer_read_available(read)
    Accumulated(storage) => @storage.available(storage)
    Viewed(view) =>
      @lifecycle.producer_read_reference_available(
        @lifecycle.producer_view_read_reference(view),
      )
  }
}

///|
fn graph_read_node_count(source : GraphReadSource) -> Int32? {
  match source {
    Stored(read) => @graph.producer_read_storage(read).map(@storage.node_count)
    Accumulated(storage) => Some(@storage.node_count(storage))
    Viewed(view) => @lifecycle.producer_view_node_count(view)
  }
}

///|
fn graph_read_edge_count(source : GraphReadSource) -> Int32? {
  match source {
    Stored(read) => @graph.producer_read_storage(read).map(@storage.edge_count)
    Accumulated(storage) => Some(@storage.edge_count(storage))
    Viewed(view) => @lifecycle.producer_view_edge_count(view)
  }
}

///|
fn graph_read_node_identity(
  source : GraphReadSource,
  node : Int32,
) -> @value.CheckedValue? {
  match source {
    Accumulated(storage) => @storage.node_identity(storage, node)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.node_identity(storage, node)
      })
    Viewed(view) =>
      @lifecycle.producer_view_node_identity(view, node).to_option()
  }
}

///|
fn graph_read_node_property(
  source : GraphReadSource,
  node : Int32,
  property : Int32,
) -> @value.CheckedValue? {
  match source {
    Accumulated(storage) => @storage.node_property(storage, node, property)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.node_property(storage, node, property)
      })
    Viewed(view) =>
      @lifecycle.producer_view_node_property(view, node, property).to_option()
  }
}

///|
fn graph_read_node_index(
  source : GraphReadSource,
  identity : @value.CheckedValue,
) -> Result[Int32?, @lifecycle.GraphNodeLookupIssue] {
  let storage = match source {
    Viewed(view) => return @lifecycle.producer_view_node_index(view, identity)
    Accumulated(storage) => Some(storage)
    Stored(read) => @graph.producer_read_storage(read)
  }
  guard storage is Some(storage) else { return Err(Unavailable) }
  match @storage.node_index(storage, identity) {
    Ok(index) => Ok(index)
    Err(InvalidIdentity) => Err(InvalidIdentity)
    Err(Closed) => Err(Unavailable)
    Err(_) => Err(LookupRefused)
  }
}

///|
fn graph_read_edge_endpoints(
  source : GraphReadSource,
  edge : Int32,
) -> (Int32, Int32)? {
  match source {
    Accumulated(storage) => @storage.edge_endpoints(storage, edge)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.edge_endpoints(storage, edge)
      })
    Viewed(view) =>
      @lifecycle.producer_view_edge_endpoints(view, edge).to_option()
  }
}

///|
fn graph_read_edge_identity(
  source : GraphReadSource,
  edge : Int32,
) -> @value.CheckedValue? {
  match source {
    Accumulated(storage) => @storage.edge_identity(storage, edge)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.edge_identity(storage, edge)
      })
    Viewed(view) =>
      @lifecycle.producer_view_edge_identity(view, edge).to_option()
  }
}

///|
fn graph_read_node_identity_order_key(
  source : GraphReadSource,
  node : Int32,
) -> String? {
  match source {
    Accumulated(storage) => @storage.node_identity_order_key(storage, node)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.node_identity_order_key(storage, node)
      })
    Viewed(view) =>
      @lifecycle.producer_view_node_identity_order_key(view, node).to_option()
  }
}

///|
fn graph_read_edge_identity_order_key(
  source : GraphReadSource,
  edge : Int32,
) -> String? {
  match source {
    Accumulated(storage) => @storage.edge_identity_order_key(storage, edge)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.edge_identity_order_key(storage, edge)
      })
    Viewed(view) =>
      @lifecycle.producer_view_edge_identity_order_key(view, edge).to_option()
  }
}

///|
fn graph_read_edge_definition(source : GraphReadSource, edge : Int32) -> Int32? {
  match source {
    Accumulated(storage) => @storage.edge_definition_index(storage, edge)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.edge_definition_index(storage, edge)
      })
    Viewed(view) =>
      @lifecycle.producer_view_edge_definition(view, edge).to_option()
  }
}

///|
fn graph_read_node_definition(source : GraphReadSource, node : Int32) -> Int32? {
  match source {
    Accumulated(storage) => @storage.node_definition_index(storage, node)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.node_definition_index(storage, node)
      })
    Viewed(view) =>
      @lifecycle.producer_view_node_definition(view, node).to_option()
  }
}

///|
fn graph_read_definition(source : GraphReadSource) -> @carrier.GraphDefinition? {
  match source {
    Accumulated(storage) =>
      match @storage.carrier(storage) {
        @carrier.GraphValue(graph) => Some(@carrier.graph_definition(graph))
        _ => None
      }
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        match @storage.carrier(storage) {
          @carrier.GraphValue(graph) => Some(@carrier.graph_definition(graph))
          _ => None
        }
      })
    Viewed(view) => @lifecycle.producer_view_graph_definition(view).to_option()
  }
}

///|
fn graph_read_node_key_component(
  source : GraphReadSource,
  node : Int32,
  component : Int32,
) -> @value.CheckedValue? {
  match source {
    Accumulated(storage) => @storage.node_typed_key_at(storage, node, component)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.node_typed_key_at(storage, node, component)
      })
    Viewed(view) =>
      @lifecycle.producer_view_node_key(view, node, component).to_option()
  }
}

///|
fn graph_read_edge_key_component(
  source : GraphReadSource,
  edge : Int32,
  component : Int32,
) -> @value.CheckedValue? {
  match source {
    Accumulated(storage) => @storage.edge_typed_key_at(storage, edge, component)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.edge_typed_key_at(storage, edge, component)
      })
    Viewed(view) =>
      @lifecycle.producer_view_edge_key(view, edge, component).to_option()
  }
}

///|
fn property_match_field_index(
  prepared : @lower.PreparedGraphMatch,
  field : @schema.FieldName,
) -> Int32? {
  let properties = @lower.graph_match_property_schema(prepared)
  for index in 0..<@carrier.field_count(properties) {
    if @carrier.field_at(properties, index).unwrap().name == field {
      return Some(index)
    }
  }
  None
}

///|
fn graph_read_edge_property(
  source : GraphReadSource,
  edge : Int32,
  property : Int32,
) -> @value.CheckedValue? {
  match source {
    Accumulated(storage) => @storage.edge_property(storage, edge, property)
    Stored(read) =>
      @graph.producer_read_storage(read).bind(storage => {
        @storage.edge_property(storage, edge, property)
      })
    Viewed(view) =>
      @lifecycle.producer_view_edge_property(view, edge, property).to_option()
  }
}

///|
priv enum GraphRowAdmissionIssue {
  GraphRowOutput(@execution.CaptureIssue)
  GraphRowCompletion(@execution.TrustedOutputIssue)
  GraphRowInvalidInput
}

///|
fn prepare_graph_row_output(
  source : GraphReadSource,
  preparation : @execution.CompletionPreparation,
  owner : @lower.BoundPrepared,
  step : Int32,
  max_rows : Int32,
  limits : @execution.ValueLimits,
  max_entries : Int32,
  max_name_bytes : Int32,
  inputs : Array[@execution.ProducerRead],
) -> Result[
  (
    @execution.AdmittedOutput,
    Ref[@execution.AdmittedOutputRows?],
    Ref[Bool],
    @execution.TrustedOutputPort[Unit],
  ),
  GraphRowAdmissionIssue,
] {
  let output = match
    @execution.prepare_admitted_output(
      owner,
      @pipeline.Step(step),
      max_rows,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(GraphRowOutput(issue))
  }
  let rows : Ref[@execution.AdmittedOutputRows?] = Ref(None)
  let live = Ref(true)
  let port_result = match source {
    Accumulated(_) => return Err(GraphRowInvalidInput)
    Stored(read) if @lifecycle.producer_read_reference_matches_input(
        @graph.producer_read_carrier_reference(read),
        owner,
        0,
      ) => {
      let retained_inputs = [
        @execution.trusted_output_carrier_input(
          @graph.producer_read_carrier_reference(read),
        ),
      ]
      for input in inputs {
        retained_inputs.push(@execution.trusted_output_relation_input(input))
      }
      @execution.prepare_trusted_output_port_with_inputs(
        preparation,
        @pipeline.Step(step),
        max_entries,
        max_name_bytes,
        fn(_) { if live.val { rows.val } else { None } },
        inputs=retained_inputs,
      )
    }
    Stored(_) =>
      @execution.prepare_trusted_output_port(
        preparation,
        @pipeline.Step(step),
        max_entries,
        max_name_bytes,
        fn(_) { if live.val { rows.val } else { None } },
        inputs~,
      )
    Viewed(view) => {
      guard inputs.is_empty() else {
        @execution.cancel_admitted_output(output) |> ignore
        return Err(GraphRowInvalidInput)
      }
      @execution.prepare_trusted_output_port_with_inputs(
        preparation,
        @pipeline.Step(step),
        max_entries,
        max_name_bytes,
        fn(_) { if live.val { rows.val } else { None } },
        inputs=[
          @execution.trusted_output_carrier_input(
            @lifecycle.producer_view_read_reference(view),
          ),
        ],
      )
    }
  }
  let port = match port_result {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_admitted_output(output) |> ignore
      return Err(GraphRowCompletion(issue))
    }
  }
  Ok((output, rows, live, port))
}
