///|
/// Project the selected domain's original bounds beside the SAME checked
/// compilation. JS supplies no Model Ledger vector or replacement Scope.
#export_name("clientProgramInstalledEffectModelDemandPrepare")
pub fn client_program_installed_effect_model_demand_prepare(
  prepared : @publication_host.PreparedClientEffectComputation,
  compiled : @publication_host.ClientCompiledRun,
  compilation : @publication_host.ClientEffectCompilation,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
) -> Result[
  @client_local_host.ClientInstalledEffectModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let selected = match
    original_composed_model_limits(compiled, definition, occurrence, graph) {
    Err(_) => return Err(ForeignOriginal)
    Ok(value) => value
  }
  @client_local_host.prepare_installed_effect_model_demand(
    prepared,
    compiled,
    compilation,
    definition,
    occurrence,
    graph,
    selected.model.ledger,
    selected.mapping.logical.max_live_value_bytes,
    selected.identity.wire.max_bytes.to_int64(),
    selected.input.rows.operation_entries,
    selected.input.rows.retained_entries,
    selected.input.rows.metadata_entries,
  )
}

///|
/// Read the window retained by the SAME already prepared Model demand.
pub fn client_program_installed_effect_model_read_window(
  model : @client_local_host.ClientInstalledEffectModelDemand,
) -> Array[Int64] {
  @client_local_host.installed_effect_model_read_window(model)
}

///|
/// Retain the actual early selected bounds. This later original binding does
/// not invoke their numerical selector again or accept a raw Ledger vector.
#export_name("clientProgramPrepareRequestModelSourceFreePlan")
pub fn client_program_prepare_request_model_source_free_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedSourceFreePreparation,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_model_source_free_plan(
    parent,
    input,
    original,
    request,
    compiled,
    definition,
    occurrence,
    graph,
    selected.model.ledger,
    selected.mapping.logical.max_live_value_bytes,
    selected.identity.wire.max_bytes.to_int64(),
    selected.input.rows.operation_entries,
    selected.input.rows.retained_entries,
    selected.input.rows.metadata_entries,
  )
}

///|
/// Bind the existing generic captured Model Plan to its original Request and
/// already selected bounds. This adds no physical Node response declaration.
#export_name("clientProgramPrepareRequestModelCapturePlan")
pub fn client_program_prepare_request_model_capture_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedCapturePlan,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_model_capture_plan(
    parent,
    input,
    original,
    request,
    compiled,
    definition,
    occurrence,
    graph,
    selected.model.ledger,
    selected.mapping.logical.max_live_value_bytes,
    selected.identity.wire.max_bytes.to_int64(),
    selected.input.rows.operation_entries,
    selected.input.rows.retained_entries,
    selected.input.rows.metadata_entries,
  )
}

///|
/// Keep the original checked bounds' non-byte dimensions. The installed Node
/// declaration must cover those SAME Model extents; it cannot shrink them.
/// The fixed Request/Plan/Scope owns admission, never these numeric inputs.
#export_name("clientProgramPrepareRequestNodeModelSourceFreePlan")
pub fn client_program_prepare_request_node_model_source_free_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedSourceFreePreparation,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
  layout : @publication_host.ClientNodeModelPreparationLayout?,
  installation : @check_environment.ModelResponseProfileInstallation,
  runtime_artifact_cid : String,
  layout_artifact_cid : String,
  probability : @check_environment.DecisionProbabilityProfile?,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
  bootstrap_retained_bytes : Int64,
  bootstrap_execution_bytes : Int64,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard model_retained_bytes >= selected.model.ledger.retained_bytes &&
    model_execution_bytes >= selected.model.ledger.execution_bytes &&
    bootstrap_retained_bytes >= selected.mapping.logical.max_live_value_bytes &&
    bootstrap_execution_bytes >= selected.identity.wire.max_bytes.to_int64() &&
    max_reservations >= 0 &&
    max_holdings >= 0 &&
    max_delegations >= 0 else {
    return Err(InsufficientCapacity)
  }
  @client_local_host.prepare_request_node_model_source_free_plan(
    parent,
    input,
    original,
    request,
    compiled,
    definition,
    occurrence,
    graph,
    {
      ..selected.model.ledger,
      retained_bytes: model_retained_bytes,
      execution_bytes: model_execution_bytes,
    },
    layout,
    installation,
    runtime_artifact_cid,
    layout_artifact_cid,
    probability,
    Int32::max(selected.input.rows.operation_entries, max_reservations),
    Int32::max(selected.input.rows.retained_entries, max_holdings),
    Int32::max(selected.input.rows.metadata_entries, max_delegations),
    bootstrap=Some((bootstrap_retained_bytes, bootstrap_execution_bytes)),
  )
}

///|
/// Keep the original checked bounds' non-byte dimensions. The installed Node
/// declaration must cover those SAME Model extents; it cannot shrink them.
/// The fixed Request/Plan/Scope owns admission, never these numeric inputs.
#export_name("clientProgramPrepareRequestNodeModelCapturePlan")
pub fn client_program_prepare_request_node_model_capture_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedCapturePlan,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
  layout : @publication_host.ClientNodeModelPreparationLayout?,
  installation : @check_environment.ModelResponseProfileInstallation,
  runtime_artifact_cid : String,
  layout_artifact_cid : String,
  probability : @check_environment.DecisionProbabilityProfile?,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
  bootstrap_retained_bytes : Int64,
  bootstrap_execution_bytes : Int64,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard model_retained_bytes >= selected.model.ledger.retained_bytes &&
    model_execution_bytes >= selected.model.ledger.execution_bytes &&
    bootstrap_retained_bytes >= selected.mapping.logical.max_live_value_bytes &&
    bootstrap_execution_bytes >= selected.identity.wire.max_bytes.to_int64() &&
    max_reservations >= 0 &&
    max_holdings >= 0 &&
    max_delegations >= 0 else {
    return Err(InsufficientCapacity)
  }
  @client_local_host.prepare_request_node_model_capture_plan(
    parent,
    input,
    original,
    request,
    compiled,
    definition,
    occurrence,
    graph,
    {
      ..selected.model.ledger,
      retained_bytes: model_retained_bytes,
      execution_bytes: model_execution_bytes,
    },
    layout,
    installation,
    runtime_artifact_cid,
    layout_artifact_cid,
    probability,
    Int32::max(selected.input.rows.operation_entries, max_reservations),
    Int32::max(selected.input.rows.retained_entries, max_holdings),
    Int32::max(selected.input.rows.metadata_entries, max_delegations),
    bootstrap=Some((bootstrap_retained_bytes, bootstrap_execution_bytes)),
  )
}

///|
#export_name("clientProgramInstalledMockModelCapturePlanBind")
pub fn client_program_installed_mock_model_capture_plan_bind(
  original : @client_local_host.ClientInstalledManagedCapturePlan,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_mock_model_capture_plan_binding(
    original,
    compiled,
    definition,
    occurrence,
    graph,
    selected.model.ledger,
    selected.mapping.logical.max_live_value_bytes,
    selected.identity.wire.max_bytes.to_int64(),
    selected.input.rows.operation_entries,
    selected.input.rows.retained_entries,
    selected.input.rows.metadata_entries,
  )
}

///|
/// Retain the original component providers when the original Plan is prepared.
/// The canonical fixed family constructors and their order remain unchanged;
/// the component references are the SAME handles, never late replacements.
// The JS base entry has no optional Array argument. Only these typed Moon
// entries construct None/Some; JS cannot substitute its unboxed Array layout.

pub fn client_program_installed_effect_model_managed_plan_prepare(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  declarations : Array[@client_row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  selected_operations : Array[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  model : @client_local_host.ClientInstalledEffectModelDemand,
  components : Array[@local.ManagedProvider],
  query_time : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  installed_effect_model_plan_from_original_sources(
    prepared,
    request,
    declarations,
    None,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    selected_operations,
    model,
    components,
    query_time,
  )
}

///|
// Preserve the SAME nonempty provider-capacity vector and checked Source count.

pub fn client_program_installed_effect_model_managed_provider_plan_prepare(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  declarations : Array[@client_row_source_host.RowDeclaration],
  source_providers : Array[@execution.ExecutionCapacity],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  selected_operations : Array[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  model : @client_local_host.ClientInstalledEffectModelDemand,
  components : Array[@local.ManagedProvider],
  query_time : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  installed_effect_model_plan_from_original_sources(
    prepared,
    request,
    declarations,
    Some(source_providers),
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    selected_operations,
    model,
    components,
    query_time,
  )
}

///|
// Content and Model retain the SAME compiled Effect original and parent Plan.
// An empty provider vector selects the existing native declarations; nonempty
// vectors retain their original installed provider capacities.

pub fn client_program_installed_effect_content_model_managed_plan_prepare(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  declarations : Array[@client_row_source_host.RowDeclaration],
  source_providers : Array[@execution.ExecutionCapacity],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  selected_operations : Array[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  model : @client_local_host.ClientInstalledEffectModelDemand,
  components : Array[@local.ManagedProvider],
  query_time : @publication_host.ClientQueryTimePreparation?,
  content : @client_local_host.ClientInstalledEffectContentPreparation,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  installed_effect_model_plan_from_original_sources(
    prepared,
    request,
    declarations,
    if source_providers.is_empty() {
      None
    } else {
      Some(source_providers)
    },
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    selected_operations,
    model,
    components,
    query_time,
    content=Some(content),
  )
}

///|
// One shared original component/Plan construction for the typed entrances.
fn installed_effect_model_plan_from_original_sources(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  declarations : Array[@client_row_source_host.RowDeclaration],
  source_providers : Array[@execution.ExecutionCapacity]?,
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  selected_operations : Array[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  model : @client_local_host.ClientInstalledEffectModelDemand,
  components : Array[@local.ManagedProvider],
  query_time : @publication_host.ClientQueryTimePreparation?,
  content~ : @client_local_host.ClientInstalledEffectContentPreparation? = None,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  // An absent component is not supplied by the fixed nine standard families.
  // The actual graph still resolves the original required provider; neither
  // nonempty DATA nor this copied vector establishes its backing or authority.
  if components.is_empty() {
    return Err(Unsupported)
  }
  let components = components.copy()
  @client_local_host.prepare_installed_effect_managed_plan(
    prepared,
    request,
    declarations,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    selected_operations,
    model=Some(model),
    content~,
    query_time~,
    source_providers~,
    provider_factory=capacity => {
      let providers = installed_client_family_providers(capacity)
      for component in components {
        providers.push(component)
      }
      providers
    },
    runtime_admission=true,
  )
}

///|
#export_name("clientProgramInstalledEffectPlanMatchesModelDemand")
pub fn client_program_installed_effect_plan_matches_model_demand(
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  model : @client_local_host.ClientInstalledEffectModelDemand,
) -> Bool {
  @client_local_host.installed_effect_plan_matches_model_demand(plan, model)
}

///|
/// The same Request Model capture module, with its component bound before the
/// retained Plan is configured. The optional suffix remains inside Core.
pub fn client_program_prepare_request_model_component_capture_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  declarations : Array[@client_row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_capture_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    declarations,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    contracts,
    retained_output,
    installed_client_family_provider_count() + 1,
    installed_client_family_providers,
    query_time~,
    component_factory=Some((capacity, prefix, suffix) => {
      construct(capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
/// The original installed reader capacity is an opaque Option from this same
/// runtime. Construct the fixed vector here; JS neither unwraps nor reissues it.
#export_name("clientProgramPrepareRequestModelProviderCaptureModule")
pub fn client_program_prepare_request_model_provider_capture_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  declaration : @client_row_source_host.RowDeclaration,
  provider : @execution.ExecutionCapacity?,
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Int64,
  transport_execution_bytes : Int64,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_capture_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    [declaration],
    query_contract_body,
    evidence_contract_body,
    [transport_bytes],
    [transport_execution_bytes],
    contracts,
    retained_output,
    installed_client_family_provider_count(),
    installed_client_family_providers,
    query_time~,
    providers=Some([provider]),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
#export_name("clientProgramPreparedRequestModelInputPrefix")
pub fn client_program_prepared_request_model_input_prefix(
  original : @client_local_host.ClientInstalledManagedCapturePlan,
) -> Result[
  @execution.GeneratedSequence,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepared_request_model_input_prefix(original)
}

///|
#export_name("clientProgramPreparedRequestModelInputSuffix")
pub fn client_program_prepared_request_model_input_suffix(
  original : @client_local_host.ClientInstalledManagedCapturePlan,
) -> Result[
  @execution.GeneratedSequence?,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepared_request_model_input_suffix(original)
}

///|
/// The original installed reader capacity is an opaque Option from this same
/// runtime. Construct the fixed vector here; JS neither unwraps nor reissues it.
#export_name("clientProgramPrepareRequestModelProviderComponentCaptureModule")
pub fn client_program_prepare_request_model_provider_component_capture_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  declaration : @client_row_source_host.RowDeclaration,
  provider : @execution.ExecutionCapacity?,
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Int64,
  transport_execution_bytes : Int64,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_capture_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    [declaration],
    query_contract_body,
    evidence_contract_body,
    [transport_bytes],
    [transport_execution_bytes],
    contracts,
    retained_output,
    installed_client_family_provider_count() + 1,
    installed_client_family_providers,
    query_time~,
    // The keyed ordinary Row read uses the same Request's declaration.
    // Other profiles still require their original provider capacity.
    providers=provider.map(original => [Some(original)]),
    require_keyed_row=provider is None,
    // Keep the optional sequence in this typed closure. JS forwards the
    // binder unchanged; it never unwraps/reboxes this original Option.
    component_factory=Some((capacity, prefix, suffix) => {
      construct(capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
/// Keep the existing native Query/protocol originals on the SAME Request;
/// no Row declaration, provider or independent Ledger is substituted.
#export_name("clientProgramPrepareRequestModelDuckDBComponentCaptureModule")
pub fn client_program_prepare_request_model_duckdb_component_capture_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  source_ref : String,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  two_receipt_contract_body : String,
  transport_bytes : Int64,
  transport_execution_bytes : Int64,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_capture_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    [],
    query_contract_body,
    evidence_contract_body,
    [transport_bytes],
    [transport_execution_bytes],
    contracts,
    retained_output,
    installed_client_family_provider_count() + 1,
    installed_client_family_providers,
    query_time~,
    native_source_ref=Some(source_ref),
    native_database_schema=Some(database_schema),
    native_table=Some(table),
    native_receipt_body=Some(two_receipt_contract_body),
    // Keep the optional sequence in this typed closure. JS forwards the
    // binder unchanged; it never unwraps/reboxes this original Option.
    component_factory=Some((capacity, prefix, suffix) => {
      construct(capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
/// Keep the existing native Query/protocol originals on the SAME Request;
/// no Row declaration, provider or independent Ledger is substituted.
#export_name("clientProgramPrepareRequestModelsDuckDBComponentCaptureModule")
pub fn client_program_prepare_request_models_duckdb_component_capture_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  source_ref : String,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  two_receipt_contract_body : String,
  transport_bytes : Int64,
  transport_execution_bytes : Int64,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_capture_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    [],
    query_contract_body,
    evidence_contract_body,
    [transport_bytes],
    [transport_execution_bytes],
    contracts,
    retained_output,
    installed_client_family_provider_count(),
    installed_client_family_providers,
    query_time~,
    native_source_ref=Some(source_ref),
    native_database_schema=Some(database_schema),
    native_table=Some(table),
    native_receipt_body=Some(two_receipt_contract_body),
    // Keep the optional sequence in this typed closure. JS forwards the
    // binder unchanged; it never unwraps/reboxes this original Option.
    components_factory=Some((index, capacity, prefix, suffix) => {
      construct(index, capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
// Bind the actual deferred Model provider before the one source-free module
// configures its Local dispatch. The optional suffix remains native.
#export_name("clientProgramPrepareRequestModelSourceFreeComponentModule")
pub fn client_program_prepare_request_model_source_free_component_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedSourceFreePreparation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_source_free_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    contracts,
    retained_output,
    installed_client_family_provider_count() + 1,
    installed_client_family_providers,
    query_time~,
    component_factory=Some((capacity, prefix, suffix) => {
      construct(capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
/// Validate the installed physical read against the SAME graph before its
/// Effect Plan reserves the Model, bootstrap and read overlap on one parent.
#export_name("clientProgramInstalledNodeEffectModelDemandPrepare")
pub fn client_program_installed_node_effect_model_demand_prepare(
  prepared : @publication_host.PreparedClientEffectComputation,
  compiled : @publication_host.ClientCompiledRun,
  compilation : @publication_host.ClientEffectCompilation,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
  layout : @publication_host.ClientNodeModelPreparationLayout?,
  installation : @check_environment.ModelResponseProfileInstallation,
  runtime_artifact_cid : String,
  layout_artifact_cid : String,
  probability : @check_environment.DecisionProbabilityProfile?,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
  bootstrap_retained_bytes : Int64,
  bootstrap_execution_bytes : Int64,
) -> Result[
  @client_local_host.ClientInstalledEffectModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  match
    @publication_host.check_client_node_model_preparation_layout(
      layout, graph, installation, runtime_artifact_cid, layout_artifact_cid, probability,
    ) {
    Err(issue) => return Err(ModelLayout(issue))
    Ok(_) => ()
  }
  guard layout is Some(layout) else {
    return Err(ModelLayout(@publication_host.Unavailable))
  }
  guard model_retained_bytes >= selected.model.ledger.retained_bytes &&
    model_execution_bytes >= selected.model.ledger.execution_bytes &&
    bootstrap_retained_bytes >= selected.mapping.logical.max_live_value_bytes &&
    bootstrap_execution_bytes >= selected.identity.wire.max_bytes.to_int64() &&
    max_reservations >= 0 &&
    max_holdings >= 0 &&
    max_delegations >= 0 else {
    return Err(InsufficientCapacity)
  }
  @client_local_host.prepare_installed_effect_model_demand(
    prepared,
    compiled,
    compilation,
    definition,
    occurrence,
    graph,
    {
      ..selected.model.ledger,
      retained_bytes: model_retained_bytes,
      execution_bytes: model_execution_bytes,
    },
    layout.retained_bytes,
    layout.execution_bytes,
    Int32::max(selected.input.rows.operation_entries, max_reservations),
    Int32::max(selected.input.rows.retained_entries, max_holdings),
    Int32::max(selected.input.rows.metadata_entries, max_delegations),
    bootstrap=Some((bootstrap_retained_bytes, bootstrap_execution_bytes)),
  )
}

///|
// SAME source-free module and compiler vector, one callback per original
// Model occurrence. Keep the optional suffix in the original typed closure;
// JS receives only its existing binder, never an Option/tuple representation.
#export_name("clientProgramPrepareRequestModelsSourceFreeComponentModule")
pub fn client_program_prepare_request_models_source_free_component_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedSourceFreePreparation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_source_free_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    contracts,
    retained_output,
    installed_client_family_provider_count(),
    installed_client_family_providers,
    query_time~,
    components_factory=Some((index, capacity, prefix, suffix) => {
      construct(index, capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
pub fn client_program_prepare_request_models_provider_component_capture_module(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  declarations : Array[@client_row_source_host.RowDeclaration],
  providers : Array[@execution.ExecutionCapacity?],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
  construct : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let prepared = @client_local_host.prepare_request_model_capture_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    declarations,
    query_contract_body,
    evidence_contract_body,
    transport_bytes,
    transport_execution_bytes,
    contracts,
    retained_output,
    installed_client_family_provider_count(),
    installed_client_family_providers,
    query_time~,
    providers=Some(providers),
    components_factory=Some((index, capacity, prefix, suffix) => {
      construct(index, capacity, prefix, active => {
        match suffix {
          None => Ok(())
          Some(original) => @infer_host.bind_compute_suffix(active, original)
        }
      })
    }),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
/// Same original complete Limits inventory retained before the one compiler.
/// Project only its existing Model/read/census DATA after the same Request has
/// backed the temporary native containers. No numerical selector runs again.
pub fn client_program_prepare_request_models_source_free_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedSourceFreePreparation,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : Array[@publication_host.ClientInferOccurrence],
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  client_request_models_plan_projection(
    parent,
    input,
    occurrences,
    graphs,
    selected,
    (
      model,
      retained,
      execution,
      reservations,
      holdings,
      delegations,
      bootstrap,
      _node_quantities,
    ) => {
      @client_local_host.prepare_request_models_source_free_plan(
        parent,
        input,
        original,
        request,
        compiled,
        definition,
        occurrences,
        graphs,
        model,
        retained,
        execution,
        reservations,
        holdings,
        delegations,
        bootstrap~,
      )
    },
  )
}

///|
// Each demand is checked against one typed Graph and its selected Limits.
// This is data on the original Request, with no separate Run or allowance.
struct ClientNodeGroupModelDemand {
  graph : @publication_host.ClientInferPlanGraph
  selected : @infer_host.Limits
  model : @resources.LedgerLimits
  retained : Int64
  execution : Int64
  reservations : Int32
  holdings : Int32
  delegations : Int32
  bootstrap_retained : Int64
  bootstrap_execution : Int64
  quantities : @resources.QuantityAmounts
}

///|
pub type CheckClientNodeGroupModelDemand = (
  @publication_host.ClientNodeModelPreparationLayout?,
  @check_environment.ModelResponseProfileInstallation,
  String,
  String,
  @check_environment.DecisionProbabilityProfile?,
  Int64,
  Int64,
  Int32,
  Int32,
  Int32,
  Int64,
  Int64,
  Int64,
  Int64,
  Int64,
) -> Result[
  ClientNodeGroupModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
]

///|
pub type ProjectClientNodeGroupModelDemand = (
  Int32,
  CheckClientNodeGroupModelDemand,
) -> Result[
  ClientNodeGroupModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
]

///|
fn check_client_node_group_model_demand(
  graph : @publication_host.ClientInferPlanGraph,
  selected : @infer_host.Limits,
  layout : @publication_host.ClientNodeModelPreparationLayout?,
  installation : @check_environment.ModelResponseProfileInstallation,
  runtime_artifact_cid : String,
  layout_artifact_cid : String,
  probability : @check_environment.DecisionProbabilityProfile?,
  model_retained : Int64,
  model_execution : Int64,
  reservations : Int32,
  holdings : Int32,
  delegations : Int32,
  bootstrap_retained : Int64,
  bootstrap_execution : Int64,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
) -> Result[
  ClientNodeGroupModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard model_retained >= selected.model.ledger.retained_bytes &&
    model_execution >= selected.model.ledger.execution_bytes &&
    bootstrap_retained >= selected.mapping.logical.max_live_value_bytes &&
    bootstrap_execution >= selected.identity.wire.max_bytes.to_int64() &&
    reservations >= 0 &&
    holdings >= 0 &&
    delegations >= 0 &&
    tokens >= 0L &&
    cost_units >= 0L &&
    duration_ms >= 0L else {
    return Err(InsufficientCapacity)
  }
  match
    @publication_host.check_client_node_model_preparation_layout(
      layout, graph, installation, runtime_artifact_cid, layout_artifact_cid, probability,
    ) {
    Err(issue) => return Err(ModelLayout(issue))
    Ok(_) => ()
  }
  guard layout is Some(layout) else {
    return Err(ModelLayout(@publication_host.Unavailable))
  }
  Ok({
    graph,
    selected,
    model: {
      ..selected.model.ledger,
      retained_bytes: model_retained,
      execution_bytes: model_execution,
    },
    retained: layout.retained_bytes,
    execution: layout.execution_bytes,
    reservations: Int32::max(
      selected.input.rows.operation_entries,
      reservations,
    ),
    holdings: Int32::max(selected.input.rows.retained_entries, holdings),
    delegations: Int32::max(selected.input.rows.metadata_entries, delegations),
    bootstrap_retained,
    bootstrap_execution,
    quantities: { tokens, cost_units, duration_ms, },
  })
}

///|
pub fn client_program_prepare_request_node_models_source_free_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedSourceFreePreparation,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : Array[@publication_host.ClientInferOccurrence],
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
  project : ProjectClientNodeGroupModelDemand,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  client_request_models_plan_projection(
    parent,
    input,
    occurrences,
    graphs,
    selected,
    (
      model,
      retained,
      execution,
      reservations,
      holdings,
      delegations,
      bootstrap,
      node_quantities,
    ) => {
      @client_local_host.prepare_request_models_source_free_plan(
        parent,
        input,
        original,
        request,
        compiled,
        definition,
        occurrences,
        graphs,
        model,
        retained,
        execution,
        reservations,
        holdings,
        delegations,
        bootstrap~,
        node_quantities~,
      )
    },
    project=Some(project),
  )
}

///|
pub fn client_program_prepare_request_models_capture_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  original : @client_local_host.ClientInstalledManagedCapturePlan,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : Array[@publication_host.ClientInferOccurrence],
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  client_request_models_plan_projection(
    parent,
    input,
    occurrences,
    graphs,
    selected,
    (
      model,
      retained,
      execution,
      reservations,
      holdings,
      delegations,
      bootstrap,
      _node_quantities,
    ) => {
      @client_local_host.prepare_request_models_capture_plan(
        parent,
        input,
        original,
        request,
        compiled,
        definition,
        occurrences,
        graphs,
        model,
        retained,
        execution,
        reservations,
        holdings,
        delegations,
        bootstrap~,
      )
    },
  )
}

///|
fn client_request_models_plan_projection(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrences : Array[@publication_host.ClientInferOccurrence],
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
  construct : (
    Array[@resources.LedgerLimits],
    Array[Int64],
    Array[Int64],
    Int32,
    Int32,
    Int32,
    (Int64, Int64)?,
    Array[@resources.QuantityAmounts]?,
  ) -> Result[
    @client_local_host.ClientInstalledManagedModelPlan,
    @client_local_host.ClientInstalledManagedRunIssue,
  ],
  project~ : ProjectClientNodeGroupModelDemand? = None,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let count = selected.length()
  match
    @client_local_host.reserve_request_models_plan_projection(
      parent,
      input,
      count,
      node_physical=project is Some(_),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if selected.length() != count ||
    occurrences.length() != count ||
    graphs.length() != count {
    return Err(ForeignOriginal)
  }
  let model : Array[@resources.LedgerLimits] = []
  let retained : Array[Int64] = []
  let execution : Array[Int64] = []
  let mut reservations = 0
  let mut holdings = 0
  let mut delegations = 0
  let node_quantities : Array[@resources.QuantityAmounts]? = if project
    is Some(_) {
    Some([])
  } else {
    None
  }
  let mut bootstrap_retained = 0L
  let mut bootstrap_execution = 0L
  for index, limits in selected {
    let mut r = limits.input.rows.operation_entries
    let mut h = limits.input.rows.retained_entries
    let mut d = limits.input.rows.metadata_entries
    match project {
      None => {
        model.push(limits.model.ledger)
        retained.push(limits.mapping.logical.max_live_value_bytes)
        execution.push(limits.identity.wire.max_bytes.to_int64())
      }
      Some(project) => {
        let graph = graphs[index]
        let demand = match
          project(index, (
            layout,
            installation,
            runtime_cid,
            layout_cid,
            probability,
            model_r,
            model_e,
            reservations,
            holdings,
            delegations,
            bootstrap_r,
            bootstrap_e,
            tokens,
            cost_units,
            duration_ms,
          ) => {
            check_client_node_group_model_demand(
              graph, limits, layout, installation, runtime_cid, layout_cid, probability,
              model_r, model_e, reservations, holdings, delegations, bootstrap_r,
              bootstrap_e, tokens, cost_units, duration_ms,
            )
          }) {
          Err(issue) => return Err(issue)
          Ok(value) => value
        }
        guard physical_equal(demand.graph, graph) &&
          physical_equal(demand.selected, limits) else {
          return Err(ForeignOriginal)
        }
        guard @execution.checked_preparation_add_product(
            bootstrap_retained,
            demand.bootstrap_retained,
            1L,
          )
          is Some(bootstrap_r) &&
          @execution.checked_preparation_add_product(
            bootstrap_execution,
            demand.bootstrap_execution,
            1L,
          )
          is Some(bootstrap_e) else {
          return Err(InsufficientCapacity)
        }
        bootstrap_retained = bootstrap_r
        bootstrap_execution = bootstrap_e
        r = demand.reservations
        h = demand.holdings
        d = demand.delegations
        model.push(demand.model)
        retained.push(demand.retained)
        execution.push(demand.execution)
        node_quantities.unwrap().push(demand.quantities)
      }
    }
    if r < 0 ||
      h < 0 ||
      d < 0 ||
      r > 2147483647 - reservations ||
      h > 2147483647 - holdings ||
      d > 2147483647 - delegations {
      return Err(InsufficientCapacity)
    }
    reservations += r
    holdings += h
    delegations += d
  }
  let bootstrap = if project is Some(_) {
    Some((bootstrap_retained, bootstrap_execution))
  } else {
    None
  }
  construct(
    model, retained, execution, reservations, holdings, delegations, bootstrap, node_quantities,
  )
}

///|
pub fn client_program_request_model_direct_source_coordinates(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[
  Array[Array[Int32]],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let selected = match
    @client_local_host.request_model_direct_occurrences(parent, input) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let coordinates : Array[Array[Int32]] = []
  for
    index in 0..<@publication_host.client_direct_acquisition_occurrence_count(
      selected,
    ) {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        selected, index,
      )
      is Some((stage, input, task)) else {
      return Err(ForeignOriginal)
    }
    coordinates.push([stage, input, task])
  }
  Ok(coordinates)
}

///|
#export_name("clientProgramInstalledEffectFundedModelSelectionCount")
pub fn client_program_installed_effect_funded_model_selection_count(
  value : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[Int32, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.installed_effect_funded_model_selection_count(
    value, prepared, request,
  )
}

///|
#export_name("clientProgramInstalledEffectModelReadWindow")
pub fn client_program_installed_effect_model_read_window__js(
  js_arg_0 : @client_local_host.ClientInstalledEffectModelDemand,
) -> FixedArray[Int64] {
  let js_boundary_export_result = client_program_installed_effect_model_read_window(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramInstalledEffectModelManagedPlanPrepare")
pub fn client_program_installed_effect_model_managed_plan_prepare__js(
  js_arg_0 : @publication_host.PreparedClientEffectComputation,
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : FixedArray[@client_row_source_host.RowDeclaration],
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : FixedArray[Int64],
  js_arg_6 : FixedArray[Int64],
  js_arg_7 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_8 : String,
  js_arg_9 : String?,
  js_arg_10 : String?,
  js_arg_11 : FixedArray[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  js_arg_12 : @client_local_host.ClientInstalledEffectModelDemand,
  js_arg_13 : FixedArray[@local.ManagedProvider],
  js_arg_14 : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_model_managed_plan_prepare(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    Array::from_fixed_array(js_arg_11),
    js_arg_12,
    Array::from_fixed_array(js_arg_13),
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledEffectModelManagedProviderPlanPrepare")
pub fn client_program_installed_effect_model_managed_provider_plan_prepare__js(
  js_arg_0 : @publication_host.PreparedClientEffectComputation,
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : FixedArray[@client_row_source_host.RowDeclaration],
  js_arg_3 : FixedArray[@execution.ExecutionCapacity],
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : FixedArray[Int64],
  js_arg_7 : FixedArray[Int64],
  js_arg_8 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_9 : String,
  js_arg_10 : String?,
  js_arg_11 : String?,
  js_arg_12 : FixedArray[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  js_arg_13 : @client_local_host.ClientInstalledEffectModelDemand,
  js_arg_14 : FixedArray[@local.ManagedProvider],
  js_arg_15 : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_model_managed_provider_plan_prepare(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    Array::from_fixed_array(js_arg_12),
    js_arg_13,
    Array::from_fixed_array(js_arg_14),
    js_arg_15,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledEffectContentModelManagedPlanPrepare")
pub fn client_program_installed_effect_content_model_managed_plan_prepare__js(
  js_arg_0 : @publication_host.PreparedClientEffectComputation,
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : FixedArray[@client_row_source_host.RowDeclaration],
  js_arg_3 : FixedArray[@execution.ExecutionCapacity],
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : FixedArray[Int64],
  js_arg_7 : FixedArray[Int64],
  js_arg_8 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_9 : String,
  js_arg_10 : String?,
  js_arg_11 : String?,
  js_arg_12 : FixedArray[
    @client_local_host.ClientInstalledEffectOperationDemand,
  ],
  js_arg_13 : @client_local_host.ClientInstalledEffectModelDemand,
  js_arg_14 : FixedArray[@local.ManagedProvider],
  js_arg_15 : @publication_host.ClientQueryTimePreparation?,
  js_arg_16 : @client_local_host.ClientInstalledEffectContentPreparation,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_content_model_managed_plan_prepare(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    Array::from_fixed_array(js_arg_12),
    js_arg_13,
    Array::from_fixed_array(js_arg_14),
    js_arg_15,
    js_arg_16,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelComponentCaptureModule")
pub fn client_program_prepare_request_model_component_capture_module__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication_host.ClientCompiledRun,
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication_host.ClientTaskCompilation,
  js_arg_6 : FixedArray[@client_row_source_host.RowDeclaration],
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : FixedArray[Int64],
  js_arg_10 : FixedArray[Int64],
  js_arg_11 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_12 : Bool,
  js_arg_13 : @publication_host.ClientQueryTimePreparation?,
  js_arg_14 : (
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_model_component_capture_module(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    js_arg_7,
    js_arg_8,
    Array::from_fixed_array(js_arg_9),
    Array::from_fixed_array(js_arg_10),
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelsProviderComponentCaptureModule")
pub fn client_program_prepare_request_models_provider_component_capture_module__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication_host.ClientCompiledRun,
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication_host.ClientTaskCompilation,
  js_arg_6 : FixedArray[@client_row_source_host.RowDeclaration],
  js_arg_7 : FixedArray[@execution.ExecutionCapacity?],
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : FixedArray[Int64],
  js_arg_11 : FixedArray[Int64],
  js_arg_12 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_13 : Bool,
  js_arg_14 : @publication_host.ClientQueryTimePreparation?,
  js_arg_15 : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    (@infer_host.Execution) -> Result[Unit, @infer_host.Issue],
  ) -> @local.ManagedProvider,
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_provider_component_capture_module(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    Array::from_fixed_array(js_arg_10),
    Array::from_fixed_array(js_arg_11),
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelsSourceFreePlan")
pub fn client_program_prepare_request_models_source_free_plan__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledManagedSourceFreePreparation,
  js_arg_3 : @publication_host.ClientRequestIdentity,
  js_arg_4 : @publication_host.ClientCompiledRun,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@publication_host.ClientInferOccurrence],
  js_arg_7 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_8 : FixedArray[@infer_host.Limits],
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_source_free_plan(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestNodeModelsSourceFreePlan")
pub fn client_program_prepare_request_node_models_source_free_plan__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledManagedSourceFreePreparation,
  js_arg_3 : @publication_host.ClientRequestIdentity,
  js_arg_4 : @publication_host.ClientCompiledRun,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@publication_host.ClientInferOccurrence],
  js_arg_7 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_8 : FixedArray[@infer_host.Limits],
  js_arg_9 : ProjectClientNodeGroupModelDemand,
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_node_models_source_free_plan(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    js_arg_9,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelsCapturePlan")
pub fn client_program_prepare_request_models_capture_plan__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledManagedCapturePlan,
  js_arg_3 : @publication_host.ClientRequestIdentity,
  js_arg_4 : @publication_host.ClientCompiledRun,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@publication_host.ClientInferOccurrence],
  js_arg_7 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_8 : FixedArray[@infer_host.Limits],
) -> Result[
  @client_local_host.ClientInstalledManagedModelPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_capture_plan(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRequestModelDirectSourceCoordinates")
pub fn client_program_request_model_direct_source_coordinates__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
) -> Result[
  FixedArray[FixedArray[Int32]],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_request_model_direct_source_coordinates(
    js_arg_0, js_arg_1,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(
        {
          let js_boundary_collection_2 = js_boundary_success_0
          FixedArray::makei(js_boundary_collection_2.length(), js_boundary_index_3 => {
            FixedArray::from_array(
              js_boundary_collection_2[js_boundary_index_3][:],
            )
          })
        },
      )
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
