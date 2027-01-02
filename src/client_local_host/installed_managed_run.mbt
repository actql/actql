///|
/// A same-Host consumer of the selected Resource admission, not another
/// capacity issuer. Any Source reads and the managed DAG borrow this one Ledger.
priv enum ClientInstalledManagedRunOriginal {
  PureManaged(
    @resources.PreparedRunAdmission[@publication_host.PreparedClientProgram],
    @publication_host.PreparedClientProgram,
  )
  PlannedEffectManaged(
    @resources.PreparedRunAdmission[ClientInstalledEffectManagedPlan],
    ClientInstalledEffectManagedPlan,
  )
  PreparationContentManaged(
    @resources.PreparedRunAdmission[@publication_host.PreparedClientProgram],
    @publication_host.PreparedClientProgram,
  )
}

///|
struct ClientInstalledManagedRun {
  mut original : ClientInstalledManagedRun?
  mut preparation : ClientInstalledManagedRunOriginal?
  request : @publication_host.ClientRequestIdentity
  mut ledger : @resources.Ledger?
  mut cleanup_observer : ((@resources.Ledger) -> Unit)?
  reads : Array[ClientInstalledSourceRead?]
  mut content : ClientInstalledContentPreparation
  model_prefixes : Array[((Int32, Int32, Int32), ClientSerializationPrefix)]
  mut serialization_prefix : ClientSerializationPrefix?
  keyed_reads : Array[ClientInstalledKeyedSourceRead]
  effect_operations : Array[ClientInstalledEffectOperationBorrow?]
  mut effect_operation_opening : Bool
  mut effect_operation_closing : Bool
  mut effect_operation_controls : ClientEffectOperationControls?
  mut source_free_preparation : ClientInstalledManagedSourceFreePreparation?
  mut captured_preparation : ClientInstalledManagedCapturePlan?
  mut preparation_retirement : ClientManagedPreparationCustody?
  mut source_free_captured : @strategy.CapturedDAG?
  mut source_free_opening : Bool
  mut effect_debug_map : ClientInstalledEffectDebugMap?
  mut sample_start_journal_bytes : Int32
  mut publication_invocation_started : Bool
  mut publication_definition : @publication.PublicationContract?
  mut publication_invocation : @publication.PublicationContract?
  mut publication_started : Bool
  mut publication : ClientProgramPublication?
}

///|
/// Same-owner immutable sequence preparation, not a Resource admission or a
/// Run. The generated originals serve both the quote and actual Host setup.
struct ClientInstalledManagedSourceFreePreparation {
  owner : ClientLocalSequenceOwner
  // Retain the already-bound invocation, not another sample or Run issuer.
  _observed_query_time : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?
  installed_contracts : ClientInstalledSequenceContracts
  values_body : String
  fragment_body : String?
  ordered_body : String?
  sequences : Array[@execution.GeneratedSequence]
  capacity_plan : ClientLocalCapacityPlan
  configuration : ClientPreparedLocalConfiguration?
  mut compilation : @publication_host.ClientRunCompilation?
  limits : @resources.LedgerLimits
  provider_retained_bytes : Int64
  provider_execution_bytes : Int64
}

///|
/// The SAME installed Plan retained this typed compilation before Run adoption.
/// Reading immutable DATA performs no current callback or compiler work. The
/// existing payload-retirement fence blocks new reads before final physical
/// cleanup; existing borrowers keep their own originals. No prepared token,
/// equal CID or copied Plan can resurrect the retired Run payload.
pub fn installed_managed_run_compilation_original(
  run : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
) -> @publication_host.ClientRunCompilation? {
  guard run.original is Some(original) &&
    physical_equal(original, run) &&
    run.ledger is Some(_) else {
    return None
  }
  if run.preparation is Some(PreparationContentManaged(_, admitted)) &&
    physical_equal(admitted, prepared) {
    guard run.content is KeyedContent(selected, compilation) &&
      physical_equal(selected.prepared, prepared) else {
      return None
    }
    return compilation
  }
  guard run.preparation is Some(PureManaged(_, admitted)) &&
    physical_equal(admitted, prepared) else {
    return None
  }
  if run.captured_preparation is Some(plan) {
    if !physical_equal(plan.prepared, prepared) {
      return None
    }
    return plan.compilation
  }
  guard run.source_free_preparation is Some(plan) &&
    plan.owner is Pure(owner) &&
    physical_equal(owner, prepared) else {
    return None
  }
  plan.compilation
}

///|
/// Same payload-retirement fence as the original compilation getter. A timed
/// module keeps the original issued Run/Definition through its invocation;
/// later publication must consume those originals rather than issue again.
pub fn installed_managed_run_invocation_original(
  run : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
) -> (
  @publication_host.ClientQueryTimePreparation,
  @publication_host.ClientRequestIdentity,
  @publication_host.ClientCompiledRun,
  @publication.PublicationContract,
)? {
  guard installed_managed_run_compilation_original(run, prepared)
    is Some(artifact) else {
    return None
  }
  let time = match run.captured_preparation {
    Some(plan) => plan._observed_query_time
    None =>
      run.source_free_preparation.bind(plan => {
        plan._observed_query_time.map(original => original.0)
      })
  }
  guard time is Some(time) else { return None }
  let invocation = @publication_host.client_query_time_preparation_invocation(
    time, prepared,
  )
  guard invocation is Some((_, request, compiled, _)) &&
    physical_equal(request, run.request) &&
    @publication_host.client_compiled_run_matches_pure_compilation(
      compiled, prepared, artifact,
    ) else {
    return None
  }
  invocation
}

///|
pub(all) enum ClientInstalledManagedRunIssue {
  SourceAcquisition(@publication_host.ClientSourceAcquisitionIssue)
  SourceRoute(@sourceviews.SourceAcquisitionRouteIssue)
  SourceInputUnavailable(Int32, Int32)
  ForeignOriginal
  Unsupported
  AlreadyBound
  Retired
  CleanupPending
  InsufficientCapacity
  Resource(@resources.ImportedChildLedgerIssue)
  Preparation(@resources.PreparationCapacityIssue)
  Ledger(@resources.LedgerIssue)
  ModelRead(@publication_host.ClientModelReadPreparationIssue)
  ModelLayout(@publication_host.ClientModelPreparationLayoutIssue)
  Sequence(@lower.SequenceIssue)
  SerializationPrefix(ClientSerializationPrefixIssue)
  MetadataCapacityUnavailable
  ComputeStartup(@strategy.RunIssue)
  // Original step ordinal and selected work ceiling, not measured demand.
  RuntimeFragmentWorkLimit(Int32, Int32)
  DependencyInventory(@publication.CapturedEffectDependencyIssue)
}

///|
priv enum ClientInstalledModelShape {
  CheckedModels(Array[@publication_host.ClientInferOccurrence])
  BuiltModels(Array[@publication_host.ClientInferPlanGraph])
}

///|
priv struct ClientInstalledModelInputContent {
  consumer : @publication_host.ClientInferOccurrence
  producer : (Int32, Int32)
}

///|
priv enum ClientInstalledContentShape {
  NoEffectContent
  CheckedModelInputContent(ClientInstalledModelInputContent)
  BoundPureContent(ClientInstalledContentSchemaBounds)
  BoundEffectContent(ClientInstalledEffectContentPreparation)
}

///|
fn installed_effect_content_shape(
  content : ClientInstalledEffectContentPreparation?,
) -> ClientInstalledContentShape {
  match content {
    None => NoEffectContent
    Some(original) => BoundEffectContent(original)
  }
}

///|
fn installed_checked_model_input_content(
  occurrences : Array[@publication_host.ClientInferOccurrence],
) -> ClientInstalledContentShape {
  for consumer in occurrences {
    if @publication_host.client_infer_input_content_coordinates(consumer)
      is Some(producer) {
      return CheckedModelInputContent({ consumer, producer, })
    }
  }
  NoEffectContent
}

///|
fn installed_owner_model_occurrences(
  owner : ClientLocalSequenceOwner,
) -> Array[@publication_host.ClientInferOccurrence]? {
  match owner {
    Pure(prepared) =>
      @publication_host.prepared_client_composed_infer_occurrences(prepared)
    Effect(prepared) =>
      @publication_host.prepared_client_effect_infer_occurrences(prepared)
  }
}

///|
fn installed_owner_model_occurrence_matches(
  owner : ClientLocalSequenceOwner,
  occurrence : @publication_host.ClientInferOccurrence,
) -> Bool {
  match owner {
    Pure(prepared) =>
      @publication_host.client_infer_occurrence_matches(occurrence, prepared)
    Effect(prepared) =>
      @publication_host.client_infer_occurrence_matches_effect(
        occurrence, prepared,
      )
  }
}

///|
fn installed_managed_run_purpose_supported(
  prepared : @publication_host.PreparedClientProgram,
) -> Bool {
  installed_managed_owner_shape_supported(
    Pure(prepared),
    BuiltModels([]),
    NoEffectContent,
  )
}

///|
/// Check and normal installed Model preparation use the same checked input
/// admission before a Content component or a physical Model Read is available.
fn installed_checked_models_without_content_supported(
  owner : ClientLocalSequenceOwner,
  occurrences : Array[@publication_host.ClientInferOccurrence],
) -> Bool {
  installed_managed_owner_shape_supported(
    owner,
    CheckedModels(occurrences),
    NoEffectContent,
  )
}

///|
// Compare the supplied ordered Models to the original checked owner before
// selecting the one serialization edge that can belong to this module.
fn installed_managed_owner_shape_supported(
  owner : ClientLocalSequenceOwner,
  models : ClientInstalledModelShape,
  content : ClientInstalledContentShape,
) -> Bool {
  let graph = installed_managed_owner_graph(owner)
  // A Whole Source can feed a later task without a completed capture prefix.
  // Plan admission still binds every checked acquisition to its own read.
  guard @strategy.graph_source_free_inputs_complete(graph) ||
    @strategy.graph_has_checked_sources(graph) else {
    return false
  }
  guard installed_owner_model_occurrences(owner) is Some(expected) else {
    return false
  }
  let count = match models {
    CheckedModels(occurrences) => occurrences.length()
    BuiltModels(graphs) => graphs.length()
  }
  guard expected.length() == count else { return false }
  let serialized = match owner {
    Pure(prepared) =>
      @publication_host.prepared_client_serialization_occurrences(prepared)
    Effect(prepared) =>
      @publication_host.prepared_client_effect_serialization_occurrences(
        prepared,
      )
  }
  let mut prefix = None
  for index, original in expected {
    let selected = match models {
      CheckedModels(occurrences) => occurrences[index]
      BuiltModels(graphs) => {
        let selected = graphs[index]
        if !(match owner {
            Pure(prepared) =>
              physical_equal(selected.owner, prepared) &&
              @publication_host.client_infer_occurrence_matches_plan(
                original, selected,
              )
            Effect(_) => true
          }) {
          return false
        }
        if selected.serialization is Some(component) {
          guard prefix is None &&
            serialized == [(component.task, component.step)] &&
            @publication_host.client_infer_input_content_coordinates(original) ==
            Some((component.task, component.step)) &&
            (match (owner, content) {
              (Pure(prepared), NoEffectContent) =>
                physical_equal(component.owner, prepared)
              (Effect(_), BoundEffectContent(retained)) =>
                physical_equal(component, retained.component)
              _ => false
            }) else {
            return false
          }
          prefix = Some(component)
        }
        selected.occurrence
      }
    }
    guard installed_owner_model_occurrence_matches(owner, selected) &&
      @publication_host.client_infer_occurrence_coordinates(selected) ==
      @publication_host.client_infer_occurrence_coordinates(original) else {
      return false
    }
  }
  match (owner, content) {
    (_, CheckedModelInputContent(original)) =>
      models is CheckedModels(occurrences) &&
      serialized == [original.producer] &&
      occurrences.any(occurrence => {
        physical_equal(occurrence, original.consumer)
      })
    (Pure(prepared), BoundPureContent(bounds)) => {
      let component = bounds.component
      serialized == [(component.task, component.step)] &&
      @publication_host.client_serialization_plan_matches_program(
        component, prepared,
      )
    }
    (Effect(_), BoundPureContent(_)) => false
    (Effect(prepared), BoundEffectContent(original)) =>
      installed_effect_content_preparation_matches(original, prepared)
    (Pure(_), BoundEffectContent(_)) => false
    (Effect(_), NoEffectContent) if models is BuiltModels(_) =>
      serialized.is_empty()
    (_, NoEffectContent) => {
      if serialized.is_empty() || prefix is Some(_) {
        return true
      }
      @publication_host.checked_client_has_terminal_model_content(graph)
    }
  }
}

///|
/// Borrow the exact selected source-free plan for Local scheduling and Result
/// export. This reads only the admitted Plan and does not quote it again.
pub fn installed_source_free_requirements_original(
  value : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  prepared : @publication_host.PreparedClientProgram,
) -> (
  ClientLocalRequirements,
  ClientInstalledSequenceContracts,
  String,
  String?,
  String?,
)? {
  guard value.original is Some(original) &&
    physical_equal(original, value) &&
    physical_equal(value.request, request) &&
    value.ledger is Some(_) &&
    value.preparation is Some(PureManaged(_, admitted)) &&
    physical_equal(admitted, prepared) &&
    value.source_free_preparation is Some(plan) &&
    plan.owner is Pure(owner) &&
    physical_equal(owner, prepared) &&
    plan.configuration is Some(_) else {
    return None
  }
  let requirements = ClientLocalRequirements::{
    prepared,
    registry: plan.installed_contracts,
    values: plan.values_body,
    fragment: plan.fragment_body,
    ordered: plan.ordered_body,
    sequences: plan.sequences,
    capacity_plan: plan.capacity_plan,
    capacity: {
      limits: plan.limits,
      provider_retained: plan.provider_retained_bytes,
      provider_execution: plan.provider_execution_bytes,
      simultaneous: None,
    },
  }
  Some(
    (
      requirements,
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    ),
  )
}

///|
/// Retain the actual selected module before its Run exists. The caller must
/// already fund factory/module/control construction on its original initial
/// preparation; the returned execution limits do not pay for that overlap.
pub fn prepare_installed_managed_source_free_with_contracts(
  prepared : @publication_host.PreparedClientProgram,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  source_free_max_work~ : Int32? = None,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits? = None,
  requirements~ : ClientLocalRequirements? = None,
) -> Result[
  ClientInstalledManagedSourceFreePreparation,
  ClientInstalledManagedRunIssue,
] {
  let draft = match requirements {
    Some(quote) =>
      installed_preparation_from_runtime_requirements(
        prepared, installed_contracts, values_body, fragment_body, ordered_body,
        quote, query_time, compilation_limits, source_free_max_work,
      )
    None =>
      prepare_installed_zero_acquisition_plan(
        Pure(prepared),
        installed_contracts,
        values_body,
        fragment_body,
        ordered_body,
        BuiltModels([]),
        NoEffectContent,
        query_time~,
        source_free_max_work~,
        compilation_limits~,
      )
  }
  let original = match draft {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  attach_installed_compute_configuration(
    prepared,
    original,
    retained_output,
    provider_factory,
    work_policy=SourceFreeInstallation,
  )
}

///|
// The checked runtime tariff is independent of the read timestamp. Bind the
// invocation to the original generated tasks without reissuing their quote.
fn installed_preparation_from_runtime_requirements(
  prepared : @publication_host.PreparedClientProgram,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  quote : ClientLocalRequirements,
  query_time : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
  compilation_limits : @publication_host.ClientPureCompilationLimits?,
  source_free_max_work : Int32?,
) -> Result[
  ClientInstalledManagedSourceFreePreparation,
  ClientInstalledManagedRunIssue,
] {
  let (bytes, nodes, depth) = @publication_host.prepared_client_artifact_limits(
    prepared,
  )
  guard quote.matches(
      prepared, installed_contracts, values_body, fragment_body, ordered_body,
    ) &&
    quote.capacity_plan.graph_offset == 0 &&
    quote.capacity_plan.imports.values.max_work ==
    @execution.materialized_work_limit(source_free_max_work) &&
    compilation_limits is Some(codec) &&
    (codec.max_wire_bytes, codec.max_nodes, codec.max_depth) ==
    (bytes, nodes, depth) else {
    return Err(ForeignOriginal)
  }
  let sequences = match query_time {
    None => quote.sequences
    Some((original, request)) => {
      let bound = Array(capacity=quote.sequences.length())
      for task, sequence in quote.sequences {
        match
          @publication_host.bind_client_query_time_sequence(
            prepared,
            task,
            sequence,
            original,
            request,
            LOCAL_SEQUENCE_CONSTRUCTION_WORK,
            LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
          ) {
          Err(_) => return Err(ForeignOriginal)
          Ok(value) => bound.push(value)
        }
      }
      bound
    }
  }
  Ok({
    owner: Pure(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    sequences,
    capacity_plan: { ..quote.capacity_plan, sequences, },
    configuration: None,
    compilation: None,
    _observed_query_time: query_time,
    limits: quote.capacity.limits,
    provider_retained_bytes: quote.capacity.provider_retained,
    provider_execution_bytes: quote.capacity.provider_execution,
  })
}

///|
fn installed_source_free_preparation_matches(
  value : ClientInstalledManagedSourceFreePreparation,
  owner : ClientLocalSequenceOwner,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Bool {
  let same_owner = match (value.owner, owner) {
    (Pure(a), Pure(b)) => physical_equal(a, b)
    (Effect(a), Effect(b)) => physical_equal(a, b)
    _ => false
  }
  same_owner &&
  physical_equal(value.installed_contracts, installed_contracts) &&
  value.values_body == values_body &&
  value.fragment_body == fragment_body &&
  value.ordered_body == ordered_body
}

///|
/// Quote the original acquisitions, if any, and managed sequence inventory
/// before physical reads. These extents cannot issue or replace the actual
/// Resource admission, and unsupported downstream families stay unavailable.
pub fn installed_managed_run_requirements(
  prepared : @publication_host.PreparedClientProgram,
  declarations : Array[@row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Result[Array[Int64], ClientInstalledManagedRunIssue] {
  installed_managed_run_requirements_owned(
    Pure(prepared),
    declarations,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    BuiltModels([]),
  )
}

///|
/// The installed Source supplies its typed capture envelope, not a row-source
/// declaration for a different backend. Quote the same checked capture prefix
/// and Local suffix used when that Run later borrows its original Ledger.
pub fn installed_managed_capture_run_requirements(
  prepared : @publication_host.PreparedClientProgram,
  capacities : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Result[Array[Int64], ClientInstalledManagedRunIssue] {
  if !installed_managed_run_purpose_supported(prepared) {
    return Err(Unsupported)
  }
  guard multi_captured_installed_limits_owned(
      Pure(prepared),
      capacities,
      transport_bytes,
      transport_execution_bytes,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
    )
    is Some(limits) else {
    return Err(Unsupported)
  }
  Ok([
    limits.planning_work.to_int64(),
    limits.attempts.to_int64(),
    limits.holdings.to_int64(),
    limits.transfer_bytes,
    limits.retained_bytes,
    limits.execution_bytes,
  ])
}

///|
// The separate Mock entry quotes the same Source and Compute inventory. It
// still requires its own Resource admission and early same-Run Model Scope.
pub fn installed_mock_model_run_requirements(
  prepared : @publication_host.PreparedClientProgram,
  declarations : Array[@row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Result[Array[Int64], ClientInstalledManagedRunIssue] {
  installed_mock_model_run_requirements_owned(
    Pure(prepared),
    declarations,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
  )
}

///|
fn installed_mock_model_run_requirements_owned(
  owner : ClientLocalSequenceOwner,
  declarations : Array[@row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Result[Array[Int64], ClientInstalledManagedRunIssue] {
  guard installed_owner_model_occurrences(owner) is Some(occurrences) &&
    !occurrences.is_empty() else {
    return Err(Unsupported)
  }
  installed_managed_run_requirements_owned(
    owner,
    declarations,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    CheckedModels(occurrences),
  )
}

///|
fn installed_managed_run_requirements_owned(
  owner : ClientLocalSequenceOwner,
  declarations : Array[@row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  models : ClientInstalledModelShape,
) -> Result[Array[Int64], ClientInstalledManagedRunIssue] {
  if !installed_managed_owner_shape_supported(owner, models, NoEffectContent) {
    return Err(Unsupported)
  }
  if @strategy.graph_source_free_inputs_complete(
      installed_managed_owner_graph(owner),
    ) {
    if !declarations.is_empty() ||
      !transport_bytes.is_empty() ||
      !transport_execution_bytes.is_empty() {
      return Err(Unsupported)
    }
    let original = match
      prepare_installed_zero_acquisition_plan(
        owner,
        installed_contracts,
        values_body,
        fragment_body,
        ordered_body,
        models,
        NoEffectContent,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let limits = original.limits
    return Ok([
      limits.planning_work.to_int64(),
      limits.attempts.to_int64(),
      limits.holdings.to_int64(),
      limits.transfer_bytes,
      limits.retained_bytes,
      limits.execution_bytes,
    ])
  }
  let acquisitions = match
    prepare_installed_managed_acquisitions_owned(
      owner, declarations, query_contract_body, evidence_contract_body, installed_contracts,
      values_body, fragment_body, ordered_body,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let capacities = []
  for acquisition in acquisitions {
    guard installed_row_capture_capacity(acquisition) is Some(capacity) else {
      return Err(Unsupported)
    }
    capacities.push(capacity)
  }
  guard multi_captured_installed_limits_owned(
      owner, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
      values_body, fragment_body, ordered_body,
    )
    is Some(limits) else {
    return Err(Unsupported)
  }
  Ok([
    limits.planning_work.to_int64(),
    limits.attempts.to_int64(),
    limits.holdings.to_int64(),
    limits.transfer_bytes,
    limits.retained_bytes,
    limits.execution_bytes,
  ])
}

///|
// One set of original acquisition constructors serves quote and retained plan.
fn prepare_installed_managed_acquisitions_owned(
  owner : ClientLocalSequenceOwner,
  declarations : Array[@row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> Result[
  Array[@row_source_host.RowAcquisition],
  ClientInstalledManagedRunIssue,
] {
  let captured = @strategy.graph_captured_prefix(
    installed_managed_owner_graph(owner),
  )
  if declarations.length() != captured {
    return Err(Unsupported)
  }
  if captured == 0 {
    guard @strategy.graph_source_free_inputs_complete(
      installed_managed_owner_graph(owner),
    ) else {
      return Err(Unsupported)
    }
    return Ok([])
  }
  let selected = match installed_direct_occurrences_owned(owner) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !installed_direct_occurrences_match_owner(selected, owner) ||
    @publication_host.client_direct_acquisition_occurrence_count(selected) !=
    captured {
    return Err(ForeignOriginal)
  }
  let acquisitions = []
  for index in 0..<captured {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        selected, index,
      )
      is Some((stage, input, _)) &&
      @publication_host.client_direct_acquisition_binding_at(selected, index)
      is Some(@publication_host.CaptureTask(_)) else {
      return Err(ForeignOriginal)
    }
    guard prepare_local_query_requirement_owned(
        owner,
        stage,
        input,
        installed_contracts,
        values_body,
        fragment_body,
        ordered_body,
        query_time~,
      )
      is Ok(requirement) &&
      @row_source_host.prepare_row_acquisition(
        declarations[index],
        requirement,
        query_contract_body,
        evidence_contract_body,
        read_limits=None,
      )
      is Ok(acquisition) else {
      return Err(Unsupported)
    }
    acquisitions.push(acquisition)
  }
  Ok(acquisitions)
}

///|
/// The actual installation has retained this admission before compilation.
/// Bind the resulting original checked Program/request; start/take the
/// original imported child once, never once per Source occurrence.
pub fn begin_installed_managed_run(
  admission : @resources.NodeManagedRunAdmission[
    @publication_host.PreparedClientProgram,
  ],
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue] {
  match
    @resources.check_node_source_compute_run_preparation(admission, prepared) {
    Err(issue) => return Err(Resource(issue))
    Ok(_) => ()
  }
  let identity = @publication_host.prepared_client_identity(prepared)
  if identity.program_definition_cid !=
    @publication_host.client_request_program_cid(request) ||
    identity.parameter_values_cid !=
    @publication_host.client_request_parameters_cid(request) {
    return Err(ForeignOriginal)
  }
  if !installed_managed_run_purpose_supported(prepared) {
    return Err(Unsupported)
  }
  let ledger = match @resources.start_node_managed_run_admission(admission) {
    Err(issue) => return Err(Resource(issue))
    Ok(value) => value
  }
  Ok(new_installed_managed_run(admission, prepared, request, ledger))
}

///|
fn new_installed_managed_run(
  admission : @resources.NodeManagedRunAdmission[
    @publication_host.PreparedClientProgram,
  ],
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  ledger : @resources.Ledger,
) -> ClientInstalledManagedRun {
  new_installed_managed_run_owned(
    PureManaged(@resources.node_prepared_run_admission(admission), prepared),
    request,
    ledger,
  )
}

///|
fn installed_managed_run_owner(
  value : ClientInstalledManagedRun,
) -> Result[ClientLocalSequenceOwner, ClientInstalledManagedRunIssue] {
  match value.preparation {
    Some(PureManaged(_, prepared)) => Ok(Pure(prepared))
    Some(PlannedEffectManaged(_, plan)) => Ok(Effect(plan.prepared))
    Some(PreparationContentManaged(_, prepared)) => Ok(Pure(prepared))
    None => Err(Retired)
  }
}

///|
fn installed_managed_owner_graph(
  owner : ClientLocalSequenceOwner,
) -> @strategy.CheckedDAG {
  match owner {
    Pure(prepared) => @publication_host.prepared_client_graph(prepared)
    Effect(prepared) =>
      @strategy.checked_effect_computation_graph(
        @publication_host.prepared_client_effect_computation_graph(prepared),
      )
  }
}

///|
fn new_installed_managed_run_owned(
  preparation : ClientInstalledManagedRunOriginal,
  request : @publication_host.ClientRequestIdentity,
  ledger : @resources.Ledger,
  captured~ : ClientInstalledManagedCapturePlan? = None,
) -> ClientInstalledManagedRun {
  let value : ClientInstalledManagedRun = {
    original: None,
    preparation: Some(preparation),
    request,
    ledger: Some(ledger),
    cleanup_observer: None,
    reads: Array::make(
      match (preparation, captured) {
        (PlannedEffectManaged(_, plan), _) => plan.whole_sources.length()
        (PureManaged(_, _), Some(plan)) if !plan.whole_sources.is_empty() =>
          plan.whole_sources.length() + plan.captures.length()
        (PureManaged(_, prepared), _)
        | (PreparationContentManaged(_, prepared), _) =>
          @strategy.graph_captured_prefix(
            @publication_host.prepared_client_graph(prepared),
          )
      },
      None,
    ),
    content: NoContent,
    serialization_prefix: None,
    model_prefixes: [],
    keyed_reads: [],
    effect_operations: [],
    effect_operation_opening: false,
    effect_operation_closing: false,
    effect_operation_controls: None,
    source_free_preparation: None,
    captured_preparation: captured,
    preparation_retirement: None,
    source_free_captured: None,
    source_free_opening: false,
    sample_start_journal_bytes: 0,
    effect_debug_map: None,
    publication_invocation_started: false,
    publication_definition: None,
    publication_invocation: None,
    publication_started: false,
    publication: None,
  }
  value.original = Some(value)
  value
}

///|
fn require_installed_managed_run(
  value : ClientInstalledManagedRun,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  guard value.original is Some(original) && physical_equal(value, original) else {
    return Err(ForeignOriginal)
  }
  guard value.ledger is Some(ledger) else { return Err(Retired) }
  guard value.preparation is Some(preparation) else { return Err(Retired) }
  let checked = match preparation {
    PureManaged(admission, prepared) =>
      check_installed_managed_run_admission(admission, prepared, ledger)
    PlannedEffectManaged(admission, plan) =>
      check_installed_managed_run_admission(admission, plan, ledger)
    PreparationContentManaged(admission, prepared) =>
      check_installed_managed_run_admission(admission, prepared, ledger)
  }
  match checked {
    // Preserve the original parked-inventory error boundary. The same Core
    // check now reads that state after its one physical current callback.
    Err(Resource(ResourceParked)) => return Err(Ledger(ResourceParked))
    Err(issue) => return Err(Resource(issue))
    Ok(_) => ()
  }
  check_installed_managed_run_original(value, ledger, preparation)
}

///|
// Callback-free fence after the original current observation or a closed
// constructor. This checks the same lifetime and bindings without observing
// the external Resource again at the same synchronous boundary.
fn check_installed_managed_run_original(
  value : ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  preparation : ClientInstalledManagedRunOriginal,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  guard value.original is Some(original) &&
    physical_equal(value, original) &&
    value.ledger is Some(current_ledger) &&
    physical_equal(current_ledger, ledger) &&
    value.preparation is Some(current_preparation) else {
    return Err(Retired)
  }
  let same = match (preparation, current_preparation) {
    (PureManaged(a, p), PureManaged(b, q)) =>
      physical_equal(a, b) && physical_equal(p, q)
    (PlannedEffectManaged(a, p), PlannedEffectManaged(b, q)) =>
      physical_equal(a, b) && physical_equal(p, q)
    (PreparationContentManaged(a, p), PreparationContentManaged(b, q)) =>
      physical_equal(a, b) && physical_equal(p, q)
    _ => false
  }
  if same {
    Ok(ledger)
  } else {
    Err(Retired)
  }
}

///|
/// Observe the same live Run's managed limits and counters without borrowing
/// execution authority. Observation does not check Account admission, report
/// usage, stop the child or acknowledge cleanup. A pending original remains
/// observable; a foreign or retired handle cannot supply a zero snapshot.
///
/// The fresh array follows the complete Core-owned LedgerLimits and
/// LedgerUsage declaration order; the generator owns both field inventories.
/// These are managed accounting values, not a measurement of process memory
/// or physical cleanup.
pub fn installed_managed_run_accounting(
  value : ClientInstalledManagedRun,
) -> Result[Array[Int64], ClientInstalledManagedRunIssue] {
  guard value.original is Some(original) && physical_equal(value, original) else {
    return Err(ForeignOriginal)
  }
  guard value.ledger is Some(ledger) else { return Err(Retired) }
  Ok(installed_managed_run_accounting_values(ledger))
}

///|
fn installed_managed_run_accounting_values(
  ledger : @resources.Ledger,
) -> Array[Int64] {
  @resources.ledger_limits_usage_values(ledger)
}

///|
fn[P] check_installed_managed_run_admission(
  admission : @resources.PreparedRunAdmission[P],
  prepared : P,
  ledger : @resources.Ledger,
) -> Result[Unit, @resources.ImportedChildLedgerIssue] {
  @resources.check_prepared_run_admission(admission, prepared, ledger)
}

///|
pub fn check_installed_managed_run(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  match check_installed_managed_run_binding(value, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  require_installed_managed_run(value).map(_ => ())
}

///|
// Immutable original binding only. The consuming operation owns one actual
// current callback and the existing post-callback reentry fence.
fn check_installed_managed_run_binding(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  let preparation = match original_installed_run_preparation(value, request) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let selected = match preparation {
    PureManaged(_, prepared) => Some(prepared)
    PreparationContentManaged(_, prepared) => Some(prepared)
    PlannedEffectManaged(_, _) => None
  }
  guard selected is Some(original) && physical_equal(original, prepared) else {
    return Err(ForeignOriginal)
  }
  if value.captured_preparation is Some(plan) &&
    !physical_equal(plan.request, request) {
    return Err(ForeignOriginal)
  }
  Ok(())
}

///|
fn original_installed_run_preparation(
  value : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
) -> Result[ClientInstalledManagedRunOriginal, ClientInstalledManagedRunIssue] {
  guard value.preparation is Some(preparation) else { return Err(Retired) }
  guard value.request == request else { return Err(ForeignOriginal) }
  Ok(preparation)
}

///|
/// Every read keeps the same admitted parent; this is not a second import,
/// a Source-only child conversion, or a getter for a public bare Ledger.
pub fn begin_installed_managed_run_source_read(
  value : ClientInstalledManagedRun,
  occurrence : Int32,
) -> Result[ClientInstalledSourceRead, ClientInstalledManagedRunIssue] {
  begin_installed_managed_run_source_read_owned(value, occurrence, None)
}

///|
pub fn begin_installed_managed_run_source_read_at(
  value : ClientInstalledManagedRun,
  stage : Int32,
  input : Int32,
  task : Int32,
) -> Result[ClientInstalledSourceRead, ClientInstalledManagedRunIssue] {
  begin_installed_managed_run_source_read_owned(
    value,
    task,
    Some((stage, input, task)),
  )
}

///|
fn begin_installed_managed_run_source_read_owned(
  value : ClientInstalledManagedRun,
  occurrence : Int32,
  expected : (Int32, Int32, Int32)?,
) -> Result[ClientInstalledSourceRead, ClientInstalledManagedRunIssue] {
  let ledger = match require_installed_managed_run(value) {
    Err(issue) => return Err(issue)
    Ok(ledger) => ledger
  }
  if occurrence < 0 || occurrence >= value.reads.length() {
    return Err(Unsupported)
  }
  if value.reads[occurrence] is Some(_) {
    return Err(AlreadyBound)
  }
  let owner = match installed_managed_run_owner(value) {
    Err(issue) => return Err(issue)
    Ok(owner) => owner
  }
  if expected is Some(coordinate) &&
    installed_managed_run_direct_occurrence(value, occurrence) !=
    Some(coordinate) {
    return Err(ForeignOriginal)
  }
  let read : ClientInstalledSourceRead = {
    original: None,
    managed_run: Some((value, occurrence)),
    ledger: Some(ledger),
    owner: Some(owner),
    declaration: None,
    requirement: None,
    acquisition: None,
    whole_input: None,
    run: None,
    capture: None,
    order_residual: None,
    start: Unstarted,
  }
  read.original = Some(read)
  value.reads[occurrence] = Some(read)
  Ok(read)
}

///|
/// The same inventory as the legacy Local entry, checked against the actual
/// admitted Run instead of creating a scalar accounting replacement.
pub fn prepare_installed_managed_run_ledger(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  capacities : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  match check_installed_managed_run_binding(value, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  prepare_installed_managed_run_ledger_owned(
    value, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
    values_body, fragment_body, ordered_body,
  )
}

///|
fn prepare_installed_managed_run_ledger_owned(
  value : ClientInstalledManagedRun,
  capacities : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  let ledger = match require_installed_managed_run(value) {
    Err(issue) => return Err(issue)
    Ok(ledger) => ledger
  }
  if value.content is KeyedContent(selected, _) {
    return prepare_retained_installed_keyed_content_ledger(
      value, selected, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
      values_body, fragment_body, ordered_body, ledger,
    )
  }
  if value.content is SerializationContent(content) {
    // The acquired Model already adopted this SAME module/compiler and
    // prefix. Borrow its retained Source inventory without widening a bare
    // terminal Content Run or reconstructing capacity after adoption.
    guard value.captured_preparation is Some(plan) &&
      physical_equal(content.prepared, plan.prepared) &&
      physical_equal(content.request, plan.request) &&
      plan.compilation is Some(@publication_host.Tasks(compilation)) &&
      compilation.infers.length() == 1 &&
      compilation.infers[0].serialization is Some(component) &&
      @publication_host.client_task_compilation_serialization(compilation)
      is Some(original_component) &&
      physical_equal(component, original_component) &&
      @publication_host.client_compiled_run_matches_tasks(
        content._observed_compiled,
        plan.prepared,
        compilation,
      ) &&
      @publication_host.check_client_compiled_run_definition(
        content._observed_compiled,
        content._observed_definition,
      )
      is Ok(_) else {
      return Err(Unsupported)
    }
    return prepare_retained_installed_capture_ledger(
      value, plan, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
      values_body, fragment_body, ordered_body, ledger,
    )
  }
  let owner = match installed_managed_run_owner(value) {
    Err(issue) => return Err(issue)
    Ok(owner) => owner
  }
  if capacities.length() != value.reads.length() ||
    transport_bytes.length() != capacities.length() ||
    transport_execution_bytes.length() != capacities.length() {
    return Err(Unsupported)
  }
  if value.captured_preparation is Some(plan) {
    return prepare_retained_installed_capture_ledger(
      value, plan, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
      values_body, fragment_body, ordered_body, ledger,
    )
  }
  if value.preparation is Some(PlannedEffectManaged(_, plan)) {
    return prepare_planned_installed_effect_ledger(
      value, plan, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
      values_body, fragment_body, ordered_body,
    )
  }
  let required = if value.reads.is_empty() {
    if !capacities.is_empty() ||
      !transport_bytes.is_empty() ||
      !transport_execution_bytes.is_empty() {
      return Err(Unsupported)
    }
    match value.source_free_preparation {
      Some(original) => {
        if !installed_source_free_preparation_matches(
            original, owner, installed_contracts, values_body, fragment_body, ordered_body,
          ) {
          return Err(ForeignOriginal)
        }
        Some(original.limits)
      }
      None => {
        guard installed_owner_model_occurrences(owner) is Some(occurrences) else {
          return Err(Unsupported)
        }
        let original = match
          prepare_installed_zero_acquisition_plan(
            owner,
            installed_contracts,
            values_body,
            fragment_body,
            ordered_body,
            CheckedModels(occurrences),
            NoEffectContent,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        // Retain the first checked plan before projecting its limits. Host
        // opening and publication borrow this original until Run retirement.
        value.source_free_preparation = Some(original)
        Some(original.limits)
      }
    }
  } else {
    multi_captured_installed_limits_owned(
      owner, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
      values_body, fragment_body, ordered_body,
    )
  }
  guard required is Some(required) else { return Err(Unsupported) }
  let fits = match value.preparation_retirement {
    None =>
      installed_effect_limits_fit(required, @resources.ledger_limits(ledger))
    Some(EffectPlanPreparation(_)) => false
    Some(PurePreparation(original)) => {
      // Captured/Content routes returned through their existing constructors
      // above. This is the same preparation-owned source-free Pure body.
      guard value.reads.is_empty() &&
        value.preparation is Some(PureManaged(admission, prepared)) &&
        value.source_free_preparation is Some(plan) &&
        plan.owner is Pure(selected) &&
        physical_equal(selected, prepared) else {
        return Err(ForeignOriginal)
      }
      preparation_owned_run_limits_fit(original, admission, prepared, ledger)
    }
  }
  if !fits {
    return Err(InsufficientCapacity)
  }
  for index in 0..<value.reads.length() {
    if !capacities[index].original_input {
      // Native/Broad DuckDB captures already borrow this same Ledger through
      // their typed configuration. They are not RowAcquisition children and
      // cannot manufacture that backend's original read token. This ordinary
      // path admits only the existing opaque DuckDB capacity representation;
      // a Row child or Effect parent cannot be substituted for it.
      guard value.preparation is Some(PureManaged(_, _)) &&
        capacities[index].provider is None &&
        value.reads[index] is None else {
        return Err(Unsupported)
      }
      continue
    }
    if capacities[index].provider is Some(_) {
      return Err(Unsupported)
    }
    guard value.reads[index] is Some(read) &&
      read.acquisition is Some(acquisition) &&
      physical_equal(
        @row_source_host.row_acquisition_requirement(acquisition),
        capacities[index].requirement,
      ) else {
      return Err(ForeignOriginal)
    }
  }
  // All generated sequence and capacity work above remains under this same
  // original admission; a currentness loss cannot publish a usable Ledger.
  require_installed_managed_run(value)
}

///|
/// Open source-free Compute on the same admitted Run. The original Ledger is
/// checked again after sequence preparation; no scalar fallback can replace it.
pub fn open_installed_managed_source_free_host(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  retained_output : Bool,
  backing~ : @resources.Ledger? = None,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ] = _ => [],
) -> Result[
  @builtin.ConfiguredComputeHost[@strategy.RunIssue]?,
  ClientInstalledManagedRunIssue,
] {
  // The trusted Native caller already owns an entered physical frame. This
  // immutable identity comparison supplies no grant and invokes no callback.
  if backing is Some(original) &&
    !(value.ledger is Some(selected) && physical_equal(selected, original)) {
    return Err(ForeignOriginal)
  }
  if value.source_free_opening || value.source_free_captured is Some(_) {
    return Err(AlreadyBound)
  }
  value.source_free_opening = true
  defer {
    value.source_free_opening = false
  }
  if !value.reads.is_empty() {
    return Err(Unsupported)
  }
  match check_installed_managed_run(value, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if value.source_free_preparation is Some(original) &&
    original.configuration is Some(configuration) &&
    configuration.retained_output != retained_output {
    return Err(ForeignOriginal)
  }
  let ledger = match
    prepare_installed_managed_run_ledger(
      value,
      prepared,
      request,
      [],
      [],
      [],
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
    ) {
    Err(issue) => return Err(issue)
    Ok(ledger) => ledger
  }
  guard value.source_free_preparation is Some(original) else {
    return Err(ForeignOriginal)
  }
  let configured = match original.configuration {
    Some(configuration) => configuration
    None => {
      if installed_contracts.original.registry_body.length() > 100000 ||
        values_body.length() > 100000 {
        return Ok(None)
      }
      match
        attach_installed_compute_configuration(
          prepared, original, retained_output, provider_factory,
        ) {
        Ok(selected) => {
          guard selected.configuration is Some(configuration) else {
            return Ok(None)
          }
          configuration
        }
        Err(issue) => return Err(issue)
      }
    }
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  let (host, _, _) = open_current_installed_compute(
    value,
    ledger,
    configured,
    original.sequences,
    () => @strategy.open_source_free_dag(graph, ledger),
  ) catch {
    Managed(issue) => return Err(issue)
    Run(issue) => return Err(ComputeStartup(issue))
    Configuration => return Ok(None)
    _ => return Err(Unsupported)
  }
  Ok(Some(host))
}

///|
/// Stop new original operations and settle only controls whose actual child
/// cleanup has completed. Model Scope quiescence then precedes parent-holder
/// retirement. Pending children keep their same Run and reservation for retry.
pub fn quiesce_installed_managed_run(
  value : ClientInstalledManagedRun,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  guard value.original is Some(original) && physical_equal(value, original) else {
    return Err(ForeignOriginal)
  }
  if value.source_free_opening || value.effect_operation_opening {
    return Err(CleanupPending)
  }
  if value.ledger is None {
    return Ok(())
  }
  for (_, prefix) in value.model_prefixes {
    if !prefix.released {
      match cleanup_client_serialization_prefix(prefix) {
        Ok(true) => ()
        _ => return Err(CleanupPending)
      }
    }
  }
  value.model_prefixes.clear()
  if value.serialization_prefix is Some(prefix) && !prefix.released {
    guard value.content is SerializationContent(plan) &&
      plan.terminal_output is Some(_) else {
      return Err(CleanupPending)
    }
    // The retained Request owns this terminal prefix. Return it before
    // removing the Run's backing. Other serialization borrows keep their owners.
    match cleanup_installed_managed_serialization_prefix(value, plan) {
      Ok(true) => ()
      Ok(false) => return Err(CleanupPending)
      Err(issue) => return Err(issue)
    }
  }
  for read in value.reads {
    if read is Some(read) && read.ledger is Some(_) {
      // The catalog provider returns its own physical holding. Once that
      // return is confirmed, the same Read can release this logical alias.
      guard read.capture is Some(BorrowedInput(_, _, _) | RestoredInput(_)) &&
        retire_installed_source_read(read) is Ok(_) else {
        return Err(CleanupPending)
      }
    }
  }
  for read in value.keyed_reads {
    if !read.retired {
      return Err(CleanupPending)
    }
  }
  for operation in value.effect_operations {
    if operation is Some(operation) && !operation.retired {
      return Err(CleanupPending)
    }
  }
  // Fence new work before releasing the original idle controls.
  value.effect_operation_closing = true
  // Every original child ACK precedes control retirement. Keep the spent
  // occurrence fence closed even if later Root retirement remains pending.
  if !value.effect_operations.is_empty() ||
    value.effect_operation_controls is Some(_) {
    if value.effect_operation_controls is Some(control) &&
      value.ledger is Some(ledger) {
      // A failed pre-Host pin may never have returned to Node's input owner.
      // Drain that SAME original pin prefix before releasing its controls.
      if control.dependency_inputs is Some(inputs) {
        @strategy.release_captured_effect_inputs(inputs) |> ignore
        if !@strategy.captured_effect_inputs_closed(inputs) {
          return Err(CleanupPending)
        }
        control.dependency_inputs = None
      }
      // Returned Source/Result children have cut their aliases above. Cut
      // this control's own immutable DATA aliases before returning capacity.
      if control.dependency_work is Some(work) {
        if @resources.finish_preparation_phase_work_continuation64(work)
          is Err(_) {
          return Err(ForeignOriginal)
        }
        control.dependency_work = None
      }
      control.dependency_static.clear()
      control.dependency_inventory = None
      control.dependency_inventory_geometry = None
      if control.dependency_capture is Some(issuer) {
        issuer.cancel()
      }
      control.dependency_capture = None
      control.dependency_capture_slots = None
      control.dependency_group = None
      // Closed Effect issuer references are borrowed immutable DATA on this
      // SAME control prefix. Cut them after child ACKs and before returning
      // that backing. The spent invocation fence deliberately stays closed.
      if value.preparation is Some(PlannedEffectManaged(_, _)) {
        value.publication_definition = None
        value.publication_invocation = None
      }
      match @resources.settle_capacity(ledger, control.reservation) {
        Ok(_) => {
          control.coordinates.clear()
          value.effect_operation_controls = None
        }
        Err(issue) => return Err(Ledger(issue))
      }
    }
    value.effect_operations.clear()
  }
  Ok(())
}

///|
/// Install a diagnostic for the already admitted original Run. It is
/// emitted only after the original ledger and preparation are returned.
pub fn observe_installed_managed_run_cleanup(
  value : ClientInstalledManagedRun,
  observe : (@resources.LedgerUsage) -> Unit,
) -> Unit {
  observe_installed_managed_run_retirement(value, ledger => {
    observe(@resources.ledger_usage(ledger))
  })
}

///|
/// Borrow the same Ledger only after its original managed retirement settles.
pub fn observe_installed_managed_run_retirement(
  value : ClientInstalledManagedRun,
  observe : (@resources.Ledger) -> Unit,
) -> Unit {
  if value.ledger is Some(_) && value.cleanup_observer is None {
    value.cleanup_observer = Some(observe)
  }
}

///|
/// Managed retirement after all Source capture duties, actual Compute usage
/// report and the original logical stop. This does not acknowledge FD/backing
/// release, an uncertain operation, or another Run's remaining holdings.
pub fn retire_installed_managed_run(
  value : ClientInstalledManagedRun,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  let original_ledger = value.ledger
  retire_installed_managed_run_impl(value).map(_ => {
    if value.ledger is None &&
      value.cleanup_observer is Some(observe) &&
      original_ledger is Some(ledger) {
      value.cleanup_observer = None
      observe(ledger)
    }
  })
}

///|
/// Admit the fixed canonical accounting data. Its exact Journal and Run
/// association and current resume authority remain with the calling Host.
pub fn admit_installed_debug_ledger_wire(
  wire : String,
) -> Result[
  @resources.LedgerContinuationState,
  @resources.LedgerContinuationIssue,
] {
  guard wire.length() > 0 &&
    wire.length() <= 2048 &&
    @source.parse_json(wire, {
      max_input_bytes: 2048,
      max_nodes: 64,
      max_depth: 8,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: 64,
      max_depth: 8,
      max_string_bytes: 64,
      max_total_string_bytes: 2048,
    })
    is Ok(cursor) &&
    @resources.admit_quiescent_ledger_state(cursor) is Ok(saved) &&
    @resources.encode_ledger_continuation_state(saved) == Ok(wire) else {
    return Err(InvalidRecord)
  }
  Ok(saved)
}

///|
fn retire_installed_managed_run_impl(
  value : ClientInstalledManagedRun,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  match quiesce_installed_managed_run(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if value.ledger is None {
    return Ok(())
  }
  // The dispatch owner has already closed its captured work. Cut the Map
  // alias before returning the same adopted Plan's retained reservation.
  value.effect_debug_map = None
  if value.preparation_retirement is Some(original) {
    return match original {
      PurePreparation(original) =>
        retire_preparation_owned_installed_run(value, original)
      EffectPlanPreparation(original) =>
        retire_preparation_owned_installed_run(value, original)
    }
  }
  // Use the original admission's complete cleanup path too. It retains an
  // early read bootstrap when later Scope construction did not return a view;
  // successful child cleanup cannot strand that same initialization token.
  guard value.preparation is Some(preparation) else { return Err(Retired) }
  let cleaned = match preparation {
    PureManaged(admission, _) =>
      @resources.cleanup_prepared_run_admission(admission)
    PlannedEffectManaged(admission, _) =>
      @resources.cleanup_prepared_run_admission(admission)
    PreparationContentManaged(admission, _) =>
      @resources.cleanup_prepared_run_admission(admission)
  }
  match cleaned {
    Err(issue) => return Err(Resource(issue))
    Ok(_) => ()
  }
  value.ledger = None
  // The original cleanup proved every borrower stopped. Retained Run handles
  // keep identity and terminal state, not the heavy immutable preparation.
  value.preparation = None
  for index in 0..<value.reads.length() {
    value.reads[index] = None
  }
  value.reads.clear()
  value.keyed_reads.clear()
  value.content = NoContent
  value.serialization_prefix = None
  value.source_free_preparation = None
  value.captured_preparation = None
  value.source_free_captured = None
  Ok(())
}

///|
/// Project publication facts from the same nominal preparation already used by
/// quote and execution. A same-shaped but foreign checked Program is not its
/// owner, and cannot borrow its closed-row or schema proofs.
pub fn prepared_installed_managed_publication_limits(
  value : ClientInstalledManagedSourceFreePreparation,
  prepared : @publication_host.PreparedClientProgram,
  max_payload_bytes : Int32,
) -> @publication_host.PublicationOutputExportLimits? {
  guard value.owner is Pure(original) && physical_equal(original, prepared) else {
    return None
  }
  client_node_publication_limits(
    prepared,
    max_payload_bytes,
    value.capacity_plan,
  )
}

///|
/// Borrow the publication projection through the live installed owner. The
/// staging preparation may already have moved into this owner; never recreate
/// it or introduce a second strong cache merely to read its checked facts.
pub fn installed_managed_publication_limits(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  max_payload_bytes : Int32,
) -> @publication_host.PublicationOutputExportLimits? {
  guard require_installed_managed_run(value) is Ok(_) else { return None }
  if value.captured_preparation is Some(plan) {
    guard physical_equal(plan.prepared, prepared) &&
      plan.capacity_plan.graph is Some(graph) &&
      physical_equal(graph, plan.graph) else {
      return None
    }
    return client_node_publication_limits_original(
      max_payload_bytes,
      plan.capacity_plan,
    )
  }
  guard value.source_free_preparation is Some(original) else { return None }
  prepared_installed_managed_publication_limits(
    original, prepared, max_payload_bytes,
  )
}

///|
/// The exact DAG issued once by this original managed Run. No public adapter
/// can bind an arbitrary DAG using equal graph bytes or Ledger amounts.
pub fn installed_managed_publication_dag(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
) -> Result[@strategy.CapturedDAG, ClientInstalledManagedRunIssue] {
  match check_installed_managed_run(value, prepared, value.request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard !value.source_free_opening &&
    value.source_free_captured is Some(captured) &&
    value.ledger is Some(ledger) &&
    physical_equal(ledger, @strategy.captured_dag_ledger(captured)) else {
    return Err(Unsupported)
  }
  Ok(captured)
}
