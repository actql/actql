///|
// Caller-held public evidence and the original bounded export/issuance
// continuations. They reuse the same captured Run and grant no durable save,
// waiting, approval, mutation or physical cleanup acknowledgement.
priv struct LocalNativeMockEffectComputation {
  outputs : Array[@run_host.PublicationOutputExport]
  managed_outputs : Array[@local_values.LocalValuesResultExport]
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
  mut _retained_captured : @publication.PublicationContract?
}

///|
fn LocalCommandBusinessPreparation::prepare_mock_effect_computation(
  self : Self,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) else {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  let max_bytes = native_mock_effect_record_bytes(installation)
  self.original.with_business_request(self.capture, () => {
    let limits : @run_host.PublicationOutputExportLimits = match
      state.first._retained_models.get(0) {
      Some(model) => {
        let limits = model._retained_limits
        let wire = limits.identity.wire
        {
          max_result_fields: wire.max_columns,
          max_result_mapping_work: wire.max_order_work,
          max_result_order_work: wire.max_order_work,
          max_result_workspace_entries: limits.output_workspace,
          max_rows: limits.output_rows,
          values: limits.output_values,
          payload_wire: wire,
          logical_wire: limits.identity.logical_wire,
          schema: limits.identity.schema,
          max_batch_bytes: Int32::min(wire.max_bytes, 16384),
        }
      }
      None => {
        guard business.request_run is Some(run) else {
          stop("LocalOriginalEffectComputationUnavailable")
        }
        @local_values.installed_effect_managed_publication_limits(
          run,
          state._retained_prepared,
          state.first.request,
          state._retained_plan,
          max_bytes,
        ).unwrap_or_else(() => stop("LocalOriginalEffectComputationUnavailable"))
      }
    }
    state.build_mock_effect_computation(
      limits,
      max_bytes,
      issue => {
        self.original.retain_primary(CommandBusinessEffectProposals(issue))
      },
      managed_run=business.request_run,
    )
  })
}

///|
fn LocalNativeMockEffectPlan::build_mock_effect_computation(
  state : Self,
  limits : @run_host.PublicationOutputExportLimits,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
  managed_run~ : @local_values.ClientInstalledManagedRun? = None,
) -> Unit raise ClientStop {
  let values_publication = state.direct_sources.bind(value => {
    value._retained_values_publication
  })
  guard state.effect_capture is Some(captured) &&
    state.proposals is Some(proposals) &&
    proposals.materials is Some(materials) &&
    (
      proposals.acquired is Some(_) ||
      proposals._retained_combined_source_unit is Some(_) ||
      values_publication is Some(_)
    ) &&
    state.preview is Some(preview) &&
    preview._retained_dependency_inventory is Some(inventory) &&
    state.suffix is Some(execution) &&
    proposals.construction is Some(construction) &&
    state.computation is None else {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  let wire = limits.payload_wire
  let policy = @run_host.client_standard_effect_computation_limits()
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  let direct = proposals._retained_combined_source_unit is Some(_) ||
    values_publication is Some(_)
  if direct {
    // Dependency construction returned its scratch. Re-enter the original
    // capture workspace before issuing the public receipt and snapshot.
    construction
    .resize_result(
      construction.recipe,
      construction.retained,
      construction.workspace,
    )
    .native_effect_proposal_with_cause(report)
  }
  let held : LocalNativeMockEffectComputation = {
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
    _retained_captured: None,
  }
  state.computation = Some(held)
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
      guard proposals.original_public_result_export(materials, index)
        is Some((original, stream, receipt)) else {
        stop("LocalOriginalEffectComputationResultUnavailable")
      }
      let output = @run_host.borrow_captured_effect_result_publication_export(
          captured,
          proposals.inputs,
          index,
          original,
          stream,
          receipt,
          limits,
        )
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::PublicExport(issue)
        })
        .native_effect_proposal_with_cause(report)
      held.outputs.push(output)
      continue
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
          construction
          .reserve_row_copy(bytes, decoder)
          .report_native_local_effect_proposal_issue(report)
        }),
      )
      .map_err(issue => {
        LocalNativeMockEffectProposalIssue::ManagedPublicExport(issue)
      })
      .native_effect_proposal_with_cause(report)
    held.managed_outputs.push(output)
    held.outputs.push(output.output_export())
  }
  for index, output in held.outputs {
    // Public Named Results include the complete Unit, including
    // Results outside the Effect members. Select by the same checked
    // occurrence; neither equal rows nor an export failure chooses a source.
    let consumed = proposals.members
      .iter()
      .find_first(entry => {
        entry._retained_artifact
        .map(artifact => {
          @run_host.client_effect_local_result_artifact_matches_public_result(
            materials.prepared,
            proposals.inputs,
            artifact,
            index,
          )
        })
        .unwrap_or(false)
      })
      .bind(entry => entry._retained_artifact)
    let original = match consumed {
      Some(artifact) => artifact
      None =>
        proposals.unit_results
        .iter()
        .find_first(entry => {
          entry.artifact
          .map(artifact => {
            @run_host.client_effect_local_result_artifact_matches_public_result(
              materials.prepared,
              proposals.inputs,
              artifact,
              index,
            )
          })
          .unwrap_or(false)
        })
        .bind(entry => entry.artifact)
        .unwrap_or_else(() => {
          stop("LocalOriginalEffectComputationResultUnavailable")
        })
    }
    let (computation, relations, scope, data_policy, authority) = (match
        (proposals.acquired, proposals._retained_combined_source_unit) {
        (Some(acquired), None) =>
          @run_host.client_effect_model_public_result_evidence_refs(
            materials,
            proposals.inputs,
            acquired,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        (None, Some(combined)) if proposals.imports is Some(imported) => {
          let retention = @run_host.client_effect_local_result_retention(
            original,
          )
          if @run_host.client_effect_imported_matches_direct_source_unit(
              imported,
              combined,
              retention,
              preview._retained_invocation,
              preview._retained_observation,
            ) {
            @run_host.client_effect_imported_result_evidence_refs(
              materials,
              proposals.inputs,
              imported,
              preview._retained_invocation,
              preview._retained_observation,
              retention,
            )
          } else {
            Err(ForeignOwner)
          }
        }
        (None, Some(combined)) =>
          @run_host.client_effect_combined_source_public_result_evidence_refs(
            materials,
            proposals.inputs,
            combined,
            original,
            index,
            preview._retained_invocation,
            preview._retained_observation,
          )
        (None, None) if values_publication is Some(publication) =>
          native_mock_values_public_result_evidence(
            materials, original, publication, preview,
          )
        _ => Err(ForeignOwner)
      })
      .map_err(issue => LocalNativeMockEffectProposalIssue::Artifact(issue))
      .native_effect_proposal_with_cause(report)
    if !reuse_original_exports {
      while true {
        match
          output
          .next()
          .map_err(issue => {
            LocalNativeMockEffectProposalIssue::PublicExport(issue)
          })
          .native_effect_proposal_with_cause(report) {
          Some(_) => ()
          None => break
        }
      }
      output
      .finish()
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report)
      |> ignore
    }
    output
    .issue_result_evidence(
      computation, relations, scope, data_policy, authority, max_bytes, max_nodes,
      max_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
    .native_effect_proposal_with_cause(report)
    |> ignore
    held.definitions.push(
      output
      .definition()
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
    held.artifacts.push(
      output
      .issue_artifact(
        preview._retained_invocation,
        @run_host.client_effect_local_result_retention(original),
        max_bytes,
        max_nodes,
        max_depth,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
    // Retain the actual public Result occurrence evidence before its
    // original local artifact/export can retire. Cold publication borrows
    // these exact bodies; Preview rows never issue replacement evidence.
    held.derivations.push(
      output
      .derivation()
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
    held.orderings.push(
      output
      .ordering()
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
    held.retentions.push(
      @run_host.client_effect_local_result_retention(original),
    )
    held.schema_wires.push(
      output
      .result_schema_wire()
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
    held.codec_cids.push(
      output
      .codec_contract_cid()
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
    held.snapshots.push(
      output
      .admit_captured_snapshot(max_bytes, max_nodes, max_depth)
      .map_err(issue => LocalNativeMockEffectProposalIssue::PublicExport(issue))
      .native_effect_proposal_with_cause(report),
    )
  }
  let receipt = @local_host.issue_native_local_effect_publication_records(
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
      fund=if measured_capture {
        Some(capacity => {
          construction
          .prepare_body_result(capacity)
          .report_native_local_effect_proposal_issue(report)
        })
      } else {
        None
      },
    )
    .map_err(issue => {
      match issue {
        Manifest(original) =>
          LocalNativeMockEffectProposalIssue::PublicManifest(original)
        Normalization(original) => PublicNormalization(original)
        Bindings(original) => PublicBindings(original)
        Receipt(original) => PublicReceipt(original)
      }
    })
    .native_effect_proposal_with_cause(report)
  let manifest = held._retained_manifest.unwrap()
  held._retained_receipt = Some(receipt)
  if direct {
    guard managed_run is Some(managed) else {
      stop("LocalOriginalEffectComputationUnavailable")
    }
    state.issue_direct_mock_effect_capture(
      managed,
      proposals,
      construction,
      materials,
      preview,
      inventory,
      held,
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
      stop("LocalOriginalEffectComputationUnavailable")
    }
    native_mock_effect_measured_capture(
      construction,
      materials,
      proposals.inputs,
      preview,
      held,
      inventory,
      geometry,
      wire.max_columns,
      policy.effects.max_work,
      max_bytes,
      max_nodes,
      max_depth,
      limits.max_result_workspace_entries,
      report,
    )
  } else {
    @run_host.prepare_client_effect_captured_run(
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
    .map_err(issue => LocalNativeMockEffectProposalIssue::PublicCapture(issue))
    .native_effect_proposal_with_cause(report)
  }
  held.issuer = Some(issuer)
  while !issuer
        .advance(64)
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::CapturedSource(issue)
        })
        .native_effect_proposal_with_cause(report).0 {
    ()
  }
  held._retained_captured = Some(
    issuer
    .finish_retained()
    .map_err(issue => LocalNativeMockEffectProposalIssue::CapturedSource(issue))
    .native_effect_proposal_with_cause(report),
  )
}

///|
fn native_mock_values_public_result_evidence(
  materials : @run_host.ClientEffectRunMaterials,
  artifact : @run_host.ClientEffectLocalResultArtifact,
  publication : @run_host.ClientEffectSourceFreeInvocationOriginal,
  preview : LocalNativeMockEffectPreview,
) -> Result[
  (String, Array[String], String, String, String),
  @run_host.ClientEffectLocalResultArtifactIssue,
] {
  guard @run_host.client_effect_source_free_result_original_scope(
      artifact, publication,
    )
    is Some(scope) &&
    physical_equal(
      preview._retained_observation,
      @run_host.client_effect_source_free_invocation_original_observation(
        publication,
      ),
    ) &&
    physical_equal(
      preview._retained_invocation,
      @run_host.client_effect_source_free_invocation_original_invocation(
        publication,
      ),
    ) else {
    return Err(ForeignInvocation)
  }
  @publication.resolve_run_local_result_evidence_refs(
    @run_host.client_effect_allowed_run_admission(materials.allowed),
    materials.run_definition,
    preview._retained_invocation,
    preview._retained_observation,
    @run_host.client_effect_local_result_retention(artifact),
  )
  .map_err(issue => {
    @run_host.ClientEffectLocalResultArtifactIssue::Context(issue)
  })
  .map(value => {
    (
      @publication.publication_contract_identity(
        @run_host.client_effect_compilation_compiled_plan(materials.compilation),
      ),
      [],
      @publication.publication_contract_identity(scope),
      value.1,
      value.2,
    )
  })
}

///|
// Retain the checked Model computation's typed inputs and private plan on
// its original capture operation. No installed direct-Source publication
// binding or second dependency owner is needed for this path.
fn native_mock_effect_measured_capture(
  construction : LocalNativeMockEffectImportConstruction,
  materials : @run_host.ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  preview : LocalNativeMockEffectPreview,
  held : LocalNativeMockEffectComputation,
  inventory : @publication.CapturedEffectDependencyInventory,
  geometry : @encode.EncodingConstructionGeometry,
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> @publication.CapturedRunIssuancePreparation raise ClientStop {
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let members = @publication.effect_preview_member_count(identity)
  let slots = held.definitions.length().to_int64() +
    held.artifacts.length().to_int64() +
    held.snapshots.length().to_int64() +
    preview._retained_captured_sources.length().to_int64() +
    preview._retained_local_sources.length().to_int64() +
    preview._retained_models.length().to_int64() +
    2L * members.to_int64()
  let fixed = if slots <= 2147483647L {
    @local_values.installed_effect_dependency_fixed_capacity(
      slots.to_int(),
      0,
      max_depth,
    )
  } else {
    None
  }
  construction
  .prepare_body_result(fixed)
  .native_effect_proposal_with_cause(report)
  let names : Array[String] = []
  let wires : Array[String] = []
  @run_host.visit_client_effect_captured_plan_wires(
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
      construction
      .prepare_body_result(
        @local_host.native_local_effect_plan_wire_capacity(bytes, nodes, depth),
      )
      .report_native_local_effect_proposal_issue(report)
    }),
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::PublicCapture(issue))
  .native_effect_proposal_with_cause(report)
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
    [],
    max_bytes,
    max_nodes,
    max_depth,
    _ => true,
    original_limits=Some((max_bytes, max_nodes, max_depth, max_workspace)),
  ).unwrap_or_else(() => {
    report(CapturedSource(CaptureIssuanceEncoding))
    stop("LocalOriginalEffectComputationUnavailable")
  })
  defer @publication.cancel_capture_construction_plan(plan)
  construction
  .prepare_body_result(
    @local_values.installed_effect_capture_constructor_capacity(
      plan,
      @publication.captured_effect_dependency_inventory_count(inventory),
      preview._retained_captured_sources.length(),
      preview._retained_local_sources.length(),
      0,
      members,
      0,
      wires,
      max_bytes,
      max_nodes,
      max_depth,
      _ => true,
    ),
  )
  .native_effect_proposal_with_cause(report)
  @publication.start_planned_captured_run(plan).unwrap_or_else(() => {
    report(CapturedSource(CaptureIssuanceEncoding))
    stop("LocalOriginalEffectComputationUnavailable")
  })
}

///|
// Pin selection is by the same public Result occurrence and the same inputs.
// The original proposal record remains the sole owner of the export and
// receipt. A selected incomplete export is a refusal, even for equal rows.
fn LocalNativeMockEffectProposals::original_public_result_export(
  self : Self,
  materials : @run_host.ClientEffectRunMaterials,
  index : Int32,
) -> (
  @strategy.CapturedEffectLocalResultExport,
  @execution.CompletedOutputExport,
  @execution.CompletedRelationExportReceipt,
)? {
  let matches = fn(artifact) {
    @run_host.client_effect_local_result_artifact_matches_public_result(
      materials.prepared,
      self.inputs,
      artifact,
      index,
    )
  }
  if self.acquired is Some(_) &&
    self.members
    .iter()
    .find_first(entry => entry._retained_artifact.map(matches).unwrap_or(false))
    is Some(entry) {
    guard entry.exported is Some(original) &&
      entry.stream is Some(stream) &&
      entry.receipt is Some(receipt) else {
      return None
    }
    return Some((original, stream, receipt))
  }
  guard self.unit_results
    .iter()
    .find_first(entry => entry.artifact.map(matches).unwrap_or(false))
    is Some(entry) &&
    entry.exported is Some(original) &&
    entry.stream is Some(stream) &&
    entry.receipt is Some(receipt) else {
    return None
  }
  Some((original, stream, receipt))
}

///|
fn LocalNativeMockEffectPlan::issue_direct_mock_effect_capture(
  state : Self,
  run : @local_values.ClientInstalledManagedRun,
  proposals : LocalNativeMockEffectProposals,
  construction : LocalNativeMockEffectImportConstruction,
  materials : @run_host.ClientEffectRunMaterials,
  preview : LocalNativeMockEffectPreview,
  inventory : @publication.CapturedEffectDependencyInventory,
  held : LocalNativeMockEffectComputation,
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  let prepared = state._retained_prepared
  let request = state.first.request
  let plan = state._retained_plan
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let slots = held.definitions.length().to_int64() +
    held.artifacts.length().to_int64() +
    held.snapshots.length().to_int64() +
    preview._retained_captured_sources.length().to_int64() +
    preview._retained_local_sources.length().to_int64() +
    2L * @publication.effect_preview_member_count(identity).to_int64()
  if slots > 2147483647L {
    report(Managed(InsufficientCapacity))
    stop("LocalOriginalEffectComputationUnavailable")
  }
  @local_values.yield_installed_effect_operation_construction_workspace(
    construction.operation,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  @local_values.reserve_installed_effect_dependency_capture(
    run,
    prepared,
    request,
    plan,
    materials.run_definition,
    preview._retained_invocation,
    slots.to_int(),
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  construction
  .resize_result(
    construction.recipe,
    construction.retained,
    construction.workspace,
  )
  .native_effect_proposal_with_cause(report)
  let names : Array[String] = []
  let wires : Array[String] = []
  @run_host.visit_client_effect_captured_plan_wires(
    materials,
    proposals.inputs,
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
      construction
      .prepare_body_result(
        @local_host.native_local_effect_plan_wire_capacity(bytes, nodes, depth),
      )
      .report_native_local_effect_proposal_issue(report)
    }),
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::PublicCapture(issue))
  .native_effect_proposal_with_cause(report)
  @local_values.yield_installed_effect_operation_construction_workspace(
    construction.operation,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  let issuer = @local_values.begin_installed_effect_dependency_capture(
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
      [],
      max_bytes,
      max_nodes,
      max_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal_with_cause(report)
  // The installed owner retains this same issuer and the captured plan inputs.
  // Every advance rechecks the owner and charges the original Work inventory.
  while !@local_values.advance_installed_effect_dependency_capture(
          run, prepared, request, plan, issuer, 64,
        )
        .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
        .native_effect_proposal_with_cause(report) {
    ()
  }
  let captured = @local_values.finish_installed_effect_dependency_capture(
      run, prepared, request, plan, issuer,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal_with_cause(report)
  held._retained_captured = Some(
    @publication.prepared_captured_effect_run_contract(captured),
  )
}
