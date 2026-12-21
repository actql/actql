///|
/// One checked Effect source occurrence and its exact captured output. The
/// ordinary task port may close while this owner is live. Resident material
/// remains with the installed Host; this neither copies rows nor permits apply.
struct CapturedEffectInput {
  source : CheckedEffectSourcePort
  borrow : CapturedAnyResultBorrow
}

///|
/// One Effect Run's complete source inventory. Members without a Result
/// source retain their position but require no pin. The source inventory is
/// derived from the checked graph, never supplied by a caller.
struct CapturedEffectInputs {
  run : CapturedEffectRunDAG
  entries : Array[CapturedEffectInput?]
  table_entries : Array[CapturedEffectTableInput?]
  local_results : Array[CapturedEffectLocalResult]
  pins : CapturedAnyResultOutputSet
  table_pins : CapturedTableInputOutputSet
  mut live : Bool
}

///|
/// A checked private Preview paired with the live captured inputs of its
/// exact Run. Preview order is mapped back to authored Effect occurrences.
/// This is input custody, not Artifact evidence or mutation authority.
struct CapturedEffectPreviewInputs {
  preview : @effect_binding.EffectProgramRunPreview
  inputs : CapturedEffectInputs
  member_indexes : Array[Int32]
}

///|
/// The synchronous Effect driver binds its original Host check once. Row
/// storage uses its own lifetime. Stopping the DAG releases this callback.
pub fn bind_captured_effect_input_current(
  run : CapturedDAG,
  current : () -> Bool,
) -> Bool {
  if run.stopped ||
    !graph_program_has_effects(run.graph) ||
    run.effect_input_current is Some(_) {
    return false
  }
  run.effect_input_current = Some(current)
  true
}

///|
fn captured_effect_run_current(run : CapturedDAG) -> Bool {
  if run.stopped {
    return false
  }
  if run.effect_input_current is Some(current) && !current() {
    return false
  }
  !run.stopped
}

///|
fn captured_effect_inputs_current(value : CapturedEffectInputs) -> Bool {
  value.live && captured_effect_run_current(value.run.captured) && value.live
}

///|
/// Pin all Result-consuming members as one custody step. A later missing,
/// foreign, or over-limit source cannot strand earlier consumer holdings.
pub fn pin_captured_effect_sources(
  run : CapturedEffectRunDAG,
  max_pins : Int32,
  max_dependency_work~ : Int32 = 65536,
  max_dependency_depth~ : Int32 = 64,
) -> Result[CapturedEffectInputs, RunIssue] {
  if !captured_effect_run_current(run.captured) {
    return Err(NotReady)
  }
  let local_ports = match
    effect_dependency_ports(
      run.checked.computation,
      Int32::min(max_pins, 4096),
      max_dependency_work,
      max_dependency_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  pin_captured_effect_sources_with_ports(run, max_pins, local_ports)
}

///|
fn pin_captured_effect_sources_with_ports(
  run : CapturedEffectRunDAG,
  max_pins : Int32,
  local_ports : Array[CheckedLocalUnitResultPort],
  admission~ : CapturedEffectPinAdmission? = None,
) -> Result[CapturedEffectInputs, RunIssue] {
  let requests : Array[(Int32, @execution.ManagedResultOccurrence)] = []
  let sources : Array[CheckedEffectSourcePort?] = []
  let indexes : Map[String, Int32] = Map([])
  for index in 0..<captured_effect_run_source_count(run) {
    let source = captured_effect_run_source_at(run, index)
    if source is Some(source) {
      if source.member_index != index {
        return Err(ForeignCandidate)
      }
      indexes[source.stage.to_string() +
      "/" +
      @execution.managed_result_occurrence_name(source.occurrence)] = requests.length()
      requests.push((source.task, source.occurrence))
    }
    sources.push(source)
  }
  let local_indexes : Array[Int32] = []
  for port in local_ports {
    let key = port.stage.to_string() +
      "/" +
      @execution.managed_result_occurrence_name(port.occurrence)
    match indexes.get(key) {
      Some(index) => local_indexes.push(index)
      None => {
        let index = requests.length()
        indexes[key] = index
        local_indexes.push(index)
        requests.push((port.task, port.occurrence))
      }
    }
  }
  let pins = match
    pin_captured_any_result_output_set_in_admission(
      run.captured,
      requests,
      max_pins,
      admission,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let table_requests : Array[(Int32, @execution.ManagedTableInputOccurrence)] = []
  for source in run.checked.computation.table_sources_iter() {
    if source is Some(source) {
      table_requests.push((source.task, source.occurrence))
    }
  }
  let table_pins = match
    pin_captured_table_input_output_set_in_admission(
      run.captured,
      table_requests,
      max_pins,
      admission,
    ) {
    Ok(value) => value
    Err(issue) => {
      if admission is None {
        release_captured_any_result_output_set(pins) |> ignore
      }
      return Err(issue)
    }
  }
  let table_entries : Array[CapturedEffectTableInput?] = []
  let mut table_index = 0
  for source in run.checked.computation.table_sources_iter() {
    match source {
      Some(source) => {
        let borrow = captured_table_input_output_set_borrow_at(
          table_pins, table_index,
        ).unwrap()
        table_entries.push(Some({ source, borrow, }))
        table_index += 1
      }
      None => table_entries.push(None)
    }
  }
  let entries : Array[CapturedEffectInput?] = []
  let mut pin_index = 0
  for source in sources {
    match source {
      Some(source) => {
        let borrow = captured_any_result_output_set_borrow_at(pins, pin_index).unwrap()
        entries.push(Some({ source, borrow, }))
        pin_index += 1
      }
      None => entries.push(None)
    }
  }
  let local_results : Array[CapturedEffectLocalResult] = []
  for index in 0..<local_ports.length() {
    let port = local_ports[index]
    local_results.push({
      stage: port.stage,
      task: port.task,
      borrow: captured_any_result_output_set_borrow_at(
        pins,
        local_indexes[index],
      ).unwrap(),
    })
  }
  Ok({
    run,
    entries,
    table_entries,
    local_results,
    pins,
    table_pins,
    live: true,
  })
}

///|
/// Resolve every Preview member to its authored Effect occurrence in the
/// checked Run. A member without an input still has an authored occurrence.
/// Equal CIDs from another admitted Run cannot supply the occurrence inventory.
pub fn checked_effect_preview_member_indexes(
  run : CheckedEffectRunDAG,
  preview : @effect_binding.EffectProgramRunPreview,
  max_work : Int32,
) -> Result[Array[Int32], RunIssue] {
  if max_work < 0 {
    return Err(PreviewWorkLimit)
  }
  if !physical_equal(
      run.run,
      @effect_binding.effect_program_run_preview_owner(preview),
    ) {
    return Err(ForeignCandidate)
  }
  let stage = @effect_binding.effect_program_run_preview_stage(preview)
  let identity = @effect_binding.effect_program_run_preview_identity(preview)
  let headers = @checked.effect_program_static_headers(
    @effect_binding.effect_program_run_static_candidate(run.run),
  )
  let mut remaining = max_work
  let member_indexes : Map[String, Int32] = Map([])
  for index in 0..<@syntax.effect_header_count(headers) {
    if remaining == 0 {
      return Err(PreviewWorkLimit)
    }
    remaining -= 1
    let header = @syntax.effect_header_at(headers, index).unwrap()
    if @syntax.effect_header_stage(header) == stage {
      member_indexes[@syntax.effect_header_id(header)] = index
    }
  }
  let indexes : Array[Int32] = []
  for preview_index in 0..<@publication.effect_preview_member_count(identity) {
    if remaining == 0 {
      return Err(PreviewWorkLimit)
    }
    remaining -= 1
    let id = @publication.effect_preview_member_effect_id(
      identity, preview_index,
    ).unwrap()
    guard member_indexes.get(id) is Some(index) else {
      return Err(ForeignCandidate)
    }
    let source = run.computation.sources_at(index).bind(value => value)
    let table = run.computation.table_sources_at(index).bind(value => value)
    let expected = @publication.effect_preview_member_relation_source(
      identity, preview_index,
    )
    match (source, table) {
      (Some(source), None) =>
        if expected !=
          Some(
            @publication.Result(
              @execution.managed_result_occurrence_name(source.occurrence),
            ),
          ) {
          return Err(ForeignCandidate)
        }
      (None, Some(table)) =>
        if expected !=
          Some(
            @publication.TableInput(
              @ports.table_input_name(
                @execution.managed_table_input_occurrence_definition(
                  table.occurrence,
                ),
              ),
            ),
          ) {
          return Err(ForeignCandidate)
        }
      (None, None) => if expected is Some(_) { return Err(ForeignCandidate) }
      _ => return Err(ForeignCandidate)
    }
    indexes.push(index)
  }
  Ok(indexes)
}

///|
pub(all) struct CapturedEffectRunPreviewLimits {
  plan : @results.EffectPlanIdentityLimits
  max_footprint_members : Int32
  max_footprint_targets : Int32
  max_footprint_work : Int32
  max_source_work : Int32
}

///|
pub(all) enum CapturedEffectRunPreviewIssue {
  Binding(@effect_binding.EffectProgramRunPreviewIssue)
  Footprint(@effect.EffectFootprintIssue)
  Captured(RunIssue)
}

///|
/// Bind the already admitted Preview from the target observer to the checked
/// Run's exact Invocation, Effect stage and currently pinned source inputs.
/// The target observer and the Host retain their authority and cleanup duties.
pub fn bind_captured_effect_run_preview(
  run : CapturedEffectRunDAG,
  inputs : CapturedEffectInputs,
  invocation : @publication.PublicationContract,
  stage_index : Int32,
  preview : @publication.EffectPreviewIdentity,
  limits : CapturedEffectRunPreviewLimits,
) -> Result[CapturedEffectPreviewInputs, CapturedEffectRunPreviewIssue] {
  let bound = match
    @effect_binding.bind_effect_program_run_preview(
      captured_effect_run_owner(run),
      invocation,
      stage_index,
      preview,
      limits.plan.max_work,
      limits.plan,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Binding(issue))
  }
  match
    @effect_binding.check_effect_program_run_preview_footprints(
      bound,
      limits.max_footprint_members,
      limits.max_footprint_targets,
      limits.max_footprint_work,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Footprint(issue))
  }
  bind_captured_effect_preview_inputs(
    run,
    inputs,
    bound,
    limits.max_source_work,
  ).map_err(issue => Captured(issue))
}

///|
/// Bind a private Preview to the already pinned inputs of the same captured
/// Run. A missing or revoked physical input cannot become Preview custody.
pub fn bind_captured_effect_preview_inputs(
  run : CapturedEffectRunDAG,
  inputs : CapturedEffectInputs,
  preview : @effect_binding.EffectProgramRunPreview,
  max_work : Int32,
) -> Result[CapturedEffectPreviewInputs, RunIssue] {
  if !physical_equal(inputs.run, run) {
    return Err(ForeignCandidate)
  }
  if !captured_effect_inputs_current(inputs) {
    return Err(NotReady)
  }
  let member_indexes = match
    checked_effect_preview_member_indexes(inputs.run.checked, preview, max_work) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let value = { preview, inputs, member_indexes, }
  for index in 0..<member_indexes.length() {
    if captured_effect_preview_expects_source(value, index) &&
      !captured_effect_preview_source_available(value, index) {
      return Err(NotReady)
    }
  }
  Ok(value)
}

///|
fn captured_effect_source_available(
  inputs : CapturedEffectInputs,
  index : Int32,
) -> Bool {
  match
    (
      captured_effect_input_available_at(inputs, index),
      captured_effect_table_input_available_at(inputs, index),
    ) {
    (Some(_), None) | (None, Some(_)) => true
    _ => false
  }
}

///|
pub fn captured_effect_preview_owner(
  value : CapturedEffectPreviewInputs,
) -> @effect_binding.EffectProgramRunPreview {
  value.preview
}

///|
/// The historical private Preview identity retained by the captured owner.
/// Durable progress may be reconciled after Result pins are released, but
/// this identity is not current material availability or send authority.
pub fn captured_effect_preview_ledger_identity(
  value : CapturedEffectPreviewInputs,
) -> @publication.EffectPreviewIdentity {
  @effect_binding.effect_program_run_preview_identity(value.preview)
}

///|
pub fn captured_effect_preview_input_at(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
) -> CapturedEffectInput? {
  value.member_indexes
  .get(preview_index)
  .bind(index => captured_effect_input_at(value.inputs, index))
}

///|
fn captured_effect_preview_input_available_at(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
) -> CapturedEffectInput? {
  value.member_indexes
  .get(preview_index)
  .bind(index => captured_effect_input_available_at(value.inputs, index))
}

///|
/// The private source retains the same checked index and capture owner, but
/// cannot be borrowed through the ordinary Result accessor.
pub fn captured_effect_preview_table_input_at(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
) -> CapturedEffectTableInput? {
  value.member_indexes
  .get(preview_index)
  .bind(index => captured_effect_table_input_at(value.inputs, index))
}

///|
fn captured_effect_preview_expects_source(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
) -> Bool {
  @publication.effect_preview_member_relation_source(
    captured_effect_preview_ledger_identity(value),
    preview_index,
  )
  is Some(_)
}

///|
fn captured_effect_preview_source_available(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
) -> Bool {
  value.member_indexes.get(preview_index) is Some(index) &&
  captured_effect_source_available(value.inputs, index)
}

///|
#derive(Debug)
pub(all) enum CapturedEffectPlanIssue {
  InvalidMember
  NotReady
  ForeignBinding
  Plan(@results.EffectPlanBindingIssue)
}

///|
/// Recover the checked Plan for a Preview member from the same captured Run
/// that owns its pinned Result. The caller cannot substitute a rule, Result
/// name, or physical producer. Row evaluation and apply remain separate.
pub fn captured_effect_preview_plan_terminal(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
  max_fields : Int32,
  max_work : Int32,
) -> Result[@results.EffectPlanTerminal?, CapturedEffectPlanIssue] {
  if !value.inputs.live {
    return Err(NotReady)
  }
  if max_fields < 0 || max_work < 0 {
    return Err(Plan(@results.EffectPlanBindingIssue::InvalidLimits))
  }
  guard value.member_indexes.get(preview_index) is Some(member_index) else {
    return Err(InvalidMember)
  }
  if !captured_effect_preview_expects_source(value, preview_index) {
    return Ok(None)
  }
  let static_candidate = @effect_binding.effect_program_run_static_candidate(
    value.inputs.run.checked.run,
  )
  let effects = @checked.effect_program_static_effects(static_candidate)
  guard @results.effect_result_binding_at(
      @results.effect_static_candidate_results(effects),
      member_index,
    )
    is Some(binding) else {
    return Err(ForeignBinding)
  }
  if captured_effect_preview_table_input_at(value, preview_index) is Some(table) {
    // Whole-Relation Store has its own checked operation proposal, not the
    // ordinary correlated row-plan terminal. Keep its actual input pinned.
    guard table.source.member_index == member_index &&
      @syntax.effect_header_kind(@results.effect_result_binding_header(binding)) ==
      "store" &&
      @results.effect_result_binding_result(binding) is None &&
      @results.effect_result_binding_table_input(binding) is Some(definition) &&
      physical_equal(
        definition,
        @execution.managed_table_input_occurrence_definition(
          table.source.occurrence,
        ),
      ) else {
      return Err(ForeignBinding)
    }
    return Ok(None)
  }
  guard captured_effect_preview_input_at(value, preview_index) is Some(input) else {
    return Err(NotReady)
  }
  if input.source.member_index != member_index {
    return Err(ForeignBinding)
  }
  if @syntax.effect_header_kind(@results.effect_result_binding_header(binding)) ==
    "command" {
    return Ok(None)
  }
  let rules = @results.effect_static_candidate_mapping_rules(effects)
  let terminal = match
    @results.effect_plan_terminal_for_member(
      rules, member_index, max_fields, max_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Plan(issue))
  }
  if terminal is Some(terminal) &&
    @results.effect_plan_terminal_source_result(terminal) !=
    @execution.managed_result_occurrence_name(input.source.occurrence) {
    return Err(ForeignBinding)
  }
  Ok(terminal)
}

///|
#derive(Debug)
pub(all) enum CapturedEffectGuardIssue {
  InvalidLimits
  NotReady
  Current(@effect.EffectPreviewTargetGuardIssue)
}

///|
/// Check all current target guards while every required checked input remains
/// pinned. The caller must obtain observations under current Site authority.
/// This preflight is not a mutation permit or evidence of payload equality.
pub fn check_captured_effect_preview_target_guards(
  value : CapturedEffectPreviewInputs,
  observations : Array[@effect.EffectTargetVersionObservation],
  max_rows : Int32,
  max_work : Int32,
) -> Result[Unit, CapturedEffectGuardIssue] {
  if max_rows < 0 || max_work < 0 {
    return Err(InvalidLimits)
  }
  if !captured_effect_inputs_current(value.inputs) {
    return Err(NotReady)
  }
  for index in 0..<value.member_indexes.length() {
    if captured_effect_preview_expects_source(value, index) &&
      !captured_effect_preview_source_available(value, index) {
      return Err(NotReady)
    }
  }
  @effect.check_effect_preview_target_guards(
    @effect_binding.effect_program_run_preview_identity(value.preview),
    observations,
    max_rows,
    max_work,
  ).map_err(issue => Current(issue))
}

///|
#derive(Debug)
pub(all) enum CapturedEffectCurrentBindingIssue {
  InvalidLimits
  CapacityExceeded
  NotReady
  InventoryMismatch
  ForeignSource(Int32)
  ForeignContract(Int32)
  ForeignCapability(Int32)
  ForeignAuthority(Int32)
}

///|
/// Current physical availability is distinct from the semantic bindings in
/// an admitted Preview. A recovered Run must establish availability from its
/// retained Store holdings instead of manufacturing a live captured input.
pub fn captured_effect_preview_inputs_available(
  value : CapturedEffectPreviewInputs,
) -> Bool {
  if !captured_effect_inputs_current(value.inputs) {
    return false
  }
  for index in 0..<value.member_indexes.length() {
    if captured_effect_preview_expects_source(value, index) &&
      !captured_effect_preview_source_available(value, index) {
      return false
    }
  }
  true
}

///|
/// Callback-free final fence for the same captured consumer holdings. This
/// detects explicit capture/set/pin release after a caller's current checks;
/// it does not replace physical availability, current authority or approval.
/// The inventory is the existing bounded pin set, without new handles/copies.
pub fn captured_effect_preview_inputs_retained(
  value : CapturedEffectPreviewInputs,
) -> Bool {
  let inputs = value.inputs
  if !inputs.live || !inputs.pins.live || !inputs.table_pins.live {
    return false
  }
  for borrow in inputs.pins.borrows {
    if !captured_any_result_borrow_retained(borrow) {
      return false
    }
  }
  for borrow in inputs.table_pins.borrows {
    if !captured_table_input_borrow_retained(borrow) {
      return false
    }
  }
  true
}

///|
/// Compare all currently observed source, resolved Contract, capability, and
/// authority bindings against the same private Preview and captured input.
/// The Site must establish current observations under authenticated authority;
/// matching caller-supplied CIDs alone never grant an apply permit.
pub fn check_captured_effect_preview_current_bindings(
  value : CapturedEffectPreviewInputs,
  source_binding_cids : Array[String],
  resolved_contract_cids : Array[String],
  capability_evidence_cids : Array[String],
  authority_scope_cids : Array[String],
  max_members : Int32,
  max_work : Int32,
) -> Result[Unit, CapturedEffectCurrentBindingIssue] {
  if !captured_effect_preview_inputs_available(value) {
    return Err(NotReady)
  }
  check_effect_preview_current_bindings(
    @effect_binding.effect_program_run_preview_identity(value.preview),
    source_binding_cids,
    resolved_contract_cids,
    capability_evidence_cids,
    authority_scope_cids,
    max_members,
    max_work,
  )
}

///|
/// Compare authenticated current observations with an admitted Preview.
/// This does not establish physical source availability or authenticate the
/// observations; the Host must prove both before any recovered send.
pub fn check_effect_preview_current_bindings(
  identity : @publication.EffectPreviewIdentity,
  source_binding_cids : Array[String],
  resolved_contract_cids : Array[String],
  capability_evidence_cids : Array[String],
  authority_scope_cids : Array[String],
  max_members : Int32,
  max_work : Int32,
) -> Result[Unit, CapturedEffectCurrentBindingIssue] {
  if max_members < 1 || max_members > 1000 || max_work < 1 {
    return Err(InvalidLimits)
  }
  let count = @publication.effect_preview_member_count(identity)
  if count < 1 ||
    count > max_members ||
    source_binding_cids.length() != count ||
    resolved_contract_cids.length() != count ||
    capability_evidence_cids.length() != count ||
    authority_scope_cids.length() != count {
    return Err(InventoryMismatch)
  }
  if count > max_work / 4 {
    return Err(CapacityExceeded)
  }
  for index in 0..<count {
    if @publication.effect_preview_member_source_binding_cid(identity, index) !=
      Some(source_binding_cids[index]) {
      return Err(ForeignSource(index))
    }
    if @publication.effect_preview_member_resolved_contract_cid(identity, index) !=
      Some(resolved_contract_cids[index]) {
      return Err(ForeignContract(index))
    }
    if @publication.effect_preview_member_capability_evidence_cid(
        identity, index,
      ) !=
      Some(capability_evidence_cids[index]) {
      return Err(ForeignCapability(index))
    }
    if @publication.effect_preview_member_authority_scope_cid(identity, index) !=
      Some(authority_scope_cids[index]) {
      return Err(ForeignAuthority(index))
    }
  }
  Ok(())
}

///|
#derive(Debug)
pub(all) enum CapturedEffectCapabilityIssue {
  NotReady
  Current(@effect.EffectApplyCapabilityIssue)
}

///|
/// Selected-route capability must be rechecked for every member while the
/// captured inputs remain available. The Site authenticates the observations;
/// this semantic check alone is not permission to send.
pub fn check_captured_effect_preview_capabilities(
  value : CapturedEffectPreviewInputs,
  observations : Array[@effect.EffectApplyCapabilityObservation],
  max_members : Int32,
  max_work : Int32,
) -> Result[Unit, CapturedEffectCapabilityIssue] {
  if !captured_effect_inputs_current(value.inputs) {
    return Err(NotReady)
  }
  for index in 0..<value.member_indexes.length() {
    if captured_effect_preview_expects_source(value, index) &&
      captured_effect_preview_input_available_at(value, index) is None {
      return Err(NotReady)
    }
  }
  @effect.check_effect_preview_apply_capabilities(
    @effect_binding.effect_program_run_preview_identity(value.preview),
    observations,
    max_members,
    max_work,
  ).map_err(issue => Current(issue))
}

///|
#derive(Debug)
pub(all) enum CapturedEffectRiskIssue {
  NotReady
  Risk(@effect.EffectRiskAcceptanceIssue)
}

///|
/// The risk body must name this exact live Preview. The Host authenticates
/// issuer, policy, validity, and reviewer authority before this comparison;
/// neither the transported body nor this check is a physical send permit.
/// `require_partial_application` is the Host-declared delegated-decision
/// policy, never derived from the member count.
pub fn check_captured_effect_risk_acceptance_body(
  value : CapturedEffectPreviewInputs,
  body : @effect.EffectRiskAcceptanceBody,
  review_projection_cid : String,
  authority_scope_cid : String,
  policy_cid : String,
  validity_evidence_cid : String,
  issuer_evidence_cid : String,
  authentication_evidence_cid : String,
  issuer_kind : String,
  decision : String,
  require_partial_application : Bool,
) -> Result[Unit, CapturedEffectRiskIssue] {
  if !captured_effect_inputs_current(value.inputs) {
    return Err(NotReady)
  }
  for index in 0..<value.member_indexes.length() {
    if captured_effect_preview_expects_source(value, index) &&
      captured_effect_preview_input_available_at(value, index) is None {
      return Err(NotReady)
    }
  }
  @effect.check_effect_risk_acceptance_body(
    @effect_binding.effect_program_run_preview_identity(value.preview),
    body,
    review_projection_cid,
    authority_scope_cid,
    policy_cid,
    validity_evidence_cid,
    issuer_evidence_cid,
    authentication_evidence_cid,
    issuer_kind,
    decision,
    require_partial_application,
  ).map_err(issue => Risk(issue))
}

///|
#derive(Debug)
pub(all) enum CapturedEffectApplyKeyIssue {
  InvalidLimits
  CapacityExceeded
  NotReady
  Keys(@effect.EffectPreviewApplyIdentityIssue)
}

///|
/// Check the derived keys of the whole Effect Set against the same captured
/// Preview while every required Result pin remains live. The logical request
/// scope is distinct from a physical attempt; this check does not grant apply.
pub fn check_captured_effect_preview_apply_keys(
  value : CapturedEffectPreviewInputs,
  scope : @effect.LogicalRequestScope,
  keys : Array[Array[@effect.EffectDispatchKey]],
  max_rows : Int32,
  max_work : Int32,
) -> Result[Unit, CapturedEffectApplyKeyIssue] {
  if !captured_effect_preview_inputs_available(value) {
    return Err(NotReady)
  }
  check_effect_preview_apply_keys(
    @effect_binding.effect_program_run_preview_identity(value.preview),
    scope,
    keys,
    max_rows,
    max_work,
  )
}

///|
/// Check every derived dispatch key against an admitted private Preview.
/// A recovered caller must separately prove current source custody and
/// authorization; matching these keys alone never permits a physical send.
pub fn check_effect_preview_apply_keys(
  identity : @publication.EffectPreviewIdentity,
  scope : @effect.LogicalRequestScope,
  keys : Array[Array[@effect.EffectDispatchKey]],
  max_rows : Int32,
  max_work : Int32,
) -> Result[Unit, CapturedEffectApplyKeyIssue] {
  if max_rows < 0 || max_work < 1 {
    return Err(InvalidLimits)
  }
  let member_count = @publication.effect_preview_member_count(identity)
  if member_count > max_work / 2 {
    return Err(CapacityExceeded)
  }
  let mut remaining = max_work - 2 * member_count
  let mut total_rows = 0
  for member_index in 0..<member_count {
    let row_count = @publication.effect_preview_row_count(
      identity, member_index,
    ).unwrap()
    if row_count > max_rows - total_rows || row_count > remaining {
      return Err(CapacityExceeded)
    }
    total_rows += row_count
    remaining -= row_count
  }
  @effect.check_admitted_effect_preview_apply_keys(identity, scope, keys).map_err(issue => {
      Keys(issue)
    },
  )
}

///|
pub fn release_captured_effect_preview_inputs(
  value : CapturedEffectPreviewInputs,
) -> Bool {
  release_captured_effect_inputs(value.inputs)
}

///|
pub fn captured_effect_inputs_count(value : CapturedEffectInputs) -> Int32 {
  value.entries.length()
}

///|
/// A captured input inventory may issue local semantic evidence only for the
/// exact checked computation that created its physical source ports.
pub fn captured_effect_inputs_match_computation(
  value : CapturedEffectInputs,
  computation : CheckedEffectComputationDAG,
) -> Bool {
  value.live && physical_equal(value.run.checked.computation, computation)
}

///|
/// Physical input custody belongs to this exact opened Run, even when another
/// opened Run has identical semantic identities and the same checked graph.
pub fn captured_effect_inputs_match_run(
  value : CapturedEffectInputs,
  run : CapturedEffectRunDAG,
) -> Bool {
  value.live && !run.captured.stopped && physical_equal(value.run, run)
}

///|
/// The installed parent retains the original captured DAG, not a replacement
/// opened from the same checked computation or Definition CID.
pub fn captured_effect_inputs_match_captured_run(
  value : CapturedEffectInputs,
  run : CapturedDAG,
) -> Bool {
  value.live && !run.stopped && physical_equal(value.run.captured, run)
}

///|
/// Callback-free retention fence after the installed parent's current call.
/// Availability and row/export authority remain separate use-site checks.
pub fn captured_effect_inputs_retained(value : CapturedEffectInputs) -> Bool {
  if !value.live || value.run.captured.stopped {
    return false
  }
  for input in value.entries {
    if input is Some(input) &&
      !captured_any_result_borrow_retained(input.borrow) {
      return false
    }
  }
  for input in value.table_entries {
    if input is Some(input) &&
      !captured_table_input_borrow_retained(input.borrow) {
      return false
    }
  }
  true
}

///|
/// Maximum actual member inventory from the already completed, pinned inputs.
/// A member without a relation has its one authored scalar invocation. Missing
/// material is not zero. No export, provider read or compilation is performed.
pub fn captured_effect_inputs_row_inventory(
  value : CapturedEffectInputs,
  max_rows : Int32?,
) -> Int32? {
  if !value.live ||
    value.run.captured.stopped ||
    (max_rows is Some(limit) && limit < 0) {
    return None
  }
  let mut rows = 0
  for index in 0..<value.entries.length() {
    let count = match (value.entries[index], value.table_entries[index]) {
      (Some(input), None) => captured_any_result_borrow_row_count(input.borrow)
      (None, Some(input)) => captured_table_input_borrow_row_count(input.borrow)
      (None, None) => Some(1)
      _ => None
    }
    guard count is Some(count) && count >= 0 else { return None }
    if max_rows is Some(limit) && count > limit {
      return None
    }
    rows = Int32::max(rows, count)
  }
  Some(rows)
}

///|
/// Keep the exact admitted Run with a live source pin. A matching checked
/// Program alone cannot transfer this captured input to another Run.
pub fn captured_effect_inputs_run_definition_cid(
  value : CapturedEffectInputs,
) -> String? {
  if !value.live {
    return None
  }
  Some(
    @publication.publication_contract_identity(
      @effect_binding.effect_program_run_definition(value.run.checked.run),
    ),
  )
}

///|
/// Revoke the ordinary output port only while this checked Effect consumer
/// already owns its pin. The caller cannot close a producer merely by naming
/// a task or member before custody has been acquired.
pub fn close_captured_effect_source_port(
  value : CapturedEffectInputs,
  member_index : Int32,
) -> Bool {
  if !captured_effect_inputs_current(value) {
    return false
  }
  if captured_effect_table_input_available_at(value, member_index)
    is Some(input) {
    close_captured_task_output(value.run.captured, input.source.task)
    return true
  }
  guard captured_effect_input_available_at(value, member_index) is Some(input) else {
    return false
  }
  close_captured_task_output(value.run.captured, input.source.task)
  true
}

///|
pub fn captured_effect_input_at(
  value : CapturedEffectInputs,
  member_index : Int32,
) -> CapturedEffectInput? {
  if !captured_effect_inputs_current(value) {
    return None
  }
  captured_effect_input_available_at(value, member_index)
}

///|
fn captured_effect_input_available_at(
  value : CapturedEffectInputs,
  member_index : Int32,
) -> CapturedEffectInput? {
  if !value.live {
    return None
  }
  value.entries
  .get(member_index)
  .bind(entry => entry)
  .bind(input => {
    if captured_any_result_borrow_available(input.borrow) {
      Some(input)
    } else {
      None
    }
  })
}

///|
/// Two members may consume one canonical row stream only when their checked
/// Result port or private Table declaration, owner and physical producer are
/// the same. The two namespaces never share a view. Their
/// consumer occurrences remain distinct even when this view is shared;
/// equal names or CIDs alone cannot substitute for the owner comparison.
pub fn captured_effect_inputs_share_view(
  value : CapturedEffectInputs,
  first_index : Int32,
  second_index : Int32,
) -> Bool {
  if !captured_effect_inputs_current(value) {
    return false
  }
  if captured_effect_table_input_available_at(value, first_index) is Some(first) {
    guard captured_effect_table_input_available_at(value, second_index)
      is Some(second) else {
      return false
    }
    return first.source.task == second.source.task &&
      captured_table_input_borrows_share_view(first.borrow, second.borrow)
  }
  guard captured_effect_input_available_at(value, first_index) is Some(first) &&
    captured_effect_input_available_at(value, second_index) is Some(second) else {
    return false
  }
  let first_occurrence = first.source.occurrence
  let second_occurrence = second.source.occurrence
  first.source.task == second.source.task &&
  @execution.managed_result_occurrence_name(first_occurrence) ==
  @execution.managed_result_occurrence_name(second_occurrence) &&
  physical_equal(
    @execution.managed_result_occurrence_owner(first_occurrence),
    @execution.managed_result_occurrence_owner(second_occurrence),
  ) &&
  physical_equal(
    @execution.managed_result_occurrence_port(first_occurrence),
    @execution.managed_result_occurrence_port(second_occurrence),
  )
}

///|
/// Revoke every consumer alias. Already returned input aliases share the
/// underlying pins and become unavailable after this release.
pub fn release_captured_effect_inputs(value : CapturedEffectInputs) -> Bool {
  if !value.live || value.run.captured.effect_pin_admission is Some(_) {
    return false
  }
  value.live = false
  release_captured_any_result_output_set(value.pins) |> ignore
  release_captured_table_input_output_set(value.table_pins) |> ignore
  true
}

///|
/// Capture only the source retained by this checked Effect Run. An authored
/// name or caller-supplied output cannot replace its checked Stage Result port.
/// A resident output can be pinned here, but its concrete representation and
/// checked Result view must still be supplied before any Effect payload exists.
pub fn pin_captured_effect_source(
  run : CapturedEffectRunDAG,
  member_index : Int32,
  max_pins : Int32,
) -> Result[CapturedEffectInput, RunIssue] {
  guard captured_effect_run_source_at(run, member_index) is Some(source) &&
    source.member_index == member_index else {
    return Err(ForeignCandidate)
  }
  let borrow = match
    borrow_captured_any_result_output(
      run.captured,
      source.task,
      source.occurrence,
      max_pins,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ source, borrow, })
}

///|
pub fn captured_effect_input_member_index(value : CapturedEffectInput) -> Int32 {
  value.source.member_index
}

///|
/// The producer Task selected by the checked graph expansion. The logical
/// Stage remains on the source occurrence and must not index physical output.
pub fn captured_effect_input_task(value : CapturedEffectInput) -> Int32 {
  value.source.task
}

///|
pub fn captured_effect_input_stage(value : CapturedEffectInput) -> Int32 {
  value.source.stage
}

///|
pub fn captured_effect_input_borrow(
  value : CapturedEffectInput,
) -> CapturedAnyResultBorrow {
  value.borrow
}

///|
/// The checked occurrence retains its authored Result projection and order.
pub fn captured_effect_input_occurrence(
  value : CapturedEffectInput,
) -> @execution.ManagedResultOccurrence {
  captured_any_result_borrow_occurrence(value.borrow)
}

///|
/// The borrowed producer is live only while both the original completion and
/// this Effect input pin remain live. Projection is applied by the Result view
/// preparation, not by returning a caller-defined table here.
pub fn captured_effect_input_output(
  value : CapturedEffectInput,
) -> @execution.CompletedOutput? {
  captured_any_result_borrow_cell_output(value.borrow)
}

///|
/// The Host's concrete resident output must be the same committed generation
/// that this checked Effect source pinned; an equal CID or Result name is not
/// enough. Matching does not establish a view or grant mutation authority.
pub fn[T] captured_effect_input_matches_managed(
  value : CapturedEffectInput,
  output : @execution.ManagedCompletedOutput[T],
) -> Bool {
  captured_any_result_borrow_matches_managed(value.borrow, output)
}

///|
pub fn captured_effect_input_matches_carrier(
  value : CapturedEffectInput,
  output : @execution.CarrierManagedCompletedOutput,
) -> Bool {
  captured_any_result_borrow_matches_carrier(value.borrow, output)
}

///|
/// Prepare the authored Result projection and order from this exact retained
/// Effect source. The existing bounded Result exporter owns the row traversal;
/// this port does not materialize a second table or accept caller rows. The
/// Effect input pin must remain live until the export has finished or cancelled.
/// The resulting bytes are input evidence, not an Effect Plan or apply permit.
pub fn start_captured_effect_input_export(
  value : CapturedEffectInput,
  result_view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[
  @execution.CompletedResultRelationExportPreparation,
  @execution.CompletedExportIssue,
] {
  start_captured_any_result_borrow_export(
    value.borrow,
    result_view,
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_batch_bytes,
  )
}

///|
/// End the Effect consumer's retention once its Preview input has been safely
/// captured or abandoned. This does not acknowledge any mutation outcome.
pub fn release_captured_effect_input(value : CapturedEffectInput) -> Bool {
  release_captured_any_result_borrow(value.borrow)
}

///|
/// Sealed Effect Set Preview identity of one live captured Preview: the
/// exact decision subject for the Effect commit boundary. It is the same
/// semantic CID a risk body binds as `effect_preview_cid`. `None` once the
/// captured inputs are released. It is not a send permit.
pub fn captured_effect_preview_subject_cid(
  value : CapturedEffectPreviewInputs,
) -> String? {
  if !value.inputs.live {
    return None
  }
  Some(
    @publication.effect_preview_semantic_identity(
      @effect_binding.effect_program_run_preview_identity(value.preview),
    ),
  )
}

///|
/// Number of members of the live captured Preview.
pub fn captured_effect_preview_member_count(
  value : CapturedEffectPreviewInputs,
) -> Int32? {
  if !value.inputs.live {
    return None
  }
  Some(value.member_indexes.length())
}

///|
/// Read the authored occurrence and sealed member selected from this exact
/// live captured Preview. This is evidence for a control boundary, while
/// the Effect ledger and the current Site still own dispatch admission.
pub fn captured_effect_preview_member_occurrence(
  value : CapturedEffectPreviewInputs,
  preview_index : Int32,
) -> Result[(Int32, Int32, String, String), RunIssue] {
  if !value.inputs.live || value.inputs.run.captured.stopped {
    return Err(NotReady)
  }
  let headers = @checked.effect_program_static_headers(
    @effect_binding.effect_program_run_static_candidate(
      value.inputs.run.checked.run,
    ),
  )
  guard value.member_indexes.get(preview_index) is Some(authored_index) &&
    @syntax.effect_header_at(headers, authored_index) is Some(header) &&
    @publication.effect_preview_member_identity(
      captured_effect_preview_ledger_identity(value),
      preview_index,
    )
    is Some(member_preview_cid) else {
    return Err(ForeignCandidate)
  }
  Ok(
    (
      @syntax.effect_header_stage(header),
      authored_index,
      @syntax.effect_header_id(header),
      member_preview_cid,
    ),
  )
}

///|
// Closed outer custody only. Physical producer/Source cleanup ACKs remain on
// their original owners and are never inferred from body/graph DATA.
pub fn captured_effect_inputs_closed(value : CapturedEffectInputs) -> Bool {
  !value.live
}
