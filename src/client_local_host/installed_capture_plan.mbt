///|
/// Same original Pure computation, Source inventory and configured Compute
/// retained before its Run. This DATA supplies no new resource/read authority.
struct ClientInstalledManagedCapturePlan {
  prepared : @publication_host.PreparedClientProgram
  request : @publication_host.ClientRequestIdentity
  // Lifetime root for the same bound invocation; sequence owners retain its
  // context while this original also retains the definition/sample binding.
  _observed_query_time : @publication_host.ClientQueryTimePreparation?
  captures : Array[ClientInstalledCaptureCapacity]
  direct_occurrences : @publication_host.ClientDirectAcquisitionOccurrences?
  whole_sources : Array[ClientInstalledWholeSourceCapacity]
  graph : @strategy.CheckedDAG
  transport_bytes : Array[Int64]
  transport_execution_bytes : Array[Int64]
  installed_contracts : ClientInstalledSequenceContracts
  values_body : String
  fragment_body : String?
  ordered_body : String?
  sequences : Array[@execution.GeneratedSequence]
  compute_sequences : Array[@execution.GeneratedSequence]
  capacity_plan : ClientLocalCapacityPlan
  configuration : ClientPreparedLocalConfiguration?
  serialization : @publication_host.ClientSerializationPlanGraph?
  mut compilation : @publication_host.ClientRunCompilation?
  limits : @resources.LedgerLimits
}

///|
/// The material differs by how it was admitted, but its Source owner, route
/// assessment and delivery are all checked once against the same graph.
priv enum InstalledSourceReadMaterial {
  InstalledQueryMaterial(ClientInstalledCaptureCapacity)
  InstalledWholeMaterial(
    Int32,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputLimits,
    InstalledWholeReader,
  )
}

///|
fn plan_installed_capture_source_decisions(
  owner : ClientLocalSequenceOwner,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  materials : Iter[InstalledSourceReadMaterial],
) -> Result[
  @publication_host.ClientPlannedSourceDecisions,
  ClientInstalledManagedRunIssue,
] {
  guard installed_direct_occurrences_match_owner(direct, owner) else {
    return Err(ForeignOriginal)
  }
  let graph = installed_managed_owner_graph(owner)
  let reads : Array[@graph.PlannedSourceRead] = []
  for material in materials {
    let (route, task_owner, limits, capability, placement) = match material {
      InstalledQueryMaterial(capture) => {
        let requirement = capture.requirement
        let sequence = @planning.query_material_owner(
          @planning.query_requirement_material(requirement),
        )
        let query = @query.query_sequence_requirement(sequence)
        let original = client_local_owner_sequence_limits(owner)
        (
          @sourceviews.QueryRoute(query),
          @query.query_sequence_owner(sequence),
          @planning.SourcePushdownLimits::{
            work: installed_local_query_material_limits().max_work,
            bindings: original.max_bindings,
            name_bytes: original.max_name_bytes,
            expression: original.expressions,
          },
          None,
          capture.query_placement,
        )
      }
      InstalledWholeMaterial(stage, source, limits, reader) => {
        // Borrow the Stage's lowering owner for the pushdown assessment.
        // The Source decision binds its actual receiving ports separately.
        guard @strategy.graph_stage_operation_task(graph, stage, 0)
          is Some(task) &&
          @strategy.graph_task_owner(graph, task) is Some(owner) else {
          return Err(ForeignOriginal)
        }
        (
          @sourceviews.WholeInputRoute(source),
          owner,
          limits.pushdown_limits(),
          match reader {
            ValidatedSlice =>
              Some(
                installed_validated_source_pushdown(
                  source,
                  @checked.source_identity(@strategy.graph_program(graph)),
                ),
              )
            WholeRows => None
          },
          UnspecifiedQueryPlacement,
        )
      }
    }
    let assessment = match
      @planning.assess_checked_source_pushdown(
        route, task_owner, capability, limits,
      ) {
      Ok(value) => value
      Err(PlanningLimit | InvalidLimits) => return Err(InsufficientCapacity)
      Err(_) => return Err(ForeignOriginal)
    }
    reads.push(
      match route {
        @sourceviews.QueryRoute(query) =>
          @graph.QueryRead(query, assessment, placement)
        @sourceviews.WholeInputRoute(source) =>
          @graph.OriginalRead(source, assessment)
      },
    )
  }
  @publication_host.plan_client_source_decisions(
    direct,
    reads[:],
    installed_local_query_material_limits().max_work,
  ).map_err(installed_source_decision_issue)
}

///|
fn installed_source_decision_issue(
  issue : @graph.SourceDecisionIssue,
) -> ClientInstalledManagedRunIssue {
  match issue {
    SourceDecisionWorkLimit | SourceDecisionInvalidLimits =>
      InsufficientCapacity
    ForeignDirectSourceReads | MissingSourceDecision(_) => ForeignOriginal
    _ => Unsupported
  }
}

///|
/// The fragment borrows the bound Query of its receiving Task.
fn installed_bound_task_query(
  graph : @graph.CheckedDAG,
  task : Int32,
) -> @sourceviews.QueryAcquisition? {
  guard graph.bound_source_decisions() is Ok(decisions) &&
    graph.task_source_decisions(task) is Ok(receiving) else {
    return None
  }
  for index in receiving {
    guard decisions.at(index) is Some(decision) &&
      decision.delivery is @graph.Completed(port, _) &&
      port.task == task else {
      continue
    }
    return decision.query_acquisition()
  }
  None
}

///|
/// Consume the caller's already prepared original capture inventory; never
/// reconstruct its queries/acquisitions merely to quote the same Source again.
/// Provider/reader/physical and this constructor overlap must already be backed
/// by the SAME Request. These immutable bounds are neither a grant nor knobs.
pub fn prepare_installed_managed_capture_plan(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  captures : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  query_time~ : @publication_host.ClientQueryTimePreparation? = None,
  compute_engine~ : @connector.CapabilityDescription? = None,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  let source_capacities = match
    installed_source_plan_capacities(captures, [], None) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_installed_managed_capture_plan_owned(
    prepared,
    request,
    captures,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    BuiltModels([]),
    source_capacities,
    content=NoEffectContent,
    retained_output~,
    prepare_providers=_ => Ok(provider_factory),
    query_time~,
    compute_engine~,
  )
}

///|
/// Validate the same selected reader inventory for its original graph. The
/// optional retained clock and its request are one loan. Checking a plan
/// without a retained clock cannot use a clock from a Run.
fn plan_installed_pure_source_inventory(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  captures : Array[ClientInstalledCaptureCapacity],
  whole_sources : Array[ClientInstalledWholeSourceCapacity],
  query_time : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
) -> Result[
  @publication_host.ClientPlannedSourceDecisions,
  ClientInstalledManagedRunIssue,
] {
  let count = whole_sources.length() + captures.length()
  if !installed_direct_occurrences_match_owner(direct, Pure(prepared)) ||
    @publication_host.client_direct_acquisition_occurrence_count(direct) !=
    count {
    return Err(ForeignOriginal)
  }
  // Check the issuing requests before the physical DAG folds invalid
  // incoming edges into Unsupported. An all-Whole plan can supply even
  // a task that originally offered a Query capture.
  let materials : Array[InstalledSourceReadMaterial] = []
  let mut query_index = 0
  for index in 0..<count {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      )
      is Some((stage, input, _)) else {
      return Err(ForeignOriginal)
    }
    guard installed_source_plan_read_at(
        direct,
        index,
        captures.get(query_index),
        whole_sources.get(index - query_index),
      )
      is Some(read) else {
      return Err(ForeignOriginal)
    }
    if read is PlanWhole(source) {
      guard source.serialization is None &&
        @publication_host.client_source_acquisition_matches_program(
          prepared,
          stage,
          input,
          source.original,
        ) &&
        @row_source_host.row_input_acquisition_matches_source(
          source.acquisition,
          source.original,
        ) else {
        return Err(ForeignOriginal)
      }
      let limits = @row_source_host.row_input_acquisition_limits(
        source.acquisition,
      )
      materials.push(
        InstalledWholeMaterial(stage, source.original, limits, source.reader),
      )
      continue
    }
    guard read is PlanQuery(original) else { return Err(ForeignOriginal) }
    query_index += 1
    if !@publication_host.client_query_requirement_matches_original_query_time(
        prepared,
        stage,
        input,
        original.requirement,
        query_time,
      ) {
      return Err(ForeignOriginal)
    }
    materials.push(InstalledQueryMaterial(original))
    if original.original_input {
      guard original.acquisition is Some(acquisition) &&
        physical_equal(
          original.requirement,
          @row_source_host.row_acquisition_requirement(acquisition),
        ) else {
        return Err(ForeignOriginal)
      }
      if original.provider is Some((selected, _)) &&
        !physical_equal(selected, acquisition) {
        return Err(ForeignOriginal)
      }
    } else if original.acquisition is Some(_) || original.provider is Some(_) {
      return Err(ForeignOriginal)
    }
  }
  if query_index != captures.length() {
    return Err(ForeignOriginal)
  }
  plan_installed_capture_source_decisions(
    Pure(prepared),
    direct,
    materials.iter(),
  )
}

///|
fn prepare_installed_managed_capture_plan_owned(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  captures : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  models : ClientInstalledModelShape,
  source_capacities : Array[(Int64, Int64)],
  retained_output~ : Bool,
  prepare_providers~ : PrepareInstalledSequenceProviders,
  query_time~ : @publication_host.ClientQueryTimePreparation? = None,
  content~ : ClientInstalledContentShape,
  direct_occurrences~ : @publication_host.ClientDirectAcquisitionOccurrences? = None,
  whole_sources~ : Array[ClientInstalledWholeSourceCapacity] = [],
  compute_engine~ : @connector.CapabilityDescription? = None,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  let identity = @publication_host.prepared_client_identity(prepared)
  if identity.program_definition_cid !=
    @publication_host.client_request_program_cid(request) ||
    identity.parameter_values_cid !=
    @publication_host.client_request_parameters_cid(request) {
    return Err(ForeignOriginal)
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  let whole = !whole_sources.is_empty()
  let count = whole_sources.length() + captures.length()
  if !installed_managed_owner_shape_supported(Pure(prepared), models, content) ||
    count < 1 ||
    (!whole && captures.length() != @strategy.graph_captured_prefix(graph)) ||
    source_capacities.length() != count ||
    transport_bytes.length() != count ||
    transport_execution_bytes.length() != count {
    return Err(Unsupported)
  }
  let direct = match direct_occurrences {
    Some(value) => value
    None =>
      match installed_direct_occurrences_owned(Pure(prepared)) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  let selected = match
    plan_installed_pure_source_inventory(
      prepared,
      direct,
      captures,
      whole_sources,
      query_time.map(original => (original, request)),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let physical_graph = match
    selected.bind().map_err(installed_source_decision_issue) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let (source_retained, source_execution) = selected.extent()
  let rows = installed_capture_rows(
    prepared, physical_graph, captures, whole_sources,
  )
  let sequences = match
    prepare_client_local_sequences_owned(
      Pure(prepared),
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      query_time=query_time.map(original => (original, request)),
      compute_rows=Some(rows),
      selected_acquisition=Some(task => {
        installed_bound_task_query(physical_graph, task)
      }),
      complete_input_rows=Some((task, registered_rows) => {
        installed_whole_input_rows_for_task(
          graph, task, whole_sources, registered_rows,
        )
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let provider_factory = match prepare_providers(sequences) {
    Ok(factory) => factory
    Err(issue) => return Err(issue)
  }
  let compute = match
    prepare_installed_compute_preparation(
      Pure(prepared),
      None,
      sequences,
      rows,
      source_capacities,
      transport_bytes,
      transport_execution_bytes,
      retained_output,
      provider_factory,
      physical_graph=Some(physical_graph),
      whole_inputs=whole,
      compute_engine~,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard installed_direct_occurrences_layout(count)
    is Some((selector_retained, _)) &&
    @execution.checked_preparation_add_product(
      compute.limits.retained_bytes,
      selector_retained,
      1L,
    )
    is Some(retained_bytes) &&
    @execution.checked_preparation_add_product(
      compute.limits.execution_bytes,
      selector_retained,
      1L,
    )
    is Some(execution_bytes) else {
    return Err(InsufficientCapacity)
  }
  guard @execution.checked_preparation_add_product(
      retained_bytes, source_retained, 1L,
    )
    is Some(retained_bytes) &&
    @execution.checked_preparation_add_product(
      execution_bytes, source_execution, 1L,
    )
    is Some(execution_bytes) else {
    return Err(InsufficientCapacity)
  }
  let limits = { ..compute.limits, retained_bytes, execution_bytes, }
  Ok({
    prepared,
    request,
    _observed_query_time: query_time,
    captures: captures.copy(),
    whole_sources: whole_sources.copy(),
    direct_occurrences: Some(direct),
    graph: physical_graph,
    transport_bytes: transport_bytes.copy(),
    transport_execution_bytes: transport_execution_bytes.copy(),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    sequences,
    compute_sequences: compute.sequences,
    capacity_plan: compute.capacity_plan,
    configuration: Some(compute.configuration),
    serialization: match content {
      BoundPureContent(component) => Some(component)
      _ => None
    },
    compilation: None,
    limits,
  })
}

///|
/// Retain the checked terminal Content component's Whole input requests.
/// Generic Compute has no configuration on this capture Plan. Its execution
/// and output budgets belong only to the separate retained Content prefix.
pub fn prepare_installed_managed_whole_serialization_sources_plan(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  component : @publication_host.ClientSerializationPlanGraph,
  sources : Array[ClientInstalledWholeSourceCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  let identity = @publication_host.prepared_client_identity(prepared)
  guard identity.program_definition_cid ==
    @publication_host.client_request_program_cid(request) &&
    identity.parameter_values_cid ==
    @publication_host.client_request_parameters_cid(request) &&
    @publication_host.client_serialization_plan_direct_occurrences(
      component, prepared,
    )
    is Some(direct) else {
    return Err(ForeignOriginal)
  }
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  guard count > 0 &&
    sources.length() == count &&
    transport_bytes.length() == count &&
    transport_execution_bytes.length() == count &&
    installed_direct_occurrences_layout(count) is Some((selector, _)) else {
    return Err(ForeignOriginal)
  }
  let mut transfer = 0L
  let mut retained = selector
  let mut execution = selector
  for index, source in sources {
    guard source.serialization is Some(original) &&
      physical_equal(original, component) &&
      @publication_host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((stage, ordinal, _)) &&
      @publication_host.client_source_acquisition_matches_program(
        prepared,
        stage,
        ordinal,
        source.original,
      ) &&
      @row_source_host.row_input_acquisition_matches_source(
        source.acquisition,
        source.original,
      ) else {
      return Err(ForeignOriginal)
    }
    guard transport_bytes[index] >= 0L &&
      transport_execution_bytes[index] >= 0L &&
      @execution.checked_preparation_add_product(
        transfer,
        transport_bytes[index],
        1L,
      )
      is Some(next_transfer) &&
      @execution.checked_preparation_add_product(
        retained,
        @execution.execution_capacity_retained_bytes(source.complete),
        1L,
      )
      is Some(next_retained) &&
      @execution.checked_preparation_add_product(
        execution,
        @execution.execution_capacity_execution_bytes(source.complete),
        1L,
      )
      is Some(row_execution) &&
      @execution.checked_preparation_add_product(
        row_execution,
        transport_execution_bytes[index],
        1L,
      )
      is Some(next_execution) else {
      return Err(InsufficientCapacity)
    }
    transfer = next_transfer
    retained = next_retained
    execution = next_execution
  }
  let installed = installed_contracts.original
  Ok({
    prepared,
    request,
    _observed_query_time: None,
    captures: [],
    direct_occurrences: Some(direct),
    whole_sources: sources.copy(),
    graph: @publication_host.prepared_client_graph(prepared),
    transport_bytes: transport_bytes.copy(),
    transport_execution_bytes: transport_execution_bytes.copy(),
    installed_contracts,
    values_body: installed.values_body,
    fragment_body: installed.fragment_body,
    ordered_body: installed.ordered_body,
    sequences: [],
    compute_sequences: [],
    capacity_plan: client_local_capacity_plan([], 0),
    configuration: None,
    serialization: Some(component),
    compilation: None,
    limits: {
      planning_work: 0,
      attempts: count,
      holdings: count,
      transfer_bytes: transfer,
      retained_bytes: retained,
      execution_bytes: execution,
    },
  })
}

///|
/// Translate the original Read ordinal only at a packed capacity boundary.
/// Homogeneous plans (including serialization) already have dense ordinals.
fn installed_plan_source_index(
  plan : ClientInstalledManagedCapturePlan,
  occurrence : Int32,
  query~ : Bool,
) -> Int32? {
  if plan.whole_sources.is_empty() || plan.captures.is_empty() {
    return Some(occurrence)
  }
  guard plan.direct_occurrences is Some(direct) &&
    @publication_host.client_direct_acquisition_occurrence_at(
      direct, occurrence,
    )
    is Some((_, _, task)) &&
    plan.graph.is_capture_task(task) == query else {
    return None
  }
  let mut index = 0
  for slot in 0..<occurrence {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, slot,
      )
      is Some((_, _, owner)) else {
      return None
    }
    if plan.graph.is_capture_task(owner) == query {
      index += 1
    }
  }
  Some(index)
}

///|
fn installed_plan_query_capacity(
  plan : ClientInstalledManagedCapturePlan,
  occurrence : Int32,
) -> ClientInstalledCaptureCapacity? {
  installed_plan_source_index(plan, occurrence, query=true).bind(index => {
    plan.captures.get(index)
  })
}

///|
pub fn installed_plan_source_count(
  plan : ClientInstalledManagedCapturePlan,
) -> Int32 {
  plan.captures.length() + plan.whole_sources.length()
}

///|
/// Compare retained captures with their original receiving slots. A completed
/// Whole read keeps its Source binding without lending the closed task input.
pub fn installed_source_captures_match_run(
  plan : ClientInstalledManagedCapturePlan,
  run : @strategy.CapturedDAG,
  captures : Array[@query.CapturedInputSource],
  after_completion~ : Bool = false,
) -> Bool {
  installed_source_captures_match_receipts(plan, run, captures, _ =>
    after_completion)
}

///|
fn installed_source_captures_match_receipts(
  plan : ClientInstalledManagedCapturePlan,
  run : @strategy.CapturedDAG,
  captures : Array[@query.CapturedInputSource],
  receipt_completed : (Int32) -> Bool,
) -> Bool {
  let graph = @strategy.captured_dag_graph(run)
  guard plan.direct_occurrences is Some(direct) &&
    physical_equal(plan.graph, graph) &&
    !captures.is_empty() &&
    captures.length() == installed_plan_source_count(plan) else {
    return false
  }
  for index, source in captures {
    match
      @publication_host.client_direct_acquisition_binding_at(direct, index) {
      Some(@publication_host.SupplyPort(task, input)) => {
        guard prepared_installed_managed_whole_source_capacity(plan, index)
          is Some(capacity) &&
          graph.direct_source_decision(index) is Ok(decision) &&
          decision.whole_read_ports(capacity.original) is Some(ports) &&
          ports.get(0) is Some(first) &&
          first.consumer == task &&
          first.input == input &&
          @query.captured_source_matches_selected_acquisition(
            source,
            capacity.original,
          ) else {
          return false
        }
        if !ports.all(port => {
            @strategy.captured_source_input_original_matches(
              run,
              port.consumer,
              port.input,
              source,
              after_completion=receipt_completed(port.consumer),
            )
          }) {
          return false
        }
      }
      Some(@publication_host.CaptureTask(task)) =>
        if installed_plan_query_capacity(plan, index) is None ||
          !@strategy.captured_task_source_matches(run, task, source) {
          return false
        }
      None => return false
    }
  }
  true
}

///|
/// The original Row acquisition, when this occurrence is a RowSource rather
/// than Native capture. No declaration, query or read token is reconstructed.
pub fn prepared_installed_managed_capture_acquisition(
  original : ClientInstalledManagedCapturePlan,
  occurrence : Int32,
) -> @row_source_host.RowAcquisition? {
  match installed_plan_query_capacity(original, occurrence) {
    Some(value) => value.acquisition
    None => None
  }
}

///|
/// Borrow the exact complete-input capacity stored in this original Plan.
/// This accessor performs no selection/current observation and issues no
/// read, execution, cleanup or resource authority.
pub fn prepared_installed_managed_whole_source_capacity(
  original : ClientInstalledManagedCapturePlan,
  occurrence : Int32,
) -> ClientInstalledWholeSourceCapacity? {
  installed_plan_source_index(original, occurrence, query=false).bind(index => {
    original.whole_sources.get(index)
  })
}

///|
fn prepare_retained_installed_capture_ledger(
  value : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  capacities : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  ledger : @resources.Ledger,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  guard value.captured_preparation is Some(original) &&
    physical_equal(original, plan) &&
    value.preparation is Some(PureManaged(_, prepared)) &&
    physical_equal(prepared, plan.prepared) &&
    physical_equal(value.request, plan.request) else {
    return Err(ForeignOriginal)
  }
  if !physical_equal(installed_contracts, plan.installed_contracts) ||
    values_body != plan.values_body ||
    fragment_body != plan.fragment_body ||
    ordered_body != plan.ordered_body ||
    transport_bytes != plan.transport_bytes ||
    transport_execution_bytes != plan.transport_execution_bytes ||
    capacities.length() != plan.captures.length() ||
    value.reads.length() != plan.captures.length() {
    return Err(ForeignOriginal)
  }
  for index, capacity in capacities {
    if !physical_equal(capacity, plan.captures[index]) {
      return Err(ForeignOriginal)
    }
    if capacity.original_input {
      guard capacity.acquisition is Some(acquisition) &&
        value.reads[index] is Some(read) &&
        read.acquisition is Some(original) &&
        physical_equal(original, acquisition) &&
        read.requirement is Some(requirement) &&
        physical_equal(requirement, capacity.requirement) else {
        return Err(ForeignOriginal)
      }
      if capacity.provider is Some((selected, provider)) &&
        (
          !physical_equal(selected, acquisition) ||
          !installed_provider_row_capture_capacity_matches(
            capacity, acquisition, provider,
          )
        ) {
        return Err(ForeignOriginal)
      }
    } else if value.reads[index] is Some(_) || capacity.provider is Some(_) {
      return Err(ForeignOriginal)
    }
  }
  let fits = installed_managed_capture_parent_fits(
    value,
    prepared,
    ledger,
    plan.limits,
  )
  if !fits {
    return Err(InsufficientCapacity)
  }
  // The caller already crossed this Run's actual current boundary and its
  // post-callback original fence. No intervening callback/constructor here.
  Ok(ledger)
}

///|
pub fn installed_managed_capture_plan(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  guard value.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) else {
    return Err(ForeignOriginal)
  }
  match require_installed_managed_run(value) {
    Err(issue) => Err(issue)
    Ok(_) => Ok(plan)
  }
}

///|
/// Typed cause from the actual original DAG constructor is never reclassified
/// as known nonacceptance or a successful None. Failed configuration retains
/// the issued DAG on its existing Run for original cleanup.
pub suberror ClientInstalledCaptureHostIssue {
  Managed(ClientInstalledManagedRunIssue)
  Run(@strategy.RunIssue)
  Compute(Error)
  Configuration
}

///|
/// Bind a registered Compute implementation to the already issued Run and
/// the exact Local dispatch preparation that belongs to it.
pub type ClientInstalledCaptureComputeBinding = (
  ClientInstalledManagedCapturePlan,
  @strategy.CapturedDAG,
) -> Result[@builtin.ConfiguredComputeHost[@strategy.RunIssue], Error]

///|
pub fn open_installed_managed_capture_host(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  sources : Array[@query.CapturedInputSource],
  bind_compute~ : ClientInstalledCaptureComputeBinding? = None,
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedDAG,
  Array[@execution.GeneratedSequence],
) raise ClientInstalledCaptureHostIssue {
  if value.source_free_opening || value.source_free_captured is Some(_) {
    raise Managed(AlreadyBound)
  }
  guard value.captured_preparation is Some(plan) &&
    plan.configuration is Some(_) &&
    sources.length() == installed_plan_source_count(plan) else {
    raise Managed(ForeignOriginal)
  }
  // Bound the snapshot by the retained original occurrence inventory before
  // copying. The subsequent current callback may reenter, not alter this DATA.
  value.source_free_opening = true
  defer {
    value.source_free_opening = false
  }
  let captured = sources.copy()
  open_installed_managed_capture_host_owned(
    value,
    prepared,
    request,
    captured_count=Some(captured.length()),
    bind_compute~,
    (plan, ledger) => {
      for index, input in captured {
        if prepared_installed_managed_whole_source_capacity(plan, index)
          is Some(source) {
          guard @query.captured_source_matches_selected_acquisition(
            input,
            source.original,
          ) else {
            raise Managed(ForeignOriginal)
          }
        } else {
          guard installed_plan_query_capacity(plan, index) is Some(capacity) &&
            @query.captured_source_matches_query(
              input,
              @planning.query_material_owner(
                @planning.query_requirement_material(capacity.requirement),
              ),
            ) else {
            raise Managed(ForeignOriginal)
          }
        }
      }
      @strategy.open_source_inputs_dag(plan.graph, captured, ledger)
    },
  )
}

///|
/// Bind the original plan before the physical providers start its Source tasks.
pub fn open_installed_managed_pending_capture_host(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  keyed~ : @publication_host.ClientKeyedAcquisition?,
  bind_compute~ : ClientInstalledCaptureComputeBinding? = None,
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedDAG,
  Array[@execution.GeneratedSequence],
) raise ClientInstalledCaptureHostIssue {
  if value.source_free_opening || value.source_free_captured is Some(_) {
    raise Managed(AlreadyBound)
  }
  value.source_free_opening = true
  defer {
    value.source_free_opening = false
  }
  open_installed_managed_capture_host_owned(
    value,
    prepared,
    request,
    bind_compute~,
    (plan, ledger) => {
      if keyed is Some(acquisition) {
        guard @publication_host.client_keyed_acquisition_matches_program(
            acquisition, prepared,
          ) &&
          @publication_host.bound_client_keyed_source_port(
            acquisition,
            plan.graph,
          )
          is Some(_) else {
          raise Managed(ForeignOriginal)
        }
      }
      @strategy.open_pending_source_inputs_dag(plan.graph, ledger)
    },
  )
}

///|
fn open_installed_managed_capture_host_owned(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  open : (ClientInstalledManagedCapturePlan, @resources.Ledger) -> Result[
    @strategy.CapturedDAG,
    @strategy.RunIssue,
  ] raise ClientInstalledCaptureHostIssue,
  captured_count~ : Int32? = None,
  bind_compute~ : ClientInstalledCaptureComputeBinding? = None,
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedDAG,
  Array[@execution.GeneratedSequence],
) raise ClientInstalledCaptureHostIssue {
  guard value.captured_preparation is Some(plan) &&
    plan.configuration is Some(_) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) else {
    raise Managed(ForeignOriginal)
  }
  let source_count = installed_plan_source_count(plan)
  if source_count < 1 ||
    (captured_count is Some(count) && count != source_count) ||
    !client_local_capacity_plan_matches(
      plan.capacity_plan,
      plan.compute_sequences,
      plan.capacity_plan.admitted_rows,
    ) {
    raise Managed(ForeignOriginal)
  }
  let ledger = match require_installed_managed_run(value) {
    Err(issue) => raise Managed(issue)
    Ok(ledger) => ledger
  }
  guard plan.configuration is Some(configuration) else { raise Configuration }
  open_current_installed_compute(
    value,
    ledger,
    configuration,
    plan.sequences,
    () => open(plan, ledger),
    bind=bind_compute.map(prepare => run => prepare(plan, run)),
  )
}

///|
pub(all) enum ClientInstalledPendingCaptureIssue {
  PendingCapturePlan
  PendingCaptureRead
  PendingQueryReceipt(@row_source_host.RowHostIssue)
  PendingWholeCapture(@query.CapturedSourceIssue)
  PendingWholeInput(ClientInstalledCaptureHostIssue)
  PendingRestoredInput(ClientSourceCaptureIssue)
}

///|
/// Borrow the exact selected Catalog Query capacity at one checked acquisition slot.
pub fn prepared_installed_catalog_query_capacity(
  plan : ClientInstalledManagedCapturePlan,
  occurrence : Int32,
) -> ClientInstalledCaptureCapacity? {
  guard installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
    capacity.query_selected() &&
    capacity.acquisition is None else {
    return None
  }
  Some(capacity)
}

///|
/// Check the exact saved-Query receiver, which carries no physical selection.
pub fn prepared_installed_restored_query_matches(
  plan : ClientInstalledManagedCapturePlan,
  occurrence : Int32,
  original : ClientInstalledCaptureCapacity,
) -> Bool {
  installed_pending_query_requirement(original) is Some(_) &&
  installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
  physical_equal(capacity, original)
}

///|
/// The selected capacity and the bound delivery must name the same Query.
/// Equal coordinates or a new acquisition from the same Program are foreign.
fn installed_pending_query_original(
  decision : @graph.SourceDecision,
  requirement : @planning.QueryRequirement,
) -> @query.QuerySequence? {
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  if decision.matches_query_read(@query.query_sequence_requirement(sequence)) {
    Some(sequence)
  } else {
    None
  }
}

///|
priv enum InstalledCheckedSourceReceipt {
  CheckedQueryRows(
    Int32,
    ClientInstalledSourceRead,
    @row_source_host.RowSourceCapture,
  )
  CheckedBorrowedQuery(Int32, @query.CapturedInputSource)
  CheckedRestoredSource(ClientAccountedSourceCapture, @query.CapturedInputSource)
  CheckedWholeRows(
    ClientInstalledSourceRead,
    @row_source_host.RowSourceCapture,
    @query.CapturedInputSource,
    ArrayView[@environment.SourcePushdownStepDecision]?,
  )
}

///|
fn installed_restored_source_matches(
  run : @strategy.CapturedDAG,
  plan : ClientInstalledManagedCapturePlan,
  decision : @graph.SourceDecision,
  occurrence : Int32,
  restored : ClientAccountedSourceCapture,
) -> @query.CapturedInputSource? {
  guard physical_equal(restored.ledger, @strategy.captured_dag_ledger(run)) &&
    accounted_client_source_capture_source(restored) is Some(source) else {
    return None
  }
  let matches = match (restored.input_custody, decision.delivery) {
    (QueryCustody(requirement, _), @graph.Completed(_, _)) =>
      installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
      physical_equal(capacity.requirement, requirement) &&
      installed_pending_query_original(decision, requirement) is Some(query) &&
      @query.captured_source_matches_query(source, query)
    (WholeCustody(acquisition, _), @graph.Supply(_) | @graph.OrderedCandidate(_)) =>
      prepared_installed_managed_whole_source_capacity(plan, occurrence)
      is Some(capacity) &&
      physical_equal(capacity.acquisition, acquisition) &&
      decision.matches_whole_read(capacity.original) &&
      @query.captured_source_matches_selected_acquisition(source, capacity.original)
    _ => false
  }
  if matches { Some(source) } else { None }
}

///|
/// Retain the restored original on its managed Read before dispatch. The
/// selected Task will consume this holding through the normal receive path.
pub fn install_restored_pending_source_capture(
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  occurrence : Int32,
  acquisition : Int32,
  restored : ClientAccountedSourceCapture,
) -> Result[Unit, ClientInstalledPendingCaptureIssue] {
  guard owner.captured_preparation is Some(plan) &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    plan.graph.bound_source_decisions() is Ok(decisions) &&
    decisions.at(acquisition) is Some(decision) &&
    decision.direct_read_index() == Some(occurrence) &&
    restored.dag is None &&
    restored.input_dag is None &&
    installed_restored_source_matches(run, plan, decision, occurrence, restored)
    is Some(_) else {
    return Err(PendingCaptureRead)
  }
  match begin_installed_managed_run_source_read(owner, occurrence) {
    Err(_) => Err(PendingCaptureRead)
    Ok(read) => {
      read.start = Started
      read.capture = Some(RestoredInput(restored))
      Ok(())
    }
  }
}

///|
fn check_installed_pending_source_receipt(
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  acquisition : Int32,
  receipt : ClientInstalledPendingCapture,
) -> Result[InstalledCheckedSourceReceipt, ClientInstalledPendingCaptureIssue] {
  guard owner.captured_preparation is Some(plan) &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) &&
    plan.graph.bound_source_decisions() is Ok(decisions) &&
    decisions.at(acquisition) is Some(decision) &&
    decision.direct_read_index() is Some(occurrence) else {
    return Err(PendingCapturePlan)
  }
  let capture = match receipt {
    RestoredInput(restored) => {
      guard owner.reads.get(occurrence) is Some(Some(read)) &&
        require_installed_source_read_current(read) is Ok(_) &&
        read.capture is Some(RestoredInput(original)) &&
        physical_equal(original, restored) &&
        installed_restored_source_matches(run, plan, decision, occurrence, restored)
        is Some(source) else {
        return Err(PendingCaptureRead)
      }
      return Ok(CheckedRestoredSource(restored, source))
    }
    BorrowedInput(requirement, input, holding) => {
      guard decision.delivery is @graph.Completed(port, _) &&
        prepared_installed_catalog_query_capacity(plan, occurrence)
        is Some(capacity) &&
        physical_equal(capacity.requirement, requirement) &&
        installed_pending_query_original(decision, requirement) is Some(query) &&
        @query.captured_source_matches_query(input, query) &&
        @resources.holding_available(
          @strategy.captured_dag_ledger(run),
          holding,
        ) else {
        return Err(PendingCaptureRead)
      }
      match owner.reads.get(occurrence) {
        Some(None) => {
          let ledger = @strategy.captured_dag_ledger(run)
          guard begin_installed_managed_run_source_read(owner, occurrence)
            is Ok(read) else {
            return Err(PendingCaptureRead)
          }
          read.start = Started
          read.requirement = Some(requirement)
          read.capture = Some(receipt)
          guard check_installed_source_read_retained_ledger(read, ledger)
            is Ok(_) &&
            @resources.holding_available(ledger, holding) else {
            return Err(PendingCaptureRead)
          }
        }
        Some(Some(read)) => {
          guard require_installed_source_read_current(read) is Ok(_) &&
            read.capture
            is Some(
              BorrowedInput(
                original_requirement,
                original_input,
                original_holding,
              ),
            ) &&
            physical_equal(requirement, original_requirement) &&
            physical_equal(input, original_input) &&
            physical_equal(holding, original_holding) else {
            return Err(PendingCaptureRead)
          }
        }
        None => return Err(PendingCaptureRead)
      }
      return Ok(CheckedBorrowedQuery(port.task, input))
    }
    OriginalRows(capture) => capture
  }
  // Equal data on the same Ledger can come from a different RowRun. Only
  // the Read retained for this occurrence owns the capture being returned.
  guard owner.reads.get(occurrence) is Some(Some(read)) &&
    require_installed_source_read_current(read) is Ok(_) &&
    read.run is Some(original) else {
    return Err(PendingCaptureRead)
  }
  match read.capture {
    None => ()
    Some(OriginalRows(retained)) if physical_equal(retained, capture) => ()
    Some(_) => return Err(PendingCaptureRead)
  }
  match decision.delivery {
    @graph.Completed(port, _) => {
      guard installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
        read.requirement is Some(requirement) &&
        physical_equal(capacity.requirement, requirement) &&
        installed_pending_query_original(decision, requirement) is Some(_) &&
        @row_source_host.check_row_query_capture_run(capture, original) else {
        return Err(PendingCaptureRead)
      }
      Ok(CheckedQueryRows(port.task, read, capture))
    }
    @graph.Supply(_) | @graph.OrderedCandidate(_) => {
      guard @row_source_host.check_row_input_capture_run(capture, original)
        is Ok(_) &&
        prepared_installed_managed_whole_source_capacity(plan, occurrence)
        is Some(input) &&
        decision.matches_whole_read(input.original) else {
        return Err(PendingCaptureRead)
      }
      @row_source_host.row_capture_source(capture)
      .map_err(issue => PendingWholeCapture(issue))
      .bind(source => {
        guard @query.captured_source_matches_selected_acquisition(
          source,
          input.original,
        ) else {
          return Err(PendingCaptureRead)
        }
        if @query.captured_ordered_query_input(source) is Some(_) {
          guard decision.delivery is @graph.OrderedCandidate(candidate) &&
            @row_source_host.row_ordered_capture_matches_take(
              capture,
              candidate.take,
            ) else {
            return Err(PendingCaptureRead)
          }
        }
        let order_residual = match read.order_residual {
          None => None
          Some(residual) => {
            guard installed_source_order_residual_steps(residual) is Some(steps) else {
              return Err(PendingCaptureRead)
            }
            Some(steps)
          }
        }
        Ok(CheckedWholeRows(read, capture, source, order_residual))
      })
    }
    _ => Err(PendingCapturePlan)
  }
}

///|
fn InstalledCheckedSourceReceipt::retain_original(self : Self) -> Unit {
  match self {
    CheckedQueryRows(_, read, capture)
    | CheckedWholeRows(read, capture, _, _) =>
      read.capture = Some(OriginalRows(capture))
    CheckedBorrowedQuery(_) | CheckedRestoredSource(_) => ()
  }
}

///|
fn complete_installed_pending_source_capture(
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  task : Int32,
  acquisition : Int32,
  receipt : ClientInstalledPendingCapture,
) -> Result[Unit, ClientInstalledPendingCaptureIssue] {
  check_installed_pending_source_receipt(owner, run, acquisition, receipt).bind(checked => {
      let supplied = match checked {
        CheckedQueryRows(receiver, _, capture) if receiver == task =>
          @row_source_host.complete_row_capture_task(capture, run, task).map_err(issue => {
              PendingQueryReceipt(issue)
            },
          )
        CheckedBorrowedQuery(receiver, input) if receiver == task =>
          @strategy.complete_borrowed_captured_acquisition(run, task, input).map_err(issue => {
              PendingWholeInput(Run(issue))
            },
          )
        CheckedRestoredSource(original, source) => {
          let completed = match original.input_custody {
            QueryCustody(_) =>
              @strategy.complete_borrowed_captured_acquisition(run, task, source)
              .map_err(issue => PendingWholeInput(Run(issue)))
              .bind(_ => retain_accounted_client_source_capture_task(original, run, task)
                .map_err(issue => PendingRestoredInput(issue)))
            WholeCustody(_) =>
              @strategy.complete_planned_captured_source(
                run, task, acquisition, source, order_residual=None,
              )
              .map_err(issue => PendingWholeInput(Run(issue)))
              .bind(_ => {
                if original.input_dag is Some(previous) && physical_equal(previous, run) {
                  Ok(())
                } else {
                  retain_accounted_client_source_capture_input(original, run, task)
                  .map_err(issue => PendingRestoredInput(issue))
                }
              })
          }
          completed
        }
        CheckedWholeRows(_, capture, source, order_residual) =>
          @strategy.complete_planned_captured_source(
            run,
            task,
            acquisition,
            source,
            order_residual~,
          )
          .map_err(issue => PendingWholeInput(Run(issue)))
          .bind(_ => {
            if @query.captured_ordered_query_input(source) is Some(_) {
              @row_source_host.check_row_input_compute_binding(
                capture, run, task,
              ).map_err(issue => PendingQueryReceipt(issue))
            } else {
              Ok(())
            }
          })
        _ => Err(PendingCapturePlan)
      }
      supplied.map(_ => checked.retain_original())
    },
  )
}

///|
/// Publication borrows the exact capture already received at this occurrence.
/// Returning its original Read removes the borrow.
pub fn installed_pending_source_capture_original(
  owner : ClientInstalledManagedRun,
  occurrence : Int32,
) -> @row_source_host.RowSourceCapture? {
  match installed_pending_source_receipt_original(owner, occurrence) {
    Some(OriginalRows(capture)) => Some(capture)
    _ => None
  }
}

///|
fn installed_pending_source_receipt_original(
  owner : ClientInstalledManagedRun,
  occurrence : Int32,
) -> ClientInstalledPendingCapture? {
  guard owner.reads.get(occurrence) is Some(Some(read)) &&
    require_installed_source_read_current(read) is Ok(ledger) else {
    return None
  }
  match read.capture {
    Some(OriginalRows(_)) as original if read.run is Some(run) &&
      @row_source_host.row_run_normal_available(run) => original
    Some(BorrowedInput(_, input, holding)) as original if @resources.holding_available(
        ledger, holding,
      ) &&
      @query.captured_source_available(input) => original
    Some(RestoredInput(restored)) as original if accounted_client_source_capture_source(restored)
      is Some(_) => original
    _ => None
  }
}

///|
fn open_current_installed_compute(
  value : ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  configuration : ClientPreparedLocalConfiguration,
  sequences : Array[@execution.GeneratedSequence],
  open : () -> Result[@strategy.CapturedDAG, @strategy.RunIssue] raise ClientInstalledCaptureHostIssue,
  bind~ : ((@strategy.CapturedDAG) -> Result[
    @builtin.ConfiguredComputeHost[@strategy.RunIssue],
    Error,
  ])? = None,
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedDAG,
  Array[@execution.GeneratedSequence],
) raise ClientInstalledCaptureHostIssue {
  let run = match open() {
    Err(issue) => raise Run(issue)
    Ok(run) => run
  }
  bind_current_installed_compute(
    value,
    ledger,
    configuration,
    sequences,
    run,
    bind~,
  )
}

///|
fn bind_current_installed_compute(
  value : ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  configuration : ClientPreparedLocalConfiguration,
  sequences : Array[@execution.GeneratedSequence],
  run : @strategy.CapturedDAG,
  bind~ : ((@strategy.CapturedDAG) -> Result[
    @builtin.ConfiguredComputeHost[@strategy.RunIssue],
    Error,
  ])? = None,
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedDAG,
  Array[@execution.GeneratedSequence],
) raise ClientInstalledCaptureHostIssue {
  value.source_free_captured = Some(run)
  let host : Result[
    @builtin.ConfiguredComputeHost[@strategy.RunIssue],
    ClientInstalledCaptureHostIssue,
  ] = match bind {
    Some(bind) => bind(run).map_err(issue => Compute(issue))
    None =>
      match
        bind_client_local_configuration(run, configuration, 1L, 0L, 0L, 0L) {
        Some(host) => Ok(host)
        None => Err(Configuration)
      }
  }
  match require_installed_managed_run(value) {
    Err(issue) => {
      ignore(reject_client_local_run(run))
      raise Managed(issue)
    }
    Ok(original) =>
      if !physical_equal(original, ledger) {
        ignore(reject_client_local_run(run))
        raise Managed(ForeignOriginal)
      }
  }
  match host {
    Err(issue) => {
      ignore(reject_client_local_run(run))
      raise issue
    }
    Ok(host) => (host, run, sequences)
  }
}

///|
/// Attach this Plan's already admitted original acquisition without generating
/// another declaration/query/Row owner. The actual RowAcquisition retains its
/// full original declaration; no copied wire/CID can supply this constructor.
pub fn begin_installed_managed_capture_read(
  value : ClientInstalledManagedRun,
  occurrence : Int32,
) -> Result[ClientInstalledSourceRead, ClientInstalledManagedRunIssue] {
  guard value.captured_preparation is Some(plan) &&
    installed_plan_query_capacity(plan, occurrence) is Some(capacity) &&
    capacity.original_input &&
    capacity.acquisition is Some(acquisition) else {
    return Err(Unsupported)
  }
  let read = match begin_installed_managed_run_source_read(value, occurrence) {
    Err(issue) => return Err(issue)
    Ok(read) => read
  }
  // No callback/await separates the original Run fence and these assignments.
  read.requirement = Some(capacity.requirement)
  read.acquisition = Some(acquisition)
  Ok(read)
}

///|
/// Existing Query and complete-input Plans borrow the same admitted Request.
/// A backed Request uses its actual phase funding; future whole-run maxima
/// remain validation/operation policy and are not a startup allocation.
fn installed_managed_capture_parent_fits(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  ledger : @resources.Ledger,
  limits : @resources.LedgerLimits,
) -> Bool {
  guard value.preparation is Some(PureManaged(admission, actual)) &&
    physical_equal(actual, prepared) else {
    return false
  }
  match value.preparation_retirement {
    None =>
      installed_effect_limits_fit(limits, @resources.ledger_limits(ledger))
    Some(PurePreparation(original)) =>
      preparation_owned_run_limits_fit(original, admission, prepared, ledger)
    Some(EffectPlanPreparation(_)) => false
  }
}

///|
/// Read the retained physical Plan's result bridge geometry through the same
/// original preparation-owned Run. No current callback, Graph reconstruction,
/// compiler, capacity computation or new output/read authority is issued.
pub fn installed_managed_capture_publication_geometry_original(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> (@strategy.CheckedDAG, @execution.RetainedRowDecodeLimits, Int32, Int32)? {
  guard installed_managed_preparation_admission_original(
      value, prepared, request,
    )
    is Some(_) &&
    value.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    plan.configuration is Some(_) &&
    plan.capacity_plan.graph is Some(graph) &&
    physical_equal(graph, plan.graph) else {
    return None
  }
  let entries = plan.capacity_plan.execution.rows.metadata_entries
  let evidence_entries = plan.capacity_plan.execution.rows.retained_entries
  if entries < 1 || evidence_entries < 1 {
    return None
  }
  Some((plan.graph, plan.capacity_plan.imports.row, entries, evidence_entries))
}

///|
/// Original graph for File Work construction. The terminal prefix owns its
/// Compute geometry, while its capture plan still owns the checked Sources.
pub fn installed_managed_file_work_graph(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> @strategy.CheckedDAG? {
  if terminal_serialization_run_matches(
      owner, request, prepared, compiled, definition,
    ) &&
    owner.captured_preparation is Some(plan) &&
    !plan.whole_sources.is_empty() {
    Some(plan.graph)
  } else {
    installed_managed_capture_publication_geometry_original(
      owner, prepared, request,
    ).map(geometry => geometry.0)
  }
}

///|
/// The original Query requirements from the preparation-owned capture plan.
/// A whole-input or Row provider plan has a different capture shape.
pub fn installed_managed_catalog_query_requirements_original(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Array[@planning.QueryRequirement]? {
  installed_managed_catalog_query_plan_original(value, prepared, request).map(
    prepared_installed_capture_query_requirements,
  )
}

///|
/// Borrow the checked Query requirements in capture order. Complete-input
/// acquisitions have their own inventory and do not appear here.
pub fn prepared_installed_capture_query_requirements(
  plan : ClientInstalledManagedCapturePlan,
) -> Array[@planning.QueryRequirement] {
  plan.captures.map(capacity => capacity.requirement)
}

///|
/// Lend the original Compute registry and funded Local module to a registered
/// implementation. The Plan owns the construction and input/output policies.
pub fn prepared_installed_local_dispatch(
  plan : ClientInstalledManagedCapturePlan,
) -> (@connector.CapabilityRegistry, @local_driver.LocalDispatchPreparation)? {
  guard plan.configuration is Some(configuration) else { return None }
  Some((configuration.registry, configuration.dispatch))
}

///|
pub fn prepared_installed_capture_sequences(
  plan : ClientInstalledManagedCapturePlan,
) -> ArrayView[@execution.GeneratedSequence] {
  plan.sequences[:]
}

///|
/// Reuse the same admitted Catalog Query envelopes and generated task sequences.
/// The original Plan owns their query time and checked graph. The caller gets
/// bounded snapshots of the arrays, with the original handles in task order.
pub fn prepared_installed_catalog_query_inputs(
  plan : ClientInstalledManagedCapturePlan,
  prepared : @publication_host.PreparedClientProgram,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String,
) -> (
  Array[(@planning.QueryRequirement, ClientInstalledCaptureCapacity, Int64)],
  Array[@execution.GeneratedSequence],
)? {
  guard installed_capture_plan_matches_catalog_queries(plan, prepared) &&
    physical_equal(plan.installed_contracts, installed_contracts) &&
    plan.values_body == values_body &&
    plan.fragment_body == Some(fragment_body) else {
    return None
  }
  Some(
    (
      Array::makei(plan.captures.length(), index => {
        let capacity = plan.captures[index]
        (capacity.requirement, capacity, plan.transport_execution_bytes[index])
      }),
      plan.sequences.copy(),
    ),
  )
}

///|
/// Borrow the exact checked Catalog Query Plan from its retained Request and Run.
/// This pure projection grants no new Source, resource, or Store authority.
pub fn installed_managed_catalog_query_plan_original(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> ClientInstalledManagedCapturePlan? {
  guard installed_managed_capture_publication_geometry_original(
      value, prepared, request,
    )
    is Some(_) &&
    value.captured_preparation is Some(plan) &&
    installed_capture_plan_matches_catalog_queries(plan, prepared) else {
    return None
  }
  Some(plan)
}

///|
/// Use the retained Plan's exact inventory to borrow its admitted Run Ledger.
pub fn installed_managed_catalog_query_ledger(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  plan : ClientInstalledManagedCapturePlan,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  guard installed_managed_catalog_query_plan_original(value, prepared, request)
    is Some(original) &&
    physical_equal(original, plan) else {
    return Err(ForeignOriginal)
  }
  prepare_installed_managed_run_ledger(
    value,
    prepared,
    request,
    plan.captures,
    plan.transport_bytes,
    plan.transport_execution_bytes,
    plan.installed_contracts,
    plan.values_body,
    plan.fragment_body,
    plan.ordered_body,
  )
}

///|
fn installed_capture_plan_matches_catalog_queries(
  plan : ClientInstalledManagedCapturePlan,
  prepared : @publication_host.PreparedClientProgram,
) -> Bool {
  let graph = @publication_host.prepared_client_graph(prepared)
  physical_equal(plan.prepared, prepared) &&
  physical_equal(
    @strategy.graph_program(plan.graph),
    @strategy.graph_program(graph),
  ) &&
  plan.graph.bound_source_decisions() is Ok(_) &&
  plan.captures.length() == plan.transport_execution_bytes.length() &&
  plan.sequences.length() == @strategy.graph_task_count(plan.graph) &&
  !plan.captures.is_empty() &&
  plan.captures.all(capacity => {
    !capacity.original_input &&
    capacity.acquisition is None &&
    capacity.provider is None
  })
}
