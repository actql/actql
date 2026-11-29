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
  execution_profile? : @publication_host.ClientExecutionProfile = Normal,
) -> Result[
  @publication_host.PreparedClientProgram,
  ClientProgramCheckPreparationIssue,
] {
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
    return Err(WrongPhase)
  }
  // Same original installed configuration on a declined-grow retry. An equal
  // replacement cannot alter the attempted compiler or its typed precedence.
  if owner.compilation_limits is Some(original) &&
    !physical_equal(original, limits) {
    return Err(ChangedInputs)
  }
  if owner.phase != SemanticCheckComplete &&
    (
      (execution_profile == Normal && owner.phase != CompilationQuoted) ||
      (execution_profile == Debug && owner.phase == CompilationQuoted)
    ) {
    return Err(ChangedInputs)
  }
  owner.busy = true
  let result = if execution_profile == Debug {
    compile_debug_program_check_preparation_owned(
      owner, input, checked, data, limits,
    )
  } else {
    compile_program_check_preparation_owned(owner, input, checked, data, limits)
  }
  owner.busy = false
  result
}

///|
fn[I, P] compile_program_check_preparation_owned(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> Result[
  @publication_host.PreparedClientProgram,
  ClientProgramCheckPreparationIssue,
] {
  let work = match
    begin_program_compilation_work(owner, input, checked, data, limits) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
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
      return Err(Work(issue))
    }
    Ok(_) => owner.work = None
  }
  match charged {
    Err(issue) => {
      owner.phase = CompilationFailed
      return Err(Work(issue))
    }
    Ok(_) => ()
  }
  match result {
    Err(issue) => {
      owner.phase = CompilationFailed
      Err(Compilation(issue))
    }
    Ok(prepared) => {
      owner.compiled_program = Some(prepared)
      owner.phase = CompilationComplete
      Ok(prepared)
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
) -> Result[
  @publication_host.PreparedClientProgram,
  ClientProgramCheckPreparationIssue,
] {
  let (work, graph_work) = match
    begin_debug_program_compilation_work(owner, input, checked, data, limits) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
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
      return Err(Work(issue))
    }
    Ok(_) => owner.topology_work = None
  }
  match charged {
    Err(issue) => {
      owner.phase = CompilationFailed
      return Err(Work(issue))
    }
    Ok(_) => ()
  }
  match result {
    Err(issue) => {
      owner.phase = CompilationFailed
      Err(Compilation(issue))
    }
    Ok(prepared) => {
      owner.compiled_program = Some(prepared)
      owner.phase = CompilationComplete
      Ok(prepared)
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
) -> Result[
  @resources.PreparationPhaseWork64,
  ClientProgramCheckPreparationIssue,
] {
  match reserve_program_compilation_quote(owner, input, checked, data, limits) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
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
    Err(issue) => return Err(Work(issue))
    Ok(value) => value
  }
  owner.work = Some(work)
  Ok(work)
}

///|
fn[I, P] reserve_program_compilation_quote(
  owner : ClientProgramCheckPreparation[I, P],
  input : I,
  checked : @checked.CheckedProgram,
  data : @checked.ParsedCheckDataEstimate,
  limits : @publication_host.ClientProgramPreparationLimits,
) -> Result[Unit, ClientProgramCheckPreparationIssue] {
  if owner.phase == SemanticCheckComplete {
    guard program_check_data_extent_cost(data) is Some(bytes) else {
      return Err(Overflow)
    }
    // Full-step and checked-text scalars on the existing per-pipeline demand
    // and aggregate may coexist. Fund their four words here before either
    // constructor on the SAME original capacity, never as text/output backing.
    guard @execution.checked_preparation_add_product(
        bytes, sequence_demand_scalar_delta_bytes, 1L,
      )
      is Some(bytes) else {
      return Err(Overflow)
    }
    // The same checked occurrence inventory bounds retained selection records.
    // Their seven Strings are borrowed; price records, the array and its holder
    // before the Effect constructor, without another wire or text allocation.
    let occurrences = if owner.effect_candidate is Some(_) {
      @syntax.program_preparation_data(@checked.checked_source_program(checked)).effect_members
    } else {
      0
    }
    guard program_effect_selection_extent_cost(occurrences) is Some(selection) &&
      @execution.checked_preparation_add_product(bytes, selection, 1L)
      is Some(bytes) else {
      return Err(Overflow)
    }
    let (r, e) = match
      @resources.preparation_capacity_working_extents(owner.capacity, input) {
      Err(issue) => return Err(Capacity(issue))
      Ok(value) => value
    }
    guard @execution.checked_preparation_add_product(r, bytes, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) else {
      return Err(Overflow)
    }
    owner.compilation_limits = Some(limits)
    owner.compilation_quote = Some((r, e))
    owner.phase = CompilationQuoted
  }
  let (r, e) = owner.compilation_quote.unwrap()
  match
    @resources.reserve_working_preparation_phase(owner.capacity, input, r, e) {
    Err(issue) => return Err(Capacity(issue))
    Ok(_) => ()
  }
  Ok(())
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
) -> Result[
  (@resources.PreparationPhaseWorkContinuation64, Int),
  ClientProgramCheckPreparationIssue,
] {
  if limits.max_graph_work < 0 || limits.max_tasks < 0 {
    return Err(Compilation(Graph(InvalidLimits)))
  }
  if owner.phase is DebugCompilationQuoted(remaining) {
    guard owner.topology_work is Some(work) else { return Err(WrongPhase) }
    let (r, e) = owner.compilation_quote.unwrap()
    match
      @resources.reserve_working_preparation_phase(owner.capacity, input, r, e) {
      Err(issue) => return Err(Capacity(issue))
      Ok(_) => ()
    }
    match @resources.resume_preparation_phase_work_continuation64(work) {
      Err(issue) => return Err(Work(issue))
      Ok(_) => return Ok((work, remaining))
    }
  }
  if owner.topology_work is Some(_) {
    return Err(WrongPhase)
  }
  match reserve_program_compilation_quote(owner, input, checked, data, limits) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  owner.phase = DebugCompilationInspecting
  let (r, e) = owner.compilation_quote.unwrap()
  let controls = @publication_host.client_debug_graph_quotation_control_bytes()
  // Inline arithmetic precedes new observer objects. Refusal retains the old
  // quote and selected scalar phase, not an unbacked replacement packet.
  if r > 9223372036854775807L - controls || e > 9223372036854775807L - controls {
    return Err(Overflow)
  }
  match
    @resources.reserve_working_preparation_phase(
      owner.capacity,
      input,
      r + controls,
      e + controls,
    ) {
    Err(issue) => return Err(Capacity(issue))
    Ok(_) => ()
  }
  owner.compilation_quote = Some((r + controls, e + controls))
  let maximum = @checked.unit_count(checked).to_int64() *
    Int::max(0, limits.lowering.max_work).to_int64() +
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
      return Err(Work(issue))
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
      match finish_debug_compilation_observation(owner, work) {
        Err(cleanup) => return Err(cleanup)
        Ok(_) => return Err(Work(issue))
      }
    }
    Ok(_) => ()
  }
  let (bytes, remaining) = match measured {
    Err(issue) => {
      owner.phase = CompilationFailed
      match finish_debug_compilation_observation(owner, work) {
        Err(cleanup) => return Err(cleanup)
        Ok(_) => return Err(Compilation(issue))
      }
    }
    Ok(value) => value
  }
  let (r, e) = owner.compilation_quote.unwrap()
  if r > 9223372036854775807L - bytes || e > 9223372036854775807L - bytes {
    owner.phase = CompilationFailed
    match finish_debug_compilation_observation(owner, work) {
      Err(cleanup) => return Err(cleanup)
      Ok(_) => return Err(Overflow)
    }
  }
  // The observer has returned. Only its SAME pending work token may cross
  // this capacity grow; neither a new phase nor a callback Boolean can do so.
  match @resources.return_preparation_phase_work_continuation64(work) {
    Err(issue) => {
      owner.phase = CompilationFailed
      return Err(Work(issue))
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
    Err(issue) => return Err(Capacity(issue))
    Ok(_) => ()
  }
  match @resources.resume_preparation_phase_work_continuation64(work) {
    Err(issue) => Err(Work(issue))
    Ok(_) => Ok((work, remaining))
  }
}

///|
fn[I, P] finish_debug_compilation_observation(
  owner : ClientProgramCheckPreparation[I, P],
  work : @resources.PreparationPhaseWorkContinuation64,
) -> Result[Unit, ClientProgramCheckPreparationIssue] {
  match @resources.finish_preparation_phase_work_continuation64(work) {
    Err(issue) => {
      owner.phase = CompilationFailed
      Err(Work(issue))
    }
    Ok(_) => {
      owner.topology_work = None
      Ok(())
    }
  }
}

///|
fn program_effect_selection_extent_cost(occurrences : Int) -> Int64? {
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
  update_targets? : @update_targets.UpdateTargetPublication? = None,
  store_targets? : @update_targets.StoreTargetPublication? = None,
  command_targets? : @update_targets.CommandTargetPublication? = None,
  source_input? : @publication_host.ClientSourceInput? = None,
  execution_profile? : @publication_host.ClientExecutionProfile = Normal,
) -> Result[
  @publication_host.PreparedClientEffectComputation,
  ClientProgramCheckPreparationIssue,
] {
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
    return Err(WrongPhase)
  }
  if owner.effect_targets is Some((update, store, command, source, profile)) {
    if !same_effect_publication(update, update_targets) ||
      !same_effect_publication(store, store_targets) ||
      !same_effect_publication(command, command_targets) ||
      !same_effect_publication(source, source_input) ||
      profile != execution_profile {
      return Err(ChangedInputs)
    }
  } else {
    owner.effect_targets = Some(
      (
        update_targets, store_targets, command_targets, source_input, execution_profile,
      ),
    )
  }
  owner.busy = true
  let result = compile_effect_program_check_preparation_owned(
    owner, input, candidate, data, limits, update_targets, store_targets, command_targets,
    source_input, execution_profile,
  )
  owner.busy = false
  result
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
  source_input : @publication_host.ClientSourceInput?,
  execution_profile : @publication_host.ClientExecutionProfile,
) -> Result[
  @publication_host.PreparedClientEffectComputation,
  ClientProgramCheckPreparationIssue,
] {
  let checked = @checked.effect_computation_checked_program(candidate)
  let observed = if execution_profile == Debug {
    let (work, remaining) = match
      begin_debug_program_compilation_work(
        owner,
        input,
        checked,
        data,
        limits.program,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    let compiled = observe_effect_program_compilation(
      candidate,
      limits,
      update_targets,
      store_targets,
      command_targets,
      source_input,
      submitted_program=owner.submitted_program,
      retained_query_intent=owner.retained_query_intent,
      debug_graph_work=Some(remaining),
    )
    let known = effect_compilation_lowering_work(compiled)
    owner.compilation_known_work += known
    let charged = @resources.spend_preparation_phase_work_continuation64(
      work, known,
    )
    match finish_debug_compilation_observation(owner, work) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    if charged is Err(issue) {
      owner.phase = CompilationFailed
      return Err(Work(issue))
    }
    compiled
  } else {
    let work = match
      begin_program_compilation_work(
        owner,
        input,
        checked,
        data,
        limits.program,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    let compiled = observe_effect_program_compilation(
      candidate,
      limits,
      update_targets,
      store_targets,
      command_targets,
      source_input,
      submitted_program=owner.submitted_program,
      retained_query_intent=owner.retained_query_intent,
    )
    let known = effect_compilation_lowering_work(compiled)
    owner.compilation_known_work = known
    let charged = @resources.spend_preparation_phase_work64(work, known)
    match @resources.finish_preparation_phase_work64(work) {
      Err(issue) => {
        owner.phase = CompilationFailed
        return Err(Work(issue))
      }
      Ok(_) => owner.work = None
    }
    if charged is Err(issue) {
      owner.phase = CompilationFailed
      return Err(Work(issue))
    }
    compiled
  }
  let result = match observed {
    Err(issue) => {
      owner.phase = CompilationFailed
      return Err(issue)
    }
    Ok((result, _)) => result
  }
  match result {
    Err(issue) => {
      owner.phase = CompilationFailed
      Err(EffectCompilation(issue))
    }
    Ok(prepared) => {
      owner.compiled_effect = Some(prepared)
      owner.phase = CompilationComplete
      Ok(prepared)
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
  source_input : @publication_host.ClientSourceInput?,
  submitted_program? : @publication_host.ClientSubmittedIntent? = None,
  retained_query_intent? : @publication_host.ClientSubmittedIntent? = None,
  debug_graph_work? : Int? = None,
) -> Result[
  (
    Result[
      @publication_host.PreparedClientEffectComputation,
      @publication_host.ClientEffectComputationIssue,
    ],
    Int64,
  ),
  ClientProgramCheckPreparationIssue,
] {
  match source_input {
    None =>
      Ok(
        @publication_host.observe_prepare_checked_client_effect_computation(
          candidate,
          limits,
          update_targets~,
          store_targets~,
          command_targets~,
          submitted_program~,
          retained_query_intent~,
          debug_graph_work~,
        ),
      )
    Some(source) =>
      @publication_host.observe_prepare_checked_client_source_effect_computation(
        source,
        candidate,
        limits,
        update_targets~,
        store_targets~,
        command_targets~,
        debug_graph_work~,
      ).map_err(issue => ClientProgramCheckPreparationIssue::SourceInput(issue))
  }
}

///|
/// Same synchronous DATA handoff, no repeated compiler/current or early refund.
/// The known count covers completed lowering passes only, not complete work.
pub fn[I, P] take_program_compilation_preparation(
  owner : ClientProgramCheckPreparation[I, P],
) -> Result[
  (@publication_host.PreparedClientProgram, Int64),
  ClientProgramCheckPreparationIssue,
] {
  guard !owner.busy &&
    owner.phase == CompilationComplete &&
    owner.compiled_program is Some(prepared) else {
    return Err(WrongPhase)
  }
  let known = owner.compilation_known_work
  transfer_program_check_input(owner)
  Ok((prepared, known))
}
