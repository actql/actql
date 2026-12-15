///|
fn syntax_limits() -> @syntax.QueryLimits {
  let lexical : @syntax.LexicalLimits = {
    max_source_bytes: 10000,
    max_tokens: 1000,
    max_literal_bytes: 10000,
    max_work: 20000,
  }
  {
    lexical,
    expression: { lexical, max_nodes: 1000, max_depth: 100, max_work: 10000, },
    max_syntax_nodes: 1000,
    max_cte_count: 20,
    max_work: 20000,
  }
}

///|
fn construction_limits() -> @query.Limits {
  let source : @builder.Limits = {
    source: { max_input_bytes: 10000, max_nodes: 10000, max_depth: 100, },
    tree: {
      max_nodes: 10000,
      max_depth: 100,
      max_string_bytes: 10000,
      max_total_string_bytes: 100000,
    },
    max_origin_entries: 20000,
    max_output_bytes: 100000,
  }
  {
    source,
    program: { source: source.source, tree: source.tree, max_stages: 20, },
    max_expression_work: 10000,
    max_join_output_rows: Some(1000L),
    max_collection_items: 1000L,
    max_collection_bytes: 10000L,
  }
}

///|
fn context() -> @query.Context {
  {
    program_id: "fixture.graph_argument_origin",
    stage_id: "main",
    stage_result: "rows",
    input_schemas: [],
    source_catalog: None,
    query_only_source: _ => false,
    model_tasks: None,
    calendar_profile: None,
    result_name: "answer",
    captured_stage: None,
    parameter_declarations: None,
    inputs: [],
  }
}
