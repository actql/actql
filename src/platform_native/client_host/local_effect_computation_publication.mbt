///|
pub(all) suberror NativeLocalEffectComputationIssue {
  Unavailable
  ResultUnavailable
  ProposalUnavailable
}

///|
fn[T] Result::require_native_local_effect_computation(
  self : Result[T, NativeLocalEffectProposalIssue],
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> T raise NativeLocalEffectComputationIssue {
  match self {
    Ok(value) => value
    Err(issue) => {
      report(issue)
      raise NativeLocalEffectComputationIssue::ProposalUnavailable
    }
  }
}

///|
/// All publication inputs remain owned by the entered Effect Request.
pub(all) struct NativeLocalEffectComputationInputs {
  captured : @strategy.CapturedEffectRunDAG
  proposals : NativeLocalEffectProposals
  preview : NativeLocalEffectPreview
  execution : @local.LocalValuesExecution?
  prepared : @host.PreparedClientEffectComputation
  request : @host.ClientRequestIdentity
  plan : @local.ClientInstalledEffectManagedPlan
  model_source_units : Array[NativeLocalEffectModelSourceUnit]
  model_content : @publication.BoundContentGeneration?
}

///|
// Caller-held public evidence and the original bounded export/issuance
// continuations. They reuse the same captured Run and grant no durable save,
// waiting, approval, mutation or physical cleanup acknowledgement.
pub struct NativeLocalEffectComputation {
  outputs : Array[@host.PublicationOutputExport]
  managed_outputs : Array[@local.LocalValuesResultExport]
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  snapshots : Array[@publication.CapturedResultSnapshot]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  schema_wires : Array[String]
  codec_cids : Array[String]
  mut _retained_manifest : @publication.PublicationContract?
  mut _retained_receipt : @publication.PublicationContract?
  mut issuer : @publication.CapturedRunIssuancePreparation?
  mut _retained_prepared_capture : @publication.PreparedCapturedEffectRun?
}

///|
pub fn build_native_local_effect_computation(
  original : NativeLocalEffectComputationInputs,
  limits : @host.PublicationOutputExportLimits,
  max_bytes : Int32,
  retain : (NativeLocalEffectComputation) -> Unit,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  managed_run~ : @local.ClientInstalledManagedRun? = None,
) -> Unit raise NativeLocalEffectComputationIssue {
  let { captured, proposals, preview, execution, prepared, request, plan, .. } = original
  guard proposals.origin is Some(origin) &&
    proposals.materials is Some(materials) &&
    preview._retained_dependency_inventory is Some(inventory) &&
    proposals.construction is Some(construction) else {
    raise NativeLocalEffectComputationIssue::Unavailable
  }
  let direct = match origin {
    ModelAcquired(_, _, _) => false
    CombinedSources(_, units) => {
      guard !units.is_empty() else {
        raise NativeLocalEffectComputationIssue::Unavailable
      }
      true
    }
    KeyedSource(_) | SourceFree(_) => true
  }
  let generation = match origin {
    SourceFree(publication) =>
      @host.client_effect_invocation_original_content(publication)
    CombinedSources(publication, _) =>
      @host.client_effect_direct_sources_content(publication)
    ModelAcquired(_, _, _) => original.model_content
    KeyedSource(_) => None
  }
  let content_generations = match generation {
    None => []
    Some(original) => [original]
  }
  let wire = limits.payload_wire
  let policy = @host.client_standard_effect_computation_limits()
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  if direct {
    // Dependency construction returned its scratch. Re-enter the original
    // capture workspace before issuing the public receipt and snapshot.
    construction
    .resize_result(
      construction.recipe,
      construction.retained,
      construction.workspace,
    )
    .require_native_local_effect_computation(report)
  }
  let held : NativeLocalEffectComputation = {
    outputs: [],
    managed_outputs: [],
    definitions: [],
    artifacts: [],
    snapshots: [],
    derivations: [],
    orderings: [],
    retentions: [],
    schema_wires: [],
    codec_cids: [],
    _retained_manifest: None,
    _retained_receipt: None,
    issuer: None,
    _retained_prepared_capture: None,
  }
  retain(held)
  let run = @strategy.captured_effect_run_dag(captured)
  // A measured Model proposal already completed and retained the same
  // exports for its members and other Unit Results. Reuse those pins and
  // receipts under the original public limits instead of copying rows again.
  let measured_capture = proposals.measured_model_capture
  let reuse_original_exports = direct || measured_capture
  let bridge = proposals.bridge_limits
  let row = bridge.row
  for
    index in 0..<@strategy.graph_result_count(@strategy.captured_dag_graph(run)) {
    if reuse_original_exports {
      let selected = original.public_result_at(materials, index)
      guard selected.exported is Some(original) &&
        selected.stream is Some(stream) &&
        selected.receipt is Some(receipt) else {
        raise NativeLocalEffectComputationIssue::ResultUnavailable
      }
      let output = @host.borrow_captured_effect_result_publication_export(
          captured,
          proposals.inputs,
          index,
          original,
          stream,
          receipt,
          limits,
          producer=selected.producer.map(_ => selected.artifact),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
        .require_native_local_effect_computation(report)
      held.outputs.push(output)
      continue
    }
    guard execution is Some(execution) else {
      raise NativeLocalEffectComputationIssue::ResultUnavailable
    }
    let output = execution
      .prepare_captured_result_export(
        run,
        index,
        row,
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
      .map_err(issue => {
        NativeLocalEffectProposalIssue::ManagedPublicExport(issue)
      })
      .require_native_local_effect_computation(report)
    held.managed_outputs.push(output)
    held.outputs.push(output.output_export())
  }
  for index, output in held.outputs {
    let selected = original.public_result_at(materials, index)
    let original = selected.artifact
    if selected.producer is Some(_) {
      @host.bind_client_effect_unit_artifact_run_context(
        materials.prepared,
        proposals.inputs,
        original,
        @host.client_effect_allowed_run_admission(materials.allowed),
        materials.run_definition,
        preview._retained_invocation,
        preview._retained_observation,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
      .require_native_local_effect_computation(report)
    }
    let imported_refs = imported => {
      @host.client_effect_imported_result_evidence_refs(
        materials,
        proposals.inputs,
        imported,
        preview._retained_invocation,
        preview._retained_observation,
        @host.client_effect_local_result_retention(original),
        result=Some((original, index)),
      )
    }
    let (computation, relations, scope, data_policy, authority) = (match
        origin {
        ModelAcquired(_, _, _) if selected.producer
          is Some(AcquiredSource(combined)) =>
          @host.client_effect_combined_source_public_result_evidence_refs(
            materials,
            proposals.inputs,
            combined,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        ModelAcquired(_, _, _) if selected.producer
          is Some(CompletedModel(_, prior)) =>
          @host.client_effect_model_public_result_evidence_refs(
            materials,
            proposals.inputs,
            prior,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        ModelAcquired(_, _, _) if proposals.model_result_import
          is Some((_, imported)) &&
          physical_equal(
            @host.client_effect_local_artifact_invocation(original),
            @host.client_effect_imported_invocation(imported),
          ) => imported_refs(imported)
        ModelAcquired(acquired, _, _) =>
          @host.client_effect_model_public_result_evidence_refs(
            materials,
            proposals.inputs,
            acquired,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        CombinedSources(_, combined) if proposals.imports is Some(imported) => {
          let retention = @host.client_effect_local_result_retention(original)
          if @host.client_effect_imported_matches_direct_source_units(
              imported,
              combined,
              retention,
              preview._retained_invocation,
              preview._retained_observation,
            ) {
            imported_refs(imported)
          } else {
            Err(ForeignOwner)
          }
        }
        CombinedSources(_, [combined]) =>
          @host.client_effect_combined_source_public_result_evidence_refs(
            materials,
            proposals.inputs,
            combined,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        KeyedSource(source) =>
          @host.client_effect_keyed_source_public_result_evidence_refs(
            materials,
            proposals.inputs,
            source,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        SourceFree(_) if proposals.imports is Some(imported) &&
          physical_equal(
            @host.client_effect_local_artifact_invocation(original),
            @host.client_effect_imported_invocation(imported),
          ) => imported_refs(imported)
        SourceFree(publication) =>
          native_local_values_effect_result_evidence(
            materials, original, publication, preview,
          )
        CombinedSources(_, _) => Err(ForeignOwner)
      })
      .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
      .require_native_local_effect_computation(report)
    if !reuse_original_exports {
      while true {
        match
          output
          .next()
          .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
          .require_native_local_effect_computation(report) {
          Some(_) => ()
          None => break
        }
      }
      output
      .finish()
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report)
      |> ignore
    }
    output
    .issue_result_evidence(
      computation, relations, scope, data_policy, authority, max_bytes, max_nodes,
      max_depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
    .require_native_local_effect_computation(report)
    |> ignore
    held.definitions.push(
      output
      .definition()
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
    held.artifacts.push(
      output
      .issue_artifact(
        preview._retained_invocation,
        @host.client_effect_local_result_retention(original),
        max_bytes,
        max_nodes,
        max_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
    // Retain the actual public Result occurrence evidence before its
    // original local artifact/export can retire. Cold publication borrows
    // these exact bodies; Preview rows never issue replacement evidence.
    held.derivations.push(
      output
      .derivation()
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
    held.orderings.push(
      output
      .ordering()
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
    held.retentions.push(@host.client_effect_local_result_retention(original))
    held.schema_wires.push(
      output
      .result_schema_wire()
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
    held.codec_cids.push(
      output
      .codec_contract_cid()
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
    held.snapshots.push(
      output
      .admit_captured_snapshot(max_bytes, max_nodes, max_depth)
      .map_err(issue => NativeLocalEffectProposalIssue::PublicExport(issue))
      .require_native_local_effect_computation(report),
    )
  }
  let receipt = issue_native_local_effect_publication_records(
      materials,
      preview._retained_invocation,
      preview._retained_observation,
      held.definitions,
      held.artifacts,
      preview._retained_source_observations,
      preview._retained_models,
      max_bytes,
      max_nodes,
      max_depth,
      manifest => held._retained_manifest = Some(manifest),
      content_generations~,
      fund=if measured_capture {
        Some(capacity => construction.prepare_body(report, capacity))
      } else {
        None
      },
    )
    .map_err(issue => {
      match issue {
        Manifest(original) =>
          NativeLocalEffectProposalIssue::PublicManifest(original)
        Normalization(original) => PublicNormalization(original)
        Bindings(original) => PublicBindings(original)
        Receipt(original) => PublicReceipt(original)
      }
    })
    .require_native_local_effect_computation(report)
  let manifest = held._retained_manifest.unwrap()
  held._retained_receipt = Some(receipt)
  if direct {
    guard managed_run is Some(managed) else {
      raise NativeLocalEffectComputationIssue::Unavailable
    }
    issue_native_local_direct_effect_capture(
      prepared,
      request,
      plan,
      managed,
      proposals,
      construction,
      materials,
      preview,
      inventory,
      held,
      content_generations,
      wire.max_columns,
      policy.effects.max_work,
      max_bytes,
      max_nodes,
      max_depth,
      report,
    )
    return
  }
  let issuer = if measured_capture {
    guard preview._retained_dependency_geometry is Some(geometry) else {
      report(CapturedSource(CaptureIssuanceEncoding))
      raise NativeLocalEffectComputationIssue::Unavailable
    }
    native_local_measured_effect_capture(
      construction,
      materials,
      proposals.inputs,
      preview,
      held,
      inventory,
      geometry,
      content_generations,
      wire.max_columns,
      policy.effects.max_work,
      max_bytes,
      max_nodes,
      max_depth,
      limits.max_result_workspace_entries,
      report,
    )
  } else {
    guard content_generations.is_empty() else {
      raise NativeLocalEffectComputationIssue::Unavailable
    }
    @host.prepare_client_effect_captured_run(
      materials,
      proposals.inputs,
      preview.inputs,
      preview.proofs,
      preview._retained_invocation,
      held.definitions,
      held.artifacts,
      manifest,
      receipt,
      held.snapshots,
      preview._retained_captured_sources,
      preview._retained_local_sources,
      inventory,
      preview._retained_authoring,
      wire.max_columns,
      policy.effects.max_work,
      max_bytes,
      max_nodes,
      max_depth,
      limits.max_result_workspace_entries,
      models=preview._retained_models,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PublicCapture(issue))
    .require_native_local_effect_computation(report)
  }
  held.issuer = Some(issuer)
  while !issuer
        .advance(64)
        .map_err(issue => NativeLocalEffectProposalIssue::CapturedSource(issue))
        .require_native_local_effect_computation(report).0 {
    ()
  }
  // Retain the same admitted capture as the installed dependency owner.
  // The Model constructor still owns the workspace for the inventory check.
  let captured = issuer
    .finish()
    .map_err(issue => NativeLocalEffectProposalIssue::CapturedSource(issue))
    .require_native_local_effect_computation(report)
  guard @publication.bind_prepared_captured_effect_run(captured, inventory)
    is Ok(original) else {
    report(CapturedSource(CaptureIssuanceEncoding))
    raise NativeLocalEffectComputationIssue::ProposalUnavailable
  }
  held._retained_prepared_capture = Some(original)
}

///|
fn native_local_values_effect_result_evidence(
  materials : @host.ClientEffectRunMaterials,
  artifact : @host.ClientEffectLocalResultArtifact,
  publication : @host.ClientEffectInvocationOriginal,
  preview : NativeLocalEffectPreview,
) -> Result[
  (String, Array[String], String, String, String),
  @host.ClientEffectLocalResultArtifactIssue,
] {
  guard @host.client_effect_source_free_result_original_scope(
      artifact, publication,
    )
    is Some(scope) &&
    physical_equal(
      preview._retained_observation,
      @host.client_effect_invocation_original_observation(publication),
    ) &&
    physical_equal(
      preview._retained_invocation,
      @host.client_effect_invocation_original_invocation(publication),
    ) else {
    return Err(ForeignInvocation)
  }
  let inputs = match
    @host.client_effect_invocation_original_content(publication) {
    None => []
    Some(original) => {
      guard @publication.bound_content_generation_input_relation_cid(original)
        is Some(input) else {
        return Err(ForeignInvocation)
      }
      [input]
    }
  }
  @publication.resolve_run_local_result_evidence_refs(
    @host.client_effect_allowed_run_admission(materials.allowed),
    materials.run_definition,
    preview._retained_invocation,
    preview._retained_observation,
    @host.client_effect_local_result_retention(artifact),
  )
  .map_err(issue => @host.ClientEffectLocalResultArtifactIssue::Context(issue))
  .map(value => {
    (
      @publication.publication_contract_identity(
        @host.client_effect_compilation_compiled_plan(materials.compilation),
      ),
      inputs,
      @publication.publication_contract_identity(scope),
      value.1,
      value.2,
    )
  })
}

///|
fn native_local_effect_capture_fixed_slots(
  held : NativeLocalEffectComputation,
  preview : NativeLocalEffectPreview,
  content_generations : Array[@publication.BoundContentGeneration],
  members : Int32,
) -> Int64 {
  held.definitions.length().to_int64() +
  held.artifacts.length().to_int64() +
  held.snapshots.length().to_int64() +
  preview._retained_captured_sources.length().to_int64() +
  preview._retained_local_sources.length().to_int64() +
  content_generations.length().to_int64() +
  2L * members.to_int64()
}

///|
fn collect_native_local_effect_capture_plan_wires(
  construction : NativeLocalEffectCaptureConstruction,
  materials : @host.ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  preview : NativeLocalEffectPreview,
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (Array[String], Array[String]) raise NativeLocalEffectComputationIssue {
  let names : Array[String] = []
  let wires : Array[String] = []
  @host.visit_client_effect_captured_plan_wires(
    materials,
    inputs,
    preview.inputs,
    preview.proofs,
    preview._retained_invocation,
    max_fields,
    max_work,
    max_bytes,
    max_nodes,
    max_depth,
    (name, wire) => {
      names.push(name)
      wires.push(wire)
    },
    before_wire=Some((bytes, nodes, depth) => {
      construction.prepare_body(
        report,
        native_local_effect_plan_wire_capacity(bytes, nodes, depth),
      )
    }),
  )
  .map_err(issue => NativeLocalEffectProposalIssue::PublicCapture(issue))
  .require_native_local_effect_computation(report)
  (names, wires)
}

///|
// Retain the checked Model computation's typed inputs and private plan on
// its original capture operation. No installed direct-Source publication
// binding or second dependency owner is needed for this path.
fn native_local_measured_effect_capture(
  construction : NativeLocalEffectCaptureConstruction,
  materials : @host.ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  preview : NativeLocalEffectPreview,
  held : NativeLocalEffectComputation,
  inventory : @publication.CapturedEffectDependencyInventory,
  geometry : @encode.EncodingConstructionGeometry,
  content_generations : Array[@publication.BoundContentGeneration],
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @publication.CapturedRunIssuancePreparation raise NativeLocalEffectComputationIssue {
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let members = @publication.effect_preview_member_count(identity)
  let slots = native_local_effect_capture_fixed_slots(
      held, preview, content_generations, members,
    ) +
    preview._retained_models.length().to_int64()
  let fixed = if slots <= 2147483647L {
    @local.installed_effect_dependency_fixed_capacity(
      slots.to_int(),
      0,
      max_depth,
    )
  } else {
    None
  }
  construction
  .prepare_body_result(fixed)
  .require_native_local_effect_computation(report)
  let (names, wires) = collect_native_local_effect_capture_plan_wires(
    construction, materials, inputs, preview, max_fields, max_work, max_bytes, max_nodes,
    max_depth, report,
  )
  let plan = @publication.prepare_original_effectful_capture_plan(
    materials.run_definition,
    preview._retained_invocation,
    held.definitions,
    held.artifacts,
    held._retained_manifest.unwrap(),
    held._retained_receipt.unwrap(),
    held.snapshots,
    preview._retained_captured_sources,
    preview._retained_local_sources,
    [],
    preview._retained_authoring,
    preview._retained_models,
    identity,
    names,
    wires,
    inventory,
    geometry,
    content_generations,
    max_bytes,
    max_nodes,
    max_depth,
    _ => true,
    original_limits=Some((max_bytes, max_nodes, max_depth, max_workspace)),
  ).unwrap_or_else(() => {
    report(CapturedSource(CaptureIssuanceEncoding))
    raise NativeLocalEffectComputationIssue::Unavailable
  })
  defer @publication.cancel_capture_construction_plan(plan)
  construction
  .prepare_body_result(
    @local.installed_effect_capture_constructor_capacity(
      plan,
      @publication.captured_effect_dependency_inventory_count(inventory),
      preview._retained_captured_sources.length(),
      preview._retained_local_sources.length(),
      0,
      members,
      content_generations.length(),
      wires,
      max_bytes,
      max_nodes,
      max_depth,
      _ => true,
    ),
  )
  .require_native_local_effect_computation(report)
  @publication.start_planned_captured_run(plan).unwrap_or_else(() => {
    report(CapturedSource(CaptureIssuanceEncoding))
    raise NativeLocalEffectComputationIssue::Unavailable
  })
}

///|
// Borrow the original export and receipt. No pin or ownership changes hands.
priv struct NativeLocalEffectPublicResult {
  artifact : @host.ClientEffectLocalResultArtifact
  exported : @strategy.CapturedEffectLocalResultExport?
  stream : @execution.CompletedOutputExport?
  receipt : @execution.CompletedRelationExportReceipt?
  producer : NativeEffectModelUnitOriginal?
}

///|
// The public output and its evidence must borrow the same checked Result.
// Earlier Units still own their pins, receipts and Invocation. Their local
// indices are not indices in the final Effect's Result array.
fn NativeLocalEffectComputationInputs::public_result_at(
  self : Self,
  materials : @host.ClientEffectRunMaterials,
  index : Int32,
) -> NativeLocalEffectPublicResult raise NativeLocalEffectComputationIssue {
  let proposals = self.proposals
  let matches = fn(artifact) {
    @host.client_effect_local_result_artifact_matches_public_result(
      materials.prepared,
      proposals.inputs,
      artifact,
      index,
    )
  }
  if proposals.origin is Some(ModelAcquired(_, _, _)) {
    for proposal in proposals.members {
      if proposal._retained_artifact is Some(artifact) && matches(artifact) {
        return {
          artifact,
          exported: proposal.exported,
          stream: proposal.stream,
          receipt: proposal.receipt,
          producer: None,
        }
      }
    }
  }
  let find = fn(entries : Array[NativeLocalEffectUnitResult], producer) {
    for entry in entries {
      if entry.artifact is Some(artifact) && matches(artifact) {
        return Some(NativeLocalEffectPublicResult::{
          artifact,
          exported: entry.exported,
          stream: entry.stream,
          receipt: entry.receipt,
          producer,
        })
      }
    }
    None
  }
  if find(proposals.unit_results, None) is Some(result) {
    return result
  }
  if proposals.origin is Some(ModelAcquired(_, _, _)) {
    for unit in self.model_source_units {
      if unit.original is Some(producer) &&
        @strategy.captured_effect_local_unit_inputs_match_inputs(
          unit.inputs,
          proposals.inputs,
        ) &&
        find(unit.results, Some(producer)) is Some(result) {
        return result
      }
    }
  }
  raise NativeLocalEffectComputationIssue::ResultUnavailable
}

///|
fn issue_native_local_direct_effect_capture(
  prepared : @host.PreparedClientEffectComputation,
  request : @host.ClientRequestIdentity,
  plan : @local.ClientInstalledEffectManagedPlan,
  run : @local.ClientInstalledManagedRun,
  proposals : NativeLocalEffectProposals,
  construction : NativeLocalEffectCaptureConstruction,
  materials : @host.ClientEffectRunMaterials,
  preview : NativeLocalEffectPreview,
  inventory : @publication.CapturedEffectDependencyInventory,
  held : NativeLocalEffectComputation,
  content_generations : Array[@publication.BoundContentGeneration],
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectComputationIssue {
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let slots = native_local_effect_capture_fixed_slots(
    held,
    preview,
    content_generations,
    @publication.effect_preview_member_count(identity),
  )
  if slots > 2147483647L {
    report(Managed(InsufficientCapacity))
    raise NativeLocalEffectComputationIssue::Unavailable
  }
  construction
  .yield_operation_workspace()
  .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
  .require_native_local_effect_computation(report)
  @local.reserve_installed_effect_dependency_capture(
    run,
    prepared,
    request,
    plan,
    materials.run_definition,
    preview._retained_invocation,
    slots.to_int(),
  )
  .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
  .require_native_local_effect_computation(report)
  construction
  .resize_result(
    construction.recipe,
    construction.retained,
    construction.workspace,
  )
  .require_native_local_effect_computation(report)
  let (names, wires) = collect_native_local_effect_capture_plan_wires(
    construction,
    materials,
    proposals.inputs,
    preview,
    max_fields,
    max_work,
    max_bytes,
    max_nodes,
    max_depth,
    report,
  )
  construction
  .yield_operation_workspace()
  .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
  .require_native_local_effect_computation(report)
  let issuer = @local.begin_installed_effect_dependency_capture(
      run,
      prepared,
      request,
      plan,
      materials.run_definition,
      preview._retained_invocation,
      held.definitions,
      held.artifacts,
      held._retained_manifest.unwrap(),
      held._retained_receipt.unwrap(),
      held.snapshots,
      preview._retained_captured_sources,
      preview._retained_local_sources,
      [],
      preview._retained_authoring,
      [],
      identity,
      names,
      wires,
      @publication.captured_effect_dependency_inventory_json(inventory),
      content_generations,
      max_bytes,
      max_nodes,
      max_depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_computation(report)
  // The installed owner retains this same issuer and the captured plan inputs.
  // Every advance rechecks the owner and charges the original Work inventory.
  while !@local.advance_installed_effect_dependency_capture(
          run, prepared, request, plan, issuer, 64,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
        .require_native_local_effect_computation(report) {
    ()
  }
  let captured = @local.finish_installed_effect_dependency_capture(
      run, prepared, request, plan, issuer,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_computation(report)
  held._retained_prepared_capture = Some(captured)
}

///|
pub fn NativeLocalEffectComputation::close(self : Self) -> Unit {
  if self.issuer is Some(issuer) {
    issuer.cancel()
    self.issuer = None
  }
  self._retained_prepared_capture = None
  for output in self.outputs {
    output.cancel()
  }
  for output in self.managed_outputs {
    output.close()
  }
}
