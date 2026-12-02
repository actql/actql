///|
#export_name("strategyModule_local_RelationOutput")
pub fn local_managed_relation_output(
  output : @execution.ManagedCompletedOutput[Int32],
) -> @local_driver.LocalManagedAvailableOutput[Int32] {
  @local_driver.local_managed_relation_output(output)
}

///|
#export_name("strategyModule_local_HasPreparedRelationInput")
pub fn local_managed_has_prepared_relation_input(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  input : Int32,
) -> Bool {
  @strategy.captured_next_task_has_prepared_input(
    @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
    input,
  )
}

///|
#export_name("strategyModule_local_CapturedRelationInput")
pub fn local_managed_captured_relation_input() -> @local_driver.LocalManagedAvailableOutput[
  Int32,
] {
  @local_driver.local_managed_captured_relation_input()
}

///|
#export_name("strategyModule_local_SuppliedRelationInput")
pub fn local_managed_supplied_relation_input() -> @local_driver.LocalManagedAvailableOutput[
  Int32,
] {
  @local_driver.local_managed_supplied_relation_input()
}

///|
#export_name("strategyModule_local_CarrierOutput")
pub fn local_managed_carrier_output(
  output : @execution.CarrierManagedCompletedOutput,
  material : @carrier_runtime.Material,
) -> @local_driver.LocalManagedAvailableOutput[Int32] {
  @local_driver.local_managed_carrier_output(output, material)
}

///|
#export_name("strategyModule_local_ManagedCarrierDispatch")
pub fn local_managed_carrier_dispatch(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  completed : FixedArray[@local_driver.LocalManagedAvailableOutput[Int32]],
  output_file_bytes : Int64,
) -> @local_driver.LocalManagedDispatchConfiguration[Int32]? raise NodeHostFailure {
  let obligations = match
    @strategy.captured_next_managed_obligations(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
      @host_driver.compute_host_max_entries(
        @builtin.configured_host_runtime(setup),
      ),
    ) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
  match
    @builtin.dispatch_managed_local_outputs(
      @builtin.configured_host_modules(setup),
      completed.exact_view(),
      obligations,
      output_file_bytes,
    ) {
    Ok(value) => value
    Err(MissingImplementation) => raise InvalidCommand
    Err(Implementation(issue)) => raise Execution(issue)
  }
}

///|
#export_name("strategyModule_local_ManagedUsesProvider")
pub fn local_managed_uses_provider(
  setup : @local_driver.LocalManagedDispatchConfiguration[Int32],
) -> Bool {
  @local_driver.local_managed_dispatch_uses_provider(setup)
}

///|
#export_name("strategyModule_local_NextCarrierPath")
pub fn local_next_carrier_path(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
) -> Bool {
  guard @builtin.configured_local_module(
      @builtin.configured_host_modules(setup),
    )
    is Some(installed) else {
    return false
  }
  @local_driver.local_dispatch_next_carrier_path(installed)
}

///|
#export_name("strategyModule_local_PredecessorIsCarrier")
pub fn local_predecessor_is_carrier(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  producer : Int32,
) -> Bool {
  guard @builtin.configured_local_module(
      @builtin.configured_host_modules(setup),
    )
    is Some(installed) else {
    return false
  }
  @local_driver.local_dispatch_predecessor_is_carrier(installed, producer)
}

///|
// Installed Relation retention uses the same managed attempt and snapshot
// owner; no caller-supplied output or separate execution allowance is created.
#export_name("strategyModule_local_ManagedStartRetained")
pub fn local_managed_start_retained(
  setup : @local_driver.LocalManagedDispatchConfiguration[Int32],
) -> @local_driver.LocalManagedDispatchOperations[Int32] raise NodeHostFailure {
  match
    @local_driver.start_local_managed_dispatch_node(
      setup,
      retained_relation=true,
    ) {
    Ok(value) => value
    Err(issue) => raise LocalManagedStart(issue)
  }
}

///|
/// Selected Node Driver entrance for the original Debug Run. Only the
/// nominal Sample prefix crosses to the admitted Journal visitor.
#export_name("strategyModule_local_ManagedStartSample")
pub fn local_managed_start_sample(
  setup : @local_driver.LocalManagedDispatchConfiguration[Int32],
  retained_relation : Bool,
  owner : @client_local_host.ClientInstalledManagedRun,
  profile : @client_local_host.ClientCheckedRelationSampleProfile,
  task : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  current : () -> Bool,
  adopt : (@client_local_host.InstalledRelationSamplePrefix) -> Bool,
  retain_pending : (@client_local_host.InstalledRelationSamplePrefix) -> Unit,
  result : (
    Result[Bool, @client_local_host.InstalledRelationSamplePrefixIssue],
    Bool,
    Bool,
  ) -> Unit,
) -> @local_driver.LocalManagedDispatchOperations[Int32] raise NodeHostFailure {
  let on_relation_commit = @client_local_host.installed_relation_sample_driver_requirement(
    profile, task,
  ).map(required => {
    let schema : @execution.RelationSchemaIdentityLimits = {
      max_fields: max_nodes,
      max_bytes,
      max_nodes,
      max_depth,
    }
    (completed, original) => {
      result(
        @client_local_host.with_installed_committed_relation_sample(
          owner, profile, task, completed, original, schema, max_nodes, max_depth,
          current, adopt, retain_pending,
        ),
        required,
        @client_local_host.installed_relation_sample_driver_cleanup_pending(
          profile,
        ),
      )
    }
  })
  match
    @local_driver.start_local_managed_dispatch_node(
      setup,
      retained_relation~,
      on_relation_commit~,
    ) {
    Ok(value) => value
    Err(issue) => raise LocalManagedStart(issue)
  }
}

///|
#export_name("strategyModule_local_ReturnPendingSample")
pub fn local_managed_return_pending_sample(
  sample : @client_local_host.InstalledRelationSamplePrefix,
) -> Result[Unit, @strategy.CapturedTaskBoundaryIssue] {
  @client_local_host.return_installed_relation_sample_prefix(sample)
}
