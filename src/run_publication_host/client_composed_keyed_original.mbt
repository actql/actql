///|
// Borrowed originals of the existing prefix/lookup. The prefix reservation,
// captured Sources and Model Scope keep their original cleanup duties.
priv struct ClientComposedKeyedOriginal {
  origin : ClientComposedKeyedOrigin
  compiled : ClientCompiledRun
  definition : @publication.PublicationContract
  keyed : ClientKeyedAcquisition
  sources : Array[@query.CapturedInputSource]
  captures : @row_host.RowCapturedInputs
  sequence : @execution.GeneratedSequence
  inputs : Array[(Int32, Int32, @execution.ProducerRead)]
  completed : @execution.CompletedSegmentInputs?
  direct_output : @execution.CompletedOutput?
  prefix : @resources.Reservation?
  prefix_work : Int64
  producers : ClientComposedKeyedProducerIndex
  host : @strategy.CapturedEffectRunDAG?
  host_sources : Array[ClientDirectSourceOriginal]
}

///|
// Immutable slot metadata on the SAME completed lookup. The retained vector
// keeps its caller order; neither the index nor a task number proves output,
// currentness, a read grant or completion.
priv enum ClientComposedKeyedProducerIndex {
  NoProducers
  ProducerSlots(Array[ClientComposedKeyedProducer], Array[Int32])
}

///|
// The caller backs the copied vector and exact Source/task index before this
// constructor. Both phases use the existing prefix's control reservation.
fn client_composed_keyed_index_producers(
  producers : Array[ClientComposedKeyedProducer],
  sources : Int32,
  tasks : Int32,
) -> ClientComposedKeyedProducerIndex? {
  if producers.is_empty() {
    return Some(NoProducers)
  }
  if sources < 0 || tasks < 0 || sources > 2147483647 - tasks {
    return None
  }
  let slots = Array::make(sources + tasks, -1)
  for index, producer in producers {
    if producer.slot < 0 ||
      producer.slot >= sources ||
      producer.task < 0 ||
      producer.task >= tasks ||
      slots[producer.slot] != -1 ||
      slots[sources + producer.task] != -1 {
      return None
    }
    slots[producer.slot] = index
    slots[sources + producer.task] = index
  }
  Some(ProducerSlots(producers.copy(), slots))
}

///|
fn client_composed_keyed_indexed_producer(
  index : ClientComposedKeyedProducerIndex,
  slot : Int32,
) -> ClientComposedKeyedProducer? {
  match index {
    NoProducers => None
    ProducerSlots(producers, slots) => {
      guard slots.get(slot) is Some(position) &&
        position >= 0 &&
        producers.get(position) is Some(producer) &&
        producer.slot == slot else {
        return None
      }
      Some(producer)
    }
  }
}

///|
// A borrowed, actually executed Root result. The Source remains its original
// input observation; this record cannot turn that observation into a completed
// Stage. Its provider, reservation and exact input reads stay alive together.
struct ClientComposedKeyedProducer {
  scope : ClientModelReadScope
  compiled : ClientCompiledRun
  definition : @publication.PublicationContract
  plan : ClientInferPlanGraph
  keyed : ClientKeyedAcquisition
  source : @query.CapturedInputSource
  slot : Int32
  task : Int32
  sequence : @execution.GeneratedSequence
  inputs : Array[(Int32, Int32, @execution.ProducerRead)]
  completed : @execution.CompletedSegmentInputs
  reservation : @resources.Reservation
}

///|
// Select the original Source's enclosing Root, not its downstream consumer.
// This does not issue an output or replace any pending Compute completion.
pub fn prepare_client_composed_keyed_producer_inputs(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
  captures : @row_host.RowCapturedInputs,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[
  Array[(Int32, Int32, @execution.ProducerRead)],
  ClientKeyedRequestIssue,
] {
  guard borrow_client_original_composed_keyed_ledger(
      scope, compiled, definition, plan, keyed, sources, captures,
    )
    is Ok(_) &&
    sources.get(slot) is Some(source) &&
    @row_host.row_captured_inputs_source_original_at(captures, slot) is Some(_) &&
    plan.direct_sources() is Some(direct) &&
    client_direct_acquisition_occurrence_at(direct, slot) is Some((_, _, task)) &&
    task != plan.task &&
    @strategy.graph_task_owner(plan.owner.graph, task) is Some(owner) &&
    physical_equal(owner, @execution.generated_sequence_owner(sequence)) &&
    @execution.generated_sequence_step_count(sequence) > 0 &&
    @execution.generated_sequence_step_index_at(
      sequence,
      @execution.generated_sequence_step_count(sequence) - 1,
    ).map(step => @pipeline.Step(step)) ==
    @lower.preparation_output_target(@lower.bound_preparation(owner)) else {
    return Err(ForeignLeft)
  }
  let inputs = []
  for position in 0..<@execution.generated_sequence_step_count(sequence) {
    let step = @execution.generated_sequence_step_index_at(sequence, position).unwrap()
    let node = @lower.node_at(@lower.bound_preparation(owner), step).unwrap()
    for port in 0..<@lower.node_input_count(node) {
      let target = @lower.node_input_target(node, port).unwrap()
      if target is @pipeline.Step(previous) {
        let mut internal = false
        for index in 0..<position {
          if @execution.generated_sequence_step_index_at(sequence, index) ==
            Some(previous) {
            internal = true
            break
          }
        }
        if internal {
          continue
        }
      }
      let bound = match
        @query.bind_captured_source_operation(source, owner, step, port) {
        Ok(value) => value
        Err(issue) => return Err(Capture(issue))
      }
      let read = match
        @execution.prepare_producer_read(
          owner, bound, max_entries, max_name_bytes,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Read(issue))
      }
      inputs.push((step, port, read))
    }
  }
  if inputs.is_empty() {
    return Err(ForeignLeft)
  }
  Ok(inputs)
}

///|
// Only the actual provider caller supplies this completed output. Exact
// segment-input provenance and the same Scope reservation are retained, not a
// schema-only or equal-row assertion. The caller funds this copied inventory.
pub fn retain_client_composed_keyed_producer(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
  captures : @row_host.RowCapturedInputs,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
  output : @execution.CompletedOutput,
  reservation : @resources.Reservation,
  max_work : Int32,
) -> Result[ClientComposedKeyedProducer, ClientKeyedRequestIssue] {
  guard borrow_client_original_composed_keyed_ledger(
      scope,
      compiled,
      definition,
      plan,
      keyed,
      sources,
      captures,
      prefix=Some(reservation),
    )
    is Ok(_) &&
    sources.get(slot) is Some(source) &&
    @row_host.row_captured_inputs_source_original_at(captures, slot) is Some(_) &&
    plan.direct_sources() is Some(direct) &&
    client_direct_acquisition_occurrence_at(direct, slot) is Some((_, _, task)) &&
    task != plan.task &&
    @strategy.graph_task_owner(plan.owner.graph, task) is Some(owner) &&
    physical_equal(owner, @execution.generated_sequence_owner(sequence)) &&
    @lower.preparation_output_target(@lower.bound_preparation(owner))
    is Some(target) &&
    @execution.completed_output_matches_port(output, owner, target) &&
    !inputs.is_empty() &&
    inputs.all(value => {
      @query.captured_source_matches_segment_input(source, value.2)
    }) &&
    @execution.retain_completed_segment_inputs(
      output, sequence, inputs, max_work,
    )
    is Some(completed) else {
    return Err(ForeignLeft)
  }
  Ok({
    scope,
    compiled,
    definition,
    plan,
    keyed,
    source,
    slot,
    task,
    sequence,
    inputs: inputs.copy(),
    completed,
    reservation,
  })
}

///|
fn client_composed_keyed_producer_output(
  value : ClientComposedKeyedProducer,
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
) -> @execution.CompletedOutput? {
  guard physical_equal(value.scope, scope) &&
    physical_equal(value.compiled, compiled) &&
    physical_equal(value.definition, definition) &&
    physical_equal(value.plan, plan) &&
    physical_equal(value.keyed, keyed) &&
    sources.get(value.slot) is Some(source) &&
    physical_equal(source, value.source) &&
    @query.captured_source_available(source) &&
    @resources.original_borrowed_reservation_available(
      scope.identity,
      scope.ledger,
      value.reservation,
    ) else {
    return None
  }
  @execution.completed_segment_inputs_output(
    value.completed,
    value.sequence,
    value.inputs,
  )
}

///|
pub fn select_client_effect_composed_model_keyed_acquisition(
  prepared : PreparedClientEffectComputation,
  plan : ClientInferPlanGraph,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  guard client_infer_occurrence_matches_effect(plan.occurrence, prepared) else {
    return Err(ForeignPipeline)
  }
  if plan.keyed is Some(component) {
    let original = component.original.fragments.acquisition
    guard client_keyed_acquisition_matches_effect_program(original, prepared) &&
      checked_keyed_source_original(plan.owner, Some(plan.occurrence), 1000000)
      is Ok(Some((checked, _))) &&
      physical_equal(checked, original.check) else {
      return Err(ForeignPipeline)
    }
    return Ok(Some(original))
  }
  select_client_effect_model_keyed_acquisition(prepared, plan.occurrence)
}

///|
/// Select the same checked keyed occurrence before the first Model Plan. The
/// returned original is retained by that Plan; no rows, read or grant is issued.
pub fn select_client_effect_model_keyed_acquisition(
  prepared : PreparedClientEffectComputation,
  occurrence : ClientInferOccurrence,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  guard client_infer_occurrence_matches_effect(occurrence, prepared) else {
    return Err(ForeignPipeline)
  }
  if client_infer_composed_source_origin(occurrence) is Some(origin) &&
    client_infer_occurrence_coordinates(origin) !=
    client_infer_occurrence_coordinates(occurrence) {
    return Ok(None)
  }
  match checked_keyed_source_coordinates(occurrence.owner, Some(occurrence)) {
    Err(issue) => Err(issue)
    Ok(None) => Ok(None)
    Ok(Some((stage, input, join))) =>
      prepare_client_effect_keyed_acquisition(
        prepared,
        stage,
        input,
        1000000,
        join_step=Some(join),
      ).map(value => Some(value))
  }
}

///|
fn checked_keyed_source_original(
  owner : PreparedClientProgram,
  consumer : ClientInferOccurrence?,
  max_work : Int32,
) -> Result[
  (@checked.SourceExecution, @checked.KeyedExecution)?,
  ClientKeyedAcquisitionIssue,
] {
  let receiving = match consumer {
    None => None
    Some(model) => {
      guard client_infer_occurrence_matches(model, owner) else {
        return Err(ForeignPipeline)
      }
      Some((model.task, model.step))
    }
  }
  let selected = checked_keyed_source_at_operation(owner, receiving, max_work)
  if consumer is Some(model) &&
    selected is Ok(Some((check, binding))) &&
    binding.stage != model.stage &&
    client_infer_composed_source_origin(model) is Some(original) &&
    client_infer_occurrence_coordinates(original) !=
    client_infer_occurrence_coordinates(model) {
    // An imported Model Result carries the already admitted Lookup evidence.
    // It cannot become a fresh Source request for its downstream Model.
    return checked_keyed_source_at_operation(
      owner, Some((original.task, original.step)), max_work,
    ).bind(prior => {
      if prior is Some((original_check, _)) &&
        physical_equal(original_check, check) {
        Ok(None)
      } else {
        selected
      }
    })
  }
  selected
}

///|
fn checked_keyed_source_at_operation(
  owner : PreparedClientProgram,
  receiving : (Int32, Int32)?,
  max_work : Int32,
) -> Result[
  (@checked.SourceExecution, @checked.KeyedExecution)?,
  ClientKeyedAcquisitionIssue,
] {
  let checked = @strategy.graph_program(owner.graph)
  let mut selected = None
  let count = @checked.source_execution_count(checked)
  if count > max_work {
    return Err(WorkLimit)
  }
  let mut lineage = None
  for index in 0..<count {
    let check = @checked.source_execution_at(checked, index).unwrap()
    guard @checked.source_execution_kind(check) is @checked.KeyedRequest(binding) else {
      continue
    }
    if receiving is Some((task, step)) {
      let original = match lineage {
        Some(value) => value
        None =>
          match
            client_keyed_operation_lineage(
              owner.graph, task, step, max_work - count,
            ) {
            Ok(Some(value)) => {
              lineage = Some(value)
              value
            }
            Ok(None) => return Ok(None)
            Err(@strategy.GraphIssue::WorkLimit) => return Err(WorkLimit)
            Err(_) => return Err(ForeignPipeline)
          }
      }
      let subject = @checked.source_execution_subject(check)
      if !original.reaches_step(
          subject.stage, @acquisition.keyed_join_step(binding.join),
        ) {
        continue
      }
      guard @strategy_view.graph_checked_source_lookup_port(owner.graph, check)
        is Some(_) else {
        return Err(ForeignPipeline)
      }
    }
    if selected is Some(_) {
      return Err(AmbiguousKeyedJoin)
    }
    selected = Some((check, binding))
  }
  Ok(selected)
}

///|
fn checked_keyed_source_coordinates(
  owner : PreparedClientProgram,
  consumer : ClientInferOccurrence?,
) -> Result[(Int32, Int32, Int32)?, ClientKeyedAcquisitionIssue] {
  checked_keyed_source_original(
    owner,
    consumer,
    client_standard_program_preparation_limits().max_graph_work,
  ).map(value => {
    value.map(pair => {
      let subject = @checked.source_execution_subject(pair.0)
      (subject.stage, subject.input, @acquisition.keyed_join_step(pair.1.join))
    })
  })
}

///|
/// Check whether this Model reads the exact declared Lookup occurrence.
/// This borrows no Provider, row, Scope, or right to send.
pub fn client_infer_occurrence_matches_keyed_source(
  occurrence : ClientInferOccurrence,
  keyed : ClientKeyedAcquisition,
) -> Bool {
  let owner = occurrence.owner
  client_keyed_plan_program_matches(keyed, owner) &&
  checked_keyed_source_original(owner, Some(occurrence), 1000000)
  is Ok(Some((check, _))) &&
  physical_equal(check, keyed.check)
}

///|
/// Check and lowering consult the same source coordinates. A signed lookup
/// borrows one declared listing and the content view of that same original.
pub type ClientModelLookupSelection = (String, String, String, String) -> Bool

///|
fn checked_model_sources_fit_capture(
  program : @checked.CheckedProgram,
  selected : ClientModelLookupSelection?,
) -> Bool {
  let count = @checked.source_execution_count(program)
  if count > 1000000 {
    return false
  }
  // Match each keyed occurrence to the original listing of its content
  // view. Sibling inputs and imported result edges do not select the owner.
  let mut remaining = 1000000 - count
  for index in 0..<count {
    let check = @checked.source_execution_at(program, index).unwrap()
    guard @checked.source_execution_kind(check) is @checked.KeyedRequest(_) else {
      continue
    }
    guard selected is Some(select) else { return false }
    let content = @checked.source_execution_subject(check)
    let right = @environment.data_policy_source(
      @environment.source_view_data_policy(
        content.response_policy.authoritative,
      ),
    )
    let r = @acquisition.selected_cid(content.source)
    let mut found = false
    for direct in 0..<count {
      guard remaining > 0 else { return false }
      remaining -= 1
      let origin = @checked.source_execution_at(program, direct).unwrap()
      let left = @checked.source_execution_subject(origin)
      if @checked.source_execution_kind(origin) is @checked.CarrierResponse &&
        left.request is @acquisition.Direct(_, _) &&
        select(
          @environment.data_policy_source(
            @environment.source_view_data_policy(
              left.response_policy.authoritative,
            ),
          ),
          @acquisition.selected_cid(left.source),
          right,
          r,
        ) {
        found = true
        break
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
pub fn client_model_sources_fit_direct_capture(
  occurrences : ArrayView[ClientInferOccurrence],
  lookup~ : ClientModelLookupSelection? = None,
) -> Bool {
  guard occurrences.get(0) is Some(first) &&
    occurrences
    .iter()
    .all(value => client_infer_occurrence_matches(value, first.owner)) else {
    return false
  }
  checked_model_sources_fit_capture(
    @strategy.graph_program(first.owner.graph),
    lookup,
  )
}

///|
/// Immutable source identity for selecting an already-installed file reader
/// before the Request constructs its checked acquisition/Plan holders.
pub fn client_infer_occurrence_keyed_source_identity(
  occurrence : ClientInferOccurrence,
) -> (String, String)? {
  guard checked_keyed_source_original(occurrence.owner, Some(occurrence), 1000000)
    is Ok(Some((original, _))) else {
    return None
  }
  let subject = @checked.source_execution_subject(original)
  let policy = @environment.source_view_data_policy(
    subject.response_policy.authoritative,
  )
  Some((
    @environment.data_policy_source(policy),
    @acquisition.selected_cid(subject.source),
  ))
}

///|
fn client_keyed_left_single_source_matches(
  left : ClientKeyedLeftRead,
  source : @query.CapturedInputSource,
) -> Bool {
  left.composed is None &&
  left.source is Some(original) &&
  physical_equal(original, source)
}

///|
// The physical file locator may borrow the exact listing among the original
// prefix inputs. It still validates that listing's issued Resource/version.
fn client_keyed_left_source_matches(
  left : ClientKeyedLeftRead,
  source : @query.CapturedInputSource,
) -> Bool {
  if client_keyed_left_single_source_matches(left, source) {
    return true
  }
  if left.composed is Some(original) &&
    original.origin is SourceEffectOrigin(parent) {
    return physical_equal(original.keyed, left.acquisition) &&
      physical_equal(parent.keyed, left.acquisition) &&
      (match left.source {
        Some(bound) => physical_equal(bound, source)
        None =>
          original.host is Some(_) &&
          original.sources.any(value => physical_equal(value, source))
      }) &&
      client_keyed_left_available(left)
  }
  left.source is None &&
  left.composed is Some(original) &&
  original.sources.any(value => physical_equal(value, source)) &&
  client_composed_keyed_original_current(original)
}

///|
pub fn borrow_client_original_composed_keyed_ledger(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
  captures : @row_host.RowCapturedInputs,
  prefix~ : @resources.Reservation? = None,
) -> Result[@resources.Ledger, ClientModelReadPreparationIssue] {
  let owner = plan.owner
  guard plan.direct_sources() is Some(direct) &&
    client_captured_source_originals(captures) is Some(originals) &&
    sources.length() == originals.length() else {
    return Err(ForeignRun)
  }
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    client_compiled_run_matches(compiled, owner) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    keyed.program is KeyedEffect(effect) &&
    compiled.compilation is Effects(allowed) &&
    physical_equal(allowed.compilation.owner, effect) &&
    client_infer_occurrence_matches_keyed_source(plan.occurrence, keyed) &&
    @strategy.graph_keyed_model_plan_inputs_complete(
      owner.graph,
      plan.task,
      plan.source_ordinal,
    ) &&
    sources.length() == client_direct_acquisition_occurrence_count(direct) else {
    return Err(ForeignRun)
  }
  let identity = @checked.source_identity(@strategy.graph_program(owner.graph))
  for slot, source in sources {
    guard client_direct_acquisition_occurrence_at(direct, slot)
      is Some((stage, input, task)) &&
      @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
      @query.captured_source_matches(source, identity, preparation) &&
      @row_host.row_captured_inputs_source_at(captures, slot) is Some(actual) &&
      physical_equal(source, actual) else {
      return Err(ForeignRun)
    }
    if (
        originals[slot] is QuerySourceOriginal(_) &&
        !(client_direct_acquisition_binding_at(direct, slot)
        is Some(CaptureTask(selected)) &&
        selected == task)
      ) ||
      !client_keyed_source_origin_matches(
        owner,
        stage,
        input,
        task,
        source,
        originals[slot],
      ) {
      return Err(ForeignRun)
    }
  }
  // Liveness can reenter. The actual census after those callbacks owns the
  // loan; no usage snapshot or successful quote can replace this witness.
  if !@resources.original_ledger_preparation_available(scope.identity) ||
    !@row_host.row_captured_inputs_borrowed_available(captures, scope.ledger) ||
    (
      prefix is Some(original) &&
      !@resources.original_borrowed_reservation_available(
        scope.identity,
        scope.ledger,
        original,
      )
    ) {
    return Err(Resource(@resources.ChangedOriginalState))
  }
  Ok(scope.ledger)
}

///|
pub fn retain_client_original_composed_keyed_captures(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  rows : Array[@row_host.RowSourceCapture],
) -> Result[
  (
    @resources.Ledger,
    @row_host.RowCapturedInputs,
    Array[@query.CapturedInputSource],
  ),
  ClientModelReadPreparationIssue,
] {
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    @row_host.retain_row_captured_inputs(rows, scope.ledger, 100000)
    is Some(captures) else {
    return Err(ForeignRun)
  }
  let sources = []
  for row in rows {
    match @row_host.row_capture_source(row) {
      Ok(source) => sources.push(source)
      Err(_) => return Err(ForeignRun)
    }
  }
  borrow_client_original_composed_keyed_ledger(
    scope, compiled, definition, plan, keyed, sources, captures,
  ).map(ledger => (ledger, captures, sources))
}

///|
// Actual adopted Run inputs may share their Ledger with retained preparation
// and fixed control originals. Borrow each exact Row pair, not a pristine
// whole-Ledger census. Checked Source/graph/Scope binding remains above.
pub fn borrow_client_original_composed_keyed_captures(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  rows : Array[@row_host.RowSourceCapture],
) -> Result[
  (
    @resources.Ledger,
    @row_host.RowCapturedInputs,
    Array[@query.CapturedInputSource],
  ),
  ClientModelReadPreparationIssue,
] {
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) &&
    @row_host.borrow_row_captured_inputs(rows, scope.ledger, 100000)
    is Some(captures) else {
    return Err(ForeignRun)
  }
  let sources = []
  for row in rows {
    match @row_host.row_capture_source(row) {
      Ok(source) => sources.push(source)
      Err(_) => return Err(ForeignRun)
    }
  }
  borrow_client_original_composed_keyed_ledger(
    scope, compiled, definition, plan, keyed, sources, captures,
  ).map(ledger => (ledger, captures, sources))
}

///|
pub fn borrow_client_original_composed_keyed_input_captures(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  rows : Array[@row_host.RowCapturedInput],
  installed~ : Bool = true,
) -> Result[
  (
    @resources.Ledger,
    @row_host.RowCapturedInputs,
    Array[@query.CapturedInputSource],
  ),
  ClientModelReadPreparationIssue,
] {
  guard client_model_origin_matches(scope.origin, compiled, definition, plan) else {
    return Err(ForeignRun)
  }
  let captures = if installed {
    @row_host.borrow_row_captured_input_originals(rows, scope.ledger, 100000)
  } else {
    @row_host.retain_row_captured_input_originals(rows, scope.ledger, 100000)
  }
  guard captures is Some(captures) else { return Err(ForeignRun) }
  let sources = []
  for row in rows {
    guard @row_host.row_captured_input_source(row) is Some(source) else {
      return Err(ForeignRun)
    }
    sources.push(source)
  }
  borrow_client_original_composed_keyed_ledger(
    scope, compiled, definition, plan, keyed, sources, captures,
  ).map(ledger => (ledger, captures, sources))
}

///|
fn client_composed_keyed_original_current(
  value : ClientComposedKeyedOriginal,
) -> Bool {
  match value.origin {
    SourceEffectOrigin(_) =>
      return client_effect_keyed_composed_original_current(value)
    SourceReadOrigin(prepared, run, _) =>
      return client_compiled_run_matches(value.compiled, prepared) &&
        client_keyed_acquisition_matches_program(value.keyed, prepared) &&
        client_source_keyed_composed_prefix_current(value, run)
    ModelOrigin(_, _) => ()
  }
  let scope = client_composed_keyed_original_model_scope(value).unwrap()
  let plan = client_composed_keyed_original_model_plan(value).unwrap()
  client_model_origin_matches(
    scope.origin,
    value.compiled,
    value.definition,
    plan,
  ) &&
  client_composed_keyed_original_prefix_available(value) &&
  client_composed_keyed_original_output(value) is Some(_) &&
  value.host
  .map(host => {
    guard client_keyed_acquisition_coordinates(value.keyed)
      is Some((_, task, _)) else {
      return false
    }
    client_composed_keyed_host_inputs_match(
      host,
      plan,
      task,
      scope.ledger,
      value.sources,
      value.host_sources,
      value.inputs,
    )
  })
  .unwrap_or(true) &&
  value.sources.all(@query.captured_source_available) &&
  (match value.producers {
    NoProducers => true
    ProducerSlots(producers, _) =>
      producers.all(producer => {
        client_composed_keyed_producer_output(
          producer,
          scope,
          value.compiled,
          value.definition,
          plan,
          value.keyed,
          value.sources,
        )
        is Some(_)
      })
  }) &&
  @row_host.row_captured_inputs_borrowed_available(value.captures, scope.ledger) &&
  @resources.original_ledger_inventory_available(scope.identity)
}

///|
fn client_keyed_left_available(left : ClientKeyedLeftRead) -> Bool {
  @execution.producer_read_available(left.read) &&
  (match (left.source, left.composed) {
    (Some(_), None) => true
    (None, Some(original)) => client_composed_keyed_original_current(original)
    (Some(source), Some(original)) =>
      original.origin is SourceEffectOrigin(_) &&
      original.sources is [same] &&
      physical_equal(source, same) &&
      client_composed_keyed_original_current(original)
    _ => false
  })
}

///|
/// Assemble the SAME completed composed prefix on its retained Model Scope.
/// The original left already owns this private tuple. No caller Ledger,
/// copied Scope, reconstructed binding or new admission can replace it.
pub fn start_client_original_composed_keyed_lookup_input(
  left : ClientKeyedLeftRead,
  max_bytes : Int32,
  max_work : Int32,
) -> Result[ClientKeyedLookupInput, ClientKeyedRequestIssue] {
  guard left.source is None &&
    left.composed is Some(original) &&
    physical_equal(left.acquisition, original.keyed) &&
    client_composed_keyed_original_current(original) else {
    return Err(ForeignLeft)
  }
  // The legacy optional entrance authenticates exactly ONE captured child.
  // This composed left already authenticates its ordered MULTIPLE Sources,
  // completed producers and same recorded prefix above. Reusing the single-
  // child shape would refuse this genuine two-Source inventory. Keep that
  // other entrance unchanged; the existing allocator still debits this exact
  // retained Scope Ledger and preserves every consumed attempt on failure.
  start_client_keyed_lookup_input_owned(
    left,
    client_composed_keyed_original_ledger(original),
    max_bytes,
    max_work,
    None,
  )
}

///|
pub fn client_composed_keyed_lookup_matches_model_parent(
  lookup : ClientKeyedLookupInput,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  lookup.left.source is None &&
  lookup.left.composed is Some(original) &&
  physical_equal(original.compiled, compiled) &&
  physical_equal(original.definition, definition) &&
  client_composed_keyed_original_model_plan(original) is Some(model_plan) &&
  physical_equal(model_plan, plan) &&
  physical_equal(lookup.ledger, ledger) &&
  physical_equal(client_composed_keyed_original_ledger(original), ledger) &&
  physical_equal(original.keyed, lookup.left.acquisition) &&
  !lookup.closed &&
  client_composed_keyed_original_current(original)
}

///|
pub fn client_composed_keyed_request_matches_model_parent(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  client_keyed_request_matches_acquisition(request, request.left.acquisition) &&
  request.assembly_accounting is Some(lookup) &&
  physical_equal(request.left, lookup.left) &&
  lookup.selected_request is Some(selected) &&
  physical_equal(selected, request) &&
  lookup.selected_index == Some(-1) &&
  request.row == keyed_lookup_next_original_row(lookup) &&
  request.attempts == 0L &&
  !request.io_complete &&
  lookup.completed is None &&
  lookup.copying is None &&
  lookup.preparation is None &&
  client_composed_keyed_lookup_matches_model_parent(
    lookup, compiled, definition, plan, ledger,
  ) &&
  lookup.left.composed is Some(original) &&
  @row_host.row_captured_inputs_borrowed_available(original.captures, ledger) &&
  client_composed_keyed_original_prefix_available(original) &&
  client_composed_keyed_reservation_available(original, lookup.reservation)
}

///|
// An already-entered child retains this SAME assembly/left/Scope identity
// after its selected slot advances or its IO attempt is observed. This does
// not authorize another request or another physical attempt.
pub fn client_composed_keyed_request_retained_model_parent(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  client_keyed_request_matches_acquisition(request, request.left.acquisition) &&
  request.assembly_accounting is Some(lookup) &&
  physical_equal(request.left, lookup.left) &&
  client_composed_keyed_lookup_matches_model_parent(
    lookup, compiled, definition, plan, ledger,
  )
}

///|
// Once the Model task commits, its execution reads are gone. A ContentRef
// already issued for this response still borrows the confirmed holding and
// the original Source inventory. This check never selects a new request.
pub fn client_composed_keyed_content_matches_model_parent(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Bool {
  if request.left.composed is Some(original) &&
    original.host is Some(host) &&
    @strategy.captured_task_completed(
      @strategy.captured_effect_run_dag(host),
      plan.task,
    ) {
    return request.io_complete &&
      request.assembly_accounting is Some(lookup) &&
      physical_equal(lookup.left, request.left) &&
      physical_equal(original.compiled, compiled) &&
      physical_equal(original.definition, definition) &&
      physical_equal(lookup.ledger, ledger) &&
      client_composed_keyed_original_model_plan(original) is Some(selected) &&
      physical_equal(selected, plan) &&
      client_composed_keyed_retained_observation_sources_match(
        lookup,
        plan.occurrence,
        original.sources,
      )
  }
  client_composed_keyed_request_retained_model_parent(
    request, compiled, definition, plan, ledger,
  )
}

///|
// Actual completed-left length, not a checked estimate or the later Model
// output count. Repeated keys use existing rows without allocating a second
// physical child; one row can select at most its one original request slot.
pub fn client_composed_keyed_request_model_rows(
  request : ClientKeyedRequest,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
) -> Int32? {
  guard client_composed_keyed_request_retained_model_parent(
    request, compiled, definition, plan, ledger,
  ) else {
    return None
  }
  let rows = @execution.producer_read_row_count(request.left.read)
  guard request.row >= 0 &&
    request.row < rows &&
    client_composed_keyed_request_retained_model_parent(
      request, compiled, definition, plan, ledger,
    ) else {
    return None
  }
  Some(rows)
}

///|
pub fn client_composed_keyed_lookup_sources_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  guard lookup.left.source is None &&
    lookup.left.composed is Some(original) &&
    physical_equal(original.keyed, lookup.left.acquisition) &&
    physical_equal(
      lookup.ledger,
      client_composed_keyed_original_ledger(original),
    ) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) &&
    sources.length() == original.sources.length() &&
    client_composed_keyed_original_current(original) else {
    return false
  }
  for index, source in sources {
    if !physical_equal(source, original.sources[index]) {
      return false
    }
  }
  true
}

///|
// The already-admitted observation is retained provenance, never an
// execution read of the earlier keyed prefix. Its original Scope, response
// holding and Source custody must still be retained after that task commits.
fn client_composed_keyed_retained_observation_sources_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.source is None &&
    lookup.left.composed is Some(original) &&
    original.host is Some(host) &&
    physical_equal(original.keyed, lookup.left.acquisition) &&
    physical_equal(
      lookup.ledger,
      client_composed_keyed_original_ledger(original),
    ) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_keyed_source(occurrence, original.keyed) &&
    sources.length() == original.sources.length() &&
    lookup.identity is Some(_) &&
    lookup.holding is Some(holding) &&
    !@resources.reservation_open(lookup.reservation) &&
    client_composed_keyed_retained_scope_current(
      client_composed_keyed_original_model_scope(original).unwrap(),
      original.compiled,
      original.definition,
      original_plan,
      lookup.ledger,
      holding,
    ) else {
    return false
  }
  if !physical_equal(sources, original.sources) {
    for index, source in sources {
      if !physical_equal(source, original.sources[index]) {
        return false
      }
    }
  }
  if !client_composed_keyed_host_source_inventory_match(
      host,
      original_plan,
      lookup.ledger,
      sources,
      original.host_sources,
    ) {
    return false
  }
  // Source current callbacks may reenter retirement. Retain this SAME holding
  // and original scope afterwards, without asking a consumed port for a read.
  !lookup.closed &&
  lookup.left.lookup_issue is None &&
  lookup.holding.map(actual => physical_equal(actual, holding)).unwrap_or(false) &&
  client_composed_keyed_retained_scope_current(
    client_composed_keyed_original_model_scope(original).unwrap(),
    original.compiled,
    original.definition,
    original_plan,
    lookup.ledger,
    holding,
  )
}

///|
fn client_keyed_lookup_task_completed(lookup : ClientKeyedLookupInput) -> Bool {
  guard lookup.left.composed is Some(original) &&
    original.host is Some(host) &&
    client_keyed_acquisition_coordinates(original.keyed) is Some((_, task, _)) else {
    return false
  }
  @strategy.captured_task_completed(
    @strategy.captured_effect_run_dag(host),
    task,
  )
}

///|
fn client_model_keyed_observation_sources_match(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  if client_keyed_lookup_task_completed(lookup) {
    client_composed_keyed_retained_observation_sources_match(
      lookup, occurrence, sources,
    )
  } else {
    client_composed_keyed_lookup_sources_match(lookup, occurrence, sources) &&
    client_keyed_lookup_input_identity(lookup) is Some(_)
  }
}

///|
// Exact existing response holding on its original live Model census. This is
// only retained provenance: zero bytes do not erase a live holding, and a
// foreign Ledger or released holding cannot replace this original obligation.
fn client_composed_keyed_retained_scope_current(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
  holding : @resources.Holding,
) -> Bool {
  physical_equal(scope.ledger, ledger) &&
  @resources.holding_available(ledger, holding) &&
  client_model_read_scope_live(scope, compiled, definition, plan)
}

///|
// Same-package Source closure borrows a Root only through the lookup that
// consumed that exact provider result. A matching Source observation alone
// cannot discharge its pending enclosing Stage.
fn client_composed_keyed_lookup_has_source_producer(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  sources : Array[@query.CapturedInputSource],
  slot : Int32,
) -> Bool {
  // Immutable correspondence here; the admission's final keyed boundary below
  // the Source callbacks checks the whole live lookup once. Do not repeat that
  // callbackful whole-inventory check for every source in this same walk.
  guard lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    (
      client_infer_occurrence_matches_plan(occurrence, original_plan) ||
      (
        client_keyed_lookup_task_completed(lookup) &&
        client_infer_occurrence_matches_keyed_source(occurrence, original.keyed)
      )
    ) &&
    sources.length() == original.sources.length() else {
    return false
  }
  if original.host is Some(host) {
    guard sources.get(slot) is Some(source) &&
      original.sources.get(slot) is Some(actual) &&
      physical_equal(source, actual) &&
      original_plan.direct_sources() is Some(direct) &&
      client_direct_acquisition_occurrence_at(direct, slot)
      is Some((_, _, task)) else {
      return false
    }
    // This is the already-committed original Source Unit in the same Host,
    // not a new completed producer manufactured from its earlier raw capture.
    return @strategy.captured_task_completed(
      @strategy.captured_effect_run_dag(host),
      task,
    )
  }
  // The enclosing admission checks the complete vector after all callbacks.
  // This iteration binds only its exact original slot, never another Source.
  guard sources.get(slot) is Some(source) &&
    original.sources.get(slot) is Some(actual) &&
    physical_equal(source, actual) &&
    client_composed_keyed_indexed_producer(original.producers, slot)
    is Some(producer) else {
    return false
  }
  client_composed_keyed_producer_output(
    producer,
    client_composed_keyed_original_model_scope(original).unwrap(),
    original.compiled,
    original.definition,
    client_composed_keyed_original_model_plan(original).unwrap(),
    original.keyed,
    sources,
  )
  is Some(_)
}

///|
pub fn client_composed_keyed_lookup_sources(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
) -> Array[@query.CapturedInputSource]? {
  guard lookup.left.composed is Some(original) &&
    client_composed_keyed_lookup_sources_match(
      lookup,
      occurrence,
      original.sources,
    ) &&
    client_keyed_lookup_input_identity(lookup) is Some(_) else {
    return None
  }
  Some(original.sources.copy())
}

///|
/// Match the single original Result port retained by the direct Host input
/// entrance. Its complete Source ancestry is checked independently by the
/// enclosing lookup; ancestry count is not the managed producer-port count.
/// This immutable comparison performs no availability callback or new borrow.
pub fn client_composed_keyed_lookup_result_input_matches(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  read : @execution.ProducerRead,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    original.host is Some(_) &&
    original.direct_output is Some(_) &&
    original.completed is None &&
    original.inputs.length() == 1 &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) else {
    return false
  }
  @execution.producer_read_same_binding(read, original.inputs[0].2)
}

///|
/// Match the actual producer retained by this keyed lookup, not the raw
/// acquisition before its checked filter/projection. Equal rows, target or
/// logical identity cannot replace the original completed occurrence.
pub fn client_composed_keyed_lookup_source_read_matches(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  slot : Int32,
  read : @execution.ProducerRead,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) &&
    original.sources.get(slot) is Some(source) else {
    return false
  }
  if original.host is Some(host) && original.completed is Some(_) {
    // The installed DAG already lent the checked Result to the keyed prefix.
    // Use that same pending input instead of its earlier Source capture.
    return @execution.producer_read_input_index(read) == slot &&
      original.inputs.any(input => {
        @execution.producer_read_same_binding(read, input.2) &&
        @strategy.captured_keyed_prefix_input_matches(
          @strategy.captured_effect_run_dag(host),
          original_plan.task,
          input.0,
          input.1,
          read,
        )
      })
  }
  let matched = match
    client_composed_keyed_indexed_producer(original.producers, slot) {
    None => @query.captured_source_matches_segment_input(source, read)
    Some(producer) =>
      client_composed_keyed_producer_output(
        producer,
        client_composed_keyed_original_model_scope(original).unwrap(),
        original.compiled,
        original.definition,
        client_composed_keyed_original_model_plan(original).unwrap(),
        original.keyed,
        original.sources,
      )
      .map(output => {
        @execution.producer_read_matches_completed_output(read, output)
      })
      .unwrap_or(false)
  }
  // The enclosing ordered-vector entry already checked the complete lookup;
  // its existing join receiver checks current again after these read callbacks.
  // Do not repeat the whole Source/producer inventory for every input port.
  matched
}

///|
/// Match a supplied Whole Source port to the SAME retained capture. A Source
/// that already executed a checked producer must still supply that producer's
/// Result through the existing RelationRead path, never its earlier raw input.
pub fn client_composed_keyed_lookup_source_supplied_read_matches(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
  slot : Int32,
  read : @execution.SuppliedRelationRead,
) -> Bool {
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(original_plan) &&
    client_infer_occurrence_matches_plan(occurrence, original_plan) &&
    original.sources.get(slot) is Some(source) &&
    (if original.host is Some(host) && original.completed is Some(_) {
      @strategy.source_input_dag_matches_read_at(
        @strategy.captured_effect_run_dag(host),
        read,
        original_plan.task,
      )
    } else {
      true
    }) &&
    client_composed_keyed_indexed_producer(original.producers, slot) is None &&
    @query.captured_source_original_input_read(source) is Some(expected) &&
    @execution.supplied_relation_read_same_binding(read, expected) &&
    @execution.supplied_relation_read_available(read) else {
    return false
  }
  // The original Source/read current callbacks can reenter cleanup. They
  // cannot leave this returned port usable after retiring the lookup owner.
  !lookup.closed && lookup.left.lookup_issue is None
}

///|
/// Borrow the SAME completed root proofs for the existing checked DAG. The
/// prefix remains their execution/reservation/cleanup owner; this does not
/// issue a completion, replay a Source or grant a consumer port.
pub fn client_composed_keyed_lookup_source_results(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
) -> Array[
  (
    Int32,
    @execution.GeneratedSequence,
    Array[(Int32, Int32, @execution.ProducerRead)],
    @execution.CompletedSegmentInputs,
  ),
]? {
  guard !lookup.closed &&
    lookup.left.composed is Some(original) &&
    client_composed_keyed_lookup_sources_match(
      lookup,
      occurrence,
      original.sources,
    ) else {
    return None
  }
  let results : Array[
    (
      Int32,
      @execution.GeneratedSequence,
      Array[(Int32, Int32, @execution.ProducerRead)],
      @execution.CompletedSegmentInputs,
    ),
  ] = []
  match original.producers {
    NoProducers => ()
    ProducerSlots(producers, _) =>
      for producer in producers {
        guard client_composed_keyed_producer_output(
            producer,
            client_composed_keyed_original_model_scope(original).unwrap(),
            original.compiled,
            original.definition,
            client_composed_keyed_original_model_plan(original).unwrap(),
            original.keyed,
            original.sources,
          )
          is Some(_) else {
          return None
        }
        results.push(
          (
            producer.task,
            producer.sequence,
            producer.inputs.copy(),
            producer.completed,
          ),
        )
      }
  }
  if !client_composed_keyed_original_current(original) {
    return None
  }
  Some(results)
}

///|
// Source request ordinals omit imported Results. Both the active lookup and
// its completed provenance use the declared port on the same original owner.
// This projection alone conveys neither a read nor evidence of completion.
fn ClientKeyedAcquisition::composed_model_input_slot(self : Self) -> Int32? {
  let subject = @checked.source_execution_subject(self.check)
  let pipeline = @lower.pipeline(@lower.bound_preparation(self.owner))
  match
    @pipeline.lookup(
      pipeline,
      @acquisition.declaration(subject.source).input_name,
    ) {
    Some(@pipeline.Input(index)) => Some(index)
    _ => None
  }
}

///|
pub fn client_composed_keyed_lookup_prefix_work(
  lookup : ClientKeyedLookupInput,
  occurrence : ClientInferOccurrence,
) -> Int64? {
  guard lookup.left.composed is Some(original) &&
    client_composed_keyed_lookup_sources_match(
      lookup,
      occurrence,
      original.sources,
    ) else {
    return None
  }
  Some(original.prefix_work)
}

///|
// Bind the actual external prefix ports in operation order. The graph, not
// source names or caller coordinates, selects each original captured producer.
pub fn prepare_client_original_composed_keyed_inputs(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
  captures : @row_host.RowCapturedInputs,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  producers~ : Array[ClientComposedKeyedProducer] = [],
  host~ : @strategy.CapturedEffectRunDAG? = None,
) -> Result[
  Array[(Int32, Int32, @execution.ProducerRead)],
  ClientKeyedRequestIssue,
] {
  guard borrow_client_original_composed_keyed_ledger(
      scope, compiled, definition, plan, keyed, sources, captures,
    )
    is Ok(_) &&
    physical_equal(@execution.generated_sequence_owner(sequence), keyed.owner) else {
    return Err(ForeignLeft)
  }
  let graph = match host {
    None => plan.owner.graph
    Some(host) => {
      let run = @strategy.captured_effect_run_dag(host)
      guard producers.is_empty() &&
        @strategy.captured_effect_run_matches_preparation(
          host,
          run,
          plan.owner.graph,
        ) &&
        physical_equal(@strategy.captured_dag_ledger(run), scope.ledger) &&
        @strategy.captured_effect_keyed_inputs_ready(
          host,
          plan.task,
          plan.source_ordinal,
        ) else {
        return Err(ForeignLeft)
      }
      @strategy.captured_dag_graph(run)
    }
  }
  guard client_composed_keyed_index_producers(
      producers,
      sources.length(),
      @strategy.graph_task_count(graph),
    )
    is Some(producer_index) else {
    return Err(ForeignLeft)
  }
  let inputs : Array[(Int32, Int32, @execution.ProducerRead)] = []
  let used : Array[Int32] = []
  for position in 0..<@execution.generated_sequence_step_count(sequence) {
    let step = @execution.generated_sequence_step_index_at(sequence, position).unwrap()
    let node = @lower.node_at(@lower.bound_preparation(keyed.owner), step).unwrap()
    for port in 0..<@lower.node_input_count(node) {
      let target = @lower.node_input_target(node, port).unwrap()
      if target is @pipeline.Step(previous) && previous < step {
        continue
      }
      let mut edge_index = None
      for index in 0..<@strategy.graph_data_count(graph) {
        let edge = @strategy.graph_data_at(graph, index).unwrap()
        if @strategy.data_edge_consumer(edge) != plan.task {
          continue
        }
        let source_input = @strategy.data_edge_input(edge)
        if target == @pipeline.Input(source_input) {
          if edge_index is Some(_) {
            return Err(ForeignLeft)
          }
          edge_index = Some(index)
        }
      }
      // An imported Result must come from the pending task's exact edge.
      // A Whole Source in this task has a supplied port, not a producer edge.
      if host is Some(host) && edge_index is Some(index) {
        guard target is @pipeline.Input(input) &&
          @strategy.captured_effect_keyed_edge_input(
            host,
            plan.task,
            max_entries,
            max_name_bytes,
            input_index=input,
            model_step=plan.source_ordinal,
            data_index=index,
          )
          is Ok(read) else {
          return Err(ForeignLeft)
        }
        inputs.push((step, port, read))
        continue
      }
      let mut selected = edge_index.map(index => {
        @strategy.data_edge_producer(
          @strategy.graph_data_at(graph, index).unwrap(),
        )
      })
      if target is @pipeline.Input(index) {
        for slot in 0..<sources.length() {
          if @row_host.row_captured_inputs_source_original_at(captures, slot)
            is Some(original) &&
            @acquisition.source_acquisition_input(original) ==
            @pipeline.Input(index) &&
            physical_equal(
              @acquisition.source_acquisition_pipeline(original),
              @lower.pipeline(@lower.bound_preparation(keyed.owner)),
            ) {
            if selected is Some(_) {
              return Err(ForeignLeft)
            }
            selected = Some(slot)
          }
        }
      }
      guard selected is Some(task) &&
        !used.contains(task) &&
        task < sources.length() else {
        return Err(ForeignLeft)
      }
      let whole = @row_host.row_captured_inputs_source_original_at(
          captures, task,
        )
        is Some(_)
      if host is Some(host) {
        guard whole &&
          target is @pipeline.Input(input) &&
          @strategy.captured_source_input_original_matches(
            @strategy.captured_effect_run_dag(host),
            plan.task,
            input,
            sources[task],
          ) else {
          return Err(ForeignLeft)
        }
      } else if !whole && task != inputs.length() {
        return Err(ForeignLeft)
      }
      let bound = match
        (if whole &&
          client_composed_keyed_indexed_producer(producer_index, task)
          is Some(selected) {
          guard client_composed_keyed_producer_output(
              selected, scope, compiled, definition, plan, keyed, sources,
            )
            is Some(output) else {
            return Err(ForeignLeft)
          }
          match target {
            @pipeline.Input(index) =>
              @execution.bind_completed_input(
                keyed.owner,
                index,
                @execution.generated_sequence_owner(selected.sequence),
                output,
              ).map_err(issue => @query.CapturedSourceIssue::Binding(issue))
            _ => return Err(ForeignLeft)
          }
        } else if whole {
          @query.bind_captured_source_operation(
            sources[task],
            keyed.owner,
            step,
            port,
          )
        } else {
          match target {
            @pipeline.Input(index) =>
              @query.bind_captured_source(sources[task], keyed.owner, index)
            _ =>
              @query.bind_captured_source_operation(
                sources[task],
                keyed.owner,
                step,
                port,
              )
          }
        }) {
        Ok(value) => value
        Err(issue) => return Err(Capture(issue))
      }
      let read = match
        @execution.prepare_producer_read(
          keyed.owner,
          bound,
          max_entries,
          max_name_bytes,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Read(issue))
      }
      inputs.push((step, port, read))
      used.push(task)
    }
  }
  guard (host is Some(_) || inputs.length() == sources.length()) &&
    borrow_client_original_composed_keyed_ledger(
      scope, compiled, definition, plan, keyed, sources, captures,
    )
    is Ok(_) else {
    return Err(ForeignLeft)
  }
  Ok(inputs)
}

///|
// Called only with the existing Local prefix's actual output and the exact
// reads retained by that execution. A copied row set or equal Program cannot
// substitute for its original completed segment receipt.
pub fn prepare_client_original_composed_keyed_left(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  sources : Array[@query.CapturedInputSource],
  captures : @row_host.RowCapturedInputs,
  sequence : @execution.GeneratedSequence,
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
  output : @execution.CompletedOutput,
  prefix : @resources.Reservation,
  prefix_work : Int64,
  max_entries : Int32,
  max_name_bytes : Int32,
  producers~ : Array[ClientComposedKeyedProducer] = [],
  host~ : @strategy.CapturedEffectRunDAG? = None,
  host_sources~ : Array[ClientDirectSourceOriginal] = [],
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let _ = match
    borrow_client_original_composed_keyed_ledger(
      scope,
      compiled,
      definition,
      plan,
      keyed,
      sources,
      captures,
      prefix=Some(prefix),
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignLeft)
  }
  guard prefix_work >= 0L &&
    (if host is Some(original) {
      client_composed_keyed_host_inputs_match(
        original,
        plan,
        plan.task,
        scope.ledger,
        sources,
        host_sources,
        inputs,
      )
    } else {
      inputs.length() == sources.length()
    }) &&
    physical_equal(@execution.generated_sequence_owner(sequence), keyed.owner) &&
    @execution.retain_completed_segment_inputs(
      output, sequence, inputs, max_entries,
    )
    is Some(completed) else {
    return Err(ForeignLeft)
  }
  guard client_composed_keyed_index_producers(
      producers,
      sources.length(),
      @strategy.graph_task_count(plan.owner.graph),
    )
    is Some(producer_index) else {
    return Err(ForeignLeft)
  }
  for (_, _, read) in (if host is None { inputs } else { [] }) {
    let mut matches = 0
    for slot, source in sources {
      let selected = client_composed_keyed_indexed_producer(
        producer_index, slot,
      )
      let matched = match selected {
        None => @query.captured_source_matches_segment_input(source, read)
        Some(producer) =>
          client_composed_keyed_producer_output(
            producer, scope, compiled, definition, plan, keyed, sources,
          )
          is Some(output) &&
          @execution.producer_read_matches_completed_output(read, output)
      }
      if matched {
        matches += 1
      }
    }
    if matches != 1 {
      return Err(ForeignLeft)
    }
  }
  let bound = match
    @execution.bind_completed_operation_input(
      keyed.owner,
      @acquisition.keyed_join_step(keyed.binding.join),
      0,
      keyed.owner,
      output,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignLeft)
  }
  let read = match
    @execution.prepare_producer_read(
      keyed.owner,
      bound,
      max_entries,
      max_name_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  let original = {
    origin: ModelOrigin(scope, plan),
    compiled,
    definition,
    keyed,
    sources: sources.copy(),
    captures,
    sequence,
    inputs: inputs.copy(),
    completed: Some(completed),
    direct_output: None,
    prefix: Some(prefix),
    prefix_work,
    producers: producer_index,
    host,
    host_sources,
  }
  guard client_composed_keyed_original_current(original) &&
    borrow_client_original_composed_keyed_ledger(
      scope,
      compiled,
      definition,
      plan,
      keyed,
      sources,
      captures,
      prefix=Some(prefix),
    )
    is Ok(_) else {
    return Err(ForeignLeft)
  }
  Ok({
    acquisition: keyed,
    source: None,
    composed: Some(original),
    read,
    requests: 0L,
    attempts: 0L,
    request_bytes: 0L,
    response_bytes: 0L,
    decoded_bytes: 0L,
    started_ms: None,
    observed_ms: 0L,
    lookup_issue: None,
    assembly_started: false,
  })
}

///|
/// Match only the actual predecessor reads of this original Effect DAG. The
/// complete direct Source inventory remains independently retained; one joined
/// Result input is not recast as one of those raw Source observations.
pub fn client_composed_keyed_host_inputs_match(
  host : @strategy.CapturedEffectRunDAG,
  plan : ClientInferPlanGraph,
  task : Int32,
  ledger : @resources.Ledger,
  sources : Array[@query.CapturedInputSource],
  originals : Array[ClientDirectSourceOriginal],
  inputs : Array[(Int32, Int32, @execution.ProducerRead)],
) -> Bool {
  let run = @strategy.captured_effect_run_dag(host)
  !inputs.is_empty() &&
  client_composed_keyed_host_source_inventory_match(
    host, plan, ledger, sources, originals,
  ) &&
  inputs.all(input => {
    let (step, port, read) = input
    if @strategy.captured_keyed_prefix_input_matches(
        run, task, step, port, read,
      ) {
      return true
    }
    let owner = plan.occurrence.preparation
    guard @execution.producer_read_matches_operation_input(
        read, owner, step, port,
      ) &&
      @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) else {
      return false
    }
    @strategy.captured_dag_graph(run)
    .supplied_slots_iter()
    .any(slot => {
      slot.consumer == task &&
      (match @strategy.local_input_slot_origin(slot) {
        @execution.OperationOperand(original_step, original_port) =>
          original_step == step && original_port == port
        @execution.DeclaredInput(index) =>
          @lower.node_input_target(node, port) == Some(@pipeline.Input(index))
      }) &&
      sources.any(source => {
        @query.captured_source_matches_segment_input(source, read) &&
        @strategy.captured_source_input_original_matches(
          run,
          task,
          slot.input,
          source,
        )
      })
    })
  })
}

///|
pub fn client_captured_source_originals(
  captures : @row_host.RowCapturedInputs,
) -> Array[ClientDirectSourceOriginal]? {
  let originals = []
  for slot in 0..<@row_host.row_captured_inputs_count(captures) {
    if @row_host.row_captured_inputs_source_original_at(captures, slot)
      is Some(original) {
      originals.push(WholeSourceOriginal(original))
    } else if @row_host.row_captured_input_requirement_at(captures, slot)
      is Some(requirement) {
      originals.push(QuerySourceOriginal(requirement))
    } else {
      return None
    }
  }
  Some(originals)
}

///|
fn client_keyed_source_origin_matches(
  owner : PreparedClientProgram,
  stage : Int32,
  input : Int32,
  task : Int32,
  source : @query.CapturedInputSource,
  original : ClientDirectSourceOriginal,
) -> Bool {
  match original {
    WholeSourceOriginal(acquisition) =>
      client_source_acquisition_matches_program(
        owner, stage, input, acquisition,
      ) &&
      @query.captured_source_matches_input_acquisition(source, acquisition)
    QuerySourceOriginal(requirement) => {
      let sequence = @planning.query_material_owner(
        @planning.query_requirement_material(requirement),
      )
      @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
      client_query_requirement_matches_program(owner, stage, input, requirement) &&
      physical_equal(@query.query_sequence_owner(sequence), preparation) &&
      @query.captured_source_matches_query(source, sequence)
    }
  }
}

///|
// The original Source slots remain custody after a consumer commits and clears
// its execution-read cache. This observes the same Source owners, not another
// keyed read or a reconstructed Result.
fn client_composed_keyed_host_source_inventory_match(
  host : @strategy.CapturedEffectRunDAG,
  plan : ClientInferPlanGraph,
  ledger : @resources.Ledger,
  sources : Array[@query.CapturedInputSource],
  originals : Array[ClientDirectSourceOriginal],
) -> Bool {
  let run = @strategy.captured_effect_run_dag(host)
  guard @strategy.captured_effect_run_matches_preparation(
      host,
      run,
      plan.owner.graph,
    ) &&
    physical_equal(@strategy.captured_dag_ledger(run), ledger) &&
    plan.direct_sources() is Some(direct) &&
    client_direct_acquisition_occurrence_count(direct) == sources.length() &&
    originals.length() == sources.length() else {
    return false
  }
  for slot, source in sources {
    guard client_direct_acquisition_occurrence_at(direct, slot)
      is Some((stage, input, task)) &&
      originals.get(slot) is Some(original) &&
      client_keyed_source_origin_matches(
        plan.owner,
        stage,
        input,
        task,
        source,
        original,
      ) else {
      return false
    }
    if original is QuerySourceOriginal(_) {
      if !@strategy.captured_task_source_original_matches(run, task, source) {
        return false
      }
      continue
    }
    guard original is WholeSourceOriginal(original) &&
      @query.captured_source_original_input_read(source) is Some(read) &&
      (if task == plan.task {
        @acquisition.source_acquisition_input(original) is @pipeline.Input(port) &&
        @strategy.captured_source_input_original_matches(
          run,
          task,
          port,
          source,
          after_completion=@strategy.captured_task_completed(run, task),
        )
      } else {
        @strategy.source_input_dag_retains_completed_read_at(run, read, task)
      }) else {
      return false
    }
  }
  true
}

///|
/// Only the exact DAG that supplied the prefix's original completed reads can
/// consume this lookup. Equal compilation, rows or Source CIDs are insufficient.
pub fn client_composed_keyed_lookup_matches_host(
  lookup : ClientKeyedLookupInput,
  host : @strategy.CapturedEffectRunDAG,
) -> Bool {
  lookup.left.composed
  .map(original => {
    original.host.map(actual => physical_equal(actual, host)).unwrap_or(false) &&
    client_composed_keyed_original_current(original)
  })
  .unwrap_or(false)
}

///|
fn client_composed_keyed_original_prefix_available(
  original : ClientComposedKeyedOriginal,
) -> Bool {
  if original.origin is SourceEffectOrigin(bound) && original.host is None {
    return original.prefix is None &&
      original.completed is None &&
      client_effect_keyed_original_available(bound)
  }
  match original.prefix {
    Some(prefix) =>
      client_composed_keyed_reservation_available(original, prefix)
    None =>
      original.host is Some(_) &&
      original.direct_output is Some(_) &&
      original.completed is None &&
      client_composed_keyed_original_identity(original) is Some(identity) &&
      @resources.original_ledger_inventory_available(identity)
  }
}

///|
fn client_composed_keyed_reservation_available(
  original : ClientComposedKeyedOriginal,
  reservation : @resources.Reservation,
) -> Bool {
  let ledger = client_composed_keyed_original_ledger(original)
  match client_composed_keyed_original_identity(original) {
    Some(identity) =>
      @resources.original_borrowed_reservation_available(
        identity, ledger, reservation,
      )
    None => @resources.reservation_available(ledger, reservation)
  }
}

///|
// A real completed prefix and a directly borrowed imported Result are distinct
// original proofs. The direct branch claims no sequence execution or work.
fn client_composed_keyed_original_output(
  original : ClientComposedKeyedOriginal,
) -> @execution.CompletedOutput? {
  if original.origin is SourceEffectOrigin(_) && original.host is None {
    guard original.direct_output is Some(output) &&
      original.inputs is [(_, _, read)] &&
      original.sources is [source] &&
      @query.captured_source_matches_segment_input(source, read) &&
      @execution.producer_read_matches_completed_output(read, output) else {
      return None
    }
    return Some(output)
  }
  match (original.completed, original.direct_output) {
    (Some(completed), None) =>
      @execution.completed_segment_inputs_output(
        completed,
        original.sequence,
        original.inputs,
      )
    (None, Some(output)) => {
      guard original.host is Some(host) &&
        original.inputs.length() == 1 &&
        client_keyed_acquisition_coordinates(original.keyed)
        is Some((_, task, _)) &&
        client_composed_keyed_host_inputs_match(
          host,
          client_composed_keyed_original_model_plan(original).unwrap(),
          task,
          client_composed_keyed_original_ledger(original),
          original.sources,
          original.host_sources,
          original.inputs,
        ) &&
        @execution.producer_read_matches_completed_output(
          original.inputs[0].2,
          output,
        ) else {
        return None
      }
      Some(output)
    }
    _ => None
  }
}

///|
/// Borrow the Lookup Task's completed left input from the checked receiving
/// operand. The Model scope authenticates this use of its Source evidence.
pub fn prepare_client_original_composed_keyed_host_input_left(
  scope : ClientModelReadScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  keyed : ClientKeyedAcquisition,
  rows : Array[@row_host.RowCapturedInput],
  host : @strategy.CapturedEffectRunDAG,
  sequence : @execution.GeneratedSequence,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[ClientKeyedLeftRead, ClientKeyedRequestIssue] {
  let run = @strategy.captured_effect_run_dag(host)
  let graph = @strategy.captured_dag_graph(run)
  guard client_keyed_acquisition_coordinates(keyed) is Some((_, task, join)) &&
    physical_equal(@execution.generated_sequence_owner(sequence), keyed.owner) &&
    bound_client_keyed_source_port(keyed, graph) is Some((acquisition, _, _)) else {
    return Err(ForeignLeft)
  }
  let (ledger, captures, sources) = match
    borrow_client_original_composed_keyed_input_captures(
      scope,
      compiled,
      definition,
      plan,
      keyed,
      rows,
      installed=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignLeft)
  }
  guard @strategy.borrow_bound_keyed_left_input(
      run,
      acquisition,
      max_entries,
      max_name_bytes,
      borrow_managed~,
    )
    is Ok(read) &&
    @execution.producer_read_original_output(read) is Some(output) &&
    client_captured_source_originals(captures) is Some(originals) else {
    return Err(ForeignLeft)
  }
  let inputs = [(join, 0, read)]
  guard client_composed_keyed_host_inputs_match(
    host, plan, task, ledger, sources, originals, inputs,
  ) else {
    return Err(ForeignLeft)
  }
  let original : ClientComposedKeyedOriginal = {
    origin: ModelOrigin(scope, plan),
    compiled,
    definition,
    keyed,
    sources,
    captures,
    // Only contracts/physical owner are borrowed from this original sequence.
    // completed=None records that it did not execute to produce this input.
    sequence,
    inputs,
    completed: None,
    direct_output: Some(output),
    prefix: None,
    prefix_work: 0L,
    producers: NoProducers,
    host: Some(host),
    host_sources: originals,
  }
  guard client_composed_keyed_original_current(original) else {
    return Err(ForeignLeft)
  }
  Ok({
    acquisition: keyed,
    source: None,
    composed: Some(original),
    read,
    requests: 0L,
    attempts: 0L,
    request_bytes: 0L,
    response_bytes: 0L,
    decoded_bytes: 0L,
    started_ms: None,
    observed_ms: 0L,
    lookup_issue: None,
    assembly_started: false,
  })
}
