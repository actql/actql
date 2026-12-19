///|
let local_request_compilation_manifests : @host.ClientCompilationManifests = @host.admit_client_compilation_manifests(
  @environment.compiler_grammar_manifest_wire(),
  @environment.compiler_barrier_contract_manifest_wire(),
  10000,
  1000,
  20,
).unwrap()

///|
pub fn native_local_request_compilation_manifests() -> @host.ClientCompilationManifests {
  local_request_compilation_manifests
}

///|
let local_request_provider_factory : (@execution.ExecutionCapacity) -> Array[
  @compute_local.ManagedProvider,
] = @installed_families.graph_only_providers

///|
/// Module construction must reuse the exact factory retained by compilation.
pub fn native_local_request_provider_factory() -> (@execution.ExecutionCapacity) -> Array[
  @compute_local.ManagedProvider,
] {
  local_request_provider_factory
}

///|
pub fn[I] compile_native_local_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  limits : @host.ClientPureCompilationLimits,
) -> @host.ClientRunCompilation raise @local.ClientRequestProgramPlanIssue {
  @local.prepare_request_program_compilation(
    owner,
    input,
    contracts,
    manifests=local_request_compilation_manifests,
    compilation_limits=limits,
    retained_output=false,
    provider_factory=local_request_provider_factory,
  )
}

///|
fn[I] prepare_native_local_request_authoring(
  owner : @local.ClientRequestPreparation[I],
  input : I,
) -> Result[
  (@host.ClientLocalNormalization, @host.ClientAuthoringContextPreparation),
  NativeClientSubmittedPreparationIssue,
] {
  let normalization = @local.prepare_request_program_normalization(owner, input) catch {
    issue => return Err(RequestNormalization(issue))
  }
  let authoring = @local.prepare_request_program_authoring_context(owner, input) catch {
    issue => return Err(RequestAuthoring(issue))
  }
  Ok((normalization, authoring))
}

///|
pub(all) enum NativeLocalValuesRequestIssue {
  Limits(@local.ClientRequestProgramPlanIssue)
  Plan(@local.ClientRequestProgramPlanIssue)
  Run(@local.ClientInstalledManagedRunIssue)
}

///|
pub fn[I] compile_original_local_values_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[@host.ClientRunCompilation, NativeLocalValuesRequestIssue] {
  let limits = @local.request_program_compilation_limits(owner, input) catch {
    issue => return Err(Limits(issue))
  }
  Ok(compile_native_local_request(owner, input, contracts, limits)) catch {
    issue => Err(Plan(issue))
  }
}

///|
/// Keep module construction and transfer to the original admitted Run in
/// their existing order for both Local entry points.
pub fn[I] adopt_original_local_values_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  request : @host.ClientRequestIdentity,
) -> Result[@local.ClientInstalledManagedRun, NativeLocalValuesRequestIssue] {
  let limits = @local.request_program_compilation_limits(owner, input) catch {
    issue => return Err(Limits(issue))
  }
  @local.prepare_request_program_module_body(
    owner,
    input,
    contracts,
    manifests=local_request_compilation_manifests,
    compilation_limits=limits,
    retained_output=false,
    provider_factory=local_request_provider_factory,
    runtime_compilation_limits=Some(limits),
  ) catch {
    issue => return Err(Plan(issue))
  }
  @local.begin_request_program_managed_run(owner, request).map_err(issue => {
    Run(issue)
  })
}

///|
pub enum NativeLocalCaptureAdmissionIssue {
  BodyReturn(@resources.PreparationCapacityIssue)
  Run(@local.ClientInstalledManagedRunIssue)
}

///|
/// Return the original capture Plan's body before transferring its Request.
/// The owner can clear that borrow as soon as the return is confirmed.
pub fn[I] admit_original_local_capture_request(
  owner : @local.ClientRequestPreparation[I],
  request : @host.ClientRequestIdentity,
  body : NativeClientSubmittedRequestBody?,
  returned : () -> Unit,
) -> Result[@local.ClientInstalledManagedRun, NativeLocalCaptureAdmissionIssue] {
  if body is Some(body) {
    match return_native_client_submitted_request_body(body) {
      Ok(_) => returned()
      Err(issue) => return Err(BodyReturn(issue))
    }
  }
  @local.begin_request_capture_managed_run(owner, request).map_err(issue => {
    Run(issue)
  })
}
