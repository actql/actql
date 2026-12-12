///|
/// JS-only identity erasure for the fixed ordinary producer receipt. An empty
/// record supplied by a caller is not admitted: the original Node supplier
/// checks membership and purpose before returning its one child port.
#external
type ClientLocalPreparationInputOriginal

///|
/// The Node bridge returns the original Result as data. This positional
/// struct keeps the compiler's JS Result and its typed refusal unchanged.
pub struct ClientNodeReply[T, E](Result[T, E])

///|
/// Pure Node constructor DATA, not a reservation, limit or permission. Only an
/// explicit physical deadline adds it to the same original Model/read demand.
#export_name("clientProgramInstalledNodeModelDeadlineCapacity")
pub fn client_program_installed_node_model_deadline_capacity() -> FixedArray[
  Int64,
] {
  match @client_local_host.installed_node_model_deadline_capacity() {
    None => []
    Some(value) =>
      [
        @execution.execution_capacity_retained_bytes(value),
        @execution.execution_capacity_execution_bytes(value),
      ]
  }
}

///|
/// Additional expected-wire and serial verification demand on the SAME Read.
#export_name("clientProgramInstalledNodeModelSdkV4RequestCapacity")
pub fn client_program_installed_node_model_sdk_v4_request_capacity(
  max_rows : Int32,
  max_request_bytes : Int32,
  projection_nodes : Int32,
  projection_depth : Int32,
) -> FixedArray[Int64] {
  match
    @client_local_host.installed_node_model_sdk_v4_request_capacity(
      max_rows, max_request_bytes, projection_nodes, projection_depth,
    ) {
    None => []
    Some(value) =>
      [
        @execution.execution_capacity_retained_bytes(value),
        @execution.execution_capacity_execution_bytes(value),
      ]
  }
}

///|
#export_name("clientProgramPrepareInstalledEffectCaptureRecovery")
pub fn client_program_prepare_installed_effect_capture_recovery(
  parent : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @client_local_host.ClientInstalledEffectCaptureRecovery,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_effect_capture_recovery(
    parent, prepared, request, definition, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramBeginInstalledEffectCaptureRecovery")
pub fn client_program_begin_installed_effect_capture_recovery(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_capture_recovery(original)
}

///|
#export_name("clientProgramBeginInstalledEffectCaptureValidation")
pub fn client_program_begin_installed_effect_capture_validation(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_capture_validation(original)
}

///|
#export_name("clientProgramInstalledEffectCapturePublicationInputLimit")
pub fn client_program_installed_effect_capture_publication_input_limit(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
) -> Result[Int32, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.installed_effect_capture_publication_input_limit(original)
}

///|
pub fn client_program_begin_installed_effect_capture_publication(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
  issue : Bool,
  contracts : Array[@publication.PublicationContract],
  receipt_wires : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_capture_publication(
    original, issue, contracts, receipt_wires, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramReserveInstalledEffectCaptureRecovery")
pub fn client_program_reserve_installed_effect_capture_recovery(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
  encrypted_bytes : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.reserve_installed_effect_capture_recovery(
    original, encrypted_bytes,
  )
}

///|
#export_name("clientProgramRetireInstalledEffectCaptureRecovery")
pub fn client_program_retire_installed_effect_capture_recovery(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.retire_installed_effect_capture_recovery(original)
}

///|
#export_name("clientProgramReserveRequestEffectCaptureRecovery")
pub fn client_program_reserve_request_effect_capture_recovery(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  encrypted_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_effect_capture_recovery(
    parent, input, request, definition, encrypted_bytes, max_wire_bytes, max_nodes,
    max_depth,
  )
}

///|
#export_name("clientProgramReserveRequestModelRecoveryMaterials")
pub fn client_program_reserve_request_model_recovery_materials(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  count : Int32,
  wire_at : (Int32) -> String,
  containers : Int32,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_model_recovery_materials(
    parent, input, request, definition, count, wire_at, containers,
  )
}

///|
#export_name("clientProgramBorrowRequestModelPlanInput")
pub fn client_program_borrow_request_model_plan_input(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.borrow_request_model_plan_input(parent, input)
}

///|
#export_name("clientProgramPrepareRequestModelContractMaterials")
pub fn client_program_prepare_request_model_contract_materials(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  count : Int32,
  wire_at : (Int32) -> String,
  container_count : Int32,
) -> ClientNodeReply[Unit, ClientRequestProgramModuleBridgeIssue] {
  let result = Ok(
    @client_local_host.prepare_request_model_contract_materials(
      parent, input, count, wire_at, container_count,
    ),
  ) catch {
    issue => Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue))
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareRequestModelProviderBinding")
pub fn client_program_prepare_request_model_provider_binding(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  provider_id : String,
  installation : String,
  contract : String,
  configuration : String,
) -> ClientNodeReply[
  @publication.RunEvidenceValue,
  ClientRequestProgramModuleBridgeIssue,
] {
  let result = Ok(
    @client_local_host.prepare_request_model_provider_binding(
      parent, input, provider_id, installation, contract, configuration,
    ),
  ) catch {
    issue => Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue))
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareRequestModelSourceFreeModule")
pub fn client_program_prepare_request_model_source_free_module(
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
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
pub fn client_program_prepare_request_model_capture_module(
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
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(prepared))
}

///|
#export_name("clientProgramPrepareRequestModelGraph")
pub fn client_program_prepare_request_model_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  execution : @check_environment.ModelExecutionContract,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientInferPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let result = Ok(
    prepare_request_model_graph_with_file_declarations(
      parent,
      input,
      occurrence,
      execution,
      contracts,
      None,
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
pub fn client_program_prepare_request_declared_file_model_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  execution : @check_environment.ModelExecutionContract,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  declarations : Array[@client_row_source_host.RowDeclaration],
) -> ClientNodeReply[
  @publication_host.ClientInferPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let result = Ok(
    prepare_request_model_graph_with_file_declarations(
      parent,
      input,
      occurrence,
      execution,
      contracts,
      Some(declarations),
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
/// Actual admitted Provider role selects only construction DATA. This does
/// not supply dispatch permission or replace any original Graph/current fence.
pub fn client_program_prepare_request_provider_model_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  execution : @check_environment.ModelExecutionContract,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  admitted : @model.AdmittedModelProvider,
  declarations : Array[@client_row_source_host.RowDeclaration]?,
) -> ClientNodeReply[
  @publication_host.ClientInferPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  guard @model.admitted_model_provider_for(admitted, execution)
    is Some(provider) else {
    return ClientNodeReply(Err(Provider(ForeignProvider)))
  }
  let result = Ok(
    prepare_request_model_graph_with_file_declarations(
      parent,
      input,
      occurrence,
      execution,
      contracts,
      declarations,
      provider=Some(provider),
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
fn prepare_request_model_graph_with_file_declarations(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  execution : @check_environment.ModelExecutionContract,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  keyed_file_declarations : Array[@client_row_source_host.RowDeclaration]?,
  provider~ : @model.ModelProvider? = None,
) -> @publication_host.ClientInferPlanGraph raise ClientRequestProgramModuleBridgeIssue {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => raise Manifests(issue)
  }
  @client_local_host.prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
    keyed_file_declarations~,
    caller_material=match provider {
      Some(selected) if client_program_task_count(occurrence.owner) == 1 &&
        client_program_acquisition_count(occurrence.owner) == 0 =>
        match
          @publication_host.client_infer_occurrence_host_ceilings(occurrence) {
          Ok((items, _)) if items >= 0L =>
            @client_local_host.installed_node_model_caller_control_inventory(
              selected,
              Int64::min(
                items,
                @infer_host.standard_limits().model.max_items.to_int64(),
              ).to_int(),
            )
          _ => None
        }
      _ => None
    },
  ) catch {
    issue => raise Preparation(issue)
  }
}

///|
#export_name("clientProgramPrepareRequestSerializedModelGraph")
pub fn client_program_prepare_request_serialized_model_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  serialization : @publication_host.ClientSerializationPlanGraph,
  execution : @check_environment.ModelExecutionContract,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientInferPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let graph = @client_local_host.prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
    serialization=Some(serialization),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(graph))
}

///|
#export_name("clientProgramPrepareRequestModelCompilation")
pub fn client_program_prepare_request_model_compilation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  graph : @publication_host.ClientInferPlanGraph,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientTaskCompilation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let compilation = @client_local_host.prepare_request_model_compilation(
    parent,
    input,
    graph,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(compilation))
}

///|
pub fn client_program_prepare_request_models_compilation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  graphs : Array[@publication_host.ClientInferPlanGraph],
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientTaskCompilation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let compilation = @client_local_host.prepare_request_models_compilation(
    parent,
    input,
    graphs,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(compilation))
}

///|
pub fn client_program_prepared_installed_managed_model_requirements(
  original : @client_local_host.ClientInstalledManagedModelPlan,
) -> Array[Int64] {
  @client_local_host.prepared_installed_managed_model_requirements(original)
}

///|
#export_name("clientProgramPrepareRequestModelReadScope")
pub fn client_program_prepare_request_model_read_scope(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledManagedModelPlan,
) -> Result[
  @publication_host.ClientModelReadScope,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_model_read_scope(parent, input, plan)
}

///|
// The same retained provider supplies its actual quantity declaration before
// Request/Run binding. Core intersects the original execution contract and
// Resource enforces its existing one-shot preparation-only configuration.
#export_name("clientProgramPrepareRequestModelReadScopeWithQuantities")
pub fn client_program_prepare_request_model_read_scope_with_quantities(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledManagedModelPlan,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
) -> Result[
  @publication_host.ClientModelReadScope,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_model_read_scope(
    parent,
    input,
    plan,
    quantity_limits=Some({ tokens, cost_units, duration_ms, }),
  )
}

///|
#export_name("clientProgramCompleteRequestModelPreparation")
pub fn client_program_complete_request_model_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledManagedModelPlan,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.complete_request_model_preparation(parent, input, plan)
}

///|
#export_name("clientProgramAdoptRequestModelPreparation")
pub fn client_program_adopt_request_model_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
  scope : @publication_host.ClientModelReadScope,
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_model_managed_run(parent, request, scope)
}

///|
/// The fixed manager stores this unstarted admission before calling the
/// separate phase driver. A later rejection/unknown outcome must clean this
/// same original and cannot acquire another child for the same receipt.
#export_name("clientProgramPrepareLocalPreparationAdmission")
pub fn client_program_prepare_local_preparation_admission(
  original : @resources.OriginalNodeManagedRunReference,
  input : ClientLocalPreparationInputOriginal,
) -> Result[
  @resources.NodePreparationAdmission[ClientLocalPreparationInputOriginal],
  @resources.ImportedChildLedgerIssue,
] {
  @resources.prepare_node_local_preparation_admission(original, input)
}

///|
/// The original cleanup census refuses while a preparation debit or child
/// duty remains. This operation is not a replacement for phase retirement.
#export_name("clientProgramCleanupLocalPreparationAdmission")
pub fn client_program_cleanup_local_preparation_admission(
  original : @resources.NodePreparationAdmission[
    ClientLocalPreparationInputOriginal,
  ],
) -> Result[Unit, @resources.ImportedChildLedgerIssue] {
  @resources.cleanup_node_preparation_admission(original)
}

///|
#export_name("clientProgramRequestPreparationControl")
pub fn client_program_request_preparation_control(
  policy : @client_local_host.ClientLocalResourcePolicy,
) -> FixedArray[Int64] {
  match @client_local_host.client_request_preparation_control_capacity(policy) {
    Some((retained, execution)) => [retained, execution]
    None => []
  }
}

///|
#export_name("clientProgramBeginRequestPreparation")
pub fn client_program_begin_request_preparation(
  initial : @resources.NodePreparationAdmission[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  policy : @client_local_host.ClientLocalResourcePolicy,
) -> Result[
  @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.begin_request_preparation(initial, input, policy)
}

///|
#export_name("clientProgramReserveRequestSnapshot")
pub fn client_program_reserve_request_snapshot(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  units : Int64,
  values : Int64,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_snapshot(parent, input, units, values)
}

///|
#export_name("clientProgramReserveRequestHttpInput")
pub fn client_program_reserve_request_http_input(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  wire : Int32,
  chunks : Int32,
  quantum : Int32,
  wire_limit : Int32,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_http_input(
    parent, input, wire, chunks, quantum, wire_limit,
  )
}

///|
#export_name("clientProgramPrepareRequestHttpJson")
pub fn client_program_prepare_request_http_json(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  wire : String,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.prepare_request_http_json(parent, input, wire)
}

///|
#export_name("clientProgramRequestSnapshotCapacityRefusal")
pub fn client_program_request_snapshot_capacity_refusal(
  result : Result[Unit, @client_local_host.ClientRequestPreparationIssue],
) -> (String, String, Int64, Int64, Int64, Int64)? {
  match result {
    Err(SnapshotCapacityExceeded(original, value)) => {
      let dimension = match original {
        Resource(RetentionLimit) => "retention"
        Resource(ExecutionLimit) => "execution"
        _ => return None
      }
      if value.phase != "request_snapshot" || value.dimension != dimension {
        return None
      }
      Some(
        (
          value.phase,
          value.dimension,
          value.required_retention,
          value.required_execution,
          value.available_retention,
          value.available_execution,
        ),
      )
    }
    _ => None
  }
}

///|
#export_name("clientProgramPrepareRequestNativeProgramInput")
pub fn client_program_prepare_request_native_program_input(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  captured : NativeJsonValue,
  parameters : NativeJsonValue,
  limits : @stage_syntax.Limits,
) -> Result[
  @client_local_host.ClientProgramJsonPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.prepare_request_native_program_input(
    parent,
    input,
    captured,
    native_json_reader,
    limits,
    supplied=if native_json_parameter_is_absent(parameters) {
      None
    } else {
      Some(parameters)
    },
  )
}

///|
#export_name("clientProgramParseRequestQuerySyntax")
pub fn client_program_parse_request_query_syntax(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  document : String,
  spelling : String,
) -> ClientNodeReply[
  @query_syntax.Query,
  @client_local_host.ClientRequestQuerySyntaxIssue,
] {
  let format = match @source_frontend.select_format(spelling) {
    Err(issue) =>
      return ClientNodeReply(
        Err(@client_local_host.ClientRequestQuerySyntaxIssue::Frontend(issue)),
      )
    Ok(value) => value
  }
  let result = Ok(
    @client_local_host.parse_request_query_syntax(
      parent, input, document, format,
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramLowerRequestPublishedQuery")
pub fn client_program_lower_request_published_query(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  environment : @program_check.CheckEnvironment,
  declarations : String?,
  public_primary : Bool,
) -> ClientNodeReply[
  (
    @source_frontend.Lowered,
    @program_check.PreparedSourceCatalog,
    @source_frontend.DiagnosticSource,
  ),
  @client_local_host.ClientRequestQueryLoweringIssue,
] {
  let result = Ok(
    @client_local_host.lower_request_published_query(
      parent,
      input,
      publication,
      environment,
      declarations,
      public_primary~,
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPreparedRequestQueryLowering")
pub fn client_program_prepared_request_query_lowering(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> ClientNodeReply[
  (
    @source_frontend.Lowered,
    @program_check.PreparedSourceCatalog,
    @source_frontend.DiagnosticSource,
  ),
  @client_local_host.ClientRequestQueryLoweringIssue,
] {
  let result = Ok(
    @client_local_host.prepared_request_query_lowering(parent, input),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
/// The existing parent retains this exact Source child on the same original input.
#export_name("clientProgramPrepareRequestProgramJson")
pub fn client_program_prepare_request_program_json(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  document : String,
  limits : @stage_syntax.Limits,
) -> Result[
  @client_local_host.ClientProgramJsonPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.prepare_request_program_json_preparation(
    parent, input, document, limits,
  )
}

///|
#export_name("clientProgramAdvanceProgramJsonPreparation")
pub fn client_program_advance_program_json_preparation(
  owner : @client_local_host.ClientProgramJsonPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  quantum : Int32,
) -> Result[
  @source.JsonSourcePreflightPoll,
  @client_local_host.ClientProgramJsonPreparationIssue,
] {
  @client_local_host.advance_program_json_preparation(owner, quantum)
}

///|
#export_name("clientProgramFinishProgramJsonPreparation")
pub fn client_program_finish_program_json_preparation(
  owner : @client_local_host.ClientProgramJsonPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> Result[Unit, @client_local_host.ClientProgramJsonPreparationIssue] {
  @client_local_host.finish_program_json_preparation(owner)
}

///|
#export_name("clientProgramConstructProgramJsonPreparation")
pub fn client_program_construct_program_json_preparation(
  owner : @client_local_host.ClientProgramJsonPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> Result[Unit, @client_local_host.ClientProgramJsonPreparationIssue] {
  @client_local_host.construct_program_json_preparation(owner)
}

///|
#export_name("clientProgramReconcileProgramJsonPreparationStructure")
pub fn client_program_reconcile_program_json_preparation_structure(
  owner : @client_local_host.ClientProgramJsonPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> Result[Unit, @client_local_host.ClientProgramJsonPreparationIssue] {
  @client_local_host.reconcile_program_json_preparation_structure(owner)
}

///|
/// The parent takes and retains its original Program; no capacity or replacement body escapes.
pub fn client_program_prepare_request_program_check(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
  supplied : @decode.Cursor?,
  evidence : Array[@context.StageCapacityInput],
  limits : @program_check.CheckLimits,
  source_catalog : @program_check.PreparedSourceCatalog?,
  source_preparation : @stage_parameters.Source?,
) -> Result[
  @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.prepare_request_program_check_preparation(
    parent,
    input,
    environment,
    supplied,
    evidence,
    limits,
    source_catalog~,
    source_preparation~,
  )
}

///|
#export_name("clientProgramPrepareProgramCheckInput")
pub fn client_program_prepare_program_check_input(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_input(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckPrelude")
pub fn client_program_prepare_program_check_prelude(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckPrelude,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_prelude(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckRegistry")
pub fn client_program_prepare_program_check_registry(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_registry(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckContents")
pub fn client_program_prepare_program_check_contents(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = @client_local_host.prepare_program_check_contents(owner).0
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckReferences")
pub fn client_program_prepare_program_check_references(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_references(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckPolicies")
pub fn client_program_prepare_program_check_policies(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_policies(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckValues")
pub fn client_program_prepare_program_check_values(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_values(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckViews")
pub fn client_program_prepare_program_check_views(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_views(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckCarriers")
pub fn client_program_prepare_program_check_carriers(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_carriers(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareProgramCheckRequests")
pub fn client_program_prepare_program_check_requests(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  @program_check.ParsedCheckRegistry,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.prepare_program_check_requests(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckRegistry")
pub fn client_program_reconcile_program_check_registry(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_registry(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckContents")
pub fn client_program_reconcile_program_check_contents(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_contents(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckReferences")
pub fn client_program_reconcile_program_check_references(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_references(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckPolicies")
pub fn client_program_reconcile_program_check_policies(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_policies(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckValues")
pub fn client_program_reconcile_program_check_values(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_values(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckViews")
pub fn client_program_reconcile_program_check_views(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_views(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckCarriers")
pub fn client_program_reconcile_program_check_carriers(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_carriers(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReconcileProgramCheckRequests")
pub fn client_program_reconcile_program_check_requests(
  owner : @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
) -> ClientNodeReply[
  Unit,
  @client_local_host.ClientProgramCheckPreparationIssue,
] {
  let result = Ok(@client_local_host.reconcile_program_check_requests(owner)) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramAbortRequestPreparation")
pub fn client_program_abort_request_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.abort_request_preparation_after_cleanup(parent)
}

///|
/// Immutable failure DATA only; no owner, Ledger, reservation or grant escapes.
#export_name("clientProgramPreparationCapacityRefusal")
pub fn client_program_preparation_capacity_refusal(
  issue : @client_local_host.ClientClosedValuesPreparationIssue,
) -> (String, String, Int64, Int64, Int64, Int64)? {
  @client_local_host.closed_values_preparation_capacity_refusal(issue)
}

///|
/// Preserve the JavaScript bridge's tagged presence and raw three-value payload.
pub enum JsCapturedRunPreparationLimits {
  LimitsUnavailable
  LimitsAvailable(FixedArray[Int32])
}

///|
#export_name("strategyCapturedRunPreparationLimits")
pub fn strategy_captured_run_preparation_limits(
  original : @publication.CapturedRunIssuancePreparation,
) -> JsCapturedRunPreparationLimits {
  match @publication.captured_run_preparation_limits(original) {
    None => LimitsUnavailable
    Some((bytes, nodes, depth)) => LimitsAvailable([bytes, nodes, depth])
  }
}

///|
pub type ClientCaptureInputArray[T] = (Int32, (Int32) -> T) -> Array[T]

///|
pub type ClientCaptureFixedInputArray[T] = (Int32, (Int32) -> T) -> FixedArray[
  T,
]

///|
fn[T] fixed_capture_input_builder(
  build : ClientCaptureInputArray[T],
) -> ClientCaptureFixedInputArray[T] {
  (count, at) => FixedArray::from_array(build(count, at))
}

///|
pub type ClientStartEffectFreeCapture = (
  @publication.PublicationContract,
  @publication.PublicationContract,
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  @publication.PublicationContract,
  @publication.PublicationContract,
  Array[@publication.CapturedResultSnapshot],
  Array[@publication.PendingSourceStateAdvance],
  @publication.RunEvidenceValue,
  Array[@publication.RunEvidenceValue],
  Int32,
  Int32,
  Int32,
  Int32,
  Array[@publication.BoundContentGeneration],
) -> @publication.CapturedRunIssuancePreparation

///|
pub fn strategy_begin_original_effect_free_captured_run(
  prepare : (
    ClientStartEffectFreeCapture,
    ClientCaptureInputArray[@publication.PublicationContract],
    ClientCaptureInputArray[@publication.CapturedResultSnapshot],
    ClientCaptureInputArray[@publication.PendingSourceStateAdvance],
    ClientCaptureInputArray[@publication.RunEvidenceValue],
    ClientCaptureInputArray[@publication.BoundContentGeneration],
  ) -> @publication.CapturedRunIssuancePreparation,
) -> @publication.CapturedRunIssuancePreparation {
  prepare(
    start_original_effect_free_capture,
    Array::makei,
    Array::makei,
    Array::makei,
    Array::makei,
    Array::makei,
  )
}

///|
fn start_original_effect_free_capture(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : Array[@publication.CapturedResultSnapshot],
  advances : Array[@publication.PendingSourceStateAdvance],
  authoring : @publication.RunEvidenceValue,
  models : Array[@publication.RunEvidenceValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  content_generations : Array[@publication.BoundContentGeneration],
) -> @publication.CapturedRunIssuancePreparation {
  @publication.start_original_effect_free_captured_run(
    run_definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    advances,
    authoring,
    models,
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    content_generations~,
  )
}

///|
/// The SAME installation initialization original, before Environment/sequence
/// contracts or Source loading. It is never a completed Request preparation.
#export_name("clientProgramBeginHostInitializationPreparation")
pub fn client_program_begin_host_initialization_preparation(
  initial : @resources.NodePreparationAdmission[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  policy : @client_local_host.ClientLocalResourcePolicy,
) -> Result[
  @client_local_host.ClientHostInitializationPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  @client_local_host.ClientHostInitializationIssue,
] {
  @client_local_host.begin_host_initialization_preparation(
    initial, input, policy,
  )
}

///|
#export_name("clientProgramCloseHostInitializationPreparation")
pub fn client_program_close_host_initialization_preparation(
  original : @client_local_host.ClientHostInitializationPreparation[
    ClientLocalPreparationInputOriginal,
  ],
) -> Result[Unit, @client_local_host.ClientHostInitializationIssue] {
  @client_local_host.close_host_initialization_preparation(original)
}

///|
pub fn client_program_prepare_request_computation_check(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
  supplied : @decode.Cursor?,
  evidence : Array[@context.StageCapacityInput],
  program_limits : @publication_host.ClientProgramPreparationLimits,
  effect_limits : @publication_host.ClientEffectComputationLimits,
  source_catalog : @program_check.PreparedSourceCatalog?,
  source_preparation : @stage_parameters.Source?,
) -> Result[
  @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.prepare_request_computation_check_preparation(
    parent,
    input,
    environment,
    supplied,
    evidence,
    program_limits,
    effect_limits,
    source_catalog~,
    source_preparation~,
  )
}

///|
/// No raw Prepared leaves this terminal bridge. The same parent retains the
/// compiled body until its actual installed Plan and body borrow are complete.
#export_name("clientProgramFinishRequestComputation")
pub fn client_program_finish_request_computation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
) -> ClientNodeReply[String, @client_local_host.ClientRequestTerminalIssue] {
  let kind = @client_local_host.finish_request_checked_computation(
    parent, input, environment, publication,
  ) catch {
    issue => return ClientNodeReply(Err(issue))
  }
  let spelling = match kind {
    @client_local_host.Pure => "effect_free"
    @client_local_host.Effect => "effectful"
  }
  ClientNodeReply(Ok(spelling))
}

///|
/// The checked Request original, not a new raw or no-plan preparation. The
/// existing installed contracts/factory construct the selected module once.
pub suberror ClientRequestProgramModuleBridgeIssue {
  Manifests(@publication_host.ClientCompilationManifestIssue)
  Preparation(@client_local_host.ClientRequestProgramPlanIssue)
  Provider(@model.ModelProviderAdmissionIssue)
}

///|
/// Normalize the SAME compiled Request before any Plan borrow. The existing
/// Core continuation owns admission, retained audit/journal and failed work.
#export_name("clientProgramPrepareRequestProgramNormalization")
pub fn client_program_prepare_request_program_normalization(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> ClientNodeReply[
  @publication_host.ClientLocalNormalization,
  @client_local_host.ClientRequestNormalizationIssue,
] {
  let result = Ok(
    @client_local_host.prepare_request_program_normalization(parent, input),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
/// The SAME Request funds and retains original annotations before any Plan
/// borrow. The returned proof is DATA, not another admission or evidence issuer.
#export_name("clientProgramPrepareRequestProgramAuthoringContext")
pub fn client_program_prepare_request_program_authoring_context(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> ClientNodeReply[
  @publication_host.ClientAuthoringContextPreparation,
  @client_local_host.ClientRequestAuthoringIssue,
] {
  let result = Ok(
    @client_local_host.prepare_request_program_authoring_context(parent, input),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
/// The actual normalization Result has its own nominal error type. Do not pass
/// it to a module/terminal projector or inspect its generated JS representation.
#export_name("clientProgramRequestProgramNormalizationIssueCode")
pub fn client_program_request_program_normalization_issue_code(
  result : Result[
    @publication_host.ClientLocalNormalization,
    @client_local_host.ClientRequestNormalizationIssue,
  ],
) -> String? {
  @client_local_host.request_program_normalization_issue_code(result)
}

///|
/// Read the SAME authoring Result through its Common-owned phase projection.
#export_name("clientProgramRequestProgramAuthoringContextIssueCode")
pub fn client_program_request_program_authoring_context_issue_code(
  result : Result[
    @publication_host.ClientAuthoringContextPreparation,
    @client_local_host.ClientRequestAuthoringIssue,
  ],
) -> String? {
  @client_local_host.request_program_authoring_context_issue_code(result)
}

///|
/// Read the SAME already-issued evidence; preserve original identity and the
/// caller's complete publication bounds without a wire reparse or reissue.
#export_name("clientProgramPreparedAuthoringContextEvidence")
pub fn client_program_prepared_authoring_context_evidence(
  prepared : @publication_host.PreparedClientProgram,
  original : @publication_host.ClientAuthoringContextPreparation,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.RunEvidenceValue,
  @publication_host.ClientAuthoringContextIssue,
] {
  @publication_host.prepared_client_authoring_context_evidence(
    prepared, original, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
/// Read only the original already-issued journal and preserve the caller's
/// publication bounds. Missing/foreign evidence never issues another journal.
#export_name("clientProgramPreparedLocalNormalizationEvidence")
pub fn client_program_prepared_local_normalization_evidence(
  prepared : @publication_host.PreparedClientProgram,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.RunEvidenceValue,
  @publication_host.ClientLocalNormalizationIssue,
] {
  guard @publication_host.prepared_client_local_normalization_original(prepared)
    is Some(original) else {
    return Err(ForeignPreparation)
  }
  let result = @publication_host.prepared_client_local_normalization_evidence(
    prepared, original,
  )
  match result {
    Err(_) => result
    Ok(evidence) =>
      if @publication.run_evidence_value_fits(
          evidence, max_wire_bytes, max_nodes, max_depth,
        ) {
        result
      } else {
        Err(Evidence(RunEvidenceInvalidWire))
      }
  }
}

///|
/// Same Request artifact before module construction; existing original-sum
/// Run issuers consume it without a second compiler or a mode classifier.
#export_name("clientProgramPrepareRequestProgramCompilation")
pub fn client_program_prepare_request_program_compilation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
) -> ClientNodeReply[
  @publication_host.ClientRunCompilation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let compilation_limits = @client_local_host.request_program_compilation_limits(
    parent, input,
  ) catch {
    issue => return ClientNodeReply(Err(Preparation(issue)))
  }
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let compilation = @client_local_host.prepare_request_program_compilation(
    parent,
    input,
    contracts,
    manifests~,
    compilation_limits~,
    retained_output~,
    provider_factory=installed_client_family_providers,
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(compilation))
}

///|
#export_name("clientProgramReserveRequestQueryTimeInvocation")
pub fn client_program_reserve_request_query_time_invocation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  compilation : @publication_host.ClientRunCompilation,
) -> ClientNodeReply[Unit, ClientRequestProgramModuleBridgeIssue] {
  let result = Ok(
    @client_local_host.reserve_request_query_time_invocation(
      parent, input, compilation,
    ),
  ) catch {
    issue => Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue))
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareRequestProgramModuleBody")
pub fn client_program_prepare_request_program_module_body(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  retained_output : Bool,
  invocation : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
    @publication_host.ClientCompiledRun,
    @publication.PublicationContract,
  )?,
  source_free_max_work : Int32?,
) -> ClientNodeReply[Unit, ClientRequestProgramModuleBridgeIssue] {
  let compilation_limits = @client_local_host.request_program_compilation_limits(
    parent, input,
  ) catch {
    issue => return ClientNodeReply(Err(Preparation(issue)))
  }
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  @client_local_host.prepare_request_program_module_body(
    parent,
    input,
    contracts,
    manifests~,
    compilation_limits~,
    retained_output~,
    provider_factory=installed_client_family_providers,
    invocation~,
    source_free_max_work~,
    runtime_compilation_limits=Some(compilation_limits),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(()))
}

///|
/// Read only the original installed or compiler sequence refusal.
/// Foreign/current/cleanup and all unclassified failures remain uncertain;
/// no input is checked again.
#export_name("clientProgramRequestProgramModuleIssueCode")
pub fn client_program_request_program_module_issue_code(
  result : Result[Unit, ClientRequestProgramModuleBridgeIssue],
) -> String? {
  match result {
    Err(Preparation(CapacityExceeded(_))) =>
      Some("source_free_capacity_exceeded")
    Err(Preparation(Installed(MetadataCapacityUnavailable))) =>
      Some("source_free_metadata_capacity_unavailable")
    Err(Preparation(Installed(Sequence(ValuesFailure(_, ValuesLimit)))))
    | Err(
      Preparation(
        Construction(
          Graph(
            Fragment(AoA(Pipeline(Sequence(ValuesFailure(_, ValuesLimit))))),
          ),
        ),
      ),
    ) => Some("values_profile_unsupported")
    // The original error owner projects only its exact sequence-budget cause.
    // No caller reconstructs this read-only error or treats a current/foreign
    // or general construction failure as a known input refusal.
    Err(Preparation(issue)) => {
      let original = @client_local_host.request_program_plan_work_refusal_code(
        issue,
      )
      match original {
        Some(_) => original
        None =>
          if @client_local_host.request_program_plan_issue_is_sequence_limit(
              issue,
            ) {
            Some("check_compile_limit")
          } else {
            None
          }
      }
    }
    _ => None
  }
}

///|
/// Diagnostic DATA from this exact typed module refusal, never an allowance.
#export_name("clientProgramRequestProgramModuleCapacityRefusal")
pub fn client_program_request_program_module_capacity_refusal(
  result : Result[Unit, ClientRequestProgramModuleBridgeIssue],
) -> (String, String, Int64, Int64, Int64, Int64)? {
  match result {
    Err(Preparation(CapacityExceeded(value))) =>
      Some(
        (
          value.phase,
          value.dimension,
          value.required_retention,
          value.required_execution,
          value.available_retention,
          value.available_execution,
        ),
      )
    _ => None
  }
}

///|
#export_name("clientProgramBorrowRequestProgramPreparation")
pub fn client_program_borrow_request_program_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.borrow_request_program_preparation(parent)
}

///|
#export_name("clientProgramAdoptRequestProgramPreparation")
pub fn client_program_adopt_request_program_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_program_managed_run(parent, request)
}

///|
#export_name("clientProgramPrepareRequestSubmittedIntent")
pub fn client_program_prepare_request_submitted_intent(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  captured : NativeJsonValue,
) -> Result[String, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.prepare_request_submitted_intent(
    parent, input, captured, native_json_reader,
  )
}

///|
#export_name("clientProgramRetainRequestSubmittedIntent")
pub fn client_program_retain_request_submitted_intent(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  intent : @publication_host.ClientSubmittedIntent,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.retain_request_submitted_intent(parent, input, intent)
}

///|
#export_name("clientProgramFinishRequestSubmittedIntent")
pub fn client_program_finish_request_submitted_intent(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.finish_request_submitted_intent(parent, input)
}

///|
#export_name("clientProgramReserveRequestRetainedProgramMaterial")
pub fn client_program_reserve_request_retained_program_material(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  wire : String,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_retained_program_material(
    parent, input, wire,
  )
}

///|
#export_name("clientProgramRequestSubmittedIntentOriginal")
pub fn client_program_request_submitted_intent_original(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> @publication_host.ClientSubmittedIntent? {
  @client_local_host.request_submitted_intent_original(parent, input)
}

///|
#export_name("clientProgramBorrowRequestProgramPlanInput")
pub fn client_program_borrow_request_program_plan_input(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.borrow_request_program_plan_input(parent, input)
}

///|
/// The Host supplies the complete original capture inventory on the same
/// Request before this constructor. These immutable bounds grant no backing,
/// read permission or physical-child retirement acknowledgement.
pub fn client_program_installed_managed_capture_plan_prepare(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  captures : Array[@client_local_host.ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledManagedCapturePlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_managed_capture_plan(
    prepared,
    request,
    captures,
    transport_bytes,
    transport_execution_bytes,
    contracts,
    values_body,
    fragment_body,
    ordered_body,
    retained_output~,
    provider_factory=installed_client_family_providers,
    query_time~,
    runtime_admission=true,
  )
}

///|
#export_name("clientProgramAdoptRequestCapturePreparation")
pub fn client_program_adopt_request_capture_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_capture_managed_run(parent, request)
}

///|
#export_name("clientProgramBorrowRequestEffectPlanInput")
pub fn client_program_borrow_request_effect_plan_input(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  static_models : Bool,
) -> Result[
  @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.borrow_request_effect_plan_input(
    parent,
    input,
    static_models~,
  )
}

///|
#export_name("clientProgramReserveRequestEffectOriginalMaterial")
pub fn client_program_reserve_request_effect_original_material(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  prepared : @publication_host.PreparedClientEffectComputation,
  count : Int32,
  wire_at : (Int32) -> String,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.reserve_request_effect_original_material(
    parent, input, prepared, count, wire_at,
  )
}

///|
#export_name("clientProgramCompleteRequestEffectPreparation")
pub fn client_program_complete_request_effect_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.complete_request_effect_preparation(parent, input, plan)
}

///|
#export_name("clientProgramAdoptRequestEffectPreparation")
pub fn client_program_adopt_request_effect_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_effect_managed_run(parent, request)
}

///|
#export_name("clientProgramEffectPreparationInputRead")
pub fn client_program_effect_preparation_input_read(
  original : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
) -> @publication_host.PreparedClientEffectComputation? {
  @resources.preparation_body_borrow_value(original)
}

///|
#export_name("clientProgramEffectPreparationInputReturn")
pub fn client_program_effect_preparation_input_return(
  original : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
) -> Result[Bool, @resources.PreparationCapacityIssue] {
  @resources.return_preparation_body_borrow(original)
}

///|
#export_name("clientProgramEffectPreparationInputSibling")
pub fn client_program_effect_preparation_input_sibling(
  original : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
) -> Result[
  @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
  @resources.PreparationCapacityIssue,
] {
  @resources.borrow_preparation_body_sibling(original)
}

///|
#export_name("clientProgramEffectPreparationInputRetirementStarted")
pub fn client_program_effect_preparation_input_retirement_started(
  original : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
) -> Bool {
  @resources.preparation_body_retirement_started(original)
}

///|
#export_name("clientProgramPrepareRequestNativeComputation")
pub fn client_program_prepare_request_native_computation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  captured : NativeJsonValue,
  parameters : NativeJsonValue,
  environment : @program_check.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  values_max_rows : Int32?,
) -> ClientNodeReply[Unit, @client_local_host.ClientRequestTerminalIssue] {
  let selected = @client_local_host.request_default_program_preparation_limits(
    parent, input,
  ) catch {
    issue => return ClientNodeReply(Err(issue))
  }
  let result = Ok(
    @client_local_host.prepare_request_native_computation_check(
      parent,
      input,
      captured,
      native_json_reader,
      environment,
      publication,
      [],
      { ..selected, values_max_rows, },
      @publication_host.client_standard_effect_computation_limits(),
      supplied=if native_json_parameter_is_absent(parameters) {
        None
      } else {
        Some(parameters)
      },
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramRequestParametersOriginal")
pub fn client_program_request_parameters_original(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[@decode.Cursor?, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.request_preparation_parameters_original(parent, input)
}

///|
/// SAME original Request accounting, including its adopted body continuation.
#export_name("clientProgramRequestPreparationAccounting")
pub fn client_program_request_preparation_accounting(
  owner : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
) -> (Int64, Int64, Int64, Int64, Int64, Int64) {
  @client_local_host.request_preparation_accounting(owner)
}

///|
/// SAME SDK native Source/Parameters, original Request and installed context.
/// Fixed own-DATA extraction observes no application getter or source I/O.
#export_name("clientProgramPrepareRequestSourceComputation")
pub fn client_program_prepare_request_source_computation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  captured : NativeJsonValue,
  parameters : NativeJsonValue,
  environment : @program_check.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  values_max_rows : Int32?,
) -> ClientNodeReply[Unit, @client_local_host.ClientRequestTerminalIssue] {
  let result = Ok(
    @client_local_host.prepare_request_default_source_computation_check(
      parent,
      input,
      captured,
      native_json_reader,
      environment,
      publication,
      [],
      values_max_rows,
      @publication_host.client_standard_effect_computation_limits(),
      supplied=if native_json_parameter_is_absent(parameters) {
        None
      } else {
        Some(parameters)
      },
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
// SAME original Request after semantic check, before compiler/Plan selection.
#export_name("clientProgramPrepareRequestPolicySubjects")
pub fn client_program_prepare_request_policy_subjects(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
) -> ClientNodeReply[Int32, @client_local_host.ClientRequestTerminalIssue] {
  let result = Ok(
    @client_local_host.prepare_request_computation_policy_subjects(
      parent,
      input,
      environment,
      client_request_value_policy_limits(),
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramReadRequestPolicySubject")
pub fn client_program_read_request_policy_subject(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
  index : Int32,
) -> ClientNodeReply[String, @client_local_host.ClientRequestTerminalIssue] {
  let result = Ok(
    @client_local_host.request_computation_policy_subject(
      parent, input, environment, index,
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
// Invoke once per original descriptor, including an explicit verifier decline.
#export_name("clientProgramBindRequestPolicySubject")
pub fn client_program_bind_request_policy_subject(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
  index : Int32,
  policy_cid : String?,
) -> ClientNodeReply[Unit, @client_local_host.ClientRequestTerminalIssue] {
  let result = Ok(
    @client_local_host.bind_request_computation_policy_subject(
      parent, input, environment, index, policy_cid,
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
// Finish work and supplement this SAME child; no selected Environment escapes.
#export_name("clientProgramFinishRequestPolicySubjects")
pub fn client_program_finish_request_policy_subjects(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  environment : @program_check.CheckEnvironment,
) -> ClientNodeReply[Unit, @client_local_host.ClientRequestTerminalIssue] {
  let result = Ok(
    @client_local_host.finish_request_computation_policy_subjects(
      parent, input, environment,
    ),
  ) catch {
    issue => Err(issue)
  }
  ClientNodeReply(result)
}

///|
#export_name("clientProgramPrepareRequestEffectModelReadScope")
pub fn client_program_prepare_request_effect_model_read_scope(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[
  @publication_host.ClientModelReadScope,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_effect_model_read_scope(
    parent, input, plan,
  )
}

///|
#export_name("clientProgramPrepareRequestEffectModelReadScopeWithQuantities")
pub fn client_program_prepare_request_effect_model_read_scope_with_quantities(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
) -> Result[
  @publication_host.ClientModelReadScope,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_effect_model_read_scope(
    parent,
    input,
    plan,
    quantity_limits=Some({ tokens, cost_units, duration_ms, }),
  )
}

///|
#export_name("clientProgramAdoptRequestEffectModelPreparation")
pub fn client_program_adopt_request_effect_model_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
  scope : @publication_host.ClientModelReadScope,
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_effect_model_managed_run(
    parent, request, scope,
  )
}

///|
#export_name("clientProgramBorrowRequestContentPlanInput")
pub fn client_program_borrow_request_content_plan_input(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  @client_local_host.ClientRequestPreparationIssue,
] {
  @client_local_host.borrow_request_content_plan_input(parent, input)
}

///|
#export_name("clientProgramCompleteRequestContentPreparation")
pub fn client_program_complete_request_content_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  selected : @client_local_host.ClientInstalledManagedKeyedPreparation,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.complete_request_content_preparation(
    parent, input, request, selected,
  )
}

///|
#export_name("clientProgramCompleteRequestSerializationPreparation")
pub fn client_program_complete_request_serialization_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  selected : @client_local_host.ClientInstalledManagedSerializationPreparation,
) -> Result[Unit, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.complete_request_serialization_preparation(
    parent, input, selected,
  )
}

///|
/// The original Request owns measurement, Graph construction and later compilation.
#export_name("clientProgramPrepareRequestSerializationGraph")
pub fn client_program_prepare_request_serialization_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  task : Int32,
  step : Int32,
  policy_cid : String,
  policy_wire : String,
  max_rows : Int32,
  max_bytes : Int32,
  include_results : Bool,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientSerializationPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let graph = @client_local_host.prepare_request_serialization_graph(
    parent,
    input,
    task,
    step,
    policy_cid,
    policy_wire,
    max_rows,
    max_bytes,
    include_results,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(graph))
}

///|
#export_name("clientProgramPrepareRequestAcquiredSerializationGraph")
pub fn client_program_prepare_request_acquired_serialization_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  include_results : Bool,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientSerializationPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let graph = @client_local_host.prepare_request_acquired_serialization_graph(
    parent,
    input,
    task,
    step,
    max_rows,
    max_bytes,
    include_results,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(graph))
}

///|
#export_name("clientProgramPrepareRequestSerializationCompilation")
pub fn client_program_prepare_request_serialization_compilation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  component : @publication_host.ClientSerializationPlanGraph,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientTaskCompilation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let compilation = @client_local_host.prepare_request_serialization_compilation(
    parent,
    input,
    component,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(compilation))
}

///|
#export_name("clientProgramPrepareRequestKeyedSerializationCompilation")
pub fn client_program_prepare_request_keyed_serialization_compilation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  selected : @client_local_host.ClientInstalledManagedKeyedPreparation,
  component : @publication_host.ClientSerializationPlanGraph,
) -> ClientNodeReply[
  @publication_host.ClientTaskCompilation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let compilation = @client_local_host.prepare_request_keyed_serialization_compilation(
    parent,
    input,
    selected,
    component,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(compilation))
}

///|
#export_name("clientProgramAdoptRequestContentPreparation")
pub fn client_program_adopt_request_content_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_content_managed_run(parent, request)
}

///|
pub fn client_program_installed_managed_keyed_content_prepare(
  prepared : @publication_host.PreparedClientProgram,
  direct : @client_local_host.ClientInstalledCaptureCapacity,
  keyed : @publication_host.ClientKeyedAcquisition,
  declaration : @client_row_source_host.RowDeclaration,
  max_page_bytes : Int32,
  max_text_bytes : Int32,
  row_work : Int32,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  max_bytes : Int32,
  max_work : Int32,
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  task : Int32,
  step : Int32,
  prefix_retained_bytes : Int64,
  prefix_execution_bytes : Int64,
) -> Result[
  @client_local_host.ClientInstalledManagedKeyedPreparation,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_managed_keyed_content(
    prepared,
    direct,
    keyed,
    declaration,
    @client_local_host.installed_keyed_row_limits(
      max_page_bytes, max_text_bytes, row_work,
    ),
    transport_bytes,
    transport_execution_bytes,
    max_bytes,
    max_work,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task,
    step,
    prefix_retained_bytes,
    prefix_execution_bytes,
  )
}

///|
// The SAME Effect Model occurrence owns this intermediate Content component.
#export_name("clientProgramPrepareRequestModelSerializationGraph")
pub fn client_program_prepare_request_model_serialization_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  task : Int32,
  step : Int32,
  policy_cid : String,
  policy_wire : String,
  max_rows : Int32,
  max_bytes : Int32,
  include_results : Bool,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientSerializationPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let graph = @client_local_host.prepare_request_serialization_graph(
    parent,
    input,
    task,
    step,
    policy_cid,
    policy_wire,
    max_rows,
    max_bytes,
    include_results,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
    model_occurrence=Some(occurrence),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(graph))
}

///|
// The SAME Effect Model occurrence owns this intermediate Content component.
#export_name("clientProgramPrepareRequestModelAcquiredSerializationGraph")
pub fn client_program_prepare_request_model_acquired_serialization_graph(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  occurrence : @publication_host.ClientInferOccurrence,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  include_results : Bool,
  contracts : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientSerializationPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let graph = @client_local_host.prepare_request_acquired_serialization_graph(
    parent,
    input,
    task,
    step,
    max_rows,
    max_bytes,
    include_results,
    contracts,
    manifests~,
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
    model_occurrence=Some(occurrence),
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestProgramModuleBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(graph))
}

///|
pub fn client_program_prepare_request_models_read_scopes(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledManagedModelPlan,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_models_read_scopes(parent, input, plan)
}

///|
pub fn client_program_prepare_request_models_read_scopes_with_planned_quantities(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledManagedModelPlan,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_models_read_scopes(
    parent,
    input,
    plan,
    require_planned_quantities=true,
  )
}

///|
pub fn client_program_prepare_request_models_read_scopes_with_quantities(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledManagedModelPlan,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_models_read_scopes(
    parent,
    input,
    plan,
    quantity_limits=Some({ tokens, cost_units, duration_ms, }),
  )
}

///|
pub fn client_program_adopt_request_models_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
  scopes : Array[@publication_host.ClientModelReadScope],
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard scopes.get(0) is Some(first) else { return Err(ForeignOriginal) }
  @client_local_host.begin_request_model_managed_run(
    parent,
    request,
    first,
    scopes=Some(scopes),
  )
}

///|
fn prepare_request_model_recovery_scopes_original(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
  model_retained_bytes : Array[Int64],
  model_execution_bytes : Array[Int64],
  read_retained_bytes : Array[Int64],
  read_execution_bytes : Array[Int64],
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
  quantities : @resources.QuantityAmounts?,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let count = graphs.length()
  guard count > 0 &&
    selected.length() == count &&
    model_retained_bytes.length() == count &&
    model_execution_bytes.length() == count &&
    read_retained_bytes.length() == count &&
    read_execution_bytes.length() == count else {
    return Err(ForeignOriginal)
  }
  let mut total : @resources.LedgerLimits = {
    planning_work: 0,
    attempts: 0,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: 0L,
    execution_bytes: 0L,
  }
  for index in 0..<count {
    let bounds = selected[index]
    guard model_retained_bytes[index] >= bounds.model.ledger.retained_bytes &&
      model_execution_bytes[index] >= bounds.model.ledger.execution_bytes &&
      max_reservations >= bounds.input.rows.operation_entries &&
      max_holdings >= bounds.input.rows.retained_entries &&
      max_delegations >= bounds.input.rows.metadata_entries &&
      @resources.add_ledger_limits(total, {
        ..bounds.model.ledger,
        retained_bytes: model_retained_bytes[index],
        execution_bytes: model_execution_bytes[index],
      })
      is Some(next) else {
      return Err(InsufficientCapacity)
    }
    total = next
  }
  @client_local_host.prepare_request_model_recovery_read_scopes(
    parent,
    input,
    request,
    definition,
    prepared,
    compiled,
    graphs,
    total,
    read_retained_bytes,
    read_execution_bytes,
    max_reservations,
    max_holdings,
    max_delegations,
    quantity_limits=quantities,
  )
}

///|
pub fn client_program_prepare_request_model_recovery_read_scopes(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
  model_retained_bytes : Array[Int64],
  model_execution_bytes : Array[Int64],
  read_retained_bytes : Array[Int64],
  read_execution_bytes : Array[Int64],
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  prepare_request_model_recovery_scopes_original(
    parent,
    input,
    request,
    definition,
    prepared,
    compiled,
    graphs,
    selected,
    model_retained_bytes,
    model_execution_bytes,
    read_retained_bytes,
    read_execution_bytes,
    max_reservations,
    max_holdings,
    max_delegations,
    None,
  )
}

///|
pub fn client_program_prepare_request_model_recovery_read_scopes_with_quantities(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  graphs : Array[@publication_host.ClientInferPlanGraph],
  selected : Array[@infer_host.Limits],
  model_retained_bytes : Array[Int64],
  model_execution_bytes : Array[Int64],
  read_retained_bytes : Array[Int64],
  read_execution_bytes : Array[Int64],
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  prepare_request_model_recovery_scopes_original(
    parent,
    input,
    request,
    definition,
    prepared,
    compiled,
    graphs,
    selected,
    model_retained_bytes,
    model_execution_bytes,
    read_retained_bytes,
    read_execution_bytes,
    max_reservations,
    max_holdings,
    max_delegations,
    Some({ tokens, cost_units, duration_ms, }),
  )
}

///|
#export_name("clientProgramRequestModelRecoveryLedger")
pub fn client_program_request_model_recovery_ledger(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[@resources.Ledger, @client_local_host.ClientRequestPreparationIssue] {
  @client_local_host.request_model_recovery_ledger(
    parent, input, request, definition,
  )
}

///|
/// Open the existing Local driver on this recovery Request's original Ledger.
/// Captures/providers retain their old current and cleanup responsibilities.
pub fn client_program_open_request_model_recovery_host(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  sources : Array[@query.CapturedInputSource],
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  providers : Array[@local.ManagedProvider],
) -> Result[
  @builtin.ConfiguredComputeHost[@strategy.RunIssue]?,
  @client_local_host.ClientRequestPreparationIssue,
] {
  let program = @publication_host.prepared_client_identity(prepared)
  guard sources.length() <= 2 &&
    sources.length() ==
    @publication_host.prepared_client_acquisition_count(prepared) &&
    program.program_definition_cid ==
    @publication_host.client_request_program_cid(request) &&
    program.parameter_values_cid ==
    @publication_host.client_request_parameters_cid(request) else {
    return Err(ForeignOriginal)
  }
  let ledger = match
    @client_local_host.request_model_recovery_ledger(
      parent, input, request, definition,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let provider_factory = capacity => {
    let families = installed_client_family_providers(capacity)
    for provider in providers {
      families.push(provider)
    }
    families
  }
  // A single restored Source is not a two-capture prefix. Keep its original
  // Request ledger and providers through the existing single-capture owner.
  if sources.length() == 1 {
    return Ok(
      @client_local_host.open_captured_local_retained_host_on_ledger(
        prepared,
        sources[0],
        ledger,
        contracts,
        values,
        fragment,
        ordered,
        provider_factory~,
      ),
    )
  }
  let captures = []
  for index in 0..<sources.length() {
    captures.push((index, sources[index]))
  }
  Ok(
    @client_local_host.open_multi_captured_local_retained_host(
      prepared,
      captures,
      ledger,
      contracts,
      values,
      fragment,
      ordered,
      provider_factory~,
    ),
  )
}

///|
#export_name("clientProgramRequestModelRecoveryUsageIsolated")
pub fn client_program_request_model_recovery_usage_isolated(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  captured : @strategy.CapturedDAG,
) -> Bool {
  @client_local_host.request_model_recovery_usage_isolated(
    parent, input, request, definition, captured,
  )
}

///|
pub fn client_program_request_model_recovery_source_coordinates(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
) -> Result[
  Array[Array[Int32]],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let selected = match
    @client_local_host.request_model_recovery_direct_occurrences(
      parent, input, request, definition, prepared,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let coordinates = []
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
#export_name("clientProgramReserveInstalledEffectCaptureDecoded")
pub fn client_program_reserve_installed_effect_capture_decoded(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
  wire : String,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.reserve_installed_effect_capture_decoded(original, wire)
}

///|
#export_name("clientProgramCompleteInstalledEffectCaptureRecovery")
pub fn client_program_complete_installed_effect_capture_recovery(
  original : @client_local_host.ClientInstalledEffectCaptureRecovery,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_capture_recovery(original)
}

///|
pub fn client_program_prepare_request_effect_models_read_scopes(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_effect_models_read_scopes(
    parent, input, plan,
  )
}

///|
pub fn client_program_prepare_request_effect_models_read_scopes_with_quantities(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_request_effect_models_read_scopes(
    parent,
    input,
    plan,
    quantity_limits=Some({ tokens, cost_units, duration_ms, }),
  )
}

///|
pub fn client_program_adopt_request_effect_models_preparation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
  scopes : Array[@publication_host.ClientModelReadScope],
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard scopes.get(0) is Some(scope) else {
    return Err(@client_local_host.ForeignOriginal)
  }
  @client_local_host.begin_request_effect_model_managed_run(
    parent,
    request,
    scope,
    scopes=Some(scopes),
  )
}

///|
pub fn client_program_installed_effect_models_demand_prepare(
  originals : Array[@client_local_host.ClientInstalledEffectModelDemand],
) -> Result[
  @client_local_host.ClientInstalledEffectModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_effect_models_demand(originals)
}

///|
/// Optional metadata on the SAME working Request, before body completion.
#export_name("clientProgramPrepareRequestOriginalExplanation")
pub fn client_program_prepare_request_original_explanation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  debug_entry_installed : Bool,
) -> Result[
  @client_local_host.ClientRequestOriginalExplanation[
    ClientLocalPreparationInputOriginal,
  ]?,
  @client_local_host.ClientOriginalExplanationCaptureIssue,
] {
  @client_local_host.prepare_request_original_explanation(
    parent,
    input,
    max_bytes,
    max_nodes,
    max_depth,
    debug_entry_installed~,
  )
}

///|
pub suberror ClientRequestStaticPlanBridgeIssue {
  Manifests(@publication_host.ClientCompilationManifestIssue)
  Preparation(@client_local_host.ClientRequestTerminalIssue)
}

///|
/// The already-finished original Request, before any Effect body borrow.
pub fn client_program_read_request_checked_static_plan(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  infers : Array[@publication_host.ClientInferPlanGraph],
  inspect_installed : Bool,
) -> ClientNodeReply[String, ClientRequestStaticPlanBridgeIssue] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let wire = @client_local_host.request_prepared_static_plan_view(
    parent,
    input,
    manifests,
    max_bytes,
    max_nodes,
    max_depth,
    infers~,
    inspect_installed~,
  ) catch {
    issue =>
      return ClientNodeReply(
        Err(ClientRequestStaticPlanBridgeIssue::Preparation(issue)),
      )
  }
  ClientNodeReply(Ok(wire))
}

///|
/// Only the original terminal verdict is a classified request refusal.
/// Manifest/current/capacity failures remain unclassified original failures.
#export_name("clientProgramRequestCheckedStaticPlanIssueCode")
pub fn client_program_request_checked_static_plan_issue_code(
  result : Result[String, ClientRequestStaticPlanBridgeIssue],
) -> String? {
  match result {
    Err(Preparation(issue)) =>
      client_program_request_preparation_issue_code(Err(issue))
    _ => None
  }
}

///|
pub suberror ClientRequestStaticExplanationBridgeIssue {
  Manifests(@publication_host.ClientCompilationManifestIssue)
  Projection(@client_local_host.ClientRequestStaticContextIssue)
}

///|
/// Borrow this loaded compiler's manifests and forward the same prepared
/// Request and installed Model graphs. Disclosure stays with the Host.
pub fn client_program_read_request_checked_static_effect_explanation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
  infers : Array[@publication_host.ClientInferPlanGraph],
  debug_entry_installed : Bool,
) -> ClientNodeReply[
  @client_local_host.ClientRequestStaticEffectExplanation,
  ClientRequestStaticExplanationBridgeIssue,
] {
  let manifests = match client_generated_compilation_manifests() {
    Ok(value) => value
    Err(issue) => return ClientNodeReply(Err(Manifests(issue)))
  }
  let result = @client_local_host.request_prepared_static_explanation(
    parent,
    input,
    manifests,
    max_bytes,
    max_nodes,
    max_depth,
    max_work,
    infers,
    debug_entry_installed~,
  ).map_err(issue => {
    ClientRequestStaticExplanationBridgeIssue::Projection(issue)
  })
  ClientNodeReply(result)
}

///|
#export_name("clientProgramStaticEffectExplanationPlanWire")
pub fn client_program_static_effect_explanation_plan_wire(
  original : @client_local_host.ClientRequestStaticEffectExplanation,
) -> String {
  original.plan
}

///|
#export_name("clientProgramStaticEffectExplanationFactsWire")
pub fn client_program_static_effect_explanation_facts_wire(
  original : @client_local_host.ClientRequestStaticEffectExplanation,
) -> String {
  original.facts
}

///|
#export_name("clientProgramStaticEffectExplanationContextWire")
pub fn client_program_static_effect_explanation_context_wire(
  original : @client_local_host.ClientRequestStaticEffectExplanation,
) -> String {
  original.context
}

///|
#export_name("clientProgramTryCaptureEffectRunExplanation")
pub fn client_program_try_capture_effect_run_explanation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  allowed : @publication_host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  work : Int32,
) -> Result[
  @client_local_host.ClientRequestEffectRunExplanation[
    ClientLocalPreparationInputOriginal,
  ]?,
  @client_local_host.ClientRequestStaticContextIssue,
] {
  @client_local_host.try_capture_request_effect_run_explanation(
    parent, input, allowed, definition, bytes, nodes, depth, work,
  )
}

///|
pub fn client_program_effect_run_explanation_wires(
  original : @client_local_host.ClientRequestEffectRunExplanation[
    ClientLocalPreparationInputOriginal,
  ],
  definition : @publication.PublicationContract,
) -> Result[Array[String], @client_local_host.ClientRequestStaticContextIssue] {
  @client_local_host.original_effect_run_explanation_facets(
    original, definition,
  ).map(value => {
    [
      value.compiled_plan,
      value.plan,
      value.facts,
      value.context,
      value.invocation_template,
    ]
  })
}

///|
#export_name("clientProgramDiscardEffectRunExplanation")
pub fn client_program_discard_effect_run_explanation(
  original : @client_local_host.ClientRequestEffectRunExplanation[
    ClientLocalPreparationInputOriginal,
  ],
  definition : @publication.PublicationContract,
  reclaim : Bool,
) -> Result[Unit, @client_local_host.ClientRequestStaticContextIssue] {
  @client_local_host.discard_original_effect_run_explanation(
    original,
    definition,
    reclaim~,
  )
}

///|
#export_name("clientProgramRequestOriginalStaticPlanWire")
pub fn client_program_request_original_static_plan_wire(
  original : @client_local_host.ClientRequestOriginalExplanation[
    ClientLocalPreparationInputOriginal,
  ],
  inspect_installed : Bool,
) -> Result[String, @client_local_host.ClientOriginalExplanationCaptureIssue] {
  @client_local_host.request_original_static_plan_wire(
    original,
    inspect_installed~,
  )
}

///|
#export_name("clientProgramAdoptRequestProgramWithExplanation")
pub fn client_program_adopt_request_program_with_explanation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  request : @publication_host.ClientRequestIdentity,
  original : @client_local_host.ClientRequestOriginalExplanation[
    ClientLocalPreparationInputOriginal,
  ],
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_request_program_managed_run_with_explanation(
    parent, request, original,
  )
}

///|
#export_name("clientProgramCaptureRequestOriginalExplanation")
pub fn client_program_capture_request_original_explanation(
  original : @client_local_host.ClientRequestOriginalExplanation[
    ClientLocalPreparationInputOriginal,
  ],
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[
  @client_local_host.ClientOriginalExplanationCapture,
  @client_local_host.ClientOriginalExplanationCaptureIssue,
] {
  @client_local_host.capture_request_original_explanation(
    original, compiled, definition,
  )
}

///|
/// Borrow typed outputs; JavaScript never inspects an opaque tuple layout.
#export_name("clientProgramOriginalExplanationPlanWire")
pub fn client_program_original_explanation_plan_wire(
  original : @client_local_host.ClientOriginalExplanationCapture,
) -> Result[String, @client_local_host.ClientOriginalExplanationCaptureIssue] {
  @client_local_host.installed_original_explanation_capture_wires(original).map(value => {
      value.0
    },
  )
}

///|
#export_name("clientProgramOriginalExplanationFactsWire")
pub fn client_program_original_explanation_facts_wire(
  original : @client_local_host.ClientOriginalExplanationCapture,
) -> Result[String, @client_local_host.ClientOriginalExplanationCaptureIssue] {
  @client_local_host.installed_original_explanation_capture_wires(original).map(value => {
      value.1
    },
  )
}

///|
#export_name("clientProgramReturnRequestOriginalExplanation")
pub fn client_program_return_request_original_explanation(
  original : @client_local_host.ClientRequestOriginalExplanation[
    ClientLocalPreparationInputOriginal,
  ],
) -> Result[Bool, @resources.PreparationCapacityIssue] {
  @client_local_host.return_request_original_explanation(original)
}

///|
#export_name("clientProgramReturnOriginalExplanationCapture")
pub fn client_program_return_original_explanation_capture(
  original : @client_local_host.ClientOriginalExplanationCapture,
) -> Result[Bool, @resources.PreparationCapacityIssue] {
  @client_local_host.return_installed_original_explanation_capture(original)
}

///|
#export_name("clientProgramAcknowledgeOriginalExplanationCapture")
pub fn client_program_acknowledge_original_explanation_capture(
  original : @client_local_host.ClientOriginalExplanationCapture,
) -> Result[Unit, @client_local_host.ClientOriginalExplanationCaptureIssue] {
  @client_local_host.acknowledge_installed_original_explanation_capture(
    original,
  )
}

///|
#export_name("clientProgramObserveOriginalDispatchFailure")
pub fn client_program_observe_original_dispatch_failure(
  original : @client_local_host.ClientOriginalExplanationCapture,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Result[
  (
    String,
    String,
    Int32,
    Int32,
    Bool,
    Bool,
    FixedArray[(Int32, String?)],
    String,
  )?,
  @client_local_host.ClientOriginalExplanationCaptureIssue,
] {
  @client_local_host.observe_installed_original_dispatch_failure(original, host)
}

///|
#export_name("clientProgramRequestProgramCompilationOriginal")
pub fn client_program_request_program_compilation_original(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> @publication_host.ClientRunCompilation? {
  @client_local_host.request_program_compilation_original(parent, input)
}

///|
#export_name("clientProgramBeginRequestExplanationRead")
pub fn client_program_begin_request_explanation_read(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[Unit, @client_local_host.ClientRequestExplanationReadIssue] {
  @client_local_host.begin_request_explanation_read(parent, input).map_err(issue => {
    @client_local_host.ClientRequestExplanationReadIssue::Preparation(issue)
  })
}

///|
#export_name("clientProgramReserveRequestExplanationRead")
pub fn client_program_reserve_request_explanation_read(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  stored_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, @client_local_host.ClientRequestExplanationReadIssue] {
  @client_local_host.reserve_request_explanation_read(
    parent, input, stored_bytes, max_bytes, max_nodes, max_depth,
  ).map_err(issue => {
    @client_local_host.ClientRequestExplanationReadIssue::Preparation(issue)
  })
}

///|
#export_name("clientProgramReadRequestExplanation")
pub fn client_program_read_request_explanation(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  definition_wire : String,
  plan_wire : String?,
  plan_view_wire : String?,
  facts_wire : String?,
  program_cid : String,
  parameters_cid : String,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  stored_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @client_local_host.ClientRequestExplanationReadIssue] {
  @client_local_host.read_request_explanation_view(
    parent, input, definition_wire, plan_wire, plan_view_wire, facts_wire, program_cid,
    parameters_cid, namespace_id, authority_scope_cid, definition_cid, stored_bytes,
    max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramBeginRequestExplanationContextRead")
pub fn client_program_begin_request_explanation_context_read(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
) -> Result[Unit, @client_local_host.ClientRequestExplanationReadIssue] {
  @client_local_host.begin_request_explanation_context_read(parent, input).map_err(issue => {
      @client_local_host.ClientRequestExplanationReadIssue::Preparation(issue)
    },
  )
}

///|
#export_name("clientProgramReserveRequestExplanationContextRead")
pub fn client_program_reserve_request_explanation_context_read(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  stored_bytes : Int32,
  context_bytes : Int32,
  template_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, @client_local_host.ClientRequestExplanationReadIssue] {
  @client_local_host.reserve_request_explanation_context_read(
    parent, input, stored_bytes, context_bytes, template_bytes, max_bytes, max_nodes,
    max_depth,
  ).map_err(issue => {
    @client_local_host.ClientRequestExplanationReadIssue::Preparation(issue)
  })
}

///|
#export_name("clientProgramReadRequestExplanationContext")
pub fn client_program_read_request_explanation_context(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  definition_wire : String,
  plan_wire : String?,
  plan_view_wire : String?,
  facts_wire : String?,
  context_wire : String?,
  template_wire : String?,
  program_cid : String,
  parameters_cid : String,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  stored_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @client_local_host.ClientRequestExplanationReadIssue] {
  @client_local_host.read_request_explanation_context(
    parent, input, definition_wire, plan_wire, plan_view_wire, facts_wire, context_wire,
    template_wire, program_cid, parameters_cid, namespace_id, authority_scope_cid,
    definition_cid, stored_bytes, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramSameSavedRunExplanationOriginal")
pub fn client_program_same_saved_run_explanation_original(
  definition : String,
  admission : String?,
  program : String,
  parameters : String,
  facts : String?,
  compiled_plan : String?,
  plan_view : String?,
  context : String?,
  template : String?,
  current_definition : String,
  current_admission : String?,
  current_program : String,
  current_parameters : String,
  current_facts : String?,
  current_compiled_plan : String?,
  current_plan_view : String?,
  current_context : String?,
  current_template : String?,
) -> Bool {
  @publication_host.same_retained_run_explanation_original(
    definition, admission, program, parameters, facts, compiled_plan, plan_view,
    context, template, current_definition, current_admission, current_program, current_parameters,
    current_facts, current_compiled_plan, current_plan_view, current_context, current_template,
  )
}

///|
#export_name("clientProgramRequestExplanationReadIssueCode")
pub fn client_program_request_explanation_read_issue_code(
  issue : @client_local_host.ClientRequestExplanationReadIssue,
) -> String {
  @client_local_host.request_explanation_read_issue_code(issue)
}

///|
#export_name("clientProgramCheckRelationSampleProfile")
pub fn client_program_check_relation_sample_profile(
  owner : @client_local_host.ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  observation : @client_local_host.ClientLogicalObservation,
  original_reference_wire : String,
  records : @client_local_host.InstalledRelationSampleProfileEvidence,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    @client_local_host.ClientCheckedRelationSampleProfile,
    String,
    String,
    @publication_host.PreparedClientProgram,
    @publication_host.ClientCompiledRun,
    String,
  ),
  @client_local_host.InstalledRelationSampleProfileIssue,
] {
  @client_local_host.check_installed_relation_sample_profile_journal_reference(
    owner, request, definition, observation, original_reference_wire, records, max_bytes,
    max_nodes, max_depth,
  ).map(profile => {
    let (admission, resolved, prepared, compiled, map) = @client_local_host.installed_relation_sample_profile_start_original(
      profile,
    )
    (profile, admission, resolved, prepared, compiled, map)
  })
}

///|
#export_name("clientProgramRelationSampleAdoptionMatchesProfile")
pub fn client_program_relation_sample_adoption_matches_profile(
  profile : @client_local_host.ClientCheckedRelationSampleProfile,
  logical_map_cid : String,
  output_port_id : String,
  max_items : String,
  max_bytes : String,
  max_artifacts : String,
  ttl_seconds : String,
  required : Bool,
) -> Bool {
  @client_local_host.installed_relation_sample_adoption_matches_profile(
    profile, logical_map_cid, output_port_id, max_items, max_bytes, max_artifacts,
    ttl_seconds, required,
  )
}

///|
#export_name("clientProgramIssueRelationSampleProfile")
pub fn client_program_issue_relation_sample_profile(
  owner : @client_local_host.ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  observation : @client_local_host.ClientLogicalObservation,
  original_reference_wire : String,
  installed_profile_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    @client_local_host.ClientCheckedRelationSampleProfile,
    String,
    String,
    @publication_host.PreparedClientProgram,
    @publication_host.ClientCompiledRun,
    String,
  ),
  @client_local_host.InstalledRelationSampleProfileIssue,
] {
  @client_local_host.issue_installed_relation_sample_profile_journal_reference(
    owner, request, definition, observation, original_reference_wire, installed_profile_wire,
    max_bytes, max_nodes, max_depth,
  ).map(issued => {
    let (profile, _, _, _, _) = issued
    let (admission, resolved, prepared, compiled, map) = @client_local_host.installed_relation_sample_profile_start_original(
      profile,
    )
    (profile, admission, resolved, prepared, compiled, map)
  })
}

///|
#export_name("clientProgramWithRelationSampleJournal")
pub fn client_program_with_relation_sample_journal(
  owner : @client_local_host.ClientInstalledManagedRun,
  profile : @client_local_host.ClientCheckedRelationSampleProfile,
  prefix : @client_local_host.InstalledRelationSamplePrefix,
  require_current : () -> Bool,
  consume : (String, String, String, String, String, () -> Bool, Int32) -> Bool,
) -> Result[Unit, @client_local_host.InstalledRelationSampleAdoptionIssue] {
  @client_local_host.with_installed_relation_sample_journal(
    owner,
    profile,
    prefix,
    require_current,
    (input, current, bytes) => {
      consume(
        @publication.run_evidence_value_json(input.source_generation),
        @publication.run_evidence_value_json(input.capture),
        @publication.run_evidence_value_json(input.emission),
        @publication.run_evidence_value_json(input.reference),
        @encode.document_text(input.relation),
        current,
        bytes,
      )
    },
  )
}

///|
#export_name("clientProgramReserveRelationSampleStart")
pub fn client_program_reserve_relation_sample_start(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  journal_bytes : Int32,
  debug_entry : Bool,
  previous_journal_bytes : Int32,
) -> Result[Unit, @client_local_host.InstalledRelationSampleStartIssue] {
  @client_local_host.reserve_installed_relation_sample_start(
    owner,
    prepared,
    request,
    compiled,
    definition,
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
    journal_bytes~,
    debug_entry~,
    previous_journal_bytes~,
  )
}

///|
#export_name("clientProgramAcknowledgeRelationSampleStart")
pub fn client_program_acknowledge_relation_sample_start(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captured : @strategy.CapturedDAG,
  revision : Int32,
) -> Result[Unit, @client_local_host.InstalledRelationSampleStartIssue] {
  @client_local_host.acknowledge_installed_relation_sample_start(
    owner, prepared, request, compiled, definition, captured, revision,
  )
}

///|
#export_name("clientProgramPrepareLogicalObservation")
pub fn client_program_prepare_logical_observation(
  run : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[
  @client_local_host.ClientLogicalObservation,
  @client_local_host.ClientLogicalObservationIssue,
] {
  @client_local_host.prepare_installed_logical_observation(
    run, prepared, compiled, definition, bytes, nodes, depth,
  )
}

///|
#export_name("clientProgramLogicalObservationCleanup")
pub fn client_program_logical_observation_cleanup(
  result : Result[
    @client_local_host.ClientLogicalObservation,
    @client_local_host.ClientLogicalObservationIssue,
  ],
) -> @client_local_host.ClientLogicalObservation? {
  match result {
    Err(issue) => @client_local_host.failed_logical_observation_cleanup(issue)
    Ok(_) => None
  }
}

///|
#export_name("clientProgramAttachLogicalObservation")
pub fn client_program_attach_logical_observation(
  value : @client_local_host.ClientLogicalObservation,
  run : @strategy.CapturedDAG,
) -> Result[Unit, @client_local_host.ClientLogicalObservationIssue] {
  @client_local_host.attach_installed_logical_observation(value, run)
}

///|
#export_name("clientProgramBeginLogicalObservation")
pub fn client_program_begin_logical_observation(
  value : @client_local_host.ClientLogicalObservation,
  phase : String,
) -> Result[
  @client_local_host.ClientLogicalObservationRecord,
  @client_local_host.ClientLogicalObservationIssue,
] {
  let selected : @strategy.CapturedTaskBoundaryPhase = match phase {
    "before" => Before
    "settled" => Settled
    "output_emitted" => OutputEmitted
    _ => return Err(LogicalObservationConstructionUnavailable)
  }
  @client_local_host.begin_installed_logical_observation(value, selected)
}

///|
#export_name("clientProgramLogicalObservationRecordState")
pub fn client_program_logical_observation_record_state(
  value : @client_local_host.ClientLogicalObservationRecord,
) -> Result[String, @client_local_host.ClientLogicalObservationIssue] {
  @client_local_host.logical_observation_record_state(value)
}

///|
#export_name("clientProgramLogicalObservationRecordKey")
pub fn client_program_logical_observation_record_key(
  value : @client_local_host.ClientLogicalObservationRecord,
) -> Result[String, @client_local_host.ClientLogicalObservationIssue] {
  @client_local_host.logical_observation_record_key(value)
}

///|
#export_name("clientProgramLogicalObservationRecordPhase")
pub fn client_program_logical_observation_record_phase(
  value : @client_local_host.ClientLogicalObservationRecord,
) -> Result[String, @client_local_host.ClientLogicalObservationIssue] {
  @client_local_host.logical_observation_record_phase(value)
}

///|
#export_name("clientProgramReturnLogicalObservationRecord")
pub fn client_program_return_logical_observation_record(
  value : @client_local_host.ClientLogicalObservationRecord,
) -> Unit {
  @client_local_host.return_logical_observation_record(value)
}

///|
#export_name("clientProgramReturnLogicalObservation")
pub fn client_program_return_logical_observation(
  value : @client_local_host.ClientLogicalObservation,
) -> Result[Bool, @client_local_host.ClientLogicalObservationIssue] {
  @client_local_host.return_installed_logical_observation(value)
}

///|
#export_name("clientProgramCaptureLogicalObservationRecord")
pub fn client_program_capture_logical_observation_record(
  value : @client_local_host.ClientLogicalObservationRecord,
) -> Result[Unit, @client_local_host.ClientLogicalObservationIssue] {
  @client_local_host.capture_installed_logical_observation_record(value)
}

///|
#export_name("clientProgramBeginInstalledEffectCapturePublication")
pub fn client_program_begin_installed_effect_capture_publication__js(
  js_arg_0 : @client_local_host.ClientInstalledEffectCaptureRecovery,
  js_arg_1 : Bool,
  js_arg_2 : FixedArray[@publication.PublicationContract],
  js_arg_3 : FixedArray[String],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  let js_boundary_export_result = client_program_begin_installed_effect_capture_publication(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelCaptureModule")
pub fn client_program_prepare_request_model_capture_module__js(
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
) -> ClientNodeReply[
  @client_local_host.ClientInstalledManagedCapturePlan,
  ClientRequestProgramModuleBridgeIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_model_capture_module(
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
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestDeclaredFileModelGraph")
pub fn client_program_prepare_request_declared_file_model_graph__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientInferOccurrence,
  js_arg_3 : @check_environment.ModelExecutionContract,
  js_arg_4 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_5 : FixedArray[@client_row_source_host.RowDeclaration],
) -> ClientNodeReply[
  @publication_host.ClientInferPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_declared_file_model_graph(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestProviderModelGraph")
pub fn client_program_prepare_request_provider_model_graph__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientInferOccurrence,
  js_arg_3 : @check_environment.ModelExecutionContract,
  js_arg_4 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_5 : @model.AdmittedModelProvider,
  js_arg_6 : FixedArray[@client_row_source_host.RowDeclaration]?,
) -> ClientNodeReply[
  @publication_host.ClientInferPlanGraph,
  ClientRequestProgramModuleBridgeIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_provider_model_graph(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    match js_arg_6 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelsCompilation")
pub fn client_program_prepare_request_models_compilation__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_3 : @client_local_host.ClientInstalledSequenceContracts,
) -> ClientNodeReply[
  @publication_host.ClientTaskCompilation,
  ClientRequestProgramModuleBridgeIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_compilation(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPreparedInstalledManagedModelRequirements")
pub fn client_program_prepared_installed_managed_model_requirements__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedModelPlan,
) -> FixedArray[Int64] {
  let js_boundary_export_result = client_program_prepared_installed_managed_model_requirements(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramPrepareRequestProgramCheck")
pub fn client_program_prepare_request_program_check__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @program_check.CheckEnvironment,
  js_arg_3 : @decode.Cursor?,
  js_arg_4 : FixedArray[@context.StageCapacityInput],
  js_arg_5 : @program_check.CheckLimits,
  js_arg_6 : @program_check.PreparedSourceCatalog?,
  js_arg_7 : @stage_parameters.Source?,
) -> Result[
  @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_program_check(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("strategyBeginOriginalEffectFreeCapturedRun")
pub fn strategy_begin_original_effect_free_captured_run__js(
  js_arg_0 : (
    (
      @publication.PublicationContract,
      @publication.PublicationContract,
      FixedArray[@publication.PublicationContract],
      FixedArray[@publication.PublicationContract],
      @publication.PublicationContract,
      @publication.PublicationContract,
      FixedArray[@publication.CapturedResultSnapshot],
      FixedArray[@publication.PendingSourceStateAdvance],
      @publication.RunEvidenceValue,
      FixedArray[@publication.RunEvidenceValue],
      Int32,
      Int32,
      Int32,
      Int32,
      FixedArray[@publication.BoundContentGeneration],
    ) -> @publication.CapturedRunIssuancePreparation,
    ClientCaptureFixedInputArray[@publication.PublicationContract],
    ClientCaptureFixedInputArray[@publication.CapturedResultSnapshot],
    ClientCaptureFixedInputArray[@publication.PendingSourceStateAdvance],
    ClientCaptureFixedInputArray[@publication.RunEvidenceValue],
    ClientCaptureFixedInputArray[@publication.BoundContentGeneration],
  ) -> @publication.CapturedRunIssuancePreparation,
) -> @publication.CapturedRunIssuancePreparation {
  let js_boundary_export_result = strategy_begin_original_effect_free_captured_run(
    {
      let js_boundary_callback_0 = js_arg_0
      let js_boundary_callback_wrapper_1 = fn(
        js_boundary_argument_2 : (
          @publication.PublicationContract,
          @publication.PublicationContract,
          Array[@publication.PublicationContract],
          Array[@publication.PublicationContract],
          @publication.PublicationContract,
          @publication.PublicationContract,
          Array[@publication.CapturedResultSnapshot],
          Array[@publication.PendingSourceStateAdvance],
          @publication.RunEvidenceValue,
          Array[@publication.RunEvidenceValue],
          Int32,
          Int32,
          Int32,
          Int32,
          Array[@publication.BoundContentGeneration],
        ) -> @publication.CapturedRunIssuancePreparation,
        js_boundary_argument_3 : ClientCaptureInputArray[
          @publication.PublicationContract,
        ],
        js_boundary_argument_4 : ClientCaptureInputArray[
          @publication.CapturedResultSnapshot,
        ],
        js_boundary_argument_5 : ClientCaptureInputArray[
          @publication.PendingSourceStateAdvance,
        ],
        js_boundary_argument_6 : ClientCaptureInputArray[
          @publication.RunEvidenceValue,
        ],
        js_boundary_argument_7 : ClientCaptureInputArray[
          @publication.BoundContentGeneration,
        ],
      ) -> @publication.CapturedRunIssuancePreparation {
        let js_boundary_returned_8 = js_boundary_callback_0(
          {
            let js_boundary_callback_9 = js_boundary_argument_2
            let js_boundary_callback_wrapper_10 = fn(
              js_boundary_argument_11 : @publication.PublicationContract,
              js_boundary_argument_12 : @publication.PublicationContract,
              js_boundary_argument_13 : FixedArray[
                @publication.PublicationContract,
              ],
              js_boundary_argument_14 : FixedArray[
                @publication.PublicationContract,
              ],
              js_boundary_argument_15 : @publication.PublicationContract,
              js_boundary_argument_16 : @publication.PublicationContract,
              js_boundary_argument_17 : FixedArray[
                @publication.CapturedResultSnapshot,
              ],
              js_boundary_argument_18 : FixedArray[
                @publication.PendingSourceStateAdvance,
              ],
              js_boundary_argument_19 : @publication.RunEvidenceValue,
              js_boundary_argument_20 : FixedArray[
                @publication.RunEvidenceValue,
              ],
              js_boundary_argument_21 : Int32,
              js_boundary_argument_22 : Int32,
              js_boundary_argument_23 : Int32,
              js_boundary_argument_24 : Int32,
              js_boundary_argument_25 : FixedArray[
                @publication.BoundContentGeneration,
              ],
            ) -> @publication.CapturedRunIssuancePreparation {
              let js_boundary_returned_26 = js_boundary_callback_9(
                js_boundary_argument_11,
                js_boundary_argument_12,
                Array::from_fixed_array(js_boundary_argument_13),
                Array::from_fixed_array(js_boundary_argument_14),
                js_boundary_argument_15,
                js_boundary_argument_16,
                Array::from_fixed_array(js_boundary_argument_17),
                Array::from_fixed_array(js_boundary_argument_18),
                js_boundary_argument_19,
                Array::from_fixed_array(js_boundary_argument_20),
                js_boundary_argument_21,
                js_boundary_argument_22,
                js_boundary_argument_23,
                js_boundary_argument_24,
                Array::from_fixed_array(js_boundary_argument_25),
              )
              js_boundary_returned_26
            }
            js_boundary_callback_wrapper_10
          },
          fixed_capture_input_builder(js_boundary_argument_3),
          fixed_capture_input_builder(js_boundary_argument_4),
          fixed_capture_input_builder(js_boundary_argument_5),
          fixed_capture_input_builder(js_boundary_argument_6),
          fixed_capture_input_builder(js_boundary_argument_7),
        )
        js_boundary_returned_8
      }
      js_boundary_callback_wrapper_1
    },
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestComputationCheck")
pub fn client_program_prepare_request_computation_check__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @program_check.CheckEnvironment,
  js_arg_3 : @decode.Cursor?,
  js_arg_4 : FixedArray[@context.StageCapacityInput],
  js_arg_5 : @publication_host.ClientProgramPreparationLimits,
  js_arg_6 : @publication_host.ClientEffectComputationLimits,
  js_arg_7 : @program_check.PreparedSourceCatalog?,
  js_arg_8 : @stage_parameters.Source?,
) -> Result[
  @client_local_host.ClientProgramCheckPreparation[
    ClientLocalPreparationInputOriginal,
    Unit,
  ],
  @client_local_host.ClientRequestPreparationIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_computation_check(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledManagedCapturePlanPrepare")
pub fn client_program_installed_managed_capture_plan_prepare__js(
  js_arg_0 : @publication_host.PreparedClientProgram,
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : FixedArray[@client_local_host.ClientInstalledCaptureCapacity],
  js_arg_3 : FixedArray[Int64],
  js_arg_4 : FixedArray[Int64],
  js_arg_5 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_6 : String,
  js_arg_7 : String?,
  js_arg_8 : String?,
  js_arg_9 : Bool,
  js_arg_10 : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledManagedCapturePlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_managed_capture_plan_prepare(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledManagedKeyedContentPrepare")
pub fn client_program_installed_managed_keyed_content_prepare__js(
  js_arg_0 : @publication_host.PreparedClientProgram,
  js_arg_1 : @client_local_host.ClientInstalledCaptureCapacity,
  js_arg_2 : @publication_host.ClientKeyedAcquisition,
  js_arg_3 : @client_row_source_host.RowDeclaration,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : FixedArray[Int64],
  js_arg_8 : FixedArray[Int64],
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_12 : String,
  js_arg_13 : String?,
  js_arg_14 : String?,
  js_arg_15 : Int32,
  js_arg_16 : Int32,
  js_arg_17 : Int64,
  js_arg_18 : Int64,
) -> Result[
  @client_local_host.ClientInstalledManagedKeyedPreparation,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_managed_keyed_content_prepare(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
    js_arg_16,
    js_arg_17,
    js_arg_18,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelsReadScopes")
pub fn client_program_prepare_request_models_read_scopes__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledManagedModelPlan,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_read_scopes(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramPrepareRequestModelsReadScopesWithPlannedQuantities")
pub fn client_program_prepare_request_models_read_scopes_with_planned_quantities__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledManagedModelPlan,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_read_scopes_with_planned_quantities(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramPrepareRequestModelsReadScopesWithQuantities")
pub fn client_program_prepare_request_models_read_scopes_with_quantities__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledManagedModelPlan,
  js_arg_3 : Int64,
  js_arg_4 : Int64,
  js_arg_5 : Int64,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_models_read_scopes_with_quantities(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramAdoptRequestModelsPreparation")
pub fn client_program_adopt_request_models_preparation__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : FixedArray[@publication_host.ClientModelReadScope],
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_adopt_request_models_preparation(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareRequestModelRecoveryReadScopes")
pub fn client_program_prepare_request_model_recovery_read_scopes__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : @publication_host.PreparedClientProgram,
  js_arg_5 : @publication_host.ClientCompiledRun,
  js_arg_6 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_7 : FixedArray[@infer_host.Limits],
  js_arg_8 : FixedArray[Int64],
  js_arg_9 : FixedArray[Int64],
  js_arg_10 : FixedArray[Int64],
  js_arg_11 : FixedArray[Int64],
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_model_recovery_read_scopes(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    Array::from_fixed_array(js_arg_10),
    Array::from_fixed_array(js_arg_11),
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramPrepareRequestModelRecoveryReadScopesWithQuantities")
pub fn client_program_prepare_request_model_recovery_read_scopes_with_quantities__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : @publication_host.PreparedClientProgram,
  js_arg_5 : @publication_host.ClientCompiledRun,
  js_arg_6 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_7 : FixedArray[@infer_host.Limits],
  js_arg_8 : FixedArray[Int64],
  js_arg_9 : FixedArray[Int64],
  js_arg_10 : FixedArray[Int64],
  js_arg_11 : FixedArray[Int64],
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
  js_arg_15 : Int64,
  js_arg_16 : Int64,
  js_arg_17 : Int64,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_model_recovery_read_scopes_with_quantities(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    Array::from_fixed_array(js_arg_10),
    Array::from_fixed_array(js_arg_11),
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
    js_arg_16,
    js_arg_17,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramOpenRequestModelRecoveryHost")
pub fn client_program_open_request_model_recovery_host__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : @publication_host.PreparedClientProgram,
  js_arg_5 : FixedArray[@query.CapturedInputSource],
  js_arg_6 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_7 : String,
  js_arg_8 : String?,
  js_arg_9 : String?,
  js_arg_10 : FixedArray[@local.ManagedProvider],
) -> Result[
  @builtin.ConfiguredComputeHost[@strategy.RunIssue]?,
  @client_local_host.ClientRequestPreparationIssue,
] {
  let js_boundary_export_result = client_program_open_request_model_recovery_host(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    Array::from_fixed_array(js_arg_10),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRequestModelRecoverySourceCoordinates")
pub fn client_program_request_model_recovery_source_coordinates__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : @publication_host.PreparedClientProgram,
) -> Result[
  FixedArray[FixedArray[Int32]],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_request_model_recovery_source_coordinates(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4,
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

///|
#export_name("clientProgramPrepareRequestEffectModelsReadScopes")
pub fn client_program_prepare_request_effect_models_read_scopes__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_effect_models_read_scopes(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramPrepareRequestEffectModelsReadScopesWithQuantities")
pub fn client_program_prepare_request_effect_models_read_scopes_with_quantities__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_3 : Int64,
  js_arg_4 : Int64,
  js_arg_5 : Int64,
) -> Result[
  FixedArray[@publication_host.ClientModelReadScope],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_prepare_request_effect_models_read_scopes_with_quantities(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramAdoptRequestEffectModelsPreparation")
pub fn client_program_adopt_request_effect_models_preparation__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : FixedArray[@publication_host.ClientModelReadScope],
) -> Result[
  @client_local_host.ClientInstalledManagedRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_adopt_request_effect_models_preparation(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledEffectModelsDemandPrepare")
pub fn client_program_installed_effect_models_demand_prepare__js(
  js_arg_0 : FixedArray[@client_local_host.ClientInstalledEffectModelDemand],
) -> Result[
  @client_local_host.ClientInstalledEffectModelDemand,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_models_demand_prepare(
    Array::from_fixed_array(js_arg_0),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramReadRequestCheckedStaticPlan")
pub fn client_program_read_request_checked_static_plan__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_6 : Bool,
) -> ClientNodeReply[String, ClientRequestStaticPlanBridgeIssue] {
  let js_boundary_export_result = client_program_read_request_checked_static_plan(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramReadRequestCheckedStaticEffectExplanation")
pub fn client_program_read_request_checked_static_effect_explanation__js(
  js_arg_0 : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : ClientLocalPreparationInputOriginal,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : FixedArray[@publication_host.ClientInferPlanGraph],
  js_arg_7 : Bool,
) -> ClientNodeReply[
  @client_local_host.ClientRequestStaticEffectExplanation,
  ClientRequestStaticExplanationBridgeIssue,
] {
  let js_boundary_export_result = client_program_read_request_checked_static_effect_explanation(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramEffectRunExplanationWires")
pub fn client_program_effect_run_explanation_wires__js(
  js_arg_0 : @client_local_host.ClientRequestEffectRunExplanation[
    ClientLocalPreparationInputOriginal,
  ],
  js_arg_1 : @publication.PublicationContract,
) -> Result[
  FixedArray[String],
  @client_local_host.ClientRequestStaticContextIssue,
] {
  let js_boundary_export_result = client_program_effect_run_explanation_wires(
    js_arg_0, js_arg_1,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientRequestLookupLabelValid")
pub fn client_request_lookup_label_valid(value : String) -> Bool {
  @publication_host.client_request_lookup_label_valid(value)
}

///|
#external
pub type NodeRequestLookupRow

///|
#external
pub type NodeRequestLookupReply

///|
priv struct NodeRequestLookupRead {
  succeeded : Bool
  record : NodeRequestLookupRow
}

///|
extern "js" fn observe_node_request_lookup(
  read : () -> NodeRequestLookupRow,
) -> NodeRequestLookupRead =
  #|(read) => {
  #|  try {return {succeeded: true, record: read()};}
  #|  catch {return {succeeded: false, record: undefined};}
  #|}

///|
extern "js" fn node_request_lookup_row_present(
  row : NodeRequestLookupRow,
) -> Bool = "row => row !== undefined"

///|
extern "js" fn node_request_lookup_denied() -> NodeRequestLookupReply = "() => undefined"

///|
extern "js" fn node_request_lookup_found(
  request_id : String,
  row : NodeRequestLookupRow,
) -> NodeRequestLookupReply =
  #|(requestId, row) => Object.freeze({
  #|  kind: 'found', requestId, ref: row.ref,
  #|  durability: row.durability, lookupExpiresAt: row.lookupExpiresAt,
  #|})

///|
extern "js" fn node_request_lookup_missing() -> NodeRequestLookupReply = "() => Object.freeze({kind: 'not_found'})"

///|
extern "js" fn node_request_lookup_unavailable() -> NodeRequestLookupReply = "() => Object.freeze({kind: 'unknown', reason: 'request_store_unavailable'})"

///|
#export_name("clientProjectRequestLookup")
pub fn client_project_request_lookup(
  namespace_id : String,
  authority_scope_cid : String,
  request_id : String,
  read : () -> NodeRequestLookupRow,
) -> NodeRequestLookupReply {
  guard @publication_host.client_request_lookup_label_valid(namespace_id) &&
    @publication.valid_contract_cid(authority_scope_cid) else {
    return node_request_lookup_denied()
  }
  let read = observe_node_request_lookup(read)
  // The JS callback returns a raw row or undefined. Keep that representation
  // at the boundary and construct the Common Option only after checking it.
  let record = if node_request_lookup_row_present(read.record) {
    Some(read.record)
  } else {
    None
  }
  match
    @publication_host.observe_client_request_lookup(read.succeeded, record) {
    StoreUnavailable => node_request_lookup_unavailable()
    NotFound => node_request_lookup_missing()
    Found(original) => node_request_lookup_found(request_id, original)
  }
}

///|
#external
pub type NodeSubmissionLookupData

///|
extern "js" fn node_submission_lookup_problem(
  submission_ref : NodeSubmissionLookupData,
  code : String,
) -> NodeSubmissionLookupData =
  #|(submissionRef, code) => {
  #|  Object.freeze(submissionRef.epoch);
  #|  return Object.freeze({
  #|    kind: 'unresolvable', submissionRef: Object.freeze(submissionRef), problem: Object.freeze({code}),
  #|  });
  #|}

///|
extern "js" fn node_submission_lookup_unmapped() -> NodeSubmissionLookupData = "() => undefined"

///|
#export_name("clientSubmissionEpochIssueScopeProblem")
pub fn client_submission_epoch_issue_scope_problem(
  authority_scope : NodeValuesSubmitData,
  current : NodeValuesSubmitData,
) -> String? {
  @publication_host.client_node_submission_epoch_scope_issue(
    node_submit_observation_label(authority_scope),
    original_epoch_authorization(current),
  )
}

///|
extern "js" fn original_epoch_authorization(
  value : NodeValuesSubmitData,
) -> Bool = "value => value === true"

///|
#export_name("clientNodeSubmissionEpochClockAccepts")
pub fn client_node_submission_epoch_clock_accepts(now : Double) -> Bool {
  @publication_host.client_node_submission_epoch_clock_accepts(now)
}

///|
#export_name("clientProjectSubmissionLookupMiss")
pub fn client_project_submission_lookup_miss(
  submission_ref : NodeSubmissionLookupData,
  read_error : String?,
) -> NodeSubmissionLookupData {
  match @publication_host.client_submission_lookup_problem_code(read_error) {
    None => node_submission_lookup_unmapped()
    Some(code) => node_submission_lookup_problem(submission_ref, code)
  }
}

///|
extern "js" fn fail_submit_observation(code : String) -> Unit = "code => {throw Object.assign(new Error(code), {code});}"

///|
extern "js" fn node_values_submit_kind(
  outcome : NodeValuesSubmitData,
) -> String = "outcome => outcome.kind"

///|
extern "js" fn node_values_submit_reason(
  outcome : NodeValuesSubmitData,
) -> String? = "outcome => outcome.reason"

///|
extern "js" fn node_values_submit_guarantee(
  outcome : NodeValuesSubmitData,
) -> String? = "outcome => outcome.guarantee"

///|
#export_name("clientValuesSubmitAfterUnusedFlight")
pub fn client_values_submit_after_unused_flight(
  originally_retained : Bool,
  outcome : NodeValuesSubmitData,
  requested_intent : String,
) -> Bool {
  match
    @publication_host.client_values_submit_after_unused_flight(
      originally_retained,
      node_values_submit_kind(outcome),
      node_values_submit_reason(outcome),
      node_values_submit_guarantee(outcome),
      node_values_submit_intent(outcome),
      requested_intent,
    ) {
    HistoryUnresolvable => {
      fail_submit_observation("ClientSubmissionUnresolvable")
      false
    }
    CapacityRefused => true
    RetryUnused => false
  }
}

///|
fn values_submit_point(
  name : String,
) -> @publication_host.ClientValuesSubmitObservationPoint? {
  match name {
    "joined" => Some(JoinedFlight)
    "retained" => Some(RetainedIntent)
    "dispatch" => Some(BeforeDispatch)
    "lost_reply" => Some(LostReply)
    _ => None
  }
}

///|
#export_name("clientValuesSubmitObserved")
pub fn client_values_submit_observed(point : String, kind : String) -> String? {
  guard values_submit_point(point) is Some(point) else {
    fail_submit_observation("InvalidClientHostSubmissionOutcome")
    return None
  }
  match @publication_host.client_values_submit_observed(point, kind) {
    Unresolvable => {
      fail_submit_observation("ClientSubmissionUnresolvable")
      None
    }
    Proceed => None
    Recorded => Some("recorded")
    AlreadySatisfied => Some("already_satisfied")
  }
}

///|
#export_name("clientValuesSubmitNeedsFirstPreparation")
pub fn client_values_submit_needs_first_preparation(
  retained : Bool,
  refused : Bool,
) -> Bool {
  @publication_host.client_values_submit_needs_first_preparation(
    retained, refused,
  )
}

///|
#export_name("clientValuesFirstModelRefusalIsDefinite")
pub fn client_values_first_model_refusal_is_definite(
  acquisitions : Int32,
  has_serialization : () -> Bool,
  has_installed_selection : () -> Bool,
  consume_original_refusal : () -> Bool,
) -> Bool {
  @publication_host.client_values_first_model_refusal_is_definite(
    acquisitions, has_serialization, has_installed_selection, consume_original_refusal,
  )
}

///|
#external
pub type NodeValuesSubmitData

///|
extern "js" fn node_values_submit_intent(
  original : NodeValuesSubmitData,
) -> String? = "original => original?.intentCid"

///|
extern "js" fn node_values_submit_phase(
  original : NodeValuesSubmitData,
) -> String? = "original => original?.phase"

///|
extern "js" fn node_values_submit_accepted(
  original : NodeValuesSubmitData,
) -> Bool = "original => original?.internallyAccepted !== undefined"

///|
extern "js" fn node_values_submit_original(
  retained : NodeValuesSubmitData,
  observe : Bool,
) -> NodeValuesSubmitData = "(retained, observe) => ({retained, observe})"

///|
#export_name("clientValuesSubmitDispatchOriginal")
pub fn client_values_submit_dispatch_original(
  retained : NodeValuesSubmitData,
  intent : String,
) -> NodeValuesSubmitData {
  match
    @publication_host.client_values_submit_original_disposition(
      node_values_submit_intent(retained),
      node_values_submit_phase(retained),
      node_values_submit_accepted(retained),
      intent,
    ) {
    CustodyLost => {
      fail_submit_observation("ClientSubmittedIntentCustodyLost")
      retained
    }
    Dispatch => node_values_submit_original(retained, false)
    Observe => node_values_submit_original(retained, true)
  }
}

///|
extern "js" fn node_values_submit_has_run(reply : NodeValuesSubmitData) -> Bool = "reply => 'ref' in reply"

///|
extern "js" fn node_values_submit_namespace(
  reply : NodeValuesSubmitData,
) -> String = "reply => reply.ref.namespaceId"

///|
extern "js" fn node_values_submit_scope(reply : NodeValuesSubmitData) -> String = "reply => reply.ref.authorityScopeCid"

///|
extern "js" fn node_values_submit_exact_revision(
  reply : NodeValuesSubmitData,
) -> Bool = "reply => Number.isSafeInteger(reply.revision)"

///|
#export_name("clientValuesSubmitAdmission")
pub fn client_values_submit_admission(
  reply : NodeValuesSubmitData,
  namespace_id : String,
  scope : String,
) -> NodeValuesSubmitData {
  if !node_values_submit_has_run(reply) ||
    !@publication_host.client_values_submit_admission_matches(
      namespace_id,
      scope,
      node_values_submit_namespace(reply),
      node_values_submit_scope(reply),
      node_values_submit_exact_revision(reply),
    ) {
    fail_submit_observation("InvalidClientHostSubmissionOutcome")
  }
  reply
}

///|
#export_name("clientJournalSubmitObservation")
pub fn client_journal_submit_observation(
  kind : String,
  before_dispatch : Bool,
) -> String {
  match
    @publication_host.client_journal_submit_observation(kind, before_dispatch) {
    ContinueOriginal => "continue"
    ReplayReady => "replay_ready"
    Disclose => "disclose"
    HistoryUnresolvable => {
      fail_submit_observation("ClientSubmissionUnresolvable")
      "disclose"
    }
  }
}

///|
#export_name("clientJournalSubmitCheckRetained")
pub fn client_journal_submit_check_retained(observation : String?) -> Unit {
  if @publication_host.client_journal_submit_retained_problem(observation)
    is Some(code) {
    fail_submit_observation(code)
  }
}

///|
#export_name("clientRestartPriorUnresolvable")
pub fn client_restart_prior_unresolvable(
  validity : String,
  retained : () -> Bool,
) -> Bool {
  @publication_host.client_restart_prior_unresolvable(validity, retained)
}

///|
#export_name("clientRestartExpiryAdvances")
pub fn client_restart_expiry_advances(prior : Double, fresh : Double) -> Bool {
  @publication_host.client_restart_expiry_advances(prior, fresh)
}

///|
#export_name("clientRestartAcknowledged")
pub fn client_restart_acknowledged(
  acknowledgement : NodeValuesSubmitData,
  actor_valid : Bool,
) -> Bool {
  @publication_host.client_restart_acknowledged(
    node_submit_observation_label(acknowledgement),
    actor_valid,
  )
}

///|
#export_name("clientJournalSubmitCheckEpoch")
pub fn client_journal_submit_check_epoch(validity : String) -> Unit {
  if @publication_host.client_journal_submit_epoch_problem(validity)
    is Some(code) {
    fail_submit_observation(code)
  }
}

///|
extern "js" fn node_submit_observation_label(
  value : NodeValuesSubmitData,
) -> String? = "value => typeof value === 'string' ? value : undefined"

///|
#export_name("clientSubmitRetainedAttemptKind")
pub fn client_submit_retained_attempt_kind(
  observed : NodeValuesSubmitData,
  previous : String,
  recorded : Bool,
) -> String {
  match
    @publication_host.client_submit_retained_attempt_kind(
      node_submit_observation_label(observed),
      previous,
      recorded,
    ) {
    Some(kind) => kind
    None => {
      fail_submit_observation("ClientSubmittedIntentCorrupt")
      previous
    }
  }
}

///|
#export_name("clientSubmitAttemptRejected")
pub fn client_submit_attempt_rejected(kind : String) -> Bool {
  @publication_host.client_submit_attempt_rejected(kind)
}

///|
#export_name("clientProgramCheckReportInputBinding")
pub fn client_program_check_report_input_binding(
  context : String,
  scope : String,
  report_context : String,
  report_scope : String,
  expected : FixedArray[@local_preparation.CheckReportInput],
  actual : FixedArray[@local_preparation.CheckReportInput],
) -> Bool {
  @local_preparation.check_report_matches_input(
    context, scope, report_context, report_scope, expected, actual,
  )
}

///|
#export_name("clientProgramSameSavedRunPlanOriginal")
pub fn client_program_same_saved_run_plan_original(
  definition : String,
  admission : String?,
  program : String,
  compiled_plan : String?,
  plan_view : String?,
  current_definition : String,
  current_admission : String?,
  current_program : String,
  current_compiled_plan : String?,
  current_plan_view : String?,
) -> Bool {
  @publication_host.same_retained_run_plan_original(
    definition, admission, program, compiled_plan, plan_view, current_definition,
    current_admission, current_program, current_compiled_plan, current_plan_view,
  )
}
