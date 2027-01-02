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
  capture_bytes : Int32,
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
      capture_bytes,
      ports.report_proposal,
      managed_run=Some(run),
    )
  })
  preview
}

///|
// Final Results use the original installed row and value admission for this
// Run. Model item counts still govern only the Model observation evidence.
fn model_effect_publication_limits(
  limits : @infer.Limits,
  bridge : @execution.ManagedPublicationBridgeLimits,
) -> @host.PublicationOutputExportLimits {
  let wire = limits.identity.wire
  {
    max_result_fields: wire.max_columns,
    max_result_mapping_work: wire.max_order_work,
    max_result_order_work: wire.max_order_work,
    max_result_workspace_entries: limits.output_workspace,
    max_rows: bridge.max_rows,
    values: bridge.values,
    payload_wire: wire,
    logical_wire: limits.identity.logical_wire,
    schema: limits.identity.schema,
    max_batch_bytes: Int32::min(wire.max_bytes, 16384),
  }
}

///|
/// Build the accepted Model Effect's Preview from the retained proposal rows.
/// The same first-start owner decides and applies both Model and direct work.
async fn[ScopeIssue] NativeLocalFileEffectWork::finish_model_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  models : Array[NativeClientMockModelWork],
  producer : NativeClientMockModelWork,
  installations : Array[LocalProjectMockWriteInstallation],
  max_bytes : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  registered : NativeLocalRegisteredEffectPorts?,
  reference : NativeClientSubmissionReference,
) -> NativeClientSavedRunState? raise Error {
  guard self.proposals is Some(proposals) &&
    self.effect_capture is Some(captured) &&
    proposals.materials is Some(materials) &&
    self.model_progress_owner(models) is Some(work) &&
    models.last() is Some(observation_owner) &&
    self.first._retained_models.any(selected => {
      physical_equal(selected.graph, producer.graph)
    }) &&
    self.targets.is_empty() else {
    raise NativeLocalFileEffectTargetIssue::Unavailable
  }
  let request = self.first.request
  let (_, connection) = policy.subjects()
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
  let (registered_targets, captures) = self.observe_effect_targets_in_original_read(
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
  let capture_bytes = store.effect_capture_max_bytes()
  let preview = self.prepare_file_effect_review_outputs_in_original_read(
    journal,
    run,
    {
      captured,
      proposals,
      materials,
      execution: self.suffix,
      limits: model_effect_publication_limits(limits, proposals.bridge_limits),
    },
    installations,
    installation.store_authority_cid,
    max_bytes,
    capture_bytes,
    fn() raise Error {
      guard observation_owner.completed_observation_originals()
        is Some((observation, invocation, models, sources)) else {
        raise NativeLocalEffectPreviewIssue::Stage(ModelObservation, None)
      }
      let task = @host.client_infer_occurrence_model_task_cid(
        producer.graph.occurrence,
      ).unwrap_or_else(() => {
        raise NativeLocalEffectPreviewIssue::ModelProvenanceUnavailable
      })
      (observation, invocation, models, sources, Some(task))
    },
    preview => {
      self.prepare_model_effect_dependency_inventory(
        run,
        proposals,
        materials,
        preview,
        retention,
        installation.store_authority_cid,
        capture_bytes,
        ports.report_proposal,
      )
    },
    ports,
    registered_targets~,
  )
  let owns = match self.resumed_model {
    None =>
      work.first_start is Some(first) &&
      self.source_start is Some(start) &&
      physical_equal(first, start)
    Some((_, continuation)) =>
      self.source_start is None &&
      continuation.matches_work(work) &&
      work.require_effect_read_progress_in_original_read() is Ok(_)
  }
  guard owns &&
    producer.local_observation is Some(_) &&
    models.all(model => {
      physical_equal(model.capture, journal) &&
      model.request == request &&
      physical_equal(model.definition, self.first.definition)
    }) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  let current = () => {
    self.initial_effect_current(ports) &&
    models.all(model => {
      model.effect_review is None &&
      !model.advancing &&
      !model.closed &&
      !model.closing
    })
  }
  self.finish_file_effect_in_original_read(
    journal, run, policy, operation, store, installation, models, installations,
    max_bytes, ports, registered, reference, proposals, preview, registered_targets,
    captures, progress, current,
  )
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::initial_effect_current(
  self : Self,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Bool {
  self.read_lifetime.is_live() &&
  (ports.owner_current)() &&
  @host.client_effect_run_start_current(
    self.first.allowed,
    self.first.definition,
    (ports.clock)(),
  )
}

///|
/// Decide the complete Set before either outcome. Only the live command
/// retains its physical start. A delegated Set stays on the signed path.
async fn[ScopeIssue] NativeLocalFileEffectWork::finish_file_effect_in_original_read(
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
  reference : NativeClientSubmissionReference,
  proposals : NativeLocalEffectProposals,
  preview : NativeLocalEffectPreview,
  registered_targets : Array[NativeLocalRegisteredEffectPreviewTarget]?,
  captures : Array[NativeRegisteredTargetCapture],
  progress : () -> Unit raise Error,
  current : () -> Bool,
) -> NativeClientSavedRunState? raise Error {
  let commit_route = self.effect_commit_route_in_original_read(
    journal,
    operation,
    policy,
    installation.namespace_id,
    preview,
    installations,
    registered_targets,
  )
  let connector_recovery = seal_effect_connector_recovery_in_original_read(
    journal, proposals, preview, captures, ports, progress, registered,
  )
  if commit_route is ApplyWithCurrentAccount(account_cid) {
    if self.resumed_model is Some((saved, continuation)) {
      guard self.source_start is None &&
        @local.prepared_installed_effect_source_decisions(
          self._retained_plan,
          self._retained_prepared,
          self.first.request,
        )
        is Ok(decisions) &&
        physical_equal(continuation.works, models) &&
        continuation.claimed().claimed_model_resume() is Some(claim) else {
        raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
      }
      let start = journal.with_original_journal_queries((host, queries) => {
        NativeModelCompletionOwner::CheckpointOwner(claim)
        .require_effect_progress(
          host.journal,
          queries.access(),
          (ports.clock)(),
        )
        .bind(record => {
          if decisions is Some(bound) {
            guard read_effect_source_progress(
                journal,
                record.source_progress,
                bound,
              )
              is Ok(original) &&
              bound
              .occurrences()
              .all(address => {
                original.inventory.observe(address) is Ok(@host.Received(_))
              }) else {
              return Err(CustodyLost)
            }
          } else {
            guard record.source_progress == Some("[]") else {
              return Err(CustodyLost)
            }
          }
          Ok({
            journal: host.journal,
            request: self.first.request,
            definition_cid: claim.selected.run_definition_cid(),
            origin: ModelEffectContinuation({
              claim,
              saved,
              clock: ports.clock,
              producer_stop: None,
              ledger_revision: None,
            }),
            target_reads: None,
            observed_revision: record.revision,
          })
        })
      })
      guard start is Ok(start) else {
        raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
      }
      self.source_start = Some(start)
    }
    return self.apply_and_publish_direct_effect(
      journal, operation, store, installation, policy, reference, run, account_cid,
      registered, installations, connector_recovery, ports, current,
    )
  }
  let (principal, connection) = policy.subjects()
  let https_write = policy.configured_https_write().map(pair => pair.1)
  match
    self.save_review_in_original_read(
      journal,
      store,
      installation,
      models,
      principal,
      connection,
      ports.clock,
      Some(current),
      max_bytes,
      https_write~,
      connector_recovery~,
    ) {
    Ok(_) => None
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Review(issue)
  }
}
