///|
/// A typed alternative in the existing Source/Compute Plan. It retains one
/// complete original input and its selected provider recipe, never a Query
/// requirement, a second Run or caller-supplied capacity scalars.
struct ClientInstalledWholeSourceCapacity {
  original : @sourceviews.SourceAcquisition
  acquisition : @row_source_host.RowInputAcquisition
  provider : @execution.ExecutionCapacity?
  listing_report : Bool
  complete : @execution.ExecutionCapacity
  serialization : @publication_host.ClientSerializationPlanGraph?
}

///|
// Borrow the actual Host policy retained by this checked Program. A Source
// capture ceiling or observed row count cannot substitute for this owner.
fn installed_source_listing_policy(
  graph : @strategy.CheckedDAG,
) -> @capacity.Policy {
  let identity = @checked.source_identity(@strategy.graph_program(graph))
  let sources = @context.program_identity_sources(identity)
  let operations = @context.program_sources_operations(sources)
  let preparation = @context.operation_profiles_preparation(operations)
  let producers = @context.preparation_sources(preparation)
  let capacity = @context.source_producer_capacity(producers)
  let selected = @context.source_policy_selected(
    @context.source_capacity_context(capacity),
  )
  @environment.capacity_policy(@context.selected_capacity(selected))
}

///|
/// Pre-Plan selection from this exact Prepared/Request invocation. The closed
/// choice retains its actual Query or Source original; reference getters are DATA.
/// Query construction errors cannot select the whole-input constructor.
pub fn select_installed_source_input(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  stage : Int32,
  source_index : Int32,
  whole_model~ : Bool = false,
) -> Result[@sourceviews.SourceAcquisitionRoute, ClientInstalledManagedRunIssue] {
  let identity = @publication_host.prepared_client_identity(prepared)
  if identity.program_definition_cid !=
    @publication_host.client_request_program_cid(request) ||
    identity.parameter_values_cid !=
    @publication_host.client_request_parameters_cid(request) {
    return Err(ForeignOriginal)
  }
  if whole_model {
    let graph = @publication_host.prepared_client_graph(prepared)
    guard @publication_host.prepared_client_composed_infer_count(prepared)
      is Some(count) &&
      count > 0 &&
      @context.program_identity_stage_requests(
        @checked.source_identity(@strategy.graph_program(graph)),
        stage,
      )
      is Some(requests) else {
      return Err(ForeignOriginal)
    }
    return @sourceviews.derive_source_acquisition(
        requests, source_index, 1000000,
      )
      .map(original => @sourceviews.WholeInputRoute(original))
      .map_err(issue => SourceRoute(@sourceviews.SourceInput(issue)))
  }
  select_checked_installed_source_input(prepared, stage, source_index, 1000000)
}

///|
/// Inspect the same checked route for static metadata without issuing a Run.
pub fn select_checked_installed_source_input(
  prepared : @publication_host.PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  max_work : Int32,
) -> Result[@sourceviews.SourceAcquisitionRoute, ClientInstalledManagedRunIssue] {
  let graph = @publication_host.prepared_client_graph(prepared)
  if installed_terminal_serialization_whole_source(
      prepared, graph, stage, source_index,
    ) ||
    (
      stage == 0 &&
      source_index == 0 &&
      @strategy.graph_captured_prefix(graph) == 1 &&
      installed_managed_run_purpose_supported(prepared) &&
      @strategy.graph_requires_acquisition_result_publication(graph)
    ) {
    // Both terminal ordinary Content and a checked root with acquisition
    // results keep the original complete input before Query lowering. This
    // is not fallback from a failed Query or a caller purpose flag.
    guard @context.program_identity_stage_requests(
        @checked.source_identity(@strategy.graph_program(graph)),
        stage,
      )
      is Some(requests) else {
      return Err(SourceAcquisition(@publication_host.MissingRequests))
    }
    return @sourceviews.derive_source_acquisition(
        requests, source_index, max_work,
      )
      .map(original => @sourceviews.WholeInputRoute(original))
      .map_err(issue => SourceRoute(@sourceviews.SourceInput(issue)))
  }
  select_installed_source_input_graph(graph, stage, source_index, max_work~)
}

///|
// Pre-Graph route selection only. The capacity constructor separately
// requires proof from the exact checked terminal serialization component.
fn installed_terminal_serialization_whole_source(
  prepared : @publication_host.PreparedClientProgram,
  graph : @strategy.CheckedDAG,
  stage : Int32,
  source_index : Int32,
) -> Bool {
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, _)] &&
    @publication_host.prepared_client_composed_infer_occurrences(prepared)
    is Some(infers) &&
    infers.is_empty() &&
    @publication_host.select_client_single_keyed_acquisition(prepared)
    is Ok(None) &&
    @publication_host.select_client_direct_acquisition_occurrences(
      prepared, 1000000,
    )
    is Ok(direct) else {
    return false
  }
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  let mut found = false
  for index in 0..<count {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      )
      is Some((original_stage, original_source, upstream)) else {
      return false
    }
    if @strategy.graph_task_unit_index(graph, task) != Some(original_stage) &&
      !(count <= 2 &&
      terminal_serialization_upstream_edge(prepared, task, upstream) is Some(_) &&
      (
        count == 2 ||
        select_installed_source_input_graph(
          graph, original_stage, original_source,
        )
        is Ok(@sourceviews.WholeInputRoute(_))
      )) {
      return false
    }
    found = found ||
      (original_stage == stage && original_source == source_index)
  }
  found
}

///|
/// The same immutable selection for an Effect's checked captured prefix.
/// This projects Requests only; the retained Plan constructs its acquisition.
pub fn select_installed_effect_source_input(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  stage : Int32,
  source_index : Int32,
) -> Result[@sourceviews.SourceAcquisitionRoute, ClientInstalledManagedRunIssue] {
  if !installed_effect_managed_request_matches(prepared, request) {
    return Err(ForeignOriginal)
  }
  select_installed_source_input_graph(
    installed_managed_owner_graph(Effect(prepared)),
    stage,
    source_index,
  )
}

///|
fn select_installed_source_input_graph(
  graph : @strategy.CheckedDAG,
  stage : Int32,
  source_index : Int32,
  max_work~ : Int32 = 1000000,
) -> Result[@sourceviews.SourceAcquisitionRoute, ClientInstalledManagedRunIssue] {
  guard @context.program_identity_stage_requests(
      @checked.source_identity(@strategy.graph_program(graph)),
      stage,
    )
    is Some(requests) else {
    return Err(SourceAcquisition(@publication_host.MissingRequests))
  }
  @sourceviews.select_source_acquisition_route(requests, source_index, max_work).map_err(issue => {
      SourceRoute(issue)
    },
  )
}

///|
const INSTALLED_ROW_WIRE_BYTES = 1000000

///|
/// The existing installed Row input profile, shared by Pure and Effect
/// constructors. Source row/page policy is retained exactly as configured;
/// this DATA neither admits resources nor grants a physical read.
pub fn installed_row_input_policy(
  max_rows : Int32,
  max_page_bytes : Int32,
  max_page_nodes : Int32,
  max_page_depth : Int32,
  max_page_rows : Int32,
) -> @row_source_host.RowInputLimits {
  {
    max_rows,
    page: {
      max_bytes: max_page_bytes,
      max_nodes: max_page_nodes,
      max_depth: max_page_depth,
      max_rows: max_page_rows,
    },
    retention: {
      max_nodes: 100000,
      max_text_bytes: 500000,
      max_depth: 100,
      max_work: 20000000,
    },
    wire: {
      max_columns: 100,
      max_order_work: 100000,
      max_bytes: INSTALLED_ROW_WIRE_BYTES,
      max_nodes: 100000,
      max_depth: 100,
    },
  }
}

///|
/// The original RowRun funds actual admitted values and the retained wire.
/// The physical reader keeps its separately selected per-page bounds.
pub fn installed_materialized_row_input_policy(
  window : @row_source_host.RowPageLimits,
) -> @row_source_host.RowInputLimits {
  let (values, _, _) = client_local_execution_limits()
  let rows = client_local_materialized_row_ceiling(
    client_local_resource_policy(),
  ).unwrap()
  let bytes = client_local_retained_byte_ceiling().to_int()
  let original = installed_row_input_policy(
    rows,
    window.max_bytes,
    window.max_nodes,
    window.max_depth,
    window.max_rows,
  )
  {
    ..original,
    retention: materialized_local_value_limits(values),
    wire: { ..original.wire, max_bytes: bytes, max_nodes: bytes, },
  }
}

///|
/// A declared relation document funds its live syntax and keeps the selected
/// work bound for parsing and identity.
pub fn installed_projected_file_input_policy(
  window : @row_source_host.RowPageLimits,
) -> @row_source_host.RowInputLimits {
  let bytes = client_local_retained_byte_ceiling().to_int()
  let (values, _, _) = client_local_execution_limits()
  let limits = installed_materialized_row_input_policy({
    ..window,
    max_bytes: bytes,
    max_nodes: bytes,
  })
  { ..limits, retention: { ..limits.retention, max_work: values.max_work, }, }
}

///|
/// Bound complete input by the trusted Source installation's selected page
/// envelope. The Host's output-artifact ceiling is a different semantic scope.
/// These are maximum DATA sizes, not initial demand or a Resource grant: every
/// actual page and retained input still grows the SAME Request reservation.
/// Explicit RowInputLimits callers keep their independently selected bounds.
pub fn installed_source_row_input_policy(
  max_pages : Int32,
  max_rows : Int32,
  max_page_bytes : Int32,
  max_page_nodes : Int32,
  max_page_depth : Int32,
  max_page_rows : Int32,
) -> Result[@row_source_host.RowInputLimits, ClientInstalledManagedRunIssue] {
  if max_pages <= 0 || max_page_bytes <= 0 {
    return Err(Unsupported)
  }
  guard @execution.checked_preparation_add_product(
      0L,
      max_pages.to_int64(),
      max_page_bytes.to_int64(),
    )
    is Some(aggregate) else {
    return Err(Unsupported)
  }
  // Complete row/identity codecs use Int byte counts. A larger service envelope
  // does not make small actual inputs invalid and does not change that ABI.
  let bytes = Int64::min(aggregate, 2147483647L).to_int()
  let original = installed_row_input_policy(
    max_rows, max_page_bytes, max_page_nodes, max_page_depth, max_page_rows,
  )
  Ok({
    ..original,
    retention: { ..original.retention, max_text_bytes: bytes, },
    wire: { ..original.wire, max_bytes: bytes, },
  })
}

///|
/// Derive this actual input inside the Request's already admitted Plan phase.
/// The same installed contracts and bound sequence are consumed, not emitted
/// and readmitted. Source declaration lifetime stays with initial material.
pub fn prepare_installed_whole_source_capacity(
  prepared : @publication_host.PreparedClientProgram,
  original : @sourceviews.SourceAcquisition,
  declaration : @row_source_host.RowDeclaration,
  contracts : ClientInstalledSequenceContracts,
  limits : @row_source_host.RowInputLimits,
  provider : @execution.ExecutionCapacity?,
  serialization~ : @publication_host.ClientSerializationPlanGraph? = None,
  listing_report~ : @execution.ExecutionCapacity? = None,
  projected_document~ : Bool = false,
) -> Result[ClientInstalledWholeSourceCapacity, ClientInstalledManagedRunIssue] {
  prepare_installed_whole_source_capacity_original(
    prepared,
    original,
    Row(declaration),
    contracts,
    limits,
    provider,
    serialization~,
    listing_report~,
    projected_document~,
  )
}

///|
/// The installed DuckDB implementation projects its already checked Catalog
/// SourceView instead of regenerating an unrelated row declaration.
pub fn prepare_installed_catalog_whole_source_capacity(
  prepared : @publication_host.PreparedClientProgram,
  original : @sourceviews.SourceAcquisition,
  contracts : ClientInstalledSequenceContracts,
  registration : String,
  limits : @row_source_host.RowInputLimits,
  serialization~ : @publication_host.ClientSerializationPlanGraph? = None,
  input_only~ : Bool = false,
) -> Result[ClientInstalledWholeSourceCapacity, ClientInstalledManagedRunIssue] {
  // This installed table binding has no parameterized Source Request compiler.
  // Preserve that checked payload by refusing it, never by dropping fields.
  if @sourceviews.parameterized_request_field_count(
      @sourceviews.source_acquisition_request(original),
    ) !=
    0 {
    return Err(Unsupported)
  }
  prepare_installed_whole_source_capacity_original(
    prepared,
    original,
    Catalog(registration),
    contracts,
    limits,
    None,
    serialization~,
    input_only~,
  )
}

///|
priv enum WholeSourceDeclaration {
  Row(@row_source_host.RowDeclaration)
  Catalog(String)
}

///|
fn prepare_installed_whole_source_capacity_original(
  prepared : @publication_host.PreparedClientProgram,
  original : @sourceviews.SourceAcquisition,
  declaration : WholeSourceDeclaration,
  contracts : ClientInstalledSequenceContracts,
  limits : @row_source_host.RowInputLimits,
  provider : @execution.ExecutionCapacity?,
  serialization~ : @publication_host.ClientSerializationPlanGraph? = None,
  input_only~ : Bool = false,
  listing_report~ : @execution.ExecutionCapacity? = None,
  projected_document~ : Bool = false,
) -> Result[ClientInstalledWholeSourceCapacity, ClientInstalledManagedRunIssue] {
  let stage = @sourceviews.declaration(
      @sourceviews.mode_input(@sourceviews.source_acquisition_mode(original)),
    ).stage_index
  let ordinal = @sourceviews.source_acquisition_source_index(original)
  let graph = @publication_host.prepared_client_graph(prepared)
  guard @publication_host.client_source_acquisition_matches_program(
      prepared, stage, ordinal, original,
    ) &&
    @strategy.graph_stage_operation_task(graph, stage, 0) is Some(task) else {
    return Err(ForeignOriginal)
  }
  // The same nominal Source original already attests a bounded snapshot and
  // bound request. Its correspondence above selects THIS complete sequence;
  // inspecting the narrower Query grammar again would discard root placement
  // and reject the complete-input choice made from the checked Result graph.
  let sequence = match serialization {
    None if input_only => {
      // An inline Model can share this task. Whole acquisition consumes its
      // checked input and leaves all Compute steps to the retained Model module.
      guard @strategy.graph_task_owner(graph, task) is Some(bound) &&
        @sourceviews.source_acquisition_input(original) is @pipeline.Input(port) else {
        return Err(ForeignOriginal)
      }
      match
        @lower.prepare_sequence_prefix(
          bound,
          -1,
          @publication_host.prepared_client_values_sequence_limits(prepared),
          original_input=Some(port),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Sequence(issue))
      }
    }
    Some(_) if input_only => return Err(ForeignOriginal)
    None =>
      match
        @publication_host.prepare_prepared_client_full_sequence(
          prepared,
          task,
          @publication_host.prepared_client_values_sequence_limits(prepared),
        ) {
        Ok(value) => value
        Err(_) => return Err(Unsupported)
      }
    Some(component) => {
      guard @publication_host.client_serialization_plan_direct_occurrences(
          component, prepared,
        )
        is Some(occurrences) &&
        @sourceviews.source_acquisition_input(original) is @pipeline.Input(slot) &&
        @strategy.graph_task_owner(graph, task) is Some(owner) &&
        @strategy.graph_task_owner(graph, component.task) is Some(receiver) &&
        (
          physical_equal(receiver, owner) ||
          (
            @publication_host.client_direct_acquisition_occurrence_count(
              occurrences,
            ) <=
            2 &&
            terminal_serialization_upstream_edge(prepared, component.task, task)
            is Some(_)
          )
        ) else {
        return Err(ForeignOriginal)
      }
      let count = @publication_host.client_direct_acquisition_occurrence_count(
        occurrences,
      )
      let mut found = false
      for index in 0..<count {
        if @publication_host.client_direct_acquisition_occurrence_at(
            occurrences, index,
          ) ==
          Some((stage, ordinal, task)) {
          found = true
          break
        }
      }
      if !found {
        return Err(ForeignOriginal)
      }
      // The observation is an original checked Input, not a terminal task
      // completion. It never lowers, runs or claims the Content operation.
      match
        @lower.prepare_sequence_prefix(
          owner,
          -1,
          @publication_host.prepared_client_values_sequence_limits(prepared),
          original_input=Some(slot),
        ) {
        Ok(value) => value
        Err(_) => return Err(Unsupported)
      }
    }
  }
  let program = @checked.source_identity(
    @strategy.graph_program(@publication_host.prepared_client_graph(prepared)),
  )
  let policy = Some(
    installed_source_listing_policy(
      @publication_host.prepared_client_graph(prepared),
    ),
  )
  let acquisition = match
    (match declaration {
      Row(declaration) =>
        @row_source_host.prepare_row_input_acquisition(
          original,
          program,
          sequence,
          contracts.original.value.contracts,
          declaration,
          limits,
          listing_policy=policy,
          projected_document~,
        )
      Catalog(registration) =>
        @row_source_host.prepare_catalog_row_input_acquisition(
          original,
          program,
          sequence,
          contracts.original.value.contracts,
          registration,
          limits,
          listing_policy=policy,
        )
    }) {
    Ok(value) => value
    Err(_) => return Err(Unsupported)
  }

  let listing_report = listing_report is Some(_) &&
    @row_source_host.row_input_acquisition_is_listing(acquisition)
  match
    installed_whole_source_capture_capacity(
      original,
      acquisition,
      provider,
      listing_report~,
    ) {
    Some(value) => Ok({ ..value, serialization, })
    None => Err(Unsupported)
  }
}

///|
pub fn installed_whole_source_original(
  value : ClientInstalledWholeSourceCapacity,
) -> @sourceviews.SourceAcquisition {
  value.original
}

///|
pub fn installed_whole_source_acquisition(
  value : ClientInstalledWholeSourceCapacity,
) -> @row_source_host.RowInputAcquisition {
  value.acquisition
}

///|
/// The Model dependency body has its own publication ceiling. A larger
/// acquisition may still select a narrower dependency body.
pub fn installed_whole_source_dependency_body_limit(
  value : ClientInstalledWholeSourceCapacity,
) -> Int32 {
  Int32::min(
    INSTALLED_ROW_WIRE_BYTES,
    @row_source_host.row_input_acquisition_limits(value.acquisition).wire.max_bytes,
  )
}

///|
pub fn installed_whole_source_capacity_bytes(
  value : ClientInstalledWholeSourceCapacity,
) -> (Int64, Int64) {
  (
    @execution.execution_capacity_retained_bytes(value.complete),
    @execution.execution_capacity_execution_bytes(value.complete),
  )
}

///|
/// Read immutable correspondence without callbacks or a new resource claim.
pub fn check_installed_whole_source_capacity(
  value : ClientInstalledWholeSourceCapacity,
  acquisition : @row_source_host.RowInputAcquisition,
  provider : @execution.ExecutionCapacity,
) -> Bool {
  physical_equal(value.acquisition, acquisition) &&
  value.provider is Some(selected) &&
  physical_equal(selected, provider)
}

///|
/// The Site reader executes the original listing and needs no second provider.
pub fn check_installed_whole_listing_capacity(
  value : ClientInstalledWholeSourceCapacity,
  acquisition : @row_source_host.RowInputAcquisition,
) -> Bool {
  physical_equal(value.acquisition, acquisition) &&
  value.provider is None &&
  value.listing_report
}

///|
/// Borrowed immutable correspondence only. The read entrance still checks
/// its same current parent and expected physical Ledger before starting work.
pub fn installed_whole_source_read_capacity_matches(
  read : ClientInstalledSourceRead,
  value : ClientInstalledWholeSourceCapacity,
  acquisition : @row_source_host.RowInputAcquisition,
  provider : @execution.ExecutionCapacity,
) -> Bool {
  read.original is Some(original) &&
  physical_equal(original, read) &&
  read.ledger is Some(_) &&
  read.whole_input is Some(selected) &&
  physical_equal(selected, value) &&
  check_installed_whole_source_capacity(value, acquisition, provider)
}

///|
/// Closed immutable variant selection, not current authority or capacity.
pub fn installed_managed_source_input_kind(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Result[String, ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.ledger is Some(_) &&
    physical_equal(owner.request, request) else {
    return Err(ForeignOriginal)
  }
  if owner.preparation is Some(PreparationContentManaged(_, actual)) {
    // The same adopted keyed Plan retains a Direct Row acquisition, whose
    // original requirement is a Query. This is the closed variant selected by
    // the existing Content read handoff, not a new query/current/grant/quote.
    guard physical_equal(actual, prepared) &&
      owner.content is KeyedContent(selected, _) &&
      physical_equal(selected.prepared, prepared) &&
      selected.direct.original_input &&
      selected.direct.provider is None &&
      selected.direct.acquisition is Some(_) else {
      return Err(ForeignOriginal)
    }
    return Ok("query")
  }
  guard owner.preparation is Some(PureManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) else {
    return Err(ForeignOriginal)
  }
  Ok(if !plan.whole_sources.is_empty() { "whole-input" } else { "query" })
}

///|
/// Result placement belongs to this exact adopted Plan's physical graph.
/// This is immutable DATA; it does not authorize execution or check current.
pub fn installed_managed_acquisition_result_publication(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Result[Bool, ClientInstalledManagedRunIssue] {
  guard value.original is Some(original) &&
    physical_equal(original, value) &&
    value.ledger is Some(_) &&
    value.preparation is Some(PureManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    physical_equal(value.request, request) else {
    return Err(ForeignOriginal)
  }
  let graph = if value.captured_preparation is Some(plan) {
    guard physical_equal(plan.prepared, prepared) &&
      physical_equal(plan.request, request) else {
      return Err(ForeignOriginal)
    }
    plan.graph
  } else {
    guard value.source_free_preparation is Some(plan) &&
      plan.owner is Pure(original) &&
      physical_equal(original, prepared) else {
      return Err(ForeignOriginal)
    }
    installed_managed_owner_graph(plan.owner)
  }
  Ok(@strategy.graph_requires_acquisition_result_publication(graph))
}

///|
/// Reuse the existing admitted Run Ledger for its exact complete-input Plan.
/// No Query-capacity array, new limits, reservation or Ledger is constructed.
pub fn installed_managed_whole_source_ledger(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  capacity : ClientInstalledWholeSourceCapacity,
  transfer : Int64,
  scratch : Int64,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  installed_managed_whole_sources_ledger(
    value,
    prepared,
    request,
    [capacity],
    [transfer],
    [scratch],
  )
}

///|
pub fn installed_managed_whole_sources_ledger(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  capacities : Array[ClientInstalledWholeSourceCapacity],
  transfer : Array[Int64],
  scratch : Array[Int64],
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  match check_installed_managed_run_binding(value, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let ledger = match require_installed_managed_run(value) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard value.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    !plan.whole_sources.is_empty() &&
    capacities.length() == plan.whole_sources.length() &&
    transfer == plan.transport_bytes &&
    scratch == plan.transport_execution_bytes &&
    value.reads.length() == capacities.length() else {
    return Err(ForeignOriginal)
  }
  for index, capacity in capacities {
    guard physical_equal(plan.whole_sources[index], capacity) &&
      value.reads[index] is Some(read) &&
      read.original is Some(original) &&
      physical_equal(original, read) &&
      read.ledger is Some(original_ledger) &&
      physical_equal(original_ledger, ledger) &&
      read.managed_run is Some((original_run, slot)) &&
      slot == index &&
      physical_equal(original_run, value) &&
      read.whole_input is Some(original_capacity) &&
      physical_equal(original_capacity, capacity) else {
      return Err(ForeignOriginal)
    }
  }
  if !installed_managed_capture_parent_fits(
      value,
      prepared,
      ledger,
      plan.limits,
    ) {
    return Err(InsufficientCapacity)
  }
  Ok(ledger)
}

///|
pub fn installed_whole_source_capture_capacity(
  original : @sourceviews.SourceAcquisition,
  acquisition : @row_source_host.RowInputAcquisition,
  provider : @execution.ExecutionCapacity?,
  listing_report~ : Bool = false,
) -> ClientInstalledWholeSourceCapacity? {
  guard @row_source_host.row_input_acquisition_matches_source(
      acquisition, original,
    ) &&
    @row_source_host.row_input_acquisition_capacity(
      acquisition,
      provider,
      listing_report~,
    )
    is Some(complete) else {
    return None
  }
  Some({
    original,
    acquisition,
    provider,
    listing_report,
    complete,
    serialization: None,
  })
}

///|
/// The existing Run retains this same input preparation and reader response
/// borrow before another fallible callback can escape. No second admission or
/// raw Ledger is exposed to the provider.
pub fn begin_installed_managed_whole_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
) -> Result[
  (
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  begin_installed_managed_whole_source_read_original(
    owner,
    prepared,
    request,
    Some(declaration),
    None,
    0,
  )
}

///|
/// Native's original entered Ledger and the selected transport are checked
/// with this same read acquisition. Do not call a second callbackful Ledger
/// getter immediately after creating the read. Original partial read custody
/// remains on the same Run if a post-current constructor fence refuses.
pub fn begin_installed_managed_whole_source_read_on_ledger(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  expected : ClientInstalledWholeSourceCapacity,
  ledger : @resources.Ledger,
  transfer : Int64,
  scratch : Int64,
) -> Result[
  (
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  guard owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    plan.whole_sources.length() == 1 &&
    physical_equal(plan.whole_sources[0], expected) &&
    plan.transport_bytes.length() == 1 &&
    plan.transport_bytes[0] == transfer &&
    plan.transport_execution_bytes.length() == 1 &&
    plan.transport_execution_bytes[0] == scratch &&
    owner.ledger is Some(original) &&
    physical_equal(original, ledger) else {
    return Err(ForeignOriginal)
  }
  let acquired = match
    begin_installed_managed_whole_source_read_original(
      owner,
      prepared,
      request,
      Some(declaration),
      Some(expected),
      0,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard owner.captured_preparation is Some(after) &&
    physical_equal(after, plan) &&
    owner.ledger is Some(original) &&
    physical_equal(original, ledger) &&
    acquired.0.ledger is Some(actual) &&
    physical_equal(actual, ledger) else {
    return Err(ForeignOriginal)
  }
  if !installed_managed_capture_parent_fits(
      owner,
      prepared,
      ledger,
      plan.limits,
    ) {
    return Err(InsufficientCapacity)
  }
  Ok(acquired)
}

///|
pub fn begin_installed_managed_catalog_whole_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  source : ClientInstalledWholeSourceCapacity,
  occurrence~ : Int32 = 0,
) -> Result[
  (
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  begin_installed_managed_whole_source_read_original(
    owner,
    prepared,
    request,
    None,
    Some(source),
    occurrence,
  )
}

///|
pub fn begin_installed_managed_whole_source_read_at(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  occurrence : Int32,
) -> Result[
  (
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  begin_installed_managed_whole_source_read_original(
    owner,
    prepared,
    request,
    Some(declaration),
    None,
    occurrence,
  )
}

///|
fn begin_installed_managed_whole_source_read_original(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration?,
  expected : ClientInstalledWholeSourceCapacity?,
  occurrence : Int32,
) -> Result[
  (
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  guard owner.preparation is Some(PureManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    physical_equal(owner.request, request) &&
    owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, request) &&
    plan.whole_sources.get(occurrence) is Some(source) else {
    return Err(ForeignOriginal)
  }
  if expected is Some(actual) && !physical_equal(actual, source) {
    return Err(ForeignOriginal)
  }
  if declaration is Some(declaration) {
    match
      @row_source_host.check_row_input_acquisition_original(
        source.acquisition,
        declaration,
        source.original,
      ) {
      Ok(_) => ()
      Err(_) => return Err(ForeignOriginal)
    }
  }
  let read = match begin_installed_managed_run_source_read(owner, occurrence) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard owner.captured_preparation is Some(after) &&
    physical_equal(after, plan) &&
    owner.preparation is Some(PureManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    physical_equal(owner.request, request) else {
    return Err(ForeignOriginal)
  }
  read.declaration = declaration
  read.whole_input = Some(source)
  Ok((read, source.original, source.acquisition, source))
}

///|
pub fn start_installed_whole_source_read_rows(
  read : ClientInstalledSourceRead,
  acquisition : @row_source_host.RowInputAcquisition,
  nonce : String,
  original_stop : (@row_source_host.RowAttempt) -> Bool,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  expected_ledger~ : @resources.Ledger? = None,
) -> Result[@row_source_host.RowRun, ClientInstalledSourceReadIssue] {
  let ledger = match require_installed_source_read_current(read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard read.whole_input is Some(selected) &&
    physical_equal(selected.acquisition, acquisition) else {
    return Err(ForeignOriginal)
  }
  if expected_ledger is Some(original) && !physical_equal(original, ledger) {
    return Err(ForeignOriginal)
  }
  if !(read.start is Unstarted) {
    return Err(AlreadyStarted)
  }
  read.start = Constructing
  retain_installed_source_read_run(
    read,
    @row_source_host.start_accounted_row_input_acquisition(
      acquisition,
      selected.provider,
      nonce,
      original_stop,
      ledger,
      transfer_bytes,
      execution_bytes,
      listing_report=selected.listing_report,
    ),
  )
}

///|
/// Capture the completed Whole RowRun on its existing Read owner.
pub fn capture_installed_whole_source_read(
  read : ClientInstalledSourceRead,
) -> Result[@row_source_host.RowSourceCapture, ClientInstalledSourceReadIssue] {
  require_installed_source_read_current(read).bind(_ => {
    guard read.whole_input is Some(_) &&
      read.run is Some(run) &&
      read.capture is None else {
      return Err(Unbound)
    }
    @row_source_host.capture_row_run(run)
    .map_err(issue => ClientInstalledSourceReadIssue::Acquisition(issue))
    .map(capture => {
      read.capture = Some(capture)
      capture
    })
  })
}

///|
/// Complete input and actual Compute coexist on the same Request parent.
/// Construction of these originals must already be held by that parent; this
/// immutable plan describes later overlap, not permission or retroactive credit.
pub fn prepare_installed_managed_whole_source_plan(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  source : ClientInstalledWholeSourceCapacity,
  transport_bytes : Int64,
  transport_execution_bytes : Int64,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  runtime_admission~ : Bool = false,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  prepare_installed_managed_whole_sources_plan(
    prepared,
    request,
    [source],
    [transport_bytes],
    [transport_execution_bytes],
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    retained_output~,
    provider_factory~,
    runtime_admission~,
  )
}

///|
/// Complete checked inputs use the same captured Plan/Compute engine. Every
/// occurrence retains its real Source original; no completed task is invented.
pub fn prepare_installed_managed_whole_sources_plan(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  sources : Array[ClientInstalledWholeSourceCapacity],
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
  runtime_admission~ : Bool = false,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  if sources.is_empty() {
    return Err(Unsupported)
  }
  prepare_installed_managed_capture_plan_owned(
    prepared,
    request,
    [],
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    false,
    retained_output~,
    provider_factory~,
    query_time~,
    runtime_admission~,
    whole_sources=sources,
  )
}

///|
/// Consume the bound original invocation on the existing Request.
fn prepare_installed_managed_whole_sources_plan_at_query_time(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  sources : Array[ClientInstalledWholeSourceCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  invocation : ClientInstalledCapturePlanInvocation?,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  runtime_admission~ : Bool = false,
) -> Result[ClientInstalledManagedCapturePlan, ClientInstalledManagedRunIssue] {
  guard invocation is Some((original, original_request, compiled, definition)) &&
    physical_equal(original_request, request) else {
    return Err(ForeignOriginal)
  }
  match
    @publication_host.client_query_time_preparation_context_for_run(
      original, prepared, compiled, definition, request,
    ) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  prepare_installed_managed_whole_sources_plan(
    prepared,
    request,
    sources,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    query_time=Some(original),
    retained_output~,
    provider_factory~,
    runtime_admission~,
  )
}

///|
/// Fixed native projection of the original checked complete input. The same
/// installed SQL byte policy bounds escaping before any quoted SQL is built.
pub fn render_installed_catalog_source_sql(
  capacity : ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  max_bytes : Int32,
) -> Result[String, @row_source_host.RowHostIssue] {
  if @sourceviews.parameterized_request_field_count(
      @sourceviews.source_acquisition_request(capacity.original),
    ) !=
    0 {
    return Err(@row_source_host.InvalidSpecification)
  }
  if database_schema.is_empty() || table.is_empty() {
    return Err(@row_source_host.InvalidSpecification)
  }
  let columns = @row_source_host.row_input_acquisition_columns(
    installed_whole_source_acquisition(capacity),
  )
  // Preflight the SAME installed SQL limit before materializing quoted names.
  if max_bytes < 13 {
    return Err(@row_source_host.InvalidSpecification)
  }
  let mut remaining = max_bytes - 13 // SELECT and FROM keywords
  let reserve_name = fn(name : String) {
    if remaining < 2 {
      return false
    }
    remaining -= 2
    for character in name {
      let scalar = character.to_int()
      if scalar >= 0xD800 && scalar <= 0xDFFF {
        return false
      }
      let bytes = if scalar <= 0x7F {
        1
      } else if scalar <= 0x7FF {
        2
      } else if scalar <= 0xFFFF {
        3
      } else {
        4
      }
      let bytes = bytes + (if character == '"' { 1 } else { 0 })
      if remaining < bytes {
        return false
      }
      remaining -= bytes
    }
    true
  }
  for index, name in columns {
    if index > 0 {
      if remaining < 2 {
        return Err(@row_source_host.InvalidSpecification)
      }
      remaining -= 2
    }
    if !reserve_name(name) {
      return Err(@row_source_host.InvalidSpecification)
    }
  }
  if !reserve_name(database_schema) || !reserve_name(table) || remaining < 1 {
    return Err(@row_source_host.InvalidSpecification)
  }
  let quote = fn(name : String) {
    let output = StringBuilder()
    output.write_char('"')
    for character in name {
      if character == '"' {
        output.write_char('"')
      }
      output.write_char(character)
    }
    output.write_char('"')
    output.to_string()
  }
  Ok(
    "SELECT " +
    columns.map(quote).join(", ") +
    " FROM " +
    quote(database_schema) +
    "." +
    quote(table),
  )
}

///|
/// Retain the original DuckDB Catalog input and the installed column transport limits.
pub fn prepare_installed_duckdb_whole_source_capacity(
  prepared : @publication_host.PreparedClientProgram,
  selection : @sourceviews.SourceAcquisitionRoute,
  contracts : ClientInstalledSequenceContracts,
  registration : String,
  max_rows : Int32,
  max_page_bytes : Int32,
  max_page_nodes : Int32,
  max_page_depth : Int32,
  max_page_rows : Int32,
  input_only~ : Bool = false,
  serialization~ : @publication_host.ClientSerializationPlanGraph? = None,
) -> Result[ClientInstalledWholeSourceCapacity, ClientInstalledManagedRunIssue] {
  guard selection is @sourceviews.WholeInputRoute(original) else {
    return Err(Unsupported)
  }
  if max_page_depth != @duckdb_input.transport_column_frame_depth() {
    return Err(Unsupported)
  }
  let selected = @sourceviews.mode_input(
    @sourceviews.source_acquisition_mode(original),
  )
  let schema = @environment.source_request_schema(
    @sourceviews.selected_contract(selected),
  )
  let limits = installed_row_input_policy(
    max_rows, max_page_bytes, max_page_nodes, max_page_depth, max_page_rows,
  )
  prepare_installed_catalog_whole_source_capacity(
    prepared,
    original,
    contracts,
    registration,
    {
      ..limits,
      wire: { ..limits.wire, max_columns: @schema.field_count(schema), },
    },
    input_only~,
    serialization~,
  )
}

///|
/// Admit one charged column frame against the exact bound whole-source Read.
pub fn accept_installed_duckdb_whole_source_page(
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  charge : @row_source_host.RowPageCharge,
  fields_wire : String,
  columns_wire : String,
  rows : Int32,
) -> Result[Int32, @row_source_host.RowHostIssue] {
  match @row_source_host.check_native_row_input_original(run, acquisition) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  let schema = @row_source_host.row_input_acquisition_schema(acquisition)
  let width = @schema.field_count(schema)
  if rows < 0 ||
    rows > limits.page.max_rows ||
    width <= 0 ||
    rows > 2147483647 / width {
    return Err(@row_source_host.InvalidSpecification)
  }
  let transport : @duckdb_input.TransportColumnLimits = {
    max_bytes: limits.page.max_bytes,
    max_nodes: limits.page.max_nodes,
    max_columns: limits.wire.max_columns,
    max_rows: limits.page.max_rows,
    max_text_bytes: limits.retention.max_text_bytes,
  }
  let fields = match
    @duckdb_input.decode_physical_fields(fields_wire, transport) {
    Ok(value) => value
    Err(_) => return Err(@row_source_host.InvalidSpecification)
  }
  let columns = match
    @duckdb_input.decode_transport_columns(columns_wire, transport) {
    Ok(value) => value
    Err(_) => return Err(@row_source_host.InvalidSpecification)
  }
  if fields.length() != width || columns.length() != width {
    return Err(@row_source_host.InvalidSpecification)
  }
  let mappings = []
  for index in 0..<width {
    let field = @schema.field_at(schema, index).unwrap()
    if fields[index].0 != @schema.field_reference_name(field) ||
      @decode.array_length(columns[index]) != Some(rows) {
      return Err(@row_source_host.InvalidSpecification)
    }
    match
      @duckdb_input.prepare_value_mapping(
        fields[index].1,
        @schema.field_contract(field),
      ) {
      Ok(value) => mappings.push(value)
      Err(_) => return Err(@row_source_host.InvalidSpecification)
    }
  }
  let values = []
  for row in 0..<rows {
    let cells = []
    for column in 0..<width {
      match
        @duckdb_input.admit_physical_value(
          mappings[column],
          @decode.element_at(columns[column], row).unwrap(),
          {
            max_nodes: limits.retention.max_nodes,
            max_depth: limits.retention.max_depth,
            max_text_bytes: limits.retention.max_text_bytes,
          },
        ) {
        Ok(value) => cells.push(value)
        Err(_) => return Err(@row_source_host.InvalidSpecification)
      }
    }
    values.push(cells)
  }
  @row_source_host.accept_charged_row_run_values(
    run,
    charge,
    fields.map(value => value.0),
    values,
  )
}
