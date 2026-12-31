///|
/// Derived from owned checked ports, never supplied as an alternative Plan.
pub struct DataEdge {
  producer : Int32
  target : @pipeline.Target
  consumer : Int32
  input : Int32
  source_input : Int32?
  operation_input : (Int32, Int32)?
}

///|
/// The original Model operand and the exact outgoing Content edge on its
/// checked unary input path. Both entries borrow the graph's own edges.
pub struct CheckedModelContentInput {
  receiver : DataEdge
  content : DataEdge
}

///|
pub struct ControlEdge {
  predecessor : Int32
  consumer : Int32
  gate : @context.PreparedIncomingGate
}

///|
/// One checked Local input position. It has no producer task and must be
/// supplied by the Host under the exact bound preparation before execution.
pub struct LocalInputSlot {
  consumer : Int32
  input : Int32
  source_input : Int32
  operation_input : (Int32, Int32)?
}

///|
struct CheckedDAG {
  program : @checked.CheckedProgram
  source_free_root : Bool
  // Exclusive end of the original capture positions. Supplying a physical
  // Input at one of those positions reactivates that task for Compute.
  captured_prefix : Int32
  original_tasks : Array[Int32]
  original_task_count : Int32
  owners : Array[@lower.BoundPrepared]
  stage_tasks : Array[Array[Int32]]
  serialization_models : Map[(Int32, Int32), Array[(Int32, Int32)]]
  model_content_inputs : Map[Int32, CheckedModelContentInput]?
  targets : Array[@pipeline.Target?]
  task_inputs : Array[Array[TaskInputOrigin]]
  task_intervals : Array[TaskInterval]
  task_outputs : Array[Array[TaskOutputPort]]
  data : Array[DataEdge]
  supplied_slots : Array[LocalInputSlot]
  source_decisions : SourceDecisionState
  control : Array[ControlEdge]
  operations : Array[Array[TaskOperationRequirement]]
  numeric : Array[Array[TaskNumericObservation]]
  results : Array[CheckedResultOccurrence]
  effect_members : Array[CheckedEffectMember]
}

///|
/// A physical computation graph paired with its exact checked Effect closure.
/// The graph accessor supplies computation only; it never discharges Preview
/// or apply obligations or turns this Program into an Effect-free Run.
struct CheckedEffectComputationDAG {
  candidate : @checked.EffectProgramStaticCandidate
  graph : CheckedDAG
}

///|
/// One authored Effect source bound to its exact checked Stage Result port.
/// This is static provenance, not a retained output or permission to read it.
pub struct CheckedEffectSourcePort {
  member_index : Int32
  stage : Int32
  task : Int32
  occurrence : @execution.ManagedResultOccurrence
}

///|
/// The producer consumes the exact authored operand of this member.
pub(all) enum CheckedEffectMemberInput {
  ResultPort(CheckedEffectSourcePort)
  TablePort(CheckedEffectTableInputPort)
  NoRelation
}

///|
pub struct CheckedEffectMember {
  header : @syntax.EffectHeader
  input : CheckedEffectMemberInput
}

///|
/// The same computation graph retained with its exact admitted Run owner.
/// This is not a captured input, Preview, or Effect apply permit.
pub struct CheckedEffectRunDAG {
  computation : CheckedEffectComputationDAG
  run : @effect_binding.EffectProgramRunCandidate
}

///|
pub fn prepare_checked_effect_computation_dag(
  candidate : @checked.EffectProgramStaticCandidate,
  owners : Array[@lower.BoundPrepared],
  max_tasks : Int32,
  max_work : Int32,
  source_free_root~ : Bool = false,
  captured_prefix~ : Int32 = 1,
  split_debug_operations~ : Bool = false,
) -> Result[CheckedEffectComputationDAG, GraphIssue] {
  let bindings = @results.effect_static_candidate_results(
    @checked.effect_program_static_effects(candidate),
  )
  let member_count = @results.effect_result_binding_count(bindings)
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  if member_count > max_work / 4 {
    return Err(WorkLimit)
  }
  let (logical, work) = match
    prepare_checked_logical_dag_owned(
      @checked.effect_program_static_checked_computation(candidate),
      owners,
      max_tasks,
      max_work - 4 * member_count,
      source_free_root~,
      captured_prefix~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if split_debug_operations &&
    (logical.captured_prefix != 0 || owners.length() != 1) {
    return Err(DebugEffectTopologyUnavailable)
  }
  let occurrences = match
    bind_checked_effect_source_occurrences(
      bindings,
      logical.program,
      logical.owners,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let exported = logical.results.length()
  if exported > work {
    return Err(WorkLimit)
  }
  // These checked private ports are planning roots, not public exports. The
  // existing splitter must retain their exact completion just as it retains
  // a named public Result; never substitute the Stage's terminal output.
  for occurrence in occurrences {
    if occurrence is Some(original) {
      logical.results.push(original)
    }
  }
  let tasks = if split_debug_operations {
    expand_debug_logical_dag(logical, max_tasks, work - exported).map_err(issue => {
      match issue {
        Graph(graph) => graph
        BoundaryUnavailable(stage, step) =>
          DebugEffectBoundaryUnavailable(stage, step)
        InputBoundaryUnavailable(stage, input) =>
          DebugEffectInputBoundaryUnavailable(stage, input)
      }
    })
  } else {
    expand_internal_carrier_tasks(logical, max_tasks, work - exported)
  }
  let expanded = match tasks {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let effect_members = match
    bind_checked_effect_members(bindings, occurrences, expanded, logical.owners) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The original exported prefix is the public Result inventory.
  let graph = {
    ..expanded,
    results: Array::makei(exported, index => expanded.results[index]),
    effect_members,
  }
  Ok({ candidate, graph, })
}

///|
/// Consume the checked Stage wiring rather than resolving a Result by name
/// against a caller-supplied or root-only inventory. One unit of graph work
/// was reserved for each member before this bounded pass.
fn bind_checked_effect_source_occurrences(
  bindings : @results.EffectResultBindings,
  program : @checked.CheckedProgram,
  owners : Array[@lower.BoundPrepared],
) -> Result[Array[CheckedResultOccurrence?], GraphIssue] {
  let incoming = @context.incoming_links_requirements(
    @context.program_incoming_gates_owner(@checked.incoming_gates(program)),
  )
  let wiring = @context.program_incoming_wiring(incoming)
  let sources : Array[CheckedResultOccurrence?] = []
  for index in 0..<@results.effect_result_binding_count(bindings) {
    let binding = @results.effect_result_binding_at(bindings, index).unwrap()
    let header = @results.effect_result_binding_header(binding)
    let stage = @syntax.effect_header_stage(header)
    match @syntax.effect_header_source_result(header) {
      None => {
        if @results.effect_result_binding_result(binding) is Some(_) {
          return Err(ForeignEffectSource(index))
        }
        sources.push(None)
      }
      Some(name) => {
        guard @results.effect_result_binding_result(binding) is Some(result) &&
          @results.wiring_stage_at(wiring, stage) is Some(stage_ports) &&
          @ports.lookup_port(
            @results.stage_port_publications(stage_ports),
            name,
          )
          is Some(port) &&
          physical_equal(@ports.port_result(port), result) &&
          owners.get(stage) is Some(owner) else {
          return Err(ForeignEffectSource(index))
        }
        let occurrence = match
          @execution.bind_managed_result_occurrence(owner, name, port) {
          Ok(value) => value
          Err(_) => return Err(ForeignEffectSource(index))
        }
        sources.push(Some({ task: stage, occurrence, }))
      }
    }
  }
  Ok(sources)
}

///|
fn bind_checked_effect_members(
  bindings : @results.EffectResultBindings,
  occurrences : Array[CheckedResultOccurrence?],
  graph : CheckedDAG,
  owners : Array[@lower.BoundPrepared],
) -> Result[Array[CheckedEffectMember], GraphIssue] {
  let incoming = @context.incoming_links_requirements(
    @context.program_incoming_gates_owner(
      @checked.incoming_gates(graph.program),
    ),
  )
  let wiring = @context.program_incoming_wiring(incoming)
  let members = Array(capacity=occurrences.length())
  for index, selected in occurrences {
    let binding = @results.effect_result_binding_at(bindings, index).unwrap()
    let header = @results.effect_result_binding_header(binding)
    let stage = @syntax.effect_header_stage(header)
    let input = match selected {
      Some(original) => {
        let occurrence = original.occurrence
        guard original.task == stage &&
          @syntax.effect_header_source_table_input(header) is None &&
          @results.effect_result_binding_table_input(binding) is None else {
          return Err(ForeignEffectSource(index))
        }
        let target = @ports.port_target(
          @execution.managed_result_occurrence_port(occurrence),
        )
        guard graph_stage_target_task(graph, stage, target) is Some(task) else {
          return Err(UnsupportedEffectSource(index))
        }
        guard graph.owners.get(task) is Some(task_owner) &&
          owners.get(stage) is Some(owner) &&
          physical_equal(task_owner, owner) else {
          return Err(ForeignEffectSource(index))
        }
        ResultPort({ member_index: index, stage, task, occurrence, })
      }
      None =>
        match
          bind_checked_effect_table_input(
            binding, header, index, stage, wiring, graph, owners,
          ) {
          Ok(Some(port)) => TablePort(port)
          Ok(None) => NoRelation
          Err(issue) => return Err(issue)
        }
    }
    members.push({ header, input, })
  }
  Ok(members)
}

///|
pub fn CheckedDAG::effect_members(
  self : CheckedDAG,
) -> ArrayView[CheckedEffectMember] {
  self.effect_members[:]
}

///|
pub fn CheckedEffectMember::producer_task(self : CheckedEffectMember) -> Int32? {
  match self.input {
    ResultPort(port) => Some(port.task)
    TablePort(port) => Some(port.task)
    NoRelation => None
  }
}

///|
pub fn checked_effect_source_count(
  value : CheckedEffectComputationDAG,
) -> Int32 {
  value.graph.effect_members.length()
}

///|
pub fn checked_effect_source_at(
  value : CheckedEffectComputationDAG,
  index : Int32,
) -> CheckedEffectSourcePort? {
  value.sources_at(index).bind(source => source)
}

///|
pub fn checked_effect_source_member(value : CheckedEffectSourcePort) -> Int32 {
  value.member_index
}

///|
pub fn checked_effect_source_stage(value : CheckedEffectSourcePort) -> Int32 {
  value.stage
}

///|
pub fn checked_effect_source_occurrence(
  value : CheckedEffectSourcePort,
) -> @execution.ManagedResultOccurrence {
  value.occurrence
}

///|
pub fn checked_effect_computation_graph(
  value : CheckedEffectComputationDAG,
) -> CheckedDAG {
  value.graph
}

///|
pub fn checked_effect_computation_owner(
  value : CheckedEffectComputationDAG,
) -> @checked.EffectProgramStaticCandidate {
  value.candidate
}

///|
/// Keep the original checked Effect and Run owners together. A second static
/// candidate with equal CIDs cannot replace the graph's checked owner.
pub fn bind_checked_effect_run_dag(
  computation : CheckedEffectComputationDAG,
  run : @effect_binding.EffectProgramRunCandidate,
) -> Result[CheckedEffectRunDAG, CheckedEffectRunIssue] {
  if !physical_equal(
      computation.candidate,
      @effect_binding.effect_program_run_static_candidate(run),
    ) {
    return Err(ForeignCandidate)
  }
  Ok({ computation, run, })
}

///|
pub fn checked_effect_run_graph(value : CheckedEffectRunDAG) -> CheckedDAG {
  value.computation.graph
}

///|
pub fn checked_effect_run_owner(
  value : CheckedEffectRunDAG,
) -> @effect_binding.EffectProgramRunCandidate {
  value.run
}

///|
pub fn checked_effect_run_source_count(value : CheckedEffectRunDAG) -> Int32 {
  checked_effect_source_count(value.computation)
}

///|
pub fn checked_effect_run_source_at(
  value : CheckedEffectRunDAG,
  index : Int32,
) -> CheckedEffectSourcePort? {
  checked_effect_source_at(value.computation, index)
}

///|
pub fn graph_program_has_effects(graph : CheckedDAG) -> Bool {
  @checked.checked_program_has_effects(graph.program)
}

///|
/// Exact checked root export. An authored alias and its ResultPort form one
/// publication occurrence; graph terminality is not publication evidence.
pub struct CheckedResultOccurrence {
  task : Int32
  occurrence : @execution.ManagedResultOccurrence
}

///|
/// Original checked occurrence and disposition. This is not an execution
/// receipt: every ExecutionCheck must be supported by the chosen connector.
pub struct TaskOperationRequirement {
  site : @context.OperationRequirementSite
  disposition : @context.OperationDisposition
}

///|
#derive(Eq, Debug)
pub(all) enum NumericObservationFamily {
  Group
  WindowGroup
  Pivot
  Analytic
}

///|
priv enum NumericObservationOwner {
  GroupOwner(@checked.GroupNumericSlot)
  PivotOwner(@checked.PivotNumericSlot)
  AnalyticOwner(@checked.AnalyticNumericSlot)
}

///|
/// Producer-owned static slot projected into the execution DAG. This is not a
/// selected reduction member, an attempt binding, or captured observation.
struct TaskNumericObservation {
  step : Int32
  name : String
  slot_cid : String
  profile : @numeric.Profile
  operation : @numeric.Operation
  family : NumericObservationFamily
  owner : NumericObservationOwner
}

///|
#derive(Eq, Debug)
pub(all) enum GraphIssue {
  InvalidLimits
  EffectGraphOwnerRequired
  ForeignEffectSource(Int32)
  UnsupportedEffectSource(Int32)
  DebugEffectTopologyUnavailable
  DebugEffectBoundaryUnavailable(Int32, Int32)
  DebugEffectInputBoundaryUnavailable(Int32, Int32)
  TaskLimit
  WorkLimit
  ForeignPipeline(Int32)
  ForeignParameters(Int32)
  ForeignControl(Int32)
  MissingProducer(Int32, Int32)
  ForeignPort(Int32, Int32)
  UnsupportedIncoming(Int32)
  NonDAG(Int32)
  ForeignRequirement(Int32)
}

///|
/// Complete ordered unit inventory. The supplied preparations must belong to
/// this exact CheckedProgram, including Parameter ownership. Semantic control
/// edges are read from owned success gates, not inferred from stage numbering.
/// Serial order is a valid topological order only after both edge kinds pass.
pub fn prepare_checked_dag(
  program : @checked.CheckedProgram,
  owners : Array[@lower.BoundPrepared],
  max_tasks : Int32,
  max_work : Int32,
  source_free_root~ : Bool = false,
  captured_prefix~ : Int32 = 1,
) -> Result[CheckedDAG, GraphIssue] {
  if @checked.checked_program_has_effects(program) {
    return Err(EffectGraphOwnerRequired)
  }
  prepare_checked_dag_owned(
    program,
    owners,
    max_tasks,
    max_work,
    source_free_root~,
    captured_prefix~,
  )
}

///|
/// Shared physical preparation after the caller retains the appropriate
/// checked owner. This private entry cannot discard an Effect owner.
fn prepare_checked_dag_owned(
  program : @checked.CheckedProgram,
  owners : Array[@lower.BoundPrepared],
  max_tasks : Int32,
  max_work : Int32,
  source_free_root~ : Bool = false,
  captured_prefix~ : Int32 = 1,
) -> Result[CheckedDAG, GraphIssue] {
  let (logical, work) = match
    prepare_checked_logical_dag_owned(
      program,
      owners,
      max_tasks,
      max_work,
      source_free_root~,
      captured_prefix~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  expand_internal_carrier_tasks(logical, max_tasks, work)
}

///|
// Validate the original Stage/Parameter/port inventory before task splitting.
// Effect preparation also supplies its checked private completion roots.
fn prepare_checked_logical_dag_owned(
  program : @checked.CheckedProgram,
  owners : Array[@lower.BoundPrepared],
  max_tasks : Int32,
  max_work : Int32,
  source_free_root~ : Bool = false,
  captured_prefix~ : Int32 = 1,
) -> Result[(CheckedDAG, Int32), GraphIssue] {
  if max_tasks < 0 || max_work < 0 {
    return Err(InvalidLimits)
  }
  let count = @checked.unit_count(program)
  if captured_prefix < 1 || captured_prefix > count {
    return Err(InvalidLimits)
  }
  if source_free_root && captured_prefix != 1 {
    return Err(InvalidLimits)
  }
  let captured_prefix = if source_free_root { 0 } else { captured_prefix }
  if count > max_tasks || owners.length() != count {
    return Err(TaskLimit)
  }
  if source_free_root &&
    (
      count == 0 ||
      @pipeline.input_count(
        @lower.pipeline(@lower.bound_preparation(owners[0])),
      ) !=
      0 ||
      !@pipeline.starts_with_selected_local_generator(
        @lower.pipeline(@lower.bound_preparation(owners[0])),
      )
    ) {
    return Err(UnsupportedIncoming(0))
  }
  if count > max_work {
    return Err(WorkLimit)
  }
  let mut work = max_work - count
  let identity = @checked.source_identity(program)
  let gates = @checked.incoming_gates(program)
  let incoming = @context.incoming_links_requirements(
    @context.program_incoming_gates_owner(gates),
  )
  if !physical_equal(@context.program_incoming_identity(incoming), identity) ||
    @context.program_identity_stage_count(identity) != count ||
    @context.program_incoming_gates_stage_count(gates) != count {
    return Err(ForeignControl(0))
  }
  let stages = []
  let incoming_count = @context.program_incoming_count(incoming)
  if incoming_count > work {
    return Err(WorkLimit)
  }
  work -= incoming_count
  for index in 0..<incoming_count {
    let site = @context.program_incoming_at(incoming, index).unwrap()
    if site.requirement is @context.Receipt(_, _, _) {
      return Err(UnsupportedIncoming(site.stage))
    }
  }
  for stage in 0..<count {
    guard @checked.unit_pipeline(program, stage) is Some(pipeline) &&
      physical_equal(
        @lower.pipeline(@lower.bound_preparation(owners[stage])),
        pipeline,
      ) else {
      return Err(ForeignPipeline(stage))
    }
    guard @context.program_identity_stage_at(identity, stage) is Some(source) else {
      return Err(ForeignControl(stage))
    }
    let parameters = @parameters.bound_values(
      @context.stage_identity_parameter_values(source),
    )
    match @lower.parameter_bindings(owners[stage]) {
      Some(actual) =>
        if !physical_equal(actual, parameters) {
          return Err(ForeignParameters(stage))
        }
      None =>
        if @binding.bound_value_count(parameters) != 0 {
          return Err(ForeignParameters(stage))
        }
    }
    stages.push(source)
  }
  let data = []
  let supplied_slots = []
  let task_inputs : Array[Array[TaskInputOrigin]] = []
  let control = []
  for stage in 0..<count {
    let gate_count = @context.program_incoming_gates_count(gates, stage).unwrap()
    if gate_count > work {
      return Err(WorkLimit)
    }
    work -= gate_count
    for index in 0..<gate_count {
      let gate = @context.program_incoming_gates_at(gates, stage, index).unwrap()
      let check = @context.incoming_gate_check(gate)
      guard check.site.stage == stage &&
        physical_equal(check.site.consumer, stages[stage]) &&
        check.kind is @context.StageSuccess(milestone) &&
        check.site.requirement is @context.Success(required, predecessor) &&
        milestone == required else {
        return Err(ForeignControl(stage))
      }
      let mut found = None
      for candidate in 0..<count {
        if work == 0 {
          return Err(WorkLimit)
        }
        work -= 1
        if physical_equal(stages[candidate], predecessor) {
          found = Some(candidate)
          break
        }
      }
      guard found is Some(predecessor) else {
        return Err(ForeignControl(stage))
      }
      if predecessor >= stage {
        return Err(NonDAG(stage))
      }
      control.push({ predecessor, consumer: stage, gate, })
    }
    let pipeline = @checked.unit_pipeline(program, stage).unwrap()
    let input_count = @pipeline.input_count(pipeline)
    if input_count > work {
      return Err(WorkLimit)
    }
    work -= input_count
    let inputs : Array[TaskInputOrigin] = Array(capacity=input_count)
    task_inputs.push(inputs)
    for input in 0..<input_count {
      guard @checked.unit_input_completeness(program, stage, input)
        is Some(requirement) else {
        return Err(MissingProducer(stage, input))
      }
      // Keep the checked declaration for adoption. It has no receiving slot.
      if requirement.binding is @checked.Source(original) &&
        checked_direct_source_has_no_receiving_use(program, original) {
        continue
      }
      let slot = inputs.length()
      inputs.push(DeclaredInput(input))
      if @checked.input_completeness_is_supplied(requirement) {
        supplied_slots.push({
          consumer: stage,
          input: slot,
          source_input: input,
          operation_input: None,
        })
      }
    }
    let imports = @checked.unit_result_import_count(program, stage).unwrap()
    if imports > work {
      return Err(WorkLimit)
    }
    work -= imports
    for index in 0..<imports {
      let imported = @checked.unit_result_import_at(program, stage, index).unwrap()
      let site = @context.result_import_type_site(imported.row)
      guard site.stage == stage &&
        physical_equal(site.consumer, stages[stage]) &&
        site.requirement is @context.Result(name, predecessor, port) &&
        name == imported.input_name else {
        return Err(ForeignPort(stage, index))
      }
      let producer = @results.input_producer(port)
      let mut source = None
      for candidate in 0..<count {
        if work == 0 {
          return Err(WorkLimit)
        }
        work -= 1
        if physical_equal(stages[candidate], predecessor) {
          if !physical_equal(
              @pipeline.producer_pipeline(producer),
              @checked.unit_pipeline(program, candidate).unwrap(),
            ) {
            return Err(ForeignPort(stage, index))
          }
          source = Some(candidate)
          break
        }
      }
      guard source is Some(source) else {
        return Err(MissingProducer(stage, index))
      }
      if source >= stage {
        return Err(NonDAG(stage))
      }
      let mut input = None
      for slot, origin in inputs {
        guard origin is DeclaredInput(candidate) else {
          return Err(ForeignPort(stage, slot))
        }
        if work == 0 {
          return Err(WorkLimit)
        }
        work -= 1
        if @pipeline.input_at(pipeline, candidate).map(pair => pair.0) ==
          Some(name) {
          guard @pipeline.input_producer(pipeline, candidate) is Some(actual) &&
            physical_equal(actual, producer) else {
            return Err(ForeignPort(stage, index))
          }
          input = Some((slot, candidate))
          break
        }
      }
      guard input is Some((slot, input)) else {
        return Err(ForeignPort(stage, index))
      }
      data.push({
        producer: source,
        target: @pipeline.producer_target(producer),
        consumer: stage,
        input: slot,
        source_input: Some(input),
        operation_input: None,
      })
    }
  }
  // Admit the actual bounded independent acquisition Stage prefix. This does
  // not schedule acquisition/Compute interleaving.
  // Ordinary checked Stage-success ordering is preserved: the Host acquires
  // in prefix order, so each original Source succeeds before the next starts.
  if captured_prefix > 1 {
    if count < captured_prefix ||
      data.any(edge => edge.consumer < captured_prefix) ||
      supplied_slots.any(slot => slot.consumer < captured_prefix) {
      return Err(UnsupportedIncoming(0))
    }
    let source_checks = @checked.source_execution_count(program)
    if source_checks > work {
      return Err(WorkLimit)
    }
    work -= source_checks
    let acquisitions = Array::make(captured_prefix, 0)
    for index in 0..<source_checks {
      let check = @checked.source_execution_at(program, index).unwrap()
      let subject = @checked.source_execution_subject(check)
      if subject.stage < 0 || subject.stage >= count {
        return Err(UnsupportedIncoming(subject.stage))
      }
      // Downstream keyed lookup consumes an actual computed left relation;
      // it is not another independent captured input. Keep its original
      // checked request and leave its operation/data edges to graph binding.
      if checked_direct_source_has_no_receiving_use(program, check) {
        continue
      }
      if subject.stage >= captured_prefix {
        guard subject.request is @acquisition.Keyed(mode, request) &&
          physical_equal(subject.owner, @checked.source_identity(program)) &&
          @context.program_identity_stage_requests(subject.owner, subject.stage)
          is Some(requests) &&
          @acquisition.pipeline_request_at(requests, subject.input)
          is Some(@acquisition.Keyed(original_mode, original_request)) &&
          physical_equal(mode, original_mode) &&
          physical_equal(request, original_request) else {
          return Err(UnsupportedIncoming(subject.stage))
        }
        continue
      }
      guard subject.request is @acquisition.Direct(_, _) else {
        return Err(UnsupportedIncoming(subject.stage))
      }
      match @checked.source_execution_kind(check) {
        @checked.HostCombination => acquisitions[subject.stage] += 1
        @checked.KeyedRequest(_)
        | @checked.KeyedEgress(_)
        | @checked.KeyedResources(_)
        | @checked.KeyedResponse(_) =>
          return Err(UnsupportedIncoming(subject.stage))
        _ => ()
      }
    }
    for stage in 0..<captured_prefix {
      if acquisitions[stage] != 1 || task_inputs[stage].length() != 1 {
        return Err(UnsupportedIncoming(stage))
      }
    }
  }
  // Charge the snapshot copy before allocating; later caller array edits cannot
  // substitute another preparation for a validated unit.
  if count > work {
    return Err(WorkLimit)
  }
  work -= count
  let closure = @context.stage_requirement_operations(
    @checked.requirements(program),
  )
  let inventory = @context.operation_resolution_requirements(
    @context.operation_closure_index(closure),
  )
  let requirements = @context.operation_closure_count(closure)
  if requirements > work {
    return Err(WorkLimit)
  }
  work -= requirements
  let operations : Array[Array[TaskOperationRequirement]] = Array::makei(
    count,
    _ => [],
  )
  let numeric : Array[Array[TaskNumericObservation]] = Array::makei(count, _ => {
    []
  })
  for index in 0..<requirements {
    guard @context.operation_requirements_at(inventory, index) is Some(site) &&
      @context.operation_closure_at(closure, index) is Some(disposition) &&
      @context.program_identity_producer_is_local(
        identity,
        site.stage,
        site.producer_visit,
      )
      is Some(is_local) else {
      return Err(ForeignRequirement(index))
    }
    // Prerequisite visits validate imported producers; they do not execute
    // again in the importing Unit. The frontend owns this correspondence.
    if !is_local {
      continue
    }
    guard @checked.unit_pipeline(program, site.stage) is Some(pipeline) &&
      physical_equal(site.pipeline, pipeline) &&
      @pipeline.step_at(pipeline, site.step) is Some(_) else {
      return Err(ForeignRequirement(index))
    }
    operations[site.stage].push({ site, disposition, })
    if @checked.numeric_slot_for_requirement(program, index) is Some(slot) {
      let demand = @checked.group_numeric_slot_demand(slot)
      guard disposition is ExecutionCheck(GroupExecution(check)) &&
        check.rule is CaptureNumericObservation(retained) &&
        physical_equal(retained, demand) &&
        retained.requirement_index == index else {
        return Err(ForeignRequirement(index))
      }
      if work == 0 {
        return Err(WorkLimit)
      }
      work -= 1
      guard @checked.group_numeric_slot_reduction(slot) is Some(operation) else {
        return Err(ForeignRequirement(index))
      }
      numeric[site.stage].push({
        step: site.step,
        name: @checked.group_numeric_slot_name(slot),
        slot_cid: @checked.group_numeric_slot_cid(slot),
        profile: retained.profile,
        operation,
        family: if @checked.group_numeric_slot_is_window_group(slot) {
          WindowGroup
        } else {
          Group
        },
        owner: GroupOwner(slot),
      })
    }
    if @checked.analytic_numeric_slot_for_requirement(program, index)
      is Some(slot) {
      let demand = @checked.analytic_numeric_slot_demand(slot)
      guard disposition is ExecutionCheck(AnalyticExecution(check)) &&
        check.rule is CaptureNumericObservation(retained) &&
        physical_equal(retained, demand) &&
        retained.requirement_index == index else {
        return Err(ForeignRequirement(index))
      }
      if work == 0 {
        return Err(WorkLimit)
      }
      work -= 1
      guard @checked.analytic_numeric_slot_reduction(slot) is Some(operation) else {
        return Err(ForeignRequirement(index))
      }
      numeric[site.stage].push({
        step: site.step,
        name: @checked.analytic_numeric_slot_name(slot),
        slot_cid: @checked.analytic_numeric_slot_cid(slot),
        profile: retained.profile,
        operation,
        family: Analytic,
        owner: AnalyticOwner(slot),
      })
    }
    if @checked.pivot_numeric_slots_for_requirement(program, index)
      is Some(slots) {
      let demand = @checked.pivot_numeric_slots_demand(slots)
      guard disposition is ExecutionCheck(PivotExecution(check)) &&
        check.rule is CaptureNumericObservations(retained) &&
        physical_equal(retained, demand) &&
        retained.requirement_index == index else {
        return Err(ForeignRequirement(index))
      }
      let slot_count = @checked.pivot_numeric_slot_count(slots)
      if slot_count > work {
        return Err(WorkLimit)
      }
      work -= slot_count
      for position in 0..<slot_count {
        let slot = @checked.pivot_numeric_slot_at(slots, position).unwrap()
        guard @checked.pivot_numeric_slot_reduction(slot) is Some(operation) else {
          return Err(ForeignRequirement(index))
        }
        numeric[site.stage].push({
          step: site.step,
          name: @checked.pivot_numeric_slot_name(slot),
          slot_cid: @checked.pivot_numeric_slot_cid(slot),
          profile: retained.profile,
          operation,
          family: Pivot,
          owner: PivotOwner(slot),
        })
      }
    }
  }
  let wiring = @context.program_incoming_wiring(incoming)
  let results : Array[CheckedResultOccurrence] = []
  for index in 0..<@results.export_count(wiring) {
    if work == 0 {
      return Err(WorkLimit)
    }
    work -= 1
    let result_export = @results.export_at(wiring, index).unwrap()
    let task = @stages.stage_index(
      @results.stage_port_source(@results.export_stage(result_export)),
    )
    guard owners.get(task) is Some(owner) else {
      return Err(ForeignPort(task, index))
    }
    let occurrence = match
      @execution.bind_managed_result_occurrence(
        owner,
        @results.export_name(result_export),
        @results.export_port(result_export),
      ) {
      Ok(value) => value
      Err(_) => return Err(ForeignPort(task, index))
    }
    results.push({ task, occurrence, })
  }
  let logical : CheckedDAG = {
    program,
    source_free_root,
    captured_prefix,
    original_tasks: Array::makei(count, task => task),
    original_task_count: count,
    owners: owners.copy(),
    stage_tasks: Array::makei(count, stage => [stage]),
    serialization_models: Map([]),
    model_content_inputs: None,
    targets: Array::makei(count, task => {
      if task < captured_prefix {
        None
      } else {
        @lower.preparation_output_target(@lower.bound_preparation(owners[task]))
      }
    }),
    task_inputs,
    task_intervals: Array::makei(count, unit => {
      unit,
      first: 0,
      end: @lower.node_count(@lower.bound_preparation(owners[unit])),
    }),
    task_outputs: [],
    effect_members: [],
    data,
    supplied_slots,
    source_decisions: SourceDecisionsPending,
    control,
    operations,
    numeric,
    results,
  }
  let remaining = Ref(work)
  record_serialization_models(logical, remaining) catch {
    CarrierWorkStop => return Err(WorkLimit)
  }
  Ok((logical, remaining.val))
}

///|
pub fn graph_task_operation_count(graph : CheckedDAG, task : Int32) -> Int32? {
  graph.operations.get(task).map(items => items.length())
}

///|
/// Only the Unit's local occurrences, retaining the exact frontend owners.
pub fn graph_task_operation_at(
  graph : CheckedDAG,
  task : Int32,
  index : Int32,
) -> TaskOperationRequirement? {
  graph.operations.get(task).bind(items => items.get(index))
}

///|
pub fn graph_task_numeric_observation_count(
  graph : CheckedDAG,
  task : Int32,
) -> Int32? {
  graph.numeric.get(task).map(items => items.length())
}

///|
pub fn graph_task_numeric_observation_at(
  graph : CheckedDAG,
  task : Int32,
  index : Int32,
) -> TaskNumericObservation? {
  graph.numeric.get(task).bind(items => items.get(index))
}

///|
pub fn task_numeric_observation_step(value : TaskNumericObservation) -> Int32 {
  value.step
}

///|
pub fn task_numeric_observation_name(value : TaskNumericObservation) -> String {
  value.name
}

///|
pub fn task_numeric_observation_slot_cid(
  value : TaskNumericObservation,
) -> String {
  value.slot_cid
}

///|
pub fn task_numeric_observation_profile(
  value : TaskNumericObservation,
) -> @numeric.Profile {
  value.profile
}

///|
pub fn task_numeric_observation_operation(
  value : TaskNumericObservation,
) -> @numeric.Operation {
  value.operation
}

///|
pub fn task_numeric_observation_family(
  value : TaskNumericObservation,
) -> NumericObservationFamily {
  value.family
}

///|
pub fn task_numeric_observation_same_owner(
  left : TaskNumericObservation,
  right : TaskNumericObservation,
) -> Bool {
  match (left.owner, right.owner) {
    (GroupOwner(a), GroupOwner(b)) => physical_equal(a, b)
    (PivotOwner(a), PivotOwner(b)) => physical_equal(a, b)
    (AnalyticOwner(a), AnalyticOwner(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
pub fn graph_program(graph : CheckedDAG) -> @checked.CheckedProgram {
  graph.program
}

///|
/// Exact identity of the admitted Program Definition. This is not a source
/// text hash and is never derived from a task or connector configuration.
pub fn graph_program_definition_cid(graph : CheckedDAG) -> String {
  @context.program_identity_definition_cid(
    @checked.source_identity(graph.program),
  )
}

///|
/// Complete checked root Result inventory, including distinct authored aliases.
pub fn graph_result_count(graph : CheckedDAG) -> Int32 {
  graph.results.length()
}

///|
pub fn graph_result_task(graph : CheckedDAG, index : Int32) -> Int32? {
  graph.results.get(index).map(result => result.task)
}

///|
pub fn graph_result_name(graph : CheckedDAG, index : Int32) -> String? {
  graph.results
  .get(index)
  .map(result => @execution.managed_result_occurrence_name(result.occurrence))
}

///|
/// Exact checked occurrence for common publication execution. This opaque
/// binding includes its Program owner and ResultPort; a name is insufficient.
pub fn graph_result_occurrence(
  graph : CheckedDAG,
  index : Int32,
) -> @execution.ManagedResultOccurrence? {
  graph.results.get(index).map(result => result.occurrence)
}

///|
pub fn graph_task_count(graph : CheckedDAG) -> Int32 {
  graph.owners.length()
}

///|
/// Original checked physical coordinate retained by an execution view.
pub fn graph_task_original_index(graph : CheckedDAG, task : Int32) -> Int32? {
  graph.original_tasks.get(task)
}

///|
/// Keep the exact checked owner of one independent acquisition. The selected
/// Site can finish its dispatch without claiming the other roots in the Run.
/// Retain the original ordinal and the checked Results of this task.
pub fn prepare_source_acquisition_task_projection(
  graph : CheckedDAG,
  task : Int32,
) -> Result[CheckedDAG, GraphIssue] {
  if graph_program_has_effects(graph) {
    return Err(EffectGraphOwnerRequired)
  }
  if !graph.is_capture_task(task) ||
    graph_task_target(graph, task) is Some(_) ||
    graph.data.any(edge => edge.consumer == task) ||
    graph.control.any(edge => edge.consumer == task) ||
    graph.supplied_slots_iter().any(slot => slot.consumer == task) {
    return Err(UnsupportedIncoming(task))
  }
  Ok({
    ..graph,
    source_free_root: false,
    captured_prefix: 1,
    original_tasks: [graph.original_tasks[task]],
    owners: [graph.owners[task]],
    stage_tasks: graph.stage_tasks.map(tasks => {
      if tasks.contains(task) {
        [0]
      } else {
        []
      }
    }),
    targets: [graph.targets[task]],
    task_inputs: [graph.task_inputs[task]],
    task_intervals: [graph.task_intervals[task]],
    effect_members: [],
    task_outputs: [
      graph.task_outputs[task].filter(port => port is TaskNamedOutput(_)),
    ],
    data: [],
    model_content_inputs: None,
    supplied_slots: [],
    source_decisions: source_decisions_for_projection(graph),
    control: [],
    operations: [graph.operations[task]],
    numeric: [graph.numeric[task]],
    results: graph.results.filter_map(result => {
      if result.task == task {
        Some({ ..result, task: 0, })
      } else {
        None
      }
    }),
  })
}

///|
/// Checked Unit indices follow authored Stages; physical tasks may split a
/// Unit into several bounded operations and therefore have different indices.
pub fn graph_task_unit_index(graph : CheckedDAG, task : Int32) -> Int32? {
  graph_task_interval(graph, task).map(interval => interval.unit)
}

///|
/// Visit original physical tasks together with their checked Units once.
pub fn visit_graph_task_units(
  graph : CheckedDAG,
  visit : (Int32, Int32) -> Unit,
) -> Unit {
  for task, interval in graph.task_intervals {
    visit(interval.unit, task)
  }
}

///|
pub fn graph_task_owner(
  graph : CheckedDAG,
  index : Int32,
) -> @lower.BoundPrepared? {
  graph.owners.get(index)
}

///|
pub fn graph_task_target(
  graph : CheckedDAG,
  index : Int32,
) -> @pipeline.Target? {
  match graph.targets.get(index) {
    Some(None) if graph.source_decisions is SourceDecisionsReady(_) &&
      !graph.is_capture_task(index) =>
      source_input_reactivated_task_target(graph, index)
    Some(target) => target
    None => None
  }
}

///|
/// The original output port of a task, including a completed acquisition.
/// The Compute target accessor remains limited to Compute admission.
pub fn graph_task_original_output_target(
  graph : CheckedDAG,
  task : Int32,
) -> @pipeline.Target? {
  if graph_task_target(graph, task) is Some(target) {
    return Some(target)
  }
  match graph.bound_source_decisions() {
    Ok(decisions) => {
      guard graph_task_original_index(graph, task) is Some(original) &&
        decisions.receiving(original) is Some(receiving) else {
        return None
      }
      let mut target = None
      for entry in receiving {
        if decisions.at(entry) is Some({ delivery: Completed(port, _), .. }) &&
          port.task == original {
          guard target is None else { return None }
          target = Some(port.target)
        }
      }
      target
    }
    Err(SourceDecisionsNotBound) =>
      if graph.is_capture_task(task) {
        // The static capture graph has no route binding. Its original
        // acquisition terminates at the prepared task's checked output.
        source_input_reactivated_task_target(graph, task)
      } else {
        None
      }
    Err(_) => None
  }
}

///|
/// Check precisely the producer's original output at this checked Data edge.
/// Callers own edge admission, currentness and their physical input proof.
pub fn graph_data_producer_target_matches(
  graph : CheckedDAG,
  edge : DataEdge,
) -> Bool {
  graph_task_original_output_target(graph, edge.producer) == Some(edge.target)
}

///|
pub fn graph_task_input_count(graph : CheckedDAG, index : Int32) -> Int32? {
  graph.task_inputs.get(index).map(inputs => inputs.length())
}

///|
pub fn graph_data_count(graph : CheckedDAG) -> Int32 {
  graph.data.length()
}

///|
pub fn graph_data_at(graph : CheckedDAG, index : Int32) -> DataEdge? {
  graph.data.get(index)
}

///|
/// Original checked operation coordinate for an internal physical edge.
/// Author-visible pipeline inputs return none.
pub fn data_edge_operation_input(value : DataEdge) -> (Int32, Int32)? {
  value.operation_input
}

///|
pub fn data_edge_producer(value : DataEdge) -> Int32 {
  value.producer
}

///|
pub fn data_edge_consumer(value : DataEdge) -> Int32 {
  value.consumer
}

///|
pub fn data_edge_input(value : DataEdge) -> Int32 {
  value.input
}

///|
pub fn data_edge_target(value : DataEdge) -> @pipeline.Target {
  value.target
}

///|
pub fn control_edge_predecessor(value : ControlEdge) -> Int32 {
  value.predecessor
}

///|
pub fn control_edge_consumer(value : ControlEdge) -> Int32 {
  value.consumer
}

///|
pub fn graph_control_count(graph : CheckedDAG) -> Int32 {
  graph.control.length()
}

///|
pub fn graph_control_at(graph : CheckedDAG, index : Int32) -> ControlEdge? {
  graph.control.get(index)
}

///|
/// The physical producer task may differ from the authored Stage when a
/// mixed Carrier sequence has been split into independently owned tasks.
pub fn checked_effect_source_task(value : CheckedEffectSourcePort) -> Int32 {
  value.task
}

///|
/// Resolve a checked Stage target to its physical producer task. A split
/// Carrier sequence retains the authored Stage but moves each Step to its
/// own task; callers must still present the exact checked Result occurrence
/// before they can borrow the output.
pub fn graph_stage_target_task(
  graph : CheckedDAG,
  stage : Int32,
  target : @pipeline.Target,
) -> Int32? {
  guard mapped_stage_target(graph.stage_tasks, stage, target) is Some(task) else {
    return None
  }
  // An unsplit acquisition's checked terminal port still has an owner before
  // the source supplies its observed completion.
  let selected = match graph_task_target(graph, task) {
    Some(_) as selected => selected
    None if target is @pipeline.Step(_) &&
      graph.is_capture_task(task) &&
      graph.stage_tasks[stage] == [task] &&
      graph_task_covers_unit(graph, task) =>
      @lower.preparation_output_target(
        @lower.bound_preparation(graph.owners[task]),
      )
    None => None
  }
  if selected == Some(target) {
    Some(task)
  } else {
    None
  }
}

///|
/// Resolve an operation inside a physical task, not an independently completed
/// Result target. An unsplit sequence or fused prefix may contain the operation
/// before its terminal output. This does not authorize borrowing that output.
pub fn graph_stage_operation_task(
  graph : CheckedDAG,
  stage : Int32,
  step : Int32,
) -> Int32? {
  guard @checked.unit_pipeline(graph.program, stage) is Some(pipeline) &&
    step >= 0 &&
    step < @pipeline.step_count(pipeline) &&
    mapped_stage_target(graph.stage_tasks, stage, @pipeline.Step(step))
    is Some(task) &&
    graph.owners.get(task) is Some(owner) &&
    physical_equal(@lower.pipeline(@lower.bound_preparation(owner)), pipeline) else {
    return None
  }
  let interval = graph.task_intervals[task]
  if interval.unit == stage && step >= interval.first && step < interval.end {
    Some(task)
  } else {
    None
  }
}

///|
/// First task that needs Compute. Later independent captures keep their
/// original task numbers, including when a supplied port precedes them.
pub fn graph_captured_prefix(graph : CheckedDAG) -> Int32 {
  if graph.source_decisions is SourceDecisionsReady(_) {
    for task in 0..<graph.owners.length() {
      if !graph.is_capture_task(task) {
        return task
      }
    }
    return graph.owners.length()
  }
  if graph.captured_prefix == 0 {
    return 0
  }
  let mut first = graph.captured_prefix
  for slot in graph.supplied_slots {
    first = Int32::min(first, slot.consumer)
  }
  first
}

///|
/// Number of Query completions required before a non-pending opening.
/// Every retained position must be present exactly once.
pub fn CheckedDAG::capture_count(self : Self) -> Int32 {
  if self.source_decisions is SourceDecisionsReady(decisions) {
    return decisions.entries
      .iter()
      .filter(entry => entry.delivery is Completed(_, _))
      .count()
  }
  if self.supplied_slots.is_empty() {
    return self.captured_prefix
  }
  let mut count = 0
  for task in 0..<self.captured_prefix {
    if self.is_capture_task(task) {
      count += 1
    }
  }
  count
}

///|
/// Captures own a completed task. A Whole port only supplies one input.
pub fn CheckedDAG::is_capture_task(self : Self, task : Int32) -> Bool {
  if self.source_decisions is SourceDecisionsReady(decisions) {
    guard self.original_tasks.get(task) is Some(original) &&
      decisions.by_task.get(original) is Some(receiving) else {
      return false
    }
    return receiving.any(index => {
      decisions.entries[index].delivery is Completed(port, _) &&
      port.task == original
    })
  }
  task >= 0 &&
  task < self.captured_prefix &&
  !self.supplied_slots.any(slot => slot.consumer == task)
}

///|
pub(all) enum CheckedEffectRunIssue {
  ForeignCandidate
}
