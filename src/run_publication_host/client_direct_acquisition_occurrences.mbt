///|
priv enum ClientDirectAcquisitionProgramOwner {
  DirectPure(PreparedClientProgram)
  DirectEffect(PreparedClientEffectComputation)
}

///|
/// A checked direct input either completes the original capture task or
/// supplies a physical input port. The declaration ordinal is not a port.
#derive(Eq, Debug)
pub(all) enum ClientDirectAcquisitionBinding {
  CaptureTask(Int32)
  SupplyPort(Int32, Int32)
}

///|
fn ClientDirectAcquisitionBinding::task(self : Self) -> Int32 {
  match self {
    CaptureTask(task) | SupplyPort(task, _) => task
  }
}

///|
/// Checked acquisition coordinates only. The original Effect owner is retained;
/// this inventory grants neither a physical read nor completion authority.
struct ClientDirectAcquisitionOccurrences {
  program : ClientDirectAcquisitionProgramOwner
  checks : Array[@checked.SourceExecution]
  bindings : Array[ClientDirectAcquisitionBinding]
}

///|
pub(all) enum ClientDirectAcquisitionOccurrenceIssue {
  InvalidLimits
  WorkLimit
  ForeignRequest
  UnsupportedShape
  DuplicateCapture
  MissingCapture
}

///|
pub fn select_client_direct_acquisition_occurrences(
  prepared : PreparedClientProgram,
  max_work : Int32,
) -> Result[
  ClientDirectAcquisitionOccurrences,
  ClientDirectAcquisitionOccurrenceIssue,
] {
  select_client_direct_acquisition_occurrences_owned(
    DirectPure(prepared),
    prepared,
    Ref(max_work),
  )
}

///|
pub fn select_client_effect_direct_acquisition_occurrences(
  prepared : PreparedClientEffectComputation,
  max_work : Int32,
) -> Result[
  ClientDirectAcquisitionOccurrences,
  ClientDirectAcquisitionOccurrenceIssue,
] {
  select_client_direct_acquisition_occurrences_owned(
    DirectEffect(prepared),
    client_effect_program_view(prepared),
    Ref(max_work),
  )
}

///|
fn select_client_direct_acquisition_occurrences_owned(
  retained : ClientDirectAcquisitionProgramOwner,
  prepared : PreparedClientProgram,
  remaining : Ref[Int32],
) -> Result[
  ClientDirectAcquisitionOccurrences,
  ClientDirectAcquisitionOccurrenceIssue,
] {
  if remaining.val < 0 {
    return Err(InvalidLimits)
  }
  let graph = prepared.graph
  let checked = @strategy.graph_program(graph)
  let count = @checked.source_execution_count(checked)
  let captures = graph.captured_prefix_value()
  if count > remaining.val {
    return Err(WorkLimit)
  }
  remaining.val -= count
  if captures > remaining.val {
    return Err(WorkLimit)
  }
  remaining.val -= captures
  let checks : Array[@checked.SourceExecution] = []
  let bindings : Array[ClientDirectAcquisitionBinding] = []
  let mut whole = false
  for index in 0..<count {
    let check = @checked.source_execution_at(checked, index).unwrap()
    guard @checked.source_execution_kind(check) is @checked.CarrierResponse &&
      @checked.source_execution_subject(check).request
      is @acquisition.Direct(_, _) else {
      continue
    }
    let binding = match
      client_direct_acquisition_occurrence_coordinate(
        prepared, check, remaining,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let subject = @checked.source_execution_subject(check)
    let task = binding.task()
    // Three inventory probes and both ordered array shifts spend this same
    // finite selector allowance before examining or extending the arrays.
    if bindings.length() > remaining.val / 5 {
      return Err(WorkLimit)
    }
    remaining.val -= 5 * bindings.length()
    if checks.any(previous => {
        let other = @checked.source_execution_subject(previous)
        other.stage == subject.stage && other.input == subject.input
      }) {
      return Err(DuplicateCapture)
    }
    if bindings.any(previous => {
        previous.task() == task &&
        (
          binding is CaptureTask(_) ||
          previous is CaptureTask(_) ||
          previous == binding
        )
      }) {
      return Err(DuplicateCapture)
    }
    if binding is SupplyPort(_, _) {
      whole = true
    }
    // Preserve captured-task order for Query callers. Complete inputs in the
    // same task retain their checked Source declaration order.
    let mut position = bindings.length()
    for offset, previous in bindings {
      if task < previous.task() {
        position = offset
        break
      }
    }
    bindings.insert(position, binding)
    checks.insert(position, check)
  }
  if bindings.length() < captures || (!whole && bindings.length() != captures) {
    return Err(MissingCapture)
  }
  Ok({ program: retained, checks, bindings, })
}

///|
fn client_direct_acquisition_occurrence_coordinate(
  prepared : PreparedClientProgram,
  check : @checked.SourceExecution,
  remaining : Ref[Int32],
) -> Result[
  ClientDirectAcquisitionBinding,
  ClientDirectAcquisitionOccurrenceIssue,
] {
  let graph = prepared.graph
  let identity = @checked.source_identity(@strategy.graph_program(graph))
  let captures = graph.captured_prefix_value()
  let tasks = @strategy.graph_task_count(graph)
  guard @checked.source_execution_kind(check) is @checked.CarrierResponse else {
    return Err(UnsupportedShape)
  }
  let subject = @checked.source_execution_subject(check)
  guard subject.request is @acquisition.Direct(mode, request) else {
    return Err(UnsupportedShape)
  }
  guard physical_equal(subject.owner, identity) &&
    @context.program_identity_stage_requests(identity, subject.stage)
    is Some(requests) &&
    @acquisition.pipeline_request_at(requests, subject.input)
    is Some(@acquisition.Direct(original_mode, original_request)) &&
    physical_equal(mode, original_mode) &&
    physical_equal(request, original_request) else {
    return Err(ForeignRequest)
  }
  // Bound graph matching before inspecting the query capture shape. Query
  // derivation debits its own traversal from the same remaining allowance.
  if tasks > remaining.val {
    return Err(WorkLimit)
  }
  remaining.val -= tasks
  let (route, unspent) = @strategy.select_checked_source_acquisition_route(
    graph,
    subject.stage,
    requests,
    subject.input,
    remaining.val,
  )
  remaining.val = unspent
  let route = match route {
    Ok(value) => value
    Err(@acquisition.QueryShape(@acquisition.WorkLimit))
    | Err(@acquisition.SourceInput(@acquisition.WorkLimit)) =>
      return Err(WorkLimit)
    Err(_) => return Err(UnsupportedShape)
  }
  let (target, pipeline, source_input) = match route {
    @acquisition.QueryRoute(acquisition) =>
      (
        @acquisition.query_acquisition_capture(acquisition),
        @acquisition.query_acquisition_pipeline(acquisition),
        false,
      )
    @acquisition.WholeInputRoute(acquisition) =>
      (
        @acquisition.source_acquisition_input(acquisition),
        @acquisition.source_acquisition_pipeline(acquisition),
        true,
      )
  }
  let task = match target {
    @pipeline.Step(step) =>
      @strategy.graph_stage_operation_task(graph, subject.stage, step)
    @pipeline.Input(_) =>
      @strategy.graph_stage_operation_task(graph, subject.stage, 0)
  }
  guard task is Some(task) &&
    task >= 0 &&
    task < tasks &&
    (source_input || task < captures) &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(@lower.pipeline(@lower.bound_preparation(owner)), pipeline) else {
    return Err(UnsupportedShape)
  }
  if source_input {
    guard target is @pipeline.Input(port) else { return Err(UnsupportedShape) }
    Ok(SupplyPort(task, port))
  } else {
    Ok(CaptureTask(task))
  }
}

///|
pub fn client_direct_acquisition_occurrence_count(
  value : ClientDirectAcquisitionOccurrences,
) -> Int32 {
  value.checks.length()
}

///|
/// Bind the admitted Direct reads in their existing inventory order. The
/// checked Program supplies the original occurrence and all Lookup requests.
pub fn bind_client_source_decisions(
  direct : ClientDirectAcquisitionOccurrences,
  reads : ArrayView[@strategy_view.PlannedSourceRead],
  max_work : Int32,
) -> Result[
  (@strategy_view.CheckedDAG, (Int64, Int64)),
  @strategy_view.SourceDecisionIssue,
] {
  let graph = match direct.program {
    DirectPure(prepared) => prepared.graph
    DirectEffect(prepared) =>
      @strategy.checked_effect_computation_graph(prepared.graph)
  }
  let program = @strategy.graph_program(graph)
  let count = @checked.source_execution_count(program)
  if max_work < 0 {
    return Err(SourceDecisionInvalidLimits)
  }
  if reads.length() != direct.checks.length() {
    return Err(ForeignDirectSourceReads)
  }
  if count > max_work || reads.length() > max_work - count {
    return Err(SourceDecisionWorkLimit)
  }
  let slots : Map[(Int32, Int32), Int32] = Map([])
  for index, original in direct.checks {
    let subject = @checked.source_execution_subject(original)
    let site = (subject.stage, subject.input)
    if slots.contains(site) {
      return Err(ForeignDirectSourceReads)
    }
    slots[site] = index
  }
  let inputs : Array[@strategy_view.SourceDecisionInput] = []
  for occurrence in 0..<count {
    let original = @checked.source_execution_at(program, occurrence).unwrap()
    let subject = @checked.source_execution_subject(original)
    let read_plan = match @checked.source_execution_kind(original) {
      @checked.CarrierResponse if subject.request is @acquisition.Direct(_, _) => {
        guard slots.get((subject.stage, subject.input)) is Some(index) &&
          physical_equal(direct.checks[index], original) else {
          return Err(MissingSourceDecision(occurrence))
        }
        reads[index]
      }
      @checked.KeyedRequest(_) => @strategy_view.KeyedRead
      _ => continue
    }
    inputs.push({ occurrence, original, read_plan, })
  }
  guard @strategy_view.source_decision_binding_extent(graph, inputs[:])
    is Some(extent) else {
    return Err(SourceDecisionInvalidLimits)
  }
  @strategy_view.bind_source_decisions(
    graph,
    inputs[:],
    direct.checks[:],
    max_work - count - reads.length(),
  ).map(bound => (bound, extent))
}

///|
/// Retain the checked coordinates when a Model needs an original Query
/// occurrence as a complete input. The receiving port belongs to the selected
/// Whole acquisition. It is independent of the declaration ordinal.
pub fn bind_client_direct_model_source_routes(
  original : ClientDirectAcquisitionOccurrences,
  routes : Array[@acquisition.SourceAcquisitionRoute],
  reserve : (Int32) -> Bool,
) -> Result[
  ClientDirectAcquisitionOccurrences,
  ClientDirectAcquisitionOccurrenceIssue,
] {
  guard original.program is DirectPure(prepared) &&
    routes.length() == original.checks.length() else {
    return Err(ForeignRequest)
  }
  let identity = @checked.source_identity(
    @strategy.graph_program(prepared.graph),
  )
  let mut replacement = None
  for index, route in routes {
    let subject = @checked.source_execution_subject(original.checks[index])
    let binding = original.bindings[index]
    let task = binding.task()
    match route {
      @acquisition.QueryRoute(query) => {
        guard binding is CaptureTask(_) &&
          @context.program_identity_stage_requests(identity, subject.stage)
          is Some(requests) &&
          physical_equal(requests, @acquisition.query_acquisition_owner(query)) &&
          @acquisition.query_acquisition_source_index(query) == subject.input &&
          @acquisition.query_acquisition_capture(query) is @pipeline.Step(step) &&
          @strategy.graph_stage_operation_task(
            prepared.graph,
            subject.stage,
            step,
          ) ==
          Some(task) else {
          return Err(ForeignRequest)
        }
      }
      @acquisition.WholeInputRoute(whole) => {
        guard client_source_acquisition_matches_program(
            prepared,
            subject.stage,
            subject.input,
            whole,
          ) &&
          @acquisition.source_acquisition_input(whole) is @pipeline.Input(port) &&
          @strategy.graph_stage_operation_task(prepared.graph, subject.stage, 0) ==
          Some(task) else {
          return Err(ForeignRequest)
        }
        if binding is SupplyPort(_, old_port) {
          if old_port != port {
            return Err(ForeignRequest)
          }
          continue
        }
        let bindings = match replacement {
          Some(value) => value
          None => {
            if !reserve(routes.length()) {
              return Err(WorkLimit)
            }
            let value = original.bindings.copy()
            replacement = Some(value)
            value
          }
        }
        bindings[index] = SupplyPort(task, port)
      }
    }
  }
  Ok(
    match replacement {
      Some(bindings) => { ..original, bindings, }
      None => original
    },
  )
}

///|
/// Ordered by original captured task, not by authored Stage or input ordinal.
pub fn client_direct_acquisition_occurrence_at(
  value : ClientDirectAcquisitionOccurrences,
  index : Int32,
) -> (Int32, Int32, Int32)? {
  guard value.bindings.get(index) is Some(binding) else { return None }
  let original = @checked.source_execution_subject(value.checks[index])
  Some((original.stage, original.input, binding.task()))
}

///|
/// The checked inventory is already in receiving-task order. Borrow only
/// the positions of this task without walking the other acquisitions.
pub fn client_direct_acquisition_task_range(
  value : ClientDirectAcquisitionOccurrences,
  task : Int32,
) -> (Int32, Int32) {
  let bindings = value.bindings
  let mut lower = 0
  let mut upper = bindings.length()
  while lower < upper {
    let middle = lower + (upper - lower) / 2
    if bindings[middle].task() < task {
      lower = middle + 1
    } else {
      upper = middle
    }
  }
  let first = lower
  while lower < bindings.length() && bindings[lower].task() == task {
    lower += 1
  }
  (first, lower)
}

///|
/// Borrow the route paired with the same checked occurrence, never a caller's
/// ordinal interpreted as a task or port.
pub fn client_direct_acquisition_binding_at(
  value : ClientDirectAcquisitionOccurrences,
  index : Int32,
) -> ClientDirectAcquisitionBinding? {
  value.bindings.get(index)
}

///|
/// Resolve the one original Source position of an acquisition task. A task
/// with several Whole inputs must bind each receiving port separately.
pub fn client_direct_acquisition_task_coordinates(
  value : ClientDirectAcquisitionOccurrences,
  task : Int32,
) -> (Int32, Int32)? {
  let (first, end) = client_direct_acquisition_task_range(value, task)
  if end - first != 1 {
    return None
  }
  let subject = @checked.source_execution_subject(value.checks[first])
  Some((subject.stage, subject.input))
}

///|
pub fn client_direct_acquisition_occurrences_match_program(
  value : ClientDirectAcquisitionOccurrences,
  prepared : PreparedClientProgram,
) -> Bool {
  match value.program {
    DirectPure(original) => physical_equal(original, prepared)
    DirectEffect(_) => false
  }
}

///|
pub fn client_direct_acquisition_occurrences_match_effect_program(
  value : ClientDirectAcquisitionOccurrences,
  prepared : PreparedClientEffectComputation,
) -> Bool {
  match value.program {
    DirectPure(_) => false
    DirectEffect(original) => physical_equal(original, prepared)
  }
}

///|
/// Bounded scalar census of checked Direct reads. This allocates no inventory
/// and grants no source access; Plan selection still checks every original.
pub fn client_effect_direct_acquisition_count(
  prepared : PreparedClientEffectComputation,
  max_work : Int32,
) -> Result[Int32, ClientDirectAcquisitionOccurrenceIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let checked = @strategy.graph_program(
    @strategy.checked_effect_computation_graph(prepared.graph),
  )
  let count = @checked.source_execution_count(checked)
  if count > max_work {
    return Err(WorkLimit)
  }
  let mut direct = 0
  for index in 0..<count {
    let check = @checked.source_execution_at(checked, index).unwrap()
    if @checked.source_execution_kind(check) is @checked.CarrierResponse &&
      @checked.source_execution_subject(check).request
      is @acquisition.Direct(_, _) {
      direct += 1
    }
  }
  Ok(direct)
}

///|
/// Borrow the actual filtered CarrierResponse/Direct original from this
/// inventory. Other requirements for the same Source are not acquisition
/// occurrences. No second census, Source constructor or read is performed.
pub fn client_direct_acquisition_occurrence_subject(
  value : ClientDirectAcquisitionOccurrences,
  index : Int32,
) -> @checked.SourceExecutionSubject? {
  if index < 0 || index >= value.checks.length() {
    return None
  }
  Some(@checked.source_execution_subject(value.checks[index]))
}
