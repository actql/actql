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
] = @installed_families.providers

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
    fund_query_time=true,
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
fn[I] compile_original_local_values_request(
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
fn[I] adopt_original_local_values_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  request : @host.ClientRequestIdentity,
  run : NativeLocalValuesRunDefinition,
  source_free_max_work~ : Int32? = None,
  requirements~ : @local.ClientLocalRequirements? = None,
) -> Result[@local.ClientInstalledManagedRun, NativeLocalValuesRequestIssue] {
  let limits = @local.request_program_compilation_limits(owner, input) catch {
    issue => return Err(Limits(issue))
  }
  let invocation = @local.restore_request_program_query_time_invocation(
    owner,
    input,
    request,
    run.compiled,
    run.definition,
  ) catch {
    issue => return Err(Plan(issue))
  }
  @local.prepare_request_program_module_body(
    owner,
    input,
    contracts,
    manifests=local_request_compilation_manifests,
    compilation_limits=limits,
    retained_output=false,
    provider_factory=local_request_provider_factory,
    invocation~,
    runtime_compilation_limits=Some(limits),
    source_free_max_work~,
    requirements~,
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
fn[I] admit_original_local_capture_request(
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

///|
pub(all) enum NativeLocalTerminalRequestIssue {
  TerminalRequestOriginal
  TerminalRequestLimits(@local.ClientRequestProgramPlanIssue)
  TerminalRequestCeiling
  TerminalRequestBodyReturn(@resources.PreparationCapacityIssue)
  TerminalRequestBody(@local.ClientRequestPreparationIssue)
  TerminalRequestGraph(@local.ClientRequestProgramPlanIssue)
  TerminalRequestCompilation(@local.ClientRequestProgramPlanIssue)
  TerminalRequestPlan
  TerminalRequestComplete(@local.ClientRequestPreparationIssue)
  TerminalRequestRun(@local.ClientInstalledManagedRunIssue)
}

///|
pub(all) enum NativeLocalComputationRequestIssue {
  ComputationValuesRequest(NativeLocalValuesRequestIssue)
  ComputationCaptureRequest(NativeLocalCaptureAdmissionIssue)
  ComputationTerminalRequest(NativeLocalTerminalRequestIssue)
}

///|
pub struct NativeLocalAdoptedComputation {
  managed : @local.ClientInstalledManagedRun
  content : NativeLocalScheduledContent?
}

///|
/// Transfer the checked computation's Request after its physical Source Plan
/// is ready. Terminal serialization and ordinary Values use the same compiled
/// Run selected by the common acceptance.
pub fn[I] NativeLocalValuesRunDefinition::adopt_computation_request(
  self : Self,
  owner : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  request : @host.ClientRequestIdentity,
  captured : Bool,
  body : NativeClientSubmittedRequestBody?,
  returned : () -> Unit,
  source_free_max_work~ : Int32? = None,
  requirements~ : @local.ClientLocalRequirements? = None,
) -> Result[NativeLocalAdoptedComputation, NativeLocalComputationRequestIssue] {
  if captured {
    return admit_original_local_capture_request(owner, request, body, returned)
      .map(managed => { managed, content: None, })
      .map_err(issue => ComputationCaptureRequest(issue))
  }
  if @host.client_compiled_run_serialization(self.compiled) is Some(component) {
    let content = NativeLocalScheduledContent::new(
      self.compiled,
      component.task,
    )
    return adopt_original_terminal_content_request(
        owner,
        input,
        request,
        self.compiled,
        self.definition,
        contracts,
        content,
        body,
        returned,
      )
      .map(managed => { managed, content: Some(content), })
      .map_err(issue => ComputationTerminalRequest(issue))
  }
  adopt_original_local_values_request(
    owner,
    input,
    contracts,
    request,
    self,
    source_free_max_work~,
    requirements~,
  )
  .map(managed => { managed, content: None, })
  .map_err(issue => ComputationValuesRequest(issue))
}

///|
pub(all) enum NativeLocalComputationCompilationIssue {
  ValuesCompilation(NativeLocalValuesRequestIssue)
  TerminalCompilation(NativeLocalTerminalRequestIssue)
  TerminalResultPolicyRequired
}

///|
/// Compile the checked computation in the original Request. The terminal
/// serializer receives its one selected occurrence and its original policy.
pub fn[I] compile_original_computation_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  contracts : @local.ClientInstalledSequenceContracts,
  body : NativeClientSubmittedRequestBody?,
  retain : (NativeClientSubmittedRequestBody?) -> Unit,
  terminal_policy~ : (String, String)? = None,
) -> Result[@host.ClientRunCompilation, NativeLocalComputationCompilationIssue] {
  if native_local_terminal_serialization_occurrence(prepared)
    is Some(occurrence) {
    if terminal_policy is None &&
      !@host.prepared_client_has_checked_sources(prepared) {
      return Err(TerminalResultPolicyRequired)
    }
    return compile_original_terminal_content_request(
      owner, input, prepared, contracts, occurrence, terminal_policy, body, retain,
    ).map_err(issue => TerminalCompilation(issue))
  }
  compile_original_local_values_request(owner, input, contracts).map_err(issue => {
    ValuesCompilation(issue)
  })
}

///|
/// Compile the terminal Content graph on the checked Request. Replacing
/// its body borrow does not permit reopening or reparsing the input.
fn[I] compile_original_terminal_content_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  contracts : @local.ClientInstalledSequenceContracts,
  occurrence : (Int32, Int32),
  result_policy : (String, String)?,
  body : NativeClientSubmittedRequestBody?,
  retain : (NativeClientSubmittedRequestBody?) -> Unit,
) -> Result[@host.ClientRunCompilation, NativeLocalTerminalRequestIssue] {
  let (task, step) = occurrence
  guard body is Some(Program(original_body) as holder) &&
    @resources.preparation_body_borrow_value(original_body) is Some(original) &&
    physical_equal(original, prepared) else {
    return Err(TerminalRequestOriginal)
  }
  let limits = @local.request_program_compilation_limits(owner, input) catch {
    issue => return Err(TerminalRequestLimits(issue))
  }
  match return_native_client_submitted_request_body(holder) {
    Ok(_) => retain(None)
    Err(issue) => return Err(TerminalRequestBodyReturn(issue))
  }
  let content = match borrow_native_client_content_plan_input(owner, input) {
    Ok(value) => value
    Err(issue) => return Err(TerminalRequestBody(issue))
  }
  retain(Some(content))
  guard content is Program(borrowed) &&
    @resources.preparation_body_borrow_value(borrowed) is Some(selected) &&
    physical_equal(selected, prepared) else {
    return Err(TerminalRequestOriginal)
  }
  guard @host.prepared_client_terminal_serialization_ceilings(prepared)
    is Some((rows, bytes)) else {
    return Err(TerminalRequestCeiling)
  }
  let graph = try {
    if @host.prepared_client_has_checked_sources(prepared) {
      @local.prepare_request_acquired_serialization_graph(
        owner,
        input,
        task,
        step,
        rows,
        bytes,
        true,
        contracts,
        manifests=local_request_compilation_manifests,
        compilation_limits=limits,
      )
    } else {
      let (policy_cid, policy_wire) = result_policy.unwrap()
      @local.prepare_request_serialization_graph(
        owner,
        input,
        task,
        step,
        policy_cid,
        policy_wire,
        rows,
        bytes,
        true,
        contracts,
        manifests=local_request_compilation_manifests,
        compilation_limits=limits,
      )
    }
  } catch {
    issue => return Err(TerminalRequestGraph(issue))
  }
  let compilation = @local.prepare_request_serialization_compilation(
    owner,
    input,
    graph,
    contracts,
    manifests=local_request_compilation_manifests,
    compilation_limits=limits,
  ) catch {
    issue => return Err(TerminalRequestCompilation(issue))
  }
  Ok(@host.Tasks(compilation))
}

///|
/// Adopt the terminal plan and return its original borrowed body before
/// transferring the Request to the existing Content execution.
fn[I] adopt_original_terminal_content_request(
  owner : @local.ClientRequestPreparation[I],
  input : I,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  contracts : @local.ClientInstalledSequenceContracts,
  content : NativeLocalScheduledContent,
  body : NativeClientSubmittedRequestBody?,
  returned : () -> Unit,
) -> Result[@local.ClientInstalledManagedRun, NativeLocalTerminalRequestIssue] {
  guard body is Some(holder) else { return Err(TerminalRequestOriginal) }
  @local.prepare_request_source_free_terminal_module(
    owner,
    input,
    (request, compiled, definition),
    contracts,
    content.ports(),
    local_request_provider_factory,
  ) catch {
    @local.Plan(_) => return Err(TerminalRequestPlan)
    @local.Limits(issue) => return Err(TerminalRequestLimits(issue))
    @local.Module(issue) => return Err(TerminalRequestCompilation(issue))
  }
  match return_native_client_submitted_request_body(holder) {
    Ok(_) => returned()
    Err(issue) => return Err(TerminalRequestBodyReturn(issue))
  }
  @local.begin_request_program_managed_run(owner, request).map_err(issue => {
    TerminalRequestRun(issue)
  })
}
