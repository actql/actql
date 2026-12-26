///|
// Preserve the adopted structural operation and each peer occurrence. A reference is a
// previously bound Graph producer; strings never become producer names.
fn script_graph_composition_peer(
  argument : @query.SgaArgument,
  graphs : Array[ScriptGraph],
) -> ScriptGraph raise Abort {
  guard argument is Producer(name) else { raise Abort(InvalidQuery) }
  guard script_graph_named_input(name, graphs) is Some(graph) else {
    raise Abort(UnboundGraphCompositionPeer)
  }
  graph
}

///|
// Compatibility, identity, property strategies, fold arithmetic and capacity
// belong to the existing common composition owner. Only names and syntax are
// lowered. Subtraction is binary; only union admits a nonempty peer list.
fn lower_script_graph_composition(
  construction : Construction,
  query : @query.Query,
  call : @query.SgaCall,
  left : String,
  graphs : Array[ScriptGraph],
  known : Array[Input],
  limits : Limits,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> String raise Abort {
  guard call.operation == "union_graphs" ||
    call.operation == "subtract_graphs" ||
    call.operation == "graft_graph" else {
    raise Abort(UnsupportedGraph)
  }
  guard call.arguments.filter(argument => argument.0 == "with").length() == 1 &&
    call.arguments.all(argument => {
      argument.0 == "with" ||
      (call.operation != "graft_graph" && argument.0 == "merge")
    }) else {
    raise Abort(InvalidQuery)
  }
  let origin = match
    @origin.range(@query.query_document(query), call.start, call.end) {
    Ok(origin) => origin
    Err(_) => raise Abort(InvalidContext)
  }
  let construction = { ..construction, generated: origin, }
  let body = construction.object(
    call.arguments.map(argument => {
      let value = if argument.0 == "with" {
        match argument.1 {
          ListValue(items) => {
            guard call.operation == "union_graphs" && !items.is_empty() else {
              raise Abort(InvalidQuery)
            }
            construction.array(
              items.map(item => {
                construction.text(
                  script_graph_composition_peer(item, graphs).producer,
                )
              }),
            )
          }
          peer =>
            construction.text(
              script_graph_composition_peer(peer, graphs).producer,
            )
        }
      } else {
        script_traversal_argument(construction, argument.1, known, limits)
      }
      (argument.0, value)
    }),
  )
  let output = pipe_physical_name(reserved, "aql_sga_")
  reserved.push(output)
  steps.push(
    construction.object([
      ("from", construction.text(left)),
      (call.operation, body),
      ("as", construction.text(output)),
    ]),
  )
  output
}
