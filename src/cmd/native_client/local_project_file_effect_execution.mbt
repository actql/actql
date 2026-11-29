///|
// These typed outputs belong to the same retained suffix that consumed the
// original File listing and Content. Publication still needs its Result proof.
priv struct LocalProjectFileKeyedPublication {
  materials : @run_host.ClientEffectRunMaterials
  observation : @publication.RunEvidenceValue
  invocation : @publication.PublicationContract
  source_unit : @run_host.ClientEffectKeyedSourceUnit
}

///|
// Continue the captured listing and keyed Contents on the same admitted
// Request. The original managed owner retains a partially opened graph, even
// if the configured Host or outer Read return refuses.
fn LocalCommandBusinessPreparation::execute_project_file_keyed_effect(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  run : @local_values.ClientRequestEffectKeyedRun,
  issued : @run_host.ClientEffectIssuedKeyedMaterials,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  capture_basis : Array[@execution.ExecutionCapacity],
  policy : @local_host.NativeLocalRunPolicyBinding,
  lookup : @run_host.ClientKeyedLookupInput,
  projection : LocalProjectFileSourceProjection,
  listing : @row_host.RowSourceCapture,
  installation : LocalRunInstallation,
  source_started : String,
  record_nodes : Int,
  record_depth : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  guard current() &&
    self.original.business is Some(business) &&
    business.project_file_construction is Some(construction) &&
    projection.lookup is Some(original_lookup) &&
    physical_equal(original_lookup, lookup) &&
    projection.lookup_content is Some(content) &&
    !content.suffix_entered &&
    content.journal is None &&
    content.suffix is None &&
    content.suffix_failure is None &&
    content.publication is None &&
    content.effect_inputs is None &&
    installation.record_wire_bytes() is Some(record_bytes) else {
    stop("LocalOriginalEffectContinuationUnavailable")
  }
  let retention_bodies = local_host_result(
    policy.retention_dependency_bodies_in_original_read(
      self.capture,
      run.request,
    ),
  )
  self.original.with_business_request(self.capture, () => {
    let source_completed = local_utc_now()
    if source_completed.is_empty() {
      stop("LocalOriginalFileEffectPublicationUnavailable")
    }
    let prepared = @run_host.client_effect_compilation_owner(
      run.allowed.compilation,
    )
    let graph = @strategy.checked_effect_computation_graph(
      @run_host.prepared_client_effect_computation_graph(prepared),
    )
    // Four binding aliases (the Run candidate and its three wrappers), two
    // callbacks, the retained publication carrier (2H/5R), and the
    // single borrowed listing input to the Core opener. The existing packet,
    // its bound material and the typed read outcome add only fixed controls;
    // no wire, proof or digest is copied on entry.
    // The managed Plan and task driver own their own provider/row backing.
    guard @local_values.retained_effect_local_tasks_control_capacity(graph)
      is Some(tasks) &&
      @execution.preparation_array_representation(1L, 1L, false)
      is Some(source_argument) &&
      @execution.compose_preparation_representation([
        source_argument,
        {
          record_headers: 16L,
          reference_slots: 40L,
          scalar_words: 6L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        },
      ])
      is Some(controls) &&
      @execution.preparation_representation_cost(controls) is Some(bytes) &&
      native_storage_sum([
        @execution.execution_capacity_retained_bytes(tasks),
        bytes,
      ])
      is Ok(retained) &&
      native_storage_sum([
        @execution.execution_capacity_execution_bytes(tasks),
        bytes,
      ])
      is Ok(peak) else {
      stop("LocalOriginalEffectCapacityUnavailable")
    }
    self.original.require_project_file_content_capacity(
      construction, retained, peak,
    )
    let materials = @run_host.client_effect_issued_keyed_live_materials(issued)
      .map_err(issue => LocalNativeMockEffectProposalIssue::Materials(issue))
      .native_effect_proposal(self.original)
    guard physical_equal(materials.prepared, prepared) &&
      physical_equal(materials.allowed, run.allowed) &&
      physical_equal(materials.run_definition, run.definition) &&
      materials.request is Some(request) &&
      physical_equal(request, run.request) else {
      self.original.retain_primary(
        CommandBusinessEffectProposals(Materials(RunMismatch)),
      )
      stop("LocalEffectOriginalMaterialsUnavailable")
    }
    let bound = @run_host.bind_client_effect_compiled_run(
        prepared,
        run.allowed,
        run.definition,
      )
      .map_err(issue => {
        LocalNativeMockEffectProposalIssue::Materials(Binding(issue))
      })
      .native_effect_proposal(self.original)
    let source = @row_host.row_capture_source(listing).unwrap_or_else(() => {
      stop("LocalOriginalSourceReadUnavailable")
    })
    let live = () => {
      !self.original.closing &&
      !self.original.closed &&
      business.active &&
      !business.request_retiring &&
      business.request_run is Some(original) &&
      physical_equal(original, managed) &&
      @query.captured_source_available(source)
    }
    let require_current = () => {
      live() &&
      @local_values.check_installed_effect_managed_run(
        managed,
        prepared,
        run.request,
      )
      is Ok(_) &&
      @run_host.client_effect_run_start_current(
        run.allowed,
        run.definition,
        local_utc_now(),
      )
    }
    if !require_current() {
      stop("LocalOriginalEffectContinuationUnavailable")
    }
    // The original managed Request retains a partial Core owner even
    // when opening it never returns. Keep that cleanup duty before entry.
    content.suffix_entered = true
    guard @local_values.open_installed_effect_managed_keyed_host(
        managed,
        bound,
        [source],
        lookup,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
      .native_effect_proposal(self.original)
      is Some((host, captured, _)) else {
      stop("LocalOriginalEffectContinuationUnavailable")
    }
    // The Source Unit must borrow the live supplied input before the
    // computation can reclaim an intermediate JOIN port. Artifact issuance
    // later checks that this exact input was actually consumed.
    let publication = self.prepare_project_file_keyed_publication(
      managed,
      prepared,
      run,
      materials,
      plan,
      bound,
      captured,
      lookup,
      installation.retention,
      (source_started, source_completed),
      record_bytes,
      record_nodes,
      record_depth,
    )
    content.publication = Some(publication)
    match
      @local_values.execute_retained_effect_local_tasks_guarded(
        host,
        captured,
        256,
        100000,
        require_current,
        require_live=Some(live),
      ) {
      Ok(value) => content.suffix = Some(value)
      Err(failure) => {
        content.suffix_failure = Some(failure)
        self.original.retain_primary(
          CommandBusinessEffectProposals(
            HostExecution(
              @local_values.local_values_execution_failure_issue(failure),
            ),
          ),
        )
        stop("LocalOriginalEffectProposalsUnavailable")
      }
    }
    guard require_current() &&
      @builtin.configured_local_module(@builtin.configured_host_modules(host))
      is Some(installed) &&
      @local_driver.local_publication_bridge_limits(
        installed,
        @strategy.captured_effect_run_dag(captured),
      )
      is Some(bridge) else {
      stop("LocalOriginalEffectContinuationUnavailable")
    }
    let inputs = @local_values.pin_installed_effect_sources(
        managed,
        prepared,
        run.request,
        plan,
        captured,
        bridge.entries,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
      .native_effect_proposal(self.original)
    content.effect_inputs = Some(inputs)
    @local_values.retain_installed_effect_captured_input_inventory(
      managed,
      prepared,
      run.request,
      plan,
      inputs,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal(self.original)
    guard content.suffix is Some(execution) else {
      stop("LocalOriginalEffectContinuationUnavailable")
    }
    self.prepare_project_file_keyed_results(
      managed, prepared, run, plan, captured, host, execution, content, publication,
      lookup, capture_basis, retention_bodies, installation, require_current,
    )
  })
}

///|
// Issue the Run invocation and the combined listing/Contents Unit from
// the exact completed lookup. Existing managed constructors fund the
// wire bodies and their typed validation under this original Plan.
fn LocalCommandBusinessPreparation::prepare_project_file_keyed_publication(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  prepared : @run_host.PreparedClientEffectComputation,
  run : @local_values.ClientRequestEffectKeyedRun,
  materials : @run_host.ClientEffectRunMaterials,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  bound : @run_host.PreparedClientEffectRun,
  captured : @strategy.CapturedEffectRunDAG,
  lookup : @run_host.ClientKeyedLookupInput,
  retention : @publication.PublicationContract,
  times : (String, String),
  record_bytes : Int,
  record_nodes : Int,
  record_depth : Int,
) -> LocalProjectFileKeyedPublication raise ClientStop {
  let (started, completed) = times
  @local_values.retain_installed_effect_operation_controls_before_construction(
    managed,
    prepared,
    run.request,
    plan,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal(self.original)
  |> ignore
  let (observation, invocation) = command_preparation_result(
    @local_values.issue_installed_effect_keyed_invocation(
      managed,
      prepared,
      run.request,
      plan,
      bound,
      captured,
      run.allowed.compilation,
      @run_host.client_effect_allowed_run_admission(run.allowed),
      run.definition,
      lookup,
      started,
      completed,
      record_bytes,
      record_nodes,
      record_depth,
    ).map_err(issue => CommandBusinessSourceIdentity(Invocation(issue))),
    stage=Some("project-file-keyed-invocation"),
  )
  let (_, policy, _) = @publication.resolve_run_local_result_context(
      @run_host.client_effect_allowed_run_admission(run.allowed),
      run.definition,
      invocation,
      observation,
    )
    .map_err(issue => {
      LocalNativeMockEffectProposalIssue::Artifact(Context(issue))
    })
    .native_effect_proposal(self.original)
  let retention = @local_values.rebind_installed_effect_result_retention(
      managed,
      prepared,
      run.request,
      plan,
      retention,
      policy,
      record_bytes,
      record_nodes,
      record_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::UnitPublication(issue))
    .native_effect_proposal(self.original)
  let source_unit = @local_values.prepare_installed_effect_keyed_source_unit(
      managed,
      prepared,
      run.request,
      plan,
      captured,
      lookup,
      retention,
      record_bytes,
      record_nodes,
      record_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::UnitPublication(issue))
    .native_effect_proposal(self.original)
  { materials, observation, invocation, source_unit, }
}
