///|
/// Select the actual completed compiler output on the SAME Request parent.
/// The original initial admission, input, reservation and work history survive.
/// Only fixed continuation controls are constructed; no wrapper census or new
/// allowance is introduced. The capacity never escapes as a mutable Ledger.
pub fn[I] continue_request_program_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[
  @publication_host.PreparedClientProgram,
  ClientRequestPreparationIssue,
] {
  guard owner.phase == ProgramCheck &&
    owner.program_capacity is None &&
    owner.program_check is Some(child) &&
    !child.busy &&
    child.phase == CompilationComplete &&
    child.compiled_program is Some(prepared) &&
    child.check_data is Some(data) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  clear_request_parameter_source(owner)
  // Return the already transferred Source controller's local aliases before
  // selecting the final body. Its output is retained by this exact compiler.
  if owner.program_json is Some(source) {
    match clear_program_json_preparation(source) {
      Err(issue) => return Err(ProgramJson(issue))
      Ok(_) => ()
    }
  }
  owner.phase = Selecting
  child.busy = true
  let next : @resources.PreparationCapacity[
    I,
    @publication_host.PreparedClientProgram,
  ] = match @resources.continue_preparation_capacity(owner.capacity, input) {
    Err(issue) => {
      child.busy = false
      owner.phase = ProgramCheck
      return Err(Capacity(issue))
    }
    Ok(value) => value
  }
  // Retain the same successor before cutting the original child aliases.
  owner.program_capacity = Some(next)
  owner.compiled_program = Some(prepared)
  owner.program_data = Some(data)
  owner._observed_semantic_check_calls = child._observed_semantic_check_calls
  owner._observed_program_compile_calls = child._observed_program_compile_calls
  transfer_program_check_input(child)
  child.busy = false
  owner.program_check = None
  // Keep the SAME immutable checked compiler profile until Request retirement.
  // Default installed module construction consumes it; explicit typed limits
  // still enter through their existing separate constructor arguments.
  owner.program_json = None
  owner.phase = ProgramCompiled
  Ok(prepared)
}

///|
/// Codec dimensions selected by this SAME Request's original checker. This is
/// immutable DATA, not a semantic recheck, capacity grant or current callback.
/// Explicit module limits remain independent arguments on the typed entry.
pub fn[I] request_program_compilation_limits(
  owner : ClientRequestPreparation[I],
  input : I,
) -> @publication_host.ClientPureCompilationLimits raise ClientRequestProgramPlanIssue {
  guard owner.input is Some(original) && physical_equal(original, input) else {
    raise Preparation(ForeignOriginal)
  }
  guard (
      owner.phase == ProgramCompiled ||
      owner.phase == ProgramPlanQuoted ||
      owner.phase == ProgramPlanReserved
    ) &&
    owner.compiled_program is Some(_) &&
    owner.program_capacity is Some(_) &&
    owner.computation_limits is Some(selected) else {
    raise Preparation(WrongPhase)
  }
  let standard = @publication_host.client_standard_pure_compilation_limits()
  let codec = selected.checking.compilation.artifacts
  {
    ..standard,
    max_wire_bytes: codec.bytes,
    max_executable_plan_bytes: codec.bytes,
    max_nodes: codec.nodes,
    max_depth: codec.depth,
  }
}

///|
/// Check the original prepared source inputs before issuing a Plan or Explanation.
fn prepared_request_source_plan_supported(
  program : @publication_host.PreparedClientProgram,
) -> Bool {
  !@publication_host.prepared_client_pure_plan_inputs_unsupported(program) &&
  @publication_host.client_checked_source_publication_policy_available(
    @strategy.graph_program(@publication_host.prepared_client_graph(program)),
  )
}

///|
/// Fund the selected Plan/module constructor before the existing caller enters
/// it. These new arrays/sequence/Plan data coexist with the retained compiler;
/// reuse its original dimensions once, not another parse/check or Plan quote.
fn[I] request_program_plan_quote(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[(Int64, Int64), ClientRequestPreparationIssue] {
  guard (
      owner.phase == ProgramCompiled ||
      owner.phase == ProgramPlanQuoted ||
      owner.phase == ProgramPlanReserved ||
      owner.phase == ProgramPlanReserved ||
      owner.phase == ModelPlanReserved ||
      owner.phase == ContentPlanReserved
    ) &&
    owner.program_capacity is Some(capacity) &&
    owner.program_data is Some(data) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if owner.phase == ProgramCompiled {
    guard owner.compiled_program is Some(program) else {
      return Err(WrongPhase)
    }
    let graph = @publication_host.prepared_client_graph(program)
    if !prepared_request_source_plan_supported(program) {
      return Err(CheckedSourcePlanUnsupported)
    }
    guard installed_text_bound_views_layout(graph) is Some(text_bound_views) else {
      return Err(Policy)
    }
    let (r, e) = match
      original_request_plan_construction_quote(
        capacity,
        input,
        data,
        graph=Some(graph),
        text_bound_views~,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    guard owner.compiled_program is Some(prepared) &&
      installed_direct_occurrences_layout(
        @strategy.graph_captured_prefix(
          @publication_host.prepared_client_graph(prepared),
        ),
      )
      is Some((selector_retained, selector_execution)) &&
      @execution.checked_preparation_add_product(r, selector_retained, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(e, selector_execution, 1L)
      is Some(e) else {
      return Err(Policy)
    }
    // The checked Program, never caller DATA, selects this fixed quotation
    // scratch. It must be in the ORIGINAL Plan reservation: the first Whole
    // domain grow cannot retroactively back its own layout evaluation.
    let whole_quotation = if @checked.source_execution_count(
        @strategy.graph_program(graph),
      ) >
      0 {
      request_whole_source_initial_quotation_bytes
    } else {
      0L
    }
    guard @execution.checked_preparation_add_product(r, whole_quotation, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(e, whole_quotation, 1L)
      is Some(e) else {
      return Err(Policy)
    }
    guard @publication_host.prepared_client_composed_infer_count(
        owner.compiled_program.unwrap(),
      )
      is Some(model_count) else {
      return Err(CheckedPlanUnsupported)
    }
    guard installed_model_selection_layout(model_count)
      is Some((model_r, model_e)) &&
      @execution.checked_preparation_add_product(r, model_r, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(e, model_e, 1L) is Some(e) else {
      return Err(Policy)
    }
    // The shared Compute constructor now retains its original tail execution
    // aggregate. This is one fixed scalar, not another Plan or policy knob.
    if e > 9223372036854775807L - installed_compute_tail_inventory_bytes {
      return Err(Policy)
    }
    owner.program_plan_quote = Some(
      (r, e + installed_compute_tail_inventory_bytes),
    )
    owner.phase = ProgramPlanQuoted
  }
  Ok(owner.program_plan_quote.unwrap())
}

///|
/// Back the existing timed Host constructor before it issues the first Run,
/// Definition or QueryTime. The compiler original and all prior growth stay on
/// this same Request. The cached absolute target permits a declined grow to
/// resume without another compiler, quote, constructor or reservation owner.
pub fn[I] reserve_request_query_time_invocation(
  owner : ClientRequestPreparation[I],
  input : I,
  compilation : @publication_host.ClientRunCompilation,
) -> Unit raise ClientRequestProgramPlanIssue {
  guard owner.phase == ProgramPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(_) &&
    owner.program_capacity is Some(capacity) &&
    owner.program_compilation is Some(artifact) &&
    physical_equal(artifact, compilation) &&
    !owner.program_body_attempted else {
    raise Preparation(ForeignOriginal)
  }
  let target = match owner.program_invocation_quote {
    Some(target) => target
    None => {
      guard owner.program_artifact_geometry is Some(geometry) &&
        request_query_time_invocation_extent(geometry)
        is Some((retained, execution)) else {
        raise Preparation(Policy)
      }
      let (r, e) = match
        @resources.preparation_capacity_working_extents(capacity, input) {
        Err(issue) => raise Preparation(Capacity(issue))
        Ok(value) => value
      }
      guard @execution.checked_preparation_add_product(r, retained, 1L)
        is Some(r) &&
        @execution.checked_preparation_add_product(e, execution, 1L) is Some(e) else {
        raise Preparation(Policy)
      }
      let target = (r, e)
      owner.program_invocation_quote = Some(target)
      target
    }
  }
  owner.phase = Selecting
  let reserved : Result[Unit, ClientRequestProgramPlanIssue] = preparation_module_call(
    () => {
      let result = @resources.reserve_working_preparation_phase(
        capacity,
        input,
        target.0,
        target.1,
      )
      owner.phase = ProgramPlanReserved
      result.map_err(issue => Preparation(Capacity(issue)))
    },
    (
    // A foreign current throw cannot leave the constructor open for replay.
    // Original input/quote and occupied capacity remain for existing cleanup.
    ) => if owner.phase == Selecting { owner.phase = ProgramBodyFailed },
  )
  if reserved is Err(issue) {
    raise issue
  }
}

///|
// One bounded invocation group: checked views of the original emitted Plan and
// material plus prepared/auth/Definition metadata. The three metadata codecs are
// the existing100000-byte/10000-node/100-depth issuers, never multiplied by tasks.
// The shared trusted control group is prepaid by the initial Request entrance.
fn request_query_time_invocation_extent(
  original : @publication_host.ClientPureCompilationConstruction,
) -> (Int64, Int64)? {
  let mut retained = 0L
  let mut scratch = 0L
  for
    geometry in [
      original.executable_plan,
      original.material,
      (100000, 10000, 100),
      (100000, 10000, 100),
      (100000, 10000, 100),
    ] {
    guard program_artifact_parse_layout(geometry) is Some(parse) &&
      @execution.preparation_representation_cost(parse.value) is Some(value) &&
      @execution.preparation_representation_cost(parse.temporary)
      is Some(temporary) &&
      @execution.checked_preparation_add_product(retained, value, 1L)
      is Some(next) &&
      compilation_writer_ancestry_layout(
        geometry.1,
        geometry.2,
        geometry.1,
        1,
        1,
        geometry.0,
      )
      is Some(writer) &&
      @execution.preparation_representation_cost(writer) is Some(writer) &&
      @execution.checked_preparation_add_product(
        next,
        geometry.0.to_int64(),
        4L,
      )
      is Some(next) else {
      return None
    }
    retained = next
    scratch = Int64::max(scratch, Int64::max(temporary, writer))
  }
  // A restored original Definition is JSON-parsed by the same JS constructor
  // before native admission. Its input is fenced at100000 UTF16units there;
  // every value needs at least one unit. The existing logical value-node tariff
  // bounds that one live parse, separately from native successful-codec nodes.
  guard @execution.checked_preparation_add_product(
      200000L,
      100000L,
      @execution.execution_capacity_node_bytes(),
    )
    is Some(restored_parse) &&
    @execution.checked_preparation_add_product(
      retained,
      Int64::max(scratch, restored_parse),
      1L,
    )
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
pub fn[I] reserve_request_program_plan(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if owner.phase != ProgramCompiled && owner.phase != ProgramPlanQuoted {
    return Err(WrongPhase)
  }
  let (r, e) = match request_program_plan_quote(owner, input) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let capacity = owner.program_capacity.unwrap()
  owner.phase = Selecting
  let result = @resources.reserve_working_preparation_phase(
    capacity, input, r, e,
  )
  owner.phase = if result is Ok(_) {
    ProgramPlanReserved
  } else {
    ProgramPlanQuoted
  }
  result.map_err(issue => Capacity(issue))
}

///|
/// Original immutable constructor input on the SAME reservation, not a ready
/// Plan/body or Run permission. Existing borrowers keep it live during awaits,
/// failed construction and actual retirement, using the common return engine.
pub fn[I] borrow_request_program_plan_input(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  ClientRequestPreparationIssue,
] {
  if owner.phase == ModelPlanReserved || owner.phase == ContentPlanReserved {
    return Err(WrongPhase)
  }

  let (r, e) = match request_program_plan_quote(owner, input) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let capacity = owner.program_capacity.unwrap()
  let prepared = owner.compiled_program.unwrap()
  let reserved = owner.phase == ProgramPlanReserved
  // An already reserved phase may contain later domain growth. Preserve its
  // current extent; never reapply an earlier, smaller quote or recalculate it.
  let (r, e) = if reserved {
    match @resources.preparation_capacity_working_extents(capacity, input) {
      Err(issue) => return Err(Capacity(issue))
      Ok(value) => value
    }
  } else {
    (r, e)
  }
  owner.phase = Selecting
  let result = @resources.reserve_preparation_construction_input(
    capacity, input, prepared, r, e,
  )
  owner.phase = if result is Ok(_) || reserved {
    ProgramPlanReserved
  } else {
    ProgramPlanQuoted
  }
  result.map_err(issue => Capacity(issue))
}

///|
/// Bind the actual same-owner installed Plan/configuration after its funded
/// constructor returns. No body or Plan is reconstructed. Retain the full peak
/// across this handoff; retired scratch is not guessed from a returned value.
pub fn[I] complete_request_program_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledManagedSourceFreePreparation,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.program_model is None &&
    plan.owner is Pure(prepared) &&
    (
      installed_managed_run_purpose_supported(prepared) ||
      (
        owner.program_domain_compilation_inputs
        is Some(RequestSerializationCompilation(_, _, contracts, original)) &&
        physical_equal(plan.installed_contracts, contracts) &&
        plan.compilation is Some(@publication_host.Tasks(compilation)) &&
        compilation.serialization is Some(component) &&
        physical_equal(component, original)
      )
    ) else {
    return Err(WrongPhase)
  }
  complete_request_program_preparation_owned(owner, input, plan)
}

///|
// Fixed ordinary/Model callers selected their original purpose and Plan.
// Share only the exact same body completion and peak reservation handoff.
fn[I] complete_request_program_preparation_owned(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledManagedSourceFreePreparation,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard !owner.debug_plan_read &&
    owner.phase == ProgramPlanReserved &&
    owner.program_capacity is Some(capacity) &&
    owner.compiled_program is Some(prepared) &&
    plan.owner is Pure(original_prepared) &&
    physical_equal(original_prepared, prepared) &&
    plan.configuration is Some(_) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  let (r, e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => return Err(Capacity(issue))
    Ok(value) => value
  }
  owner.program_source_free = Some(plan)
  owner.program_body_attempted = true
  owner.phase = Selecting
  let result = @resources.complete_preparation_capacity(
    capacity, input, prepared, r, e,
  )
  owner.phase = if result is Ok(_) {
    ProgramBodyReady
  } else {
    ProgramBodyFailed
  }
  result.map_err(issue => Capacity(issue))
}

///|
pub suberror ClientRequestProgramPlanIssue {
  CapacityExceeded(ClientPreparationCapacityRefusal)
  Preparation(ClientRequestPreparationIssue)
  Installed(ClientInstalledManagedRunIssue)
  Construction(@publication_host.ClientValuesExecutablePlanIssue)
  TaskCompilation(@publication_host.ClientTaskCompilationIssue)
  QueryTime(@publication_host.ClientQueryTimeIssue)
  SerializationGraph(@publication_host.ClientSerializationPlanGraphIssue)
  ModelGraph(@publication_host.ClientInferPlanGraphIssue)
  ModelBinding(@publication.RunEvidenceValueIssue)
  ModelSource(@row_source_host.RowHostIssue)
  ContentQuery(ClientLocalQueryIssue)
  ContentSource(@row_source_host.RowHostIssue)
  EffectMaterials(@publication_host.ClientEffectRunMaterialsIssue)
  InferMaterials(@publication_host.ClientTaskRunMaterialsIssue)
  TaskMaterials(@publication_host.ClientTaskRunMaterialsIssue)
}

///|
/// Read the original pre-admission compiler budget cause only. This callback-
/// free diagnostic does not admit input, currentness, a Run or physical cleanup.
/// All other original causes remain unclassified at this projection.
pub fn request_program_plan_issue_is_sequence_limit(
  issue : ClientRequestProgramPlanIssue,
) -> Bool {
  match issue {
    Installed(Sequence(SequenceLimit))
    | Construction(TaskGraph(Fragment(Pipeline(Sequence(SequenceLimit))))) =>
      true
    _ => false
  }
}

///|
/// Emit and retain the original execution compilation before its module when
/// the invocation must bind QueryTime to an admitted Run first. The same input,
/// contracts, factory identity and existing measured writer receipt are retained.
/// This is neither a ready module nor another Root or compiler implementation.
pub fn[I] prepare_request_program_compilation(
  owner : ClientRequestPreparation[I],
  input : I,
  contracts : ClientInstalledSequenceContracts,
  manifests~ : @publication_host.ClientCompilationManifests,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  fund_query_time~ : Bool = false,
) -> @publication_host.ClientRunCompilation raise ClientRequestProgramPlanIssue {
  if owner.program_compilation is Some(_) {
    raise Preparation(WrongPhase)
  }
  let prepared = retain_request_program_module_inputs(
    owner,
    input,
    contracts,
    None,
    manifests~,
    compilation_limits~,
    retained_output~,
    provider_factory~,
  )
  owner.phase = Selecting
  let selected : Result[
    @publication_host.ClientRunCompilation,
    ClientRequestProgramPlanIssue,
  ] = preparation_module_call(
    () => {
      match
        @publication_host.bind_prepared_client_compiler_contracts(
          prepared,
          contracts.original.value.ordered_contract,
        ) {
        Err(_) => return Err(Preparation(ForeignOriginal))
        Ok(_) => ()
      }
      let artifact = prepare_request_compilation_owned(
        owner,
        input,
        prepared,
        manifests,
        compilation_limits,
        None,
      ) catch {
        issue => return Err(issue)
      }
      owner.phase = ProgramPlanReserved
      Ok(artifact)
    },
    () => {
      ignore(finish_request_program_artifact_work(owner))
      if owner.phase == Selecting {
        owner.phase = ProgramBodyFailed
      }
    },
  )
  let artifact = match selected {
    Ok(artifact) => artifact
    Err(issue) => raise issue
  }
  if fund_query_time &&
    !@publication_host.prepared_client_has_checked_sources(prepared) {
    match @publication_host.prepared_client_requires_query_time(prepared) {
      Ok(false) => ()
      Ok(true) => reserve_request_query_time_invocation(owner, input, artifact)
      Err(issue) => raise QueryTime(issue)
    }
  }
  artifact
}

///|
/// Borrow only the SAME still-working Request's already retained compiler.
/// This does not recompile, complete a module, issue a Run or check current;
/// the original caller retains those separate admission responsibilities.
pub fn[I] request_program_compilation_original(
  owner : ClientRequestPreparation[I],
  input : I,
) -> @publication_host.ClientRunCompilation? {
  guard (owner.phase == ProgramPlanReserved || owner.phase == ModelPlanReserved) &&
    owner.input is Some(original) &&
    physical_equal(original, input) else {
    return None
  }
  owner.program_compilation
}

///|
/// Use the invocation funded by ordinary Values preparation. The definition
/// supplies the original sample on first execution and on an unstarted replay.
pub fn[I] restore_request_program_query_time_invocation(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> (
  @publication_host.ClientQueryTimePreparation,
  @publication_host.ClientRequestIdentity,
  @publication_host.ClientCompiledRun,
  @publication.PublicationContract,
)? raise ClientRequestProgramPlanIssue {
  if owner.program_invocation_quote is None {
    return None
  }
  guard owner.phase == ProgramPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(prepared) else {
    raise Preparation(ForeignOriginal)
  }
  match
    @publication_host.restore_client_query_time_preparation(
      prepared, compiled, definition, request,
    ) {
    Ok(time) => Some((time, request, compiled, definition))
    Err(issue) => raise QueryTime(issue)
  }
}

///|
/// Construct the selected installed Plan/module from the SAME completed
/// compiler output. Variable sequence/Plan data uses the existing retained
/// estimate once, before construction. Fixed provider/control wrappers remain
/// trusted Host overhead; no closed-Values census or second checker is used.
/// No raw Prepared leaves this call: the next original body borrower reads it
/// only after the Plan/configuration and capacity completion are retained.
pub fn[I] prepare_request_program_module_body(
  owner : ClientRequestPreparation[I],
  input : I,
  contracts : ClientInstalledSequenceContracts,
  manifests~ : @publication_host.ClientCompilationManifests,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  source_free_max_work~ : Int32? = None,
  invocation~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
    @publication_host.ClientCompiledRun,
    @publication.PublicationContract,
  )? = None,
  runtime_compilation_limits~ : @publication_host.ClientPureCompilationLimits? = None,
  requirements~ : ClientLocalRequirements? = None,
) -> Unit raise ClientRequestProgramPlanIssue {
  prepare_request_program_module_body_owned(
    owner,
    input,
    contracts,
    None,
    manifests~,
    compilation_limits~,
    retained_output~,
    provider_factory~,
    invocation~,
    source_free_max_work~,
    runtime_compilation_limits~,
    requirements~,
  )
}

///|
/// Preserve the captured Plan's actual original compilation under the SAME
/// artifact measurement/work and Request capacity as the source-free path.
/// Plan construction and its supplied domain must already be backed.
pub fn[I] prepare_request_capture_module_body(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledManagedCapturePlan,
  manifests~ : @publication_host.ClientCompilationManifests,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  invocation~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
    @publication_host.ClientCompiledRun,
    @publication.PublicationContract,
  )? = None,
  dispatch_materials~ : ClientCapturedTaskMaterialsSelection? = None,
) -> Unit raise ClientRequestProgramPlanIssue {
  guard plan.configuration is Some(configuration) else {
    raise Installed(Unsupported)
  }
  prepare_request_program_module_body_owned(
    owner,
    input,
    plan.installed_contracts,
    Some(plan),
    manifests~,
    compilation_limits~,
    retained_output=configuration.retained_output,
    provider_factory~,
    invocation~,
    dispatch_materials~,
  )
}

///|
fn[I] retain_request_program_module_inputs(
  owner : ClientRequestPreparation[I],
  input : I,
  contracts : ClientInstalledSequenceContracts,
  captured : ClientInstalledManagedCapturePlan?,
  manifests~ : @publication_host.ClientCompilationManifests,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
) -> @publication_host.PreparedClientProgram raise ClientRequestProgramPlanIssue {
  let terminal_content = match owner.program_domain_compilation_inputs {
    Some(RequestSerializationCompilation(_, _, original_contracts, component)) => {
      let selected = match captured {
        Some(plan) => plan.serialization
        None =>
          owner.program_source_free.bind(
            installed_source_free_serialization_original,
          )
      }
      physical_equal(contracts, original_contracts) &&
      selected is Some(original) &&
      physical_equal(original, component)
    }
    _ => false
  }
  if owner.program_model is Some(_) ||
    (owner.program_domain_compilation_inputs is Some(_) && !terminal_content) ||
    owner.program_body_attempted ||
    owner.program_artifact_work is Some(_) ||
    owner.program_artifact_work_issue is Some(_) {
    raise Preparation(WrongPhase)
  }
  if owner.phase != ProgramPlanReserved {
    match reserve_request_program_plan(owner, input) {
      Err(issue) => raise Preparation(issue)
      Ok(_) => ()
    }
  }
  guard owner.phase == ProgramPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(prepared) else {
    raise Preparation(ForeignOriginal)
  }
  if !terminal_content && !installed_managed_run_purpose_supported(prepared) {
    raise Installed(Unsupported)
  }
  match (owner.program_captured, captured) {
    (Some(original), Some(plan)) if !physical_equal(original, plan) =>
      raise Preparation(ForeignOriginal)
    (Some(_), None) => raise Preparation(ForeignOriginal)
    _ => ()
  }
  if captured is Some(plan) {
    if !physical_equal(plan.prepared, prepared) ||
      !physical_equal(plan.installed_contracts, contracts) ||
      plan.values_body != contracts.original.values_body ||
      plan.fragment_body != contracts.original.fragment_body ||
      plan.ordered_body != contracts.original.ordered_body ||
      !plan.configuration
      .map(configuration => configuration.retained_output == retained_output)
      .unwrap_or(false) ||
      owner.program_source_free is Some(_) {
      raise Preparation(ForeignOriginal)
    }
    // Retain the original selected Plan before any callback/measurement can
    // fail. This adds no second compilation or cleanup owner.
    owner.program_captured = Some(plan)
  }
  if owner.program_artifact_inputs
    is Some(
      (
        original_manifests,
        original_limits,
        original_contracts,
        original_output,
        original_factory,
      ),
    ) {
    if !physical_equal(original_manifests, manifests) ||
      original_limits != compilation_limits ||
      !physical_equal(original_contracts, contracts) ||
      original_output != retained_output ||
      !physical_equal(original_factory, provider_factory) {
      raise Preparation(ForeignOriginal)
    }
  } else {
    owner.program_artifact_inputs = Some(
      (
        manifests, compilation_limits, contracts, retained_output, provider_factory,
      ),
    )
  }
  prepared
}

///|
fn[I] prepare_request_program_module_body_owned(
  owner : ClientRequestPreparation[I],
  input : I,
  contracts : ClientInstalledSequenceContracts,
  captured : ClientInstalledManagedCapturePlan?,
  manifests~ : @publication_host.ClientCompilationManifests,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  source_free_max_work~ : Int32? = None,
  invocation~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
    @publication_host.ClientCompiledRun,
    @publication.PublicationContract,
  )? = None,
  runtime_compilation_limits~ : @publication_host.ClientPureCompilationLimits? = None,
  requirements~ : ClientLocalRequirements? = None,
  dispatch_materials~ : ClientCapturedTaskMaterialsSelection? = None,
) -> Unit raise ClientRequestProgramPlanIssue {
  guard !owner.debug_plan_read else { raise Preparation(WrongPhase) }
  let prepared = retain_request_program_module_inputs(
    owner,
    input,
    contracts,
    captured,
    manifests~,
    compilation_limits~,
    retained_output~,
    provider_factory~,
  )
  guard client_local_source_free_max_work(source_free_max_work) is Some(_) else {
    raise Preparation(Policy)
  }
  if captured is None {
    // A retry must retain the original selection and its quote.
    if (
        owner.program_source_free_work_selection is Some(original) &&
        original != source_free_max_work
      ) ||
      (
        owner.program_source_free is Some(original) &&
        original.capacity_plan.imports.values.max_work !=
        @execution.materialized_work_limit(source_free_max_work)
      ) {
      raise Preparation(ForeignOriginal)
    }
    owner.program_source_free_work_selection = Some(source_free_max_work)
  } else if source_free_max_work is Some(_) {
    raise Preparation(Policy)
  }
  owner.phase = Selecting
  let result : Result[Unit, ClientRequestProgramPlanIssue] = preparation_module_call(
    () => {
      let installed = contracts.original
      // These are the original invocation objects, not a clock value or a
      // caller-supplied proof. Bind only the compiler retained by this parent.
      let query_time = match invocation {
        Some((original, request, compiled, definition)) => {
          guard owner.program_compilation is Some(artifact) else {
            return Err(Preparation(WrongPhase))
          }
          if !@publication_host.client_compiled_run_matches_pure_compilation(
              compiled, prepared, artifact,
            ) {
            return Err(Preparation(ForeignOriginal))
          }
          if captured is Some(plan) &&
            (
              !physical_equal(plan.request, request) ||
              !(plan._observed_query_time is Some(selected) &&
              physical_equal(selected, original))
            ) {
            return Err(Preparation(ForeignOriginal))
          }
          match
            @publication_host.client_query_time_preparation_context_for_run(
              original, prepared, compiled, definition, request,
            ) {
            Err(issue) => return Err(QueryTime(issue))
            Ok(_) => ()
          }
          Some((original, request))
        }
        None => {
          if captured is Some(plan) && plan._observed_query_time is Some(_) {
            return Err(Preparation(WrongPhase))
          }
          None
        }
      }
      // Forward the exact already-admitted immutable catalogue before any
      // module callback, measurement or retained compiler emission exists.
      if owner.program_compilation is None {
        match
          @publication_host.bind_prepared_client_compiler_contracts(
            prepared,
            installed.value.ordered_contract,
          ) {
          Err(_) => return Err(Preparation(ForeignOriginal))
          Ok(_) => ()
        }
      }
      let plan = if captured is Some(_) {
        None
      } else {
        Some(
          match owner.program_source_free {
            Some(original) => original
            None =>
              match
                prepare_installed_managed_source_free_with_contracts(
                  prepared,
                  contracts,
                  installed.values_body,
                  installed.fragment_body,
                  installed.ordered_body,
                  retained_output~,
                  provider_factory~,
                  query_time~,
                  source_free_max_work~,
                  compilation_limits=runtime_compilation_limits,
                  requirements~,
                ) {
                Err(issue) => return Err(Installed(issue))
                Ok(value) => {
                  owner.program_source_free = Some(value)
                  value
                }
              }
          },
        )
      }
      // The Request already backs this original body and constructor. The
      // Plan's whole-Run maxima remain runtime policy DATA; each actual task
      // reserves/grows on this same finite Ledger before its allocation.
      if plan is Some(_) {
        guard owner.program_capacity is Some(capacity) else {
          return Err(Preparation(WrongPhase))
        }
        match
          check_preparation_owned_body_limits(owner.initial, input, capacity) {
          Err(InsufficientCapacity) => {
            // Preserve the existing typed pre-admission refusal for an actual
            // body deficit. Whole-run policy DATA cannot supply these amounts.
            let available = match
              preparation_initial_limits(owner.initial, input) {
              Err(issue) => return Err(Installed(Resource(issue)))
              Ok(value) => value
            }
            let (retained, execution) = match
              @resources.preparation_capacity_working_extents(capacity, input) {
              Err(issue) => return Err(Installed(Preparation(issue)))
              Ok(value) => value
            }
            return Err(
              CapacityExceeded({
                phase: "source_free_plan",
                dimension: if retained > available.retained_bytes {
                  "retention"
                } else {
                  "execution"
                },
                required_retention: retained,
                required_execution: execution,
                available_retention: available.retained_bytes,
                available_execution: available.execution_bytes,
              }),
            )
          }
          Err(issue) => return Err(Installed(issue))
          Ok(_) => ()
        }
      }
      let artifact = prepare_request_compilation_owned(
        owner,
        input,
        prepared,
        manifests,
        compilation_limits,
        None,
      ) catch {
        issue => return Err(issue)
      }
      owner.phase = ProgramPlanReserved
      let (completed, staged_material) = match captured {
        Some(original) => {
          original.compilation = Some(artifact)
          let material = match dispatch_materials {
            None => None
            Some(selected) => {
              guard owner.program_capacity is Some(capacity) else {
                return Err(Preparation(WrongPhase))
              }
              let material = construct_request_capture_task_materials(
                owner, input, capacity, original, selected,
              ) catch {
                issue => return Err(issue)
              }
              Some((selected.retain, material))
            }
          }
          (
            complete_request_capture_preparation(owner, input, original),
            material,
          )
        }
        None => {
          let original = plan.unwrap()
          original.compilation = Some(artifact)
          (complete_request_program_preparation(owner, input, original), None)
        }
      }
      if completed is Ok(_) {
        // The actual Plan now owns its compilation. Measurement/retry DATA
        // has no subsequent consumer; do not retain another per-task graph
        // inventory through the SDK body borrower or the eventual Run.
        // The artifact call has already retired only its returned scratch.
        // Keep all remaining constructor/measurement inventory charged.
        owner.program_measurement_quote = None
        owner.program_artifact_geometry = None
        owner.program_artifact_quote = None
        owner.program_artifact_inputs = None
        owner.program_compilation = None
        owner.program_domain_compilation_inputs = None
        if staged_material is Some((retain, value)) {
          retain(value)
        }
      }
      completed.map_err(issue => Preparation(issue))
    },
    () => {
      // This SAME scope runs after synchronous foreign unwind as well. The
      // original output cell was retained before entry; no replay is needed
      // to close its existing work receipt or preserve an observed prefix.
      ignore(finish_request_program_artifact_work(owner))
      if owner.phase == Selecting {
        owner.phase = ProgramBodyFailed
      }
    },
  )
  match result {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}

///|
// SAME measure/absolute grow/work receipt for ordinary and selected Model
// compilers. Callers retain their original module or Graph before entry.
fn[I] prepare_request_compilation_owned(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  manifests : @publication_host.ClientCompilationManifests,
  compilation_limits : @publication_host.ClientPureCompilationLimits,
  model_content_policy_wire : String?,
) -> @publication_host.ClientRunCompilation raise ClientRequestProgramPlanIssue {
  if owner.program_compilation is Some(original) {
    return original
  }
  let limits = compilation_limits
  let domain = owner.program_domain_compilation_inputs
  let source_free_wire = match domain {
    Some(
      RequestModelCompilation(_, _, _, _)
      | RequestModelsCompilation(_, _, _, _),
    ) if @publication_host.checked_client_content_requires_source_free_policy(
        @publication_host.prepared_client_graph(prepared),
      ) => {
      guard model_content_policy_wire is Some(wire) else {
        raise Preparation(Policy)
      }
      Some(wire)
    }
    _ => None
  }
  let continuation_phase = match domain {
    Some(RequestEffectKeyedGraphConstruction(_, _, _, _))
    | Some(RequestEffectKeyedGraph(_, _, _, _))
    | Some(RequestModelRecovery(_, _))
    | Some(RequestSerializationGraph(_, _, _, _))
    | Some(RequestModelGraphConstruction(_, _, _, _))
    | Some(RequestModelGraph(_, _, _, _))
    | Some(RequestModelGraphs(_, _, _, _)) => raise Preparation(WrongPhase)
    Some(RequestModelCompilation(_, _, _, _)) => ModelPlanReserved
    Some(RequestModelsCompilation(selected_manifests, selected_limits, _, _)) => {
      if !physical_equal(selected_manifests, manifests) ||
        selected_limits != limits {
        raise Preparation(ForeignOriginal)
      }
      ModelPlanReserved
    }
    Some(RequestSerializationCompilation(_, _, _, _)) => ContentPlanReserved
    None => ProgramPlanReserved
  }
  let sequence = @publication_host.prepared_client_values_sequence_limits(
    prepared,
  )
  let geometry = match owner.program_artifact_geometry {
    Some(original) => original
    None => {
      let capacity = owner.program_capacity.unwrap()
      let (r, e) = match owner.program_measurement_quote {
        Some(original) => original
        None => {
          // This is the actual measurement's variable returned storage,
          // not codec headroom, fixed call wrappers or its nested helpers.
          let units = match
            (match domain {
              Some(RequestEffectKeyedGraphConstruction(_, _, _, _))
              | Some(RequestEffectKeyedGraph(_, _, _, _))
              | Some(RequestModelRecovery(_, _))
              | Some(RequestSerializationGraph(_, _, _, _))
              | Some(RequestModelGraphConstruction(_, _, _, _))
              | Some(RequestModelGraph(_, _, _, _))
              | Some(RequestModelGraphs(_, _, _, _)) =>
                raise Preparation(WrongPhase)
              Some(RequestModelCompilation(_, _, _, graph)) =>
                @publication_host.prepared_client_model_measurement_storage(
                  prepared,
                  [graph],
                  limits,
                )
              Some(RequestModelsCompilation(_, _, _, graphs)) =>
                @publication_host.prepared_client_model_measurement_storage(
                  prepared, graphs, limits,
                )
              Some(RequestSerializationCompilation(_, _, _, component)) =>
                @publication_host.prepared_client_serialization_measurement_storage(
                  prepared, component, limits,
                )
              None =>
                @publication_host.prepared_client_pure_measurement_storage(
                  prepared, limits,
                )
            }) {
            Err(issue) => raise Construction(issue)
            Ok(value) => value
          }
          guard @execution.preparation_representation_cost(units) is Some(bytes) else {
            raise Preparation(Policy)
          }
          let (r, e) = match
            @resources.preparation_capacity_working_extents(capacity, input) {
            Err(issue) => raise Preparation(Capacity(issue))
            Ok(value) => value
          }
          guard @execution.checked_preparation_add_product(r, bytes, 1L)
            is Some(r) &&
            @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) else {
            raise Preparation(Policy)
          }
          owner.program_measurement_quote = Some((r, e))
          (r, e)
        }
      }
      match
        @resources.reserve_working_preparation_phase(capacity, input, r, e) {
        Err(issue) => {
          owner.phase = continuation_phase
          raise Preparation(Capacity(issue))
        }
        Ok(_) => ()
      }
      match
        (match domain {
          Some(RequestEffectKeyedGraphConstruction(_, _, _, _))
          | Some(RequestEffectKeyedGraph(_, _, _, _))
          | Some(RequestModelRecovery(_, _))
          | Some(RequestSerializationGraph(_, _, _, _))
          | Some(RequestModelGraphConstruction(_, _, _, _))
          | Some(RequestModelGraph(_, _, _, _))
          | Some(RequestModelGraphs(_, _, _, _)) =>
            raise Preparation(WrongPhase)
          Some(RequestModelCompilation(_, _, _, graph)) =>
            @publication_host.measure_prepared_client_model_compilation_construction(
              prepared,
              [graph],
              manifests,
              sequence,
              limits,
            )
          Some(RequestModelsCompilation(_, _, _, graphs)) =>
            @publication_host.measure_prepared_client_model_compilation_construction(
              prepared, graphs, manifests, sequence, limits,
            )
          Some(RequestSerializationCompilation(_, _, _, component)) =>
            @publication_host.measure_prepared_client_serialization_compilation_construction(
              prepared, component, manifests, limits,
            )
          None =>
            @publication_host.measure_prepared_client_pure_compilation_construction(
              prepared, manifests, sequence, limits,
            )
        }) {
        Err(issue) => raise Construction(issue)
        Ok(value) => {
          owner.program_artifact_geometry = Some(value)
          value
        }
      }
    }
  }
  let capacity = owner.program_capacity.unwrap()
  let (r, e, artifact_scratch) = match owner.program_artifact_quote {
    Some(original) => original
    None => {
      let policy_extent = match source_free_wire {
        None => 0L
        Some(wire) => {
          guard serialization_source_free_policy_construction_cost(wire)
            is Some(extent) else {
            raise Preparation(Policy)
          }
          extent
        }
      }
      guard program_artifact_construction_extents(geometry)
        is Some((retained, scratch)) &&
        @execution.checked_preparation_add_product(scratch, policy_extent, 1L)
        is Some(scratch) &&
        @execution.checked_preparation_add_product(retained, scratch, 1L)
        is Some(bytes) else {
        raise Preparation(Policy)
      }
      let (r, e) = match
        @resources.preparation_capacity_working_extents(capacity, input) {
        Err(issue) => raise Preparation(Capacity(issue))
        Ok(value) => value
      }
      // Only the returned artifact escapes this constructor. Nonescaping
      // parser/writer scratch is simultaneous execution, not retained output.
      guard @execution.checked_preparation_add_product(r, retained, 1L)
        is Some(r) &&
        @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) else {
        raise Preparation(Policy)
      }
      owner.program_artifact_quote = Some((r, e, scratch))
      (r, e, scratch)
    }
  }
  match @resources.reserve_working_preparation_phase(capacity, input, r, e) {
    Err(issue) => {
      // The original module, immutable measurement and absolute quote
      // survive a declined grow. Never repeat its factory on continuation.
      owner.phase = continuation_phase
      raise Preparation(Capacity(issue))
    }
    Ok(_) => ()
  }
  let source_free_policy = match source_free_wire {
    None => None
    Some(wire) =>
      match
        @publication_host.admit_source_free_result_policy_body(
          "sha256:" + @sha.hex(@utf8.encode(wire)),
          wire,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(policy) => Some(policy)
        Err(_) => raise Preparation(Policy)
      }
  }
  // The original hash and text writers each visit at most the quoted
  // complete Plan value nodes. This bounds only this known dimension;
  // string, parser, contract and other compiler work is not inferred here.
  let work = match
    @resources.begin_preparation_phase_work64(
      capacity,
      input,
      @resources.ExecutionPlan,
      2L * geometry.executable_plan.1.to_int64(),
    ) {
    Err(issue) => raise Preparation(Work(issue))
    Ok(value) => value
  }
  owner.program_artifact_work = Some(work)
  let attempted : Result[
    @publication_host.ClientRunCompilation,
    ClientRequestProgramPlanIssue,
  ] = match domain {
    Some(RequestEffectKeyedGraphConstruction(_, _, _, _))
    | Some(RequestEffectKeyedGraph(_, _, _, _))
    | Some(RequestModelRecovery(_, _))
    | Some(RequestSerializationGraph(_, _, _, _))
    | Some(RequestModelGraphConstruction(_, _, _, _))
    | Some(RequestModelGraph(_, _, _, _))
    | Some(RequestModelGraphs(_, _, _, _)) => Err(Preparation(WrongPhase))
    Some(RequestModelCompilation(_, _, _, graph)) =>
      @publication_host.issue_measured_client_multi_infer_compilation(
        prepared,
        [graph],
        manifests,
        sequence,
        geometry,
        source_free_policy~,
        nodes_out=Some(owner.program_artifact_plan_encoding_nodes),
      )
      .map(value => @publication_host.ClientRunCompilation::Tasks(value))
      .map_err(issue => TaskCompilation(issue))
    Some(RequestModelsCompilation(_, _, _, graphs)) =>
      @publication_host.issue_measured_client_multi_infer_compilation(
        prepared,
        graphs,
        manifests,
        sequence,
        geometry,
        source_free_policy~,
        nodes_out=Some(owner.program_artifact_plan_encoding_nodes),
      )
      .map(value => @publication_host.ClientRunCompilation::Tasks(value))
      .map_err(issue => TaskCompilation(issue))
    Some(RequestSerializationCompilation(_, _, _, component)) =>
      @publication_host.issue_measured_client_serialization_compilation(
        prepared,
        component,
        manifests,
        geometry,
        nodes_out=owner.program_artifact_plan_encoding_nodes,
      )
      .map(value => @publication_host.ClientRunCompilation::Tasks(value))
      .map_err(issue => TaskCompilation(issue))
    None =>
      @publication_host.issue_measured_client_task_compilation(
        prepared,
        manifests,
        sequence,
        geometry,
        nodes_out=owner.program_artifact_plan_encoding_nodes,
      )
      .map(value => @publication_host.ClientRunCompilation::Tasks(value))
      .map_err(issue => TaskCompilation(issue))
  }
  match finish_request_program_artifact_work(owner) {
    Err(issue) => raise Preparation(issue)
    Ok(_) => ()
  }
  let artifact = match attempted {
    Err(issue) => raise issue
    Ok(value) => value
  }
  owner.program_compilation = Some(artifact)
  // The actual encoder/parser call and its work receipt have returned.
  // Its output graph, wires, measurement and all earlier Request domains
  // remain live. Only the SAME measured constructor's nonescaping scratch
  // can now leave this reservation before runtime borrows the original body.
  let (r, e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(value) => value
  }
  if artifact_scratch > e {
    raise Preparation(Policy)
  }
  match
    @resources.reconcile_working_preparation_phase(
      capacity,
      input,
      r,
      e - artifact_scratch,
    ) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => ()
  }
  if domain is Some(RequestModelCompilation(_, _, _, _)) ||
    domain is Some(RequestModelsCompilation(_, _, _, _)) ||
    domain is Some(RequestSerializationCompilation(_, _, _, _)) {
    // These actual callers issue their first compiled Run/Definition just
    // after receiving this artifact. Back that co-held metadata NOW, rather
    // than treating a raw TaskCompilation as constructor funding.
    reserve_request_domain_run_metadata(owner, input, prepared, artifact)
  }
  artifact
}

///|
// Same existing bounded compiled/admission/Definition packet as the timed
// ordinary constructor, once for the actual Model/Content Run. No invocation
// is issued here and no QueryTime is sampled. The original compiler/Graph,
// material and all earlier grows coexist with these native/JS representations.
fn[I] reserve_request_domain_run_metadata(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  artifact : @publication_host.ClientRunCompilation,
) -> Unit raise ClientRequestProgramPlanIssue {
  guard owner.phase == Selecting &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(original_prepared) &&
    physical_equal(original_prepared, prepared) &&
    owner.program_capacity is Some(capacity) &&
    owner.program_artifact_geometry is Some(geometry) &&
    owner.program_compilation is Some(original_artifact) &&
    physical_equal(original_artifact, artifact) &&
    owner.program_invocation_quote is None &&
    request_query_time_invocation_extent(geometry)
    is Some((retained, execution)) else {
    raise Preparation(ForeignOriginal)
  }
  let (r, e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(value) => value
  }
  guard @execution.checked_preparation_add_product(r, retained, 1L) is Some(r) &&
    @execution.checked_preparation_add_product(e, execution, 1L) is Some(e) else {
    raise Preparation(Policy)
  }
  owner.program_invocation_quote = Some((r, e))
  let result = @resources.reserve_working_preparation_phase(
    capacity, input, r, e,
  )
  guard owner.phase == Selecting &&
    owner.input is Some(same_input) &&
    physical_equal(same_input, input) &&
    owner.compiled_program is Some(same_prepared) &&
    physical_equal(same_prepared, prepared) &&
    owner.program_capacity is Some(same_capacity) &&
    physical_equal(same_capacity, capacity) &&
    owner.program_compilation is Some(same_artifact) &&
    physical_equal(same_artifact, artifact) &&
    owner.program_invocation_quote == Some((r, e)) else {
    raise Preparation(ForeignOriginal)
  }
  match result {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => ()
  }
}

///|
// Work closure is separate from physical/body retirement. The observed
// per-invocation count remains in its original cell after receipt completion,
// body transfer and cleanup; it never becomes current occupancy or a refill.
fn[I] finish_request_program_artifact_work(
  owner : ClientRequestPreparation[I],
) -> Result[Unit, ClientRequestPreparationIssue] {
  if owner.program_artifact_work is Some(work) {
    if !owner.program_artifact_work_charged {
      // A declined finish keeps the original receipt, but must not spend
      // this already returned constructor's observation a second time.
      owner.program_artifact_work_charged = true
      match
        @resources.spend_preparation_phase_work64(
          work,
          owner.program_artifact_plan_encoding_nodes.val,
        ) {
        Err(issue) => owner.program_artifact_work_issue = Some(issue)
        Ok(_) => ()
      }
    }
    match @resources.finish_preparation_phase_work64(work) {
      Err(issue) => {
        owner.program_artifact_work_issue = Some(issue)
        return Err(Work(issue))
      }
      Ok(spent) => {
        owner.program_artifact_work_spent = spent
        owner.program_artifact_work = None
      }
    }
    if owner.program_artifact_work_issue is None &&
      owner.program_artifact_work_spent !=
      owner.program_artifact_plan_encoding_nodes.val {
      owner.program_artifact_work_issue = Some(@resources.InvalidWork)
    }
    if owner.program_artifact_work_issue is Some(issue) {
      return Err(Work(issue))
    }
  }
  Ok(())
}

///|
/// Existing original body token for the fixed manager. Live borrowers keep the
/// reservation during retirement. This neither admits a Run nor proves stop.
pub fn[I] borrow_request_program_preparation(
  owner : ClientRequestPreparation[I],
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  ClientRequestPreparationIssue,
] {
  guard owner.phase == ProgramBodyReady &&
    owner.program_capacity is Some(capacity) else {
    return Err(WrongPhase)
  }
  owner.phase = Selecting
  let result = @resources.borrow_preparation_body(capacity)
  owner.phase = ProgramBodyReady
  result.map_err(issue => Capacity(issue))
}

///|
/// Adopt this SAME initial admission/capacity/installed Plan into the existing
/// preparation-owned source-free Run. Captured Source and Effect consumers
/// retain their separate original Plan contracts; there is no None fallback.
pub fn[I] begin_request_program_managed_run(
  owner : ClientRequestPreparation[I],
  request : @publication_host.ClientRequestIdentity,
) -> Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue] {
  guard !owner.debug_plan_read &&
    owner.phase == ProgramBodyReady &&
    owner.input is Some(input) &&
    owner.program_capacity is Some(capacity) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_source_free is Some(plan) else {
    return Err(ForeignOriginal)
  }
  owner.phase = Selecting
  let result = begin_preparation_owned_installed_managed_run_original(
    owner.initial,
    input,
    capacity,
    prepared,
    request,
    plan,
  )
  match result {
    Err(issue) => {
      owner.phase = ProgramBodyReady
      Err(issue)
    }
    Ok(run) => {
      // The Run has retained its original cleanup custody and body holders.
      // No callback occurs while cutting this consumed parent's heavy aliases.
      owner.program_capacity = None
      owner.program_normalization = None
      owner.program_authoring = None
      owner.compiled_program = None
      owner.program_data = None
      owner.program_plan_quote = None
      owner.program_measurement_quote = None
      owner.program_artifact_geometry = None
      owner.program_artifact_quote = None
      owner.program_invocation_quote = None
      owner.program_artifact_inputs = None
      owner.program_compilation = None
      owner.program_domain_compilation_inputs = None
      owner.program_source_free = None
      owner.native_parameters = None
      owner.native_query_declarations = None
      owner.native_parameters_ready = false
      owner.held_program = None
      clear_request_source_input(owner)
      owner.submitted_intent = None
      owner.intent_base = None
      owner.intent_source_quote = None
      owner.native_intake_base = None
      owner.native_intake_wire_bytes = 0
      owner.intent_peak_live = false
      owner.input = None
      owner.query_syntax = None
      owner.phase = Selected
      Ok(run)
    }
  }
}

///|
fn request_plan_provider_inventory(
  graph : @strategy.CheckedDAG?,
) -> @execution.ExecutionCapacity? {
  guard graph is Some(graph) else {
    return @local.local_module_provider_field_inventory(0)
  }
  let tasks = @strategy.graph_task_count(graph)
  let mut chains = 0L
  let mut steps = 0L
  for task in @strategy.graph_captured_prefix(graph)..<tasks {
    guard @strategy.graph_task_interval(graph, task) is Some(interval) else {
      return None
    }
    let count = interval.end.to_int64() - interval.first.to_int64()
    if count > 1L {
      chains += 1L
      steps += count
    }
  }
  guard @local.local_module_provider_field_inventory(tasks) is Some(providers) &&
    @local_driver.local_dispatch_task_start_capacity(tasks) is Some(starts) &&
    @local.local_relation_child_inventory(chains, steps) is Some(children) &&
    @execution.checked_preparation_add_product(
      providers.retained_bytes,
      children.retained_bytes,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      starts.retained_bytes,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      providers.execution_bytes,
      children.execution_bytes,
      1L,
    )
    is Some(execution) &&
    @execution.checked_preparation_add_product(
      execution,
      starts.execution_bytes,
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
// One shared original sequence/Plan data envelope for both typed body choices.
// This prices DATA only; the caller retains the same capacity and phase guard.
fn[I, P] original_request_plan_construction_quote(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  data : @checked.ParsedCheckDataEstimate,
  graph~ : @strategy.CheckedDAG? = None,
  text_bound_views~ : (Int64, Int64) = (0L, 0L),
) -> Result[(Int64, Int64), ClientRequestPreparationIssue] {
  guard program_check_data_extent_cost(data) is Some(bytes) &&
    client_local_value_node_proof_retained_bytes() is Some(proof_retained) &&
    client_local_value_node_proof_scratch_bytes() is Some(proof_scratch) &&
    request_plan_provider_inventory(graph) is Some(providers) else {
    return Err(Policy)
  }
  let policy = @local_driver.local_dispatch_preparation_work_policy_capacity()
  let (r, e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => return Err(Capacity(issue))
    Ok(value) => value
  }
  guard @execution.checked_preparation_add_product(
      bytes,
      if graph is Some(g) && @strategy.graph_task_count(g) > 0 {
        policy.retained_bytes
      } else {
        0L
      },
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(retained, proof_retained, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      bytes,
      if graph is Some(g) && @strategy.graph_task_count(g) > 0 {
        policy.execution_bytes
      } else {
        0L
      },
      1L,
    )
    is Some(execution) &&
    @execution.checked_preparation_add_product(execution, proof_retained, 1L)
    is Some(execution) &&
    @execution.checked_preparation_add_product(execution, proof_scratch, 1L)
    is Some(execution) &&
    @execution.checked_preparation_add_product(
      retained,
      providers.retained_bytes,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      execution,
      providers.execution_bytes,
      1L,
    )
    is Some(execution) &&
    @execution.checked_preparation_add_product(retained, text_bound_views.0, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      execution,
      text_bound_views.1,
      1L,
    )
    is Some(execution) &&
    @execution.checked_preparation_add_product(r, retained, 1L) is Some(r) &&
    @execution.checked_preparation_add_product(e, execution, 1L) is Some(e) else {
    return Err(Policy)
  }
  Ok((r, e))
}
