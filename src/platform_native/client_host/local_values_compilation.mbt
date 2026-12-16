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
] = _ => []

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
pub fn[I] prepare_native_local_request_authoring(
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
