///|
// Reuse the established root classification in every projected producer body.
// Resolved non-Graph inputs are invalid arguments, not missing Graph support.
fn require_script_graph_input(
  graph : ScriptGraph?,
  query : @query.Query,
  known : Array[Input],
) -> ScriptGraph raise Abort {
  match graph {
    Some(graph) => graph
    None => {
      if known.any(input => {
          input_relation_matches(@query.relation(query), input)
        }) {
        raise Abort(InvalidQuery)
      }
      raise Abort(UnsupportedGraph)
    }
  }
}

///|
fn current_script_graph(
  current : ScriptGraph?,
  query : @query.Query,
  graphs : Array[ScriptGraph],
  known : Array[Input],
) -> ScriptGraph? raise Abort {
  let resolved = match current {
    Some(_) => current
    None =>
      if known.any(input => {
          input_relation_matches(@query.relation(query), input)
        }) {
        // Resolve the visible producer independently of the requested kind.
        // Never retry a same-named outer Graph through a nearer binding.
        None
      } else {
        script_graph_input(query, graphs)
      }
  }
  if resolved is Some(_) {
    check_graph_range_alias(@query.graph_source_query(query))
  }
  resolved
}

///|
// FROM GRAPH is a type expectation, including in unused bodies. Obtain the
// already selected input's actual Carrier from the common checked prefix;
// its name or visible fields cannot establish a Graph contract.
fn check_script_graph_expectation(
  construction : Construction,
  query : @query.Query,
  graph : ScriptGraph?,
  known : Array[Input],
  context : Context,
  sources : ScriptSources,
  limits : Limits,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> Unit raise Abort {
  // A Graph source cannot bypass ordinary JOIN intake through a later row
  // bridge. The initial JOIN consumes this source before any Pipe operation.
  if @query.join_part_count(query) > 0 && graph is Some(_) {
    raise Abort(UnsupportedJoin)
  }
  if @query.graph_query(query) is None || graph is Some(_) {
    return
  }
  let selected = selected_relation(@query.relation(query), {
    ..context,
    inputs: known,
  })
  let bound = bind_script_input(
    construction, selected, context, sources, steps, reserved,
  )
  let carrier = match sources.carriers.get(bound.name) {
    Some(carrier) => carrier
    None => {
      let checked = script_prefix_carrier(
        construction,
        query,
        context,
        sources,
        limits,
        steps,
        bound.name,
      )
      sources.carriers[bound.name] = checked
      checked
    }
  }
  guard carrier is @carrier.GraphValue(_) else {
    raise Abort(GraphExpected(@query.graph_query(query).unwrap().expectation))
  }
}

///|
// A primary enters the existing constructor/generator owner once. Its syntax
// is not an admitted Carrier and never becomes a fabricated Relation input.
fn lower_script_primary(
  construction : Construction,
  query : @query.Query,
  known : Array[Input],
  graphs : Array[ScriptGraph],
  context : Context,
  sources : ScriptSources,
  limits : Limits,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> ScriptGraph? raise Abort {
  guard @query.producer_primary(query) is Some(primary) else { return None }
  if primary is RelationGenerator(_) {
    return None
  }
  let output = pipe_physical_name(reserved, "aql_with_graph_")
  reserved.push(output)
  match primary {
    GraphValue(mapping) => {
      let producer_names : Map[String, String] = Map([])
      for
        path in mapping.nodes.map(node => node.producer) +
        mapping.edges.map(edge => edge.producer) {
        let input = property_mapping_input(path, known)
        if !producer_names.contains(input.name) {
          let bound = bind_script_input(
            construction, input, context, sources, steps, reserved,
          )
          producer_names[input.name] = bound.name
        }
      }
      steps.push(
        lower_graph_step(
          {
            ..construction,
            generated: @origin.range(
              @query.query_document(query),
              mapping.start,
              mapping.end,
            ).unwrap(),
          },
          mapping,
          known,
          output,
          producer_names~,
        ),
      )
      Some({
        name: { value: output, quoted: true, },
        producer: output,
        mapping,
        inputs: known.copy(),
      })
    }
    GraphGenerator(call) =>
      Some(
        lower_script_mean_generator(
          construction,
          @query.query_document(query),
          call,
          graphs,
          known,
          limits,
          steps,
          output,
        ),
      )
    RelationGenerator(_) => None
  }
}

///|
// Other scalar subqueries need both the nullable cell and the original row
// count. Keep the assertion ahead of the enclosing projection.
fn scalar_subquery_cardinality(
  construction : Construction,
  input : Input,
  original : String,
  value : String,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> Unit raise Abort {
  let count = pipe_physical_name([value], "aql_scalar_count_")
  let grouped = pipe_physical_name(reserved, "aql_scalar_group_")
  reserved.push(grouped)
  steps.push(
    construction.object([
      ("from", construction.text(input.name)),
      (
        "group",
        construction.object([
          ("by", construction.array([])),
          (
            "aggregates",
            construction.object([
              (
                value,
                construction.object([
                  ("fn", construction.text("any_value")),
                  ("field", construction.text(original)),
                ]),
              ),
              (count, construction.object([("fn", construction.text("count"))])),
            ]),
          ),
        ]),
      ),
      ("as", construction.text(grouped)),
    ]),
  )
  steps.push(
    construction.object([
      ("from", construction.text(grouped)),
      (
        "assert_rows",
        construction.object([
          (
            "where",
            construction.object([
              (
                "lte",
                construction.array([
                  construction.object([("field", construction.text(count))]),
                  construction.object([
                    ("literal", construction.add(Number(1.0))),
                  ]),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    ]),
  )
}

///|
fn scalar_subquery_output(
  construction : Construction,
  sources : ScriptSources,
  query : @query.Query,
  input : Input,
  name : @query.NamePart?,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> Input raise Abort {
  guard input.visible_fields.length() == 1 else {
    raise Abort(UnsupportedProjection)
  }
  let original = input.visible_fields[0]
  let value = name.map(name => name.value).unwrap_or("aql_scalar_value")
  let singleton = @query.is_single_extremum_projection(query)
  let selected = if singleton {
    original
  } else {
    scalar_subquery_cardinality(
      construction, input, original, value, steps, reserved,
    )
    value
  }
  let projected = pipe_physical_name(reserved, "aql_scalar_result_")
  reserved.push(projected)
  let entries = if singleton {
    [("from", construction.text(input.name))]
  } else {
    []
  }
  entries.push(("select", set_select_fields(construction, [value], [selected])))
  entries.push(("as", construction.text(projected)))
  steps.push(construction.object(entries))
  let original_column = result_column_profile(
    script_result_columns(sources, input.name),
    original,
    original,
  )
  let name_view = original_column.bind(column => column.name_view)
  if name is None || name_view is Some(_) {
    put_script_result_columns(sources, projected, [
      { slot: value, label: value, name, name_view, },
    ])
  }
  { ..input, name: projected, visible_fields: [value], }
}

///|
// A keyless COUNT has one output row even for empty input, and consumes no
// projected value. Retain the same checked producer and all its row operators.
fn exists_subquery_output(
  construction : Construction,
  sources : ScriptSources,
  input : Input,
  name : @query.NamePart?,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> Input raise Abort {
  let value = name.map(name => name.value).unwrap_or("aql_exists_value")
  let count = pipe_physical_name([value], "aql_exists_count_")
  let projected = pipe_physical_name(reserved, "aql_exists_result_")
  reserved.push(projected)
  steps.push(
    construction.object([
      ("from", construction.text(input.name)),
      (
        "group",
        construction.object([
          ("by", construction.array([])),
          (
            "aggregates",
            construction.object([
              (count, construction.object([("fn", construction.text("count"))])),
            ]),
          ),
        ]),
      ),
    ]),
  )
  steps.push(
    construction.object([
      (
        "derive",
        construction.object([
          (
            value,
            construction.object([
              (
                "gt",
                construction.array([
                  construction.object([("field", construction.text(count))]),
                  construction.object([
                    ("literal", construction.add(Number(0.0))),
                  ]),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    ]),
  )
  steps.push(
    construction.object([
      ("select", set_select_fields(construction, [value], [value])),
      ("as", construction.text(projected)),
    ]),
  )
  if name is None {
    put_script_result_columns(sources, projected, [
      { slot: value, label: value, name, name_view: None, },
    ])
  }
  { ..input, name: projected, visible_fields: [value], }
}

///|
// Resolve a body before installing its name. Both output kinds share this
// binding owner, so a nearer binding shadows an outer one regardless of kind.
// A Graph continuation receives its actual producer explicitly; a generated
// physical name is never installed as an authored peer visible to SGA calls.
fn lower_script_bindings(
  construction : Construction,
  query : @query.Query,
  known : Array[Input],
  graphs : Array[ScriptGraph],
  context : Context,
  sources : ScriptSources,
  limits : Limits,
  steps : Array[@builder.Node],
  reserved : Array[String],
) -> (Array[Input], Array[ScriptGraph]) raise Abort {
  let mut scoped = known.copy()
  let mut scoped_graphs = graphs.copy()
  for index in 0..<@query.query_binding_count(query) {
    let binding = @query.query_binding_at(query, index).unwrap()
    let (body_inputs, body_graphs) = lower_script_bindings(
      construction,
      binding.query,
      scoped,
      scoped_graphs,
      context,
      sources,
      limits,
      steps,
      reserved,
    )
    let body = @query.after_query_bindings(binding.query)
    let binding_start = steps.length()
    let (body, body_inputs) = lower_script_relation_primary(
      construction, body, body_inputs, context, sources, limits, steps, reserved,
    )
    let primary = lower_script_primary(
      construction, body, body_inputs, body_graphs, context, sources, limits, steps,
      reserved,
    )
    let body = @query.after_producer_primary(body)
    let graph = current_script_graph(primary, body, body_graphs, body_inputs)
    check_script_graph_expectation(
      construction, body, graph, body_inputs, context, sources, limits, steps, reserved,
    )
    let body = if graph is Some(_) {
      @query.graph_source_query(body)
    } else {
      body
    }
    let matched = @query.graph_query(body)
      .map(value => value.pattern is Some(_))
      .unwrap_or(false)
    if graph is Some(graph) &&
      !matched &&
      !script_has_graph_rows(body) &&
      @query.set_part_count(body) == 0 {
      let bound = lower_script_graph_calls(
        construction,
        body,
        graph,
        limits,
        steps,
        reserved,
        known=body_inputs,
        graphs=body_graphs,
      )
      if @query.operation_count(@query.after_graph_calls(body)) != 0 ||
        has_retained_result(body) {
        raise Abort(UnsupportedGraph)
      }
      scoped_graphs = scoped_graphs.filter(graph => {
        !same_name(graph.name, binding.name)
      })
      scoped_graphs.push({ ..bound, name: binding.name, })
      scoped = scoped.filter(input => {
        !input_relation_matches([binding.name], input)
      })
      if binding.origin is AuthoredWith(_, _, _) {
        sources.binding_ranges.push({
          steps,
          start: binding_start,
          end: steps.length(),
        })
      }
      continue
    }
    let output = pipe_physical_name(reserved, "aql_script_cte_")
    reserved.push(output)
    let bound = if graph is Some(graph) && @query.set_part_count(body) == 0 {
      if matched {
        if has_retained_result(body) {
          raise Abort(UnsupportedResult)
        }
        lower_script_keyed_graph_query(
          construction,
          body,
          body_graphs,
          limits,
          steps,
          reserved,
          output,
          [],
          known=body_inputs,
          current=Some(graph),
          continuation=Some((context, sources)),
        )
      } else {
        lower_script_graph_rows(
          construction,
          body,
          graph,
          limits,
          steps,
          reserved,
          output,
          known=body_inputs,
          graphs=body_graphs,
          continuation=Some((context, sources)),
          allow_nonrelation=true,
        )
      }
    } else {
      lower_script_relation(
        construction,
        body,
        body_inputs,
        context,
        sources,
        limits,
        steps,
        reserved,
        output,
        carry_ranges=binding.carry_ranges,
        retain_value_table=true,
        graphs=body_graphs,
        allow_nonrelation=true,
        reuse_identity_projection=binding.origin is AuthoredWith(_, _, _) &&
          scoped.any(input => {
            input.source is Captured(_) &&
            input_relation_matches([binding.name], input)
          }),
      )
    }
    let bound = match binding.origin {
      ScalarSubquery(name) =>
        scalar_subquery_output(
          construction,
          sources,
          binding.query,
          bound,
          name,
          steps,
          reserved,
        )
      ExistsSubquery(name) =>
        exists_subquery_output(
          construction, sources, bound, name, steps, reserved,
        )
      _ => bound
    }
    if !binding.carry_ranges &&
      sources.value_tables.get(bound.name) is Some(scope) {
      sources.value_tables[bound.name] = bind_value_table_scope(
        construction,
        scope,
        binding.name,
      )
    }
    scoped = scoped.filter(input => {
      !input_relation_matches([binding.name], input)
    })
    let private_integer_columns = @query.integer_context_companion_columns(
      binding.query,
    )
    scoped.push({
      ..bound,
      relation: [binding.name],
      visible_fields: if private_integer_columns.is_empty() {
        bound.visible_fields
      } else {
        bound.visible_fields.filter(name => {
          !private_integer_columns.contains(name)
        })
      },
    })
    scoped_graphs = scoped_graphs.filter(graph => {
      !same_name(graph.name, binding.name)
    })
    if binding.origin is AuthoredWith(_, _, _) {
      sources.binding_ranges.push({
        steps,
        start: binding_start,
        end: steps.length(),
      })
    }
  }
  (scoped, scoped_graphs)
}
