///|
/// Exact completed input custody, not a caller-provided dependency identity.
/// The graph's commit path has checked actual inputs against these ports.
struct CapturedEffectResultImport {
  custody : EffectResultImportCustody
  consumer : Int32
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
      return Ok({ custody, consumer, interface, producer, })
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
