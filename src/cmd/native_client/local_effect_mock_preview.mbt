///|
type LocalNativeMockEffectPreview = @local_host.NativeLocalEffectPreview

///|
fn[T] stop_native_effect_preview(
  stage : @local_host.NativeLocalEffectPreviewStage,
  managed_reason~ : Int32 = 0,
) -> T raise ClientStop {
  let stage = match stage {
    Selection => 1
    DirectOwner => 2
    DirectLimits => 3
    ModelWork => 4
    ModelObservation => 5
    CaptureTuple => 6
    Construction => 7
    Growth => 8
    InvocationScope => 9
    CapturedInput => 10
    CheckedHeader => 11
    MemberDescriptor => 12
    TargetMapping => 13
    TerminalBody => 14
  }
  native_model_preview_failure(stage, managed_reason)
  stop("LocalOriginalEffectPreviewUnavailable")
}

///|
fn native_effect_preview_managed_reason(
  issue : LocalNativeMockEffectProposalIssue,
) -> Int32 {
  match issue {
    Managed(InsufficientCapacity) => 1
    Managed(Ledger(RetentionLimit)) => 2
    Managed(Ledger(ExecutionLimit)) => 3
    Managed(Ledger(ResourceParked)) => 4
    Managed(Ledger(ClosedReservation)) => 5
    Managed(Ledger(_)) => 6
    Managed(AlreadyBound) => 7
    Managed(Retired) => 8
    Managed(ForeignOriginal) => 9
    Managed(Unsupported) => 10
    Managed(_) => 11
    _ => 12
  }
}

///|
// Use the same original request, target snapshots and completed Model evidence
// at the actual Preview boundary. Core authors every semantic/dispatch identity
// and verifies the plan against the already retained original Result snapshot.
// This operation does not persist, commit waiting, approve or send a mutation.
fn LocalCommandBusinessPreparation::prepare_mock_effect_preview(
  self : Self,
  installation : LocalRunInstallation,
  policy_binding : @local_host.NativeLocalRunPolicyBinding,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    (
      business.model_work.length() == 1 ||
      (
        business.model_work.is_empty() &&
        state.first._retained_models.is_empty() &&
        state.source_start is Some(_)
      )
    ) &&
    state.effect_capture is Some(_) &&
    state.proposals is Some(proposals) &&
    proposals.materials is Some(materials) &&
    state.preview is None &&
    self.original.project is Some(project) &&
    project.mock_declarations is Some(mock) &&
    mock.write_installations is Some(installations) else {
    stop_native_effect_preview(Selection)
  }
  // Observe selected configuration under the actual Read before suspending
  // it for Request payload work. Only these immutable bodies cross the phase.
  let retention = local_host_result(
    policy_binding.retention_dependency_bodies_in_original_read(
      self.capture,
      state.first.request,
    ),
  )
  self.original.with_business_request(self.capture, () => {
    if state.first._retained_models.is_empty() {
      guard business.model_work.is_empty() &&
        state.source_start is Some(_) &&
        business.request_run is Some(run) &&
        state.direct_sources is Some(direct) &&
        direct.publication_originals() is Some((observation, invocation)) else {
        stop_native_effect_preview(DirectOwner)
      }
      let max_bytes = native_mock_effect_record_bytes(installation)
      let limits = @local_values.installed_effect_managed_publication_limits(
        run,
        state._retained_prepared,
        state.first.request,
        state._retained_plan,
        max_bytes,
      ).unwrap_or_else(() => stop_native_effect_preview(DirectLimits))
      let report = issue => {
        self.original.retain_primary(CommandBusinessEffectProposals(issue))
      }
      state.build_mock_effect_preview(
        proposals,
        installations,
        installation.store_authority_cid,
        max_bytes,
        limits.max_result_fields,
        () => (observation, invocation, [], direct.observations, None),
        report,
      )
      state.prepare_direct_mock_effect_dependencies(
        run,
        retention,
        installation.store_authority_cid,
        max_bytes,
        report,
        values_installation=installation.source_free,
      )
      return
    }
    if business.model_work.length() != 1 {
      stop_native_effect_preview(ModelWork)
    }
    let limits = state.first._retained_models[0]._retained_limits
    state.build_mock_effect_preview(
      proposals,
      installations,
      installation.store_authority_cid,
      native_mock_effect_record_bytes(installation),
      limits.identity.wire.max_columns,
      () => {
        guard business.model_work[0].completed_observation_originals(
            limits.output_rows,
          )
          is Some((observation, invocation, models, sources)) else {
          stop_native_effect_preview(ModelObservation)
        }
        let task = @run_host.client_infer_occurrence_model_task_cid(
          state.model_graph().occurrence,
        ).unwrap_or_else(() => {
          stop("LocalOriginalEffectPreviewModelProvenanceUnavailable")
        })
        (observation, invocation, models, sources, Some(task))
      },
      issue => {
        self.original.retain_primary(CommandBusinessEffectProposals(issue))
      },
    )
    self.prepare_mock_effect_dependency_inventory(
      state,
      proposals,
      materials,
      state.preview.unwrap(),
      retention,
      installation,
    )
  })
}

///|
fn LocalNativeMockEffectPlan::build_mock_effect_preview(
  state : Self,
  proposals : LocalNativeMockEffectProposals,
  installations : Array[LocalProjectMockWriteInstallation],
  store_authority_cid : String,
  max_bytes : Int32,
  max_fields : Int32,
  observe : () -> (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    String?,
  ) raise ClientStop,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  guard state.effect_capture is Some(captured) &&
    state.proposals is Some(original) &&
    physical_equal(original, proposals) &&
    state.preview is None else {
    stop_native_effect_preview(CaptureTuple)
  }
  project_local_file_effect_preview(() => {
    @local_host.build_native_local_effect_preview(
      {
        captured,
        request: state.first.request,
        capture_recipes: state._retained_import_recipes,
        lookup: state.lookup,
        targets: state.targets,
      },
      proposals,
      installations,
      store_authority_cid,
      max_bytes,
      max_fields,
      () => observe(),
      held => state.preview = Some(held),
      report,
    )
  })
}

///|
fn[T] project_local_file_effect_preview(
  work : () -> T raise Error,
) -> T raise ClientStop {
  work() catch {
    ClientStop(message) => stop(message)
    @local_host.NativeLocalEffectPreviewIssue::Stage(stage, cause) =>
      stop_native_effect_preview(
        stage,
        managed_reason=cause
          .map(native_effect_preview_managed_reason)
          .unwrap_or(0),
      )
    @local_host.NativeLocalEffectPreviewIssue::ProposalUnavailable =>
      stop("LocalOriginalEffectProposalsUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::EncodingUnavailable =>
      stop("LocalOriginalEffectPreviewEncodingUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::InstallationUnavailable =>
      stop("LocalOriginalEffectPreviewInstallationUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::LookupUnavailable =>
      stop("LocalOriginalEffectPreviewLookupUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::ModelProvenanceUnavailable =>
      stop("LocalOriginalEffectPreviewModelProvenanceUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::PlanUnavailable =>
      stop("LocalOriginalEffectPreviewPlanUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::SnapshotUnavailable =>
      stop("LocalOriginalEffectPreviewSnapshotUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::TargetUnavailable =>
      stop("LocalOriginalEffectPreviewTargetUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable =>
      stop("LocalOriginalEffectDependencyInventoryUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::DependencyReservationUnavailable =>
      stop("LocalOriginalEffectDependencyReservationUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::DependencyWorkspaceUnavailable =>
      stop("LocalOriginalEffectDependencyWorkspaceUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::SourceDependenciesUnavailable =>
      stop("LocalOriginalEffectSourceDependenciesUnavailable")
    _ => stop("LocalOriginalEffectPreviewUnavailable")
  }
}
