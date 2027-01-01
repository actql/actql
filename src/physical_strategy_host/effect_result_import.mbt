///|
/// Exact completed input custody, not a caller-provided dependency identity.
/// The graph's commit path has checked actual inputs against these ports.
struct CapturedEffectResultImport {
  custody : EffectResultImportCustody
  consumer : Int32
  ordinal : Int32
  interface : @checked.BuiltResultInterface
  producer : CapturedEffectLocalResult
}

///|
priv enum EffectResultImportCustody {
  PreviewInputs(CapturedEffectInputs)
  RetainedUnits(CapturedEffectLocalUnitInputs, CapturedEffectLocalUnitInputs)
}

///|
pub fn capture_effect_result_import(
  inputs : CapturedEffectInputs,
  consumer : Int32,
  index : Int32,
  max_work : Int32,
) -> Result[CapturedEffectResultImport, RunIssue] {
  if !inputs.live {
    return Err(Stopped)
  }
  capture_original_effect_result_import(
    PreviewInputs(inputs),
    inputs.run.captured,
    consumer,
    index,
    inputs.local_results,
    max_work,
  )
}

///|
/// Borrow a completed preconsumer's checked Result import before any later
/// Model or Effect member exists. Both sides must be held by the same Run.
pub fn capture_effect_local_unit_result_import(
  consumer : CapturedEffectLocalUnitInputs,
  producer : CapturedEffectLocalUnitInputs,
  index : Int32,
  max_work : Int32,
) -> Result[CapturedEffectResultImport, RunIssue] {
  guard consumer.live &&
    producer.live &&
    physical_equal(consumer.run, producer.run) &&
    producer.unit < consumer.unit else {
    return Err(ForeignCandidate)
  }
  capture_original_effect_result_import(
    RetainedUnits(consumer, producer),
    consumer.run.captured,
    consumer.unit,
    index,
    producer.results,
    max_work,
  )
}

///|
fn capture_original_effect_result_import(
  custody : EffectResultImportCustody,
  run : CapturedDAG,
  consumer : Int32,
  index : Int32,
  producers : Array[CapturedEffectLocalResult],
  max_work : Int32,
) -> Result[CapturedEffectResultImport, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  let graph = run.graph
  guard consumer >= 0 &&
    consumer < graph.stage_tasks_count() &&
    @checked.unit_result_import_at(graph.program_value(), consumer, index)
    is Some(interface) else {
    return Err(ForeignCandidate)
  }
  if max_work <
    graph.stage_tasks_count_at(consumer).unwrap() + producers.length() {
    return Err(PreviewWorkLimit)
  }
  // Completion is recorded only after the actual request/output input checks.
  // Inspecting the static graph alone is insufficient evidence of a read.
  for task in graph.stage_tasks_iter_at(consumer).unwrap() {
    if !task_done(run, task) {
      return Err(NotReady)
    }
  }
  let site = @context.result_import_type_site(interface.row)
  guard site.stage == consumer &&
    site.requirement is @context.Result(name, predecessor, _) &&
    name == interface.input_name else {
    return Err(ForeignCandidate)
  }
  let identity = @checked.source_identity(graph.program_value())
  for producer in producers {
    if producer.stage >= consumer {
      continue
    }
    guard @context.program_identity_stage_at(identity, producer.stage)
      is Some(owner) else {
      return Err(ForeignCandidate)
    }
    if physical_equal(owner, predecessor) &&
      @execution.managed_result_occurrence_name(
        captured_any_result_borrow_occurrence(producer.borrow),
      ) ==
      interface.result_name {
      if !captured_any_result_borrow_available(producer.borrow) {
        return Err(NotReady)
      }
      return Ok({ custody, consumer, ordinal: index, interface, producer, })
    }
  }
  Err(MissingOutput)
}

///|
pub fn captured_effect_result_import_interface(
  value : CapturedEffectResultImport,
) -> @checked.BuiltResultInterface {
  value.interface
}

///|
pub fn captured_effect_result_import_consumer(
  value : CapturedEffectResultImport,
) -> Int32 {
  value.consumer
}

///|
/// The original import coordinate survives projection to the reached inputs.
pub fn captured_effect_result_import_ordinal(
  value : CapturedEffectResultImport,
) -> Int32 {
  value.ordinal
}

///|
pub fn captured_effect_result_import_producer(
  value : CapturedEffectResultImport,
) -> CapturedEffectLocalResult {
  value.producer
}

///|
pub fn captured_effect_result_import_matches(
  value : CapturedEffectResultImport,
  inputs : CapturedEffectInputs,
  consumer : Int32,
  producer : CapturedEffectLocalResult,
) -> Bool {
  value.custody is PreviewInputs(original) &&
  physical_equal(original, inputs) &&
  inputs.live &&
  !inputs.run.captured.stopped &&
  value.consumer == consumer &&
  physical_equal(value.producer, producer) &&
  captured_any_result_borrow_available(value.producer.borrow)
}

///|
/// Lend the original producer only while both pins and the captured Result
/// are current. The Artifact still has to belong to this same producer.
pub fn captured_effect_result_import_local_unit_producer(
  value : CapturedEffectResultImport,
  consumer : CapturedEffectLocalUnitInputs,
) -> CapturedEffectLocalUnitInputs? {
  guard value.custody is RetainedUnits(original_consumer, producer) &&
    physical_equal(original_consumer, consumer) &&
    captured_effect_local_unit_inputs_match_run(consumer, producer.run) &&
    captured_effect_local_unit_inputs_match_run(producer, consumer.run) &&
    captured_any_result_borrow_available(value.producer.borrow) else {
    return None
  }
  Some(producer)
}

///|
/// The actual loan supplies the Run and producer. The original completed
/// Model output must descend from the exact task which received this port.
pub fn captured_effect_result_import_consumed_by_model(
  value : CapturedEffectResultImport,
  graph : CheckedDAG,
  model_task : Int32,
  output : @execution.CompletedOutput,
  import_edge : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  let run = match value.custody {
    PreviewInputs(inputs) => {
      guard inputs.live else { return false }
      inputs.run.captured
    }
    RetainedUnits(consumer, producer) => {
      guard captured_effect_local_unit_inputs_match_run(consumer, producer.run) &&
        captured_effect_local_unit_inputs_match_run(producer, consumer.run) else {
        return false
      }
      consumer.run.captured
    }
  }
  guard @graph.graph_data_at(run.graph, import_edge) is Some(edge) &&
    edge.producer == value.producer.task &&
    @graph.graph_task_unit_index(run.graph, edge.consumer) ==
    Some(value.consumer) else {
    return false
  }
  let port = @execution.managed_result_occurrence_port(
    captured_any_result_borrow_occurrence(value.producer.borrow),
  )
  captured_model_output_consumed_result_import(
    run, graph, model_task, output, import_edge, port, max_depth, max_work,
  )
}
