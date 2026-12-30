///|
// A preconsumer receipt belongs to this completed original Work. Whole-Run
// observation issuance stays closed until all checked Model owners are ready.
fn[ScopeIssue] NativeLocalFileEffectWork::retain_completed_effect_model_unit(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  tasks : @local.LocalValuesTaskExecutionScope[@local.LocalValuesExecution],
  retention : @publication.PublicationContract,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let (task, unit, _) = @host.client_infer_occurrence_coordinates(
    work.graph.occurrence,
  )
  if self.retained_model_source_unit(unit) is Some(_) {
    return
  }
  let captured = self.effect_capture.require_original_effect_model_source_input()
  guard @strategy.captured_task_completed(
    @strategy.captured_effect_run_dag(captured),
    task,
  ) else {
    refuse_model_effect_input("LocalOriginalEffectModelTaskUnavailable")
  }
  let held = work.effect_model_output.require_original_effect_model_source_input()
  let wire = work._retained_limits.identity.wire
  let (bytes, nodes, depth) = (wire.max_bytes, wire.max_nodes, wire.max_depth)
  let report = ports.report_proposal
  ports.with_request(journal, () => {
    work.start_effect_model_unit_receipt(held, report)
  })
  while !ports.with_request(journal, () => {
          work.advance_effect_model_unit_receipt(held, report)
        }) {
    ()
  }
  ports.with_request(journal, () => {
    let policy = match
      @host.prepared_client_effect_publication_data_policy_cid(
        self._retained_prepared,
      ) {
      Some(cid) => cid
      None =>
        @host.client_compiled_run_source_free_result_policy_body(work.compiled)
        .map(@publication.captured_effect_dependency_body_cid)
        .require_original_effect_model_source_input()
    }
    let retention = @publication.issue_result_retention_for_data_policy(
        retention, policy, bytes, nodes, depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Artifact(Scope(issue)))
      .require_native_local_effect_proposal(report)
    let original = @infer.prepare_installed_effect_model_unit_evidence(
        run,
        self._retained_plan,
        self.first.request,
        held,
        work.compiled,
        work.definition,
        work.graph,
        work.local_receipt.require_original_effect_model_source_input(),
        retention,
        bytes,
        nodes,
        depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
      .require_native_local_effect_proposal(report)
    let acquired = @infer.preconsumer_model_unit_acquired_evidence(original).require_original_effect_model_source_input()
    ignore(
      self.prepare_effect_model_unit_results(
        run,
        captured,
        unit,
        CompletedUnit(
          original,
          acquired,
          work.local_scan.require_original_effect_model_source_input(),
        ),
        report,
        managed_tasks=Some(tasks),
      ),
    )
  })
}

///|
fn NativeClientMockModelWork::start_effect_model_unit_receipt(
  self : Self,
  held : @infer.OutputUse,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  guard !self.advancing &&
    !self.closing &&
    !self.closed &&
    self.publication_capacity is None &&
    self.local_scan is None &&
    self.active is Some(active) else {
    refuse_model_effect_input("LocalOriginalEffectModelReceiptUnavailable")
  }
  let required = @infer.preconsumer_model_unit_identity_start_capacity(
    held,
    self.compiled,
    self.definition,
    self.graph,
  ).require_original_effect_model_source_input()
  let capacity = @infer.reserve_original_infer_publication_capacity(
      active,
      @execution.execution_capacity_retained_bytes(required),
      @execution.execution_capacity_execution_bytes(required),
    ).map_err(issue => NativeClientMockModelIssue::Model(issue))
    |> require_model_effect_step
  self.publication_capacity = Some(capacity)
  self.publication_retained = @model.original_model_publication_retained_bytes(
    capacity,
  )
  self.publication_execution = @model.original_model_publication_execution_bytes(
    capacity,
  )
  self.local_scan = Some(
    @infer.start_preconsumer_model_unit_identity(
      held,
      self.compiled,
      self.definition,
      self.graph,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report),
  )
}

///|
fn NativeClientMockModelWork::advance_effect_model_unit_receipt(
  self : Self,
  held : @infer.OutputUse,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Bool raise Error {
  guard !self.advancing &&
    !self.closing &&
    !self.closed &&
    self.local_scan is Some(scan) &&
    self.local_receipt is None else {
    refuse_model_effect_input("LocalOriginalEffectModelReceiptUnavailable")
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let capacity = @execution.completed_relation_identity_scan_next_construction_capacity(
    scan,
  ).require_original_effect_model_source_input()
  require_model_effect_step(self.grow_observation_capacity(capacity))
  let (done, _) = @execution.advance_completed_relation_identity_scan(
      scan,
      @local.whole_file_current_work(),
      construction_capacity=Some(capacity),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  if !done {
    return false
  }
  let receipt = @execution.finish_completed_relation_identity_scan(scan)
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  self.local_receipt = Some(receipt)
  let projection = @infer.preconsumer_model_unit_observation_capacity(
    held,
    self.compiled,
    self.definition,
    self.graph,
    receipt,
    self._retained_limits.identity.wire.max_bytes,
  ).require_original_effect_model_source_input()
  let retained = @execution.execution_capacity(
    self.publication_retained,
    self.publication_execution,
  ).require_original_effect_model_source_input()
  let required = @execution.add_execution_capacity(retained, projection).require_original_effect_model_source_input()
  require_model_effect_step(self.grow_observation_capacity(required))
  true
}
