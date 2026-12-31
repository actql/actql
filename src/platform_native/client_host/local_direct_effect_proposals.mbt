///|
priv enum NativeLocalEffectProposalOrigin {
  ModelAcquired(
    @host.ClientEffectModelAcquiredEvidence,
    @host.ClientEffectModelUnitAcquisition,
    @infer.LocalModelUnitObservation,
  )
  CombinedSources(
    @host.ClientEffectDirectSourcesPublication,
    Array[@host.ClientEffectCombinedSourceUnit],
  )
  KeyedSource(@host.ClientEffectKeyedSourceUnit)
  SourceFree(@host.ClientEffectInvocationOriginal)
}

///|
// Caller retention of the original Effect pins/export/projection continuations.
// These carry DATA only. Target observations, Preview, approval and physical
// writes retain their separate original Owners and authorizations.
pub(all) struct NativeLocalEffectProposals {
  inputs : @strategy.CapturedEffectInputs
  bridge_limits : @execution.ManagedPublicationBridgeLimits
  mut construction : NativeLocalEffectCaptureConstruction?
  mut publication_context : (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    @publication.PublicationContract,
  )?
  members : Array[NativeLocalEffectProposalMember]
  unit_results : Array[NativeLocalEffectUnitResult]
  mut invocation : @host.ClientEffectLocalInvocation?
  mut materials : @host.ClientEffectRunMaterials?
  priv mut origin : NativeLocalEffectProposalOrigin?
  // A separate consumer Unit imports the completed Model's Manifest. Its
  // Invocation and scope are distinct from the Model's own input imports.
  mut model_result_import : (
    @host.ClientEffectLocalManifest,
    @host.ClientEffectImportedEvidence,
  )?
  mut _retained_local_manifest : @host.ClientEffectLocalManifest?
  _retained_direct_source_manifests : Array[@host.ClientEffectLocalManifest]
  mut measured_model_capture : Bool
  mut _retained_lookup_dependencies : Array[
    @publication.CapturedEffectDependencyBody,
  ]
  mut _retained_direct_evidence : Array[@host.ClientEffectAcquiredEvidence]
  source_imports : Array[NativeLocalEffectSourceImport]
  mut imports : @host.ClientEffectImportedEvidence?
  import_observations : Array[@host.ClientEffectResultImportObservation]
}

///|
pub(all) struct NativeLocalEffectProposalMember {
  plan : @strategy.CapturedEffectProposalPlan
  mut capture_operation : @local.ClientInstalledEffectOperationBorrow?
  mut _retained_invocation : @host.ClientEffectLocalInvocation?
  mut _retained_capture_issue : @local.ClientInstalledManagedRunIssue?
  mut managed_export : @local.LocalValuesEffectResultExport?
  mut exported : @strategy.CapturedEffectLocalResultExport?
  mut stream : @execution.CompletedOutputExport?
  mut receipt : @execution.CompletedRelationExportReceipt?
  mut snapshot : @execution.CompletedRelationSnapshotPreparation?
  mut _retained_dependency : @host.ClientEffectDependencyCapture?
  mut _retained_definition : @host.ClientEffectLocalResultDefinition?
  mut _retained_artifact : @host.ClientEffectLocalResultArtifact?
  rows : Array[(String, String)]
}

///|
pub fn native_local_effect_proposals(
  inputs : @strategy.CapturedEffectInputs,
  bridge_limits : @execution.ManagedPublicationBridgeLimits,
) -> NativeLocalEffectProposals {
  {
    inputs,
    bridge_limits,
    construction: None,
    publication_context: None,
    members: [],
    unit_results: [],
    invocation: None,
    materials: None,
    origin: None,
    model_result_import: None,
    _retained_local_manifest: None,
    _retained_direct_source_manifests: [],
    measured_model_capture: false,
    _retained_lookup_dependencies: [],
    _retained_direct_evidence: [],
    source_imports: [],
    imports: None,
    import_observations: [],
  }
}

///|
pub fn native_local_effect_proposal_member(
  plan : @strategy.CapturedEffectProposalPlan,
) -> NativeLocalEffectProposalMember {
  {
    plan,
    capture_operation: None,
    _retained_invocation: None,
    _retained_capture_issue: None,
    managed_export: None,
    exported: None,
    stream: None,
    receipt: None,
    snapshot: None,
    _retained_dependency: None,
    _retained_definition: None,
    _retained_artifact: None,
    rows: [],
  }
}

///|
// Retire pure Core child continuations before returning their actual Result
// pins. No file, pending write, Store or physical owner is acknowledged here.
pub fn NativeLocalEffectProposals::close(self : Self) -> Bool {
  // Shared pure dependency aliases retire before their first member capture
  // backing. Physical pins and every partial child still close below through
  // the original owners; clearing metadata is never a physical ACK.
  self.model_result_import = None
  self.origin = None
  self.imports = None
  self.import_observations.clear()
  for source in self.source_imports {
    source.close_export()
  }
  self.source_imports.clear()
  self._retained_local_manifest = None
  self._retained_direct_source_manifests.clear()
  // Direct Effect members borrow their Result owners' retained evidence.
  for entry in self.members {
    entry._retained_artifact = None
    entry._retained_dependency = None
  }
  for result in self.unit_results {
    result.close()
  }
  self.unit_results.clear()
  self._retained_lookup_dependencies.clear()
  self.materials = None
  self.publication_context = None
  self.invocation = None
  self._retained_direct_evidence.clear()
  for entry in self.members {
    if entry.snapshot is Some(snapshot) {
      snapshot.cancel()
      entry.snapshot = None
    }
    entry._retained_definition = None
    @strategy.cancel_captured_effect_proposal_plan(entry.plan)
    if entry.receipt is Some(receipt) {
      @execution.cancel_completed_relation_export_receipt(receipt)
      entry.receipt = None
    }
    if entry.stream is Some(stream) {
      @execution.cancel_completed_output_export(stream)
      entry.stream = None
    }
    if entry.exported is Some(exported) {
      @execution.cancel_completed_result_relation_export(
        @strategy.captured_effect_local_result_export_preparation(exported),
      )
      |> ignore
      entry.exported = None
    }
    if entry.managed_export is Some(exported) {
      exported.close()
      entry.managed_export = None
    }
    entry.rows.clear()
    entry._retained_invocation = None
    if entry.capture_operation is Some(operation) {
      match @local.retire_installed_effect_operation(operation, true) {
        Err(issue) => {
          entry._retained_capture_issue = Some(issue)
          return false
        }
        Ok(false) => return false
        Ok(true) => {
          entry.capture_operation = None
          entry._retained_capture_issue = None
        }
      }
    }
  }
  self.construction = None
  @strategy.release_captured_effect_inputs(self.inputs)
}

///|
// Same capture construction and Result pins, not another execution/resource
// owner. Retain this record before any exporter/issuer can fail.
pub(all) struct NativeLocalEffectUnitResult {
  index : Int32
  mut managed_export : @local.LocalValuesEffectResultExport?
  mut exported : @strategy.CapturedEffectLocalResultExport?
  mut stream : @execution.CompletedOutputExport?
  mut receipt : @execution.CompletedRelationExportReceipt?
  mut snapshot : @execution.CompletedRelationSnapshotPreparation?
  mut _retained_wire : String?
  mut _retained_definition : @host.ClientEffectLocalResultDefinition?
  mut artifact : @host.ClientEffectLocalResultArtifact?
  mut _retained_dependency : @host.ClientEffectDependencyCapture?
}

///|
pub fn native_local_effect_unit_result(
  index : Int32,
) -> NativeLocalEffectUnitResult {
  {
    index,
    managed_export: None,
    exported: None,
    stream: None,
    receipt: None,
    snapshot: None,
    _retained_wire: None,
    _retained_definition: None,
    artifact: None,
    _retained_dependency: None,
  }
}

///|
fn NativeLocalEffectUnitResult::close(self : Self) -> Unit {
  self._retained_dependency = None
  self.artifact = None
  self._retained_definition = None
  self._retained_wire = None
  if self.snapshot is Some(value) {
    value.cancel()
    self.snapshot = None
  }
  if self.receipt is Some(value) {
    @execution.cancel_completed_relation_export_receipt(value)
    self.receipt = None
  }
  if self.stream is Some(value) {
    @execution.cancel_completed_output_export(value)
    self.stream = None
  }
  if self.exported is Some(value) {
    @execution.cancel_completed_result_relation_export(
      @strategy.captured_effect_local_result_export_preparation(value),
    )
    |> ignore
    self.exported = None
  }
  if self.managed_export is Some(value) {
    value.close()
    self.managed_export = None
  }
}

///|
// A caller record on the SAME capture operation, never a Source/Run owner.
// Retain each original before its next fallible constructor or cleanup step.
pub(all) struct NativeLocalEffectSourceImport {
  source : @host.ClientEffectAcquiredEvidence
  artifacts : Array[@host.ClientEffectLocalResultArtifact]
  names : Array[String]
  captures : Array[@host.ClientEffectDependencyCapture]
  mut snapshot : @execution.CompletedRelationSnapshotPreparation?
  mut _snapshot_wire : String?
  mut manifest : @host.ClientEffectLocalManifest?
  mut managed_export : @local.LocalValuesEffectResultExport?
  mut exported : @strategy.CapturedEffectLocalResultExport?
  mut stream : @execution.CompletedOutputExport?
  mut receipt : @execution.CompletedRelationExportReceipt?
}

///|
pub fn NativeLocalEffectSourceImport::close_export(self : Self) -> Unit {
  self._snapshot_wire = None
  if self.snapshot is Some(snapshot) {
    snapshot.cancel()
    self.snapshot = None
  }
  if self.receipt is Some(receipt) {
    // This Source import preserves the receipt's immutable identities and
    // measurements. Only its temporary export had a row/reference view.
    @execution.cancel_completed_relation_export_receipt(
      receipt,
      discard_reference_inventory=true,
    )
    self.receipt = None
  }
  if self.stream is Some(stream) {
    @execution.cancel_completed_output_export(stream)
    self.stream = None
  }
  if self.exported is Some(exported) {
    @execution.cancel_completed_result_relation_export(
      @strategy.captured_effect_local_result_export_preparation(exported),
    )
    |> ignore
    self.exported = None
  }
  if self.managed_export is Some(exported) {
    exported.close()
    self.managed_export = None
  }
}

///|
pub fn native_local_effect_dependency_measurement_bytes(
  max_nodes : Int32,
  max_depth : Int32,
) -> Int64? {
  @encode.hash_writer_construction_inventory(max_nodes, max_depth).bind(inventory => {
    @execution.preparation_representation_cost({
      record_headers: inventory.record_headers,
      reference_slots: inventory.reference_slots,
      scalar_words: inventory.scalar_words,
      owned_utf16_units: inventory.owned_utf16_units,
      owned_wire_bytes: inventory.owned_wire_bytes,
    })
  })
}

///|
/// Borrow the checked File/Values Effect outputs inside their existing Request.
pub(all) struct NativeLocalDirectEffectProposalInputs {
  first : NativeLocalEffectCompilation
  prepared : @host.PreparedClientEffectComputation
  plan : @local.ClientInstalledEffectManagedPlan
  producer : NativeLocalEffectProposalProducer
  direct : NativeLocalFileEffectEvidence
  captured : @strategy.CapturedEffectRunDAG
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue]
  execution : @local.LocalValuesExecution
  acquisition : NativeLocalFileEffectSources
}

///|
pub(all) enum NativeLocalEffectProposalProducer {
  FileRecipes(Array[Array[@execution.ExecutionCapacity]])
  Registered
}

///|
priv enum NativeLocalEffectProposalUnit {
  EffectMembers
  ImportedProducer(@strategy.CapturedEffectResultImport)
}

///|
pub(all) suberror NativeLocalEffectProposalStop {
  Unavailable
  ResultUnavailable
  ImportsUnavailable
  InvocationUnavailable
}

///|
fn[T] Result::require_native_local_effect_proposal(
  self : Result[T, NativeLocalEffectProposalIssue],
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> T raise NativeLocalEffectProposalStop {
  match self {
    Ok(value) => value
    Err(issue) => {
      observe_native_effect_proposal_failure(issue)
      report(issue)
      raise NativeLocalEffectProposalStop::Unavailable
    }
  }
}

///|
/// Pin the original DAG Results and fund their shared inventory before any
/// connector opens a target or constructs its requests.
fn prepare_original_effect_proposal_inputs(
  run : @local.ClientInstalledManagedRun,
  original : NativeLocalDirectEffectProposalInputs,
  max_bytes : Int32,
  registered : Bool,
  published_target_for : (@strategy.CapturedEffectInputs, Int32) -> @strategy.CapturedEffectCommandTarget?,
  retain : (NativeLocalEffectProposals) -> Unit,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (NativeLocalEffectProposals, @host.PublicationOutputExportLimits, Int32) raise NativeLocalEffectProposalStop {
  let { first, prepared, plan, captured, host, .. } = original
  let request = first.request
  let limits = @local.installed_effect_managed_publication_limits(
    run, prepared, request, plan, max_bytes,
  ).unwrap_or_else(() => raise NativeLocalEffectProposalStop::ResultUnavailable)
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ).unwrap_or_else(() => raise NativeLocalEffectProposalStop::ResultUnavailable)
  let bridge = @local_driver.local_publication_bridge_limits(
    installed,
    @strategy.captured_effect_run_dag(captured),
  ).unwrap_or_else(() => raise NativeLocalEffectProposalStop::ResultUnavailable)
  let inputs = @local.pin_installed_effect_sources(
      run,
      prepared,
      request,
      plan,
      captured,
      bridge.entries,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
  let held = native_local_effect_proposals(inputs, bridge)
  retain(held)
  @local.retain_installed_effect_captured_input_inventory(
    run, prepared, request, plan, inputs,
  )
  .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
  .require_native_local_effect_proposal(report)
  let first_input = @strategy.captured_effect_input_at(inputs, 0).unwrap_or_else(() => {
      raise NativeLocalEffectProposalStop::Unavailable
    },
  )
  let unit = @strategy.captured_effect_input_stage(first_input)
  for index in 0..<@strategy.captured_effect_inputs_count(inputs) {
    guard @strategy.captured_effect_input_at(inputs, index) is Some(input) &&
      @strategy.captured_effect_input_stage(input) == unit else {
      raise NativeLocalEffectProposalStop::InvocationUnavailable
    }
    let create_codec = if registered {
      @local.installed_effect_registered_capture_codec(plan, member_index=index).unwrap_or_else(() => {
          raise NativeLocalEffectProposalStop::Unavailable
        },
      )
      |> Some
    } else {
      None
    }
    let proposal = @strategy.prepare_captured_effect_proposal_plan(
        inputs,
        index,
        limits.payload_wire.max_columns,
        @host.client_standard_effect_computation_limits().effects.max_work,
        published_target=published_target_for(inputs, index),
        create_max_fields=create_codec.map(codec => codec.max_nodes),
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
      .require_native_local_effect_proposal(report)
    held.members.push(native_local_effect_proposal_member(proposal))
  }
  (held, limits, unit)
}

///|
// Called in the original retained Request. Each Result is exported once;
// multiple Effect members borrow its exact completed receipt and snapshot.
pub fn prepare_native_local_direct_effect_proposals(
  run : @local.ClientInstalledManagedRun,
  original : NativeLocalDirectEffectProposalInputs,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  retain : (NativeLocalEffectProposals) -> Unit,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  published_target_for~ : (@strategy.CapturedEffectInputs, Int32) -> @strategy.CapturedEffectCommandTarget? = (
    _,
    _,
  ) => None,
) -> (
  NativeLocalEffectProposals,
  @publication.RunEvidenceValue,
  @publication.PublicationContract,
  @host.PublicationOutputExportLimits,
) raise NativeLocalEffectProposalStop {
  let {
    first,
    prepared,
    plan,
    producer,
    direct,
    captured,
    execution,
    acquisition,
    ..
  } = original
  let registered = producer is Registered
  let (held, limits, unit) = prepare_original_effect_proposal_inputs(
    run, original, max_bytes, registered, published_target_for, retain, report,
  )
  guard direct.publication_originals() is Some((observation, invocation)) else {
    raise NativeLocalEffectProposalStop::Unavailable
  }
  let request = first.request
  let bridge = held.bridge_limits
  let inputs = held.inputs
  let wire = limits.payload_wire
  let effect_limits = @host.client_standard_effect_computation_limits().effects
  // The compact Values row bound is independent of the static dependency
  // bodies and the Result Manifest. Use the existing Effect admission policy
  // for those CREATE originals; construction still quotes their actual extent.
  let (metadata_nodes, metadata_depth) = if direct._retained_values_publication
    is Some(_) {
    (effect_limits.max_admission_nodes, effect_limits.max_admission_depth)
  } else {
    (wire.max_nodes, wire.max_depth)
  }
  let construction = if registered {
    NativeLocalEffectCaptureConstruction::registered(
      run, prepared, request, plan, inputs,
    )
  } else {
    guard producer is FileRecipes([recipe, _]) else {
      raise NativeLocalEffectProposalStop::Unavailable
    }
    NativeLocalEffectCaptureConstruction::open_file(
      run,
      prepared,
      request,
      plan,
      held.members[0],
      recipe,
      report,
    )
  }
  held.construction = Some(construction)
  // Keep each original member codec. Only one member projects from the
  // same decoded row at a time, so one maximum funds the serial projection.
  let proposal_wires = Array(capacity=held.members.length())
  let mut projection_workspace = 0L
  for index, selected_member in held.members {
    let proposal = selected_member.plan
    let codec = if registered {
      @local.installed_effect_registered_capture_codec(plan, member_index=index)
    } else {
      None
    }
    let proposal_wire = registered_effect_proposal_wire(
      proposal, wire, codec, max_bytes,
    )
    proposal_wires.push(proposal_wire)
    guard native_local_effect_proposal_projection_workspace(
        proposal, proposal_wire,
      )
      is Some(bytes) else {
      raise NativeLocalEffectProposalStop::Unavailable
    }
    projection_workspace = Int64::max(projection_workspace, bytes)
  }
  let admission = @host.client_effect_allowed_run_admission(first.allowed)
  let (_, policy, _) = @publication.resolve_run_local_result_context(
      admission,
      first.definition,
      invocation,
      observation,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Artifact(Context(issue)))
    .require_native_local_effect_proposal(report)
  let retention = @local.rebind_installed_effect_result_retention(
      run, prepared, request, plan, retention, policy, 16384, 1024, 20,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
    .require_native_local_effect_proposal(report)
  held.publication_context = Some((observation, invocation, retention))
  let materials = first.materials
  held.materials = Some(materials)
  let program = @checked.effect_program_static_checked_computation(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  guard @checked.unit_result_import_count(program, unit) is Some(count) &&
    count <= effect_limits.max_work &&
    @checked.unit_import_cid_count(program, unit) == Some(count) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  let keyed = if direct.keyed_publication is Some((lookup, _, _)) {
    guard @local.installed_effect_keyed_original(run, prepared, request)
      is Ok(original) &&
      @host.client_effect_keyed_cached_dependency_bodies(
        original, lookup, retention,
      )
      is Some(bodies) else {
      raise NativeLocalEffectProposalStop::ImportsUnavailable
    }
    held._retained_lookup_dependencies = bodies
    if count == 0 {
      let source = @local.prepare_installed_effect_keyed_source_unit(
          run, prepared, request, plan, captured, lookup, retention, max_bytes, metadata_nodes,
          metadata_depth,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
        .require_native_local_effect_proposal(report)
      held.origin = Some(KeyedSource(source))
      None
    } else {
      guard direct._retained_publication is Some(_) else {
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
      Some((original, lookup, captured))
    }
  } else {
    None
  }
  let origin = match held.origin {
    Some(origin) => origin
    None =>
      match
        (direct._retained_publication, direct._retained_values_publication) {
        (Some(publication), None) => CombinedSources(publication, [])
        (None, Some(publication)) => SourceFree(publication)
        _ => raise NativeLocalEffectProposalStop::InvocationUnavailable
      }
  }
  held.origin = Some(origin)
  guard @local.prepared_installed_effect_source_occurrences(
      plan, prepared, request,
    )
    is Ok(occurrences) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  if count > 0 {
    let captures = occurrences.map_or(
      0, @host.client_direct_acquisition_occurrence_count,
    )
    guard captures <= effect_limits.max_work &&
      direct.captures.length() == captures &&
      acquisition.input_originals.length() +
      acquisition.restored_queries.length() ==
      captures &&
      first.borrow_file_effect_captured_inputs(
        run,
        acquisition.captured_inputs,
        restored=acquisition.restored_queries,
      )
      is Ok(sources) &&
      sources.length() == captures else {
      raise NativeLocalEffectProposalStop::ImportsUnavailable
    }
    for slot, source in sources {
      let independent_rows = acquisition.input_originals.get(
          slot - acquisition.restored_queries.length(),
        )
        is Some(QueryEffectInput(_, _) | WholeEffectInput(_, _))
      guard occurrences is Some(original) &&
        @host.client_direct_acquisition_occurrence_at(original, slot)
        is Some((stage, _, task)) &&
        stage < unit &&
        physical_equal(source, direct.captures[slot]) &&
        (
          independent_rows ||
          (
            acquisition.restored_queries.get(slot) is Some(saved) &&
            saved.original is Whole(_) &&
            saved.task == task
          ) ||
          @strategy.captured_task_source_original_matches(
            @strategy.captured_effect_run_dag(captured),
            task,
            source,
          )
        ) else {
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
    }
  }
  let has_direct_source = fn(stage : Int32) -> Bool {
    guard occurrences is Some(original) else { return false }
    for slot in 0..<@host.client_direct_acquisition_occurrence_count(original) {
      if @host.client_direct_acquisition_occurrence_at(original, slot)
        is Some((producer, _, _)) &&
        producer == stage {
        return true
      }
    }
    false
  }
  let materialize = fn(
    original_unit : NativeLocalEffectProposalUnit,
  ) -> (@host.ClientEffectLocalManifest, @host.ClientEffectLocalInvocation) raise NativeLocalEffectProposalStop {
    let stage = match original_unit {
      EffectMembers => unit
      ImportedProducer(edge) =>
        @strategy.captured_effect_local_result_stage(
          @strategy.captured_effect_result_import_producer(edge),
        )
    }
    let direct_unit = if origin is CombinedSources(publication, sources) &&
      !(original_unit is EffectMembers && count > 0) &&
      has_direct_source(stage) {
      let combined = @local.prepare_installed_effect_combined_source_unit(
          run, plan, request, publication, stage, retention, 16384, 1024, 20,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
        .require_native_local_effect_proposal(report)
      sources.push(combined)
      Some((publication, combined))
    } else {
      None
    }
    let local_invocation = if origin is KeyedSource(source) {
      @host.client_effect_keyed_source_unit_invocation(source)
    } else if original_unit is EffectMembers && count > 0 {
      let evidence = prepare_native_local_effect_result_imports(
        held,
        prepared,
        unit,
        held.import_observations,
        report,
        keyed~,
      )
      held.imports = Some(evidence)
      @host.client_effect_imported_invocation(evidence)
    } else {
      match direct_unit {
        Some((_, compiled)) =>
          @host.client_effect_combined_source_unit_invocation(compiled)
        None => {
          construction
          .prepare_body_result(
            native_local_effect_invocation_metadata_capacity(),
          )
          .require_native_local_effect_proposal(report)
          let original = match original_unit {
            ImportedProducer(edge) =>
              @host.issue_source_free_effect_dependency_invocation(
                prepared, inputs, edge, 16384, 1024, 20,
              )
            EffectMembers =>
              @host.issue_source_free_captured_client_effect_local_invocation(
                prepared, inputs, 0, 16384, 1024, 20,
              )
          }
          original
          .map_err(issue => {
            NativeLocalEffectProposalIssue::Source(Invocation(issue))
          })
          .require_native_local_effect_proposal(report)
        }
      }
    }
    let provenance : @local.ClientEffectResultProvenance? = match
      (held.imports, direct_unit, origin) {
      (Some(evidence), _, CombinedSources(publication, sources)) =>
        Some(ImportedSources(publication, sources, evidence, retention))
      (Some(evidence), _, SourceFree(publication)) =>
        Some(ImportedResults(publication, evidence, retention))
      (None, Some((publication, combined)), _) =>
        Some(DirectSource(publication, combined))
      _ => None
    }
    let artifacts : Array[@host.ClientEffectLocalResultArtifact] = []
    for index in 0..<@strategy.captured_effect_local_result_count(inputs) {
      let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
      if @strategy.captured_effect_local_result_stage(result) != stage {
        continue
      }
      let borrow = @strategy.captured_effect_local_result_borrow(result)
      // A member can use a different port from the public Result even
      // on the same Stage. Size this capture from its exact borrowed view.
      let limits = if registered {
        guard @local.installed_effect_captured_result_limits(
            plan, borrow, limits,
          )
          is Some(original_limits) else {
          raise NativeLocalEffectProposalStop::ResultUnavailable
        }
        original_limits
      } else {
        limits
      }
      let wire = limits.payload_wire
      if registered {
        @local.reserve_installed_effect_registered_capture_result(
          run, prepared, request, plan, inputs, index, limits,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
        .require_native_local_effect_proposal(report)
      }
      let entry = native_local_effect_unit_result(index)
      held.unit_results.push(entry)
      if !registered {
        let workspace = limits.max_result_workspace_entries
        let rows = @strategy.captured_any_result_borrow_row_count(borrow).unwrap_or(
          workspace,
        )
        construction
        .prepare_body_result(
          native_local_effect_proposal_order_capacity(
            Int32::min(rows, workspace),
          ),
        )
        .require_native_local_effect_proposal(report)
      }
      let exported = if @strategy.captured_any_result_borrow_requires_managed_export(
          borrow,
        ) {
        let managed = execution
          .prepare_effect_result_export(
            captured,
            inputs,
            index,
            bridge.row,
            bridge.entries,
            bridge.name_bytes,
            limits,
            reserve_row_copy=Some((bytes, decoder) => {
              report_native_local_effect_proposal_issue(
                construction.reserve_row_copy(bytes, decoder),
                report,
              )
            }),
          )
          .map_err(issue => NativeLocalEffectProposalIssue::ManagedExport(issue))
          .require_native_local_effect_proposal(report)
        entry.managed_export = Some(managed)
        managed
        .captured_export()
        .unwrap_or_else(() => {
          raise NativeLocalEffectProposalStop::ResultUnavailable
        })
      } else {
        @strategy.start_captured_effect_local_result_export(
          inputs,
          index,
          {
            max_fields: limits.max_result_fields,
            max_mapping_work: limits.max_result_mapping_work,
            max_order_work: limits.max_result_order_work,
            max_workspace_entries: limits.max_result_workspace_entries,
          },
          limits.max_rows,
          limits.values,
          wire,
          limits.logical_wire,
          limits.schema,
          limits.max_batch_bytes,
        )
        .map_err(issue => {
          NativeLocalEffectProposalIssue::ManagedExport(Binding(issue))
        })
        .require_native_local_effect_proposal(report)
      }
      entry.exported = Some(exported)
      let preparation = @strategy.captured_effect_local_result_export_preparation(
        exported,
      )
      let fund_metadata = if registered {
        capacity => construction.prepare_body(report, Some(capacity))
      } else {
        construction.export_metadata_funding(report)
      }
      while !@execution.advance_completed_result_relation_export(
              preparation,
              31,
              before_metadata=Some(fund_metadata),
            )
            .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
            .require_native_local_effect_proposal(report).0 {
        ()
      }
      let stream = @execution.finish_completed_result_relation_export_preparation(
          preparation,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      entry.stream = Some(stream)
      let export_workspace = if registered {
        0L
      } else {
        native_local_effect_open_export_metadata(preparation, stream).require_native_local_effect_proposal(
          report,
        )
      }
      let (before_emit, before_decode, decoded, fund_references) = construction.export_row_funding(
        export_workspace, report,
      )
      // The funded JSON row bounds all decoded UTF-16 keys and values.
      // A per-value text limit cannot bound this aggregate decode.
      while @execution.next_completed_output_export_canonical_row(
              stream,
              wire.max_nodes,
              wire.max_depth,
              wire.max_bytes,
              before_decode=Some(before_decode),
              before_emit=Some(before_emit),
              before_measure=Some(before_emit),
              fund_references=Some(fund_references),
            )
            .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
            .require_native_local_effect_proposal(report)
            is Some((row_index, _, row)) {
        for effect_index, proposal in held.members {
          if @strategy.captured_effect_local_result_matches_member(
              inputs, index, effect_index,
            ) {
            construction.project_proposal_row(
              proposal,
              row_index,
              row,
              proposal_wires[effect_index],
              effect_limits.max_work,
              decoded.val,
              projection_workspace,
              report,
            )
          }
        }
      }
      let (receipt, _) = @execution.finish_completed_relation_export(
          stream,
          before_finish=Some(fund_metadata),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      entry.receipt = Some(receipt)
      if !registered {
        construction
        .retain_export_metadata(preparation, receipt)
        .require_native_local_effect_proposal(report)
      }
      let artifact = if origin is KeyedSource(source) {
        let name = @execution.managed_result_occurrence_name(
          @strategy.captured_any_result_borrow_occurrence(
            @strategy.captured_effect_local_result_borrow(result),
          ),
        )
        let definition = @host.issue_client_effect_local_result_definition(
          prepared, stage, name, 16384, 1024, 20,
        ).unwrap_or_else(() => {
          raise NativeLocalEffectProposalStop::ResultUnavailable
        })
        @local.prepare_installed_effect_keyed_result_artifact(
          run,
          plan,
          request,
          inputs,
          exported,
          source,
          definition,
          receipt,
          admission,
          first.definition,
          invocation,
          observation,
          max_bytes,
          metadata_nodes,
          metadata_depth,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
        .require_native_local_effect_proposal(report)
      } else if provenance is Some(original) {
        @local.prepare_installed_effect_original_result_artifact(
          run, plan, request, inputs, exported, original, receipt, admission, 16384,
          1024, 20,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
        .require_native_local_effect_proposal(report)
      } else {
        construction
        .prepare_body_result(native_local_effect_artifact_metadata_capacity())
        .require_native_local_effect_proposal(report)
        let name = @execution.managed_result_occurrence_name(
          @strategy.captured_any_result_borrow_occurrence(
            @strategy.captured_effect_local_result_borrow(result),
          ),
        )
        let definition = @host.issue_client_effect_local_result_definition(
          prepared, stage, name, 16384, 1024, 20,
        ).unwrap_or_else(() => {
          raise NativeLocalEffectProposalStop::ResultUnavailable
        })
        @host.issue_source_free_exported_client_effect_local_result_artifact(
          prepared,
          inputs,
          exported,
          definition,
          local_invocation,
          receipt,
          retention,
          admission,
          materials.run_definition,
          invocation,
          observation,
          16384,
          1024,
          20,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
        .require_native_local_effect_proposal(report)
      }
      entry.artifact = Some(artifact)
      let (bytes, nodes, _, depth) = @execution.completed_relation_export_snapshot_extent(
          stream, receipt,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      // The Effect can consume a private Result without publishing a
      // Named Result. Fund the private snapshot from its completed export.
      let snapshot_slots = @execution.completed_relation_export_snapshot_workspace_slots(
        receipt, depth,
      )
      let snapshot_capacity = @execution.preparation_representation_cost({
        record_headers: 0L,
        reference_slots: snapshot_slots.to_int64(),
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }).bind(bytes => @execution.execution_capacity(0L, bytes))
      construction
      .prepare_body_result(
        @local.installed_effect_normalized_dependency_capacity(
          Int32::max(1, bytes),
          Int32::max(1, nodes),
          Int32::max(1, depth),
        ).bind(body => {
          snapshot_capacity.bind(work => {
            @execution.add_execution_capacity(body, work)
          })
        }),
      )
      .require_native_local_effect_proposal(report)
      let snapshot = @execution.start_completed_relation_export_snapshot(
          stream,
          receipt,
          wire.max_bytes,
          wire.max_nodes,
          wire.max_depth,
          snapshot_slots,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      entry.snapshot = Some(snapshot)
      while !snapshot
            .advance(256)
            .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
            .require_native_local_effect_proposal(report).0 {
        ()
      }
      let (rows, _) = snapshot
        .finish()
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      snapshot.cancel()
      entry.snapshot = None
      entry._retained_wire = Some(rows)
      let dependency = @host.admit_client_effect_dependency_capture(
          materials,
          inputs,
          artifact,
          index,
          exported,
          receipt,
          rows,
          max_bytes,
          metadata_nodes,
          metadata_depth,
          before_body=Some((bytes, nodes, depth) => {
            construction.prepare_body(
              report,
              @local.installed_effect_canonical_body_capacity(
                bytes, nodes, depth,
              ),
            )
          }),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
        .require_native_local_effect_proposal(report)
      entry._retained_dependency = Some(dependency)
      artifacts.push(artifact)
      for effect_index, proposal in held.members {
        if @strategy.captured_effect_local_result_matches_member(
            inputs, index, effect_index,
          ) {
          if proposal._retained_artifact is Some(_) {
            raise NativeLocalEffectProposalStop::ResultUnavailable
          }
          proposal._retained_invocation = Some(local_invocation)
          proposal._retained_artifact = Some(artifact)
          proposal._retained_dependency = Some(dependency)
        }
      }
    }
    if original_unit is EffectMembers {
      for proposal in held.members {
        guard proposal._retained_artifact is Some(_) else {
          raise NativeLocalEffectProposalStop::ResultUnavailable
        }
        @strategy.finish_captured_effect_proposal_plan(
          proposal.plan,
          proposal.rows.length(),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
        .require_native_local_effect_proposal(report)
      }
    }
    let manifest = @local.prepare_installed_effect_model_unit_manifest(
        run, plan, request, local_invocation, artifacts, max_bytes, metadata_nodes,
        metadata_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
      .require_native_local_effect_proposal(report)
    (manifest, local_invocation)
  }
  // Capture each receiver port once. Reuse a sealed producer only if it is
  // the exact retained Result of this edge, with its original Manifest.
  for port in 0..<count {
    guard held.unit_results.length() <= effect_limits.max_work else {
      raise NativeLocalEffectProposalStop::ImportsUnavailable
    }
    let edge = @strategy.capture_effect_result_import(
        inputs,
        unit,
        port,
        effect_limits.max_work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Capture(issue))
      .require_native_local_effect_proposal(report)
    let retained = held.retained_import_artifact(
      edge,
      unit,
      effect_limits.max_work,
    )
    let (manifest, artifact) = match retained {
      Some(artifact) => {
        guard held._retained_direct_source_manifests
          .iter()
          .find_first(manifest => {
            @host.client_effect_local_manifest_contains_original(
              manifest, artifact,
            )
          })
          is Some(manifest) else {
          raise NativeLocalEffectProposalStop::ImportsUnavailable
        }
        (manifest, artifact)
      }
      None => {
        let (manifest, _) = materialize(ImportedProducer(edge))
        let artifact = held.import_artifact(edge, unit, effect_limits.max_work)
        held._retained_direct_source_manifests.push(manifest)
        (manifest, artifact)
      }
    }
    observe_native_local_effect_result_import(
      held,
      held.import_observations,
      prepared,
      edge,
      manifest,
      artifact,
      report,
    )
  }
  let (manifest, local_invocation) = materialize(EffectMembers)
  held._retained_local_manifest = Some(manifest)
  held.invocation = Some(local_invocation)
  if registered {
    construction
    .yield_returned_workspace()
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
  }
  (held, observation, invocation, limits)
}

///|
fn registered_effect_proposal_wire(
  proposal : @strategy.CapturedEffectProposalPlan,
  wire : @execution.RowWireLimits,
  codec : @source.ParseLimits?,
  max_bytes : Int32,
) -> @execution.RowWireLimits {
  let fields = match
    @strategy.captured_effect_create_proposal_assignment_count(proposal) {
    Some(fields) => Some(fields)
    None => @strategy.captured_effect_command_proposal_field_count(proposal)
  }
  match (codec, fields) {
    (Some(codec), Some(fields)) =>
      {
        ..wire,
        max_columns: fields,
        max_bytes: Int32::min(max_bytes, codec.max_input_bytes),
        max_nodes: codec.max_nodes,
        // The proposed state/value envelope adds one level to the row.
        max_depth: Int32::min(codec.max_depth, wire.max_depth + 1),
      }
    _ => wire
  }
}

///|
fn NativeLocalEffectCaptureConstruction::project_proposal_row(
  self : Self,
  proposal : NativeLocalEffectProposalMember,
  row_index : Int32,
  row : @canonical.CanonicalValue,
  wire : @execution.RowWireLimits,
  max_work : Int32,
  decoded_workspace : Int64,
  projection_workspace : Int64,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectProposalStop {
  self
  .reserve_proposal_projection(decoded_workspace, projection_workspace)
  .require_native_local_effect_proposal(report)
  let before_encode = fn(bytes, nodes, depth, prior) {
    self.prepare_body(
      report,
      native_effect_proposal_write_workspace(
        decoded_workspace, projection_workspace, bytes, nodes, depth, prior,
      ),
    )
  }
  let values = @strategy.project_captured_effect_proposal_row(
      proposal.plan,
      row,
      row_index,
      wire.max_columns,
      max_work,
      wire.max_bytes,
      wire.max_nodes,
      wire.max_depth,
      before_encode=Some(before_encode),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
    .require_native_local_effect_proposal(report)
  self
  .append_proposal_row(proposal.rows, values)
  .require_native_local_effect_proposal(report)
}

///|
fn native_local_effect_proposal_projection_workspace(
  proposal : @strategy.CapturedEffectProposalPlan,
  wire : @execution.RowWireLimits,
) -> Int64? {
  match @strategy.captured_effect_command_proposal_field_count(proposal) {
    Some(fields) => installed_command_projection_workspace(fields, wire)
    None => {
      let geometry = match
        @strategy.captured_effect_create_proposal_assignment_count(proposal) {
        Some(fields) => Some((fields, false))
        None =>
          @strategy.captured_effect_proposal_plan_mapping_geometry(proposal)
      }
      geometry.bind(value => {
        let (fields, literals) = value
        @local.installed_effect_capture_field_projection_workspace(
          fields,
          wire.max_depth,
          literals~,
        ).map(@execution.execution_capacity_execution_bytes)
      })
    }
  }
}

///|
fn installed_command_projection_workspace(
  fields : Int32,
  limits : @execution.RowWireLimits,
) -> Int64? {
  guard @local.installed_effect_capture_field_projection_workspace(
      fields,
      limits.max_depth,
    )
    is Some(projected) &&
    native_effect_proposal_write_workspace(
      0L,
      projected.execution_bytes,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
      limits.max_bytes,
    )
    is Some(encoded) else {
    return None
  }
  // The target writer returns before the argument writer starts. Keep the
  // complete target wire live alongside the second writer and projections.
  Some(encoded.execution_bytes)
}

///|
fn NativeLocalEffectProposals::import_artifact(
  held : Self,
  imported : @strategy.CapturedEffectResultImport,
  unit : Int32,
  max_work : Int32,
) -> @host.ClientEffectLocalResultArtifact raise NativeLocalEffectProposalStop {
  held
  .retained_import_artifact(imported, unit, max_work)
  .unwrap_or_else(() => raise NativeLocalEffectProposalStop::ImportsUnavailable)
}

///|
// Use the actual producer already exported from this capture. It is not an
// Effect member. Its complete Manifest supplies the retained import edge.
fn NativeLocalEffectProposals::retained_import_artifact(
  held : Self,
  imported : @strategy.CapturedEffectResultImport,
  unit : Int32,
  max_work : Int32,
) -> @host.ClientEffectLocalResultArtifact? {
  if held.unit_results.length() > max_work {
    return None
  }
  held.unit_results
  .iter()
  .find_first(entry => {
    @strategy.captured_effect_local_result_at(held.inputs, entry.index)
    .map(producer => {
      @strategy.captured_effect_result_import_matches(
        imported,
        held.inputs,
        unit,
        producer,
      )
    })
    .unwrap_or(false)
  })
  .bind(entry => entry.artifact)
}

///|
fn observe_native_local_effect_result_import(
  held : NativeLocalEffectProposals,
  observations : Array[@host.ClientEffectResultImportObservation],
  prepared : @host.PreparedClientEffectComputation,
  imported : @strategy.CapturedEffectResultImport,
  manifest : @host.ClientEffectLocalManifest,
  artifact : @host.ClientEffectLocalResultArtifact,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectProposalStop {
  guard held.construction is Some(construction) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  let measuring = native_local_effect_dependency_measurement_bytes(1024, 20).unwrap_or_else(() => {
      raise NativeLocalEffectProposalStop::ImportsUnavailable
    },
  )
  construction
  .resize_result(
    construction.recipe,
    construction.retained,
    Int64::max(construction.workspace, measuring),
  )
  .require_native_local_effect_proposal(report)
  let before_body = (_, shape) => {
    let (bytes, nodes, depth) = @encode.construction_geometry_usage(shape)
    construction.prepare_canonical(report, bytes, nodes, depth)
  }
  let observed = @host.issue_client_effect_result_import_observation(
      prepared,
      held.inputs,
      imported,
      manifest,
      artifact,
      16384,
      1024,
      20,
      before_body=Some(before_body),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::ImportObservation(issue))
    .require_native_local_effect_proposal(report)
  observations.push(observed)
}

///|
fn prepare_native_local_effect_result_imports(
  held : NativeLocalEffectProposals,
  prepared : @host.PreparedClientEffectComputation,
  unit : Int32,
  observations : Array[@host.ClientEffectResultImportObservation],
  report : (NativeLocalEffectProposalIssue) -> Unit,
  keyed~ : (
    @host.ClientEffectKeyedOriginal,
    @host.ClientKeyedLookupInput,
    @strategy.CapturedEffectRunDAG,
  )? = None,
) -> @host.ClientEffectImportedEvidence raise NativeLocalEffectProposalStop {
  guard held.construction is Some(construction) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  let before_body = (_, shape) => {
    let (bytes, nodes, depth) = @encode.construction_geometry_usage(shape)
    construction.prepare_canonical(report, bytes, nodes, depth)
  }
  @host.issue_client_effect_imported_evidence(
    prepared,
    held.inputs,
    unit,
    observations,
    16384,
    1024,
    20,
    before_body=Some(before_body),
    keyed~,
  )
  .map_err(issue => NativeLocalEffectProposalIssue::Imports(issue))
  .require_native_local_effect_proposal(report)
}
