///|
priv struct NativeLocalFileEffectReviewInputs {
  captured : @strategy.CapturedEffectRunDAG
  proposals : NativeLocalEffectProposals
  materials : @host.ClientEffectRunMaterials
  execution : @local.LocalValuesExecution?
  limits : @host.PublicationOutputExportLimits
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_file_effect_review_outputs_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  inputs : NativeLocalFileEffectReviewInputs,
  installations : Array[LocalProjectMockWriteInstallation],
  store_authority_cid : String,
  max_bytes : Int32,
  observe : () -> (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    String?,
  ) raise Error,
  bind_dependencies : (NativeLocalEffectPreview) -> Unit raise Error,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  registered_targets~ : Array[NativeLocalRegisteredEffectPreviewTarget]? = None,
) -> NativeLocalEffectPreview raise Error {
  let { captured, proposals, materials, execution, limits, } = inputs
  let preview = ports.with_request(journal, () => {
    let preview = self.build_preview(
      captured,
      proposals,
      materials,
      installations,
      store_authority_cid,
      max_bytes,
      limits.max_result_fields,
      observe,
      ports.report_proposal,
      registered_targets~,
    )
    bind_dependencies(preview)
    preview
  })
  ports.with_request(journal, () => {
    self.build_computation(
      captured,
      proposals,
      preview,
      execution,
      limits,
      max_bytes,
      ports.report_proposal,
      direct_sources=self.direct_sources,
      managed_run=Some(run),
    )
  })
  preview
}

///|
fn model_effect_publication_limits(
  limits : @infer.Limits,
) -> @host.PublicationOutputExportLimits {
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

///|
/// Finish the accepted Model Effect's Preview, saved computation and review
/// from the proposal rows already retained by the original Work.
async fn[ScopeIssue] NativeLocalFileEffectWork::finish_model_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  models : Array[NativeClientMockModelWork],
  installations : Array[LocalProjectMockWriteInstallation],
  max_bytes : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  registered : NativeLocalRegisteredEffectPorts?,
) -> Unit raise Error {
  guard self.proposals is Some(proposals) &&
    self.effect_capture is Some(captured) &&
    proposals.materials is Some(materials) &&
    models is [work] &&
    self.targets.is_empty() else {
    raise NativeLocalFileEffectTargetIssue::Unavailable
  }
  let request = self.first.request
  let (principal, connection) = policy.subjects()
  let https_write = policy.configured_https_write().map(pair => pair.1)
  guard proposals.publication_context is Some((_, invocation, _)) else {
    raise NativeLocalEffectPreviewIssue::Stage(ModelObservation, None)
  }
  let progress = fn() raise Error {
    if work.require_effect_read_progress_in_original_read() is Err(issue) {
      raise NativeLocalFileEffectModelIssue::Step(
        "LocalEffectTargetObservationDenied", issue,
      )
    }
  }
  let (registered_targets, create_capture) = self.observe_effect_targets_in_original_read(
    journal,
    run,
    policy,
    operation,
    installation.namespace_id,
    installations,
    captured,
    proposals,
    invocation,
    ports,
    fn(target_connection, resource) raise Error {
      if work.require_source_in_original_read(
          connection,
          target_connection,
          resource,
          https_write~,
        )
        is Err(issue) {
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalEffectTargetObservationDenied", issue,
        )
      }
    },
    progress,
    registered,
  )
  let retention = match
    policy.retention_dependency_bodies_in_original_read(journal, request) {
    Ok(value) => value
    Err(issue) => raise NativeLocalFileEffectModelIssue::Retention(issue)
  }
  let limits = self.first._retained_models[0]._retained_limits
  let preview = self.prepare_file_effect_review_outputs_in_original_read(
    journal,
    run,
    {
      captured,
      proposals,
      materials,
      execution: self.suffix,
      limits: model_effect_publication_limits(limits),
    },
    installations,
    installation.store_authority_cid,
    max_bytes,
    fn() raise Error {
      guard work.completed_observation_originals(limits.output_rows)
        is Some((observation, invocation, models, sources)) else {
        raise NativeLocalEffectPreviewIssue::Stage(ModelObservation, None)
      }
      let task = @host.client_infer_occurrence_model_task_cid(
        self.model_graph().occurrence,
      ).unwrap_or_else(() => {
        raise NativeLocalEffectPreviewIssue::ModelProvenanceUnavailable
      })
      (observation, invocation, models, sources, Some(task))
    },
    preview => {
      self.prepare_model_effect_dependency_inventory(
        proposals,
        materials,
        preview,
        retention,
        installation.store_authority_cid,
        max_bytes,
        ports.report_proposal,
      )
    },
    ports,
    registered_targets~,
  )
  let _ = self.effect_commit_route_in_original_read(
    journal,
    operation,
    policy,
    installation.namespace_id,
    preview,
    installations,
    registered_targets,
  )
  let connector_recovery = self.seal_effect_connector_recovery_in_original_read(
    journal,
    operation,
    installation.namespace_id,
    proposals,
    preview,
    create_capture,
    ports,
    progress,
    registered,
  )
  match
    self.save_review_in_original_read(
      journal,
      store,
      installation,
      models,
      principal,
      connection,
      ports.clock,
      None,
      max_bytes,
      https_write~,
      connector_recovery~,
    ) {
    Ok(_) => ()
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Review(issue)
  }
}
