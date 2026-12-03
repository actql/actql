///|
/// The closed Model owner supplies its actual completed task, held by its
/// original output use. Captured Sources keep their same original slots and
/// holdings; the saved Model input does not become a keyed observation.
pub fn open_multi_captured_effect_run_retained_model_dag(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  task : Int32,
  model_step : Int32,
  output : @execution.CompletedOutput,
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let graph = checked.computation.graph_value()
  if sources.length() != graph.captured_prefix_value() ||
    !graph_keyed_model_plan_inputs_complete(graph, task, model_step) {
    return Err(ForeignCapture)
  }
  let dependencies = match
    effect_dependency_ports(checked.computation, 4096, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match
    open_checked_dag(
      graph,
      sources,
      ledger,
      [],
      retained_model=Some((task, model_step, output)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for dependency in dependencies {
    captured.effect_dependency_outputs[dependency.task] = true
  }
  Ok({ checked, captured, })
}

///|
/// Retire the actual captured consumers, including a partially opened Host.
/// This says nothing about its borrowed Model output or parent Run retirement.
fn retire_captured_task_ports(run : CapturedDAG) -> Unit {
  stop_captured_dag(run)
  let count = graph_task_count(captured_dag_graph(run))
  for task = count - 1; task >= 0; task = task - 1 {
    close_captured_task_output(run, task)
  }
  refresh_captured_retention(run)
}

///|
pub fn retire_captured_task_outputs(run : CapturedDAG) -> Bool {
  retire_captured_task_ports(run)
  !captured_task_retirement_pending(run)
}

///|
/// Revoke the same consumers before their caller closes captured Sources.
/// Captured-prefix backing still needs its original physical release callback;
/// returning true here neither releases that backing nor retires the Run.
pub fn retire_captured_task_consumers(run : CapturedDAG) -> Bool {
  retire_captured_task_ports(run)
  if !run.stopped ||
    run.running is Some(_) ||
    run.executions.any(execution => execution is Some(_)) ||
    run.lifetimes.any(lifetime => lifetime.pins != 0) {
    return false
  }
  let captured = run.graph.captured_prefix_value()
  for task in 0..<run.resources.length() {
    if run.resources[task] is Some(_) &&
      (
        task >= captured ||
        run.lifetimes[task].live ||
        run.outputs[task] is Some(_) ||
        run.sources[task] is Some(_) ||
        run.original_sources[task] is Some(_)
      ) {
      return false
    }
  }
  true
}

///|
/// Every supplied completion is borrowed from its same original Model owner.
/// Unsent components still run through the existing configured Local driver.
/// Missing planned keyed input is usable only behind an actual retained Model
/// completion at that checked keyed boundary, never plan DATA alone.
pub fn open_multi_captured_effect_run_retained_models_dag(
  checked : CheckedEffectRunDAG,
  sources : Array[(Int32, @query.CapturedInputSource)],
  ledger : @resources.Ledger,
  models : Array[(Int32, Int32, @execution.CompletedOutput)],
) -> Result[CapturedEffectRunDAG, RunIssue] {
  let graph = checked.computation.graph_value()
  if models.is_empty() || sources.length() != graph.captured_prefix_value() {
    return Err(ForeignCapture)
  }
  let dependencies = match
    effect_dependency_ports(checked.computation, 4096, 65536, 64) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match
    open_checked_dag(graph, sources, ledger, [], retained_models=models) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for dependency in dependencies {
    captured.effect_dependency_outputs[dependency.task] = true
  }
  Ok({ checked, captured, })
}
