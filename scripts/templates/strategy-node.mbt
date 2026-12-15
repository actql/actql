///|
pub(all) suberror NodeHostFailure {
  Diagnostics(@host_driver.ComputeDiagnosticsIssue)
  Dispatch(@host_driver.ComputeHostIssue[@strategy.RunIssue])
  Execution(@strategy.RunIssue)
  InvalidCommand
  Encoding(@encode.EncodeFailure)
  OutputExport(@execution.CompletedExportIssue)
  PublicationEvidence(@publication.ResultEvidenceIssuanceIssue)
  ResultTransformation(
    @publication_host.CapturedClientResultTransformationIssue
  )
  EffectIdentity(@effect.EffectIdentityIssue)
  EffectSetProgress(@effect.EffectSetProgressIssue)
  EffectFootprint(@effect.EffectFootprintIssue)
  EffectPreviewFootprint(@effect.EffectPreviewFootprintIssue)
  EffectPreviewIdentity(@effect.EffectPreviewApplyIdentityIssue)
  EffectPreviewRecoveryKeys(@effect.EffectPreviewRecoveryKeysIssue)
  EffectPreviewTargetGuard(@effect.EffectPreviewTargetGuardIssue)
  EffectCollectionBatch(@effect.EffectCollectionBatchIssue)
  EffectLedger(@effect.EffectLedgerIssue)
  CapturedRun(@publication.CapturedRunIssuanceIssue)
  RemoteDispatch(@remote.DispatchIssue)
  RemoteTransfer(@transfer.RemoteTransferIssue)
  RemoteCredential(@credential.RemoteCredentialIssue)
  RemoteBundle(@bundle.RemoteBundleIssue)
  PhysicalManifest(@manifest.PhysicalManifestIssue)
  // MANAGED_START_ISSUES
}

///|
/// Opaque bridge state for one bounded canonical export of a completed output.
/// Node may drive batches and persist bytes, but only MoonBit owns typed value
/// interpretation, canonical ordering, admission, and the content receipt.
struct StrategyHostOutputExport {
  core : @publication_host.PublicationOutputExport
  managed_import : @execution.ManagedPublicationBridge[Int]?
}

///|
/// Re-admission state for a retained managed Relation result. The environment
/// may stream only the exact material bound to this completion.
struct StrategyHostManagedResultImport {
  run : @strategy.CapturedDAG
  result : Int
  output : @execution.ManagedCompletedOutput[Int]
  bridge : @execution.ManagedPublicationBridge[Int]
  source_row_limits : @execution.RetainedRowDecodeLimits?
  occurrence : @execution.ManagedResultOccurrence
  definition : @publication.PublicationContract
  limits : @publication_host.PublicationOutputExportLimits
  mut open : Bool
}

///|
fn[T] strategy_publication_output_result(
  result : Result[T, @publication_host.PublicationOutputExportIssue],
) -> T raise NodeHostFailure {
  match result {
    Ok(value) => value
    Err(Output(issue)) => raise OutputExport(issue)
    Err(Evidence(issue)) => raise PublicationEvidence(issue)
    Err(Capture(issue)) => raise CapturedRun(issue)
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostNext")
pub fn strategy_host_next(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> @host_driver.PreparedTaskDispatch? raise NodeHostFailure {
  match
    @host_driver.prepare_next_compute_task(
      @builtin.configured_host_runtime(host),
      (),
    ) {
    Ok(value) => value
    Err(issue) => raise Dispatch(issue)
  }
}

///|
/// Producer indexes needed by the next managed task in exact input-port order.
/// This exposes topology only; opaque completions are checked by preparation.
#export_name("strategyHostManagedProducers")
pub fn strategy_host_managed_producers(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> FixedArray[Int] {
  @strategy.captured_next_managed_producers_fixed(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  )
}

///|
/// Exact checked input-port count. This disambiguates a legitimate zero-input
/// operation from an empty producer list caused by unavailable topology.
#export_name("strategyHostManagedInputCount")
pub fn strategy_host_managed_input_count(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Int {
  @strategy.captured_next_managed_input_count(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  ).unwrap_or(-1)
}

///|
/// Compatibility accessor for installed unary implementations.
#export_name("strategyHostManagedProducer")
pub fn strategy_host_managed_producer(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Int {
  @strategy.captured_next_managed_producer(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  ).unwrap_or(-1)
}

///|
#external
type StrategyHostReleasableProducerIds

///|
extern "js" fn strategy_make_releasable_producer_ids() -> StrategyHostReleasableProducerIds =
  #|() => []

///|
extern "js" fn strategy_append_releasable_producer_id(
  ids : StrategyHostReleasableProducerIds,
  producer : Int,
) -> Unit =
  #|(ids, producer) => { ids[ids.length] = producer; }

///|
#export_name("strategyHostReleasableManagedProducers")
pub fn strategy_host_releasable_managed_producers(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> StrategyHostReleasableProducerIds {
  @strategy.captured_releasable_managed_producers_into(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    strategy_make_releasable_producer_ids,
    strategy_append_releasable_producer_id,
  )
}

///|
#export_name("strategyHostNextTask")
pub fn strategy_host_next_task(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Int {
  @strategy.next_captured_task(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  ).unwrap_or(-1)
}

///|
/// Install the trusted Host policy before connector preparation. These flags
/// strengthen checked consumer and publication requirements; they are not
/// Program-controlled optimization hints.
#export_name("strategyHostConfigureManagedIdentity")
pub fn strategy_host_configure_managed_identity(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  publish_checked_results : Bool,
  publication : Bool,
  consumer : Bool,
  host_policy : Bool,
) -> Bool {
  @strategy.configure_captured_managed_identity_policy(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    publish_checked_results,
    publication,
    consumer,
    host_policy,
  )
}

///|
/// Common scheduler derivation. Connector implementations receive this exact
/// opaque obligation set and cannot substitute their own default profile.
#export_name("strategyHostManagedObligations")
pub fn strategy_host_managed_obligations(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> @execution.ManagedObligations raise NodeHostFailure {
  match
    @strategy.captured_next_managed_obligations(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      @host_driver.compute_host_max_entries(
        @builtin.configured_host_runtime(host),
      ),
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostManagedRequiresLogicalIdentity")
pub fn strategy_host_managed_requires_logical_identity(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Bool raise NodeHostFailure {
  @execution.managed_obligations_require_logical_identity(
    strategy_host_managed_obligations(host),
  )
}

///|
#export_name("strategyHostRegistrationSelectionKey")
pub fn strategy_host_registration_selection_key(
  registration : @connector.CapabilityRegistration,
) -> String {
  @connector.capability_registration_selection_key(registration)
}

///|
/// Commit the common Host's registration-order-independent managed choice.
/// This is not execution start, reservation, or material access.
#export_name("strategyHostSelectManagedRegistration")
pub fn strategy_host_select_managed_registration(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
  registration : @connector.CapabilityRegistration,
) -> Bool {
  @strategy.select_captured_managed_registration(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    task,
    registration,
  )
  is Ok(_)
}

///|
#export_name("strategyHostManagedOutputMatches")
pub fn strategy_host_managed_output_matches(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
  output : @execution.ManagedCompletedOutput[Int],
) -> Bool {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  guard @strategy.captured_task_target(run, task) is Some(target) else {
    return false
  }
  @strategy.captured_managed_task_output_matches(run, task, target, output)
}

///|
#export_name("strategyHostCarrierManagedOutputMatches")
pub fn strategy_host_carrier_managed_output_matches(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
  output : @execution.CarrierManagedCompletedOutput,
) -> Bool {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  guard @strategy.captured_task_target(run, task) is Some(target) else {
    return false
  }
  @strategy.captured_carrier_managed_task_output_matches(
    run, task, target, output,
  )
}

///|
#export_name("strategyHostManagedInputMatchesMaterial")
pub fn strategy_host_managed_input_matches_material(
  input : @execution.ManagedProducerRead[Int],
  material : @execution.ManagedRetainedOutput[Int],
) -> Bool {
  @execution.managed_producer_read_matches_material(input, material)
}

///|
#export_name("strategyHostModules")
pub fn strategy_host_modules(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> FixedArray[String] {
  FixedArray::from_array(
    @builtin.configured_compute_module_keys(
      @builtin.configured_host_modules(host),
    ),
  )
}

///|
#export_name("strategyHostTask")
pub fn strategy_host_task(task : @host_driver.PreparedTaskDispatch) -> Int {
  @host_driver.prepared_task_index(task)
}

///|
#export_name("strategyHostTaskCapacity")
pub fn strategy_host_task_capacity(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
) -> FixedArray[Int64] raise NodeHostFailure {
  guard @strategy.strategy_task_envelope(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      task,
    )
    is Some(capacity) else {
    raise InvalidCommand
  }
  [capacity.retained_bytes, capacity.execution_bytes]
}

///|
#export_name("strategyHostRegistration")
pub fn strategy_host_registration(
  task : @host_driver.PreparedTaskDispatch,
) -> @connector.CapabilityRegistration? {
  Some(@host_driver.prepared_task_registration(task))
}

///|
#export_name("strategyHostTaskCompleted")
pub fn strategy_host_task_completed(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
) -> Bool {
  @strategy.captured_task_completed(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    task,
  )
}

///|
#export_name("strategyHostResident")
pub fn strategy_host_resident(task : @host_driver.PreparedTaskDispatch) -> Bool {
  strategy_host_resource_binding(task) is Some(_)
}

///|
#export_name("strategyHostRun")
pub fn strategy_host_run(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> @strategy.CapturedDAG {
  @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host))
}

///|
#export_name("strategyHostResourceBinding")
pub fn strategy_host_resource_binding(
  task : @host_driver.PreparedTaskDispatch,
) -> @connector.ResourceBinding? {
  @strategy.strategy_resident_profile(
    @host_driver.prepared_task_revision(task),
    @host_driver.prepared_task_index(task),
  ).map(@strategy.resident_profile_resource_binding)
}

///|
#export_name("strategyHostResidentInputs")
pub fn strategy_host_resident_inputs(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
) -> FixedArray[FixedArray[Int64]] raise NodeHostFailure {
  guard @host_driver.compute_host_resident_inputs(
      @builtin.configured_host_runtime(host),
      task,
    )
    is Some(inputs) else {
    raise InvalidCommand
  }
  FixedArray::makei(inputs.length(), index => {
    let (producer, bytes, entries, names) = inputs[index]
    [producer.to_int64(), bytes, entries.to_int64(), names.to_int64()]
  })
}

///|
#export_name("strategyHostCount")
pub fn strategy_host_count(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Int {
  @strategy.graph_task_count(
    @strategy.captured_dag_graph(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    ),
  )
}

///|
#export_name("strategyHostProgramDefinitionCid")
pub fn strategy_host_program_definition_cid(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> String {
  @strategy.graph_program_definition_cid(
    @strategy.captured_dag_graph(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    ),
  )
}

///|
#export_name("strategyHostHasEffects")
pub fn strategy_host_has_effects(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Bool {
  @strategy.graph_program_has_effects(
    @strategy.captured_dag_graph(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    ),
  )
}

///|
#export_name("strategyHostResultNames")
pub fn strategy_host_result_names(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> FixedArray[String] {
  let graph = @strategy.captured_dag_graph(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  )
  FixedArray::makei(@strategy.graph_result_count(graph), index => {
    @strategy.graph_result_name(graph, index).unwrap()
  })
}

///|
#export_name("strategyHostResultTasks")
pub fn strategy_host_result_tasks(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> FixedArray[Int] {
  let graph = @strategy.captured_dag_graph(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  )
  FixedArray::makei(@strategy.graph_result_count(graph), index => {
    @strategy.graph_result_task(graph, index).unwrap()
  })
}

///|
/// Complete Result Definition bodies sealed by the portable MoonBit contract
/// implementation from the exact checked graph inventory.
#export_name("strategyHostResultDefinitions")
pub fn strategy_host_result_definitions(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> FixedArray[String] raise NodeHostFailure {
  let graph = @strategy.captured_dag_graph(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  )
  let program = @strategy.graph_program_definition_cid(graph)
  let count = @strategy.graph_result_count(graph)
  let definitions = FixedArray::make(count, "")
  for index in 0..<count {
    let name = @strategy.graph_result_name(graph, index).unwrap()
    let definition = match
      @publication.prepare_result_definition(program, name) {
      Ok(value) => value
      Err(_) => raise InvalidCommand
    }
    definitions[index] = match @publication.result_definition_json(definition) {
      Ok(value) => value
      Err(_) => raise InvalidCommand
    }
  }
  definitions
}

///|
/// Complete publication inventory owned by the portable core. JavaScript may
/// project this opaque value for coordination but cannot supply or alter its
/// Result occurrences.
#export_name("strategyHostPublicationInventory")
pub fn strategy_host_publication_inventory(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> @publication.CheckedPublicationInventory raise NodeHostFailure {
  let graph = @strategy.captured_dag_graph(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  )
  let names : Array[String] = []
  let tasks : Array[Int] = []
  for index in 0..<@strategy.graph_result_count(graph) {
    names.push(@strategy.graph_result_name(graph, index).unwrap())
    tasks.push(@strategy.graph_result_task(graph, index).unwrap())
  }
  match
    @publication.prepare_checked_publication_inventory(
      @strategy.graph_program_definition_cid(graph),
      names,
      tasks,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostPublicationInventoryProgramCid")
pub fn strategy_host_publication_inventory_program_cid(
  inventory : @publication.CheckedPublicationInventory,
) -> String {
  @publication.checked_publication_inventory_program_cid(inventory)
}

///|
#export_name("strategyHostPublicationInventoryCount")
pub fn strategy_host_publication_inventory_count(
  inventory : @publication.CheckedPublicationInventory,
) -> Int {
  @publication.checked_publication_inventory_count(inventory)
}

///|
#export_name("strategyHostPublicationInventoryName")
pub fn strategy_host_publication_inventory_name(
  inventory : @publication.CheckedPublicationInventory,
  index : Int,
) -> String raise NodeHostFailure {
  match @publication.checked_publication_inventory_name(inventory, index) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostPublicationInventoryTask")
pub fn strategy_host_publication_inventory_task(
  inventory : @publication.CheckedPublicationInventory,
  index : Int,
) -> Int raise NodeHostFailure {
  match @publication.checked_publication_inventory_task(inventory, index) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostPublicationInventoryDefinitionCid")
pub fn strategy_host_publication_inventory_definition_cid(
  inventory : @publication.CheckedPublicationInventory,
  index : Int,
) -> String raise NodeHostFailure {
  match
    @publication.checked_publication_inventory_definition_cid(inventory, index) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostPublicationInventoryDefinitionJson")
pub fn strategy_host_publication_inventory_definition_json(
  inventory : @publication.CheckedPublicationInventory,
  index : Int,
) -> String raise NodeHostFailure {
  match
    @publication.checked_publication_inventory_definition_json(inventory, index) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
/// Admit and seal a bounded publication body in the portable contract owner.
/// The Node adapter supplies bytes and budgets; it does not define canonical
/// identity or contract validity.
#export_name("strategyPublicationSeal")
pub fn strategy_publication_seal(
  name : String,
  body_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.seal_publication_contract(
      name, body_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPublicationAdmit")
pub fn strategy_publication_admit(
  name : String,
  complete_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.admit_publication_contract(
      name, complete_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRunEvidenceSeal")
pub fn strategy_run_evidence_seal(
  name : String,
  body_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.RunEvidenceValue raise NodeHostFailure {
  match
    @publication.seal_run_evidence_value(
      name, body_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRunEvidenceAdmit")
pub fn strategy_run_evidence_admit(
  name : String,
  complete_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.RunEvidenceValue raise NodeHostFailure {
  match
    @publication.admit_run_evidence_value(
      name, complete_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRunEvidenceName")
pub fn strategy_run_evidence_name(
  value : @publication.RunEvidenceValue,
) -> String {
  @publication.run_evidence_value_name(value)
}

///|
#export_name("strategyRunEvidenceIdentity")
pub fn strategy_run_evidence_identity(
  value : @publication.RunEvidenceValue,
) -> String {
  @publication.run_evidence_value_identity(value)
}

///|
#export_name("strategyRunEvidenceJson")
pub fn strategy_run_evidence_json(
  value : @publication.RunEvidenceValue,
) -> String {
  @publication.run_evidence_value_json(value)
}

///|
#export_name("strategyIssueRunInvocation")
pub fn strategy_issue_run_invocation(
  template : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_run_invocation(
      template, observation, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRunPublicationAdmit")
pub fn strategy_run_publication_admit(
  template : @publication.RunEvidenceValue,
  prepared : @publication.RunEvidenceValue,
  authorization : @publication.RunEvidenceValue,
  compiled_plan : @publication.PublicationContract,
) -> @publication.RunPublicationAdmission raise NodeHostFailure {
  match
    @publication.admit_run_publication(
      template, prepared, authorization, compiled_plan,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueRunDefinition")
pub fn strategy_issue_run_definition(
  admission : @publication.RunPublicationAdmission,
  scope_id : String,
  run_id : String,
  input_artifact_set_cid : String,
  created_at : String,
  valid_until : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_run_definition(
      admission, scope_id, run_id, input_artifact_set_cid, created_at, valid_until,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueEffectFreeRunReceipt")
pub fn strategy_issue_effect_free_run_receipt(
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  normalization_journal : @publication.RunEvidenceValue,
  binding_names : FixedArray[String],
  binding_digests : FixedArray[String],
  source_evidence : FixedArray[@publication.RunEvidenceValue],
  model_evidence : FixedArray[@publication.RunEvidenceValue],
  barrier_attempt_receipt_cids : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  content_generations : FixedArray[@publication.BoundContentGeneration],
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_effect_free_run_receipt_from_views(
      admission,
      run_definition,
      invocation,
      observation,
      manifest,
      normalization_journal,
      {
        definitions: definitions[:],
        artifacts: artifacts[:],
        binding_names: binding_names[:],
        binding_digests: binding_digests[:],
        source_evidence: source_evidence[:],
        model_evidence: model_evidence[:],
        barrier_attempt_receipt_cids: barrier_attempt_receipt_cids[:],
        content_generations: content_generations[:],
      },
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyAdmitCapturedResultSnapshot")
pub fn strategy_admit_captured_result_snapshot(
  definition : @publication.PublicationContract,
  artifact : @publication.PublicationContract,
  rows_wire : String,
  fields : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.CapturedResultSnapshot raise NodeHostFailure {
  match
    @publication.admit_captured_result_snapshot_from_view(
      definition, artifact, rows_wire, fields[:], max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyAdmitCapturedEffectSourceArtifact")
pub fn strategy_admit_captured_effect_source_artifact(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  invocation : @publication.PublicationContract,
  artifact : @publication.PublicationContract,
  store_authority_cid : String,
) -> @publication.CapturedEffectSourceArtifact raise NodeHostFailure {
  match
    @publication.admit_captured_effect_source_artifact(
      preview, member_index, invocation, artifact, store_authority_cid,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyCapturedEffectSourceHoldingCid")
pub fn strategy_captured_effect_source_holding_cid(
  source : @publication.CapturedEffectSourceArtifact,
) -> String {
  @publication.captured_effect_source_holding_cid(source)
}

///|
#export_name("strategyAdmitCapturedEffectSourceFromResult")
pub fn strategy_admit_captured_effect_source_from_result(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  invocation : @publication.PublicationContract,
  artifact : @publication.PublicationContract,
  result : @publication.PublicationContract,
  store_authority_cid : String,
) -> @publication.CapturedEffectSourceArtifact raise NodeHostFailure {
  match
    @publication.admit_captured_effect_source_from_result(
      preview, member_index, invocation, artifact, result, store_authority_cid,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_captured_effect_source_inventory_from_results_valid(
  preview : @publication.EffectPreviewIdentity,
  member_indices : Array[Int],
  artifacts : Array[@publication.PublicationContract],
  results : Array[@publication.PublicationContract],
) -> Bool {
  @publication.captured_effect_source_inventory_from_results_valid(
    preview, member_indices, artifacts, results,
  )
}

///|
#export_name("strategyAdmitCapturedEffectSourceFromTableInput")
pub fn strategy_admit_captured_effect_source_from_table_input(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  invocation : @publication.PublicationContract,
  artifact : @publication.PublicationContract,
  input : @publication.PublicationContract,
  store_authority_cid : String,
) -> @publication.CapturedEffectSourceArtifact raise NodeHostFailure {
  match
    @publication.admit_captured_effect_source_from_table_input(
      preview, member_index, invocation, artifact, input, store_authority_cid,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_captured_effect_source_inventory_from_artifacts_valid(
  preview : @publication.EffectPreviewIdentity,
  member_indices : Array[Int],
  artifacts : Array[@publication.PublicationContract],
  relations : Array[@publication.PublicationContract],
) -> Bool {
  @publication.captured_effect_source_inventory_from_artifacts_valid(
    preview, member_indices, artifacts, relations,
  )
}

///|
/// Re-admit persisted local evidence at a trust boundary. This does not
/// replace the checked Host owner required for first issuance.
#export_name("strategyAdmitCapturedLocalEffectSource")
pub fn strategy_admit_captured_local_effect_source(
  source : @publication.CapturedEffectSourceArtifact,
  definition_wire : String,
  invocation_wire : String,
  manifest_wire : String,
  artifact : @publication.PublicationContract,
  derivation : @publication.PublicationContract,
  ordering : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.CapturedLocalEffectSourceEvidence raise NodeHostFailure {
  match
    @publication.admit_captured_local_effect_source(
      source, definition_wire, invocation_wire, manifest_wire, artifact, derivation,
      ordering, retention, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyCapturedEffectSourceArtifactCid")
pub fn strategy_captured_effect_source_artifact_cid(
  source : @publication.CapturedEffectSourceArtifact,
) -> String {
  @publication.captured_effect_source_artifact_cid(source)
}

///|
#export_name("strategyCapturedEffectSourceStoreAuthorityCid")
pub fn strategy_captured_effect_source_store_authority_cid(
  source : @publication.CapturedEffectSourceArtifact,
) -> String {
  @publication.captured_effect_source_store_authority_cid(source)
}

///|
#export_name("strategyAdmitPendingSourceStateAdvance")
pub fn strategy_admit_pending_source_state_advance(
  complete_wire : String,
  observation : @publication.RunEvidenceValue,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PendingSourceStateAdvance raise NodeHostFailure {
  match
    @publication.admit_pending_source_state_advance(
      complete_wire, observation, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_issue_effect_free_captured_run(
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
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_effect_free_captured_run(
      run_definition, invocation, definitions, artifacts, manifest, receipt, snapshots,
      advances, authoring, models, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyAdmitEffectComputationPreview")
pub fn strategy_admit_effect_computation_preview(
  preview_wire : String,
  run_identity_cid : String,
  authoring_context_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.EffectPreviewIdentity raise NodeHostFailure {
  match
    @publication.admit_effect_preview_identity(
      preview_wire, run_identity_cid, authoring_context_cid, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueEffectfulCapturedRun")
pub fn strategy_issue_effectful_captured_run(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : FixedArray[@publication.CapturedResultSnapshot],
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  local_sources : FixedArray[@publication.CapturedLocalEffectSourceEvidence],
  advances : FixedArray[@publication.PendingSourceStateAdvance],
  authoring : @publication.RunEvidenceValue,
  models : FixedArray[@publication.RunEvidenceValue],
  preview : @publication.EffectPreviewIdentity,
  plan_names : FixedArray[String],
  plan_wires : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  dependency_wire : String?,
) -> @publication.PublicationContract raise NodeHostFailure {
  if plan_names.length() != plan_wires.length() {
    raise InvalidCommand
  }
  let plans : Array[(String, String)] = []
  for index in 0..<plan_names.length() {
    plans.push((plan_names[index], plan_wires[index]))
  }
  let local_sources = Array::from_fixed_array(local_sources)
  let dependency_inventory = match dependency_wire {
    None => None
    Some(wire) =>
      match
        @publication.admit_captured_effect_source_dependencies(
          local_sources, wire, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => Some(value)
        Err(_) => raise InvalidCommand
      }
  }
  match
    @publication.issue_effectful_captured_run(
      run_definition,
      invocation,
      Array::from_fixed_array(definitions),
      Array::from_fixed_array(artifacts),
      manifest,
      receipt,
      Array::from_fixed_array(snapshots),
      Array::from_fixed_array(sources),
      local_sources,
      Array::from_fixed_array(advances),
      authoring,
      Array::from_fixed_array(models),
      preview,
      plans,
      max_wire_bytes,
      max_nodes,
      max_depth,
      dependency_inventory~,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_begin_effect_free_captured_run(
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
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  max_workspace : Int,
  content_generations : Array[@publication.BoundContentGeneration],
) -> @publication.CapturedRunIssuancePreparation {
  @publication.start_effect_free_captured_run(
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

pub fn strategy_begin_effectful_captured_run(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : Array[@publication.CapturedResultSnapshot],
  sources : Array[@publication.CapturedEffectSourceArtifact],
  local_sources : Array[@publication.CapturedLocalEffectSourceEvidence],
  advances : Array[@publication.PendingSourceStateAdvance],
  authoring : @publication.RunEvidenceValue,
  models : Array[@publication.RunEvidenceValue],
  preview : @publication.EffectPreviewIdentity,
  plan_names : Array[String],
  plan_wires : Array[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  dependency_wire : String?,
  max_workspace : Int,
  content_generations : Array[@publication.BoundContentGeneration],
) -> @publication.CapturedRunIssuancePreparation raise NodeHostFailure {
  if plan_names.length() != plan_wires.length() {
    raise InvalidCommand
  }
  let plans : Array[(String, String)] = []
  for index in 0..<plan_names.length() {
    plans.push((plan_names[index], plan_wires[index]))
  }
  let dependency_inventory = match dependency_wire {
    None => None
    Some(wire) =>
      match
        @publication.admit_captured_effect_source_dependencies(
          local_sources, wire, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => Some(value)
        Err(_) => raise InvalidCommand
      }
  }
  @publication.start_effectful_captured_run(
    run_definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    sources,
    local_sources,
    advances,
    authoring,
    models,
    preview,
    plans,
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    dependency_inventory~,
    content_generations~,
  )
}

///|
#export_name("strategyCapturedRunAdvance")
pub fn strategy_captured_run_advance(
  preparation : @publication.CapturedRunIssuancePreparation,
  quantum : Int,
) -> Bool raise NodeHostFailure {
  match preparation.advance(quantum) {
    Ok((done, _)) => done
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyCapturedRunFinish")
pub fn strategy_captured_run_finish(
  preparation : @publication.CapturedRunIssuancePreparation,
) -> @publication.PublicationContract raise NodeHostFailure {
  match preparation.finish() {
    Ok(contract) => contract
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyCapturedRunFinishRetained")
pub fn strategy_captured_run_finish_retained(
  preparation : @publication.CapturedRunIssuancePreparation,
) -> @publication.PublicationContract raise NodeHostFailure {
  match preparation.finish_retained() {
    Ok(contract) => contract
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyCapturedRunCancel")
pub fn strategy_captured_run_cancel(
  preparation : @publication.CapturedRunIssuancePreparation,
) -> Unit {
  preparation.cancel()
}

///|
#export_name("strategyCapturedRunFixturePhase")
pub fn strategy_captured_run_fixture_phase(
  preparation : @publication.CapturedRunIssuancePreparation,
) -> String {
  @publication.captured_run_preparation_fixture_phase(preparation)
}

///|
pub type StrategyHostStartEffectfulFinalReceipt = (
  @publication.PublicationContract,
  @publication.PublicationContract,
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.EffectPreviewIdentity,
  String,
  FixedArray[String],
  Int,
  Int,
  Int,
) -> @publication.PublicationContract?

///|
/// Issue the final Effectful Receipt only from an admitted computation chain
/// and the exact private Preview and Effect Set receipts. This is not apply
/// authority or a durable publication commit.

pub fn strategy_issue_effectful_final_run_receipt(
  prepare : (
    StrategyHostStartEffectfulFinalReceipt,
    StrategyHostPublicationInputArray,
  ) -> @publication.PublicationContract?,
) -> @publication.PublicationContract raise NodeHostFailure {
  match prepare(issue_strategy_effectful_final_receipt, Array::makei) {
    Some(value) => value
    None => raise InvalidCommand
  }
}

///|
fn issue_strategy_effectful_final_receipt(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  computation_receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
  set_receipt_wire : String,
  member_receipt_wires : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract? {
  let member_receipt_wires = member_receipt_wires[:]
  let final_receipt = match
    @publication.issue_effectful_final_run_receipt_view(
      run_definition, computation_receipt, captured_run, preview, set_receipt_wire,
      member_receipt_wires, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return None
  }
  match
    @publication.admit_effectful_final_run_evidence_with_outcomes_view(
      run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      computation_receipt,
      captured_run,
      preview,
      set_receipt_wire,
      member_receipt_wires,
      @publication.publication_contract_json(final_receipt),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(_) => Some(final_receipt)
    Err(_) => None
  }
}

///|
#export_name("strategyIssueEffectSetApplyReceiptFromMembers")
pub fn strategy_issue_effect_set_apply_receipt_from_members(
  preview : @publication.EffectPreviewIdentity,
  member_receipt_wires : FixedArray[String],
  replayed : FixedArray[Bool],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  let members : Array[@publication.PublicationContract] = []
  for wire in member_receipt_wires {
    match
      @publication.admit_publication_contract(
        "effect_apply_receipt", wire, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => members.push(value)
      Err(_) => raise InvalidCommand
    }
  }
  match
    @publication.issue_effect_set_apply_receipt_from_members_view(
      preview, members, replayed[:], max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectSetReceiptRunDisposition")
pub fn strategy_effect_set_receipt_run_disposition(
  preview : @publication.EffectPreviewIdentity,
  set_wire : String,
  member_wires : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.EffectRunPublicationDisposition raise NodeHostFailure {
  match
    @publication.admit_effect_set_apply_receipt_evidence_view(
      preview, set_wire, member_wires[:], max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => @publication.effect_set_apply_receipt_publication_disposition(value)
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_effect_reconciliation_run_state(
  preview : @publication.EffectPreviewIdentity,
  set_wire : String,
  member_wires : Array[String],
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise NodeHostFailure {
  match
    @publication.issue_effect_reconciliation_run_state_wire(
      preview, set_wire, member_wires, run_id, updated_at, declared_results, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPublicationContractName")
pub fn strategy_publication_contract_name(
  contract : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_name(contract)
}

///|
#export_name("strategyPublicationContractIdentityField")
pub fn strategy_publication_contract_identity_field(
  contract : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_identity_field(contract)
}

///|
#export_name("strategyPublicationContractIdentity")
pub fn strategy_publication_contract_identity(
  contract : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_identity(contract)
}

///|
#export_name("strategyPublicationContractJson")
pub fn strategy_publication_contract_json(
  contract : @publication.PublicationContract,
) -> String {
  @publication.publication_contract_json(contract)
}

///|
#export_name("strategyPublicationRecordTransition")
pub fn strategy_publication_record_transition(
  previous : @publication.PublicationContract?,
  next : @publication.PublicationContract,
  uncommitted_confirmed : Bool,
) -> Bool {
  @publication.validate_publication_record_transition(
    previous, next, uncommitted_confirmed,
  )
  is Ok(_)
}

///|
#export_name("strategyPublicationRecordAllowsCommit")
pub fn strategy_publication_record_allows_commit(
  record : @publication.PublicationContract,
) -> Bool {
  @publication.publication_record_allows_commit(record)
}

///|
#export_name("strategyPublicationAttemptAction")
pub fn strategy_publication_attempt_action(
  record : @publication.PublicationContract?,
  active_checked : Bool,
  index_issued : Bool,
) -> Int {
  @publication.publication_attempt_runtime_action_code(
    @publication.prepare_publication_attempt_step(
      record, active_checked, index_issued,
    ),
  )
}

///|
#export_name("strategyPublicationSetupAction")
pub fn strategy_publication_setup_action(
  existing_checked : Bool,
  existing_found : Bool,
  existing_evidence_validated : Bool,
  existing_finalized : Bool,
  initial_active_checked : Bool,
  contracts_persisted : Bool,
  attempt_created : Bool,
) -> Int {
  @publication.publication_setup_action_code(
    @publication.prepare_publication_setup_step(
      existing_checked, existing_found, existing_evidence_validated, existing_finalized,
      initial_active_checked, contracts_persisted, attempt_created,
    ),
  )
}

///|
#export_name("strategyPublicationCancellationAction")
pub fn strategy_publication_cancellation_action(
  record : @publication.PublicationContract?,
) -> Int {
  @publication.publication_cancellation_action_code(
    @publication.prepare_publication_cancellation_step(record),
  )
}

///|
#export_name("strategyCommittedPublicationFinalizationAction")
pub fn strategy_committed_publication_finalization_action(
  record : @publication.PublicationContract?,
) -> Int {
  @publication.publication_finalization_action_code(
    @publication.prepare_committed_publication_finalization(record),
  )
}

///|
#export_name("strategySupersededPublicationFinalizationAction")
pub fn strategy_superseded_publication_finalization_action(
  record : @publication.PublicationContract?,
) -> Int {
  @publication.publication_finalization_action_code(
    @publication.prepare_superseded_publication_finalization(record),
  )
}

///|
#export_name("strategyPublicationCommitFailureAction")
pub fn strategy_publication_commit_failure_action(
  reconciliation_attempted : Bool,
  reconciliation_failed : Bool,
  committed_found : Bool,
  unknown_append_attempted : Bool,
) -> Int {
  @publication.publication_commit_failure_action_code(
    @publication.prepare_publication_commit_failure_step(
      reconciliation_attempted, reconciliation_failed, committed_found, unknown_append_attempted,
    ),
  )
}

///|
#export_name("strategyPublicationUnknownRetryAction")
pub fn strategy_publication_unknown_retry_action(
  reconciliation_resolved : Bool,
  upstream_pending : Bool,
  upstream_retry_available : Bool,
  upstream_retry_attempted : Bool,
) -> Int {
  @publication.publication_unknown_retry_action_code(
    @publication.prepare_publication_unknown_retry_step(
      reconciliation_resolved, upstream_pending, upstream_retry_available, upstream_retry_attempted,
    ),
  )
}

///|
#export_name("strategyExistingDeliveryAttemptAction")
pub fn strategy_existing_delivery_attempt_action(
  record : @publication.PublicationContract?,
) -> Int {
  @publication.existing_delivery_attempt_action_code(
    @publication.prepare_existing_delivery_attempt(record),
  )
}

///|
#export_name("strategyBeginResultAccessProgress")
pub fn strategy_begin_result_access_progress() -> @publication.ResultAccessProgress {
  @publication.begin_result_access_progress()
}

///|
#export_name("strategyResultAccessProgressAction")
pub fn strategy_result_access_progress_action(
  progress : @publication.ResultAccessProgress,
) -> Int {
  @publication.result_access_progress_action_code(progress)
}

///|
#export_name("strategyRecordResultAccessRequestAuthorization")
pub fn strategy_record_result_access_request_authorization(
  progress : @publication.ResultAccessProgress,
  authorized : Bool,
) -> Bool {
  @publication.record_result_access_request_authorization(progress, authorized)
  is Ok(_)
}

///|
#export_name("strategyRecordResultAccessResolution")
pub fn strategy_record_result_access_resolution(
  progress : @publication.ResultAccessProgress,
  resolved : Bool,
) -> Bool {
  @publication.record_result_access_resolution(progress, resolved) is Ok(_)
}

///|
#export_name("strategyRecordResultAccessInitialAvailability")
pub fn strategy_record_result_access_initial_availability(
  progress : @publication.ResultAccessProgress,
  available : Bool,
) -> Bool {
  @publication.record_result_access_initial_availability(progress, available)
  is Ok(_)
}

///|
#export_name("strategyRecordResultAccessReadAdmission")
pub fn strategy_record_result_access_read_admission(
  progress : @publication.ResultAccessProgress,
  admitted : Bool,
) -> Bool {
  @publication.record_result_access_read_admission(progress, admitted) is Ok(_)
}

///|
#export_name("strategyRecordResultAccessGrant")
pub fn strategy_record_result_access_grant(
  progress : @publication.ResultAccessProgress,
  issued : Bool,
) -> Bool {
  @publication.record_result_access_grant(progress, issued) is Ok(_)
}

///|
#export_name("strategyDeliveryFailureTerminalAction")
pub fn strategy_delivery_failure_terminal_action(
  cancellation_observed : Bool,
) -> Int {
  @publication.delivery_failure_terminal_action_code(
    @publication.prepare_delivery_failure_terminal(cancellation_observed),
  )
}

///|
#export_name("strategyDeliveryRecordRetryAction")
pub fn strategy_delivery_record_retry_action(
  next_record : Int,
  record_count : Int,
) -> Int {
  @publication.delivery_record_retry_action_code(
    @publication.prepare_delivery_record_retry_step(next_record, record_count),
  )
}

///|
#export_name("strategyPublicationPreparedReleaseAction")
pub fn strategy_publication_prepared_release_action(
  current_index : Int,
  owner_count : Int,
  status_checked : Bool,
  pending : Bool,
  release_attempted : Bool,
) -> Int {
  @publication.publication_prepared_release_action_code(
    @publication.prepare_publication_prepared_release_step(
      current_index, owner_count, status_checked, pending, release_attempted,
    ),
  )
}

///|
#export_name("strategyPublicationCleanupOwnerAction")
pub fn strategy_publication_cleanup_owner_action(
  current_index : Int,
  owner_count : Int,
  status_checked : Bool,
  pending : Bool,
  retry_available : Bool,
  retry_attempted : Bool,
) -> Int {
  @publication.publication_cleanup_owner_action_code(
    @publication.prepare_publication_cleanup_owner_step(
      current_index, owner_count, status_checked, pending, retry_available, retry_attempted,
    ),
  )
}

///|
#export_name("strategyDurablePayloadFailureAction")
pub fn strategy_durable_payload_failure_action(
  writer_exists : Bool,
  writer_sealed : Bool,
  writer_cancel_attempted : Bool,
  prepared_pending : Bool,
  prepared_release_attempted : Bool,
  export_exists : Bool,
  export_released : Bool,
  export_cancel_attempted : Bool,
) -> Int {
  @publication.durable_payload_failure_action_code(
    @publication.prepare_durable_payload_failure_step(
      writer_exists, writer_sealed, writer_cancel_attempted, prepared_pending, prepared_release_attempted,
      export_exists, export_released, export_cancel_attempted,
    ),
  )
}

///|
#export_name("strategyRunPublicationChainValid")
pub fn strategy_run_publication_chain_valid(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  @publication.validate_run_publication_chain_from_views(
    run_definition, invocation, definitions[:], artifacts[:], manifest, max_wire_bytes,
    max_nodes, max_depth,
  )
  is Ok(_)
}

///|
/// Construct the complete name-sorted Manifest from admitted Run contracts.
/// The environment adapter cannot omit or rename a declared Result.
#export_name("strategyIssueResultManifest")
pub fn strategy_issue_result_manifest(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_result_manifest_from_views(
      run_definition, invocation, definitions[:], artifacts[:], max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueDurableResultBinding")
pub fn strategy_issue_durable_result_binding(
  run_definition : @publication.PublicationContract,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  artifact : @publication.PublicationContract,
  ordering : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  codec_contract_cid : String,
  result_fields : FixedArray[String],
  result_schema_wire : String,
  material_generation_cid : String,
  store_authority_cid : String,
  row_count : Int64,
  byte_count : Int64,
  physical_sha256 : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_durable_result_binding_from_view(
      run_definition, definition, invocation, artifact, ordering, retention, codec_contract_cid,
      result_fields[:], result_schema_wire, material_generation_cid, store_authority_cid,
      row_count, byte_count, physical_sha256, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssuePublicationRequest")
pub fn strategy_issue_publication_request(
  run_definition : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  namespace_id : String,
  authority_scope_cid : String,
  publication_policy_cid : String,
  publication_target_cid : String,
  requested_at : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_publication_request_from_view(
      run_definition, definitions[:], namespace_id, authority_scope_cid, publication_policy_cid,
      publication_target_cid, requested_at, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssuePublicationAttempt")
pub fn strategy_issue_publication_attempt(
  request : @publication.PublicationContract,
  run_definition : @publication.PublicationContract,
  attempt_id : String,
  fence_cid : String,
  external_idempotency_key : String?,
  started_at : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_publication_attempt(
      request, run_definition, attempt_id, fence_cid, external_idempotency_key, started_at,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPublicationPreflightValid")
pub fn strategy_publication_preflight_valid(
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  retentions : FixedArray[@publication.PublicationContract],
  computation_contract_cids : FixedArray[String],
  input_relation_cids : FixedArray[FixedArray[String]],
  scope_cids : FixedArray[String],
  effective_data_policy_cids : FixedArray[String],
  authority_scope_cids : FixedArray[String],
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  program_definition_cid : String,
) -> Bool {
  @publication.publication_preflight_valid_from_views(
    admission, run_definition, invocation, definitions[:], retentions[:], computation_contract_cids[:],
    input_relation_cids.length(), index => input_relation_cids[index][:], scope_cids[:],
    effective_data_policy_cids[:], authority_scope_cids[:], request, attempt, program_definition_cid,
  )
}

///|
#export_name("strategyIssuePublicIndexEntry")
pub fn strategy_issue_public_index_entry(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  durable_bindings : FixedArray[@publication.PublicationContract],
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  committed_at : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_public_index_entry_from_view(
      run_definition, invocation, manifest, receipt, captured_run, durable_bindings[:],
      request, attempt, committed_at, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPublicIndexSameCommittedContent")
pub fn strategy_public_index_same_committed_content(
  committed : @publication.PublicationContract,
  candidate : @publication.PublicationContract,
) -> Bool {
  @publication.public_index_same_committed_content(committed, candidate)
}

///|

pub fn strategy_issue_publication_record(
  attempt : @publication.PublicationContract,
  previous : @publication.PublicationContract?,
  state : String,
  observed_at : String,
  public_index_entry : @publication.PublicationContract?,
  failure_cid : String?,
  cleanup_owner_cids : Array[String],
  uncommitted_confirmed : Bool,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_publication_record(
      attempt, previous, state, observed_at, public_index_entry, failure_cid, cleanup_owner_cids,
      uncommitted_confirmed, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_effect_free_run_evidence_chain_valid(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  @publication.validate_effect_free_run_evidence_chain(
    run_definition, invocation, definitions, artifacts, manifest, receipt, captured_run,
    max_wire_bytes, max_nodes, max_depth,
  )
  is Ok(_)
}

///|
#export_name("strategyPublicationEvidenceWorkspace")
pub fn strategy_publication_evidence_workspace(max_nodes : Int) -> Int {
  @publication.publication_evidence_workspace(max_nodes)
}

///|
#export_name("strategyPublicationWorkQuantum")
pub fn strategy_publication_work_quantum() -> Int {
  @publication.PUBLICATION_WORK_QUANTUM
}

///|
pub type StrategyHostPublicationInputArray = (
  Int,
  (Int) -> @publication.PublicationContract,
) -> Array[@publication.PublicationContract]

///|
pub type StrategyHostStartEffectFreeChainCheck = (
  @publication.PublicationContract,
  @publication.PublicationContract,
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  Int,
  Int,
  Int,
  Int,
) -> @publication.ComputationEvidenceCheck

///|

pub fn strategy_begin_effect_free_chain_check(
  prepare : (
    StrategyHostStartEffectFreeChainCheck,
    StrategyHostPublicationInputArray,
  ) -> @publication.ComputationEvidenceCheck,
) -> @publication.ComputationEvidenceCheck {
  prepare(@publication.start_effect_free_run_evidence_check, Array::makei)
}

///|

pub fn strategy_begin_effect_free_chain_check_retained(
  original : @publication.CapturedRunIssuancePreparation,
  prepare : (
    StrategyHostStartEffectFreeChainCheck,
    StrategyHostPublicationInputArray,
  ) -> @publication.ComputationEvidenceCheck,
) -> @publication.ComputationEvidenceCheck {
  prepare(
    (
      run_definition, invocation, definitions, artifacts, manifest, receipt,
      captured_run, max_wire_bytes, max_nodes, max_depth, max_workspace,
    ) => @publication.start_effect_free_run_evidence_check_retained(
      original, run_definition, invocation, definitions, artifacts, manifest, receipt, captured_run,
      max_wire_bytes, max_nodes, max_depth, max_workspace,
    ),
    Array::makei,
  )
}

///|
#export_name("strategyEffectFreeChainCheckAdvance")
pub fn strategy_effect_free_chain_check_advance(
  preparation : @publication.ComputationEvidenceCheck,
  quantum : Int,
) -> Int {
  // Stable JS boundary: -1 is refusal, 0 is pending, and 1 is complete.
  match preparation.advance(quantum) {
    Ok((done, _)) => if done { 1 } else { 0 }
    Err(_) => -1
  }
}

///|
#export_name("strategyEffectFreeChainCheckFinish")
pub fn strategy_effect_free_chain_check_finish(
  preparation : @publication.ComputationEvidenceCheck,
) -> Bool {
  preparation.finish() is Ok(_)
}

///|
#export_name("strategyEffectFreeChainCheckCancel")
pub fn strategy_effect_free_chain_check_cancel(
  preparation : @publication.ComputationEvidenceCheck,
) -> Unit {
  preparation.cancel()
}

///|
#export_name("strategyEffectFreeChainCheckFixturePhase")
pub fn strategy_effect_free_chain_check_fixture_phase(
  preparation : @publication.ComputationEvidenceCheck,
) -> String {
  @publication.computation_evidence_check_fixture_phase(preparation)
}

///|

pub fn strategy_effectful_computation_evidence_chain_valid(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  computation_receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  @publication.validate_effectful_computation_evidence_chain(
    run_definition, invocation, definitions, artifacts, manifest, computation_receipt,
    captured_run, preview, max_wire_bytes, max_nodes, max_depth,
  )
  is Ok(_)
}

///|

pub fn strategy_captured_effect_source_recovery_inventory_valid(
  preview : @publication.EffectPreviewIdentity,
  member_indices : Array[Int],
  artifacts : Array[@publication.PublicationContract],
) -> Bool {
  @publication.captured_effect_source_recovery_inventory_valid(
    preview, member_indices, artifacts,
  )
}

///|
#export_name("strategyCapturedEffectSourceMatchesPreview")
pub fn strategy_captured_effect_source_matches_preview(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  invocation : @publication.PublicationContract,
  source : @publication.CapturedEffectSourceArtifact,
  local_evidence : @publication.CapturedLocalEffectSourceEvidence,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool raise NodeHostFailure {
  if @publication.captured_effect_source_matches_preview(
      preview, member_index, invocation, source, local_evidence, store_authority_cid,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    true
  } else {
    raise InvalidCommand
  }
}

///|
#export_name("strategyAdmitCapturedEffectSourceFromCapture")
pub fn strategy_admit_captured_effect_source_from_capture(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  invocation : @publication.PublicationContract,
  artifact : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.CapturedEffectSourceArtifact raise NodeHostFailure {
  match
    @publication.admit_captured_effect_source_from_capture(
      preview, member_index, invocation, artifact, captured, store_authority_cid,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(source) => source
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_captured_effect_source_inventory_from_capture_valid(
  preview : @publication.EffectPreviewIdentity,
  member_indices : Array[Int],
  artifacts : Array[@publication.PublicationContract],
  invocation : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  @publication.captured_effect_source_inventory_from_capture_valid(
    preview, member_indices, artifacts, invocation, captured, store_authority_cid,
    max_wire_bytes, max_nodes, max_depth,
  )
}

///|

pub fn strategy_effect_free_publication_commit_valid(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  derivations : Array[@publication.PublicationContract],
  orderings : Array[@publication.PublicationContract],
  retentions : Array[@publication.PublicationContract],
  durable_bindings : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index_entry : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  @publication.validate_effect_free_publication_commit_with_result_evidence(
    run_definition, invocation, definitions, artifacts, derivations, orderings, retentions,
    durable_bindings, manifest, receipt, captured_run, request, attempt, index_entry,
    max_wire_bytes, max_nodes, max_depth,
  )
  is Ok(_)
}

///|
pub type StrategyHostStartEffectFreeCommitCheck = (
  @publication.PublicationContract,
  @publication.PublicationContract,
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  Int,
  Int,
  Int,
  Int,
) -> @publication.PublicationCommitPreparation

///|

pub fn strategy_begin_effect_free_commit_check(
  prepare : (
    StrategyHostStartEffectFreeCommitCheck,
    StrategyHostPublicationInputArray,
  ) -> @publication.PublicationCommitPreparation,
) -> @publication.PublicationCommitPreparation {
  prepare(@publication.start_effect_free_publication_commit_check, Array::makei)
}

///|

pub fn strategy_begin_effect_free_commit_check_retained(
  original : @publication.CapturedRunIssuancePreparation,
  prepare : (
    StrategyHostStartEffectFreeCommitCheck,
    StrategyHostPublicationInputArray,
  ) -> @publication.PublicationCommitPreparation,
) -> @publication.PublicationCommitPreparation {
  prepare(
    (
      run_definition, invocation, definitions, artifacts, derivations, orderings,
      retentions, durable_bindings, manifest, receipt, captured_run, request,
      attempt, index_entry, max_wire_bytes, max_nodes, max_depth, max_workspace,
    ) => @publication.start_effect_free_publication_commit_check_retained(
      original, run_definition, invocation, definitions, artifacts, derivations, orderings,
      retentions, durable_bindings, manifest, receipt, captured_run, request, attempt, index_entry,
      max_wire_bytes, max_nodes, max_depth, max_workspace,
    ),
    Array::makei,
  )
}

///|
#export_name("strategyEffectFreeCommitCheckAdvance")
pub fn strategy_effect_free_commit_check_advance(
  preparation : @publication.PublicationCommitPreparation,
  quantum : Int,
) -> Int {
  // Stable JS boundary: -1 is refusal, 0 is pending, and 1 is complete.
  match preparation.advance(quantum) {
    Ok((done, _)) => if done { 1 } else { 0 }
    Err(_) => -1
  }
}

///|
#export_name("strategyEffectFreeCommitCheckFinish")
pub fn strategy_effect_free_commit_check_finish(
  preparation : @publication.PublicationCommitPreparation,
) -> Bool {
  preparation.finish() is Ok(_)
}

///|
#export_name("strategyEffectFreeCommitCheckCancel")
pub fn strategy_effect_free_commit_check_cancel(
  preparation : @publication.PublicationCommitPreparation,
) -> Unit {
  preparation.cancel()
}

///|
#export_name("strategyEffectFreeCommitCheckFixturePhase")
pub fn strategy_effect_free_commit_check_fixture_phase(
  preparation : @publication.PublicationCommitPreparation,
) -> String {
  @publication.publication_commit_preparation_fixture_phase(preparation)
}

///|
pub type StrategyHostStartEffectfulCommitCheck = (
  @publication.PublicationContract,
  @publication.PublicationContract,
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  Array[@publication.PublicationContract],
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.EffectPreviewIdentity,
  String,
  FixedArray[String],
  String,
  @publication.PublicationContract,
  @publication.PublicationContract,
  @publication.PublicationContract,
  Int,
  Int,
  Int,
) -> Bool

///|
/// The final Effectful Receipt, not its computation Receipt, is indexed.
/// The Host must separately prove checked kind and current apply authority.

pub fn strategy_effectful_publication_commit_valid(
  prepare : (StrategyHostStartEffectfulCommitCheck, StrategyHostPublicationInputArray) -> Bool,
) -> Bool {
  prepare(check_strategy_effectful_publication_commit, Array::makei)
}

///|
fn check_strategy_effectful_publication_commit(
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  derivations : Array[@publication.PublicationContract],
  orderings : Array[@publication.PublicationContract],
  retentions : Array[@publication.PublicationContract],
  durable_bindings : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  computation_receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
  set_receipt_wire : String,
  member_receipt_wires : FixedArray[String],
  final_receipt_wire : String,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index_entry : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  @publication.validate_effectful_publication_commit_with_result_evidence_view(
    run_definition, invocation, definitions, artifacts, derivations, orderings, retentions,
    durable_bindings, manifest, computation_receipt, captured_run, preview, set_receipt_wire,
    member_receipt_wires[:], final_receipt_wire, request, attempt, index_entry, max_wire_bytes,
    max_nodes, max_depth,
  )
  is Ok(_)
}

///|
#export_name("strategyDeliveryRecordTransition")
pub fn strategy_delivery_record_transition(
  previous : @publication.PublicationContract?,
  next : @publication.PublicationContract,
) -> Bool {
  @publication.validate_delivery_record_transition(previous, next) is Ok(_)
}

///|
#export_name("strategyDeliverySuccessValid")
pub fn strategy_delivery_success_valid(
  attempt : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  record : @publication.PublicationContract,
) -> Bool {
  @publication.validate_delivery_success_evidence(attempt, receipt, record)
  is Ok(_)
}

///|
#export_name("strategyResultSerializationContractCid")
pub fn strategy_result_serialization_contract_cid(
  format : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise NodeHostFailure {
  match
    @publication.result_serialization_contract_cid(
      format, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("clientPublicationCapacityFits")
pub fn client_publication_capacity_fits(values : FixedArray[Int64]) -> Bool {
  @publication_host.publication_capacity_preflight_fits(values)
}

///|

pub fn strategy_describe_committed_result(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  result_name : String,
  bindings : Array[@publication.PublicationContract],
  definition : @publication.PublicationContract,
  schema_wire : String,
  format : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise NodeHostFailure {
  match
    @publication.describe_committed_result(
      index, manifest, result_name, bindings, definition, schema_wire, format, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(wire) => wire
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueManifestReadGrant")
pub fn strategy_issue_manifest_read_grant(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  principal_id : String,
  purpose : String,
  data_ceiling_cid : String,
  max_bytes : Int64,
  max_uses : Int,
  expires_at : String,
  authorization_context_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_manifest_read_grant(
      index, manifest, principal_id, purpose, data_ceiling_cid, max_bytes, max_uses,
      expires_at, authorization_context_cid, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueResultReadGrant")
pub fn strategy_issue_result_read_grant(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  result_names : FixedArray[String],
  formats : FixedArray[String],
  principal_id : String,
  purpose : String,
  data_ceiling_cid : String,
  max_bytes : Int64,
  max_uses : Int,
  expires_at : String,
  authorization_context_cid : String,
  egress_admission_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_result_read_grant_from_views(
      index,
      manifest,
      result_names.exact_view(),
      formats.exact_view(),
      principal_id,
      purpose,
      data_ceiling_cid,
      max_bytes, max_uses, expires_at, authorization_context_cid, egress_admission_cid,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueDeliveryAttempt")
pub fn strategy_issue_delivery_attempt(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  result_name : String,
  format : String,
  attempt_id : String,
  requested_at : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_delivery_attempt(
      index, manifest, grant, result_name, format, attempt_id, requested_at, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyDeliveryResultDefinitionCid")
pub fn strategy_delivery_result_definition_cid(
  manifest : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
) -> String raise NodeHostFailure {
  match @publication.delivery_result_definition_cid(manifest, attempt) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultReadRetentionPolicyCid")
pub fn strategy_result_read_retention_policy_cid(
  manifest : @publication.PublicationContract,
  result_name : String,
) -> String raise NodeHostFailure {
  match @publication.result_read_retention_policy_cid(manifest, result_name) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyManifestResultNames")
pub fn strategy_manifest_result_names(
  manifest : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise NodeHostFailure {
  match
    @publication.manifest_result_names_json(
      manifest, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultReadDefinitionCid")
pub fn strategy_result_read_definition_cid(
  manifest : @publication.PublicationContract,
  result_name : String,
) -> String raise NodeHostFailure {
  match @publication.result_read_definition_cid(manifest, result_name) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRunDefinitionRunId")
pub fn strategy_run_definition_run_id(
  run_definition : @publication.PublicationContract,
) -> String raise NodeHostFailure {
  match @publication.run_definition_run_id(run_definition) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultReadAvailability")
pub fn strategy_result_read_availability(
  manifest : @publication.PublicationContract,
  result_name : String,
  retention : @publication.PublicationContract,
  observed_at : String,
) -> String raise NodeHostFailure {
  match
    @publication.result_read_availability(
      manifest, result_name, retention, observed_at,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultMetadataRetentionState")
pub fn strategy_result_metadata_retention_state(
  retention : @publication.PublicationContract,
  observed_at : String,
) -> String raise NodeHostFailure {
  match @publication.result_metadata_retention_state(retention, observed_at) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueResultRetentionExtension")
pub fn strategy_issue_result_retention_extension(
  base : @publication.PublicationContract,
  available_until : String,
  admitted_at : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_result_retention_extension(
      base, available_until, admitted_at, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultReadExtendedAvailability")
pub fn strategy_result_read_extended_availability(
  manifest : @publication.PublicationContract,
  result_name : String,
  base : @publication.PublicationContract,
  extension : @publication.PublicationContract,
  observed_at : String,
) -> String raise NodeHostFailure {
  match
    @publication.result_read_extended_availability(
      manifest, result_name, base, extension, observed_at,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultRetentionClockContractCid")
pub fn strategy_result_retention_clock_contract_cid(
  retention : @publication.PublicationContract,
) -> String raise NodeHostFailure {
  match @publication.result_retention_clock_contract_cid(retention) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyTrustedClockNotBefore")
pub fn strategy_trusted_clock_not_before(
  previous : String?,
  observed_at : String,
) -> Bool {
  @publication.trusted_clock_not_before(previous, observed_at)
}

///|
#export_name("strategyPublicationSnapshotState")
pub fn strategy_publication_snapshot_state(
  record : @publication.PublicationContract?,
  index : @publication.PublicationContract,
) -> String raise NodeHostFailure {
  match
    @publication.project_publication_snapshot(
      record,
      @publication.IndexCommitted(index),
    ) {
    Ok(value) => @publication.publication_snapshot_state_text(value)
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueSucceededRunState")
pub fn strategy_issue_succeeded_run_state(
  run_id : String,
  updated_at : String,
  declared_results : FixedArray[String],
  names : FixedArray[String],
  states : FixedArray[String],
  reasons : FixedArray[String],
  observed_at : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise NodeHostFailure {
  match
    @publication.issue_succeeded_run_state_wire_view(
      run_id, updated_at, declared_results[:], names[:], states[:], reasons[:], observed_at[:],
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyResultReadGrantAllowsBytes")
pub fn strategy_result_read_grant_allows_bytes(
  grant : @publication.PublicationContract,
  byte_count : Int64,
) -> Bool {
  @publication.result_read_grant_allows_bytes(grant, byte_count)
}

///|
#export_name("strategyManifestReadGrantAllowsBytes")
pub fn strategy_manifest_read_grant_allows_bytes(
  grant : @publication.PublicationContract,
  byte_count : Int64,
) -> Bool {
  @publication.manifest_read_grant_allows_bytes(grant, byte_count)
}

///|
#export_name("strategyManifestReadGrantValidAt")
pub fn strategy_manifest_read_grant_valid_at(
  grant : @publication.PublicationContract,
  observed_at : String,
) -> Bool {
  @publication.manifest_read_grant_valid_at(grant, observed_at)
}

///|
#export_name("strategyResultReadGrantValidAt")
pub fn strategy_result_read_grant_valid_at(
  grant : @publication.PublicationContract,
  observed_at : String,
) -> Bool {
  @publication.result_read_grant_valid_at(grant, observed_at)
}

///|
#export_name("strategyIssueResultDeliveryReceipt")
pub fn strategy_issue_result_delivery_receipt(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  delivered_byte_count : Int64,
  delivered_sha256 : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_result_delivery_receipt(
      index, manifest, grant, attempt, delivered_byte_count, delivered_sha256, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_issue_delivery_record(
  attempt : @publication.PublicationContract,
  previous : @publication.PublicationContract?,
  state : String,
  confirmed_byte_count : Int64,
  exposure : String,
  possible_unconfirmed_max_bytes : Int64?,
  delivered_sha256 : String?,
  receipt : @publication.PublicationContract?,
  failure_cid : String?,
  observed_at : String,
  cleanup_owner_cids : Array[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_delivery_record(
      attempt, previous, state, confirmed_byte_count, exposure, possible_unconfirmed_max_bytes,
      delivered_sha256, receipt, failure_cid, observed_at, cleanup_owner_cids, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPrepareResultDeliverySuccess")
pub fn strategy_prepare_result_delivery_success(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  streaming : @publication.PublicationContract,
  confirmed_bytes : Int64,
  delivered_sha256 : String,
  observed_at : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> FixedArray[@publication.PublicationContract] raise NodeHostFailure {
  match
    @publication.prepare_result_delivery_success(
      index, manifest, grant, attempt, streaming, confirmed_bytes, delivered_sha256,
      observed_at, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok((receipt, record)) => [receipt, record]
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPrepareResultDeliverySerializer")
pub fn strategy_prepare_result_delivery_serializer(
  format : String,
  schema_wire : String,
  fields : FixedArray[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.ResultDeliverySerializer raise NodeHostFailure {
  match
    @publication.prepare_result_delivery_serializer_from_view(
      format,
      schema_wire,
      fields.exact_view(),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyBeginResultDelivery")
pub fn strategy_begin_result_delivery(
  serializer : @publication.ResultDeliverySerializer,
) -> Bytes raise NodeHostFailure {
  match @publication.begin_result_delivery_bytes(serializer) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyNextResultDeliveryRow")
pub fn strategy_next_result_delivery_row(
  serializer : @publication.ResultDeliverySerializer,
  row_wire : String,
) -> Bytes raise NodeHostFailure {
  match @publication.next_result_delivery_row_bytes(serializer, row_wire) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyFinishResultDelivery")
pub fn strategy_finish_result_delivery(
  serializer : @publication.ResultDeliverySerializer,
) -> Bytes raise NodeHostFailure {
  match @publication.finish_result_delivery_bytes(serializer) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPrepareDurableResultRowFrames")
pub fn strategy_prepare_durable_result_row_frames(
  max_bytes : Int64,
  max_rows : Int64,
  max_row_bytes : Int,
  max_depth : Int,
  max_frame_bytes : Int,
) -> @publication.DurableResultRowFrames raise NodeHostFailure {
  match
    @publication.prepare_durable_result_row_frames(
      max_bytes, max_rows, max_row_bytes, max_depth, max_frame_bytes,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyPrepareGrowingDurableResultRowFrames")
pub fn strategy_prepare_growing_durable_result_row_frames(
  max_bytes : Int64, max_rows : Int64, max_row_bytes : Int,
  max_depth : Int, max_frame_bytes : Int,
) -> @publication.DurableResultRowFrames raise NodeHostFailure {
  match @publication.prepare_growing_durable_result_row_frames(
    max_bytes, max_rows, max_row_bytes, max_depth, max_frame_bytes,
  ) { Ok(value) => value; Err(_) => raise InvalidCommand }
}

///|
#export_name("strategyDurableResultRowFrameGrowth")
pub fn strategy_durable_result_row_frame_growth(
  frames : @publication.DurableResultRowFrames, bytes : Int,
) -> Int raise NodeHostFailure {
  match @publication.durable_result_row_frame_growth(frames, bytes) {
    Ok(value) => value; Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyGrowDurableResultRowFrameBuffer")
pub fn strategy_grow_durable_result_row_frame_buffer(
  frames : @publication.DurableResultRowFrames, bytes : Int,
) -> Unit raise NodeHostFailure {
  match @publication.grow_durable_result_row_frame_buffer(frames, bytes) {
    Ok(value) => value; Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyFeedDurableResultRowFrames")
pub fn strategy_feed_durable_result_row_frames(
  frames : @publication.DurableResultRowFrames,
  chunk : Bytes,
) -> @publication_js.JsDurableResultRows raise NodeHostFailure {
  match @publication_js.feed_durable_result_row_frames(frames, chunk) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyFinishDurableResultRowFrames")
pub fn strategy_finish_durable_result_row_frames(
  frames : @publication.DurableResultRowFrames,
) -> FixedArray[Int64] raise NodeHostFailure {
  match @publication.finish_durable_result_row_frames(frames) {
    Ok(value) => [value.bytes, value.rows]
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyCancelDurableResultRowFrames")
pub fn strategy_cancel_durable_result_row_frames(
  frames : @publication.DurableResultRowFrames,
) -> Unit {
  @publication.cancel_durable_result_row_frames(frames)
}

///|
#export_name("strategyHostFinished")
pub fn strategy_host_finished(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Bool {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  let first = @strategy.captured_compute_first_task(run)
  for task in first..<strategy_host_count(host) {
    if !@strategy.captured_task_completed(run, task) {
      return false
    }
  }
  true
}

///|
/// Seal the per-task activation requirement on this Run before any installed
/// implementation can start a task. It cannot be removed.
#export_name("strategyHostRequireActivation")
pub fn strategy_host_require_activation(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Unit {
  @strategy.require_captured_task_activation(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
  )
}

///|
/// Explicit no-protected-scope coverage for exactly the next ready task. The
/// Host states it only after its local coverage check (in-process Site, pure
/// compute over captured inputs); protected placements need an evaluated
/// dispatch authorization instead.
#export_name("strategyHostCoverActivation")
pub fn strategy_host_cover_activation(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
) -> Bool {
  @strategy.authorize_captured_task_activation(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    task,
    @strategy.task_activation_covered(),
  )
  is Ok(_)
}

///|
#export_name("strategyHostStop")
pub fn strategy_host_stop(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Unit {
  @host_driver.stop_dispatch_driver(@builtin.configured_host_driver(host))
}

///|
#export_name("strategyHostCloseOutputs")
pub fn strategy_host_close_outputs(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Unit {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  let first = @strategy.captured_compute_first_task(run)
  for task = strategy_host_count(host) - 1; task >= first; task = task - 1 {
    @strategy.close_captured_task_output(run, task)
  }
}

///|
#export_name("strategyHostOutput")
pub fn strategy_host_output(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int,
) -> @execution.CompletedOutput? {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  @strategy.captured_task_target(run, task).bind(target => {
    @strategy.captured_task_output(run, task, target)
  })
}

///|
/// Begin a bounded canonical typed-row export from the exact completed output.
/// The output remains owned by the common execution graph; this handle only
/// owns the export traversal and receipt.
#export_name("strategyHostOutputExportBegin")
pub fn strategy_host_output_export_begin(
  output : @execution.CompletedOutput,
  max_rows : Int,
  max_value_nodes : Int,
  max_value_text_bytes : Int,
  max_value_depth : Int,
  max_value_work : Int,
  max_wire_bytes : Int,
  max_wire_nodes : Int,
  max_wire_depth : Int,
  max_columns : Int,
  max_order_work : Int,
  max_logical_wire_bytes : Int,
  max_logical_wire_nodes : Int,
  max_logical_wire_depth : Int,
  max_schema_fields : Int,
  max_schema_bytes : Int,
  max_schema_nodes : Int,
  max_schema_depth : Int,
  max_batch_bytes : Int,
) -> StrategyHostOutputExport raise NodeHostFailure {
  {
    core: strategy_publication_output_result(
      @publication_host.prepare_publication_output_export(output, {
        max_result_fields: 0,
        max_result_mapping_work: 0,
        max_result_order_work: 0,
        max_result_workspace_entries: 0,
        max_rows,
        values: {
          max_nodes: max_value_nodes,
          max_text_bytes: max_value_text_bytes,
          max_depth: max_value_depth,
          max_work: max_value_work,
        },
        payload_wire: {
          max_columns,
          max_order_work,
          max_bytes: max_wire_bytes,
          max_nodes: max_wire_nodes,
          max_depth: max_wire_depth,
        },
        logical_wire: {
          max_columns,
          max_order_work,
          max_bytes: max_logical_wire_bytes,
          max_nodes: max_logical_wire_nodes,
          max_depth: max_logical_wire_depth,
        },
        schema: {
          max_fields: max_schema_fields,
          max_bytes: max_schema_bytes,
          max_nodes: max_schema_nodes,
          max_depth: max_schema_depth,
        },
        max_batch_bytes,
      }),
    ),
    managed_import: None,
  }
}

///|
/// Begin an export for one exact checked Named Result occurrence. The common
/// graph supplies both the completed producer and its opaque ResultPort; the
/// adapter cannot replace either with a task number or an authored name.
#export_name("strategyHostResultOutputExportBegin")
pub fn strategy_host_result_output_export_begin(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  result : Int,
  max_result_fields : Int,
  max_result_mapping_work : Int,
  max_result_order_work : Int,
  max_result_workspace_entries : Int,
  max_rows : Int,
  max_value_nodes : Int,
  max_value_text_bytes : Int,
  max_value_depth : Int,
  max_value_work : Int,
  max_wire_bytes : Int,
  max_wire_nodes : Int,
  max_wire_depth : Int,
  max_columns : Int,
  max_order_work : Int,
  max_logical_wire_bytes : Int,
  max_logical_wire_nodes : Int,
  max_logical_wire_depth : Int,
  max_schema_fields : Int,
  max_schema_bytes : Int,
  max_schema_nodes : Int,
  max_schema_depth : Int,
  max_batch_bytes : Int,
) -> StrategyHostOutputExport raise NodeHostFailure {
  strategy_host_result_output_export_begin_converted(
    host,
    result,
    max_result_fields,
    max_result_mapping_work,
    max_result_order_work,
    max_result_workspace_entries,
    max_rows,
    max_value_nodes,
    max_value_text_bytes,
    max_value_depth,
    max_value_work,
    max_wire_bytes,
    max_wire_nodes,
    max_wire_depth,
    max_columns,
    max_order_work,
    max_logical_wire_bytes,
    max_logical_wire_nodes,
    max_logical_wire_depth,
    max_schema_fields,
    max_schema_bytes,
    max_schema_nodes,
    max_schema_depth,
    max_batch_bytes,
    None,
  )
}

///|
/// Export a retained Result through an independently held cell view. The
/// publication owner validates that the view belongs to the exact occurrence.
#export_name("strategyHostResultOutputExportBeginConverted")
pub fn strategy_host_result_output_export_begin_converted(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  result : Int,
  max_result_fields : Int,
  max_result_mapping_work : Int,
  max_result_order_work : Int,
  max_result_workspace_entries : Int,
  max_rows : Int,
  max_value_nodes : Int,
  max_value_text_bytes : Int,
  max_value_depth : Int,
  max_value_work : Int,
  max_wire_bytes : Int,
  max_wire_nodes : Int,
  max_wire_depth : Int,
  max_columns : Int,
  max_order_work : Int,
  max_logical_wire_bytes : Int,
  max_logical_wire_nodes : Int,
  max_logical_wire_depth : Int,
  max_schema_fields : Int,
  max_schema_bytes : Int,
  max_schema_nodes : Int,
  max_schema_depth : Int,
  max_batch_bytes : Int,
  converted_output : @execution.CompletedOutput?,
) -> StrategyHostOutputExport raise NodeHostFailure {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  {
    core: strategy_publication_output_result(
      @publication_host.prepare_captured_result_publication_export(
        run,
        result,
        {
          max_result_fields,
          max_result_mapping_work,
          max_result_order_work,
          max_result_workspace_entries,
          max_rows,
          values: {
            max_nodes: max_value_nodes,
            max_text_bytes: max_value_text_bytes,
            max_depth: max_value_depth,
            max_work: max_value_work,
          },
          payload_wire: {
            max_columns,
            max_order_work,
            max_bytes: max_wire_bytes,
            max_nodes: max_wire_nodes,
            max_depth: max_wire_depth,
          },
          logical_wire: {
            max_columns,
            max_order_work,
            max_bytes: max_logical_wire_bytes,
            max_nodes: max_logical_wire_nodes,
            max_depth: max_logical_wire_depth,
          },
          schema: {
            max_fields: max_schema_fields,
            max_bytes: max_schema_bytes,
            max_nodes: max_schema_nodes,
            max_depth: max_schema_depth,
          },
          max_batch_bytes,
        },
        converted_output?,
      ),
    ),
    managed_import: None,
  }
}

///|
/// Admit the exact retained managed Relation selected by the common graph.
#export_name("strategyHostManagedResultImportBegin")
pub fn strategy_host_managed_result_import_begin(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  result : Int,
  output : @execution.ManagedCompletedOutput[Int],
  material : @execution.ManagedRetainedOutput[Int],
  max_result_fields : Int,
  max_result_mapping_work : Int,
  max_result_order_work : Int,
  max_result_workspace_entries : Int,
  max_rows : Int,
  max_value_nodes : Int,
  max_value_text_bytes : Int,
  max_value_depth : Int,
  max_value_work : Int,
  max_wire_bytes : Int,
  max_wire_nodes : Int,
  max_wire_depth : Int,
  max_columns : Int,
  max_order_work : Int,
  max_logical_wire_bytes : Int,
  max_logical_wire_nodes : Int,
  max_logical_wire_depth : Int,
  max_schema_fields : Int,
  max_schema_bytes : Int,
  max_schema_nodes : Int,
  max_schema_depth : Int,
  max_batch_bytes : Int,
) -> StrategyHostManagedResultImport raise NodeHostFailure {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_result_task(graph, result) is Some(task) &&
    @strategy.graph_result_occurrence(graph, result) is Some(occurrence) &&
    @strategy.graph_result_name(graph, result) is Some(result_name) &&
    @strategy.captured_task_target(run, task) is Some(target) &&
    @strategy.captured_managed_task_output_matches(run, task, target, output) else {
    raise InvalidCommand
  }
  let definition = match
    @publication.prepare_result_definition(
      @strategy.graph_program_definition_cid(graph),
      result_name,
    ) {
    Ok(value) => @publication.result_definition_contract(value)
    Err(_) => raise InvalidCommand
  }
  let values : @execution.ValueLimits = {
    max_nodes: max_value_nodes,
    max_text_bytes: max_value_text_bytes,
    max_depth: max_value_depth,
    max_work: max_value_work,
  }
  // The managed bridge admits original producer names before Result
  // projection. Reuse this exact Run's sealed Local metadata allowance;
  // final schema bytes belong only to the projected durable Result encoder.
  // LOCAL_PUBLICATION_BRIDGE_POLICY_BEGIN
  let bridge_limits = match @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ) {
    Some(original_module) => @publication_local_driver.local_publication_bridge_limits(original_module, run)
    None => None
  }
  // LOCAL_PUBLICATION_BRIDGE_POLICY_END
  // Non-Local callers keep their explicit legacy bridge profile. No Local
  // funding is inferred for an unrelated backend or an unsealed installation.
  let bridge_entries = bridge_limits.map(value => value.entries)
    .unwrap_or(max_result_workspace_entries)
  let bridge_name_bytes = bridge_limits.map(value => value.name_bytes)
    .unwrap_or(max_schema_bytes)
  let bridge = match
    @execution.prepare_managed_publication_bridge(
      output, material,
      bridge_limits.map(value => value.max_rows).unwrap_or(max_rows),
      bridge_limits.map(value => value.values).unwrap_or(values),
      bridge_entries, bridge_name_bytes,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
  {
    bridge,
    source_row_limits: bridge_limits.map(value => value.row),
    occurrence,
    definition,
    run,
    result,
    output,
    limits: {
      max_result_fields,
      max_result_mapping_work,
      max_result_order_work,
      max_result_workspace_entries,
      max_rows,
      values,
      payload_wire: {
        max_columns,
        max_order_work,
        max_bytes: max_wire_bytes,
        max_nodes: max_wire_nodes,
        max_depth: max_wire_depth,
      },
      logical_wire: {
        max_columns,
        max_order_work,
        max_bytes: max_logical_wire_bytes,
        max_nodes: max_logical_wire_nodes,
        max_depth: max_logical_wire_depth,
      },
      schema: {
        max_fields: max_schema_fields,
        max_bytes: max_schema_bytes,
        max_nodes: max_schema_nodes,
        max_depth: max_schema_depth,
      },
      max_batch_bytes,
    },
    open: true,
  }
}

///|
#export_name("strategyHostManagedResultImportAppend")
pub fn strategy_host_managed_result_import_append(
  value : StrategyHostManagedResultImport,
  row : String,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  max_text_bytes : Int,
) -> Unit raise NodeHostFailure {
  if !value.open {
    raise InvalidCommand
  }
  match
    @execution.append_managed_publication_bridge_wire(value.bridge, row,
      value.source_row_limits.unwrap_or({
        // Explicit legacy non-Local decoder profile only. Installed Local
        // re-admission consumes its original policy snapshot from begin.
        max_bytes,
        max_nodes,
        max_depth,
        max_text_bytes,
      })) {
    Ok(_) => ()
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyHostManagedResultImportFinish")
pub fn strategy_host_managed_result_import_finish(
  value : StrategyHostManagedResultImport,
) -> StrategyHostOutputExport raise NodeHostFailure {
  if !value.open {
    raise InvalidCommand
  }
  value.open = false
  let output = match
    @execution.finish_managed_publication_bridge(value.bridge) {
    Ok(output) => output
    Err(_) => raise InvalidCommand
  }
  match
    @publication_host.prepare_result_publication_export(
      output,
      value.occurrence,
      value.definition,
      value.limits,
    ) {
    Ok(core) => { core, managed_import: Some(value.bridge), }
    Err(issue) => {
      @execution.close_managed_publication_bridge(value.bridge)
      strategy_publication_output_result(Err(issue))
    }
  }
}

///|
struct StrategyHostResultTransformation {
  core : @publication_host.CapturedClientResultTransformation
  bridge : @execution.ManagedPublicationBridge[Int]?
  mut open : Bool
}

///|
#export_name("strategyHostResultTransformationBegin")
pub fn strategy_host_result_transformation_begin(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  result : Int,
  max_result_fields : Int,
  max_result_mapping_work : Int,
  max_result_order_work : Int,
  max_result_workspace_entries : Int,
  max_rows : Int,
  max_value_nodes : Int,
  max_value_text_bytes : Int,
  max_value_depth : Int,
  max_value_work : Int,
  max_wire_bytes : Int,
  max_wire_nodes : Int,
  max_wire_depth : Int,
  max_columns : Int,
  max_order_work : Int,
  max_logical_wire_bytes : Int,
  max_logical_wire_nodes : Int,
  max_logical_wire_depth : Int,
  max_schema_fields : Int,
  max_schema_bytes : Int,
  max_schema_nodes : Int,
  max_schema_depth : Int,
  max_batch_bytes : Int,
  converted_output : @execution.CompletedOutput?,
  selection : @publication_host.ClientResultTransformation?,
) -> StrategyHostResultTransformation raise NodeHostFailure {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  let limits : @publication_host.PublicationOutputExportLimits = {
    max_result_fields,
    max_result_mapping_work,
    max_result_order_work,
    max_result_workspace_entries,
    max_rows,
    values: {
      max_nodes: max_value_nodes,
      max_text_bytes: max_value_text_bytes,
      max_depth: max_value_depth,
      max_work: max_value_work,
    },
    payload_wire: {
      max_columns,
      max_order_work,
      max_bytes: max_wire_bytes,
      max_nodes: max_wire_nodes,
      max_depth: max_wire_depth,
    },
    logical_wire: {
      max_columns,
      max_order_work,
      max_bytes: max_logical_wire_bytes,
      max_nodes: max_logical_wire_nodes,
      max_depth: max_logical_wire_depth,
    },
    schema: {
      max_fields: max_schema_fields,
      max_bytes: max_schema_bytes,
      max_nodes: max_schema_nodes,
      max_depth: max_schema_depth,
    },
    max_batch_bytes,
  }
  let started = match selection {
    Some(selection) =>
      @publication_host.start_captured_client_result_transformation(
        selection,
        run,
        result,
        limits,
        converted_output?,
      )
    None =>
      @publication_host.start_captured_result_publication_export(
        run,
        result,
        limits,
        converted_output?,
      )
  }
  match started {
    Ok(core) => { core, bridge: None, open: true, }
    Err(issue) => raise ResultTransformation(issue)
  }
}

///|
#export_name("strategyHostManagedResultTransformationBegin")
pub fn strategy_host_managed_result_transformation_begin(
  value : StrategyHostManagedResultImport,
  selection : @publication_host.ClientResultTransformation?,
) -> StrategyHostResultTransformation raise NodeHostFailure {
  if !value.open {
    raise InvalidCommand
  }
  let output = match
    @execution.finish_managed_publication_bridge(value.bridge) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
  let started = match selection {
    Some(selection) =>
      @publication_host.start_captured_managed_result_transformation(
        selection,
        value.run,
        value.result,
        value.output,
        value.bridge,
        output,
        value.limits,
      )
    None =>
      @publication_host.start_captured_managed_result_publication_export(
        value.run,
        value.result,
        value.output,
        value.bridge,
        output,
        value.limits,
      )
  }
  let core = match started {
    Ok(value) => value
    Err(issue) => raise ResultTransformation(issue)
  }
  value.open = false
  { core, bridge: Some(value.bridge), open: true, }
}

///|
#export_name("strategyHostResultTransformationAdvance")
pub fn strategy_host_result_transformation_advance(
  value : StrategyHostResultTransformation,
  quantum : Int,
) -> Bool raise NodeHostFailure {
  if !value.open {
    raise InvalidCommand
  }
  match value.core.advance(quantum) {
    Ok((done, _)) => done
    Err(issue) => raise ResultTransformation(issue)
  }
}

///|
#export_name("strategyHostResultTransformationFinish")
pub fn strategy_host_result_transformation_finish(
  value : StrategyHostResultTransformation,
) -> StrategyHostOutputExport raise NodeHostFailure {
  if !value.open {
    raise InvalidCommand
  }
  match value.core.finish() {
    Ok(core) => {
      value.open = false
      { core, managed_import: value.bridge, }
    }
    Err(issue) => raise ResultTransformation(issue)
  }
}

///|
#export_name("strategyHostResultTransformationCancel")
pub fn strategy_host_result_transformation_cancel(
  value : StrategyHostResultTransformation,
) -> Unit {
  if value.open {
    value.core.cancel()
    if value.bridge is Some(bridge) {
      @execution.close_managed_publication_bridge(bridge)
    }
    value.open = false
  }
}

///|
#export_name("strategyHostManagedResultImportCancel")
pub fn strategy_host_managed_result_import_cancel(
  value : StrategyHostManagedResultImport,
) -> Unit {
  if value.open {
    value.open = false
    @execution.close_managed_publication_bridge(value.bridge)
  }
}

///|
#export_name("strategyHostOutputExportNext")
pub fn strategy_host_output_export_next(
  value : StrategyHostOutputExport,
) -> String? raise NodeHostFailure {
  strategy_publication_output_result(value.core.next(batch=true))
}

///|
#export_name("strategyHostOutputExportAdvance")
pub fn strategy_host_output_export_advance(
  value : StrategyHostOutputExport,
  quantum : Int,
) -> (String?, Bool, Int, @publication_host.PublicationOutputExportIssue?) {
  let (progress, work, issue) = value.core.advance(quantum, batch=true)
  match progress {
    Some(progress) => (progress.batch, progress.complete, work, None)
    None => (None, false, work, issue)
  }
}

///|
#export_name("strategyHostOutputExportRowsComplete")
pub fn strategy_host_output_export_rows_complete(
  value : StrategyHostOutputExport,
) -> Bool raise NodeHostFailure {
  strategy_publication_output_result(value.core.rows_complete())
}

///|
/// Finish the canonical stream. The returned tail still has to be accepted by
/// storage before the receipt can describe a durable representation.
#export_name("strategyHostOutputExportFinish")
pub fn strategy_host_output_export_finish(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  strategy_publication_output_result(value.core.finish())
}

///|
#export_name("strategyHostOutputExportCid")
pub fn strategy_host_output_export_cid(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  strategy_publication_output_result(value.core.content_cid())
}

///|
#export_name("strategyHostOutputExportBytes")
pub fn strategy_host_output_export_bytes(
  value : StrategyHostOutputExport,
) -> Int raise NodeHostFailure {
  strategy_publication_output_result(value.core.content_bytes())
}

///|
#export_name("strategyHostOutputExportNodes")
pub fn strategy_host_output_export_nodes(
  value : StrategyHostOutputExport,
) -> Int raise NodeHostFailure {
  strategy_publication_output_result(value.core.content_nodes())
}

///|
#export_name("strategyHostOutputExportRows")
pub fn strategy_host_output_export_rows(
  value : StrategyHostOutputExport,
) -> Int raise NodeHostFailure {
  strategy_publication_output_result(value.core.row_count())
}

///|
#export_name("strategyHostOutputExportMeasurement")
pub fn strategy_host_output_export_measurement(
  value : StrategyHostOutputExport,
) -> @execution.CompletedRelationExportFixedMeasurement raise NodeHostFailure {
  strategy_publication_output_result(value.core.fixed_measurement())
}

///|
#export_name("strategyHostOutputExportLogicalRelationCid")
pub fn strategy_host_output_export_logical_relation_cid(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  strategy_publication_output_result(value.core.logical_relation_cid())
}

///|
#export_name("strategyHostOutputExportResultSchemaCid")
pub fn strategy_host_output_export_result_schema_cid(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  strategy_publication_output_result(value.core.result_schema_cid())
}

///|
#export_name("strategyHostOutputExportResultSchemaWire")
pub fn strategy_host_output_export_result_schema_wire(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  strategy_publication_output_result(value.core.result_schema_wire())
}

///|
#export_name("strategyHostOutputExportResultFields")
pub fn strategy_host_output_export_result_fields(
  value : StrategyHostOutputExport,
) -> FixedArray[String] raise NodeHostFailure {
  strategy_publication_output_result(value.core.fixed_result_fields())
}

///|
/// Physical payload batches use the registered canonical ordered-row codec.
/// This is the codec contract identity, not the payload content identity.
#export_name("strategyHostOutputExportCodecContractCid")
pub fn strategy_host_output_export_codec_contract_cid(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  strategy_publication_output_result(value.core.codec_contract_cid())
}

///|
/// Issue occurrence-order evidence from the same finished export that
/// established the logical Relation and schema identities. Only a Named
/// Result export carries a checked Result Definition.

pub fn strategy_host_output_export_issue_result_evidence(
  value : StrategyHostOutputExport,
  computation_contract_cid : String,
  input_relation_cids : Array[String],
  scope_cid : String,
  effective_data_policy_cid : String,
  authority_scope_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Unit raise NodeHostFailure {
  strategy_publication_output_result(
    value.core.issue_result_evidence(
      computation_contract_cid, input_relation_cids, scope_cid, effective_data_policy_cid,
      authority_scope_cid, max_wire_bytes, max_nodes, max_depth,
    ),
  )
}

///|
#export_name("strategyHostOutputExportDerivationEvidenceJson")
pub fn strategy_host_output_export_derivation_evidence_json(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  @publication.publication_contract_json(
    strategy_publication_output_result(value.core.derivation()),
  )
}

///|
#export_name("strategyHostOutputExportOrderingEvidenceJson")
pub fn strategy_host_output_export_ordering_evidence_json(
  value : StrategyHostOutputExport,
) -> String raise NodeHostFailure {
  @publication.publication_contract_json(
    strategy_publication_output_result(value.core.ordering()),
  )
}

///|
/// Issue the complete Artifact from this Result export and already admitted
/// Run-bound references. The adapter does not assemble Artifact fields.
#export_name("strategyHostOutputExportIssueResultArtifact")
pub fn strategy_host_output_export_issue_result_artifact(
  value : StrategyHostOutputExport,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  strategy_publication_output_result(
    value.core.issue_artifact(
      invocation, retention, max_wire_bytes, max_nodes, max_depth,
    ),
  )
}

///|
/// Bind Captured Run rows to the same finished Result export and Artifact.
/// The environment receives only an opaque snapshot handle, never row cells.
#export_name("strategyHostOutputExportAdmitCapturedResultSnapshot")
pub fn strategy_host_output_export_admit_captured_result_snapshot(
  value : StrategyHostOutputExport,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.CapturedResultSnapshot raise NodeHostFailure {
  strategy_publication_output_result(
    value.core.admit_captured_snapshot(max_wire_bytes, max_nodes, max_depth),
  )
}

///|
/// Prepare the same snapshot owner without blocking an environment poll.
#export_name("strategyHostOutputSnapshotBegin")
pub fn strategy_host_output_snapshot_begin(
  value : StrategyHostOutputExport,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication_host.PublicationOutputSnapshotPreparation raise NodeHostFailure {
  strategy_publication_output_result(
    value.core.start_captured_snapshot(max_wire_bytes, max_nodes, max_depth),
  )
}

///|
#export_name("strategyHostOutputSnapshotAdvance")
pub fn strategy_host_output_snapshot_advance(
  value : @publication_host.PublicationOutputSnapshotPreparation,
  quantum : Int,
) -> Bool raise NodeHostFailure {
  strategy_publication_output_result(value.advance(quantum)).0
}

///|
#export_name("strategyHostOutputSnapshotFinish")
pub fn strategy_host_output_snapshot_finish(
  value : @publication_host.PublicationOutputSnapshotPreparation,
) -> @publication.CapturedResultSnapshot raise NodeHostFailure {
  strategy_publication_output_result(value.finish())
}

///|
#export_name("strategyHostOutputSnapshotCancel")
pub fn strategy_host_output_snapshot_cancel(
  value : @publication_host.PublicationOutputSnapshotPreparation,
) -> Unit {
  value.cancel()
}

///|
#export_name("strategyHostOutputExportSchemaBytes")
pub fn strategy_host_output_export_schema_bytes(
  value : StrategyHostOutputExport,
) -> Int raise NodeHostFailure {
  strategy_publication_output_result(value.core.schema_usage()).0
}

///|
#export_name("strategyHostOutputExportSchemaNodes")
pub fn strategy_host_output_export_schema_nodes(
  value : StrategyHostOutputExport,
) -> Int raise NodeHostFailure {
  strategy_publication_output_result(value.core.schema_usage()).1
}

///|
#export_name("strategyHostOutputExportSchemaFields")
pub fn strategy_host_output_export_schema_fields(
  value : StrategyHostOutputExport,
) -> Int raise NodeHostFailure {
  strategy_publication_output_result(value.core.schema_usage()).2
}

///|
#export_name("strategyHostOutputExportCancel")
pub fn strategy_host_output_export_cancel(
  value : StrategyHostOutputExport,
) -> Unit {
  value.core.cancel()
  if value.managed_import is Some(bridge) {
    @execution.close_managed_publication_bridge(bridge)
  }
}

///|
#export_name("strategyHostExplain")
pub fn strategy_host_explain(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  max_bytes : Int,
  max_nodes : Int,
) -> String raise NodeHostFailure {
  let excluded = match
    @host_driver.compute_host_exclusions(
      @builtin.configured_host_runtime(host),
      max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => raise Diagnostics(issue)
  }
  @strategy.explain_captured_strategy(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    max_bytes,
    max_nodes,
    excluded~,
  ) catch {
    issue => raise Encoding(issue)
  }
}

///|
#export_name("strategyHostUsage")
pub fn strategy_host_usage(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> FixedArray[Int64] {
  let usage = @resources.ledger_usage(
    @strategy.captured_dag_ledger(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
    ),
  )
  [
    // CORE_LEDGER_USAGE_VALUES
  ]
}

///|
/// Reserve one explicit representation transfer in the existing Run ledger.
/// Site discovery and binding are Host concerns; this handle owns only the
/// physical attempt, cumulative transfer, destination holding and cleanup.
#export_name("strategyHostTransferBegin")
pub fn strategy_host_transfer_begin(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  source_task : Int,
  transfer_bytes : Int64,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> @strategy.ManagedTransfer raise NodeHostFailure {
  match
    @strategy.begin_captured_managed_transfer(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      source_task,
      transfer_bytes,
      retained_bytes,
      execution_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise Execution(issue)
  }
}

///|
#export_name("strategyHostTransferCharge")
pub fn strategy_host_transfer_charge(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  transfer : @strategy.ManagedTransfer,
  bytes : Int64,
) -> Unit raise NodeHostFailure {
  match
    @strategy.charge_captured_managed_transfer(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      transfer,
      bytes,
    ) {
    Ok(_) => ()
    Err(issue) => raise Execution(@strategy.Physical(issue))
  }
}

///|
#export_name("strategyHostTransferSettle")
pub fn strategy_host_transfer_settle(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  transfer : @strategy.ManagedTransfer,
  confirmed : Bool,
) -> Unit raise NodeHostFailure {
  match
    @strategy.settle_captured_managed_transfer(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      transfer,
      confirmed,
    ) {
    Ok(_) => ()
    Err(issue) => raise Execution(@strategy.Physical(issue))
  }
}

///|
#export_name("strategyHostTransferComplete")
pub fn strategy_host_transfer_complete(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  transfer : @strategy.ManagedTransfer,
  retained_bytes : Int64,
) -> @strategy.ManagedTransferReceipt raise NodeHostFailure {
  match
    @strategy.complete_captured_managed_transfer(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      transfer,
      retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise Execution(issue)
  }
}

///|
#export_name("strategyHostTransferAbort")
pub fn strategy_host_transfer_abort(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  transfer : @strategy.ManagedTransfer,
  confirmed : Bool,
) -> Unit raise NodeHostFailure {
  match
    @strategy.abort_captured_managed_transfer(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      transfer,
      confirmed,
    ) {
    Ok(_) => ()
    Err(issue) => raise Execution(@strategy.Physical(issue))
  }
}

///|
#export_name("strategyHostTransferRelease")
pub fn strategy_host_transfer_release(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  receipt : @strategy.ManagedTransferReceipt,
) -> Bool raise NodeHostFailure {
  match
    @strategy.release_captured_managed_transfer(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      receipt,
    ) {
    Ok(value) => value
    Err(issue) => raise Execution(@strategy.Physical(issue))
  }
}

///|
#export_name("strategyHostTransferReceiptMatches")
pub fn strategy_host_transfer_receipt_matches(
  receipt : @strategy.ManagedTransferReceipt,
  transfer : @strategy.ManagedTransfer,
  source_task : Int,
  transferred_bytes : Int64,
  retained_bytes : Int64,
) -> Bool {
  @strategy.captured_managed_transfer_receipt_matches(
    receipt, transfer, source_task, transferred_bytes, retained_bytes,
  )
}

///|
#export_name("strategyHostTransferPending")
pub fn strategy_host_transfer_pending(
  transfer : @strategy.ManagedTransfer,
) -> Bool {
  @strategy.captured_managed_transfer_pending(transfer)
}

///|
#export_name("strategyHostBeginTransferProgress")
pub fn strategy_host_begin_transfer_progress(
  transfer : @strategy.ManagedTransfer,
) -> @strategy.ManagedTransferProgress {
  @strategy.begin_managed_transfer_progress(transfer)
}

///|
#export_name("strategyHostRecordTransferSourceStop")
pub fn strategy_host_record_transfer_source_stop(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_source_stop(progress)
}

///|
#export_name("strategyHostRecordTransferSourceSiteSettlement")
pub fn strategy_host_record_transfer_source_site_settlement(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_source_site_settlement(progress)
}

///|
#export_name("strategyHostRecordTransferDestinationCreated")
pub fn strategy_host_record_transfer_destination_created(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_destination_created(progress)
}

///|
#export_name("strategyHostRecordTransferDestinationAdmission")
pub fn strategy_host_record_transfer_destination_admission(
  progress : @strategy.ManagedTransferProgress,
  distinct_material : Bool,
  distinct_generation : Bool,
  rows : Int,
  batches : Int,
  max_batch_rows : Int,
  max_batch_bytes : Int,
  transferred_bytes : Int64,
  retained_bytes : Int64,
  transfer_limit : Int64,
  retention_limit : Int64,
) -> Bool {
  @strategy.record_managed_transfer_destination_admission(
    progress,
    {
      distinct_material,
      distinct_generation,
      rows,
      batches,
      max_batch_rows,
      max_batch_bytes,
      transferred_bytes,
      retained_bytes,
    },
    transfer_limit,
    retention_limit,
  )
}

///|
#export_name("strategyHostRecordTransferDestinationHolding")
pub fn strategy_host_record_transfer_destination_holding(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_destination_holding(progress)
}

///|
#export_name("strategyHostRecordTransferDestinationReclaimed")
pub fn strategy_host_record_transfer_destination_reclaimed(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_destination_reclaimed(progress)
}

///|
#export_name("strategyHostRecordTransferDestinationSiteSettlement")
pub fn strategy_host_record_transfer_destination_site_settlement(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_destination_site_settlement(progress)
}

///|
#export_name("strategyHostRecordTransferDestinationCleanupRelease")
pub fn strategy_host_record_transfer_destination_cleanup_release(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_destination_cleanup_release(progress)
}

///|
#export_name("strategyHostRecordTransferSiteHoldingRelease")
pub fn strategy_host_record_transfer_site_holding_release(
  progress : @strategy.ManagedTransferProgress,
) -> Bool {
  @strategy.record_managed_transfer_site_holding_release(progress)
}

///|
#export_name("strategyHostTransferCommitAction")
pub fn strategy_host_transfer_commit_action(
  progress : @strategy.ManagedTransferProgress,
) -> Int raise NodeHostFailure {
  match @strategy.prepare_managed_transfer_commit_step(progress) {
    Ok(value) => @strategy.managed_transfer_runtime_action_code(value)
    Err(issue) => raise Execution(issue)
  }
}

///|
#export_name("strategyHostTransferCleanupAction")
pub fn strategy_host_transfer_cleanup_action(
  progress : @strategy.ManagedTransferProgress,
) -> Int raise NodeHostFailure {
  match @strategy.prepare_managed_transfer_cleanup_step(progress) {
    Ok(value) => @strategy.managed_transfer_runtime_action_code(value)
    Err(issue) => raise Execution(issue)
  }
}

///|
#export_name("strategyHostBeginManagedFailureProgress")
pub fn strategy_host_begin_managed_failure_progress(
  additional_closed : Bool,
  execution_settled : Bool,
  cleanup_refreshed : Bool,
) -> @strategy.ManagedFailureProgress {
  @strategy.begin_managed_failure_progress(
    additional_closed, execution_settled, cleanup_refreshed,
  )
}

///|
#export_name("strategyHostRecordManagedFailureAdditionalClosed")
pub fn strategy_host_record_managed_failure_additional_closed(
  progress : @strategy.ManagedFailureProgress,
) -> Bool {
  @strategy.record_managed_failure_additional_closed(progress)
}

///|
#export_name("strategyHostRecordManagedFailureOperationsCloseAttempted")
pub fn strategy_host_record_managed_failure_operations_close_attempted(
  progress : @strategy.ManagedFailureProgress,
) -> Bool {
  @strategy.record_managed_failure_operations_close_attempted(progress)
}

///|
#export_name("strategyHostRecordManagedFailureOperationsClosed")
pub fn strategy_host_record_managed_failure_operations_closed(
  progress : @strategy.ManagedFailureProgress,
) -> Bool {
  @strategy.record_managed_failure_operations_closed(progress)
}

///|
#export_name("strategyHostRecordManagedFailureCleanupStopped")
pub fn strategy_host_record_managed_failure_cleanup_stopped(
  progress : @strategy.ManagedFailureProgress,
) -> Bool {
  @strategy.record_managed_failure_cleanup_stopped(progress)
}

///|
#export_name("strategyHostRecordManagedFailureExecutionSettled")
pub fn strategy_host_record_managed_failure_execution_settled(
  progress : @strategy.ManagedFailureProgress,
) -> Bool {
  @strategy.record_managed_failure_execution_settled(progress)
}

///|
#export_name("strategyHostRecordManagedFailureCleanupRefreshed")
pub fn strategy_host_record_managed_failure_cleanup_refreshed(
  progress : @strategy.ManagedFailureProgress,
) -> Bool {
  @strategy.record_managed_failure_cleanup_refreshed(progress)
}

///|
#export_name("strategyHostManagedFailureAction")
pub fn strategy_host_managed_failure_action(
  progress : @strategy.ManagedFailureProgress,
) -> Int {
  @strategy.managed_failure_runtime_action_code(
    @strategy.prepare_managed_failure_progress_step(progress),
  )
}

///|
#export_name("strategyHostTransferReceipt")
pub fn strategy_host_transfer_receipt(
  receipt : @strategy.ManagedTransferReceipt,
) -> FixedArray[Int64] {
  let (transferred, retained) = @strategy.captured_managed_transfer_receipt_bytes(
    receipt,
  )
  [
    @strategy.captured_managed_transfer_receipt_source(receipt).to_int64(),
    @strategy.captured_managed_transfer_receipt_attempt(receipt).to_int64(),
    transferred,
    retained,
    if @strategy.captured_managed_transfer_receipt_available(receipt) {
      1L
    } else {
      0L
    },
  ]
}

///|
#export_name("strategySiteCreate")
pub fn strategy_site_create(
  key : String,
  generation : Int,
  runtime_revision : String,
  max_concurrent_operations : Int,
  max_concurrent_transfers : Int,
  max_retained_bytes : Int64,
  max_execution_bytes : Int64,
) -> @site.ExecutionSite? {
  @site.create_site(
    key, generation, runtime_revision, max_concurrent_operations, max_concurrent_transfers,
    max_retained_bytes, max_execution_bytes,
  )
}

///|
#export_name("strategySiteAvailable")
pub fn strategy_site_available(site : @site.ExecutionSite) -> Bool {
  @site.site_available(site)
}

///|
#export_name("strategySiteRevoked")
pub fn strategy_site_revoked(site : @site.ExecutionSite) -> Bool {
  @site.site_revoked(site)
}

///|
#export_name("strategySiteCapacitySupports")
pub fn strategy_site_capacity_supports(
  site : @site.ExecutionSite,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Bool {
  @site.site_capacity_supports(site, retained_bytes, execution_bytes)
}

///|
#export_name("strategySiteBindingCurrent")
pub fn strategy_site_binding_current(
  site : @site.ExecutionSite,
  generation : Int,
  runtime_revision : String,
) -> Bool {
  @site.site_binding_current(site, generation, runtime_revision)
}

///|
#export_name("strategySiteStartOperation")
pub fn strategy_site_start_operation(
  site : @site.ExecutionSite,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> @site.SiteOperation? {
  @site.start_site_operation(site, retained_bytes, execution_bytes)
}

///|
#export_name("strategySiteOperationAvailable")
pub fn strategy_site_operation_available(
  operation : @site.SiteOperation,
) -> Bool {
  @site.site_operation_available(operation)
}

///|
#export_name("strategySiteSettleOperation")
pub fn strategy_site_settle_operation(operation : @site.SiteOperation) -> Bool {
  @site.settle_site_operation(operation)
}

///|
#export_name("strategySiteRetainOperationHolding")
pub fn strategy_site_retain_operation_holding(
  operation : @site.SiteOperation,
  bytes : Int64,
) -> @site.SiteHolding? {
  @site.retain_site_operation_holding(operation, bytes)
}

///|
#export_name("strategySiteStartTransfer")
pub fn strategy_site_start_transfer(
  source : @site.ExecutionSite,
  destination : @site.ExecutionSite,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> @site.SiteTransfer? {
  @site.start_site_transfer(
    source, destination, retained_bytes, execution_bytes,
  )
}

///|
#export_name("strategySiteTransferAvailable")
pub fn strategy_site_transfer_available(transfer : @site.SiteTransfer) -> Bool {
  @site.site_transfer_available(transfer)
}

///|
#export_name("strategySiteSettleTransferSource")
pub fn strategy_site_settle_transfer_source(
  transfer : @site.SiteTransfer,
) -> Bool {
  @site.settle_site_transfer_source(transfer)
}

///|
#export_name("strategySiteSettleTransferDestination")
pub fn strategy_site_settle_transfer_destination(
  transfer : @site.SiteTransfer,
) -> Bool {
  @site.settle_site_transfer_destination(transfer)
}

///|
#export_name("strategySiteRetainTransferHolding")
pub fn strategy_site_retain_transfer_holding(
  transfer : @site.SiteTransfer,
  bytes : Int64,
) -> @site.SiteHolding? {
  @site.retain_site_transfer_holding(transfer, bytes)
}

///|
#export_name("strategySiteRetainHolding")
pub fn strategy_site_retain_holding(
  site : @site.ExecutionSite,
  bytes : Int64,
) -> @site.SiteHolding? {
  @site.retain_site_holding(site, bytes)
}

///|
#export_name("strategySitePrepareHoldingRestoration")
pub fn strategy_site_prepare_holding_restoration(
  site : @site.ExecutionSite,
  bytes : Int64,
) -> @site.SiteHoldingRestoration? {
  @site.prepare_site_holding_restoration(site, bytes)
}

///|
#export_name("strategySiteAcquireRestoredHolding")
pub fn strategy_site_acquire_restored_holding(
  restoration : @site.SiteHoldingRestoration,
) -> @site.SiteHolding? {
  restoration.acquire()
}

///|
#export_name("strategySiteReleaseHolding")
pub fn strategy_site_release_holding(holding : @site.SiteHolding) -> Bool {
  @site.release_site_holding(holding)
}

///|
#export_name("strategySiteRetainCleanup")
pub fn strategy_site_retain_cleanup(
  site : @site.ExecutionSite,
) -> @site.SiteCleanup {
  @site.retain_site_cleanup(site)
}

///|
#export_name("strategySiteReleaseCleanup")
pub fn strategy_site_release_cleanup(cleanup : @site.SiteCleanup) -> Bool {
  @site.release_site_cleanup(cleanup)
}

///|
#export_name("strategySiteBeginTeardown")
pub fn strategy_site_begin_teardown(site : @site.ExecutionSite) -> Unit {
  @site.begin_site_teardown(site)
}

///|
#export_name("strategySiteRevoke")
pub fn strategy_site_revoke(site : @site.ExecutionSite) -> Unit {
  @site.revoke_site(site)
}

///|
#export_name("strategySiteStatus")
pub fn strategy_site_status(site : @site.ExecutionSite) -> FixedArray[Int64] {
  @site.site_status_fixed(site)
}

///|
#export_name("strategySiteSelectCandidate")
pub fn strategy_site_select_candidate(
  durations : FixedArray[Int64],
  selection_keys : FixedArray[String],
) -> Int {
  @strategy.plan_placement_index(durations.exact_view(), selection_keys.exact_view())
}

///|
#export_name("strategySitePlanCandidate")
pub fn strategy_site_plan_candidate(
  duration_milliseconds : Int64?,
  startup_milliseconds : Int64?,
  site : @site.ExecutionSite,
  task_retained : Int64,
  task_execution : Int64,
  accepts_site_transfer : Bool,
  transfer_provider_available : Bool,
  transfer_milliseconds : Int64?,
  transfer_required : FixedArray[Bool],
  shared_transfer : FixedArray[Bool],
  source_revoked : FixedArray[Bool],
  estimate_available : FixedArray[Bool],
  transfer_bytes : FixedArray[Int64],
  retained_bytes : FixedArray[Int64],
  execution_bytes : FixedArray[Int64],
) -> (Int, Int64) {
  @strategy.site_candidate_plan_projection(
    @strategy.plan_site_candidate_view(
      duration_milliseconds, startup_milliseconds,
      @site.site_capacity_supports(site, task_retained, task_execution), accepts_site_transfer,
      transfer_provider_available, transfer_milliseconds, transfer_required.exact_view(),
      shared_transfer.exact_view(), source_revoked.exact_view(), estimate_available.exact_view(),
      transfer_bytes.exact_view(), retained_bytes.exact_view(), execution_bytes.exact_view(),
      placement_capacity=Some((task_retained, task_execution, (retained, execution) => {
        @site.site_capacity_supports(site, retained, execution)
      })),
    ),
  )
}

///|
#export_name("strategySiteManagedCandidateFallback")
pub fn strategy_site_managed_candidate_fallback(
  retained_input_count : Int,
  exclusion_codes : FixedArray[Int],
) -> Int {
  @site.managed_candidate_fallback_projection(
    @site.classify_managed_candidate_fallback_view(
      retained_input_count, exclusion_codes.exact_view(),
    ),
  )
}

///|
#export_name("strategySiteBeginFailedOperationProgress")
pub fn strategy_site_begin_failed_operation_progress(
  cleanup_required : Bool,
  already_settled : Bool,
) -> @site.FailedSiteOperationProgress {
  @site.begin_failed_site_operation_progress(cleanup_required, already_settled)
}

///|
#export_name("strategySiteRecordFailedOperationStop")
pub fn strategy_site_record_failed_operation_stop(
  progress : @site.FailedSiteOperationProgress,
) -> Bool {
  @site.record_failed_site_operation_stop(progress)
}

///|
#export_name("strategySiteRecordFailedOperationSettlement")
pub fn strategy_site_record_failed_operation_settlement(
  progress : @site.FailedSiteOperationProgress,
) -> Bool {
  @site.record_failed_site_operation_settlement(progress)
}

///|
#export_name("strategySiteFailedOperationAction")
pub fn strategy_site_failed_operation_action(
  progress : @site.FailedSiteOperationProgress,
) -> Int {
  @site.failed_site_operation_action_code(
    @site.prepare_failed_site_operation_progress_step(progress),
  )
}

///|
#export_name("strategySiteBeginRetainedCloseProgress")
pub fn strategy_site_begin_retained_close_progress() -> @site.RetainedSiteCloseProgress {
  @site.begin_retained_site_close_progress()
}

///|
#export_name("strategySiteBeginRetainedHoldingProgress")
pub fn strategy_site_begin_retained_holding_progress(
  close : @site.RetainedSiteCloseProgress,
) -> @site.RetainedSiteHoldingProgress? {
  @site.begin_retained_site_holding_progress(close)
}

///|
#export_name("strategySiteRecordRetainedCloseStarted")
pub fn strategy_site_record_retained_close_started(
  progress : @site.RetainedSiteCloseProgress,
) -> Bool {
  @site.record_retained_site_close_started(progress)
}

///|
#export_name("strategySiteRecordRetainedCloseSucceeded")
pub fn strategy_site_record_retained_close_succeeded(
  progress : @site.RetainedSiteCloseProgress,
) -> Bool {
  @site.record_retained_site_close_succeeded(progress)
}

///|
#export_name("strategySiteRecordRetainedCloseFailed")
pub fn strategy_site_record_retained_close_failed(
  progress : @site.RetainedSiteCloseProgress,
) -> Bool {
  @site.record_retained_site_close_failed(progress)
}

///|
#export_name("strategySiteRecordRetainedCleanupAuthority")
pub fn strategy_site_record_retained_cleanup_authority(
  progress : @site.RetainedSiteCloseProgress,
) -> Bool {
  @site.record_retained_site_cleanup_authority(progress)
}

///|
#export_name("strategySiteRecordRetainedCleanupStopped")
pub fn strategy_site_record_retained_cleanup_stopped(
  progress : @site.RetainedSiteCloseProgress,
) -> Bool {
  @site.record_retained_site_cleanup_stopped(progress)
}

///|
#export_name("strategySiteRecordRetainedHoldingReleased")
pub fn strategy_site_record_retained_holding_released(
  progress : @site.RetainedSiteHoldingProgress,
) -> Bool {
  @site.record_retained_site_holding_released(progress)
}

///|
#export_name("strategySiteRetainedHoldingAction")
pub fn strategy_site_retained_holding_action(
  progress : @site.RetainedSiteHoldingProgress,
) -> Int {
  @site.retained_site_holding_action_code(
    @site.prepare_retained_site_holding_progress_step(progress),
  )
}

///|
#export_name("strategySiteRetainedCloseAction")
pub fn strategy_site_retained_close_action(
  progress : @site.RetainedSiteCloseProgress,
) -> Int {
  @site.retained_site_close_action_code(
    @site.prepare_retained_site_close_progress_step(progress),
  )
}

///|
#export_name("strategyHostBeginCleanupProgress")
pub fn strategy_host_begin_cleanup_progress() -> @strategy.HostCleanupProgress {
  @strategy.begin_host_cleanup_progress()
}

///|
#export_name("strategyHostRecordCleanupRetry")
pub fn strategy_host_record_cleanup_retry(
  progress : @strategy.HostCleanupProgress,
) -> Bool {
  @strategy.record_host_cleanup_retry(progress)
}

///|
#export_name("strategyHostRecordCleanupClosesAwaited")
pub fn strategy_host_record_cleanup_closes_awaited(
  progress : @strategy.HostCleanupProgress,
) -> Bool {
  @strategy.record_host_cleanup_closes_awaited(progress)
}

///|
#export_name("strategyHostCleanupAction")
pub fn strategy_host_cleanup_action(
  progress : @strategy.HostCleanupProgress,
  closes_pending : Bool,
  known_cleanup_pending : Bool,
  unconfirmed_ownership : Bool,
  cleanup_failed : Bool,
) -> Int {
  @strategy.host_cleanup_runtime_action_code(
    @strategy.prepare_host_cleanup_progress_step(
      progress, closes_pending, known_cleanup_pending, unconfirmed_ownership, cleanup_failed,
    ),
  )
}

///|
#export_name("strategyHostCleanupPending")
pub fn strategy_host_cleanup_pending(
  closes_pending : Bool,
  known_cleanup_pending : Bool,
  unconfirmed_ownership : Bool,
) -> Bool {
  @strategy.host_cleanup_pending(
    closes_pending, known_cleanup_pending, unconfirmed_ownership,
  )
}

///|
#export_name("strategyHostTaskRunOutcome")
pub fn strategy_host_task_run_outcome(
  failed : Bool,
  run_finished : Bool,
) -> Int {
  @strategy.host_task_run_outcome_code(
    @strategy.prepare_host_task_run_outcome(failed, run_finished),
  )
}

///|
#export_name("strategyHostBeginTaskSuccessProgress")
pub fn strategy_host_begin_task_success_progress(
  connector_owned_output : Bool,
  managed_binding_claimed : Bool,
) -> @strategy.HostTaskSuccessProgress {
  @strategy.begin_host_task_success_progress(
    connector_owned_output, managed_binding_claimed,
  )
}

///|
#export_name("strategyHostRecordTaskSiteCompletion")
pub fn strategy_host_record_task_site_completion(
  progress : @strategy.HostTaskSuccessProgress,
  ready : Bool,
) -> Bool {
  @strategy.record_host_task_site_completion(progress, ready)
}

///|
#export_name("strategyHostRecordTaskCommonCompletion")
pub fn strategy_host_record_task_common_completion(
  progress : @strategy.HostTaskSuccessProgress,
  completed : Bool,
) -> Bool {
  @strategy.record_host_task_common_completion(progress, completed)
}

///|
#export_name("strategyHostRecordTaskOutputRetained")
pub fn strategy_host_record_task_output_retained(
  progress : @strategy.HostTaskSuccessProgress,
) -> Bool {
  @strategy.record_host_task_output_retained(progress)
}

///|
#export_name("strategyHostRecordTaskSiteOperationSettled")
pub fn strategy_host_record_task_site_operation_settled(
  progress : @strategy.HostTaskSuccessProgress,
) -> Bool {
  @strategy.record_host_task_site_operation_settled(progress)
}

///|
#export_name("strategyHostRecordTaskManagedBinding")
pub fn strategy_host_record_task_managed_binding(
  progress : @strategy.HostTaskSuccessProgress,
  valid : Bool,
) -> Bool {
  @strategy.record_host_task_managed_binding(progress, valid)
}

///|
#export_name("strategyHostTaskSiteOperationSettled")
pub fn strategy_host_task_site_operation_settled(
  progress : @strategy.HostTaskSuccessProgress,
) -> Bool {
  @strategy.host_task_success_site_operation_settled(progress)
}

///|
#export_name("strategyHostTaskSuccessAction")
pub fn strategy_host_task_success_action(
  progress : @strategy.HostTaskSuccessProgress,
) -> Int {
  @strategy.host_task_success_action_code(
    @strategy.prepare_host_task_success_progress_step(progress),
  )
}

///|
#export_name("strategyRemoteDispatchPrepare")
pub fn strategy_remote_dispatch_prepare(
  coordinator_authority : String,
  run_definition_cid : String,
  task_key : String,
  task_attempt : Int,
  dispatch_id : String,
  site_key : String,
  site_generation : Int,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  input_binding_cid : String,
  obligations_cid : String,
  budget_cid : String,
  evidence_issuer_capability_cid : String,
  grant_cid : String,
) -> @remote.DispatchRequest raise NodeHostFailure {
  match
    @remote.prepare_dispatch_request(
      coordinator_authority, run_definition_cid, task_key, task_attempt, dispatch_id,
      site_key, site_generation, runtime_bundle_cid, connector_registration, connector_revision,
      strategy_revision, input_binding_cid, obligations_cid, budget_cid, evidence_issuer_capability_cid,
      grant_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchAdmit")
pub fn strategy_remote_dispatch_admit(
  coordinator_authority : String,
  run_definition_cid : String,
  task_key : String,
  task_attempt : Int,
  dispatch_id : String,
  claimed_request_cid : String,
  site_key : String,
  site_generation : Int,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  input_binding_cid : String,
  obligations_cid : String,
  budget_cid : String,
  evidence_issuer_capability_cid : String,
  grant_cid : String,
) -> @remote.DispatchRequest raise NodeHostFailure {
  match
    @remote.admit_dispatch_request(
      coordinator_authority, run_definition_cid, task_key, task_attempt, dispatch_id,
      claimed_request_cid, site_key, site_generation, runtime_bundle_cid, connector_registration,
      connector_revision, strategy_revision, input_binding_cid, obligations_cid,
      budget_cid, evidence_issuer_capability_cid, grant_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchIdentity")
pub fn strategy_remote_dispatch_identity(
  request : @remote.DispatchRequest,
) -> String {
  @remote.dispatch_request_identity(request)
}

///|
#export_name("strategyRemoteBudgetPrepare")
pub fn strategy_remote_budget_prepare(
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> @remote.RemoteDispatchBudget raise NodeHostFailure {
  match
    @remote.prepare_remote_dispatch_budget(retained_bytes, execution_bytes) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteBudgetAdmit")
pub fn strategy_remote_budget_admit(
  retained_bytes : Int64,
  execution_bytes : Int64,
  claimed_budget_cid : String,
) -> @remote.RemoteDispatchBudget raise NodeHostFailure {
  match
    @remote.admit_remote_dispatch_budget(
      retained_bytes, execution_bytes, claimed_budget_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteBudgetIdentity")
pub fn strategy_remote_budget_identity(
  budget : @remote.RemoteDispatchBudget,
) -> String {
  @remote.remote_dispatch_budget_cid(budget)
}

///|
#export_name("strategyRemoteBudgetJson")
pub fn strategy_remote_budget_json(
  budget : @remote.RemoteDispatchBudget,
) -> String raise NodeHostFailure {
  match @remote.remote_dispatch_budget_json(budget) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteBudgetCapacity")
pub fn strategy_remote_budget_capacity(
  budget : @remote.RemoteDispatchBudget,
) -> (Int64, Int64) {
  @remote.remote_dispatch_budget_capacity(budget)
}

///|
#export_name("strategyRemoteDispatchJson")
pub fn strategy_remote_dispatch_json(
  request : @remote.DispatchRequest,
) -> String raise NodeHostFailure {
  match @remote.dispatch_request_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollDispatchJson")
pub fn strategy_remote_poll_dispatch_json(
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_dispatch_json(request, binding) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollOutputJson")
pub fn strategy_remote_poll_output_json(
  request : @remote.DispatchRequest,
  intent : @remote.RemoteOutputIntent,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_output_json(request, intent) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollOutputPlanJson")
pub fn strategy_remote_poll_output_plan_json(
  request : @remote.DispatchRequest,
  intent : @remote.RemoteOutputIntent,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_output_plan_json(request, intent) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputIntentPrepare")
pub fn strategy_remote_output_intent_prepare(
  request : @remote.DispatchRequest,
  store_authority_cid : String,
  publication_attempt_cid : String,
  result_definition_cid : String,
  ordering_evidence_cid : String,
  coordinator_authority : String,
  transfer_attempt : String,
  transfer_route : Int,
  destination_site_key : String,
  destination_site_generation : Int,
  transfer_max_bytes : Int64,
  transfer_expires_unix_ms : Int64,
  source_grant_cid : String,
  destination_grant_cid : String,
  route_capability_cid : String,
  transfer_origin : String,
) -> @remote.RemoteOutputIntent raise NodeHostFailure {
  let route = match transfer_route {
    0 => @transfer.DirectStream
    1 => @transfer.TransferStore
    _ => raise InvalidCommand
  }
  match
    @remote.prepare_remote_output_intent(request, {
      store_authority_cid,
      publication_attempt_cid,
      result_definition_cid,
      ordering_evidence_cid,
      coordinator_authority,
      transfer_attempt,
      transfer_route: route,
      destination_site_key,
      destination_site_generation,
      transfer_max_bytes,
      transfer_expires_unix_ms,
      source_grant_cid,
      destination_grant_cid,
      route_capability_cid,
      transfer_origin,
    }) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputIntentProjection")
pub fn strategy_remote_output_intent_projection(
  intent : @remote.RemoteOutputIntent,
) -> (@remote.RemoteOutputIntentProjection, String) {
  let value = @remote.remote_output_intent_projection(intent)
  let route = match value.transfer_route {
    @transfer.DirectStream => "direct"
    @transfer.TransferStore => "store"
  }
  (value, route)
}

///|
#export_name("strategyRemotePollOutputRequest")
pub fn strategy_remote_poll_output_request(
  output : @remote.RemotePollOutput,
) -> @remote.DispatchRequest {
  @remote.remote_poll_output_request(output)
}

///|
#export_name("strategyRemotePollOutputIntent")
pub fn strategy_remote_poll_output_intent(
  output : @remote.RemotePollOutput,
) -> @remote.RemoteOutputIntent {
  @remote.remote_poll_output_intent(output)
}

///|
#export_name("strategyHostManagedExecutionProfileCid")
pub fn strategy_host_managed_execution_profile_cid() -> String {
  @execution.managed_execution_profile_cid(
    @execution.selected_managed_execution_profile(),
  )
}

///|
#export_name("strategyRemoteOutputIntentIdentity")
pub fn strategy_remote_output_intent_identity(
  intent : @remote.RemoteOutputIntent,
) -> String {
  @remote.remote_output_intent_identity(intent)
}

///|
#export_name("strategyRemotePublicationPayloadPrepare")
pub fn strategy_remote_publication_payload_prepare(
  store_authority_cid : String,
  publication_attempt_cid : String,
  material_generation_cid : String,
  result_definition_cid : String,
  logical_relation_cid : String,
  result_schema_cid : String,
  ordering_evidence_cid : String,
  durable_codec_cid : String,
  max_bytes : Int64,
  row_count : Int64,
) -> @payload.PublicationPayloadRequest raise NodeHostFailure {
  match
    @payload.prepare_publication_payload_request(
      store_authority_cid, publication_attempt_cid, material_generation_cid, result_definition_cid,
      logical_relation_cid, result_schema_cid, ordering_evidence_cid, durable_codec_cid,
      max_bytes, row_count,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRemotePublicationPayloadJson")
pub fn strategy_remote_publication_payload_json(
  request : @payload.PublicationPayloadRequest,
) -> String raise NodeHostFailure {
  match @payload.publication_payload_request_json(request) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRemotePublicationPayloadAdmitJson")
pub fn strategy_remote_publication_payload_admit_json(
  body : String,
  claimed_request_cid : String,
) -> @payload.PublicationPayloadRequest raise NodeHostFailure {
  match
    @payload.admit_publication_payload_request_json(body, claimed_request_cid) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRemotePollOutputAdmit")
pub fn strategy_remote_poll_output_admit(
  body : String,
) -> @remote.RemotePollOutput raise NodeHostFailure {
  match @remote.admit_remote_poll_output_json(body) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollOutputPlanAdmit")
pub fn strategy_remote_poll_output_plan_admit(
  body : String,
) -> @remote.RemotePollOutput raise NodeHostFailure {
  match @remote.admit_remote_poll_output_plan_json(body) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputPlanAdmit")
pub fn strategy_remote_output_plan_admit(
  body : String,
  output : @remote.RemotePollOutput,
  subject : @remote.RemoteManagedOutputSubject,
  max_chunks : Int,
  max_manifest_bytes : Int,
  max_referenced_bytes : Int64,
) -> @remote.RemoteOutputPlan raise NodeHostFailure {
  match
    @remote.admit_remote_output_plan_json(
      body, output, subject, max_chunks, max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputPlanPrepare")
pub fn strategy_remote_output_plan_prepare(
  output : @remote.RemotePollOutput,
  subject : @remote.RemoteManagedOutputSubject,
  payload_request : @payload.PublicationPayloadRequest,
  transfer_request : @transfer.RemoteTransferRequest,
) -> @remote.RemoteOutputPlan raise NodeHostFailure {
  match
    @remote.prepare_remote_output_plan(
      output, subject, payload_request, transfer_request,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputPlanJson")
pub fn strategy_remote_output_plan_json(
  plan : @remote.RemoteOutputPlan,
) -> String raise NodeHostFailure {
  match @remote.remote_output_plan_json(plan) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputPlanIdentity")
pub fn strategy_remote_output_plan_identity(
  plan : @remote.RemoteOutputPlan,
) -> String {
  @remote.remote_output_plan_identity(plan)
}

///|
#export_name("strategyRemoteOutputPlanPayloadRequest")
pub fn strategy_remote_output_plan_payload_request(
  plan : @remote.RemoteOutputPlan,
) -> @payload.PublicationPayloadRequest {
  @remote.remote_output_plan_payload_request(plan)
}

///|
#export_name("strategyRemoteOutputPlanTransferRequest")
pub fn strategy_remote_output_plan_transfer_request(
  plan : @remote.RemoteOutputPlan,
) -> @transfer.RemoteTransferRequest {
  @remote.remote_output_plan_transfer_request(plan)
}

///|
#export_name("strategyRemoteOutputResultAdmit")
pub fn strategy_remote_output_result_admit(
  body : String,
  output : @remote.RemotePollOutput,
  payload_request : @payload.PublicationPayloadRequest,
  transfer_request : @transfer.RemoteTransferRequest,
) -> @remote.RemoteOutputResult raise NodeHostFailure {
  match
    @remote.admit_remote_output_result_json(
      body, output, payload_request, transfer_request,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputResultPrepare")
pub fn strategy_remote_output_result_prepare(
  output : @remote.RemotePollOutput,
  payload_request : @payload.PublicationPayloadRequest,
  payload_physical_digest : String,
  transfer_record : @transfer.RemoteTransferRecord,
) -> @remote.RemoteOutputResult raise NodeHostFailure {
  match
    @remote.prepare_remote_output_result(
      output, payload_request, payload_physical_digest, transfer_record,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputResultJson")
pub fn strategy_remote_output_result_json(
  result : @remote.RemoteOutputResult,
) -> String raise NodeHostFailure {
  match @remote.remote_output_result_json(result) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputResultIdentity")
pub fn strategy_remote_output_result_identity(
  result : @remote.RemoteOutputResult,
) -> String {
  @remote.remote_output_result_identity(result)
}

///|
#export_name("strategyRemoteCoordinatorOutputReportAckJson")
pub fn strategy_remote_coordinator_output_report_ack_json(
  record : @remote.CoordinatorOutputRecord,
  body : String,
) -> String raise NodeHostFailure {
  match @remote.coordinator_output_report_ack_json(record, body) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputReportReplyAdmit")
pub fn strategy_remote_output_report_reply_admit(
  body : String,
  result : @remote.RemoteOutputResult,
) -> Bool raise NodeHostFailure {
  match @remote.admit_remote_output_report_reply_json(body, result) {
    Ok(@remote.RemoteOutputReportReply::Accepted) => true
    Ok(@remote.RemoteOutputReportReply::Refused(_)) => false
    Ok(@remote.RemoteOutputReportReply::Retry(_)) => false
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_output_result_projection(
  result : @remote.RemoteOutputResult,
  transfer_request : @transfer.RemoteTransferRequest,
) -> Array[String] raise NodeHostFailure {
  match @remote.remote_output_result_projection(result, transfer_request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputExpectedIdentity")
pub fn strategy_remote_output_expected_identity(
  payload_request : @payload.PublicationPayloadRequest,
  transfer_request : @transfer.RemoteTransferRequest,
) -> FixedArray[String] {
  [
    @payload.publication_payload_request_identity(payload_request),
    @transfer.request_cid(transfer_request),
  ]
}

///|
#export_name("strategyRemoteInputBindingPrepare")
pub fn strategy_remote_input_binding_prepare(
  body : String,
  max_bytes : Int,
) -> @remote.RemoteInputBinding raise NodeHostFailure {
  match @remote.prepare_remote_input_binding(body, max_bytes) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteInputBindingIdentity")
pub fn strategy_remote_input_binding_identity(
  binding : @remote.RemoteInputBinding,
) -> String {
  @remote.remote_input_binding_cid(binding)
}

///|
#export_name("strategyRemoteInputBindingMatchesDispatch")
pub fn strategy_remote_input_binding_matches_dispatch(
  binding : @remote.RemoteInputBinding,
  request : @remote.DispatchRequest,
) -> Bool {
  @remote.remote_input_binding_matches_dispatch(binding, request)
}

///|
#export_name("strategyRemotePollDispatchAdmit")
pub fn strategy_remote_poll_dispatch_admit(
  body : String,
) -> @remote.RemotePollDispatch raise NodeHostFailure {
  match @remote.admit_remote_poll_dispatch_json(body) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollDispatchRequest")
pub fn strategy_remote_poll_dispatch_request(
  dispatch : @remote.RemotePollDispatch,
) -> @remote.DispatchRequest {
  @remote.remote_poll_dispatch_request(dispatch)
}

///|
#export_name("strategyRemotePollDispatchBindingBody")
pub fn strategy_remote_poll_dispatch_binding_body(
  dispatch : @remote.RemotePollDispatch,
) -> String {
  @remote.remote_input_binding_body(
    @remote.remote_poll_dispatch_input_binding(dispatch),
  )
}

///|
#export_name("strategyRemotePollQueryJson")
pub fn strategy_remote_poll_query_json(
  request : @remote.DispatchRequest,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_query_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollCancelJson")
pub fn strategy_remote_poll_cancel_json(
  request : @remote.DispatchRequest,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_cancel_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollReleaseJson")
pub fn strategy_remote_poll_release_json(
  request : @remote.DispatchRequest,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_release_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollNotSeenJson")
pub fn strategy_remote_poll_not_seen_json(
  request : @remote.DispatchRequest,
) -> String raise NodeHostFailure {
  match @remote.remote_poll_not_seen_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePollNotSeenAdmit")
pub fn strategy_remote_poll_not_seen_admit(
  body : String,
  request : @remote.DispatchRequest,
) -> Bool raise NodeHostFailure {
  match @remote.admit_remote_poll_not_seen_json(body, request) {
    Ok(_) => true
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchReplyJson")
pub fn strategy_remote_dispatch_reply_json(
  record : @remote.DispatchRecord,
) -> String raise NodeHostFailure {
  match @remote.remote_dispatch_reply_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchStatusJson")
pub fn strategy_remote_dispatch_status_json(
  record : @remote.DispatchRecord,
  evidence : @remote.RemoteExecutionEvidence?,
  subject : @remote.RemoteManagedOutputSubject?,
  measurement : @remote.RemoteManagedOutputMeasurement?,
) -> String raise NodeHostFailure {
  match
    @remote.remote_dispatch_status_json(record, evidence, subject, measurement) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchAdmitJson")
pub fn strategy_remote_dispatch_admit_json(
  body : String,
  claimed_request_cid : String,
) -> @remote.DispatchRequest raise NodeHostFailure {
  match @remote.admit_dispatch_request_json(body, claimed_request_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchResponseAdmitJson")
pub fn strategy_remote_dispatch_response_admit_json(
  body : String,
  request : @remote.DispatchRequest,
  status_reply : Bool,
) -> @remote.RemoteDispatchResponse raise NodeHostFailure {
  let kind = if status_reply {
    @remote.StatusReply
  } else {
    @remote.DispatchReply
  }
  match @remote.admit_remote_dispatch_response_json(body, request, kind) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_dispatch_response_projection(
  response : @remote.RemoteDispatchResponse,
) -> Array[Int] {
  @remote.remote_dispatch_response_projection(response)
}

///|
#export_name("strategyRemoteDispatchResponseEvidence")
pub fn strategy_remote_dispatch_response_evidence(
  response : @remote.RemoteDispatchResponse,
) -> @remote.RemoteExecutionEvidence? {
  @remote.remote_dispatch_response_evidence(response)
}

///|
#export_name("strategyRemoteDispatchResponseSubject")
pub fn strategy_remote_dispatch_response_subject(
  response : @remote.RemoteDispatchResponse,
) -> @remote.RemoteManagedOutputSubject? {
  @remote.remote_dispatch_response_subject(response)
}

///|
#export_name("strategyRemoteDispatchResponseMeasurement")
pub fn strategy_remote_dispatch_response_measurement(
  response : @remote.RemoteDispatchResponse,
) -> @remote.RemoteManagedOutputMeasurement? {
  @remote.remote_dispatch_response_measurement(response)
}

///|

pub fn strategy_remote_dispatch_journal_key(
  request : @remote.DispatchRequest,
) -> Array[String] {
  @remote.dispatch_request_journal_key(request)
}

///|

pub fn strategy_remote_dispatch_execution_scope(
  request : @remote.DispatchRequest,
) -> Array[String] {
  @remote.dispatch_request_execution_scope(request)
}

///|

pub fn strategy_remote_managed_runtime_registration_scope(
  capability : @remote.RemoteExecutionCapability,
  issuer : @remote.RemoteEvidenceIssuer,
) -> Array[String] raise NodeHostFailure {
  match @remote.remote_managed_runtime_registration_scope(capability, issuer) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDispatchBudgetIdentity")
pub fn strategy_remote_dispatch_budget_identity(
  request : @remote.DispatchRequest,
) -> String {
  @remote.dispatch_request_budget_cid(request)
}

///|
#export_name("strategyRemoteRecordMatchesDispatch")
pub fn strategy_remote_record_matches_dispatch(
  record : @remote.DispatchRecord,
  request : @remote.DispatchRequest,
) -> Bool {
  @remote.dispatch_record_matches_request(record, request)
}

///|
#export_name("strategyRemoteCoordinatorJournalCreate")
pub fn strategy_remote_coordinator_journal_create(
  authority : String,
) -> @remote.CoordinatorDispatchJournal raise NodeHostFailure {
  match @remote.create_coordinator_dispatch_journal(authority) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorIntentPrepare")
pub fn strategy_remote_coordinator_intent_prepare(
  journal : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> @remote.CoordinatorDispatchIntentAdmission raise NodeHostFailure {
  match @remote.prepare_coordinator_dispatch_intent(journal, request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorIntentIsNew")
pub fn strategy_remote_coordinator_intent_is_new(
  admission : @remote.CoordinatorDispatchIntentAdmission,
) -> Bool {
  @remote.coordinator_dispatch_intent_kind(admission) == @remote.NewDispatch
}

///|
#export_name("strategyRemoteCoordinatorIntentJson")
pub fn strategy_remote_coordinator_intent_json(
  admission : @remote.CoordinatorDispatchIntentAdmission,
) -> String raise NodeHostFailure {
  match @remote.coordinator_dispatch_intent_json(admission) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorIntentCommit")
pub fn strategy_remote_coordinator_intent_commit(
  admission : @remote.CoordinatorDispatchIntentAdmission,
  durable : Bool,
) -> @remote.CoordinatorDispatchIntentRecord raise NodeHostFailure {
  match @remote.commit_coordinator_dispatch_intent(admission, durable) {
    Ok((_, record)) => record
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorIntentMatches")
pub fn strategy_remote_coordinator_intent_matches(
  record : @remote.CoordinatorDispatchIntentRecord,
  request : @remote.DispatchRequest,
) -> Bool {
  @remote.coordinator_dispatch_intent_matches_request(record, request)
}

///|
#export_name("strategyRemoteCoordinatorDeliveryEnvelopeJson")
pub fn strategy_remote_coordinator_delivery_envelope_json(
  request : @remote.DispatchRequest,
  body : String,
) -> String raise NodeHostFailure {
  match @remote.coordinator_delivery_envelope_json(request, body) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorRedeliveryEligible")
pub fn strategy_remote_coordinator_redelivery_eligible(
  record : @remote.CoordinatorDispatchIntentRecord,
  request : @remote.DispatchRequest,
  not_seen_body : String,
  expected_authority : String,
  expected_site : String,
  expected_generation : Int,
  authorization_current : Bool,
  cancellation_requested : Bool,
) -> Bool raise NodeHostFailure {
  match
    @remote.coordinator_redelivery_eligible(
      record, request, not_seen_body, expected_authority, expected_site, expected_generation,
      authorization_current, cancellation_requested,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorDeliveryContextCurrent")
pub fn strategy_remote_coordinator_delivery_context_current(
  request : @remote.DispatchRequest,
  expected_authority : String,
  expected_site : String,
  expected_generation : Int,
  authorization_current : Bool,
  cancellation_requested : Bool,
) -> Bool raise NodeHostFailure {
  match
    @remote.coordinator_delivery_context_current(
      request, expected_authority, expected_site, expected_generation, authorization_current,
      cancellation_requested,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorIntentRestore")
pub fn strategy_remote_coordinator_intent_restore(
  journal : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> @remote.CoordinatorDispatchIntentRecord raise NodeHostFailure {
  match @remote.restore_coordinator_dispatch_intent(journal, request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorPrepareUnknown")
pub fn strategy_remote_coordinator_prepare_unknown(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> @remote.CoordinatorDispatchTransition raise NodeHostFailure {
  match @remote.prepare_coordinator_outcome_unknown(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorPrepareObservation")
pub fn strategy_remote_coordinator_prepare_observation(
  record : @remote.CoordinatorDispatchIntentRecord,
  site_revision : Int,
  execution : Int,
  evidence : Int,
  cleanup : Int,
  material_available : Bool,
  quarantined_capacity : Bool,
  admitted_evidence : @remote.RemoteExecutionEvidence?,
  admitted_subject : @remote.RemoteManagedOutputSubject?,
  admitted_measurement : @remote.RemoteManagedOutputMeasurement?,
) -> @remote.CoordinatorDispatchTransition raise NodeHostFailure {
  let result = @remote.prepare_coordinator_observation(
    record, site_revision, execution, evidence, cleanup, material_available, quarantined_capacity,
    admitted_evidence, admitted_subject, admitted_measurement,
  )
  match result {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorPrepareObservationWithoutEvidence")
pub fn strategy_remote_coordinator_prepare_observation_without_evidence(
  record : @remote.CoordinatorDispatchIntentRecord,
  site_revision : Int,
  execution : Int,
  evidence : Int,
  cleanup : Int,
  material_available : Bool,
  quarantined_capacity : Bool,
) -> @remote.CoordinatorDispatchTransition raise NodeHostFailure {
  let result = @remote.prepare_coordinator_site_observation(
    record,
    site_revision,
    execution,
    evidence,
    cleanup,
    material_available,
    quarantined_capacity,
    None,
  )
  match result {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorPrepareObservationWithEvidence")
pub fn strategy_remote_coordinator_prepare_observation_with_evidence(
  record : @remote.CoordinatorDispatchIntentRecord,
  site_revision : Int,
  execution : Int,
  evidence : Int,
  cleanup : Int,
  material_available : Bool,
  quarantined_capacity : Bool,
  admitted_evidence : @remote.RemoteExecutionEvidence,
) -> @remote.CoordinatorDispatchTransition raise NodeHostFailure {
  let result = @remote.prepare_coordinator_site_observation(
    record,
    site_revision,
    execution,
    evidence,
    cleanup,
    material_available,
    quarantined_capacity,
    Some(admitted_evidence),
  )
  match result {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorPrepareManagedOutputObservation")
pub fn strategy_remote_coordinator_prepare_managed_output_observation(
  record : @remote.CoordinatorDispatchIntentRecord,
  site_revision : Int,
  execution : Int,
  evidence : Int,
  cleanup : Int,
  material_available : Bool,
  quarantined_capacity : Bool,
  admitted_evidence : @remote.RemoteExecutionEvidence,
  admitted_subject : @remote.RemoteManagedOutputSubject,
  admitted_measurement : @remote.RemoteManagedOutputMeasurement,
) -> @remote.CoordinatorDispatchTransition raise NodeHostFailure {
  let result = @remote.prepare_coordinator_managed_output_observation(
    record, site_revision, execution, evidence, cleanup, material_available, quarantined_capacity,
    admitted_evidence, admitted_subject, admitted_measurement,
  )
  match result {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_coordinator_transition_projection(
  transition : @remote.CoordinatorDispatchTransition,
) -> Array[String] {
  @remote.coordinator_dispatch_transition_projection(transition)
}

///|

pub fn strategy_remote_coordinator_transition_key(
  transition : @remote.CoordinatorDispatchTransition,
) -> Array[String] {
  @remote.coordinator_dispatch_transition_journal_key(transition)
}

///|
#export_name("strategyRemoteCoordinatorTransitionExpectedHistoryJson")
pub fn strategy_remote_coordinator_transition_expected_history_json(
  transition : @remote.CoordinatorDispatchTransition,
) -> String raise NodeHostFailure {
  match
    @remote.coordinator_dispatch_transition_expected_history_json(transition) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorTransitionHistoryJson")
pub fn strategy_remote_coordinator_transition_history_json(
  transition : @remote.CoordinatorDispatchTransition,
) -> String raise NodeHostFailure {
  match @remote.coordinator_dispatch_transition_history_json(transition) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorTransitionIsReplay")
pub fn strategy_remote_coordinator_transition_is_replay(
  transition : @remote.CoordinatorDispatchTransition,
) -> Bool {
  @remote.coordinator_dispatch_transition_is_replay(transition)
}

///|
/// Classify only enumerated observation-admission refusals. Unknown bridge
/// failures are not semantic rejection and must not be acknowledged.
#export_name("strategyRemoteCoordinatorObservationIssueCode")
pub fn strategy_remote_coordinator_observation_issue_code(
  failure : NodeHostFailure,
) -> String {
  match failure {
    RemoteDispatch(issue) =>
      match issue {
        @remote.StateCollision => "StateCollision"
        @remote.InvalidDispatch => "InvalidDispatch"
        @remote.ObservationHistoryCapacityExceeded =>
          "ObservationHistoryCapacityExceeded"
        @remote.ObservationAdmissionClosed => "ObservationAdmissionClosed"
        @remote.ObservationHistoryRequired => "ObservationHistoryRequired"
        _ => ""
      }
    _ => ""
  }
}

///|
#export_name("strategyRemoteCoordinatorRecordHistoryJson")
pub fn strategy_remote_coordinator_record_history_json(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> String raise NodeHostFailure {
  match @remote.coordinator_dispatch_record_history_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorHistoryRestore")
pub fn strategy_remote_coordinator_history_restore(
  record : @remote.CoordinatorDispatchIntentRecord,
  body : String,
  evidence : @remote.RemoteExecutionEvidence?,
) -> Unit raise NodeHostFailure {
  match
    @remote.restore_coordinator_dispatch_history_json(record, body, evidence) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorTransitionCommit")
pub fn strategy_remote_coordinator_transition_commit(
  transition : @remote.CoordinatorDispatchTransition,
  durable : Bool,
) -> Unit raise NodeHostFailure {
  match @remote.commit_coordinator_dispatch_transition(transition, durable) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_coordinator_record_status(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> Array[String] {
  @remote.coordinator_dispatch_record_state_codes(record)
}

///|
#export_name("strategyRemoteCoordinatorRecordRevision")
pub fn strategy_remote_coordinator_record_revision(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> Int {
  @remote.coordinator_dispatch_record_revision(record)
}

///|
#export_name("strategyRemoteCoordinatorRecordRestore")
pub fn strategy_remote_coordinator_record_restore(
  record : @remote.CoordinatorDispatchIntentRecord,
  revision : Int,
  progress : Int,
  site_revision : Int,
  execution : Int,
  evidence : Int,
  cleanup : Int,
  material_available : Bool,
  quarantined_capacity : Bool,
  evidence_cid : String,
  subject_cid : String,
  measurement_cid : String,
) -> Unit raise NodeHostFailure {
  let result = @remote.restore_coordinator_dispatch_record(
    record, revision, progress, site_revision, execution, evidence, cleanup, material_available,
    quarantined_capacity, evidence_cid, subject_cid, measurement_cid,
  )
  match result {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorOutputPrepare")
pub fn strategy_remote_coordinator_output_prepare(
  journal : @remote.CoordinatorDispatchJournal,
  output : @remote.RemotePollOutput,
  payload_request : @payload.PublicationPayloadRequest,
  transfer_request : @transfer.RemoteTransferRequest,
) -> @remote.CoordinatorOutputAdmission raise NodeHostFailure {
  match
    @remote.prepare_coordinator_output_intent(
      journal, output, payload_request, transfer_request,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorOutputIsNew")
pub fn strategy_remote_coordinator_output_is_new(
  admission : @remote.CoordinatorOutputAdmission,
) -> Bool {
  @remote.coordinator_output_intent_kind(admission) == @remote.NewDispatch
}

///|

pub fn strategy_remote_coordinator_output_admission_key(
  admission : @remote.CoordinatorOutputAdmission,
) -> Array[String] {
  @remote.coordinator_output_admission_key(admission)
}

///|
#export_name("strategyRemoteCoordinatorOutputAdmissionJson")
pub fn strategy_remote_coordinator_output_admission_json(
  admission : @remote.CoordinatorOutputAdmission,
) -> String raise NodeHostFailure {
  match @remote.coordinator_output_admission_json(admission) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorOutputCommit")
pub fn strategy_remote_coordinator_output_commit(
  admission : @remote.CoordinatorOutputAdmission,
  durable : Bool,
) -> @remote.CoordinatorOutputRecord raise NodeHostFailure {
  match @remote.commit_coordinator_output_intent(admission, durable) {
    Ok((_, record)) => record
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorOutputPrepareUnknown")
pub fn strategy_remote_coordinator_output_prepare_unknown(
  record : @remote.CoordinatorOutputRecord,
) -> @remote.CoordinatorOutputTransition raise NodeHostFailure {
  match @remote.prepare_coordinator_output_unknown(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorOutputPrepareSuccess")
pub fn strategy_remote_coordinator_output_prepare_success(
  record : @remote.CoordinatorOutputRecord,
  result : @remote.RemoteOutputResult,
) -> @remote.CoordinatorOutputTransition raise NodeHostFailure {
  match @remote.prepare_coordinator_output_success(record, result) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_coordinator_output_transition_key(
  transition : @remote.CoordinatorOutputTransition,
) -> Array[String] {
  @remote.coordinator_output_transition_key(transition)
}

///|

pub fn strategy_remote_coordinator_output_transition_projection(
  transition : @remote.CoordinatorOutputTransition,
) -> Array[String] {
  @remote.coordinator_output_transition_projection(transition)
}

///|
#export_name("strategyRemoteCoordinatorOutputTransitionCommit")
pub fn strategy_remote_coordinator_output_transition_commit(
  transition : @remote.CoordinatorOutputTransition,
  durable : Bool,
) -> Unit raise NodeHostFailure {
  match @remote.commit_coordinator_output_transition(transition, durable) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_coordinator_output_record_key(
  record : @remote.CoordinatorOutputRecord,
) -> Array[String] {
  @remote.coordinator_output_record_key(record)
}

///|

pub fn strategy_remote_coordinator_output_record_status(
  record : @remote.CoordinatorOutputRecord,
) -> Array[String] {
  @remote.coordinator_output_record_status(record)
}

///|
#export_name("strategyRemoteCoordinatorOutputRecordRevision")
pub fn strategy_remote_coordinator_output_record_revision(
  record : @remote.CoordinatorOutputRecord,
) -> Int {
  @remote.coordinator_output_record_revision(record)
}

///|
#export_name("strategyRemoteCoordinatorOutputRecordResultJson")
pub fn strategy_remote_coordinator_output_record_result_json(
  record : @remote.CoordinatorOutputRecord,
) -> String raise NodeHostFailure {
  match @remote.coordinator_output_record_result_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_coordinator_output_record_result_projection(
  record : @remote.CoordinatorOutputRecord,
) -> Array[String] raise NodeHostFailure {
  match @remote.coordinator_output_record_result_projection(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorOutputRecordRestore")
pub fn strategy_remote_coordinator_output_record_restore(
  record : @remote.CoordinatorOutputRecord,
  revision : Int,
  progress : Int,
  result_json : String,
) -> Unit raise NodeHostFailure {
  match
    @remote.restore_coordinator_output_record(
      record, revision, progress, result_json,
    ) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteCoordinatorCompletionEvidenceAvailable")
pub fn strategy_remote_coordinator_completion_evidence_available(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> Bool {
  @remote.coordinator_completion_evidence_available(record)
}

///|
#export_name("strategyRemoteJournalCreate")
pub fn strategy_remote_journal_create(
  site : @site.ExecutionSite,
) -> @remote.SiteDispatchJournal raise NodeHostFailure {
  match @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1") {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionPrepare")
pub fn strategy_remote_admission_prepare(
  journal : @remote.SiteDispatchJournal,
  request : @remote.DispatchRequest,
) -> @remote.DispatchAdmission raise NodeHostFailure {
  match @remote.prepare_dispatch_acceptance(journal, request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionIsNew")
pub fn strategy_remote_admission_is_new(
  admission : @remote.DispatchAdmission,
) -> Bool {
  @remote.dispatch_admission_kind(admission) == @remote.NewDispatch
}

///|
#export_name("strategyRemoteAdmissionJson")
pub fn strategy_remote_admission_json(
  admission : @remote.DispatchAdmission,
) -> String raise NodeHostFailure {
  match @remote.dispatch_admission_request_json(admission) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionCommit")
pub fn strategy_remote_admission_commit(
  admission : @remote.DispatchAdmission,
  durable : Bool,
) -> @remote.DispatchRecord raise NodeHostFailure {
  match @remote.commit_dispatch_acceptance(admission, durable) {
    Ok((_, record)) => record
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareProvisioning")
pub fn strategy_remote_prepare_provisioning(
  record : @remote.DispatchRecord,
  capability : @remote.RemoteExecutionCapability,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_begin_provisioning(record, capability) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareManagedProvisioning")
pub fn strategy_remote_prepare_managed_provisioning(
  record : @remote.DispatchRecord,
  capability : @remote.RemoteExecutionCapability,
  issuer : @remote.RemoteEvidenceIssuer,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_begin_managed_provisioning(record, capability, issuer) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareExecution")
pub fn strategy_remote_prepare_execution(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_begin_remote_execution(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareSettled")
pub fn strategy_remote_prepare_settled(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_confirm_native_settled(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareFailed")
pub fn strategy_remote_prepare_failed(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_confirm_execution_failed(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareCancelled")
pub fn strategy_remote_prepare_cancelled(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_confirm_execution_cancelled(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareReconciledFailure")
pub fn strategy_remote_prepare_reconciled_failure(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_reconcile_failed_execution(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareReconciledCancellation")
pub fn strategy_remote_prepare_reconciled_cancellation(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_reconcile_cancelled_execution(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareRetained")
pub fn strategy_remote_prepare_retained(
  record : @remote.DispatchRecord,
  material_generation : String,
  holding_evidence_cid : String,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match
    @remote.prepare_retain_remote_output(
      record, material_generation, holding_evidence_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRegisterEvidenceIssuer")
pub fn strategy_remote_register_evidence_issuer(
  site : @site.ExecutionSite,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  evidence_kind : String,
  issuer_capability_cid : String,
) -> @remote.RemoteEvidenceIssuer raise NodeHostFailure {
  match
    @remote.register_remote_evidence_issuer(
      site, runtime_bundle_cid, connector_registration, connector_revision, strategy_revision,
      evidence_kind, issuer_capability_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRegisterExecutionCapability")
pub fn strategy_remote_register_execution_capability(
  site : @site.ExecutionSite,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  operation_capability_cid : String,
) -> @remote.RemoteExecutionCapability raise NodeHostFailure {
  match
    @remote.register_remote_execution_capability(
      site, runtime_bundle_cid, connector_registration, connector_revision, strategy_revision,
      operation_capability_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_execution_capability_scope(
  capability : @remote.RemoteExecutionCapability,
) -> Array[String] {
  @remote.remote_execution_capability_scope(capability)
}

///|
#export_name("strategyRemoteIssueExecutionEvidence")
pub fn strategy_remote_issue_execution_evidence(
  issuer : @remote.RemoteEvidenceIssuer,
  record : @remote.DispatchRecord,
  evidence_subject_cid : String,
) -> @remote.RemoteExecutionEvidence raise NodeHostFailure {
  match
    @remote.issue_remote_execution_evidence(
      issuer, record, evidence_subject_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteOutputHoldingEvidenceIdentity")
pub fn strategy_remote_output_holding_evidence_identity(
  request : @remote.DispatchRequest,
  material_generation : String,
  retained_bytes : Int64,
) -> String raise NodeHostFailure {
  match
    @remote.remote_output_holding_evidence_cid(
      request, material_generation, retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputSubjectPrepare")
pub fn strategy_remote_managed_output_subject_prepare(
  dispatch_request_cid : String,
  material_generation : String,
  holding_evidence_cid : String,
  managed_profile_cid : String,
  result_schema_cid : String,
  logical_view_cid : String,
  representation_codec_cid : String,
  physical_manifest_cid : String,
  measurement_evidence_cid : String,
  row_count : Int,
  retained_bytes : Int64,
) -> @remote.RemoteManagedOutputSubject raise NodeHostFailure {
  match
    @remote.prepare_remote_managed_output_subject(
      dispatch_request_cid, material_generation, holding_evidence_cid, managed_profile_cid,
      result_schema_cid, logical_view_cid, representation_codec_cid, physical_manifest_cid,
      measurement_evidence_cid, row_count, retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputEvidenceKind")
pub fn strategy_remote_managed_output_evidence_kind() -> String {
  @remote.remote_managed_output_evidence_kind()
}

///|
#export_name("strategyRemoteManagedOutputSubjectAdmit")
pub fn strategy_remote_managed_output_subject_admit(
  dispatch_request_cid : String,
  material_generation : String,
  holding_evidence_cid : String,
  managed_profile_cid : String,
  result_schema_cid : String,
  logical_view_cid : String,
  representation_codec_cid : String,
  physical_manifest_cid : String,
  measurement_evidence_cid : String,
  row_count : Int,
  retained_bytes : Int64,
  claimed_subject_cid : String,
) -> @remote.RemoteManagedOutputSubject raise NodeHostFailure {
  match
    @remote.admit_remote_managed_output_subject(
      dispatch_request_cid, material_generation, holding_evidence_cid, managed_profile_cid,
      result_schema_cid, logical_view_cid, representation_codec_cid, physical_manifest_cid,
      measurement_evidence_cid, row_count, retained_bytes, claimed_subject_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputSubjectAdmitJson")
pub fn strategy_remote_managed_output_subject_admit_json(
  body : String,
  claimed_subject_cid : String,
  request : @remote.DispatchRequest,
) -> @remote.RemoteManagedOutputSubject raise NodeHostFailure {
  match
    @remote.admit_remote_managed_output_subject_json(
      body, claimed_subject_cid, request,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputSubjectIdentity")
pub fn strategy_remote_managed_output_subject_identity(
  subject : @remote.RemoteManagedOutputSubject,
) -> String {
  @remote.remote_managed_output_subject_cid(subject)
}

///|
#export_name("strategyRemoteManagedOutputSubjectJson")
pub fn strategy_remote_managed_output_subject_json(
  subject : @remote.RemoteManagedOutputSubject,
) -> String raise NodeHostFailure {
  match @remote.remote_managed_output_subject_json(subject) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_managed_output_subject_projection(
  subject : @remote.RemoteManagedOutputSubject,
) -> Array[String] {
  @remote.remote_managed_output_subject_projection(subject)
}

///|

pub fn strategy_remote_managed_output_measurement_prepare(
  row_count : Int,
  admission_nodes : Int,
  admission_text_bytes : Int,
  admission_work : Int,
  column_rows : Array[Int],
  column_bytes : Array[Int],
  column_nodes : Array[Int],
  column_max_value_bytes : Array[Int],
  column_null_rows : Array[Int],
  column_admitted_depths : Array[Int],
) -> @remote.RemoteManagedOutputMeasurement raise NodeHostFailure {
  match
    @remote.prepare_remote_managed_output_measurement(
      row_count, admission_nodes, admission_text_bytes, admission_work, column_rows,
      column_bytes, column_nodes, column_max_value_bytes, column_null_rows, column_admitted_depths,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_managed_output_measurement_admit(
  row_count : Int,
  admission_nodes : Int,
  admission_text_bytes : Int,
  admission_work : Int,
  column_rows : Array[Int],
  column_bytes : Array[Int],
  column_nodes : Array[Int],
  column_max_value_bytes : Array[Int],
  column_null_rows : Array[Int],
  column_admitted_depths : Array[Int],
  claimed_measurement_cid : String,
) -> @remote.RemoteManagedOutputMeasurement raise NodeHostFailure {
  match
    @remote.admit_remote_managed_output_measurement(
      row_count, admission_nodes, admission_text_bytes, admission_work, column_rows,
      column_bytes, column_nodes, column_max_value_bytes, column_null_rows, column_admitted_depths,
      claimed_measurement_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputMeasurementAdmitJson")
pub fn strategy_remote_managed_output_measurement_admit_json(
  body : String,
  claimed_measurement_cid : String,
) -> @remote.RemoteManagedOutputMeasurement raise NodeHostFailure {
  match
    @remote.admit_remote_managed_output_measurement_json(
      body, claimed_measurement_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputMeasurementIdentity")
pub fn strategy_remote_managed_output_measurement_identity(
  measurement : @remote.RemoteManagedOutputMeasurement,
) -> String {
  @remote.remote_managed_output_measurement_cid(measurement)
}

///|
#export_name("strategyRemoteManagedOutputMeasurementJson")
pub fn strategy_remote_managed_output_measurement_json(
  measurement : @remote.RemoteManagedOutputMeasurement,
) -> String raise NodeHostFailure {
  match @remote.remote_managed_output_measurement_json(measurement) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_managed_output_measurement_projection(
  measurement : @remote.RemoteManagedOutputMeasurement,
) -> Array[Array[Int]] {
  @remote.remote_managed_output_measurement_projection(measurement)
}

///|
#export_name("strategyRemoteManagedOutputSubjectMatchesMeasurement")
pub fn strategy_remote_managed_output_subject_matches_measurement(
  subject : @remote.RemoteManagedOutputSubject,
  measurement : @remote.RemoteManagedOutputMeasurement,
) -> Bool {
  @remote.remote_managed_output_subject_matches_measurement(
    subject, measurement,
  )
}

///|
#export_name("strategyRemoteIssueManagedOutputEvidence")
pub fn strategy_remote_issue_managed_output_evidence(
  issuer : @remote.RemoteEvidenceIssuer,
  record : @remote.DispatchRecord,
  subject : @remote.RemoteManagedOutputSubject,
) -> @remote.RemoteExecutionEvidence raise NodeHostFailure {
  match @remote.issue_remote_managed_output_evidence(issuer, record, subject) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteManagedOutputSubjectMatchesEvidence")
pub fn strategy_remote_managed_output_subject_matches_evidence(
  subject : @remote.RemoteManagedOutputSubject,
  evidence : @remote.RemoteExecutionEvidence,
  request : @remote.DispatchRequest,
) -> Bool {
  @remote.remote_managed_output_subject_matches_evidence(
    subject, evidence, request,
  )
}

///|
#export_name("strategyRemoteExecutionEvidenceIdentity")
pub fn strategy_remote_execution_evidence_identity(
  evidence : @remote.RemoteExecutionEvidence,
) -> String {
  @remote.remote_execution_evidence_cid(evidence)
}

///|
#export_name("strategyRemoteExecutionEvidenceAdmit")
pub fn strategy_remote_execution_evidence_admit(
  connector_registration : String,
  connector_revision : String,
  dispatch_request_cid : String,
  evidence_kind : String,
  evidence_subject_cid : String,
  holding_evidence_cid : String,
  issuer_capability_cid : String,
  material_generation : String,
  obligations_cid : String,
  runtime_bundle_cid : String,
  site_generation : Int,
  site_key : String,
  strategy_revision : String,
  claimed_evidence_cid : String,
) -> @remote.RemoteExecutionEvidence raise NodeHostFailure {
  match
    @remote.admit_remote_execution_evidence(
      connector_registration, connector_revision, dispatch_request_cid, evidence_kind,
      evidence_subject_cid, holding_evidence_cid, issuer_capability_cid, material_generation,
      obligations_cid, runtime_bundle_cid, site_generation, site_key, strategy_revision,
      claimed_evidence_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteExecutionEvidenceAdmitJson")
pub fn strategy_remote_execution_evidence_admit_json(
  body : String,
  claimed_evidence_cid : String,
  request : @remote.DispatchRequest,
) -> @remote.RemoteExecutionEvidence raise NodeHostFailure {
  match
    @remote.admit_remote_execution_evidence_json(
      body, claimed_evidence_cid, request,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteExecutionEvidenceMatchesDispatch")
pub fn strategy_remote_execution_evidence_matches_dispatch(
  evidence : @remote.RemoteExecutionEvidence,
  request : @remote.DispatchRequest,
) -> Bool {
  @remote.remote_execution_evidence_matches_dispatch(evidence, request)
}

///|
#export_name("strategyRemoteExecutionEvidenceJson")
pub fn strategy_remote_execution_evidence_json(
  evidence : @remote.RemoteExecutionEvidence,
) -> String raise NodeHostFailure {
  match @remote.remote_execution_evidence_json(evidence) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareEvidence")
pub fn strategy_remote_prepare_evidence(
  record : @remote.DispatchRecord,
  evidence : @remote.RemoteExecutionEvidence,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_durable_execution_evidence(record, evidence) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareEvidenceRejection")
pub fn strategy_remote_prepare_evidence_rejection(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_reject_execution_evidence(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeStartable")
pub fn strategy_remote_runtime_startable(
  record : @remote.DispatchRecord,
) -> Bool {
  @remote.remote_runtime_record_startable(record)
}

///|
#export_name("strategyRemoteRuntimeCustodyCreate")
pub fn strategy_remote_runtime_custody_create() -> @remote.RemoteRuntimeCustody {
  @remote.create_remote_runtime_custody()
}

///|
#export_name("strategyRemoteRuntimeRestoreFailedPartialCustody")
pub fn strategy_remote_runtime_restore_failed_partial_custody(
  record : @remote.DispatchRecord,
  expected_revision : Int,
  source_request_cid : String,
  source_wire : String,
  material_generation : String,
  source_measurement_cid : String,
  measurement : @remote.RemoteManagedOutputMeasurement,
  source_owner : String,
  source_generation : String,
  process_request_cid : String,
  process_material_generation : String,
  process_owner : String,
  process_generation : String,
) -> @remote.RemoteRuntimeCustody raise NodeHostFailure {
  match
    @remote.restore_remote_runtime_failed_partial_custody(
      record, expected_revision, source_request_cid, source_wire, material_generation,
      source_measurement_cid, measurement, source_owner, source_generation, process_request_cid,
      process_material_generation, process_owner, process_generation,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeCustodyAcquireOperation")
pub fn strategy_remote_runtime_custody_acquire_operation(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_acquire_operation(custody)
}

///|
#export_name("strategyRemoteRuntimeRestoreCompletedCleanupCustody")
pub fn strategy_remote_runtime_restore_completed_cleanup_custody(
  record : @remote.DispatchRecord,
  evidence : @remote.RemoteExecutionEvidence,
  subject : @remote.RemoteManagedOutputSubject,
  measurement : @remote.RemoteManagedOutputMeasurement,
) -> @remote.RemoteRuntimeCustody raise NodeHostFailure {
  match @remote.restore_remote_runtime_completed_cleanup_custody(
    record, evidence, subject, measurement,
  ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeCustodySettleOperation")
pub fn strategy_remote_runtime_custody_settle_operation(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_settle_operation(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyOperationSettled")
pub fn strategy_remote_runtime_custody_operation_settled(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_operation_settled(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyOperationAcquired")
pub fn strategy_remote_runtime_custody_operation_acquired(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_operation_acquired(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyAcquireOutput")
pub fn strategy_remote_runtime_custody_acquire_output(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_acquire_output(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyReleaseOutput")
pub fn strategy_remote_runtime_custody_release_output(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_release_output(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyOutputReleased")
pub fn strategy_remote_runtime_custody_output_released(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_output_released(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyOutputAcquired")
pub fn strategy_remote_runtime_custody_output_acquired(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_output_acquired(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyAcquireHolding")
pub fn strategy_remote_runtime_custody_acquire_holding(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_acquire_holding(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyReleaseHolding")
pub fn strategy_remote_runtime_custody_release_holding(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_release_holding(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyHoldingReleased")
pub fn strategy_remote_runtime_custody_holding_released(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_holding_released(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyHoldingAcquired")
pub fn strategy_remote_runtime_custody_holding_acquired(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_holding_acquired(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyAcquireBundle")
pub fn strategy_remote_runtime_custody_acquire_bundle(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_acquire_bundle(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyReleaseBundle")
pub fn strategy_remote_runtime_custody_release_bundle(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_release_bundle(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyBundleReleased")
pub fn strategy_remote_runtime_custody_bundle_released(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_bundle_released(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyBundleAcquired")
pub fn strategy_remote_runtime_custody_bundle_acquired(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_bundle_acquired(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyRecordFailure")
pub fn strategy_remote_runtime_custody_record_failure(
  custody : @remote.RemoteRuntimeCustody,
  cancelled : Bool,
  stop_required : Bool,
  stop_confirmed : Bool,
) -> Bool {
  @remote.remote_runtime_custody_record_failure(
    custody, cancelled, stop_required, stop_confirmed,
  )
}

///|
#export_name("strategyRemoteRuntimeCustodyConfirmStop")
pub fn strategy_remote_runtime_custody_confirm_stop(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_confirm_stop(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyStopPending")
pub fn strategy_remote_runtime_custody_stop_pending(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_stop_pending(custody)
}

///|
#export_name("strategyRemoteRuntimeCustodyResourcesReclaimed")
pub fn strategy_remote_runtime_custody_resources_reclaimed(
  custody : @remote.RemoteRuntimeCustody,
) -> Bool {
  @remote.remote_runtime_custody_resources_reclaimed(custody)
}

///|
#export_name("strategyRemoteRuntimeSuccessAction")
pub fn strategy_remote_runtime_success_action(
  record : @remote.DispatchRecord,
  custody : @remote.RemoteRuntimeCustody,
) -> Int raise NodeHostFailure {
  match @remote.prepare_remote_runtime_success(record, custody) {
    Ok(value) => @remote.remote_runtime_success_action_code(value)
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeAdmission")
pub fn strategy_remote_runtime_admission(
  runtime_closed : Bool,
  record_matches : Bool,
  registration_available : Bool,
  budget_available : Bool,
  active_dispatch : Bool,
  site_available : Bool,
  capacity_supported : Bool,
  record_startable : Bool,
) -> Int {
  @remote.remote_runtime_admission_code(
    @remote.classify_remote_runtime_admission(
      runtime_closed, record_matches, registration_available, budget_available, active_dispatch,
      site_available, capacity_supported, record_startable,
    ),
  )
}

///|
#export_name("strategyRemoteRuntimeFailurePlan")
pub fn strategy_remote_runtime_failure_plan(
  record : @remote.DispatchRecord,
  cancelled : Bool,
  stop_confirmed : Bool,
) -> @remote.RemoteRuntimeStep raise NodeHostFailure {
  match
    @remote.prepare_remote_runtime_failure(record, cancelled, stop_confirmed) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeOwnedFailurePlan")
pub fn strategy_remote_runtime_owned_failure_plan(
  record : @remote.DispatchRecord,
  custody : @remote.RemoteRuntimeCustody,
) -> @remote.RemoteRuntimeStep raise NodeHostFailure {
  match @remote.prepare_owned_remote_runtime_failure(record, custody) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeCleanupPlan")
pub fn strategy_remote_runtime_cleanup_plan(
  record : @remote.DispatchRecord,
  cancelled : Bool,
  stop_confirmed : Bool,
  resources_reclaimed : Bool,
) -> @remote.RemoteRuntimeStep raise NodeHostFailure {
  match
    @remote.prepare_remote_runtime_cleanup(
      record, cancelled, stop_confirmed, resources_reclaimed,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeOwnedCleanupPlan")
pub fn strategy_remote_runtime_owned_cleanup_plan(
  record : @remote.DispatchRecord,
  custody : @remote.RemoteRuntimeCustody,
) -> @remote.RemoteRuntimeStep raise NodeHostFailure {
  match @remote.prepare_owned_remote_runtime_cleanup(record, custody) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeReclaimUnknownPlan")
pub fn strategy_remote_runtime_reclaim_unknown_plan(
  record : @remote.DispatchRecord,
) -> @remote.RemoteRuntimeStep raise NodeHostFailure {
  match @remote.prepare_remote_runtime_reclaim_unknown(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRuntimeStepAction")
pub fn strategy_remote_runtime_step_action(
  step : @remote.RemoteRuntimeStep,
) -> Int {
  @remote.remote_runtime_step_action_code(step)
}

///|
#export_name("strategyRemoteRuntimeStepTransition")
pub fn strategy_remote_runtime_step_transition(
  step : @remote.RemoteRuntimeStep,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.remote_runtime_step_transition(step) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareUnknown")
pub fn strategy_remote_prepare_unknown(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_mark_execution_unknown(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareRelease")
pub fn strategy_remote_prepare_release(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_begin_remote_release(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareReleased")
pub fn strategy_remote_prepare_released(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_confirm_remote_release(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareLossRecovery")
pub fn strategy_remote_prepare_loss_recovery(
  record : @remote.DispatchRecord,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.prepare_reconcile_cleanup_after_loss(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareForceLoss")
pub fn strategy_remote_prepare_force_loss(
  journal : @remote.SiteDispatchJournal,
  record : @remote.DispatchRecord,
  authorized : Bool,
) -> @remote.ForceLossTransition raise NodeHostFailure {
  match @remote.prepare_force_loss(journal, record, authorized) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_force_loss_projection(
  transition : @remote.ForceLossTransition,
) -> Array[String] {
  @remote.force_loss_projection(transition)
}

///|

pub fn strategy_remote_force_loss_key(
  transition : @remote.ForceLossTransition,
) -> Array[String] {
  @remote.force_loss_journal_key(transition)
}

///|
#export_name("strategyRemoteForceLossCommit")
pub fn strategy_remote_force_loss_commit(
  transition : @remote.ForceLossTransition,
  durable : Bool,
) -> Unit raise NodeHostFailure {
  match @remote.commit_force_loss(transition, durable) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemotePrepareRestart")
pub fn strategy_remote_prepare_restart(
  journal : @remote.SiteDispatchJournal,
  replacement : @site.ExecutionSite,
) -> @remote.SiteRestartTransition raise NodeHostFailure {
  match @remote.prepare_site_generation_restart(journal, replacement) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRestartCount")
pub fn strategy_remote_restart_count(
  restart : @remote.SiteRestartTransition,
) -> Int {
  @remote.site_restart_transition_count(restart)
}

///|
#export_name("strategyRemoteRestartAt")
pub fn strategy_remote_restart_at(
  restart : @remote.SiteRestartTransition,
  index : Int,
) -> @remote.DispatchTransition raise NodeHostFailure {
  match @remote.site_restart_transition_at(restart, index) {
    Some(value) => value
    None => raise InvalidCommand
  }
}

///|

pub fn strategy_remote_restart_metadata(
  restart : @remote.SiteRestartTransition,
) -> Array[String] {
  @remote.site_restart_metadata(restart)
}

///|
#export_name("strategyRemoteRestartCommit")
pub fn strategy_remote_restart_commit(
  restart : @remote.SiteRestartTransition,
  durable : Bool,
) -> Int raise NodeHostFailure {
  match @remote.commit_site_generation_restart(restart, durable) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_transition_projection(
  transition : @remote.DispatchTransition,
) -> Array[String] {
  @remote.dispatch_transition_projection(transition)
}

///|

pub fn strategy_remote_transition_key(
  transition : @remote.DispatchTransition,
) -> Array[String] {
  @remote.dispatch_transition_journal_key(transition)
}

///|
#export_name("strategyRemoteTransitionCommit")
pub fn strategy_remote_transition_commit(
  transition : @remote.DispatchTransition,
  durable : Bool,
) -> Unit raise NodeHostFailure {
  match @remote.commit_dispatch_transition(transition, durable) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|

pub fn strategy_remote_record_status(
  record : @remote.DispatchRecord,
) -> Array[Int] {
  @remote.dispatch_record_state_codes(record)
}

///|
#export_name("strategyRemoteRecordRevision")
pub fn strategy_remote_record_revision(record : @remote.DispatchRecord) -> Int {
  @remote.dispatch_record_revision(record)
}

///|
#export_name("strategyRemoteRecordRestore")
pub fn strategy_remote_record_restore(
  record : @remote.DispatchRecord,
  revision : Int,
  execution : Int,
  evidence : Int,
  cleanup : Int,
  material_available : Bool,
  quarantined_capacity : Bool,
  material_generation : String,
  holding_evidence_cid : String,
  execution_evidence_cid : String,
) -> Unit raise NodeHostFailure {
  match
    @remote.restore_dispatch_record(
      record, revision, execution, evidence, cleanup, material_available, quarantined_capacity,
      material_generation, holding_evidence_cid, execution_evidence_cid,
    ) {
    Ok(_) => ()
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteHistoricalRestore")
pub fn strategy_remote_historical_restore(
  journal : @remote.SiteDispatchJournal,
  request : @remote.DispatchRequest,
) -> @remote.DispatchRecord raise NodeHostFailure {
  match @remote.restore_historical_dispatch(journal, request) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDurableRecordAdmitJson")
pub fn strategy_remote_durable_record_admit_json(
  body : String,
) -> @remote.DurableDispatchRecord raise NodeHostFailure {
  match @remote.admit_durable_dispatch_record(@utf8.encode(body)) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteDurableRecordRestore")
pub fn strategy_remote_durable_record_restore(
  journal : @remote.SiteDispatchJournal,
  durable : @remote.DurableDispatchRecord,
) -> @remote.DispatchRecord raise NodeHostFailure {
  match @remote.restore_durable_dispatch_record(journal, durable) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteRecordDurableJson")
pub fn strategy_remote_record_durable_json(
  record : @remote.DispatchRecord,
) -> String raise NodeHostFailure {
  match @remote.dispatch_record_durable_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteAdmissionDurableJson")
pub fn strategy_remote_admission_durable_json(
  admission : @remote.DispatchAdmission,
) -> String raise NodeHostFailure {
  match @remote.dispatch_admission_durable_json(admission) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteTransitionDurableJson")
pub fn strategy_remote_transition_durable_json(
  transition : @remote.DispatchTransition,
) -> String raise NodeHostFailure {
  match @remote.dispatch_transition_durable_json(transition) {
    Ok(value) => value
    Err(issue) => raise RemoteDispatch(issue)
  }
}

///|
#export_name("strategyRemoteTransitionExpectedRevision")
pub fn strategy_remote_transition_expected_revision(
  transition : @remote.DispatchTransition,
) -> Int {
  @remote.dispatch_transition_expected_revision(transition)
}

///|
#export_name("strategyRemoteDurableRecordJson")
pub fn strategy_remote_durable_record_json(
  record : @remote.DurableDispatchRecord,
) -> String {
  @remote.durable_dispatch_record_json(record)
}

///|
#export_name("strategyRemoteDurableRecordRevision")
pub fn strategy_remote_durable_record_revision(
  record : @remote.DurableDispatchRecord,
) -> Int {
  @remote.durable_dispatch_record_revision(record)
}

///|

pub fn strategy_remote_durable_record_key(
  record : @remote.DurableDispatchRecord,
) -> Array[String] {
  @remote.durable_dispatch_record_journal_key(record)
}

///|
#export_name("strategyRemoteDurableRecordIdentity")
pub fn strategy_remote_durable_record_identity(
  record : @remote.DurableDispatchRecord,
) -> String {
  @remote.durable_dispatch_record_request_identity(record)
}

// NODE_CREDENTIAL_HTTP_BEGIN
///|
#export_name("strategyRemoteResponseLimitIssue")
pub fn strategy_remote_response_limit_issue(received : Int64, limit : Int64) -> String {
  if @credential_io.http_response_fits_limit(received, limit) {
    ""
  } else {
    "RemoteSiteResponseTooLarge"
  }
}

///|
#external
pub type RemoteHttpReply

///|
extern "js" fn remote_http_reply(
  body : String,
  code : String,
  status : Int32,
) -> RemoteHttpReply = "(body, code, status) => ({body, code, status})"

///|
#export_name("strategyRemoteHttpReply")
pub fn strategy_remote_http_reply(status : Int32, read_body : () -> Bytes) -> RemoteHttpReply {
  match @credential_io.decode_http_200_body(status, () => {
    // Keep the Node client's TextDecoder default of stripping one UTF-8 BOM.
    let body = read_body()
    if body.length() >= 3 &&
      body[0] == b'\xef' && body[1] == b'\xbb' && body[2] == b'\xbf' {
      body[3:]
    } else {
      body[:]
    }
  }) {
    Ok(text) => remote_http_reply(text, "", 0)
    Err(Rejected(rejected)) => remote_http_reply("", "RemoteSiteRejected", rejected)
    Err(_) => remote_http_reply("", "InvalidRemoteSiteResponse", 0)
  }
}

///|
#export_name("clientCredentialHttpDraftBody")
pub fn client_credential_http_draft_body(
  http_method : String, present : Bool, require_body : Bool,
) -> String {
  guard @credential_io.credential_method(http_method) is Some(verb) else {
    return "InvalidHttpRequestMethod"
  }
  if @credential_io.credential_request_body_shape(verb, present, require_body~) {
    ""
  } else {
    "InvalidHttpRequestBody"
  }
}

///|
#export_name("clientCredentialHttpHeaderCounts")
pub fn client_credential_http_header_counts(
  request_count : Int32,
  response_count : Int32,
) -> String {
  match @credential_io.credential_http_header_counts(request_count, response_count) {
    Ok(_) => ""
    Err(issue) => issue.code()
  }
}

///|
#export_name("clientCredentialHttpRequestHeaders")
pub fn client_credential_http_request_headers(
  count : Int32,
  name_at : (Int32) -> String,
  value_at : (Int32) -> String,
) -> String {
  match @credential_io.admit_credential_request_header_fields(count, name_at, value_at) {
    Ok(_) => ""
    Err(issue) => issue.code()
  }
}

///|
#export_name("clientCredentialHttpMediaType")
pub fn client_credential_http_media_type(value : String) -> Bool {
  @credential_io.valid_request_header_value(value)
}

///|
#export_name("clientCredentialHttpAdmission")
pub fn client_credential_http_admission(
  http_method : String,
  target : String,
  body_present : Bool,
  body_bytes : Double,
  body_limit : Double,
  binary : Bool,
  binary_limit : Double,
  media_type : String,
  acquire_headers : () -> FixedArray[FixedArray[String]],
) -> String {
  match @credential_io.client_credential_http_admission(
    http_method, target, body_present, body_bytes, body_limit,
    if binary { Some((binary_limit, media_type)) } else { None },
    () => {
      let headers = acquire_headers()
      let fields = Array::makei(headers.length() - 1, index => {
        let pair = headers[index + 1]
        (pair[0], pair[1])
      })
      (fields, Array::from_iter(headers[0].iter()))
    },
  ) {
    Ok(_) => ""
    Err(issue) => issue.code()
  }
}

///|
#export_name("clientCredentialHttpResponseFitsLimit")
pub fn client_credential_http_response_fits_limit(
  received : Int64,
  limit : Int64,
) -> Bool {
  @credential_io.http_response_fits_limit(received, limit)
}

///|
#export_name("clientCredentialHttpResponseReadSize")
pub fn client_credential_http_response_read_size(
  received : Int64,
  limit : Int64,
  quantum : Int32,
) -> Int32 {
  @credential_io.http_response_next_read_size(received, limit, quantum)
}

///|
#export_name("clientCredentialHttpObserveResponseHeaders")
pub fn client_credential_http_observe_response_headers(
  names : FixedArray[String],
  raw : FixedArray[String],
) -> Result[FixedArray[FixedArray[String]], String] {
  guard @credential_io.credential_response_header_names(Array::from_iter(names.iter()))
    is Some(declaration) && raw.length() % 2 == 0 else {
    return Err("HttpHeaderObservationInvalid")
  }
  let fields = Array::makei(raw.length() / 2, index => {
    (raw[2 * index], raw[2 * index + 1])
  })
  guard declaration.observe_fields(fields) is Some(observed) else {
    return Err("HttpHeaderObservationExceeded")
  }
  Ok(FixedArray::from_array(observed.map(field => {
    FixedArray::from_array([field.name, field.value, field.occurrences.to_string()])
  })))
}

///|
#export_name("clientCredentialHttpTextOriginalMatches")
pub fn client_credential_http_text_original_matches(
  projection : FixedArray[String], use_cid : String, grant_cid : String, use_id : String,
  observed_verb : String, expected_verb : String, observed_target : String, expected_target : String,
  observed_bytes : Double, expected_bytes : Double, observed_body : String, expected_body : String,
) -> Bool {
  @credential_io.credential_http_text_original_matches(
    projection, use_cid, grant_cid, use_id,
    observed_verb, expected_verb, observed_target, expected_target,
    observed_bytes, expected_bytes, observed_body, expected_body,
  )
}

///|
#external
type JsInstalledSourceResponse

///|
struct JsInstalledSourceResponses {
  managed_originals : Array[JsInstalledSourceResponse]?
  mut last : JsInstalledSourceResponse
  mut count : Double
}

///|
extern "js" fn absent_installed_source_response() -> JsInstalledSourceResponse =
  "() => undefined"

///|
#export_name("clientInstalledSourceResponsesNew")
pub fn client_installed_source_responses_new(
  managed : Bool,
) -> JsInstalledSourceResponses {
  {
    managed_originals: if managed { Some([]) } else { None },
    last: absent_installed_source_response(),
    count: 0.0,
  }
}

///|
/// Keep the refused original available to the same Reader's cleanup.
#export_name("clientInstalledSourceResponsesRetain")
pub fn client_installed_source_responses_retain(
  responses : JsInstalledSourceResponses,
  response : JsInstalledSourceResponse,
  max_responses : Double,
) -> Bool {
  // The standard driver only receives another original after acknowledging
  // the preceding page or retry. Keep the latest original for refusal
  // reporting. Managed readers can still borrow earlier originals.
  if responses.managed_originals is Some(originals) {
    originals.push(response)
  }
  responses.last = response
  responses.count += 1.0
  responses.count <= max_responses
}

///|
/// The serial page reader calls this after the latest original's charge is
/// settled and its page no longer borrows the body. Older borrows can remain.
#export_name("clientInstalledSourceResponsesRelease")
pub fn client_installed_source_responses_release(
  responses : JsInstalledSourceResponses,
) -> Unit {
  if responses.managed_originals is Some(originals) &&
    originals.last() is Some(last) &&
    physical_equal(last, responses.last) {
    let absent = absent_installed_source_response()
    // On JS the backing array can keep a slot after pop.
    originals[originals.length() - 1] = absent
    ignore(originals.pop())
    responses.last = absent
  }
}

///|
#export_name("clientInstalledSourceResponsesLast")
pub fn client_installed_source_responses_last(
  responses : JsInstalledSourceResponses,
) -> JsInstalledSourceResponse {
  responses.last
}

///|
#export_name("clientInstalledSourceResponsesClear")
pub fn client_installed_source_responses_clear(
  responses : JsInstalledSourceResponses,
) -> Unit {
  if responses.managed_originals is Some(originals) {
    originals.clear()
  }
  responses.last = absent_installed_source_response()
  responses.count = 0.0
}

///|
#external
pub type NodeCredentialHttpOutcome

///|
extern "js" fn node_credential_http_outcome(
  outcome : String,
  redirected : Bool,
) -> NodeCredentialHttpOutcome = "(outcome, redirected) => ({outcome, redirected})"

///|
#export_name("clientCredentialHttpOutcome")
pub fn client_credential_http_outcome(
  http_method : String,
  reached_transport : Bool,
  has_response : Bool,
  status : Int32,
) -> Result[NodeCredentialHttpOutcome, String] {
  guard @credential_io.credential_method(http_method) is Some(verb) else {
    return Err("UnsupportedRemoteCredentialOperation")
  }
  let evidence : @credential_io.CredentialHttpEvidence = if has_response {
    Received(status)
  } else if reached_transport {
    PossiblySent
  } else {
    DefinitelyNotSent
  }
  // Adapt to the existing Node Journal's outcome vocabulary. It does not
  // persist a separate status or distinguish unsent from confirmed failure.
  let outcome = match @credential_io.classify_credential_http_outcome(verb, evidence) {
    Succeeded(_) => "succeeded"
    Unsent | Failed(_) => "failed"
    Unknown(_) => "unknown"
  }
  Ok(node_credential_http_outcome(
    outcome,
    has_response && @credential_io.credential_http_is_redirect(status),
  ))
}
// NODE_CREDENTIAL_HTTP_END

///|
#export_name("strategyRemoteCredentialGrantPrepare")
pub fn strategy_remote_credential_grant_prepare(
  issuer_authority : String,
  principal : String,
  namespace_id : String,
  environment : String,
  site_key : String,
  site_generation : Int,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  operation : String,
  run_invocation_cid : String,
  task_attempt : Int,
  dispatch_request_cid : String,
  expires_unix_ms : Int64,
  max_uses : Int,
) -> @credential.RemoteCredentialGrant raise NodeHostFailure {
  match
    @credential.prepare_grant(
      issuer_authority, principal, namespace_id, environment, site_key, site_generation,
      runtime_bundle_cid, connector_registration, connector_revision, resource_origin,
      operation, run_invocation_cid, task_attempt, dispatch_request_cid, expires_unix_ms,
      max_uses,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialGrantIdentity")
pub fn strategy_remote_credential_grant_identity(
  grant : @credential.RemoteCredentialGrant,
) -> String {
  @credential.credential_grant_cid(grant)
}

///|
#export_name("strategyRemoteCredentialGrantJson")
pub fn strategy_remote_credential_grant_json(
  grant : @credential.RemoteCredentialGrant,
) -> String raise NodeHostFailure {
  match @credential.credential_grant_json(grant) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialGrantAdmitJson")
pub fn strategy_remote_credential_grant_admit_json(
  body : String,
  claimed_grant_cid : String,
) -> @credential.RemoteCredentialGrant raise NodeHostFailure {
  match @credential.admit_grant_json(body, claimed_grant_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|

pub fn strategy_remote_credential_grant_projection(
  grant : @credential.RemoteCredentialGrant,
) -> Array[String] {
  @credential.credential_grant_projection(grant)
}

///|
#export_name("strategyRemoteCredentialSignaturePreimage")
pub fn strategy_remote_credential_signature_preimage(
  grant : @credential.RemoteCredentialGrant,
) -> Bytes raise NodeHostFailure {
  match @credential.credential_grant_signature_preimage(grant) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialSignatureEnvelopePrepare")
pub fn strategy_remote_credential_signature_envelope_prepare(
  grant : @credential.RemoteCredentialGrant,
  key_id : String,
  signature : String,
) -> @credential.RemoteCredentialSignatureEnvelope raise NodeHostFailure {
  match
    @credential.prepare_credential_signature_envelope(grant, key_id, signature) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialSignatureEnvelopeAdmit")
pub fn strategy_remote_credential_signature_envelope_admit(
  version : String,
  key_id : String,
  grant_cid : String,
  body : String,
  signature : String,
) -> @credential.RemoteCredentialSignatureEnvelope raise NodeHostFailure {
  match
    @credential.admit_credential_signature_envelope(
      version, key_id, grant_cid, body, signature,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialSignatureEnvelopeProjection")
pub fn strategy_remote_credential_signature_envelope_projection(
  envelope : @credential.RemoteCredentialSignatureEnvelope,
) -> FixedArray[String] {
  @credential.credential_signature_envelope_projection(envelope)
}

///|
#export_name("strategyRemoteCredentialSignatureEnvelopeGrant")
pub fn strategy_remote_credential_signature_envelope_grant(
  envelope : @credential.RemoteCredentialSignatureEnvelope,
) -> @credential.RemoteCredentialGrant {
  @credential.credential_signature_envelope_grant(envelope)
}

///|
#export_name("strategyRemoteCredentialUsePrepare")
pub fn strategy_remote_credential_use_prepare(
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  trusted_now_ms : Int64,
  used_count : Int,
  revoked : Bool,
  principal : String,
  namespace_id : String,
  environment : String,
  site_key : String,
  site_generation : Int,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  operation : String,
  run_invocation_cid : String,
  task_attempt : Int,
  dispatch_request_cid : String,
) -> @credential.RemoteCredentialUse raise NodeHostFailure {
  match
    @credential.prepare_credential_use(
      grant, use_id, trusted_now_ms, used_count, revoked, principal, namespace_id,
      environment, site_key, site_generation, runtime_bundle_cid, connector_registration,
      connector_revision, resource_origin, operation, run_invocation_cid, task_attempt,
      dispatch_request_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialUseIdentity")
pub fn strategy_remote_credential_use_identity(
  credential_use : @credential.RemoteCredentialUse,
) -> String {
  @credential.credential_use_cid(credential_use)
}

///|
#export_name("strategyRemoteCredentialUseJson")
pub fn strategy_remote_credential_use_json(
  credential_use : @credential.RemoteCredentialUse,
) -> String raise NodeHostFailure {
  match @credential.credential_use_json(credential_use) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("strategyRemoteCredentialUseAuthorize")
pub fn strategy_remote_credential_use_authorize(
  credential_use : @credential.RemoteCredentialUse,
  trusted_now_ms : Int64,
  revoked : Bool,
  principal : String,
  namespace_id : String,
  environment : String,
  site_key : String,
  site_generation : Int,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  operation : String,
  run_invocation_cid : String,
  task_attempt : Int,
  dispatch_request_cid : String,
) -> Unit raise NodeHostFailure {
  match
    @credential.authorize_credential_use(
      credential_use, trusted_now_ms, revoked, principal, namespace_id, environment,
      site_key, site_generation, runtime_bundle_cid, connector_registration, connector_revision,
      resource_origin, operation, run_invocation_cid, task_attempt, dispatch_request_cid,
    ) {
    Ok(_) => ()
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|

pub fn strategy_remote_credential_use_projection(
  credential_use : @credential.RemoteCredentialUse,
) -> Array[String] {
  @credential.credential_use_projection(credential_use)
}

///|
#export_name("strategyRemoteBundleManifestPrepare")
pub fn strategy_remote_bundle_manifest_prepare(
  issuer_authority : String,
  bundle_name : String,
  revision : String,
  target_triple : String,
  component_cid : String,
  component_bytes : Int64,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> @bundle.RemoteBundleManifest raise NodeHostFailure {
  match
    @bundle.prepare_bundle_manifest(
      issuer_authority, bundle_name, revision, target_triple, component_cid, component_bytes,
      connector_registration, connector_revision, strategy_revision,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleComponentPrepare")
pub fn strategy_remote_bundle_component_prepare(
  role : String,
  cid : String,
  bytes : Int64,
) -> @bundle.RemoteBundleComponent {
  @bundle.prepare_bundle_component(role, cid, bytes)
}

///|
#export_name("strategyRemoteBundleManifestPrepareComponents")
pub fn strategy_remote_bundle_manifest_prepare_components(
  issuer_authority : String,
  bundle_name : String,
  revision : String,
  target_triple : String,
  components : FixedArray[@bundle.RemoteBundleComponent],
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> @bundle.RemoteBundleManifest raise NodeHostFailure {
  match
    @bundle.prepare_bundle_manifest_components_view(
      issuer_authority, bundle_name, revision, target_triple, components.exact_view(), connector_registration,
      connector_revision, strategy_revision,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleManifestComponentCount")
pub fn strategy_remote_bundle_manifest_component_count(
  manifest : @bundle.RemoteBundleManifest,
) -> Int {
  @bundle.bundle_manifest_component_count(manifest)
}

///|
#export_name("strategyRemoteBundleManifestComponentsProjection")
pub fn strategy_remote_bundle_manifest_components_projection(
  manifest : @bundle.RemoteBundleManifest,
) -> FixedArray[FixedArray[String]] {
  @bundle.bundle_manifest_components_projection_fixed(manifest)
}

///|
#export_name("strategyRemoteBundleManifestComponent")
pub fn strategy_remote_bundle_manifest_component(
  manifest : @bundle.RemoteBundleManifest,
  role : String,
) -> @bundle.RemoteBundleComponent? {
  @bundle.bundle_manifest_component(manifest, role)
}

///|
#export_name("strategyRemoteBundleComponentProjection")
pub fn strategy_remote_bundle_component_projection(
  component : @bundle.RemoteBundleComponent,
) -> FixedArray[String] {
  @bundle.bundle_component_projection_fixed(component)
}

///|
#export_name("strategyRemoteBundleManifestIdentity")
pub fn strategy_remote_bundle_manifest_identity(
  manifest : @bundle.RemoteBundleManifest,
) -> String {
  @bundle.bundle_manifest_identity(manifest)
}

///|
#export_name("strategyRemoteBundleManifestJson")
pub fn strategy_remote_bundle_manifest_json(
  manifest : @bundle.RemoteBundleManifest,
) -> String raise NodeHostFailure {
  match @bundle.bundle_manifest_json(manifest) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleManifestAdmitJson")
pub fn strategy_remote_bundle_manifest_admit_json(
  body : String,
  claimed_runtime_bundle_cid : String,
) -> @bundle.RemoteBundleManifest raise NodeHostFailure {
  match @bundle.admit_bundle_manifest_json(body, claimed_runtime_bundle_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleManifestProjection")
pub fn strategy_remote_bundle_manifest_projection(
  manifest : @bundle.RemoteBundleManifest,
) -> FixedArray[String] {
  @bundle.bundle_manifest_projection_fixed(manifest)
}

///|
#export_name("strategyRemoteBundleSignaturePreimage")
pub fn strategy_remote_bundle_signature_preimage(
  manifest : @bundle.RemoteBundleManifest,
) -> Bytes raise NodeHostFailure {
  match @bundle.bundle_signature_preimage(manifest) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleSignatureEnvelopePrepare")
pub fn strategy_remote_bundle_signature_envelope_prepare(
  manifest : @bundle.RemoteBundleManifest,
  key_id : String,
  signature : String,
) -> @bundle.RemoteBundleSignatureEnvelope raise NodeHostFailure {
  match @bundle.prepare_bundle_signature_envelope(manifest, key_id, signature) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleSignatureEnvelopeAdmit")
pub fn strategy_remote_bundle_signature_envelope_admit(
  version : String,
  key_id : String,
  runtime_bundle_cid : String,
  body : String,
  signature : String,
) -> @bundle.RemoteBundleSignatureEnvelope raise NodeHostFailure {
  match
    @bundle.admit_bundle_signature_envelope(
      version, key_id, runtime_bundle_cid, body, signature,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleSignatureEnvelopeProjection")
pub fn strategy_remote_bundle_signature_envelope_projection(
  envelope : @bundle.RemoteBundleSignatureEnvelope,
) -> FixedArray[String] {
  @bundle.bundle_signature_envelope_projection(envelope)
}

///|
#export_name("strategyRemoteBundleSignatureEnvelopeManifest")
pub fn strategy_remote_bundle_signature_envelope_manifest(
  envelope : @bundle.RemoteBundleSignatureEnvelope,
) -> @bundle.RemoteBundleManifest {
  @bundle.bundle_signature_envelope_manifest(envelope)
}

///|
#export_name("strategyRemoteBundleOpen")
pub fn strategy_remote_bundle_open(
  manifest : @bundle.RemoteBundleManifest,
) -> @bundle.RemoteBundleRecord {
  @bundle.open_bundle_record(manifest)
}

///|
#export_name("strategyRemoteBundleActivationPrepare")
pub fn strategy_remote_bundle_activation_prepare(
  current : @bundle.RemoteBundleRecord?,
  target : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleActivation raise NodeHostFailure {
  match @bundle.prepare_bundle_activation(current, target) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleActivationTransitionCount")
pub fn strategy_remote_bundle_activation_transition_count(
  activation : @bundle.RemoteBundleActivation,
) -> Int {
  @bundle.bundle_activation_transition_count(activation)
}

///|
#export_name("strategyRemoteBundleActivationTransitionAt")
pub fn strategy_remote_bundle_activation_transition_at(
  activation : @bundle.RemoteBundleActivation,
  index : Int,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.bundle_activation_transition_at(activation, index) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleActivationCommit")
pub fn strategy_remote_bundle_activation_commit(
  activation : @bundle.RemoteBundleActivation,
  durable : Bool,
) -> @bundle.RemoteBundleRecord raise NodeHostFailure {
  match @bundle.commit_bundle_activation(activation, durable) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleActivatePrepare")
pub fn strategy_remote_bundle_activate_prepare(
  record : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_bundle_activate(record) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleDrainPrepare")
pub fn strategy_remote_bundle_drain_prepare(
  record : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_bundle_drain(record) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteActiveBundleDrainPrepare")
pub fn strategy_remote_active_bundle_drain_prepare(
  active_bundle_cid : String?,
  record : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_active_bundle_drain(active_bundle_cid, record) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleRetainPrepare")
pub fn strategy_remote_bundle_retain_prepare(
  record : @bundle.RemoteBundleRecord,
  max_owners : Int,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_bundle_retain(record, max_owners) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteActiveBundleRetainPrepare")
pub fn strategy_remote_active_bundle_retain_prepare(
  active_bundle_cid : String?,
  record : @bundle.RemoteBundleRecord,
  max_owners : Int,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match
    @bundle.prepare_active_bundle_retain(active_bundle_cid, record, max_owners) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleReleasePrepare")
pub fn strategy_remote_bundle_release_prepare(
  record : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_bundle_release(record) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleReclaimPrepare")
pub fn strategy_remote_bundle_reclaim_prepare(
  record : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_bundle_reclaim(record) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteInactiveBundleReclaimPrepare")
pub fn strategy_remote_inactive_bundle_reclaim_prepare(
  active_bundle_cid : String?,
  record : @bundle.RemoteBundleRecord,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match @bundle.prepare_inactive_bundle_reclaim(active_bundle_cid, record) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleTransitionProjection")
pub fn strategy_remote_bundle_transition_projection(
  transition : @bundle.RemoteBundleTransition,
) -> (FixedArray[String], FixedArray[String]) {
  @bundle.bundle_transition_projection_fixed(transition)
}

///|
#export_name("strategyRemoteBundleTransitionKey")
pub fn strategy_remote_bundle_transition_key(
  transition : @bundle.RemoteBundleTransition,
) -> String {
  @bundle.bundle_transition_key(transition)
}

///|
#export_name("strategyRemoteBundleTransitionCommit")
pub fn strategy_remote_bundle_transition_commit(
  transition : @bundle.RemoteBundleTransition,
  durable : Bool,
) -> @bundle.RemoteBundleRecord raise NodeHostFailure {
  match @bundle.commit_bundle_transition(transition, durable) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleRecordProjection")
pub fn strategy_remote_bundle_record_projection(
  record : @bundle.RemoteBundleRecord,
) -> FixedArray[String] {
  @bundle.bundle_record_projection_fixed(record)
}

///|
#export_name("strategyRemoteBundleRecordRestore")
pub fn strategy_remote_bundle_record_restore(
  manifest : @bundle.RemoteBundleManifest,
  revision : Int,
  phase : Int,
  owners : Int,
) -> @bundle.RemoteBundleRecord raise NodeHostFailure {
  match @bundle.restore_bundle_record(manifest, revision, phase, owners) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

// BUNDLE_RETENTION_OWNER_EXPORTS_BEGIN

///|
#export_name("strategyRemoteBundleDistributionPrepare")
pub fn strategy_remote_bundle_distribution_prepare(
  runtime_bundle_cids : FixedArray[String],
) -> @bundle.RemoteBundleDistribution raise NodeHostFailure {
  match @bundle.prepare_bundle_distribution_view(runtime_bundle_cids.exact_view()) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleDistributionIdentity")
pub fn strategy_remote_bundle_distribution_identity(
  value : @bundle.RemoteBundleDistribution,
) -> String {
  @bundle.bundle_distribution_identity(value)
}

///|
#export_name("strategyRemoteBundleDistributionJson")
pub fn strategy_remote_bundle_distribution_json(
  value : @bundle.RemoteBundleDistribution,
) -> String raise NodeHostFailure {
  match @bundle.bundle_distribution_json(value) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleDistributionProjection")
pub fn strategy_remote_bundle_distribution_projection(
  value : @bundle.RemoteBundleDistribution,
) -> FixedArray[String] {
  @bundle.bundle_distribution_projection_fixed(value)
}

///|
#export_name("strategyRemoteBundleDistributionContains")
pub fn strategy_remote_bundle_distribution_contains(
  value : @bundle.RemoteBundleDistribution,
  runtime_bundle_cid : String,
) -> Bool {
  @bundle.bundle_distribution_contains(value, runtime_bundle_cid)
}

///|
#export_name("strategyRemoteBundleDistributionAdmitJson")
pub fn strategy_remote_bundle_distribution_admit_json(
  body : String,
  claimed_distribution_cid : String,
) -> @bundle.RemoteBundleDistribution raise NodeHostFailure {
  match @bundle.admit_bundle_distribution_json(body, claimed_distribution_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldScopePrepare")
pub fn strategy_remote_bundle_hold_scope_prepare(
  distribution : @bundle.RemoteBundleDistribution,
  coordinator_authority : String,
  workspace_id : String,
  authority_scope_cid : String,
  environment : String,
  set_revision_cid : String,
  runtime_bundle_cid : String,
  site_key : String,
  site_generation : Int,
  attempt_id : String,
) -> @bundle.RemoteBundleHoldScope raise NodeHostFailure {
  match
    @bundle.prepare_bundle_hold_scope(
      distribution, coordinator_authority, workspace_id, authority_scope_cid, environment,
      set_revision_cid, runtime_bundle_cid, site_key, site_generation, attempt_id,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldScopeIdentity")
pub fn strategy_remote_bundle_hold_scope_identity(
  value : @bundle.RemoteBundleHoldScope,
) -> String {
  @bundle.bundle_hold_scope_identity(value)
}

///|
#export_name("strategyRemoteBundleHoldScopeJson")
pub fn strategy_remote_bundle_hold_scope_json(
  value : @bundle.RemoteBundleHoldScope,
) -> String raise NodeHostFailure {
  match @bundle.bundle_hold_scope_json(value) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldScopeProjection")
pub fn strategy_remote_bundle_hold_scope_projection(
  value : @bundle.RemoteBundleHoldScope,
) -> FixedArray[String] {
  @bundle.bundle_hold_scope_projection_fixed(value)
}

///|
#export_name("strategyRemoteBundleHoldScopeAdmitJson")
pub fn strategy_remote_bundle_hold_scope_admit_json(
  distribution : @bundle.RemoteBundleDistribution,
  body : String,
  claimed_scope_cid : String,
) -> @bundle.RemoteBundleHoldScope raise NodeHostFailure {
  match
    @bundle.admit_bundle_hold_scope_json(distribution, body, claimed_scope_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldBindingFromScope")
pub fn strategy_remote_bundle_hold_binding_from_scope(
  scope : @bundle.RemoteBundleHoldScope,
  catalog_incarnation : String,
  initial_revision : Int,
) -> @bundle.RemoteBundleHoldBinding raise NodeHostFailure {
  match
    @bundle.prepare_bundle_hold_binding_from_scope(
      scope, catalog_incarnation, initial_revision,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldBindingMatchesScope")
pub fn strategy_remote_bundle_hold_binding_matches_scope(
  binding : @bundle.RemoteBundleHoldBinding,
  scope : @bundle.RemoteBundleHoldScope,
) -> Bool {
  @bundle.bundle_hold_binding_matches_scope(binding, scope)
}

///|
#export_name("strategyRemoteBundleHoldBindingScope")
pub fn strategy_remote_bundle_hold_binding_scope(
  binding : @bundle.RemoteBundleHoldBinding,
) -> @bundle.RemoteBundleHoldScope raise NodeHostFailure {
  match @bundle.bundle_hold_binding_scope(binding) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCatalogIncarnationValid")
pub fn strategy_remote_bundle_catalog_incarnation_valid(value : String) -> Bool {
  @bundle.valid_bundle_catalog_incarnation(value)
}

///|
#export_name("strategyRemoteBundleHoldBindingPrepare")
pub fn strategy_remote_bundle_hold_binding_prepare(
  distribution : @bundle.RemoteBundleDistribution,
  catalog_incarnation : String,
  coordinator_authority : String,
  workspace_id : String,
  authority_scope_cid : String,
  environment : String,
  set_revision_cid : String,
  runtime_bundle_cid : String,
  site_key : String,
  site_generation : Int,
  initial_revision : Int,
  attempt_id : String,
) -> @bundle.RemoteBundleHoldBinding raise NodeHostFailure {
  match
    @bundle.prepare_bundle_hold_binding(
      distribution, catalog_incarnation, coordinator_authority, workspace_id, authority_scope_cid,
      environment, set_revision_cid, runtime_bundle_cid, site_key, site_generation,
      initial_revision, attempt_id,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldBindingIdentity")
pub fn strategy_remote_bundle_hold_binding_identity(
  value : @bundle.RemoteBundleHoldBinding,
) -> String {
  @bundle.bundle_hold_binding_identity(value)
}

///|
#export_name("strategyRemoteBundleHoldBindingJson")
pub fn strategy_remote_bundle_hold_binding_json(
  value : @bundle.RemoteBundleHoldBinding,
) -> String raise NodeHostFailure {
  match @bundle.bundle_hold_binding_json(value) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldBindingProjection")
pub fn strategy_remote_bundle_hold_binding_projection(
  value : @bundle.RemoteBundleHoldBinding,
) -> FixedArray[String] {
  @bundle.bundle_hold_binding_projection_fixed(value)
}

///|
#export_name("strategyRemoteBundleHoldBindingAdmitJson")
pub fn strategy_remote_bundle_hold_binding_admit_json(
  distribution : @bundle.RemoteBundleDistribution,
  body : String,
  claimed_binding_cid : String,
) -> @bundle.RemoteBundleHoldBinding raise NodeHostFailure {
  match
    @bundle.admit_bundle_hold_binding_json(
      distribution, body, claimed_binding_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldObserve")
pub fn strategy_remote_bundle_hold_observe(
  catalog_incarnation : String,
  record : @bundle.RemoteBundleRecord?,
  binding : @bundle.RemoteBundleHoldBinding,
  exact_live_hold : Bool,
) -> @bundle.RemoteBundleHoldObservation {
  @bundle.observe_bundle_hold(
    catalog_incarnation, record, binding, exact_live_hold,
  )
}

///|
#export_name("strategyRemoteBundleHoldObservationProjection")
pub fn strategy_remote_bundle_hold_observation_projection(
  value : @bundle.RemoteBundleHoldObservation,
) -> String {
  @bundle.bundle_hold_observation_projection(value)
}

///|
#export_name("strategyRemoteBundleHoldRetainPrepare")
pub fn strategy_remote_bundle_hold_retain_prepare(
  catalog_incarnation : String,
  active_bundle_cid : String?,
  record : @bundle.RemoteBundleRecord,
  binding : @bundle.RemoteBundleHoldBinding,
  max_owners : Int,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match
    @bundle.prepare_bundle_hold_retain(
      catalog_incarnation, active_bundle_cid, record, binding, max_owners,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleHoldFencePrepare")
pub fn strategy_remote_bundle_hold_fence_prepare(
  catalog_incarnation : String,
  record : @bundle.RemoteBundleRecord,
  binding : @bundle.RemoteBundleHoldBinding,
  exact_live_hold : Bool,
) -> @bundle.RemoteBundleTransition raise NodeHostFailure {
  match
    @bundle.prepare_bundle_hold_fence(
      catalog_incarnation, record, binding, exact_live_hold,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyContextQueryPrepare")
pub fn strategy_remote_bundle_custody_context_query_prepare(
  distribution : @bundle.RemoteBundleDistribution,
  scope : @bundle.RemoteBundleHoldScope,
) -> @bundle.RemoteBundleCustodyRequest raise NodeHostFailure {
  match @bundle.prepare_bundle_custody_context_query(distribution, scope) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyRequestPrepare")
pub fn strategy_remote_bundle_custody_request_prepare(
  distribution : @bundle.RemoteBundleDistribution,
  binding : @bundle.RemoteBundleHoldBinding,
  operation : String,
) -> @bundle.RemoteBundleCustodyRequest raise NodeHostFailure {
  match
    @bundle.prepare_bundle_custody_request(distribution, binding, operation) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyRequestIdentity")
pub fn strategy_remote_bundle_custody_request_identity(
  value : @bundle.RemoteBundleCustodyRequest,
) -> String {
  @bundle.bundle_custody_request_identity(value)
}

///|
#export_name("strategyRemoteBundleCustodyRequestJson")
pub fn strategy_remote_bundle_custody_request_json(
  value : @bundle.RemoteBundleCustodyRequest,
) -> String raise NodeHostFailure {
  match @bundle.bundle_custody_request_json(value) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyRequestOperation")
pub fn strategy_remote_bundle_custody_request_operation(
  value : @bundle.RemoteBundleCustodyRequest,
) -> String {
  @bundle.bundle_custody_request_operation(value)
}

///|
#export_name("strategyRemoteBundleCustodyRequestDistribution")
pub fn strategy_remote_bundle_custody_request_distribution(
  value : @bundle.RemoteBundleCustodyRequest,
) -> @bundle.RemoteBundleDistribution {
  @bundle.bundle_custody_request_distribution(value)
}

///|
#export_name("strategyRemoteBundleCustodyRequestScope")
pub fn strategy_remote_bundle_custody_request_scope(
  value : @bundle.RemoteBundleCustodyRequest,
) -> @bundle.RemoteBundleHoldScope {
  @bundle.bundle_custody_request_scope(value)
}

///|
#export_name("strategyRemoteBundleCustodyRequestBinding")
pub fn strategy_remote_bundle_custody_request_binding(
  value : @bundle.RemoteBundleCustodyRequest,
) -> @bundle.RemoteBundleHoldBinding? {
  @bundle.bundle_custody_request_binding(value)
}

///|
#export_name("strategyRemoteBundleCustodyRequestAdmitJson")
pub fn strategy_remote_bundle_custody_request_admit_json(
  body : String,
  claimed_request_cid : String,
) -> @bundle.RemoteBundleCustodyRequest raise NodeHostFailure {
  match @bundle.admit_bundle_custody_request_json(body, claimed_request_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyContextResponsePrepare")
pub fn strategy_remote_bundle_custody_context_response_prepare(
  request : @bundle.RemoteBundleCustodyRequest,
  binding : @bundle.RemoteBundleHoldBinding,
) -> @bundle.RemoteBundleCustodyResponse raise NodeHostFailure {
  match @bundle.prepare_bundle_custody_context_response(request, binding) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyResponsePrepare")
pub fn strategy_remote_bundle_custody_response_prepare(
  request : @bundle.RemoteBundleCustodyRequest,
  observation : @bundle.RemoteBundleHoldObservation,
  catalog_incarnation : String?,
  record_revision : Int?,
) -> @bundle.RemoteBundleCustodyResponse raise NodeHostFailure {
  match
    @bundle.prepare_bundle_custody_response(
      request, observation, catalog_incarnation, record_revision,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyResponseFieldsPrepare")
pub fn strategy_remote_bundle_custody_response_fields_prepare(
  request : @bundle.RemoteBundleCustodyRequest,
  observation : String,
  catalog_present : Bool,
  catalog_incarnation : String,
  revision_present : Bool,
  record_revision : Int,
) -> @bundle.RemoteBundleCustodyResponse raise NodeHostFailure {
  let catalog = if catalog_present { Some(catalog_incarnation) } else { None }
  let revision = if revision_present { Some(record_revision) } else { None }
  match
    @bundle.prepare_bundle_custody_response_fields(
      request, observation, catalog, revision,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyResponseIdentity")
pub fn strategy_remote_bundle_custody_response_identity(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String {
  @bundle.bundle_custody_response_identity(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseJson")
pub fn strategy_remote_bundle_custody_response_json(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String raise NodeHostFailure {
  match @bundle.bundle_custody_response_json(value) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}

///|
#export_name("strategyRemoteBundleCustodyResponseKind")
pub fn strategy_remote_bundle_custody_response_kind(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String {
  @bundle.bundle_custody_response_kind(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseBinding")
pub fn strategy_remote_bundle_custody_response_binding(
  value : @bundle.RemoteBundleCustodyResponse,
) -> @bundle.RemoteBundleHoldBinding {
  @bundle.bundle_custody_response_binding(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseObservation")
pub fn strategy_remote_bundle_custody_response_observation(
  value : @bundle.RemoteBundleCustodyResponse,
) -> @bundle.RemoteBundleHoldObservation? {
  @bundle.bundle_custody_response_observation(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseObservationText")
pub fn strategy_remote_bundle_custody_response_observation_text(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String {
  @bundle.bundle_custody_response_observation_text(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseCatalogIncarnation")
pub fn strategy_remote_bundle_custody_response_catalog_incarnation(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String? {
  @bundle.bundle_custody_response_catalog_incarnation(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseCatalogIncarnationText")
pub fn strategy_remote_bundle_custody_response_catalog_incarnation_text(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String {
  @bundle.bundle_custody_response_catalog_incarnation_text(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseRecordRevision")
pub fn strategy_remote_bundle_custody_response_record_revision(
  value : @bundle.RemoteBundleCustodyResponse,
) -> Int? {
  @bundle.bundle_custody_response_record_revision(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseRecordRevisionText")
pub fn strategy_remote_bundle_custody_response_record_revision_text(
  value : @bundle.RemoteBundleCustodyResponse,
) -> String {
  @bundle.bundle_custody_response_record_revision_text(value)
}

///|
#export_name("strategyRemoteBundleCustodyResponseAdmitJson")
pub fn strategy_remote_bundle_custody_response_admit_json(
  request : @bundle.RemoteBundleCustodyRequest,
  body : String,
  claimed_response_cid : String,
) -> @bundle.RemoteBundleCustodyResponse raise NodeHostFailure {
  match
    @bundle.admit_bundle_custody_response_json(
      request, body, claimed_response_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteBundle(issue)
  }
}
// BUNDLE_RETENTION_OWNER_EXPORTS_END

///|
/// Portable physical-manifest admission. The string projection keeps the JS
/// adapter independent from MoonBit object layout while retaining MoonBit as
/// the only product authority for canonical identity and aggregate limits.

pub fn physical_manifest_admit(
  version : String,
  schema_contract_cid : String,
  view_contract_cid : String,
  codec_contract_cid : String,
  row_count : Int,
  chunk_cids : Array[String],
  chunk_byte_lengths : Array[Int64],
  chunk_row_counts : Array[Int],
  max_chunks : Int,
  max_manifest_bytes : Int,
  max_referenced_bytes : Int64,
) -> Array[String] {
  match
    @manifest.admit(
      version, schema_contract_cid, view_contract_cid, codec_contract_cid, row_count,
      chunk_cids, chunk_byte_lengths, chunk_row_counts, max_chunks, max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => ["ok", ..@manifest.projection(value)]
    Err(InvalidManifest) => ["error", "invalid"]
    Err(ManifestLimit) => ["error", "limit"]
    Err(CountOverflow) => ["error", "overflow"]
    Err(RowCountMismatch) => ["error", "row-count"]
  }
}

///|
/// Portable schema and view contract admission for one physical output.

pub fn physical_representation_contracts(
  fields_frame : String,
  storage_order : Array[Int],
  max_contract_bytes : Int,
) -> Array[String] {
  match
    @manifest.admit_contracts(fields_frame, storage_order, max_contract_bytes) {
    Ok(value) => ["ok", ..@manifest.contract_projection(value)]
    Err(InvalidManifest) => ["error", "invalid"]
    Err(ManifestLimit) => ["error", "limit"]
    Err(CountOverflow) => ["error", "overflow"]
    Err(RowCountMismatch) => ["error", "row-count"]
  }
}

///|
/// Admit one route-independent Remote Transfer request. Physical movement is
/// performed by an environment adapter; this bridge owns only portable
/// identity and lifecycle decisions.

pub fn strategy_remote_transfer_prepare(
  coordinator_authority : String,
  transfer_attempt_id : String,
  route : Int,
  source_site : String,
  source_site_generation : Int,
  destination_site : String,
  destination_site_generation : Int,
  source_material_generation : String,
  manifest_version : String,
  schema_contract_cid : String,
  view_contract_cid : String,
  codec_contract_cid : String,
  row_count : Int,
  chunk_cids : Array[String],
  chunk_byte_lengths : Array[Int64],
  chunk_row_counts : Array[Int],
  max_chunks : Int,
  max_manifest_bytes : Int,
  max_referenced_bytes : Int64,
  capacity_bytes : Int64,
  expires_at_ms : Int64,
  source_grant_cid : String,
  destination_grant_cid : String,
  route_capability_cid : String,
) -> @transfer.RemoteTransferRequest raise NodeHostFailure {
  let selected_route = match route {
    0 => @transfer.DirectStream
    1 => @transfer.TransferStore
    _ => raise InvalidCommand
  }
  let physical = match
    @manifest.admit(
      manifest_version, schema_contract_cid, view_contract_cid, codec_contract_cid,
      row_count, chunk_cids, chunk_byte_lengths, chunk_row_counts, max_chunks, max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise PhysicalManifest(issue)
  }
  match
    @transfer.prepare_request(
      coordinator_authority, transfer_attempt_id, selected_route, source_site, source_site_generation,
      destination_site, destination_site_generation, source_material_generation,
      physical, capacity_bytes, expires_at_ms, source_grant_cid, destination_grant_cid,
      route_capability_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferIdentity")
pub fn strategy_remote_transfer_identity(
  request : @transfer.RemoteTransferRequest,
) -> String {
  @transfer.request_cid(request)
}

///|
#export_name("strategyRemoteTransferJson")
pub fn strategy_remote_transfer_json(
  request : @transfer.RemoteTransferRequest,
) -> String raise NodeHostFailure {
  match @transfer.request_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferManifestJson")
pub fn strategy_remote_transfer_manifest_json(
  request : @transfer.RemoteTransferRequest,
) -> String raise NodeHostFailure {
  match @transfer.request_manifest_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferAdmitJson")
pub fn strategy_remote_transfer_admit_json(
  body : String,
  manifest_body : String,
  claimed_request_cid : String,
  claimed_manifest_cid : String,
  max_chunks : Int,
  max_manifest_bytes : Int,
  max_referenced_bytes : Int64,
) -> @transfer.RemoteTransferRequest raise NodeHostFailure {
  match
    @transfer.admit_request_json(
      body, manifest_body, claimed_request_cid, claimed_manifest_cid, max_chunks,
      max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferAdmissionEnvelopeJson")
pub fn strategy_remote_transfer_admission_envelope_json(
  request : @transfer.RemoteTransferRequest,
) -> String raise NodeHostFailure {
  match @transfer.transfer_admission_envelope_json(request) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferAdmissionEnvelopeAdmitJson")
pub fn strategy_remote_transfer_admission_envelope_admit_json(
  body : String,
  claimed_request_cid : String,
  claimed_manifest_cid : String,
  max_chunks : Int,
  max_manifest_bytes : Int,
  max_referenced_bytes : Int64,
) -> @transfer.RemoteTransferRequest raise NodeHostFailure {
  match
    @transfer.admit_transfer_admission_envelope_json(
      body, claimed_request_cid, claimed_manifest_cid, max_chunks, max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferReplyJson")
pub fn strategy_remote_transfer_reply_json(
  record : @transfer.RemoteTransferRecord,
) -> String raise NodeHostFailure {
  match @transfer.remote_transfer_reply_json(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferReplyAdmitJson")
pub fn strategy_remote_transfer_reply_admit_json(
  body : String,
  request : @transfer.RemoteTransferRequest,
) -> @transfer.RemoteTransferRecord raise NodeHostFailure {
  match @transfer.admit_remote_transfer_reply_json(body, request) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
fn strategy_remote_transfer_store_upload_reply_kind(
  kind : Int,
) -> @transfer.RemoteTransferStoreUploadReplyKind raise NodeHostFailure {
  match kind {
    0 => @transfer.StoreUploadAdmissionReply
    1 => @transfer.StoreUploadChunkReply
    2 => @transfer.StoreUploadCommitReply
    _ => raise InvalidCommand
  }
}

///|
#export_name("strategyRemoteTransferStoreUploadReplyJson")
pub fn strategy_remote_transfer_store_upload_reply_json(
  request : @transfer.RemoteTransferRequest,
  kind : Int,
  next_chunk : Int,
  is_sealed : Bool,
) -> String raise NodeHostFailure {
  match
    @transfer.remote_transfer_store_upload_reply_json(
      request,
      strategy_remote_transfer_store_upload_reply_kind(kind),
      next_chunk,
      is_sealed,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUploadReplyAdmitJson")
pub fn strategy_remote_transfer_store_upload_reply_admit_json(
  body : String,
  request : @transfer.RemoteTransferRequest,
  kind : Int,
) -> @transfer.RemoteTransferStoreUploadReply raise NodeHostFailure {
  match
    @transfer.admit_remote_transfer_store_upload_reply_json(
      body,
      request,
      strategy_remote_transfer_store_upload_reply_kind(kind),
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_store_upload_reply_projection(
  reply : @transfer.RemoteTransferStoreUploadReply,
) -> Array[String] {
  @transfer.remote_transfer_store_upload_reply_projection(reply)
}

///|
fn strategy_remote_transfer_store_use_reply_kind(
  kind : Int,
) -> @transfer.RemoteTransferStoreUseReplyKind raise NodeHostFailure {
  match kind {
    0 => @transfer.StoreUseAdmissionReply
    1 => @transfer.StoreUseCompletionReply
    _ => raise InvalidCommand
  }
}

///|
#export_name("strategyRemoteTransferStoreUseReplyJson")
pub fn strategy_remote_transfer_store_use_reply_json(
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  kind : Int,
  is_complete : Bool,
) -> String raise NodeHostFailure {
  match
    @transfer.remote_transfer_store_use_reply_json(
      request,
      use_id,
      strategy_remote_transfer_store_use_reply_kind(kind),
      is_complete,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseReplyAdmitJson")
pub fn strategy_remote_transfer_store_use_reply_admit_json(
  body : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  kind : Int,
) -> @transfer.RemoteTransferStoreUseReply raise NodeHostFailure {
  match
    @transfer.admit_remote_transfer_store_use_reply_json(
      body,
      request,
      use_id,
      strategy_remote_transfer_store_use_reply_kind(kind),
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_store_use_reply_projection(
  reply : @transfer.RemoteTransferStoreUseReply,
) -> Array[String] {
  @transfer.remote_transfer_store_use_reply_projection(reply)
}

///|
#export_name("strategyRemoteTransferStoreUseCancellationReplyJson")
pub fn strategy_remote_transfer_store_use_cancellation_reply_json(
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> String raise NodeHostFailure {
  match
    @transfer.remote_transfer_store_use_cancellation_reply_json(request, use_id) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseCancellationReplyAdmitJson")
pub fn strategy_remote_transfer_store_use_cancellation_reply_admit_json(
  body : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> @transfer.RemoteTransferStoreUseCancellationReply raise NodeHostFailure {
  match
    @transfer.admit_remote_transfer_store_use_cancellation_reply_json(
      body, request, use_id,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_store_use_cancellation_reply_projection(
  reply : @transfer.RemoteTransferStoreUseCancellationReply,
) -> Array[String] {
  @transfer.remote_transfer_store_use_cancellation_reply_projection(reply)
}

///|
#export_name("strategyRemoteTransferDestinationReceiptPrepare")
pub fn strategy_remote_transfer_destination_receipt_prepare(
  request : @transfer.RemoteTransferRequest,
  destination_material_generation : String,
) -> @transfer.RemoteTransferDestinationReceipt raise NodeHostFailure {
  match
    @transfer.prepare_destination_receipt(
      request, destination_material_generation,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferDestinationReceiptJson")
pub fn strategy_remote_transfer_destination_receipt_json(
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> String raise NodeHostFailure {
  match @transfer.destination_receipt_json(receipt) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferDestinationReceiptIdentity")
pub fn strategy_remote_transfer_destination_receipt_identity(
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> String {
  @transfer.destination_receipt_cid(receipt)
}

///|
#export_name("strategyRemoteTransferDestinationReceiptAdmitJson")
pub fn strategy_remote_transfer_destination_receipt_admit_json(
  body : String,
  request : @transfer.RemoteTransferRequest,
  claimed_receipt_cid : String,
) -> @transfer.RemoteTransferDestinationReceipt raise NodeHostFailure {
  match
    @transfer.admit_destination_receipt_json(body, request, claimed_receipt_cid) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_destination_receipt_projection(
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Array[String] {
  @transfer.destination_receipt_projection(receipt)
}

///|
#export_name("strategyRemoteTransferStoreUsePrepare")
pub fn strategy_remote_transfer_store_use_prepare(
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> @transfer.RemoteTransferStoreUse raise NodeHostFailure {
  match @transfer.prepare_store_use(request, use_id) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseIdentity")
pub fn strategy_remote_transfer_store_use_identity(
  store_use : @transfer.RemoteTransferStoreUse,
) -> String {
  @transfer.store_use_cid(store_use)
}

///|

pub fn strategy_remote_transfer_store_use_projection(
  store_use : @transfer.RemoteTransferStoreUse,
) -> Array[String] {
  @transfer.store_use_projection(store_use)
}

///|
#export_name("strategyRemoteTransferStoreUseOpen")
pub fn strategy_remote_transfer_store_use_open(
  store_use : @transfer.RemoteTransferStoreUse,
) -> @transfer.RemoteTransferStoreUseRecord {
  @transfer.open_store_use(store_use)
}

///|
#export_name("strategyRemoteTransferStoreUseStartPrepare")
pub fn strategy_remote_transfer_store_use_start_prepare(
  record : @transfer.RemoteTransferStoreUseRecord,
) -> @transfer.RemoteTransferStoreUseTransition raise NodeHostFailure {
  match @transfer.prepare_store_use_start(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseProgressPrepare")
pub fn strategy_remote_transfer_store_use_progress_prepare(
  record : @transfer.RemoteTransferStoreUseRecord,
  confirmed_chunks : Int,
  confirmed_bytes : Int64,
) -> @transfer.RemoteTransferStoreUseTransition raise NodeHostFailure {
  match
    @transfer.prepare_store_use_progress(
      record, confirmed_chunks, confirmed_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseCompletePrepare")
pub fn strategy_remote_transfer_store_use_complete_prepare(
  record : @transfer.RemoteTransferStoreUseRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> @transfer.RemoteTransferStoreUseTransition raise NodeHostFailure {
  match @transfer.prepare_store_use_complete(record, receipt) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseFailurePrepare")
pub fn strategy_remote_transfer_store_use_failure_prepare(
  record : @transfer.RemoteTransferStoreUseRecord,
  reader_stopped : Bool,
) -> @transfer.RemoteTransferStoreUseTransition raise NodeHostFailure {
  match @transfer.prepare_store_use_failure(record, reader_stopped) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseUnknownPrepare")
pub fn strategy_remote_transfer_store_use_unknown_prepare(
  record : @transfer.RemoteTransferStoreUseRecord,
) -> @transfer.RemoteTransferStoreUseTransition raise NodeHostFailure {
  match @transfer.prepare_store_use_unknown(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseCleanupPrepare")
pub fn strategy_remote_transfer_store_use_cleanup_prepare(
  record : @transfer.RemoteTransferStoreUseRecord,
) -> @transfer.RemoteTransferStoreUseTransition raise NodeHostFailure {
  match @transfer.prepare_store_use_cleanup(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferStoreUseTransitionProjection")
pub fn strategy_remote_transfer_store_use_transition_projection(
  transition : @transfer.RemoteTransferStoreUseTransition,
) -> (FixedArray[String], FixedArray[String]) {
  @transfer.store_use_transition_projection_fixed(transition)
}

///|

pub fn strategy_remote_transfer_store_use_transition_journal_key(
  transition : @transfer.RemoteTransferStoreUseTransition,
) -> Array[String] {
  @transfer.store_use_transition_journal_key(transition)
}

///|
#export_name("strategyRemoteTransferStoreUseTransitionCommit")
pub fn strategy_remote_transfer_store_use_transition_commit(
  transition : @transfer.RemoteTransferStoreUseTransition,
  durable : Bool,
) -> @transfer.RemoteTransferStoreUseRecord raise NodeHostFailure {
  match @transfer.commit_store_use_transition(transition, durable) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_store_use_record_projection(
  record : @transfer.RemoteTransferStoreUseRecord,
) -> Array[String] {
  @transfer.store_use_record_projection(record)
}

///|
#export_name("strategyRemoteTransferStoreUseRecordRestore")
pub fn strategy_remote_transfer_store_use_record_restore(
  store_use : @transfer.RemoteTransferStoreUse,
  revision : Int,
  state : Int,
  cleanup : Int,
  confirmed_chunks : Int,
  confirmed_bytes : Int64,
  reader_stopped : Bool,
  destination_receipt_cid : String,
) -> @transfer.RemoteTransferStoreUseRecord raise NodeHostFailure {
  match
    @transfer.restore_store_use_record(
      store_use, revision, state, cleanup, confirmed_chunks, confirmed_bytes, reader_stopped,
      destination_receipt_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_projection(
  request : @transfer.RemoteTransferRequest,
) -> Array[String] {
  @transfer.request_projection(request)
}

///|

pub fn strategy_remote_transfer_journal_key(
  request : @transfer.RemoteTransferRequest,
) -> Array[String] {
  @transfer.request_journal_key(request)
}

///|

pub fn strategy_remote_transfer_chunk_cids(
  request : @transfer.RemoteTransferRequest,
) -> Array[String] {
  @transfer.request_chunk_cids(request)
}

///|

pub fn strategy_remote_transfer_chunk_byte_lengths(
  request : @transfer.RemoteTransferRequest,
) -> Array[Int64] {
  @transfer.request_chunk_byte_lengths(request)
}

///|

pub fn strategy_remote_transfer_chunk_row_counts(
  request : @transfer.RemoteTransferRequest,
) -> Array[Int] {
  @transfer.request_chunk_row_counts(request)
}

///|
#export_name("strategyRemoteTransferActiveAt")
pub fn strategy_remote_transfer_active_at(
  request : @transfer.RemoteTransferRequest,
  trusted_now_ms : Int64,
) -> Bool {
  @transfer.request_active_at(request, trusted_now_ms)
}

///|
#export_name("strategyRemoteTransferOpen")
pub fn strategy_remote_transfer_open(
  request : @transfer.RemoteTransferRequest,
) -> @transfer.RemoteTransferRecord {
  @transfer.open_record(request)
}

///|
#export_name("strategyRemoteTransferStartPrepare")
pub fn strategy_remote_transfer_start_prepare(
  record : @transfer.RemoteTransferRecord,
) -> @transfer.RemoteTransferTransition raise NodeHostFailure {
  match @transfer.prepare_start(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferSourceSettledPrepare")
pub fn strategy_remote_transfer_source_settled_prepare(
  record : @transfer.RemoteTransferRecord,
  integrity_verified : Bool,
  store_object_sealed : Bool,
) -> @transfer.RemoteTransferTransition raise NodeHostFailure {
  match
    @transfer.prepare_source_settled(
      record, integrity_verified, store_object_sealed,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferDestinationCommitPrepare")
pub fn strategy_remote_transfer_destination_commit_prepare(
  record : @transfer.RemoteTransferRecord,
) -> @transfer.RemoteTransferTransition raise NodeHostFailure {
  match @transfer.prepare_destination_commit(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferFailurePrepare")
pub fn strategy_remote_transfer_failure_prepare(
  record : @transfer.RemoteTransferRecord,
  cancelled : Bool,
  source_access_stopped : Bool,
) -> @transfer.RemoteTransferTransition raise NodeHostFailure {
  match @transfer.prepare_failure(record, cancelled, source_access_stopped) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferUnknownPrepare")
pub fn strategy_remote_transfer_unknown_prepare(
  record : @transfer.RemoteTransferRecord,
) -> @transfer.RemoteTransferTransition raise NodeHostFailure {
  match @transfer.prepare_unknown(record) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferCleanupPrepare")
pub fn strategy_remote_transfer_cleanup_prepare(
  record : @transfer.RemoteTransferRecord,
  source_access_stopped : Bool,
  destination_temporary_reclaimed : Bool,
  object_use_released : Bool,
) -> @transfer.RemoteTransferTransition raise NodeHostFailure {
  match
    @transfer.prepare_cleanup(
      record, source_access_stopped, destination_temporary_reclaimed, object_use_released,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
#export_name("strategyRemoteTransferTransitionProjection")
pub fn strategy_remote_transfer_transition_projection(
  transition : @transfer.RemoteTransferTransition,
) -> (FixedArray[Int], FixedArray[Int]) {
  @transfer.transition_projection_fixed(transition)
}

///|

pub fn strategy_remote_transfer_transition_journal_key(
  transition : @transfer.RemoteTransferTransition,
) -> Array[String] {
  @transfer.transition_journal_key(transition)
}

///|
#export_name("strategyRemoteTransferTransitionCommit")
pub fn strategy_remote_transfer_transition_commit(
  transition : @transfer.RemoteTransferTransition,
  durable : Bool,
) -> @transfer.RemoteTransferRecord raise NodeHostFailure {
  match @transfer.commit_transition(transition, durable) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|

pub fn strategy_remote_transfer_record_projection(
  record : @transfer.RemoteTransferRecord,
) -> Array[Int] {
  @transfer.record_projection(record)
}

///|
#export_name("strategyRemoteTransferRecordRequestIdentity")
pub fn strategy_remote_transfer_record_request_identity(
  record : @transfer.RemoteTransferRecord,
) -> String {
  @transfer.record_request_identity(record)
}

///|
#export_name("strategyRemoteTransferRecordIsDestinationCommitted")
pub fn strategy_remote_transfer_record_is_destination_committed(
  record : @transfer.RemoteTransferRecord,
) -> Bool {
  @transfer.record_is_destination_committed(record)
}

///|
#export_name("strategyRemoteTransferDirectCleanupConfirmed")
pub fn strategy_remote_transfer_direct_cleanup_confirmed(
  record : @transfer.RemoteTransferRecord,
) -> Bool {
  @transfer.direct_transfer_cleanup_confirmed(record)
}

///|
#export_name("strategyRemoteTransferDirectProgress")
pub fn strategy_remote_transfer_direct_progress(
  record : @transfer.RemoteTransferRecord,
) -> Int {
  match @transfer.direct_transfer_progress(record) {
    @transfer.DirectTransferStart => 0
    @transfer.DirectTransferCopying => 1
    @transfer.DirectTransferSourceSettled => 2
    @transfer.DirectTransferCommitted => 3
    @transfer.DirectTransferReconciliationRequired => 4
  }
}

///|
#export_name("strategyRemoteTransferDirectCancelDecision")
pub fn strategy_remote_transfer_direct_cancel_decision(
  record : @transfer.RemoteTransferRecord,
) -> Int {
  match @transfer.direct_cancel_decision(record) {
    @transfer.DirectCancelPreCommit => 0
    @transfer.DirectCancelAlreadyCommitted => 1
    @transfer.DirectCancelTerminal => 2
    @transfer.DirectCancelReconciliationRequired => 3
  }
}

///|
#export_name("strategyRemoteTransferRecordRevision")
pub fn strategy_remote_transfer_record_revision(
  record : @transfer.RemoteTransferRecord,
) -> Int {
  @transfer.record_revision(record)
}

///|

pub fn strategy_remote_transfer_record_restore(
  request : @transfer.RemoteTransferRequest,
  state : Array[Int],
) -> @transfer.RemoteTransferRecord raise NodeHostFailure {
  match @transfer.restore_record(request, state) {
    Ok(value) => value
    Err(issue) => raise RemoteTransfer(issue)
  }
}

///|
/// The Host fixes the logical request independently of physical Runs.
#export_name("strategyEffectLogicalRequestScope")
pub fn strategy_effect_logical_request_scope(
  authority_scope_cid : String,
  caller_request_id : String,
  max_caller_bytes : Int,
) -> @effect.LogicalRequestScope raise NodeHostFailure {
  match
    @effect.prepare_logical_request_scope(
      authority_scope_cid, caller_request_id, max_caller_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectIdentity(issue)
  }
}

///|
#export_name("strategyEffectLogicalRequestScopeCid")
pub fn strategy_effect_logical_request_scope_cid(
  scope : @effect.LogicalRequestScope,
) -> String {
  @effect.logical_request_scope_cid(scope)
}

///|
#export_name("strategyEffectDispatchKey")
pub fn strategy_effect_dispatch_key(
  scope : @effect.LogicalRequestScope,
  effect_preview_cid : String,
  row_or_item_key_wire : String,
  max_key_bytes : Int,
  max_key_nodes : Int,
  max_key_depth : Int,
) -> @effect.EffectDispatchKey raise NodeHostFailure {
  match
    @effect.prepare_effect_dispatch_key(
      scope, effect_preview_cid, row_or_item_key_wire, max_key_bytes, max_key_nodes,
      max_key_depth,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectIdentity(issue)
  }
}

///|
#export_name("strategyEffectDispatchKeyCorrelationWire")
pub fn strategy_effect_dispatch_key_correlation_wire(
  key : @effect.EffectDispatchKey,
) -> String {
  @effect.effect_dispatch_key_correlation_wire(key)
}

///|
#export_name("strategyEffectDispatchKeyCid")
pub fn strategy_effect_dispatch_key_cid(
  key : @effect.EffectDispatchKey,
) -> String {
  @effect.effect_dispatch_key_cid(key)
}

///|
/// Reconstruct the opaque key inventory from an admitted private Preview.
/// This is not a write permit; current apply authority remains separate.

pub fn strategy_effect_recovered_preview_keys(
  preview : @publication.EffectPreviewIdentity,
  scope : @effect.LogicalRequestScope,
  max_members : Int,
  max_rows : Int,
  max_work : Int,
  max_key_bytes : Int,
  max_key_nodes : Int,
  max_key_depth : Int,
) -> Array[Array[@effect.EffectDispatchKey]] raise NodeHostFailure {
  match
    @effect.recover_effect_preview_apply_keys(
      preview, scope, max_members, max_rows, max_work, max_key_bytes, max_key_nodes,
      max_key_depth,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectPreviewRecoveryKeys(issue)
  }
}

///|
#export_name("strategyEffectBatchRowsShareMember")
pub fn strategy_effect_batch_rows_share_member(
  first_locator : @effect.LogicalItemLocator,
  first_key : @effect.EffectDispatchKey,
  next_locator : @effect.LogicalItemLocator,
  next_key : @effect.EffectDispatchKey,
) -> Bool {
  @effect.effect_batch_rows_share_member(
    first_locator, first_key, next_locator, next_key,
  )
}

///|
#export_name("strategyEffectLogicalItemLocator")
pub fn strategy_effect_logical_item_locator(
  scope : @effect.LogicalRequestScope,
  program_id : String,
  node_id : String,
  effect_id : String,
  item_correlation_wire : String,
  max_name_bytes : Int,
  max_item_bytes : Int,
  max_item_nodes : Int,
  max_item_depth : Int,
) -> @effect.LogicalItemLocator raise NodeHostFailure {
  match
    @effect.prepare_logical_item_locator(
      scope, program_id, node_id, effect_id, item_correlation_wire, max_name_bytes,
      max_item_bytes, max_item_nodes, max_item_depth,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectIdentity(issue)
  }
}

///|
#export_name("strategyEffectLogicalItemLocatorCid")
pub fn strategy_effect_logical_item_locator_cid(
  locator : @effect.LogicalItemLocator,
) -> String {
  @effect.logical_item_locator_cid(locator)
}

///|
#export_name("strategyEffectApplyKey")
pub fn strategy_effect_apply_key(
  scope : @effect.LogicalRequestScope,
  effect_preview_cid : String,
  effect_id : String,
  effect_member_preview_cid : String,
  max_effect_bytes : Int,
) -> @effect.EffectApplyKey raise NodeHostFailure {
  match
    @effect.prepare_effect_apply_key(
      scope, effect_preview_cid, effect_id, effect_member_preview_cid, max_effect_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectIdentity(issue)
  }
}

///|
#export_name("strategyEffectApplyKeyCid")
pub fn strategy_effect_apply_key_cid(key : @effect.EffectApplyKey) -> String {
  @effect.effect_apply_key_cid(key)
}

///|
#export_name("strategyEffectRowRecoveryAction")
pub fn strategy_effect_row_recovery_action(
  expected_locator : @effect.LogicalItemLocator,
  intent_fingerprint_cid : String,
  expected_key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  stored_locator_cid : String,
  stored_fingerprint_cid : String,
  stored_key_cid : String,
  stored_request_cid : String,
  stored_state : Int,
  active_owner : Bool,
) -> Int {
  @effect.effect_row_recovery_action_from_store(
    expected_locator, intent_fingerprint_cid, expected_key, canonical_request_cid,
    stored_locator_cid, stored_fingerprint_cid, stored_key_cid, stored_request_cid,
    stored_state, active_owner,
  )
}

///|
#export_name("strategyEffectRowRecoveryActionFromEntry")
pub fn strategy_effect_row_recovery_action_from_entry(
  expected_locator : @effect.LogicalItemLocator,
  intent_fingerprint_cid : String,
  expected_key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  stored : @effect.EffectLedgerEntry?,
  active_owner : Bool,
) -> Int {
  @effect.effect_row_recovery_action_from_entry(
    expected_locator, intent_fingerprint_cid, expected_key, canonical_request_cid,
    stored, active_owner,
  )
}

///|

pub fn strategy_effect_set_frontier(
  effect_ids : Array[String],
  policies : Array[Int],
  row_states : Array[Array[Int]],
  max_members : Int,
  max_rows : Int,
  max_work : Int,
) -> @effect.EffectSetFrontier raise NodeHostFailure {
  match
    @effect.effect_set_frontier_from_codes(
      effect_ids, policies, row_states, max_members, max_rows, max_work,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectSetProgress(issue)
  }
}

///|

pub fn strategy_effect_set_frontier_from_ledger(
  preview : @publication.EffectPreviewIdentity,
  scopes : Array[Array[@effect.LogicalRequestScope]],
  locators : Array[Array[@effect.LogicalItemLocator]],
  keys : Array[Array[@effect.EffectDispatchKey]],
  expected_bases : Array[Array[@effect.EffectLedgerBasis]],
  heads : Array[Array[@effect.EffectLedgerEntry?]],
  active_owners : Array[Array[Bool]],
  max_members : Int,
  max_rows : Int,
  max_work : Int,
) -> @effect.EffectSetFrontier raise NodeHostFailure {
  match
    @effect.effect_set_frontier_from_preview_ledger_entries(
      preview, scopes, locators, keys, expected_bases, heads, active_owners, max_members,
      max_rows, max_work,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectSetProgress(issue)
  }
}

///|

pub fn strategy_effect_set_footprint_conflicts_check(
  effect_ids : Array[String],
  kinds : Array[Int],
  namespaces : Array[String],
  boundary_cids : Array[String],
  scheme_cids : Array[String],
  resource_kinds : Array[String],
  target_cids : Array[Array[String]],
  max_members : Int,
  max_targets : Int,
  max_work : Int,
) -> Bool raise NodeHostFailure {
  match
    @effect.check_effect_set_footprint_conflicts_from_codes(
      effect_ids, kinds, namespaces, boundary_cids, scheme_cids, resource_kinds,
      target_cids, max_members, max_targets, max_work,
    ) {
    Ok(_) => true
    Err(issue) => raise EffectFootprint(issue)
  }
}

///|

pub fn strategy_effect_preview_footprint_conflicts_check(
  preview_wire : String,
  declared_effect_ids : Array[String],
  declared_failure_policies : Array[Int],
  declared_effect_identity_cids : Array[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  max_members : Int,
  max_targets : Int,
  max_work : Int,
) -> Bool raise NodeHostFailure {
  match
    @effect.check_effect_preview_footprint_conflicts(
      preview_wire, declared_effect_ids, declared_failure_policies, declared_effect_identity_cids,
      max_wire_bytes, max_nodes, max_depth, max_members, max_targets, max_work,
    ) {
    Ok(_) => true
    Err(issue) => raise EffectPreviewFootprint(issue)
  }
}

///|
#export_name("strategyEffectPreviewIdentities")
pub fn strategy_effect_preview_identities(
  preview_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> FixedArray[String] raise NodeHostFailure {
  match
    @publication.derive_effect_preview_identities(
      preview_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok((preview_cid, member_cids)) =>
      FixedArray::makei(member_cids.length() + 1, index => {
        if index == 0 { preview_cid } else { member_cids[index - 1] }
      })
    Err(issue) => raise EffectPreviewIdentity(@effect.Preview(issue))
  }
}

///|

pub fn strategy_effect_preview_row_identities(
  preview_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Array[Array[String]] raise NodeHostFailure {
  match
    @publication.derive_effect_preview_row_identities(
      preview_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(rows) => rows
    Err(issue) => raise EffectPreviewIdentity(@effect.Preview(issue))
  }
}

///|

pub fn strategy_effect_preview_apply_identity_admit(
  preview_wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  scope : @effect.LogicalRequestScope,
  expected_keys : Array[Array[@effect.EffectDispatchKey]],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise NodeHostFailure {
  match
    @effect.admit_effect_preview_apply_identity(
      preview_wire, expected_run_identity_cid, expected_authoring_context_cid, scope,
      expected_keys, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(identity) => @publication.effect_preview_semantic_identity(identity)
    Err(issue) => raise EffectPreviewIdentity(issue)
  }
}

///|
#export_name("strategyEffectPreviewPrivateHoldingCid")
pub fn strategy_effect_preview_private_holding_cid(
  preview : @publication.EffectPreviewIdentity,
  store_authority_cid : String,
) -> String raise NodeHostFailure {
  match
    @publication.effect_preview_private_holding_cid(
      preview, store_authority_cid,
    ) {
    Some(cid) => cid
    None => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectComputationCaptureHoldingCid")
pub fn strategy_effect_computation_capture_holding_cid(
  run_definition : @publication.PublicationContract,
  store_authority_cid : String,
) -> String raise NodeHostFailure {
  match
    @publication.effect_computation_capture_holding_cid(
      run_definition, store_authority_cid,
    ) {
    Some(cid) => cid
    None => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectComputationRecordHoldingCid")
pub fn strategy_effect_computation_record_holding_cid(
  run_definition : @publication.PublicationContract,
  store_authority_cid : String,
) -> String raise NodeHostFailure {
  match
    @publication.effect_computation_record_holding_cid(
      run_definition, store_authority_cid,
    ) {
    Some(cid) => cid
    None => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectPreviewSemanticCid")
pub fn strategy_effect_preview_semantic_cid(
  preview : @publication.EffectPreviewIdentity,
) -> String {
  @publication.effect_preview_semantic_identity(preview)
}

///|

pub fn strategy_effect_preview_apply_identity(
  preview_wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  scope : @effect.LogicalRequestScope,
  expected_keys : Array[Array[@effect.EffectDispatchKey]],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.EffectPreviewIdentity raise NodeHostFailure {
  match
    @effect.admit_effect_preview_apply_identity(
      preview_wire, expected_run_identity_cid, expected_authoring_context_cid, scope,
      expected_keys, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(identity) => identity
    Err(issue) => raise EffectPreviewIdentity(issue)
  }
}

///|
/// The Site supplies currently authorized target observations. This checks
/// every Preview guard but does not create a whole-set apply permit.

pub fn strategy_effect_preview_target_guards_check(
  preview : @publication.EffectPreviewIdentity,
  row_preview_cids : Array[String],
  version_cids : Array[String],
  max_rows : Int,
  max_work : Int,
) -> Bool raise NodeHostFailure {
  if max_rows < 0 ||
    row_preview_cids.length() != version_cids.length() ||
    row_preview_cids.length() > max_rows {
    raise InvalidCommand
  }
  let observations : Array[@effect.EffectTargetVersionObservation] = []
  for index in 0..<row_preview_cids.length() {
    observations.push({
      row_preview_cid: row_preview_cids[index],
      version_cid: version_cids[index],
    })
  }
  match
    @effect.check_effect_preview_target_guards(
      preview, observations, max_rows, max_work,
    ) {
    Ok(_) => true
    Err(issue) => raise EffectPreviewTargetGuard(issue)
  }
}

///|

pub fn strategy_effect_collection_batch_admit(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  first_row : Int,
  effect_kind : String,
  scope : @effect.LogicalRequestScope,
  row_cids : Array[String],
  locators : Array[@effect.LogicalItemLocator],
  keys : Array[@effect.EffectDispatchKey],
  max_rows : Int,
  max_work : Int,
) -> Bool raise NodeHostFailure {
  match
    @effect.admit_effect_collection_batch(
      preview, member_index, first_row, effect_kind, scope, row_cids, locators, keys,
      max_rows, max_work,
    ) {
    Ok(_) => true
    Err(issue) => raise EffectCollectionBatch(issue)
  }
}

///|
#export_name("strategyEffectMemberRowAdmit")
pub fn strategy_effect_member_row_admit(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  effect_kind : String,
  scope : @effect.LogicalRequestScope,
  row_cid : String,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
) -> Bool raise NodeHostFailure {
  match
    @effect.admit_effect_single_row(
      preview, member_index, row_index, effect_kind, scope, row_cid, locator, key,
    ) {
    Ok(_) => true
    Err(issue) => raise EffectCollectionBatch(issue)
  }
}

///|
#export_name("strategyEffectPreviewMemberKind")
pub fn strategy_effect_preview_member_kind(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
) -> String? {
  @publication.effect_preview_member_kind(preview, member_index)
}

///|
#export_name("strategyEffectPreviewOrderedRowCid")
pub fn strategy_effect_preview_ordered_row_cid(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
) -> String? {
  @publication.effect_preview_ordered_row_identity(
    preview, member_index, row_index,
  )
}

///|
/// Rebuild read-only locator bindings from the admitted Preview. This does
/// not recover an apply permit or authorize another physical send.

pub fn strategy_effect_recovery_bindings(
  preview : @publication.EffectPreviewIdentity,
  scope : @effect.LogicalRequestScope,
  program_id : String,
  node_id : String,
  max_rows : Int,
  max_work : Int,
) -> Array[Array[@effect.EffectRecoveryBinding]] raise NodeHostFailure {
  match
    @effect.prepare_effect_recovery_bindings(
      preview, scope, program_id, node_id, max_rows, max_work,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectRecoveryBindingLocatorCid")
pub fn strategy_effect_recovery_binding_locator_cid(
  binding : @effect.EffectRecoveryBinding,
) -> String {
  @effect.effect_recovery_binding_locator_cid(binding)
}

///|

pub fn strategy_effect_recover_claims_from_heads(
  bindings : Array[Array[@effect.EffectRecoveryBinding]],
  heads : Array[Array[@effect.EffectLedgerEntry?]],
  max_rows : Int,
) -> Array[Array[@effect.EffectRecoveredClaim]] raise NodeHostFailure {
  match @effect.recover_effect_claims_from_heads(bindings, heads, max_rows) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectRecoveredClaimScope")
pub fn strategy_effect_recovered_claim_scope(
  claim : @effect.EffectRecoveredClaim,
) -> @effect.LogicalRequestScope {
  @effect.effect_recovered_claim_scope(claim)
}

///|
#export_name("strategyEffectRecoveredClaimLocator")
pub fn strategy_effect_recovered_claim_locator(
  claim : @effect.EffectRecoveredClaim,
) -> @effect.LogicalItemLocator {
  @effect.effect_recovered_claim_locator(claim)
}

///|
#export_name("strategyEffectRecoveredClaimKey")
pub fn strategy_effect_recovered_claim_key(
  claim : @effect.EffectRecoveredClaim,
) -> @effect.EffectDispatchKey {
  @effect.effect_recovered_claim_key(claim)
}

///|
#export_name("strategyEffectRecoveredClaimBasis")
pub fn strategy_effect_recovered_claim_basis(
  claim : @effect.EffectRecoveredClaim,
) -> @effect.EffectLedgerBasis {
  @effect.effect_recovered_claim_basis(claim)
}

///|
#export_name("strategyEffectRecoveredClaimIntentFingerprintCid")
pub fn strategy_effect_recovered_claim_intent_fingerprint_cid(
  claim : @effect.EffectRecoveredClaim,
) -> String {
  @effect.effect_recovered_claim_intent_fingerprint_cid(claim)
}

///|
#export_name("strategyEffectRecoveredClaimCanonicalRequestCid")
pub fn strategy_effect_recovered_claim_canonical_request_cid(
  claim : @effect.EffectRecoveredClaim,
) -> String {
  @effect.effect_recovered_claim_canonical_request_cid(claim)
}

///|
#export_name("strategyIssueEffectRowOutcomeReceipt")
pub fn strategy_issue_effect_row_outcome_receipt(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  dispatch_entry_cid : String,
  credential_use_cid : String,
  response_bytes : Bytes,
  http_status_code : Int,
  outcome_wire : String,
  max_response_bytes : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_effect_row_outcome_receipt(
      preview, member_index, row_index, dispatch_entry_cid, credential_use_cid, response_bytes,
      http_status_code, outcome_wire, max_response_bytes, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_admit_effect_saved_response_evidence(
  dispatch_entry_cids : Array[String],
  credential_use_cid : String,
  response_bytes : Bytes,
  http_status_code : Int,
  max_response_bytes : Int,
) -> @publication.EffectSavedResponseEvidence raise NodeHostFailure {
  match
    @publication.admit_effect_saved_response_evidence(
      dispatch_entry_cids, credential_use_cid, response_bytes, http_status_code,
      max_response_bytes,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyIssueEffectRowOutcomeReceiptFromResponse")
pub fn strategy_issue_effect_row_outcome_receipt_from_response(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  dispatch_entry_cid : String,
  response : @publication.EffectSavedResponseEvidence,
  outcome_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.issue_effect_row_outcome_receipt_from_response(
      preview, member_index, row_index, dispatch_entry_cid, response, outcome_wire,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyAdmitEffectRowOutcomeReceipt")
pub fn strategy_admit_effect_row_outcome_receipt(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  dispatch_entry_cid : String,
  credential_use_cid : String,
  response_bytes : Bytes,
  http_status_code : Int,
  receipt_wire : String,
  max_response_bytes : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.admit_effect_row_outcome_receipt(
      preview, member_index, row_index, dispatch_entry_cid, credential_use_cid, response_bytes,
      http_status_code, receipt_wire, max_response_bytes, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyAdmitEffectRowOutcomeReceiptFromResponse")
pub fn strategy_admit_effect_row_outcome_receipt_from_response(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  dispatch_entry_cid : String,
  response : @publication.EffectSavedResponseEvidence,
  receipt_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  match
    @publication.admit_effect_row_outcome_receipt_from_response(
      preview, member_index, row_index, dispatch_entry_cid, response, receipt_wire,
      max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectRowOutcomeReceiptTerminalState")
pub fn strategy_effect_row_outcome_receipt_terminal_state(
  receipt : @publication.PublicationContract,
) -> String? {
  @publication.effect_row_outcome_receipt_terminal_state(receipt)
}

///|

pub fn strategy_issue_effect_row_receipt_terminal_entry(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  scope : @effect.LogicalRequestScope,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  current : @effect.EffectLedgerEntry,
  history : Array[@effect.EffectLedgerEntry],
  dispatch_entry_cid : String,
  credential_use_cid : String,
  response_bytes : Bytes,
  http_status_code : Int,
  receipt_wire : String,
  max_response_bytes : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  match
    @effect.issue_effect_row_receipt_terminal_entry(
      preview, member_index, row_index, scope, locator, key, canonical_request_cid,
      current, history, dispatch_entry_cid, credential_use_cid, response_bytes, http_status_code,
      receipt_wire, max_response_bytes, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_issue_effect_row_receipt_terminal_entry_from_response(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  row_index : Int,
  scope : @effect.LogicalRequestScope,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
  current : @effect.EffectLedgerEntry,
  history : Array[@effect.EffectLedgerEntry],
  dispatch_entry_cid : String,
  response : @publication.EffectSavedResponseEvidence,
  receipt_wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  match
    @effect.issue_effect_row_receipt_terminal_entry_from_response(
      preview, member_index, row_index, scope, locator, key, canonical_request_cid,
      current, history, dispatch_entry_cid, response, receipt_wire, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_check_effect_member_receipt_row_partition_evidence(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  scopes : Array[@effect.LogicalRequestScope],
  locators : Array[@effect.LogicalItemLocator],
  keys : Array[@effect.EffectDispatchKey],
  bases : Array[@effect.EffectLedgerBasis],
  heads : Array[@effect.EffectLedgerEntry?],
  active_owners : Array[Bool],
  terminal_receipt_wires : Array[String?],
  member_receipt_wire : String,
  max_rows : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool raise NodeHostFailure {
  let terminal_receipts : Array[@publication.PublicationContract?] = []
  for wire in terminal_receipt_wires {
    match wire {
      None => terminal_receipts.push(None)
      Some(value) =>
        match
          @publication.admit_publication_contract(
            "effect_row_outcome_receipt", value, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(receipt) => terminal_receipts.push(Some(receipt))
          Err(_) => raise InvalidCommand
        }
    }
  }
  match
    @effect.check_effect_member_receipt_row_partition_evidence(
      preview, member_index, scopes, locators, keys, bases, heads, active_owners,
      terminal_receipts, member_receipt_wire, max_rows, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(_) => true
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_issue_effect_member_receipt_from_row_partition(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  scopes : Array[@effect.LogicalRequestScope],
  locators : Array[@effect.LogicalItemLocator],
  keys : Array[@effect.EffectDispatchKey],
  bases : Array[@effect.EffectLedgerBasis],
  heads : Array[@effect.EffectLedgerEntry?],
  active_owners : Array[Bool],
  terminal_receipt_wires : Array[String?],
  max_rows : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  let terminal_receipts : Array[@publication.PublicationContract?] = []
  for wire in terminal_receipt_wires {
    match wire {
      None => terminal_receipts.push(None)
      Some(value) =>
        match
          @publication.admit_publication_contract(
            "effect_row_outcome_receipt", value, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(receipt) => terminal_receipts.push(Some(receipt))
          Err(_) => raise InvalidCommand
        }
    }
  }
  match
    @effect.issue_effect_member_receipt_from_row_partition(
      preview, member_index, scopes, locators, keys, bases, heads, active_owners,
      terminal_receipts, max_rows, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

// Funded member codecs retain the original row-admission limits above. Only
// the aggregate receipt uses its independently quoted closed grammar limits.

///|

pub fn strategy_check_effect_member_receipt_row_partition_evidence_funded(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  scopes : Array[@effect.LogicalRequestScope],
  locators : Array[@effect.LogicalItemLocator],
  keys : Array[@effect.EffectDispatchKey],
  bases : Array[@effect.EffectLedgerBasis],
  heads : Array[@effect.EffectLedgerEntry?],
  active_owners : Array[Bool],
  terminal_receipt_wires : Array[String?],
  member_receipt_wire : String,
  max_rows : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  member_wire_bytes : Int,
  member_nodes : Int,
  member_depth : Int,
) -> Bool raise NodeHostFailure {
  let terminal_receipts : Array[@publication.PublicationContract?] = []
  for wire in terminal_receipt_wires {
    match wire {
      None => terminal_receipts.push(None)
      Some(value) =>
        match
          @publication.admit_publication_contract(
            "effect_row_outcome_receipt", value, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(receipt) => terminal_receipts.push(Some(receipt))
          Err(_) => raise InvalidCommand
        }
    }
  }
  match
    @effect.check_effect_member_receipt_row_partition_evidence(
      preview, member_index, scopes, locators, keys, bases, heads, active_owners,
      terminal_receipts, member_receipt_wire, max_rows, member_wire_bytes, member_nodes,
      member_depth,
    ) {
    Ok(_) => true
    Err(_) => raise InvalidCommand
  }
}

///|

pub fn strategy_issue_effect_member_receipt_from_row_partition_funded(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int,
  scopes : Array[@effect.LogicalRequestScope],
  locators : Array[@effect.LogicalItemLocator],
  keys : Array[@effect.EffectDispatchKey],
  bases : Array[@effect.EffectLedgerBasis],
  heads : Array[@effect.EffectLedgerEntry?],
  active_owners : Array[Bool],
  terminal_receipt_wires : Array[String?],
  max_rows : Int,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  member_wire_bytes : Int,
  member_nodes : Int,
  member_depth : Int,
) -> @publication.PublicationContract raise NodeHostFailure {
  let terminal_receipts : Array[@publication.PublicationContract?] = []
  for wire in terminal_receipt_wires {
    match wire {
      None => terminal_receipts.push(None)
      Some(value) =>
        match
          @publication.admit_publication_contract(
            "effect_row_outcome_receipt", value, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(receipt) => terminal_receipts.push(Some(receipt))
          Err(_) => raise InvalidCommand
        }
    }
  }
  match
    @effect.issue_effect_member_receipt_from_row_partition(
      preview, member_index, scopes, locators, keys, bases, heads, active_owners,
      terminal_receipts, max_rows, member_wire_bytes, member_nodes, member_depth,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyEffectSetFrontierOutcome")
pub fn strategy_effect_set_frontier_outcome(
  frontier : @effect.EffectSetFrontier,
) -> Int {
  @effect.effect_set_frontier_outcome_code(frontier)
}

///|
#export_name("strategyEffectSetFrontierReadyCount")
pub fn strategy_effect_set_frontier_ready_count(
  frontier : @effect.EffectSetFrontier,
) -> Int {
  @effect.effect_set_frontier_ready_count(frontier)
}

///|
#export_name("strategyEffectSetFrontierReadyMember")
pub fn strategy_effect_set_frontier_ready_member(
  frontier : @effect.EffectSetFrontier,
  index : Int,
) -> Int {
  @effect.effect_set_frontier_ready_member(frontier, index)
}

///|
#export_name("strategyEffectSetFrontierReadyRow")
pub fn strategy_effect_set_frontier_ready_row(
  frontier : @effect.EffectSetFrontier,
  index : Int,
) -> Int {
  @effect.effect_set_frontier_ready_row(frontier, index)
}

///|
#export_name("strategyEffectAdmitLedgerEntry")
pub fn strategy_effect_admit_ledger_entry(
  wire : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  match
    @effect.admit_effect_ledger_entry(
      wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(entry) => entry
    Err(issue) => raise EffectLedger(issue)
  }
}

///|
#export_name("strategyEffectLedgerEntryFollows")
pub fn strategy_effect_ledger_entry_follows(
  previous : @effect.EffectLedgerEntry?,
  next : @effect.EffectLedgerEntry,
) -> Bool {
  @effect.effect_ledger_entry_follows(previous, next)
}

///|
#export_name("strategyEffectLedgerEntryCid")
pub fn strategy_effect_ledger_entry_cid(
  entry : @effect.EffectLedgerEntry,
) -> String {
  @effect.effect_ledger_entry_cid(entry)
}

///|
#export_name("strategyEffectLedgerEntryStateCode")
pub fn strategy_effect_ledger_entry_state_code(
  entry : @effect.EffectLedgerEntry,
) -> Int {
  @effect.effect_ledger_entry_state_code(entry)
}

///|
#export_name("strategyEffectLedgerEntryLocatorCid")
pub fn strategy_effect_ledger_entry_locator_cid(
  entry : @effect.EffectLedgerEntry,
) -> String {
  @effect.effect_ledger_entry_locator_cid(entry)
}

///|
#export_name("strategyEffectLedgerEntryScopeCid")
pub fn strategy_effect_ledger_entry_scope_cid(
  entry : @effect.EffectLedgerEntry,
) -> String {
  @effect.effect_ledger_entry_scope_cid(entry)
}

///|
#export_name("strategyEffectLedgerEntryWire")
pub fn strategy_effect_ledger_entry_wire(
  entry : @effect.EffectLedgerEntry,
) -> String {
  @effect.effect_ledger_entry_wire(entry)
}

///|
#export_name("strategyEffectLedgerEntryAdmitsDispatch")
pub fn strategy_effect_ledger_entry_admits_dispatch(
  entry : @effect.EffectLedgerEntry,
  scope : @effect.LogicalRequestScope,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  canonical_request_cid : String,
) -> Bool {
  @effect.effect_ledger_entry_admits_dispatch(
    entry, scope, locator, key, canonical_request_cid,
  )
}

///|
#export_name("strategyEffectLedgerEntryMatchesBasis")
pub fn strategy_effect_ledger_entry_matches_basis(
  entry : @effect.EffectLedgerEntry,
  basis : @effect.EffectLedgerBasis,
) -> Bool {
  @effect.effect_ledger_entry_matches_basis(entry, basis)
}

///|
#export_name("strategyEffectLedgerBasis")
pub fn strategy_effect_ledger_basis(
  scope : @effect.LogicalRequestScope,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  unit_definition_cid : String,
  original_membership_cid : String,
  intent_fingerprint_cid : String,
  canonical_request_cid : String,
  recovery_contract_cid : String,
  capability : String,
  reservation_evidence_cid : String,
  retention_contract_cid : String,
) -> @effect.EffectLedgerBasis raise NodeHostFailure {
  match
    @effect.prepare_effect_ledger_basis(
      scope, locator, key, unit_definition_cid, original_membership_cid, intent_fingerprint_cid,
      canonical_request_cid, recovery_contract_cid, capability, reservation_evidence_cid,
      retention_contract_cid,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectLedger(issue)
  }
}

///|
#export_name("strategyEffectIssuePreparedLedgerEntry")
pub fn strategy_effect_issue_prepared_ledger_entry(
  basis : @effect.EffectLedgerBasis,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  match
    @effect.issue_prepared_effect_ledger_entry(
      basis, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectLedger(issue)
  }
}

///|
#export_name("strategyEffectIssueNextLedgerEntry")
pub fn strategy_effect_issue_next_ledger_entry(
  prior : @effect.EffectLedgerEntry,
  next_state : String,
  outcome_receipt_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  let outcome = if outcome_receipt_cid.is_empty() {
    None
  } else {
    Some(outcome_receipt_cid)
  }
  match
    @effect.issue_next_effect_ledger_entry(
      prior, next_state, outcome, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => raise EffectLedger(issue)
  }
}

// NATIVE_REMOTE_STANDARD_BEGIN

///|
/// Register one direct-input verifier without selecting a Node execution
/// implementation. All input semantics and limits are fixed by MoonBit.
#export_name("strategyRemoteStandardSourceFactoryRegister")
pub fn strategy_remote_standard_source_factory_register(
  schema_contract_cid : String,
  view_contract_cid : String,
  codec_contract_cid : String,
  sequence : @query.QuerySequence,
  program : @context.ProgramSourceIdentity,
  max_binding_bytes : Int,
  max_chunks : Int,
  max_manifest_bytes : Int,
  max_referenced_bytes : Int64,
  max_rows : Int,
  max_wire_bytes : Int,
  max_read_bytes : Int,
  max_entries : Int,
  max_name_bytes : Int,
  max_value_nodes : Int,
  max_value_text_bytes : Int,
  max_value_depth : Int,
  max_value_work : Int,
  max_row_bytes : Int,
  max_row_nodes : Int,
  max_row_depth : Int,
  max_row_text_bytes : Int,
) -> @remote_standard.NativeRemoteStandardDirectSourceFactory raise NodeHostFailure {
  let codec = match
    @remote_standard.register_native_remote_standard_row_codec(
      schema_contract_cid, view_contract_cid, codec_contract_cid,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
  match
    @remote_standard.register_native_remote_standard_direct_source_factory(
      codec,
      sequence,
      program,
      {
        max_binding_bytes,
        max_chunks,
        max_manifest_bytes,
        max_referenced_bytes,
      },
      {
        max_rows,
        max_wire_bytes,
        max_read_bytes,
        max_entries,
        max_name_bytes,
        values: {
          max_nodes: max_value_nodes,
          max_text_bytes: max_value_text_bytes,
          max_depth: max_value_depth,
          max_work: max_value_work,
        },
        wire: {
          max_bytes: max_row_bytes,
          max_nodes: max_row_nodes,
          max_depth: max_row_depth,
          max_text_bytes: max_row_text_bytes,
        },
      },
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRemoteStandardSourceFactoryRequestCid")
pub fn strategy_remote_standard_source_factory_request_cid(
  factory : @remote_standard.NativeRemoteStandardDirectSourceFactory,
  binding : @remote.RemoteInputBinding,
) -> String raise NodeHostFailure {
  match
    @remote_standard.native_remote_standard_direct_source_factory_request_cid(
      factory, binding,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("strategyRemoteStandardSourceSessionStart")
pub fn strategy_remote_standard_source_session_start(
  factory : @remote_standard.NativeRemoteStandardDirectSourceFactory,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  claimed_request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  available : () -> Bool,
  release : () -> Bool,
) -> @remote_standard.NativeRemoteStandardDirectSourceSession {
  factory.start_session(
    request, binding, claimed_request, receipt, available, release,
  )
}

///|
#export_name("strategyRemoteStandardSourceSessionAuthorizes")
pub fn strategy_remote_standard_source_session_authorizes(
  session : @remote_standard.NativeRemoteStandardDirectSourceSession,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Bool {
  session.authorizes(request, receipt)
}

///|
#export_name("strategyRemoteStandardSourceSessionFeed")
pub fn strategy_remote_standard_source_session_feed(
  session : @remote_standard.NativeRemoteStandardDirectSourceSession,
  index : Int,
  bytes : Bytes,
) -> Bool {
  session.feed(index, bytes)
}

///|
#export_name("strategyRemoteStandardSourceSessionFinish")
pub fn strategy_remote_standard_source_session_finish(
  session : @remote_standard.NativeRemoteStandardDirectSourceSession,
) -> @remote_standard.NativeRemoteStandardTransferSource? {
  match session.finish() {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("strategyRemoteStandardSourceSessionCancel")
pub fn strategy_remote_standard_source_session_cancel(
  session : @remote_standard.NativeRemoteStandardDirectSourceSession,
) -> @remote_standard.NativeRemoteStandardInputFailure {
  session.cancel()
}

///|
#export_name("strategyRemoteStandardSourceCaptured")
pub fn strategy_remote_standard_source_captured(
  source : @remote_standard.NativeRemoteStandardTransferSource,
) -> @query.CapturedInputSource {
  @remote_standard.native_remote_standard_transfer_captured_source(source)
}

///|
#export_name("strategyRemoteStandardSourceRelease")
pub fn strategy_remote_standard_source_release(
  source : @remote_standard.NativeRemoteStandardTransferSource,
) -> Bool {
  @remote_standard.finish_native_remote_standard_transfer_source(source)
}

///|
#export_name("strategyRemoteStandardInputFailureCode")
pub fn strategy_remote_standard_input_failure_code(
  failure : @remote_standard.NativeRemoteStandardInputFailure,
) -> String {
  @remote_standard.native_remote_standard_input_failure_code(failure)
}

///|
#export_name("strategyRemoteStandardInputFailureCleanupPending")
pub fn strategy_remote_standard_input_failure_cleanup_pending(
  failure : @remote_standard.NativeRemoteStandardInputFailure,
) -> Bool {
  @remote_standard.native_remote_standard_input_failure_cleanup_pending(failure)
}

///|
#export_name("strategyRemoteStandardInputFailureCleanupRetry")
pub fn strategy_remote_standard_input_failure_cleanup_retry(
  failure : @remote_standard.NativeRemoteStandardInputFailure,
) -> Bool {
  @remote_standard.retry_native_remote_standard_input_failure_cleanup(failure)
}
// NATIVE_REMOTE_STANDARD_END

///|
#export_name("strategyRemoteDispatchResponseCanRetireCancellationDelivery")
pub fn strategy_remote_dispatch_response_can_retire_cancellation_delivery(
  response : @remote.RemoteDispatchResponse,
) -> Bool {
  @remote.remote_dispatch_response_can_retire_cancellation_delivery(response)
}

///|
#export_name("strategyRemoteCoordinatorCanRetireCancellationDelivery")
pub fn strategy_remote_coordinator_can_retire_cancellation_delivery(
  record : @remote.CoordinatorDispatchIntentRecord,
) -> Bool {
  @remote.coordinator_can_retire_cancellation_delivery(record)
}

///|
#export_name("strategyCapturedEffectSourceInventoryFromResultsValid")
pub fn strategy_captured_effect_source_inventory_from_results_valid__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : FixedArray[Int], js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract]) -> Bool {
  let js_boundary_export_result = strategy_captured_effect_source_inventory_from_results_valid(js_arg_0, Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3))
  js_boundary_export_result
}

///|
#export_name("strategyCapturedEffectSourceInventoryFromArtifactsValid")
pub fn strategy_captured_effect_source_inventory_from_artifacts_valid__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : FixedArray[Int], js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract]) -> Bool {
  let js_boundary_export_result = strategy_captured_effect_source_inventory_from_artifacts_valid(js_arg_0, Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3))
  js_boundary_export_result
}

///|
#export_name("strategyIssueEffectFreeCapturedRun")
pub fn strategy_issue_effect_free_captured_run__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : @publication.PublicationContract, js_arg_5 : @publication.PublicationContract, js_arg_6 : FixedArray[@publication.CapturedResultSnapshot], js_arg_7 : FixedArray[@publication.PendingSourceStateAdvance], js_arg_8 : @publication.RunEvidenceValue, js_arg_9 : FixedArray[@publication.RunEvidenceValue], js_arg_10 : Int, js_arg_11 : Int, js_arg_12 : Int) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_effect_free_captured_run(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), js_arg_8, Array::from_fixed_array(js_arg_9), js_arg_10, js_arg_11, js_arg_12)
  js_boundary_export_result
}

///|
#export_name("strategyBeginEffectFreeCapturedRun")
pub fn strategy_begin_effect_free_captured_run__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : @publication.PublicationContract, js_arg_5 : @publication.PublicationContract, js_arg_6 : FixedArray[@publication.CapturedResultSnapshot], js_arg_7 : FixedArray[@publication.PendingSourceStateAdvance], js_arg_8 : @publication.RunEvidenceValue, js_arg_9 : FixedArray[@publication.RunEvidenceValue], js_arg_10 : Int, js_arg_11 : Int, js_arg_12 : Int, js_arg_13 : Int, js_arg_14 : FixedArray[@publication.BoundContentGeneration]) -> @publication.CapturedRunIssuancePreparation {
  let js_boundary_export_result = strategy_begin_effect_free_captured_run(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), js_arg_8, Array::from_fixed_array(js_arg_9), js_arg_10, js_arg_11, js_arg_12, js_arg_13, Array::from_fixed_array(js_arg_14))
  js_boundary_export_result
}

///|
#export_name("strategyBeginEffectfulCapturedRun")
pub fn strategy_begin_effectful_captured_run__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : @publication.PublicationContract, js_arg_5 : @publication.PublicationContract, js_arg_6 : FixedArray[@publication.CapturedResultSnapshot], js_arg_7 : FixedArray[@publication.CapturedEffectSourceArtifact], js_arg_8 : FixedArray[@publication.CapturedLocalEffectSourceEvidence], js_arg_9 : FixedArray[@publication.PendingSourceStateAdvance], js_arg_10 : @publication.RunEvidenceValue, js_arg_11 : FixedArray[@publication.RunEvidenceValue], js_arg_12 : @publication.EffectPreviewIdentity, js_arg_13 : FixedArray[String], js_arg_14 : FixedArray[String], js_arg_15 : Int, js_arg_16 : Int, js_arg_17 : Int, js_arg_18 : String?, js_arg_19 : Int, js_arg_20 : FixedArray[@publication.BoundContentGeneration]) -> @publication.CapturedRunIssuancePreparation raise NodeHostFailure {
  let js_boundary_export_result = strategy_begin_effectful_captured_run(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), Array::from_fixed_array(js_arg_9), js_arg_10, Array::from_fixed_array(js_arg_11), js_arg_12, Array::from_fixed_array(js_arg_13), Array::from_fixed_array(js_arg_14), js_arg_15, js_arg_16, js_arg_17, js_arg_18, js_arg_19, Array::from_fixed_array(js_arg_20))
  js_boundary_export_result
}

///|
#export_name("strategyIssueEffectfulFinalRunReceipt")
pub fn strategy_issue_effectful_final_run_receipt__js(js_arg_0 : ((@publication.PublicationContract, @publication.PublicationContract, FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.EffectPreviewIdentity, String, FixedArray[String], Int, Int, Int) -> @publication.PublicationContract?, (Int, (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract]) -> @publication.PublicationContract?) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_effectful_final_run_receipt({
    let js_boundary_callback_0 = js_arg_0
    let js_boundary_callback_wrapper_1 = fn (js_boundary_argument_2 : (@publication.PublicationContract, @publication.PublicationContract, Array[@publication.PublicationContract], Array[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.EffectPreviewIdentity, String, FixedArray[String], Int, Int, Int) -> @publication.PublicationContract?, js_boundary_argument_3 : (Int, (Int) -> @publication.PublicationContract) -> Array[@publication.PublicationContract]) -> @publication.PublicationContract? {
      let js_boundary_returned_4 = js_boundary_callback_0({
        let js_boundary_callback_5 = js_boundary_argument_2
        let js_boundary_callback_wrapper_6 = fn (js_boundary_argument_7 : @publication.PublicationContract, js_boundary_argument_8 : @publication.PublicationContract, js_boundary_argument_9 : FixedArray[@publication.PublicationContract], js_boundary_argument_10 : FixedArray[@publication.PublicationContract], js_boundary_argument_11 : @publication.PublicationContract, js_boundary_argument_12 : @publication.PublicationContract, js_boundary_argument_13 : @publication.PublicationContract, js_boundary_argument_14 : @publication.EffectPreviewIdentity, js_boundary_argument_15 : String, js_boundary_argument_16 : FixedArray[String], js_boundary_argument_17 : Int, js_boundary_argument_18 : Int, js_boundary_argument_19 : Int) -> @publication.PublicationContract? {
          let js_boundary_returned_20 = js_boundary_callback_5(js_boundary_argument_7, js_boundary_argument_8, Array::from_fixed_array(js_boundary_argument_9), Array::from_fixed_array(js_boundary_argument_10), js_boundary_argument_11, js_boundary_argument_12, js_boundary_argument_13, js_boundary_argument_14, js_boundary_argument_15, js_boundary_argument_16, js_boundary_argument_17, js_boundary_argument_18, js_boundary_argument_19)
          js_boundary_returned_20
        }
        js_boundary_callback_wrapper_6
      }, {
        let js_boundary_callback_21 = js_boundary_argument_3
        let js_boundary_callback_wrapper_22 = fn (js_boundary_argument_23 : Int, js_boundary_argument_24 : (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract] {
          let js_boundary_returned_25 = js_boundary_callback_21(js_boundary_argument_23, js_boundary_argument_24)
          FixedArray::from_array(js_boundary_returned_25[:])
        }
        js_boundary_callback_wrapper_22
      })
      js_boundary_returned_4
    }
    js_boundary_callback_wrapper_1
  })
  js_boundary_export_result
}

///|
#export_name("strategyEffectReconciliationRunState")
pub fn strategy_effect_reconciliation_run_state__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : String, js_arg_2 : FixedArray[String], js_arg_3 : String, js_arg_4 : String, js_arg_5 : FixedArray[String], js_arg_6 : Int, js_arg_7 : Int, js_arg_8 : Int) -> String raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_reconciliation_run_state(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), js_arg_3, js_arg_4, Array::from_fixed_array(js_arg_5), js_arg_6, js_arg_7, js_arg_8)
  js_boundary_export_result
}

///|
#export_name("strategyIssuePublicationRecord")
pub fn strategy_issue_publication_record__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract?, js_arg_2 : String, js_arg_3 : String, js_arg_4 : @publication.PublicationContract?, js_arg_5 : String?, js_arg_6 : FixedArray[String], js_arg_7 : Bool, js_arg_8 : Int, js_arg_9 : Int, js_arg_10 : Int) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_publication_record(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, Array::from_fixed_array(js_arg_6), js_arg_7, js_arg_8, js_arg_9, js_arg_10)
  js_boundary_export_result
}

///|
#export_name("strategyEffectFreeRunEvidenceChainValid")
pub fn strategy_effect_free_run_evidence_chain_valid__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : @publication.PublicationContract, js_arg_5 : @publication.PublicationContract, js_arg_6 : @publication.PublicationContract, js_arg_7 : Int, js_arg_8 : Int, js_arg_9 : Int) -> Bool {
  let js_boundary_export_result = strategy_effect_free_run_evidence_chain_valid(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8, js_arg_9)
  js_boundary_export_result
}

///|
#export_name("strategyBeginEffectFreeChainCheck")
pub fn strategy_begin_effect_free_chain_check__js(js_arg_0 : ((@publication.PublicationContract, @publication.PublicationContract, FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.ComputationEvidenceCheck, (Int, (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract]) -> @publication.ComputationEvidenceCheck) -> @publication.ComputationEvidenceCheck {
  let js_boundary_export_result = strategy_begin_effect_free_chain_check({
    let js_boundary_callback_0 = js_arg_0
    let js_boundary_callback_wrapper_1 = fn (js_boundary_argument_2 : (@publication.PublicationContract, @publication.PublicationContract, Array[@publication.PublicationContract], Array[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.ComputationEvidenceCheck, js_boundary_argument_3 : (Int, (Int) -> @publication.PublicationContract) -> Array[@publication.PublicationContract]) -> @publication.ComputationEvidenceCheck {
      let js_boundary_returned_4 = js_boundary_callback_0({
        let js_boundary_callback_5 = js_boundary_argument_2
        let js_boundary_callback_wrapper_6 = fn (js_boundary_argument_7 : @publication.PublicationContract, js_boundary_argument_8 : @publication.PublicationContract, js_boundary_argument_9 : FixedArray[@publication.PublicationContract], js_boundary_argument_10 : FixedArray[@publication.PublicationContract], js_boundary_argument_11 : @publication.PublicationContract, js_boundary_argument_12 : @publication.PublicationContract, js_boundary_argument_13 : @publication.PublicationContract, js_boundary_argument_14 : Int, js_boundary_argument_15 : Int, js_boundary_argument_16 : Int, js_boundary_argument_17 : Int) -> @publication.ComputationEvidenceCheck {
          let js_boundary_returned_18 = js_boundary_callback_5(js_boundary_argument_7, js_boundary_argument_8, Array::from_fixed_array(js_boundary_argument_9), Array::from_fixed_array(js_boundary_argument_10), js_boundary_argument_11, js_boundary_argument_12, js_boundary_argument_13, js_boundary_argument_14, js_boundary_argument_15, js_boundary_argument_16, js_boundary_argument_17)
          js_boundary_returned_18
        }
        js_boundary_callback_wrapper_6
      }, {
        let js_boundary_callback_19 = js_boundary_argument_3
        let js_boundary_callback_wrapper_20 = fn (js_boundary_argument_21 : Int, js_boundary_argument_22 : (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract] {
          let js_boundary_returned_23 = js_boundary_callback_19(js_boundary_argument_21, js_boundary_argument_22)
          FixedArray::from_array(js_boundary_returned_23[:])
        }
        js_boundary_callback_wrapper_20
      })
      js_boundary_returned_4
    }
    js_boundary_callback_wrapper_1
  })
  js_boundary_export_result
}

///|
#export_name("strategyBeginEffectFreeChainCheckRetained")
pub fn strategy_begin_effect_free_chain_check_retained__js(js_arg_0 : @publication.CapturedRunIssuancePreparation, js_arg_1 : ((@publication.PublicationContract, @publication.PublicationContract, FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.ComputationEvidenceCheck, (Int, (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract]) -> @publication.ComputationEvidenceCheck) -> @publication.ComputationEvidenceCheck {
  let js_boundary_export_result = strategy_begin_effect_free_chain_check_retained(js_arg_0, {
    let js_boundary_callback_0 = js_arg_1
    let js_boundary_callback_wrapper_1 = fn (js_boundary_argument_2 : (@publication.PublicationContract, @publication.PublicationContract, Array[@publication.PublicationContract], Array[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.ComputationEvidenceCheck, js_boundary_argument_3 : (Int, (Int) -> @publication.PublicationContract) -> Array[@publication.PublicationContract]) -> @publication.ComputationEvidenceCheck {
      let js_boundary_returned_4 = js_boundary_callback_0({
        let js_boundary_callback_5 = js_boundary_argument_2
        let js_boundary_callback_wrapper_6 = fn (js_boundary_argument_7 : @publication.PublicationContract, js_boundary_argument_8 : @publication.PublicationContract, js_boundary_argument_9 : FixedArray[@publication.PublicationContract], js_boundary_argument_10 : FixedArray[@publication.PublicationContract], js_boundary_argument_11 : @publication.PublicationContract, js_boundary_argument_12 : @publication.PublicationContract, js_boundary_argument_13 : @publication.PublicationContract, js_boundary_argument_14 : Int, js_boundary_argument_15 : Int, js_boundary_argument_16 : Int, js_boundary_argument_17 : Int) -> @publication.ComputationEvidenceCheck {
          let js_boundary_returned_18 = js_boundary_callback_5(js_boundary_argument_7, js_boundary_argument_8, Array::from_fixed_array(js_boundary_argument_9), Array::from_fixed_array(js_boundary_argument_10), js_boundary_argument_11, js_boundary_argument_12, js_boundary_argument_13, js_boundary_argument_14, js_boundary_argument_15, js_boundary_argument_16, js_boundary_argument_17)
          js_boundary_returned_18
        }
        js_boundary_callback_wrapper_6
      }, {
        let js_boundary_callback_19 = js_boundary_argument_3
        let js_boundary_callback_wrapper_20 = fn (js_boundary_argument_21 : Int, js_boundary_argument_22 : (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract] {
          let js_boundary_returned_23 = js_boundary_callback_19(js_boundary_argument_21, js_boundary_argument_22)
          FixedArray::from_array(js_boundary_returned_23[:])
        }
        js_boundary_callback_wrapper_20
      })
      js_boundary_returned_4
    }
    js_boundary_callback_wrapper_1
  })
  js_boundary_export_result
}

///|
#export_name("strategyEffectfulComputationEvidenceChainValid")
pub fn strategy_effectful_computation_evidence_chain_valid__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : @publication.PublicationContract, js_arg_5 : @publication.PublicationContract, js_arg_6 : @publication.PublicationContract, js_arg_7 : @publication.EffectPreviewIdentity, js_arg_8 : Int, js_arg_9 : Int, js_arg_10 : Int) -> Bool {
  let js_boundary_export_result = strategy_effectful_computation_evidence_chain_valid(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8, js_arg_9, js_arg_10)
  js_boundary_export_result
}

///|
#export_name("strategyCapturedEffectSourceRecoveryInventoryValid")
pub fn strategy_captured_effect_source_recovery_inventory_valid__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : FixedArray[Int], js_arg_2 : FixedArray[@publication.PublicationContract]) -> Bool {
  let js_boundary_export_result = strategy_captured_effect_source_recovery_inventory_valid(js_arg_0, Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2))
  js_boundary_export_result
}

///|
#export_name("strategyCapturedEffectSourceInventoryFromCaptureValid")
pub fn strategy_captured_effect_source_inventory_from_capture_valid__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : FixedArray[Int], js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : @publication.PublicationContract, js_arg_4 : @publication.PublicationContract, js_arg_5 : String, js_arg_6 : Int, js_arg_7 : Int, js_arg_8 : Int) -> Bool {
  let js_boundary_export_result = strategy_captured_effect_source_inventory_from_capture_valid(js_arg_0, Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2), js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8)
  js_boundary_export_result
}

///|
#export_name("strategyEffectFreePublicationCommitValid")
pub fn strategy_effect_free_publication_commit_valid__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : FixedArray[@publication.PublicationContract], js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : FixedArray[@publication.PublicationContract], js_arg_5 : FixedArray[@publication.PublicationContract], js_arg_6 : FixedArray[@publication.PublicationContract], js_arg_7 : FixedArray[@publication.PublicationContract], js_arg_8 : @publication.PublicationContract, js_arg_9 : @publication.PublicationContract, js_arg_10 : @publication.PublicationContract, js_arg_11 : @publication.PublicationContract, js_arg_12 : @publication.PublicationContract, js_arg_13 : @publication.PublicationContract, js_arg_14 : Int, js_arg_15 : Int, js_arg_16 : Int) -> Bool {
  let js_boundary_export_result = strategy_effect_free_publication_commit_valid(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), js_arg_8, js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14, js_arg_15, js_arg_16)
  js_boundary_export_result
}

///|
#export_name("strategyBeginEffectFreeCommitCheck")
pub fn strategy_begin_effect_free_commit_check__js(js_arg_0 : ((@publication.PublicationContract, @publication.PublicationContract, FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.PublicationCommitPreparation, (Int, (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract]) -> @publication.PublicationCommitPreparation) -> @publication.PublicationCommitPreparation {
  let js_boundary_export_result = strategy_begin_effect_free_commit_check({
    let js_boundary_callback_0 = js_arg_0
    let js_boundary_callback_wrapper_1 = fn (js_boundary_argument_2 : (@publication.PublicationContract, @publication.PublicationContract, Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.PublicationCommitPreparation, js_boundary_argument_3 : (Int, (Int) -> @publication.PublicationContract) -> Array[@publication.PublicationContract]) -> @publication.PublicationCommitPreparation {
      let js_boundary_returned_4 = js_boundary_callback_0({
        let js_boundary_callback_5 = js_boundary_argument_2
        let js_boundary_callback_wrapper_6 = fn (js_boundary_argument_7 : @publication.PublicationContract, js_boundary_argument_8 : @publication.PublicationContract, js_boundary_argument_9 : FixedArray[@publication.PublicationContract], js_boundary_argument_10 : FixedArray[@publication.PublicationContract], js_boundary_argument_11 : FixedArray[@publication.PublicationContract], js_boundary_argument_12 : FixedArray[@publication.PublicationContract], js_boundary_argument_13 : FixedArray[@publication.PublicationContract], js_boundary_argument_14 : FixedArray[@publication.PublicationContract], js_boundary_argument_15 : @publication.PublicationContract, js_boundary_argument_16 : @publication.PublicationContract, js_boundary_argument_17 : @publication.PublicationContract, js_boundary_argument_18 : @publication.PublicationContract, js_boundary_argument_19 : @publication.PublicationContract, js_boundary_argument_20 : @publication.PublicationContract, js_boundary_argument_21 : Int, js_boundary_argument_22 : Int, js_boundary_argument_23 : Int, js_boundary_argument_24 : Int) -> @publication.PublicationCommitPreparation {
          let js_boundary_returned_25 = js_boundary_callback_5(js_boundary_argument_7, js_boundary_argument_8, Array::from_fixed_array(js_boundary_argument_9), Array::from_fixed_array(js_boundary_argument_10), Array::from_fixed_array(js_boundary_argument_11), Array::from_fixed_array(js_boundary_argument_12), Array::from_fixed_array(js_boundary_argument_13), Array::from_fixed_array(js_boundary_argument_14), js_boundary_argument_15, js_boundary_argument_16, js_boundary_argument_17, js_boundary_argument_18, js_boundary_argument_19, js_boundary_argument_20, js_boundary_argument_21, js_boundary_argument_22, js_boundary_argument_23, js_boundary_argument_24)
          js_boundary_returned_25
        }
        js_boundary_callback_wrapper_6
      }, {
        let js_boundary_callback_26 = js_boundary_argument_3
        let js_boundary_callback_wrapper_27 = fn (js_boundary_argument_28 : Int, js_boundary_argument_29 : (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract] {
          let js_boundary_returned_30 = js_boundary_callback_26(js_boundary_argument_28, js_boundary_argument_29)
          FixedArray::from_array(js_boundary_returned_30[:])
        }
        js_boundary_callback_wrapper_27
      })
      js_boundary_returned_4
    }
    js_boundary_callback_wrapper_1
  })
  js_boundary_export_result
}

///|
#export_name("strategyBeginEffectFreeCommitCheckRetained")
pub fn strategy_begin_effect_free_commit_check_retained__js(js_arg_0 : @publication.CapturedRunIssuancePreparation, js_arg_1 : ((@publication.PublicationContract, @publication.PublicationContract, FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.PublicationCommitPreparation, (Int, (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract]) -> @publication.PublicationCommitPreparation) -> @publication.PublicationCommitPreparation {
  let js_boundary_export_result = strategy_begin_effect_free_commit_check_retained(js_arg_0, {
    let js_boundary_callback_0 = js_arg_1
    let js_boundary_callback_wrapper_1 = fn (js_boundary_argument_2 : (@publication.PublicationContract, @publication.PublicationContract, Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int, Int) -> @publication.PublicationCommitPreparation, js_boundary_argument_3 : (Int, (Int) -> @publication.PublicationContract) -> Array[@publication.PublicationContract]) -> @publication.PublicationCommitPreparation {
      let js_boundary_returned_4 = js_boundary_callback_0({
        let js_boundary_callback_5 = js_boundary_argument_2
        let js_boundary_callback_wrapper_6 = fn (js_boundary_argument_7 : @publication.PublicationContract, js_boundary_argument_8 : @publication.PublicationContract, js_boundary_argument_9 : FixedArray[@publication.PublicationContract], js_boundary_argument_10 : FixedArray[@publication.PublicationContract], js_boundary_argument_11 : FixedArray[@publication.PublicationContract], js_boundary_argument_12 : FixedArray[@publication.PublicationContract], js_boundary_argument_13 : FixedArray[@publication.PublicationContract], js_boundary_argument_14 : FixedArray[@publication.PublicationContract], js_boundary_argument_15 : @publication.PublicationContract, js_boundary_argument_16 : @publication.PublicationContract, js_boundary_argument_17 : @publication.PublicationContract, js_boundary_argument_18 : @publication.PublicationContract, js_boundary_argument_19 : @publication.PublicationContract, js_boundary_argument_20 : @publication.PublicationContract, js_boundary_argument_21 : Int, js_boundary_argument_22 : Int, js_boundary_argument_23 : Int, js_boundary_argument_24 : Int) -> @publication.PublicationCommitPreparation {
          let js_boundary_returned_25 = js_boundary_callback_5(js_boundary_argument_7, js_boundary_argument_8, Array::from_fixed_array(js_boundary_argument_9), Array::from_fixed_array(js_boundary_argument_10), Array::from_fixed_array(js_boundary_argument_11), Array::from_fixed_array(js_boundary_argument_12), Array::from_fixed_array(js_boundary_argument_13), Array::from_fixed_array(js_boundary_argument_14), js_boundary_argument_15, js_boundary_argument_16, js_boundary_argument_17, js_boundary_argument_18, js_boundary_argument_19, js_boundary_argument_20, js_boundary_argument_21, js_boundary_argument_22, js_boundary_argument_23, js_boundary_argument_24)
          js_boundary_returned_25
        }
        js_boundary_callback_wrapper_6
      }, {
        let js_boundary_callback_26 = js_boundary_argument_3
        let js_boundary_callback_wrapper_27 = fn (js_boundary_argument_28 : Int, js_boundary_argument_29 : (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract] {
          let js_boundary_returned_30 = js_boundary_callback_26(js_boundary_argument_28, js_boundary_argument_29)
          FixedArray::from_array(js_boundary_returned_30[:])
        }
        js_boundary_callback_wrapper_27
      })
      js_boundary_returned_4
    }
    js_boundary_callback_wrapper_1
  })
  js_boundary_export_result
}

///|
#export_name("strategyEffectfulPublicationCommitValid")
pub fn strategy_effectful_publication_commit_valid__js(js_arg_0 : ((@publication.PublicationContract, @publication.PublicationContract, FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], FixedArray[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.EffectPreviewIdentity, String, FixedArray[String], String, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int) -> Bool, (Int, (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract]) -> Bool) -> Bool {
  let js_boundary_export_result = strategy_effectful_publication_commit_valid({
    let js_boundary_callback_0 = js_arg_0
    let js_boundary_callback_wrapper_1 = fn (js_boundary_argument_2 : (@publication.PublicationContract, @publication.PublicationContract, Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], Array[@publication.PublicationContract], @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, @publication.EffectPreviewIdentity, String, FixedArray[String], String, @publication.PublicationContract, @publication.PublicationContract, @publication.PublicationContract, Int, Int, Int) -> Bool, js_boundary_argument_3 : (Int, (Int) -> @publication.PublicationContract) -> Array[@publication.PublicationContract]) -> Bool {
      let js_boundary_returned_4 = js_boundary_callback_0({
        let js_boundary_callback_5 = js_boundary_argument_2
        let js_boundary_callback_wrapper_6 = fn (js_boundary_argument_7 : @publication.PublicationContract, js_boundary_argument_8 : @publication.PublicationContract, js_boundary_argument_9 : FixedArray[@publication.PublicationContract], js_boundary_argument_10 : FixedArray[@publication.PublicationContract], js_boundary_argument_11 : FixedArray[@publication.PublicationContract], js_boundary_argument_12 : FixedArray[@publication.PublicationContract], js_boundary_argument_13 : FixedArray[@publication.PublicationContract], js_boundary_argument_14 : FixedArray[@publication.PublicationContract], js_boundary_argument_15 : @publication.PublicationContract, js_boundary_argument_16 : @publication.PublicationContract, js_boundary_argument_17 : @publication.PublicationContract, js_boundary_argument_18 : @publication.EffectPreviewIdentity, js_boundary_argument_19 : String, js_boundary_argument_20 : FixedArray[String], js_boundary_argument_21 : String, js_boundary_argument_22 : @publication.PublicationContract, js_boundary_argument_23 : @publication.PublicationContract, js_boundary_argument_24 : @publication.PublicationContract, js_boundary_argument_25 : Int, js_boundary_argument_26 : Int, js_boundary_argument_27 : Int) -> Bool {
          let js_boundary_returned_28 = js_boundary_callback_5(js_boundary_argument_7, js_boundary_argument_8, Array::from_fixed_array(js_boundary_argument_9), Array::from_fixed_array(js_boundary_argument_10), Array::from_fixed_array(js_boundary_argument_11), Array::from_fixed_array(js_boundary_argument_12), Array::from_fixed_array(js_boundary_argument_13), Array::from_fixed_array(js_boundary_argument_14), js_boundary_argument_15, js_boundary_argument_16, js_boundary_argument_17, js_boundary_argument_18, js_boundary_argument_19, js_boundary_argument_20, js_boundary_argument_21, js_boundary_argument_22, js_boundary_argument_23, js_boundary_argument_24, js_boundary_argument_25, js_boundary_argument_26, js_boundary_argument_27)
          js_boundary_returned_28
        }
        js_boundary_callback_wrapper_6
      }, {
        let js_boundary_callback_29 = js_boundary_argument_3
        let js_boundary_callback_wrapper_30 = fn (js_boundary_argument_31 : Int, js_boundary_argument_32 : (Int) -> @publication.PublicationContract) -> FixedArray[@publication.PublicationContract] {
          let js_boundary_returned_33 = js_boundary_callback_29(js_boundary_argument_31, js_boundary_argument_32)
          FixedArray::from_array(js_boundary_returned_33[:])
        }
        js_boundary_callback_wrapper_30
      })
      js_boundary_returned_4
    }
    js_boundary_callback_wrapper_1
  })
  js_boundary_export_result
}

///|
#export_name("strategyDescribeCommittedResult")
pub fn strategy_describe_committed_result__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract, js_arg_2 : String, js_arg_3 : FixedArray[@publication.PublicationContract], js_arg_4 : @publication.PublicationContract, js_arg_5 : String, js_arg_6 : String, js_arg_7 : Int, js_arg_8 : Int, js_arg_9 : Int) -> String raise NodeHostFailure {
  let js_boundary_export_result = strategy_describe_committed_result(js_arg_0, js_arg_1, js_arg_2, Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8, js_arg_9)
  js_boundary_export_result
}

///|
#export_name("strategyIssueDeliveryRecord")
pub fn strategy_issue_delivery_record__js(js_arg_0 : @publication.PublicationContract, js_arg_1 : @publication.PublicationContract?, js_arg_2 : String, js_arg_3 : Int64, js_arg_4 : String, js_arg_5 : Int64?, js_arg_6 : String?, js_arg_7 : @publication.PublicationContract?, js_arg_8 : String?, js_arg_9 : String, js_arg_10 : FixedArray[String], js_arg_11 : Int, js_arg_12 : Int, js_arg_13 : Int) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_delivery_record(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8, js_arg_9, Array::from_fixed_array(js_arg_10), js_arg_11, js_arg_12, js_arg_13)
  js_boundary_export_result
}

///|
#export_name("strategyHostOutputExportIssueResultEvidence")
pub fn strategy_host_output_export_issue_result_evidence__js(js_arg_0 : StrategyHostOutputExport, js_arg_1 : String, js_arg_2 : FixedArray[String], js_arg_3 : String, js_arg_4 : String, js_arg_5 : String, js_arg_6 : Int, js_arg_7 : Int, js_arg_8 : Int) -> Unit raise NodeHostFailure {
  let js_boundary_export_result = strategy_host_output_export_issue_result_evidence(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8)
  js_boundary_export_result
}

///|
#export_name("strategyRemoteOutputResultProjection")
pub fn strategy_remote_output_result_projection__js(js_arg_0 : @remote.RemoteOutputResult, js_arg_1 : @transfer.RemoteTransferRequest) -> FixedArray[String] raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_output_result_projection(js_arg_0, js_arg_1)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteDispatchResponseProjection")
pub fn strategy_remote_dispatch_response_projection__js(js_arg_0 : @remote.RemoteDispatchResponse) -> FixedArray[Int] {
  let js_boundary_export_result = strategy_remote_dispatch_response_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteDispatchJournalKey")
pub fn strategy_remote_dispatch_journal_key__js(js_arg_0 : @remote.DispatchRequest) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_dispatch_journal_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteDispatchExecutionScope")
pub fn strategy_remote_dispatch_execution_scope__js(js_arg_0 : @remote.DispatchRequest) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_dispatch_execution_scope(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteManagedRuntimeRegistrationScope")
pub fn strategy_remote_managed_runtime_registration_scope__js(js_arg_0 : @remote.RemoteExecutionCapability, js_arg_1 : @remote.RemoteEvidenceIssuer) -> FixedArray[String] raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_managed_runtime_registration_scope(js_arg_0, js_arg_1)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorTransitionProjection")
pub fn strategy_remote_coordinator_transition_projection__js(js_arg_0 : @remote.CoordinatorDispatchTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_transition_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorTransitionKey")
pub fn strategy_remote_coordinator_transition_key__js(js_arg_0 : @remote.CoordinatorDispatchTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_transition_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorRecordStatus")
pub fn strategy_remote_coordinator_record_status__js(js_arg_0 : @remote.CoordinatorDispatchIntentRecord) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_record_status(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorOutputAdmissionKey")
pub fn strategy_remote_coordinator_output_admission_key__js(js_arg_0 : @remote.CoordinatorOutputAdmission) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_output_admission_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorOutputTransitionKey")
pub fn strategy_remote_coordinator_output_transition_key__js(js_arg_0 : @remote.CoordinatorOutputTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_output_transition_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorOutputTransitionProjection")
pub fn strategy_remote_coordinator_output_transition_projection__js(js_arg_0 : @remote.CoordinatorOutputTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_output_transition_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorOutputRecordKey")
pub fn strategy_remote_coordinator_output_record_key__js(js_arg_0 : @remote.CoordinatorOutputRecord) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_output_record_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorOutputRecordStatus")
pub fn strategy_remote_coordinator_output_record_status__js(js_arg_0 : @remote.CoordinatorOutputRecord) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_coordinator_output_record_status(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCoordinatorOutputRecordResultProjection")
pub fn strategy_remote_coordinator_output_record_result_projection__js(js_arg_0 : @remote.CoordinatorOutputRecord) -> FixedArray[String] raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_coordinator_output_record_result_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteExecutionCapabilityScope")
pub fn strategy_remote_execution_capability_scope__js(js_arg_0 : @remote.RemoteExecutionCapability) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_execution_capability_scope(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteManagedOutputSubjectProjection")
pub fn strategy_remote_managed_output_subject_projection__js(js_arg_0 : @remote.RemoteManagedOutputSubject) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_managed_output_subject_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteManagedOutputMeasurementPrepare")
pub fn strategy_remote_managed_output_measurement_prepare__js(js_arg_0 : Int, js_arg_1 : Int, js_arg_2 : Int, js_arg_3 : Int, js_arg_4 : FixedArray[Int], js_arg_5 : FixedArray[Int], js_arg_6 : FixedArray[Int], js_arg_7 : FixedArray[Int], js_arg_8 : FixedArray[Int], js_arg_9 : FixedArray[Int]) -> @remote.RemoteManagedOutputMeasurement raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_managed_output_measurement_prepare(js_arg_0, js_arg_1, js_arg_2, js_arg_3, Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), Array::from_fixed_array(js_arg_9))
  js_boundary_export_result
}

///|
#export_name("strategyRemoteManagedOutputMeasurementAdmit")
pub fn strategy_remote_managed_output_measurement_admit__js(js_arg_0 : Int, js_arg_1 : Int, js_arg_2 : Int, js_arg_3 : Int, js_arg_4 : FixedArray[Int], js_arg_5 : FixedArray[Int], js_arg_6 : FixedArray[Int], js_arg_7 : FixedArray[Int], js_arg_8 : FixedArray[Int], js_arg_9 : FixedArray[Int], js_arg_10 : String) -> @remote.RemoteManagedOutputMeasurement raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_managed_output_measurement_admit(js_arg_0, js_arg_1, js_arg_2, js_arg_3, Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), Array::from_fixed_array(js_arg_9), js_arg_10)
  js_boundary_export_result
}

///|
#export_name("strategyRemoteManagedOutputMeasurementProjection")
pub fn strategy_remote_managed_output_measurement_projection__js(js_arg_0 : @remote.RemoteManagedOutputMeasurement) -> FixedArray[FixedArray[Int]] {
  let js_boundary_export_result = strategy_remote_managed_output_measurement_projection(js_arg_0)
  {
    let js_boundary_collection_0 = js_boundary_export_result
    FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:]))
  }
}

///|
#export_name("strategyRemoteForceLossProjection")
pub fn strategy_remote_force_loss_projection__js(js_arg_0 : @remote.ForceLossTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_force_loss_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteForceLossKey")
pub fn strategy_remote_force_loss_key__js(js_arg_0 : @remote.ForceLossTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_force_loss_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteRestartMetadata")
pub fn strategy_remote_restart_metadata__js(js_arg_0 : @remote.SiteRestartTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_restart_metadata(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransitionProjection")
pub fn strategy_remote_transition_projection__js(js_arg_0 : @remote.DispatchTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transition_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransitionKey")
pub fn strategy_remote_transition_key__js(js_arg_0 : @remote.DispatchTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transition_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteRecordStatus")
pub fn strategy_remote_record_status__js(js_arg_0 : @remote.DispatchRecord) -> FixedArray[Int] {
  let js_boundary_export_result = strategy_remote_record_status(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteDurableRecordKey")
pub fn strategy_remote_durable_record_key__js(js_arg_0 : @remote.DurableDispatchRecord) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_durable_record_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCredentialGrantProjection")
pub fn strategy_remote_credential_grant_projection__js(js_arg_0 : @credential.RemoteCredentialGrant) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_credential_grant_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteCredentialUseProjection")
pub fn strategy_remote_credential_use_projection__js(js_arg_0 : @credential.RemoteCredentialUse) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_credential_use_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("physicalManifestAdmit")
pub fn physical_manifest_admit__js(js_arg_0 : String, js_arg_1 : String, js_arg_2 : String, js_arg_3 : String, js_arg_4 : Int, js_arg_5 : FixedArray[String], js_arg_6 : FixedArray[Int64], js_arg_7 : FixedArray[Int], js_arg_8 : Int, js_arg_9 : Int, js_arg_10 : Int64) -> FixedArray[String] {
  let js_boundary_export_result = physical_manifest_admit(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), js_arg_8, js_arg_9, js_arg_10)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("physicalRepresentationContracts")
pub fn physical_representation_contracts__js(js_arg_0 : String, js_arg_1 : FixedArray[Int], js_arg_2 : Int) -> FixedArray[String] {
  let js_boundary_export_result = physical_representation_contracts(js_arg_0, Array::from_fixed_array(js_arg_1), js_arg_2)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferPrepare")
pub fn strategy_remote_transfer_prepare__js(js_arg_0 : String, js_arg_1 : String, js_arg_2 : Int, js_arg_3 : String, js_arg_4 : Int, js_arg_5 : String, js_arg_6 : Int, js_arg_7 : String, js_arg_8 : String, js_arg_9 : String, js_arg_10 : String, js_arg_11 : String, js_arg_12 : Int, js_arg_13 : FixedArray[String], js_arg_14 : FixedArray[Int64], js_arg_15 : FixedArray[Int], js_arg_16 : Int, js_arg_17 : Int, js_arg_18 : Int64, js_arg_19 : Int64, js_arg_20 : Int64, js_arg_21 : String, js_arg_22 : String, js_arg_23 : String) -> @transfer.RemoteTransferRequest raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_transfer_prepare(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8, js_arg_9, js_arg_10, js_arg_11, js_arg_12, Array::from_fixed_array(js_arg_13), Array::from_fixed_array(js_arg_14), Array::from_fixed_array(js_arg_15), js_arg_16, js_arg_17, js_arg_18, js_arg_19, js_arg_20, js_arg_21, js_arg_22, js_arg_23)
  js_boundary_export_result
}

///|
#export_name("strategyRemoteTransferStoreUploadReplyProjection")
pub fn strategy_remote_transfer_store_upload_reply_projection__js(js_arg_0 : @transfer.RemoteTransferStoreUploadReply) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_store_upload_reply_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferStoreUseReplyProjection")
pub fn strategy_remote_transfer_store_use_reply_projection__js(js_arg_0 : @transfer.RemoteTransferStoreUseReply) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_store_use_reply_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferStoreUseCancellationReplyProjection")
pub fn strategy_remote_transfer_store_use_cancellation_reply_projection__js(js_arg_0 : @transfer.RemoteTransferStoreUseCancellationReply) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_store_use_cancellation_reply_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferDestinationReceiptProjection")
pub fn strategy_remote_transfer_destination_receipt_projection__js(js_arg_0 : @transfer.RemoteTransferDestinationReceipt) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_destination_receipt_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferStoreUseProjection")
pub fn strategy_remote_transfer_store_use_projection__js(js_arg_0 : @transfer.RemoteTransferStoreUse) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_store_use_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferStoreUseTransitionJournalKey")
pub fn strategy_remote_transfer_store_use_transition_journal_key__js(js_arg_0 : @transfer.RemoteTransferStoreUseTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_store_use_transition_journal_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferStoreUseRecordProjection")
pub fn strategy_remote_transfer_store_use_record_projection__js(js_arg_0 : @transfer.RemoteTransferStoreUseRecord) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_store_use_record_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferProjection")
pub fn strategy_remote_transfer_projection__js(js_arg_0 : @transfer.RemoteTransferRequest) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferJournalKey")
pub fn strategy_remote_transfer_journal_key__js(js_arg_0 : @transfer.RemoteTransferRequest) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_journal_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferChunkCids")
pub fn strategy_remote_transfer_chunk_cids__js(js_arg_0 : @transfer.RemoteTransferRequest) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_chunk_cids(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferChunkByteLengths")
pub fn strategy_remote_transfer_chunk_byte_lengths__js(js_arg_0 : @transfer.RemoteTransferRequest) -> FixedArray[Int64] {
  let js_boundary_export_result = strategy_remote_transfer_chunk_byte_lengths(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferChunkRowCounts")
pub fn strategy_remote_transfer_chunk_row_counts__js(js_arg_0 : @transfer.RemoteTransferRequest) -> FixedArray[Int] {
  let js_boundary_export_result = strategy_remote_transfer_chunk_row_counts(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferTransitionJournalKey")
pub fn strategy_remote_transfer_transition_journal_key__js(js_arg_0 : @transfer.RemoteTransferTransition) -> FixedArray[String] {
  let js_boundary_export_result = strategy_remote_transfer_transition_journal_key(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferRecordProjection")
pub fn strategy_remote_transfer_record_projection__js(js_arg_0 : @transfer.RemoteTransferRecord) -> FixedArray[Int] {
  let js_boundary_export_result = strategy_remote_transfer_record_projection(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("strategyRemoteTransferRecordRestore")
pub fn strategy_remote_transfer_record_restore__js(js_arg_0 : @transfer.RemoteTransferRequest, js_arg_1 : FixedArray[Int]) -> @transfer.RemoteTransferRecord raise NodeHostFailure {
  let js_boundary_export_result = strategy_remote_transfer_record_restore(js_arg_0, Array::from_fixed_array(js_arg_1))
  js_boundary_export_result
}

///|
#export_name("strategyEffectRecoveredPreviewKeys")
pub fn strategy_effect_recovered_preview_keys__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : @effect.LogicalRequestScope, js_arg_2 : Int, js_arg_3 : Int, js_arg_4 : Int, js_arg_5 : Int, js_arg_6 : Int, js_arg_7 : Int) -> FixedArray[FixedArray[@effect.EffectDispatchKey]] raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_recovered_preview_keys(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7)
  {
    let js_boundary_collection_0 = js_boundary_export_result
    FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:]))
  }
}

///|
#export_name("strategyEffectSetFrontier")
pub fn strategy_effect_set_frontier__js(js_arg_0 : FixedArray[String], js_arg_1 : FixedArray[Int], js_arg_2 : FixedArray[FixedArray[Int]], js_arg_3 : Int, js_arg_4 : Int, js_arg_5 : Int) -> @effect.EffectSetFrontier raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_set_frontier(Array::from_fixed_array(js_arg_0), Array::from_fixed_array(js_arg_1), {
    let js_boundary_collection_0 = js_arg_2
    Array::makei(js_boundary_collection_0.length(), js_boundary_index_1 => Array::from_fixed_array(js_boundary_collection_0[js_boundary_index_1]))
  }, js_arg_3, js_arg_4, js_arg_5)
  js_boundary_export_result
}

///|
#export_name("strategyEffectSetFrontierFromLedger")
pub fn strategy_effect_set_frontier_from_ledger__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : FixedArray[FixedArray[@effect.LogicalRequestScope]], js_arg_2 : FixedArray[FixedArray[@effect.LogicalItemLocator]], js_arg_3 : FixedArray[FixedArray[@effect.EffectDispatchKey]], js_arg_4 : FixedArray[FixedArray[@effect.EffectLedgerBasis]], js_arg_5 : FixedArray[FixedArray[@effect.EffectLedgerEntry?]], js_arg_6 : FixedArray[FixedArray[Bool]], js_arg_7 : Int, js_arg_8 : Int, js_arg_9 : Int) -> @effect.EffectSetFrontier raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_set_frontier_from_ledger(js_arg_0, {
    let js_boundary_collection_0 = js_arg_1
    Array::makei(js_boundary_collection_0.length(), js_boundary_index_1 => Array::from_fixed_array(js_boundary_collection_0[js_boundary_index_1]))
  }, {
    let js_boundary_collection_2 = js_arg_2
    Array::makei(js_boundary_collection_2.length(), js_boundary_index_3 => Array::from_fixed_array(js_boundary_collection_2[js_boundary_index_3]))
  }, {
    let js_boundary_collection_4 = js_arg_3
    Array::makei(js_boundary_collection_4.length(), js_boundary_index_5 => Array::from_fixed_array(js_boundary_collection_4[js_boundary_index_5]))
  }, {
    let js_boundary_collection_6 = js_arg_4
    Array::makei(js_boundary_collection_6.length(), js_boundary_index_7 => Array::from_fixed_array(js_boundary_collection_6[js_boundary_index_7]))
  }, {
    let js_boundary_collection_8 = js_arg_5
    Array::makei(js_boundary_collection_8.length(), js_boundary_index_9 => Array::from_fixed_array(js_boundary_collection_8[js_boundary_index_9]))
  }, {
    let js_boundary_collection_10 = js_arg_6
    Array::makei(js_boundary_collection_10.length(), js_boundary_index_11 => Array::from_fixed_array(js_boundary_collection_10[js_boundary_index_11]))
  }, js_arg_7, js_arg_8, js_arg_9)
  js_boundary_export_result
}

///|
#export_name("strategyEffectSetFootprintConflictsCheck")
pub fn strategy_effect_set_footprint_conflicts_check__js(js_arg_0 : FixedArray[String], js_arg_1 : FixedArray[Int], js_arg_2 : FixedArray[String], js_arg_3 : FixedArray[String], js_arg_4 : FixedArray[String], js_arg_5 : FixedArray[String], js_arg_6 : FixedArray[FixedArray[String]], js_arg_7 : Int, js_arg_8 : Int, js_arg_9 : Int) -> Bool raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_set_footprint_conflicts_check(Array::from_fixed_array(js_arg_0), Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), {
    let js_boundary_collection_0 = js_arg_6
    Array::makei(js_boundary_collection_0.length(), js_boundary_index_1 => Array::from_fixed_array(js_boundary_collection_0[js_boundary_index_1]))
  }, js_arg_7, js_arg_8, js_arg_9)
  js_boundary_export_result
}

///|
#export_name("strategyEffectPreviewFootprintConflictsCheck")
pub fn strategy_effect_preview_footprint_conflicts_check__js(js_arg_0 : String, js_arg_1 : FixedArray[String], js_arg_2 : FixedArray[Int], js_arg_3 : FixedArray[String], js_arg_4 : Int, js_arg_5 : Int, js_arg_6 : Int, js_arg_7 : Int, js_arg_8 : Int, js_arg_9 : Int) -> Bool raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_preview_footprint_conflicts_check(js_arg_0, Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), js_arg_4, js_arg_5, js_arg_6, js_arg_7, js_arg_8, js_arg_9)
  js_boundary_export_result
}

///|
#export_name("strategyEffectPreviewRowIdentities")
pub fn strategy_effect_preview_row_identities__js(js_arg_0 : String, js_arg_1 : Int, js_arg_2 : Int, js_arg_3 : Int) -> FixedArray[FixedArray[String]] raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_preview_row_identities(js_arg_0, js_arg_1, js_arg_2, js_arg_3)
  {
    let js_boundary_collection_0 = js_boundary_export_result
    FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:]))
  }
}

///|
#export_name("strategyEffectPreviewApplyIdentityAdmit")
pub fn strategy_effect_preview_apply_identity_admit__js(js_arg_0 : String, js_arg_1 : String, js_arg_2 : String, js_arg_3 : @effect.LogicalRequestScope, js_arg_4 : FixedArray[FixedArray[@effect.EffectDispatchKey]], js_arg_5 : Int, js_arg_6 : Int, js_arg_7 : Int) -> String raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_preview_apply_identity_admit(js_arg_0, js_arg_1, js_arg_2, js_arg_3, {
    let js_boundary_collection_0 = js_arg_4
    Array::makei(js_boundary_collection_0.length(), js_boundary_index_1 => Array::from_fixed_array(js_boundary_collection_0[js_boundary_index_1]))
  }, js_arg_5, js_arg_6, js_arg_7)
  js_boundary_export_result
}

///|
#export_name("strategyEffectPreviewApplyIdentity")
pub fn strategy_effect_preview_apply_identity__js(js_arg_0 : String, js_arg_1 : String, js_arg_2 : String, js_arg_3 : @effect.LogicalRequestScope, js_arg_4 : FixedArray[FixedArray[@effect.EffectDispatchKey]], js_arg_5 : Int, js_arg_6 : Int, js_arg_7 : Int) -> @publication.EffectPreviewIdentity raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_preview_apply_identity(js_arg_0, js_arg_1, js_arg_2, js_arg_3, {
    let js_boundary_collection_0 = js_arg_4
    Array::makei(js_boundary_collection_0.length(), js_boundary_index_1 => Array::from_fixed_array(js_boundary_collection_0[js_boundary_index_1]))
  }, js_arg_5, js_arg_6, js_arg_7)
  js_boundary_export_result
}

///|
#export_name("strategyEffectPreviewTargetGuardsCheck")
pub fn strategy_effect_preview_target_guards_check__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : FixedArray[String], js_arg_2 : FixedArray[String], js_arg_3 : Int, js_arg_4 : Int) -> Bool raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_preview_target_guards_check(js_arg_0, Array::from_fixed_array(js_arg_1), Array::from_fixed_array(js_arg_2), js_arg_3, js_arg_4)
  js_boundary_export_result
}

///|
#export_name("strategyEffectCollectionBatchAdmit")
pub fn strategy_effect_collection_batch_admit__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : Int, js_arg_3 : String, js_arg_4 : @effect.LogicalRequestScope, js_arg_5 : FixedArray[String], js_arg_6 : FixedArray[@effect.LogicalItemLocator], js_arg_7 : FixedArray[@effect.EffectDispatchKey], js_arg_8 : Int, js_arg_9 : Int) -> Bool raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_collection_batch_admit(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), js_arg_8, js_arg_9)
  js_boundary_export_result
}

///|
#export_name("strategyEffectRecoveryBindings")
pub fn strategy_effect_recovery_bindings__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : @effect.LogicalRequestScope, js_arg_2 : String, js_arg_3 : String, js_arg_4 : Int, js_arg_5 : Int) -> FixedArray[FixedArray[@effect.EffectRecoveryBinding]] raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_recovery_bindings(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5)
  {
    let js_boundary_collection_0 = js_boundary_export_result
    FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:]))
  }
}

///|
#export_name("strategyEffectRecoverClaimsFromHeads")
pub fn strategy_effect_recover_claims_from_heads__js(js_arg_0 : FixedArray[FixedArray[@effect.EffectRecoveryBinding]], js_arg_1 : FixedArray[FixedArray[@effect.EffectLedgerEntry?]], js_arg_2 : Int) -> FixedArray[FixedArray[@effect.EffectRecoveredClaim]] raise NodeHostFailure {
  let js_boundary_export_result = strategy_effect_recover_claims_from_heads({
    let js_boundary_collection_0 = js_arg_0
    Array::makei(js_boundary_collection_0.length(), js_boundary_index_1 => Array::from_fixed_array(js_boundary_collection_0[js_boundary_index_1]))
  }, {
    let js_boundary_collection_2 = js_arg_1
    Array::makei(js_boundary_collection_2.length(), js_boundary_index_3 => Array::from_fixed_array(js_boundary_collection_2[js_boundary_index_3]))
  }, js_arg_2)
  {
    let js_boundary_collection_4 = js_boundary_export_result
    FixedArray::makei(js_boundary_collection_4.length(), js_boundary_index_5 => FixedArray::from_array(js_boundary_collection_4[js_boundary_index_5][:]))
  }
}

///|
#export_name("strategyAdmitEffectSavedResponseEvidence")
pub fn strategy_admit_effect_saved_response_evidence__js(js_arg_0 : FixedArray[String], js_arg_1 : String, js_arg_2 : Bytes, js_arg_3 : Int, js_arg_4 : Int) -> @publication.EffectSavedResponseEvidence raise NodeHostFailure {
  let js_boundary_export_result = strategy_admit_effect_saved_response_evidence(Array::from_fixed_array(js_arg_0), js_arg_1, js_arg_2, js_arg_3, js_arg_4)
  js_boundary_export_result
}

///|
#export_name("strategyIssueEffectRowReceiptTerminalEntry")
pub fn strategy_issue_effect_row_receipt_terminal_entry__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : Int, js_arg_3 : @effect.LogicalRequestScope, js_arg_4 : @effect.LogicalItemLocator, js_arg_5 : @effect.EffectDispatchKey, js_arg_6 : String, js_arg_7 : @effect.EffectLedgerEntry, js_arg_8 : FixedArray[@effect.EffectLedgerEntry], js_arg_9 : String, js_arg_10 : String, js_arg_11 : Bytes, js_arg_12 : Int, js_arg_13 : String, js_arg_14 : Int, js_arg_15 : Int, js_arg_16 : Int, js_arg_17 : Int) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_effect_row_receipt_terminal_entry(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7, Array::from_fixed_array(js_arg_8), js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14, js_arg_15, js_arg_16, js_arg_17)
  js_boundary_export_result
}

///|
#export_name("strategyIssueEffectRowReceiptTerminalEntryFromResponse")
pub fn strategy_issue_effect_row_receipt_terminal_entry_from_response__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : Int, js_arg_3 : @effect.LogicalRequestScope, js_arg_4 : @effect.LogicalItemLocator, js_arg_5 : @effect.EffectDispatchKey, js_arg_6 : String, js_arg_7 : @effect.EffectLedgerEntry, js_arg_8 : FixedArray[@effect.EffectLedgerEntry], js_arg_9 : String, js_arg_10 : @publication.EffectSavedResponseEvidence, js_arg_11 : String, js_arg_12 : Int, js_arg_13 : Int, js_arg_14 : Int) -> @effect.EffectLedgerEntry raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_effect_row_receipt_terminal_entry_from_response(js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7, Array::from_fixed_array(js_arg_8), js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14)
  js_boundary_export_result
}

///|
#export_name("strategyCheckEffectMemberReceiptRowPartitionEvidence")
pub fn strategy_check_effect_member_receipt_row_partition_evidence__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : FixedArray[@effect.LogicalRequestScope], js_arg_3 : FixedArray[@effect.LogicalItemLocator], js_arg_4 : FixedArray[@effect.EffectDispatchKey], js_arg_5 : FixedArray[@effect.EffectLedgerBasis], js_arg_6 : FixedArray[@effect.EffectLedgerEntry?], js_arg_7 : FixedArray[Bool], js_arg_8 : FixedArray[String?], js_arg_9 : String, js_arg_10 : Int, js_arg_11 : Int, js_arg_12 : Int, js_arg_13 : Int) -> Bool raise NodeHostFailure {
  let js_boundary_export_result = strategy_check_effect_member_receipt_row_partition_evidence(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13)
  js_boundary_export_result
}

///|
#export_name("strategyIssueEffectMemberReceiptFromRowPartition")
pub fn strategy_issue_effect_member_receipt_from_row_partition__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : FixedArray[@effect.LogicalRequestScope], js_arg_3 : FixedArray[@effect.LogicalItemLocator], js_arg_4 : FixedArray[@effect.EffectDispatchKey], js_arg_5 : FixedArray[@effect.EffectLedgerBasis], js_arg_6 : FixedArray[@effect.EffectLedgerEntry?], js_arg_7 : FixedArray[Bool], js_arg_8 : FixedArray[String?], js_arg_9 : Int, js_arg_10 : Int, js_arg_11 : Int, js_arg_12 : Int) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_effect_member_receipt_from_row_partition(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), js_arg_9, js_arg_10, js_arg_11, js_arg_12)
  js_boundary_export_result
}

///|
#export_name("strategyCheckEffectMemberReceiptRowPartitionEvidenceFunded")
pub fn strategy_check_effect_member_receipt_row_partition_evidence_funded__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : FixedArray[@effect.LogicalRequestScope], js_arg_3 : FixedArray[@effect.LogicalItemLocator], js_arg_4 : FixedArray[@effect.EffectDispatchKey], js_arg_5 : FixedArray[@effect.EffectLedgerBasis], js_arg_6 : FixedArray[@effect.EffectLedgerEntry?], js_arg_7 : FixedArray[Bool], js_arg_8 : FixedArray[String?], js_arg_9 : String, js_arg_10 : Int, js_arg_11 : Int, js_arg_12 : Int, js_arg_13 : Int, js_arg_14 : Int, js_arg_15 : Int, js_arg_16 : Int) -> Bool raise NodeHostFailure {
  let js_boundary_export_result = strategy_check_effect_member_receipt_row_partition_evidence_funded(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14, js_arg_15, js_arg_16)
  js_boundary_export_result
}

///|
#export_name("strategyIssueEffectMemberReceiptFromRowPartitionFunded")
pub fn strategy_issue_effect_member_receipt_from_row_partition_funded__js(js_arg_0 : @publication.EffectPreviewIdentity, js_arg_1 : Int, js_arg_2 : FixedArray[@effect.LogicalRequestScope], js_arg_3 : FixedArray[@effect.LogicalItemLocator], js_arg_4 : FixedArray[@effect.EffectDispatchKey], js_arg_5 : FixedArray[@effect.EffectLedgerBasis], js_arg_6 : FixedArray[@effect.EffectLedgerEntry?], js_arg_7 : FixedArray[Bool], js_arg_8 : FixedArray[String?], js_arg_9 : Int, js_arg_10 : Int, js_arg_11 : Int, js_arg_12 : Int, js_arg_13 : Int, js_arg_14 : Int, js_arg_15 : Int) -> @publication.PublicationContract raise NodeHostFailure {
  let js_boundary_export_result = strategy_issue_effect_member_receipt_from_row_partition_funded(js_arg_0, js_arg_1, Array::from_fixed_array(js_arg_2), Array::from_fixed_array(js_arg_3), Array::from_fixed_array(js_arg_4), Array::from_fixed_array(js_arg_5), Array::from_fixed_array(js_arg_6), Array::from_fixed_array(js_arg_7), Array::from_fixed_array(js_arg_8), js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14, js_arg_15)
  js_boundary_export_result
}
