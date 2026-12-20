///|
pub(all) suberror NativeLocalDirectFileEffectIssue {
  Unavailable
  Journal(NativeLocalAdoptionIssue)
  Authority(NativeClientSourceWorkIssue)
  Host(@local.ClientInstalledManagedRunIssue)
  Evidence(NativeLocalEffectSourceIdentityIssue)
  Execution(@local.LocalValuesExecutionIssue)
  Review(NativeLocalEffectReviewSaveIssue)
}

///|
pub(all) struct NativeLocalDirectFileEffectPorts {
  arena : @arena.InstalledArenaHost
  execution : @arena.InstalledArenaRetainedExecution
  root_primitives : @filesystem.LocalRootPrimitives?
  // Read checks may observe the current Account. The execution callback is
  // used while that same Read is suspended for physical Request work.
  owner_current : () -> Bool
  execution_current : () -> Bool
  clock : () -> String
  in_request : (() -> Unit raise Error) -> Unit raise Error
  report_proposal : (NativeLocalEffectProposalIssue) -> Unit
  report_target : (NativeLocalFileEffectTargetIssue) -> Unit
}

///|
fn require_direct_file_effect_authority(
  outcome : Result[
    Result[Unit, NativeClientSourceWorkIssue],
    NativeLocalAdoptionIssue,
  ],
) -> Unit raise NativeLocalDirectFileEffectIssue {
  match outcome {
    Ok(Ok(_)) => ()
    Ok(Err(issue)) => raise Authority(issue)
    Err(issue) => raise Journal(issue)
  }
}

///|
pub fn NativeLocalEffectCompilation::prepare_direct_file_plan(
  self : Self,
  installations : Array[LocalProjectMockWriteInstallation],
  contracts : @local.ClientInstalledSequenceContracts,
  record_bytes : Int32,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  query_contracts~ : (String, String)? = None,
) -> @local.ClientInstalledEffectManagedPlan raise NativeLocalFileEffectPlanIssue {
  let limits = local_project_mock_file_limits()
  self.prepare_file_plan(
    installations,
    contracts,
    {
      max_columns: 100,
      max_order_work: limits.max_work,
      max_bytes: limits.page.max_bytes,
      max_nodes: limits.page.max_nodes,
      max_depth: limits.page.max_depth,
    },
    record_bytes,
    capture_recipes,
    query_contracts~,
    provider_factory=native_local_request_provider_factory(),
  )
}

///|
/// Advance the same accepted File Effect through capture, computation and
/// the waiting checkpoint. No approval or target mutation occurs here.
pub fn NativeLocalFileEffectWork::run_direct_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  store : @publication_store.Store,
  run : @local.ClientInstalledManagedRun,
  installations : Array[LocalProjectMockWriteInstallation],
  max_bytes : Int32,
  ports : NativeLocalDirectFileEffectPorts,
) -> @host.ClientCheckpointWaitingProjection raise Error {
  let request = self.first.request
  let (principal, connection) = policy.subjects()
  let https_write = policy.configured_https_write().map(pair => pair.1)
  guard self.first._retained_models.is_empty() &&
    self.source_start is None &&
    self.source_started_at is None &&
    self.acquisition.sources.is_empty() else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let current = () => {
    self.read_lifetime.is_live() &&
    (ports.owner_current)() &&
    @host.client_effect_run_start_current(
      self.first.allowed,
      self.first.definition,
      (ports.clock)(),
    )
  }
  require_direct_file_effect_authority(
    journal.claim_effect_start_in_original_read(
      request,
      principal,
      connection,
      current,
      token => self.source_start = Some(token),
      https_write~,
    ),
  )
  guard self.source_start is Some(start) else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let authorize = fn(source_connection, resource) raise Error {
    require_direct_file_effect_authority(
      journal.require_effect_source_in_original_read(
        start,
        request,
        principal,
        connection,
        source_connection,
        resource,
        current,
        https_write~,
      ),
    )
  }
  let progress = fn() raise Error {
    require_direct_file_effect_authority(
      journal.require_effect_work_progress_in_original_read(
        start, request, current,
      ),
    )
  }
  self.source_started_at = Some((ports.clock)())
  self.acquisition.capture_all(
    self.first,
    run,
    ports.arena,
    ports.execution,
    authorize~,
    progress~,
    with_request=ports.in_request,
    root_primitives?=ports.root_primitives,
  )
  self.source_completed_at = Some((ports.clock)())
  let bound = self.first.bound
  (ports.in_request)(() => {
    let (host, captured) = match
      self.first.open_file_effect_source_host(
        run,
        bound,
        self.acquisition.captured_inputs,
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.effect_host = Some(host)
    self.effect_capture = Some(captured)
    let evidence = if self.first.is_mock_values_create() {
      self.issue_direct_values_evidence(run, bound, installation)
    } else {
      self.issue_direct_file_source_evidence(run, bound)
    }
    if evidence is Err(issue) {
      raise NativeLocalDirectFileEffectIssue::Evidence(issue)
    }
  })
  require_direct_file_effect_authority(
    journal.require_effect_start_in_original_read(
      start,
      request,
      principal,
      connection,
      current,
      https_write~,
    ),
  )
  (ports.in_request)(() => {
    guard self.effect_host is Some(host) &&
      self.effect_capture is Some(captured) &&
      self.direct_sources is Some(direct) else {
      raise NativeLocalDirectFileEffectIssue::Unavailable
    }
    let current_execution = () => {
      (ports.execution_current)() &&
      direct.captures.all(@execution_query.captured_source_available)
    }
    match
      self.first.drive_file_effect_tasks(
        run,
        host,
        captured,
        current_execution,
        start_time=Some(ports.clock),
      ) {
      Ok(execution) => self.suffix = Some(execution)
      Err(failure) => {
        self.suffix_failure = Some(failure)
        raise NativeLocalDirectFileEffectIssue::Execution(
          @local.local_values_execution_failure_issue(failure),
        )
      }
    }
    self.prepare_direct_proposals(
      run,
      installation.retention,
      max_bytes,
      ports.report_proposal,
    )
  })
  guard self.proposals is Some(proposals) &&
    self.direct_sources is Some(direct) &&
    direct.publication_originals() is Some((observation, invocation)) else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  observe_native_local_file_effect_targets(
    run,
    self._retained_prepared,
    request,
    self._retained_plan,
    proposals.inputs,
    proposals.members.length(),
    index => proposals.members[index].rows,
    installations,
    self.targets,
    authorize,
    progress,
    ports.in_request,
    ports.report_target,
    root_primitives?=ports.root_primitives,
  )
  let retention = match
    policy.retention_dependency_bodies_in_original_read(journal, request) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
  (ports.in_request)(() => {
    let limits = @local.installed_effect_managed_publication_limits(
      run,
      self._retained_prepared,
      request,
      self._retained_plan,
      max_bytes,
    ).unwrap_or_else(() => raise NativeLocalDirectFileEffectIssue::Unavailable)
    self.build_preview(
      proposals,
      installations,
      installation.store_authority_cid,
      max_bytes,
      limits.max_result_fields,
      () => (observation, invocation, [], direct.observations, None),
      ports.report_proposal,
    )
    self.bind_direct_dependencies(
      run,
      retention,
      installation.store_authority_cid,
      max_bytes,
      ports.report_proposal,
      values_installation=installation.source_free,
    )
  })
  (ports.in_request)(() => {
    let limits = @local.installed_effect_managed_publication_limits(
      run,
      self._retained_prepared,
      request,
      self._retained_plan,
      max_bytes,
    ).unwrap_or_else(() => raise NativeLocalDirectFileEffectIssue::Unavailable)
    self.build_computation(
      limits,
      max_bytes,
      ports.report_proposal,
      managed_run=Some(run),
    )
  })
  match
    self.save_review_in_original_read(
      journal,
      store,
      installation,
      [],
      principal,
      connection,
      ports.clock,
      Some(current),
      max_bytes,
      https_write~,
    ) {
    Ok(waiting) => waiting
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Review(issue)
  }
}
