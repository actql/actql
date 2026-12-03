///|
/// Source-owned Local preparation, not complete static closure or execution
/// permission. Future imports retain declared ports, not observed values.
struct PreparedLocalSource {
  source : @parameters.Source
  values : @binding.BoundValues
  wiring : ResultWiring
  operations : @parameters.BoundOperations
  results : Checked
  usage : LocalProgramUsage
  context_prefix : (Int32, Int32)
}

///|
pub enum LocalSourceIssue {
  InvalidLimits
  BudgetExceeded
  Declarations(@parameters.Issue)
  Binding(@binding.Issue)
  NeedsBindings(@binding.MissingNames)
  Program(LocalProgramIssue)
  Operations(@parameters.OperationsIssue)
  OperationBindings(@parameters.BindingsIssue)
  ResultCollection(CollectionIssue)
  Environment(@local.PrepareEnvironmentIssue)
  MissingPreparation
}

///|
/// Derive declarations and effective Parameters from the retained Program before
/// constructing Local topology. Admission nodes/text are shared with topology;
/// work additionally charges the Stage copy and the final owner assembly.
pub fn prepare_local_source(
  program : @syntax.Program,
  supplied : @decode.Cursor?,
  max_parameters~ : Int32,
  limits : LocalProgramLimits,
  environment~ : @environment.WireEnvironment? = None,
  calendar_profile~ : @calendar_profile.Profile? = None,
  model_tasks~ : @environment.ModelTasks? = None,
) -> Result[PreparedLocalSource, LocalSourceIssue] {
  if max_parameters < 0 ||
    limits.max_stages < 0 ||
    limits.max_steps < 0 ||
    limits.max_results < 0 ||
    limits.max_work < 0 ||
    limits.max_nodes < 0 ||
    limits.max_tokens < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_depth < 0 {
    return Err(InvalidLimits)
  }
  let count = @syntax.stage_count(program)
  if count > limits.max_stages || count >= limits.max_work {
    return Err(BudgetExceeded)
  }
  let source = match
    @parameters.prepare(program, {
      max_parameters,
      max_nodes: limits.max_nodes,
      max_text_bytes: limits.max_text_bytes,
      max_depth: limits.max_depth,
    }) {
    Ok(v) => v
    Err(e) => return Err(Declarations(e))
  }
  let declarations = @parameters.declarations(source)
  let (decl_nodes, decl_text) = @binding.declaration_usage(declarations)
  let bound = match
    @parameters.bind(source, supplied, {
      max_nodes: limits.max_nodes - decl_nodes,
      max_text_bytes: limits.max_text_bytes - decl_text,
      max_depth: limits.max_depth,
    }) {
    Ok(v) => v
    Err(e) => return Err(Binding(e))
  }
  let (bind_nodes, bind_text) = @binding.binding_usage(bound)
  let values = match bound {
    Ready(v) => v
    NeedsBindings(missing) => return Err(NeedsBindings(missing))
  }
  let inputs = match environment {
    None => None
    Some(env) =>
      match
        @local.prepare_environment(source, env, {
          max_work: limits.max_work - count - 1,
          max_nodes: limits.max_nodes - decl_nodes - bind_nodes,
          max_text_bytes: limits.max_text_bytes - decl_text - bind_text,
          max_depth: limits.max_depth,
        }) {
        Ok(v) => Some(v)
        Err(e) => return Err(Environment(e))
      }
  }
  let (wiring, used) = match
    prepare_local_program(
      source,
      {
        ..limits,
        max_work: limits.max_work - count - 1,
        max_nodes: limits.max_nodes - decl_nodes - bind_nodes,
        max_text_bytes: limits.max_text_bytes - decl_text - bind_text,
      },
      environment=inputs,
      calendar_profile~,
      model_tasks~,
    ) {
    Ok(v) => v
    Err(e) => return Err(Program(e))
  }
  finish_local_source(
    wiring, used, values, decl_nodes, decl_text, bind_nodes, bind_text, limits,
  )
}

///|
fn finish_local_source(
  wiring : ResultWiring,
  used : LocalProgramUsage,
  values : @binding.BoundValues,
  decl_nodes : Int32,
  decl_text : Int32,
  bind_nodes : Int32,
  bind_text : Int32,
  limits : LocalProgramLimits,
) -> Result[PreparedLocalSource, LocalSourceIssue] {
  let source = wiring.source
  let inputs = wiring.local_environment
  let count = @parameters.stage_count(source)
  let remaining = limits.max_work - count - 1 - used.work
  if count > remaining || count > remaining - count {
    return Err(BudgetExceeded)
  }
  let stages = []
  let publications = []
  let table_inputs = []
  let mut shared_work = 0
  let mut result_work = 0
  let mut input_join_work = 0
  for i in 0..<count {
    let port = wiring_stage_at(wiring, i).unwrap()
    let stage = stage_port_source(port)
    // These exact collection prefixes were charged by prepare_local_program.
    shared_work += @parameters.collection_work(stage)
    stages.push(stage)
    let result = @results.publication_orders_results(
      @results.checked_publication_orders(
        @results.ports_orders(stage_port_publications(port)),
      ),
    )
    result_work += @results.usage(result).work
    publications.push(result)
    let private_inputs = stage_port_table_inputs(port)
    if private_inputs is Some(inputs) {
      result_work += @results.table_inputs_usage(inputs).work
    }
    table_inputs.push(private_inputs)
    if inputs is Some(registration) {
      let attached = wiring_reconciled_input_at(wiring, i).unwrap()
      let evidence = @local.program_environment_stage(registration, i).unwrap()
      input_join_work += @local.reconciled_work(attached) -
        @local.environment_usage(evidence).work -
        @parameters.collection_work(stage)
    }
  }
  let operation_cap = shared_work + remaining - count - count
  let collected = match
    @parameters.collect_prepared_operations(source, stages, {
      max_work: operation_cap,
      max_slots: limits.max_work,
      max_references: limits.max_work,
      max_pointer_units: limits.max_work,
      max_direct_text_bytes: used.text_bytes,
    }) {
    Ok(v) => v
    Err(e) => return Err(Operations(e))
  }
  let operations = match
    @parameters.bind_operations(collected, values, max_work=operation_cap) {
    Ok(v) => v
    Err(e) => return Err(OperationBindings(e))
  }
  let spent = used.work +
    count +
    1 +
    count +
    count +
    (@parameters.bindings_usage(operations).work - shared_work)
  let result_prefix = @parameters.operations_usage(collected).work + result_work
  let results = match
    collect_checked(
      collected,
      publications,
      {
        max_results: used.results,
        max_work: result_prefix + (limits.max_work - spent),
        max_nodes: used.nodes,
        max_text_bytes: used.text_bytes,
      },
      table_inputs=Some(table_inputs),
    ) {
    Ok(v) => v
    Err(e) => return Err(ResultCollection(e))
  }
  let final_work = spent + (usage(results).work - result_prefix)
  let final_text = used.text_bytes + decl_text + bind_text
  let (wire_work, wire_text) = wiring_usage(wiring)
  let environment_usage = match inputs {
    Some(v) => @local.program_environment_usage(v)
    None => { work: 0, nodes: 0, text_bytes: 0, }
  }
  // These exact immutable branches are retained and billed by Local context
  // integration. Only the unshared preparation prefix must be added there.
  let shared_context_work = @parameters.bindings_usage(operations).work +
    (usage(results).work - @parameters.operations_usage(collected).work) +
    wire_work +
    environment_usage.work +
    input_join_work
  let shared_context_text = @parameters.bindings_usage(operations).direct_text_bytes +
    usage(results).text_bytes +
    wire_text +
    environment_usage.text_bytes
  Ok({
    source,
    values,
    wiring,
    operations,
    results,
    usage: {
      ..used,
      work: final_work,
      nodes: used.nodes + decl_nodes + bind_nodes,
      text_bytes: final_text,
    },
    context_prefix: (
      final_work - shared_context_work,
      final_text - shared_context_text,
    ),
  })
}

///|
pub fn local_source_source(v : PreparedLocalSource) -> @parameters.Source {
  v.source
}

///|
pub fn local_source_values(v : PreparedLocalSource) -> @binding.BoundValues {
  v.values
}

///|
pub fn local_source_wiring(v : PreparedLocalSource) -> ResultWiring {
  v.wiring
}

///|
pub fn local_source_usage(v : PreparedLocalSource) -> LocalProgramUsage {
  v.usage
}

///|
/// Preparation work/text not already retained by operation collections, Result
/// wiring and reconciled Local input branches. Parsing precedes this accounting.
pub fn local_source_context_prefix(v : PreparedLocalSource) -> (Int32, Int32) {
  v.context_prefix
}

///|
/// Operation-only references bound to this source's own effective values.
pub fn local_source_operations(
  v : PreparedLocalSource,
) -> @parameters.BoundOperations {
  v.operations
}

///|
/// Exact Result owners already used by the prepared producer ports.
pub fn local_source_results(v : PreparedLocalSource) -> Checked {
  v.results
}
