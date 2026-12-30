///|
// Immutable installed pricing DATA: full-step and checked-text scalars on
// the existing per-pipeline observation and aggregate may coexist. Both use
// the original common tariff before either demand constructor.
let sequence_demand_scalar_delta_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 4L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
/// Continue the SAME retained check/capacity, without a parse or check fallback.
/// The original variable-data envelope covers coexisting lowering/graph data;
/// fixed controller frames remain trusted Host overhead. Limits are the
/// original installed compiler configuration, never a second resource grant.
pub fn[I, P] compile_program_check_preparation(
  owner : ClientProgramCheckPreparation[I, P],
  limits : @publication_host.ClientProgramPreparationLimits,
  execution_profile~ : @publication_host.ClientExecutionProfile = Normal,
) -> @publication_host.PreparedClientProgram raise ClientProgramCheckPreparationIssue {
  guard owner.effect_limits is None &&
    !owner.busy &&
    (
      owner.phase == SemanticCheckComplete ||
      owner.phase == CompilationQuoted ||
      owner.phase == DebugCompilationInspecting ||
      owner.phase is DebugCompilationQuoted(_)
    ) &&
    owner.input is Some(input) &&
    owner.check_outcome is Some(@checked.Checked(checked)) &&
    owner.check_data is Some(data) else {
    raise WrongPhase
  }
  // Same original installed configuration on a declined-grow retry. An equal
  // replacement cannot alter the attempted compiler or its typed precedence.
  if owner.compilation_limits is Some(original) &&
    !physical_equal(original, limits) {
    raise ChangedInputs
  }
  if owner.phase != SemanticCheckComplete &&
    (
      (execution_profile == Normal && owner.phase != CompilationQuoted) ||
      (execution_profile == Debug && owner.phase == CompilationQuoted)
    ) {
    raise ChangedInputs
  }
  owner.busy = true
  errdefer {
    owner.busy = false
  }
  let prepared = if execution_profile == Debug {
    compile_debug_program_check_preparation_owned(
      owner, input, checked, data, limits,
    )
  } else {
    compile_program_check_preparation_owned(owner, input, checked, data, limits)
  }
  owner.busy = false
  prepared
}

///|
fn[I, P] compile_program_check_preparation_owned(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> @publication_host.PreparedClientProgram raise ClientProgramCheckPreparationIssue {
  let work = begin_program_compilation_work(owner, input, checked, data, limits)
  let calls = Ref(0L)
  let (result, known) = @publication_host.observe_prepare_checked_effect_free_client_program(
    checked,
    limits.lowering,
    max_parameters=limits.max_parameters,
    max_parameter_name_bytes=limits.max_parameter_name_bytes,
    max_tasks=limits.max_tasks,
    max_graph_work=limits.max_graph_work,
    values_max_rows=limits.values_max_rows,
    calls_out=Some(calls),
  )
  owner._observed_program_compile_calls += calls.val
  owner.compilation_known_work = known
  let charged = @resources.spend_preparation_phase_work64(work, known)
  match @resources.finish_preparation_phase_work64(work) {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(_) => owner.work = None
  }
  match charged {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(_) => ()
  }
  match result {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Compilation(issue)
    }
    Ok(prepared) => {
      owner.compiled_program = Some(prepared)
      owner.phase = CompilationComplete
      prepared
    }
  }
}

///|
fn[I, P] compile_debug_program_check_preparation_owned(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> @publication_host.PreparedClientProgram raise ClientProgramCheckPreparationIssue {
  let (work, graph_work) = begin_debug_program_compilation_work(
    owner, input, checked, data, limits,
  )
  let calls = Ref(0L)
  let (result, known) = @publication_host.observe_prepare_checked_effect_free_client_program(
    checked,
    limits.lowering,
    max_parameters=limits.max_parameters,
    max_parameter_name_bytes=limits.max_parameter_name_bytes,
    max_tasks=limits.max_tasks,
    max_graph_work=graph_work,
    values_max_rows=limits.values_max_rows,
    calls_out=Some(calls),
    execution_profile=Debug,
  )
  owner._observed_program_compile_calls += calls.val
  owner.compilation_known_work += known
  let charged = @resources.spend_preparation_phase_work_continuation64(
    work, known,
  )
  match @resources.finish_preparation_phase_work_continuation64(work) {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(_) => owner.topology_work = None
  }
  match charged {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(_) => ()
  }
  match result {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Compilation(issue)
    }
    Ok(prepared) => {
      owner.compiled_program = Some(prepared)
      owner.phase = CompilationComplete
      prepared
    }
  }
}

///|
fn[I, P] begin_program_compilation_work(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> @resources.PreparationPhaseWork64 raise ClientProgramCheckPreparationIssue {
  reserve_program_compilation_quote(owner, input, checked, data, limits)
  // Bounded by the SAME original lowering limits in every Stage. Binding and
  // graph retain their existing separate finite limits; their unavailable
  // consumed-work observation is not invented from a configured maximum.
  let stages = @checked.unit_count(checked).to_int64()
  let maximum = if limits.lowering.max_work < 0 {
    0L
  } else {
    stages * limits.lowering.max_work.to_int64()
  }
  let work = match
    @resources.begin_preparation_phase_work64(
      owner.capacity,
      input,
      @resources.LowerAndGraph,
      maximum,
    ) {
    Err(issue) => raise Work(issue)
    Ok(value) => value
  }
  owner.work = Some(work)
  work
}

///|
fn[I, P] reserve_program_compilation_quote(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> Unit raise ClientProgramCheckPreparationIssue {
  if owner.phase == SemanticCheckComplete {
    guard program_check_data_extent_cost(data) is Some(bytes) else {
      raise Overflow
    }
    // Full-step and checked-text scalars on the existing per-pipeline demand
    // and aggregate may coexist. Fund their four words here before either
    // constructor on the SAME original capacity, never as text/output backing.
    guard @execution.checked_preparation_add_product(
        bytes, sequence_demand_scalar_delta_bytes, 1L,
      )
      is Some(bytes) else {
      raise Overflow
    }
    // The same checked occurrence inventory bounds retained selection records.
    // Their seven Strings are borrowed; price records, the array and its holder
    // before the Effect constructor, without another wire or text allocation.
    let program = @checked.checked_source_program(checked)
    let original = @syntax.program_preparation_data(program)
    let occurrences = if owner.effect_candidate is Some(_) {
      original.effect_members
    } else {
      0
    }
    guard program_effect_selection_extent_cost(occurrences) is Some(selection) &&
      @execution.checked_preparation_add_product(bytes, selection, 1L)
      is Some(bytes) else {
      raise Overflow
    }
    let (r, e) = match
      @resources.preparation_capacity_working_extents(owner.capacity, input) {
      Err(issue) => raise Capacity(issue)
      Ok(value) => value
    }
    guard serialization_topology_capacity(
        original,
        @syntax.stage_count(program),
        limits.max_graph_work,
      )
      is Some((retained, construction)) &&
      @execution.checked_preparation_add_product(r, bytes, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(r, retained, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) &&
      @execution.checked_preparation_add_product(e, construction, 1L) is Some(e) else {
      raise Overflow
    }
    owner.compilation_limits = Some(limits)
    owner.compilation_quote = Some((r, e))
    owner.phase = CompilationQuoted
  }
  let (r, e) = owner.compilation_quote.unwrap()
  match
    @resources.reserve_working_preparation_phase(owner.capacity, input, r, e) {
    Err(issue) => raise Capacity(issue)
    Ok(_) => ()
  }
}

///|
// The original staged work receipt returns after observation, before resize,
// then resumes without resetting its spent work. The existing topology slot
// keeps that same graph-phase duty through a declined grow and owner clear.
fn[I, P] begin_debug_program_compilation_work(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> (@resources.PreparationPhaseWorkContinuation64, Int32) raise ClientProgramCheckPreparationIssue {
  if limits.max_graph_work < 0 || limits.max_tasks < 0 {
    raise Compilation(Graph(InvalidLimits))
  }
  if owner.phase is DebugCompilationQuoted(remaining) {
    guard owner.topology_work is Some(work) else { raise WrongPhase }
    let (r, e) = owner.compilation_quote.unwrap()
    match
      @resources.reserve_working_preparation_phase(owner.capacity, input, r, e) {
      Err(issue) => raise Capacity(issue)
      Ok(_) => ()
    }
    match @resources.resume_preparation_phase_work_continuation64(work) {
      Err(issue) => raise Work(issue)
      Ok(_) => return (work, remaining)
    }
  }
  if owner.topology_work is Some(_) {
    raise WrongPhase
  }
  reserve_program_compilation_quote(owner, input, checked, data, limits)
  owner.phase = DebugCompilationInspecting
  let (r, e) = owner.compilation_quote.unwrap()
  let controls = @publication_host.client_debug_graph_quotation_control_bytes()
  // Inline arithmetic precedes new observer objects. Refusal retains the old
  // quote and selected scalar phase, not an unbacked replacement packet.
  if r > 9223372036854775807L - controls || e > 9223372036854775807L - controls {
    raise Overflow
  }
  match
    @resources.reserve_working_preparation_phase(
      owner.capacity,
      input,
      r + controls,
      e + controls,
    ) {
    Err(issue) => raise Capacity(issue)
    Ok(_) => ()
  }
  owner.compilation_quote = Some((r + controls, e + controls))
  let maximum = @checked.unit_count(checked).to_int64() *
    Int32::max(0, limits.lowering.max_work).to_int64() +
    limits.max_graph_work.to_int64()
  let work = match
    @resources.begin_preparation_phase_work_continuation64(
      owner.capacity,
      input,
      @resources.LowerAndGraph,
      maximum,
    ) {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(value) => value
  }
  owner.topology_work = Some(work)
  let observed = Ref(0L)
  let measured = @publication_host.measure_client_debug_graph_construction(
    checked,
    limits.max_tasks,
    limits.max_graph_work,
    observed,
    effect=owner.effect_candidate,
  )
  owner.compilation_known_work += observed.val
  match
    @resources.spend_preparation_phase_work_continuation64(work, observed.val) {
    Err(issue) => {
      owner.phase = CompilationFailed
      finish_debug_compilation_observation(owner, work)
      raise Work(issue)
    }
    Ok(_) => ()
  }
  let (bytes, remaining) = match measured {
    Err(issue) => {
      owner.phase = CompilationFailed
      finish_debug_compilation_observation(owner, work)
      raise Compilation(issue)
    }
    Ok(value) => value
  }
  let (r, e) = owner.compilation_quote.unwrap()
  if r > 9223372036854775807L - bytes || e > 9223372036854775807L - bytes {
    owner.phase = CompilationFailed
    finish_debug_compilation_observation(owner, work)
    raise Overflow
  }
  // The observer has returned. Only its SAME pending work token may cross
  // this capacity grow; neither a new phase nor a callback Boolean can do so.
  match @resources.return_preparation_phase_work_continuation64(work) {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(_) => ()
  }
  owner.compilation_quote = Some((r + bytes, e + bytes))
  owner.phase = DebugCompilationQuoted(remaining)
  match
    @resources.reserve_working_preparation_phase(
      owner.capacity,
      input,
      r + bytes,
      e + bytes,
    ) {
    Err(issue) => raise Capacity(issue)
    Ok(_) => ()
  }
  match @resources.resume_preparation_phase_work_continuation64(work) {
    Err(issue) => raise Work(issue)
    Ok(_) => (work, remaining)
  }
}

///|
fn[I, P] finish_debug_compilation_observation(
  owner : ClientProgramCheckPreparation[I, P],
  work : @resources.PreparationPhaseWorkContinuation64,
) -> Unit raise ClientProgramCheckPreparationIssue {
  match @resources.finish_preparation_phase_work_continuation64(work) {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    Ok(_) => owner.topology_work = None
  }
}

///|
fn program_effect_selection_extent_cost(occurrences : Int32) -> Int64? {
  if occurrences < 0 {
    return None
  }
  if occurrences == 0 {
    return Some(0L)
  }
  let count = occurrences.to_int64()
  guard @shape.collection_construction_extent({
      records: count,
      record_references: count * 7L + 1L,
      record_words: count,
      reference_arrays: 1L,
      reference_items: count,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(extent) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: extent.record_headers,
    reference_slots: extent.reference_slots,
    scalar_words: extent.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn[T] same_effect_publication(left : T?, right : T?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
/// Original retained Effect candidate to the existing static/lowering/graph
/// body. Declined grows retain all original publication selections and limits.
pub fn[I, P] compile_effect_program_check_preparation(
  owner : ClientProgramCheckPreparation[I, P],
  original_input : ClientEffectCheckInput,
  update_targets~ : @update_targets.UpdateTargetPublication? = None,
  store_targets~ : @update_targets.StoreTargetPublication? = None,
  command_targets~ : @update_targets.CommandTargetPublication? = None,
  execution_profile~ : @publication_host.ClientExecutionProfile = Normal,
) -> @publication_host.PreparedClientEffectComputation raise ClientProgramCheckPreparationIssue {
  guard !owner.busy &&
    (
      owner.phase == SemanticCheckComplete ||
      owner.phase == CompilationQuoted ||
      owner.phase == DebugCompilationInspecting ||
      owner.phase is DebugCompilationQuoted(_)
    ) &&
    owner.input is Some(input) &&
    owner.effect_candidate is Some(candidate) &&
    owner.effect_limits is Some(limits) &&
    owner.check_data is Some(data) else {
    raise WrongPhase
  }
  match (owner.submitted_program.intent(), original_input) {
    (Some(original), EffectProgram(RetainedSubmission(intent))) if physical_equal(
        original, intent,
      ) => ()
    (None, EffectProgram(Unsubmitted | BorrowedSubmission(_)) | EffectSource(_)) =>
      ()
    _ => raise ChangedInputs
  }
  if owner.effect_targets is Some((update, store, command, selected, profile)) {
    if !same_effect_publication(update, update_targets) ||
      !same_effect_publication(store, store_targets) ||
      !same_effect_publication(command, command_targets) ||
      !selected.same_original(original_input) ||
      profile != execution_profile {
      raise ChangedInputs
    }
  } else {
    owner.effect_targets = Some(
      (
        update_targets, store_targets, command_targets, original_input, execution_profile,
      ),
    )
  }
  owner.busy = true
  errdefer {
    owner.busy = false
  }
  let prepared = compile_effect_program_check_preparation_owned(
    owner, input, candidate, data, limits, update_targets, store_targets, command_targets,
    original_input, execution_profile,
  )
  owner.busy = false
  prepared
}

///|
fn[I, P] compile_effect_program_check_preparation_owned(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  candidate : @checked.EffectComputationCandidate,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientEffectComputationLimits,
  update_targets : @update_targets.UpdateTargetPublication?,
  store_targets : @update_targets.StoreTargetPublication?,
  command_targets : @update_targets.CommandTargetPublication?,
  original_input : ClientEffectCheckInput,
  execution_profile : @publication_host.ClientExecutionProfile,
) -> @publication_host.PreparedClientEffectComputation raise ClientProgramCheckPreparationIssue {
  let checked = @checked.effect_computation_checked_program(candidate)
  let observed = if execution_profile == Debug {
    let (work, remaining) = begin_debug_program_compilation_work(
      owner,
      input,
      checked,
      data,
      limits.program,
    )
    let compiled = Ok(
      observe_effect_program_compilation(
        candidate,
        limits,
        update_targets,
        store_targets,
        command_targets,
        original_input,
        debug_graph_work=Some(remaining),
      ),
    ) catch {
      issue => Err(issue)
    }
    let known = effect_compilation_lowering_work(compiled)
    owner.compilation_known_work += known
    let charged = @resources.spend_preparation_phase_work_continuation64(
      work, known,
    )
    finish_debug_compilation_observation(owner, work)
    if charged is Err(issue) {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    compiled
  } else {
    let work = begin_program_compilation_work(
      owner,
      input,
      checked,
      data,
      limits.program,
    )
    let compiled = Ok(
      observe_effect_program_compilation(
        candidate, limits, update_targets, store_targets, command_targets, original_input,
      ),
    ) catch {
      issue => Err(issue)
    }
    let known = effect_compilation_lowering_work(compiled)
    owner.compilation_known_work = known
    let charged = @resources.spend_preparation_phase_work64(work, known)
    match @resources.finish_preparation_phase_work64(work) {
      Err(issue) => {
        owner.phase = CompilationFailed
        raise Work(issue)
      }
      Ok(_) => owner.work = None
    }
    if charged is Err(issue) {
      owner.phase = CompilationFailed
      raise Work(issue)
    }
    compiled
  }
  let result = match observed {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise issue
    }
    Ok((result, _)) => result
  }
  match result {
    Err(issue) => {
      owner.phase = CompilationFailed
      raise EffectCompilation(issue)
    }
    Ok(prepared) => {
      owner.compiled_effect = Some(prepared)
      owner.phase = CompilationComplete
      prepared
    }
  }
}

///|
fn effect_compilation_lowering_work(
  observed : Result[
    (
      Result[
        @publication_host.PreparedClientEffectComputation,
        @publication_host.ClientEffectComputationIssue,
      ],
      Int64,
    ),
    ClientProgramCheckPreparationIssue,
  ],
) -> Int64 {
  match observed {
    Ok((_, known)) => known
    // Source identity is checked before the compiler is invoked.
    Err(_) => 0L
  }
}

///|
fn observe_effect_program_compilation(
  candidate : @checked.EffectComputationCandidate,
  limits : @publication_host.ClientEffectComputationLimits,
  update_targets : @update_targets.UpdateTargetPublication?,
  store_targets : @update_targets.StoreTargetPublication?,
  command_targets : @update_targets.CommandTargetPublication?,
  original_input : ClientEffectCheckInput,
  debug_graph_work~ : Int32? = None,
) -> (
  Result[
    @publication_host.PreparedClientEffectComputation,
    @publication_host.ClientEffectComputationIssue,
  ],
  Int64,
) raise ClientProgramCheckPreparationIssue {
  match original_input {
    EffectProgram(submission) =>
      @publication_host.observe_prepare_checked_client_effect_computation(
        submission,
        candidate,
        limits,
        update_targets~,
        store_targets~,
        command_targets~,
        debug_graph_work~,
      )
    EffectSource(source) =>
      match
        @publication_host.observe_prepare_checked_client_source_effect_computation(
          source,
          candidate,
          limits,
          update_targets~,
          store_targets~,
          command_targets~,
          debug_graph_work~,
        ) {
        Ok(observed) => observed
        Err(issue) => raise SourceInput(issue)
      }
  }
}

///|
/// Same synchronous DATA handoff, no repeated compiler/current or early refund.
/// The known count covers completed lowering passes only, not complete work.
pub fn[I, P] take_program_compilation_preparation(
  owner : ClientProgramCheckPreparation[I, P],
) -> (@publication_host.PreparedClientProgram, Int64) raise ClientProgramCheckPreparationIssue {
  guard !owner.busy &&
    owner.phase == CompilationComplete &&
    owner.compiled_program is Some(prepared) else {
    raise WrongPhase
  }
  let known = owner.compilation_known_work
  transfer_program_check_input(owner)
  (prepared, known)
}
