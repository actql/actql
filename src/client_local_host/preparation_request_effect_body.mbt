///|
/// Continue the SAME Request reservation to its actual Effect Plan body type.
/// The already completed original compiler/candidate is retained, never redone.
pub fn[I] continue_request_effect_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[
  @publication_host.PreparedClientEffectComputation,
  ClientRequestPreparationIssue,
] {
  guard owner.phase == ProgramCheck &&
    owner.effect_capacity is None &&
    owner.program_capacity is None &&
    owner.program_check is Some(child) &&
    !child.busy &&
    child.phase == CompilationComplete &&
    child.compiled_effect is Some(prepared) &&
    child.check_data is Some(data) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  clear_request_parameter_source(owner)
  if owner.program_json is Some(source) {
    match clear_program_json_preparation(source) {
      Err(issue) => return Err(ProgramJson(issue))
      Ok(_) => ()
    }
  }
  owner.phase = Selecting
  child.busy = true
  let next : @resources.PreparationCapacity[I, ClientInstalledEffectManagedPlan] = match
    @resources.continue_preparation_capacity(owner.capacity, input) {
    Err(issue) => {
      child.busy = false
      owner.phase = ProgramCheck
      return Err(Capacity(issue))
    }
    Ok(value) => value
  }
  owner.effect_capacity = Some(next)
  owner.compiled_effect = Some(prepared)
  owner.program_data = Some(data)
  owner._observed_semantic_check_calls = child._observed_semantic_check_calls
  owner._observed_program_compile_calls = child._observed_program_compile_calls
  transfer_program_check_input(child)
  child.busy = false
  owner.program_check = None
  owner.computation_limits = None
  owner.program_json = None
  owner.phase = EffectCompiled
  Ok(prepared)
}

///|
/// Fund the Core sequence/Plan construction coexistence before the actual
/// constructor. Selected provider/request/response backing remains the normal
/// Host's independent domain on this same parent, never a connector knob.
fn[I] request_effect_plan_quote(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[(Int64, Int64), ClientRequestPreparationIssue] {
  guard (
      owner.phase == EffectCompiled ||
      owner.phase == EffectPlanQuoted ||
      owner.phase == EffectPlanReserved
    ) &&
    owner.effect_capacity is Some(capacity) &&
    owner.program_data is Some(data) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if owner.phase == EffectCompiled {
    guard owner.compiled_effect is Some(effect) else { return Err(WrongPhase) }
    let graph = @strategy.checked_effect_computation_graph(
      @publication_host.prepared_client_effect_computation_graph(effect),
    )
    guard installed_text_bound_views_layout(graph) is Some(text_bound_views) else {
      return Err(Policy)
    }
    let (r, e) = match
      original_request_plan_construction_quote(
        capacity,
        input,
        data,
        tasks=@strategy.graph_task_count(graph),
        text_bound_views~,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    guard owner.compiled_effect is Some(prepared) &&
      @publication_host.client_effect_direct_acquisition_count(
        prepared, 1000000,
      )
      is Ok(source_count) &&
      installed_direct_occurrences_layout(source_count)
      is Some((selector_retained, selector_execution)) &&
      @execution.checked_preparation_add_product(r, selector_retained, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(e, selector_execution, 1L)
      is Some(e) else {
      return Err(Policy)
    }
    // This is the SAME checked member inventory, before the existing
    // EffectPlanReserved borrow exposes it to the Host's wrapper constructors.
    let headers = @checked.effect_program_static_headers(
      @publication_host.prepared_client_effect_computation_candidate(prepared),
    )
    guard installed_effect_member_selection_layout(
        @syntax.effect_header_count(headers),
      )
      is Some((member_retained, member_execution)) &&
      @execution.checked_preparation_add_product(r, member_retained, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(e, member_execution, 1L)
      is Some(e) else {
      return Err(Policy)
    }
    guard @publication_host.prepared_client_effect_infer_count(prepared)
      is Some(model_count) else {
      return Err(CheckedPlanUnsupported)
    }
    guard installed_model_selection_layout(model_count)
      is Some((model_r, model_e)) &&
      @execution.checked_preparation_add_product(r, model_r, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(e, model_e, 1L) is Some(e) else {
      return Err(Policy)
    }
    // The captured Effect's existing schema walk also resolves its SAME
    // checked Result endpoints. Back the additional fixed scratch before
    // that call; no new graph, proof arrays or caller-selected bounds.
    let scratch = match owner.compiled_effect {
      Some(prepared) if @strategy.graph_captured_prefix(
          @strategy.checked_effect_computation_graph(
            @publication_host.prepared_client_effect_computation_graph(prepared),
          ),
        ) >
        0 ||
        !@publication_host.prepared_client_effect_serialization_occurrences(
          prepared,
        ).is_empty() => installed_effect_source_result_bound_scratch_bytes()
      _ => 0L
    }
    // Fund the exact early receipt, extra Plan reference and transient outer
    // Ok before Host prepareExecution; all original issuer Strings are borrowed.
    let invocation_original = installed_effect_early_publication_receipt_capacity()
    guard @execution.checked_preparation_add_product(
        r,
        @execution.execution_capacity_retained_bytes(invocation_original),
        1L,
      )
      is Some(r) &&
      @execution.checked_preparation_add_product(
        e,
        @execution.execution_capacity_execution_bytes(invocation_original),
        1L,
      )
      is Some(e) else {
      return Err(Policy)
    }
    let keyed_field = installed_effect_keyed_plan_field_bytes()
    guard @execution.checked_preparation_add_product(r, keyed_field, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(e, keyed_field, 1L) is Some(e) else {
      return Err(Policy)
    }
    let control_phase = installed_effect_control_phase_quote_capacity()
    guard @execution.checked_preparation_add_product(
        r,
        @execution.execution_capacity_retained_bytes(control_phase),
        1L,
      )
      is Some(r) &&
      @execution.checked_preparation_add_product(
        e,
        @execution.execution_capacity_execution_bytes(control_phase),
        1L,
      )
      is Some(e) &&
      @execution.checked_preparation_add_product(e, scratch, 1L) is Some(e) else {
      return Err(Policy)
    }
    owner.program_plan_quote = Some((r, e))
    owner.phase = EffectPlanQuoted
  }
  Ok(owner.program_plan_quote.unwrap())
}

///|
pub fn[I] reserve_request_effect_plan(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if owner.phase != EffectCompiled && owner.phase != EffectPlanQuoted {
    return Err(WrongPhase)
  }
  let (r, e) = match request_effect_plan_quote(owner, input) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let capacity = owner.effect_capacity.unwrap()
  owner.phase = Selecting
  let result = @resources.reserve_working_preparation_phase(
    capacity, input, r, e,
  )
  owner.phase = if result is Ok(_) {
    EffectPlanReserved
  } else {
    EffectPlanQuoted
  }
  result.map_err(issue => Capacity(issue))
}

///|
/// Same Effect compiler DATA borrowed for its original Plan constructor. The
/// final body type remains the actual Effect Plan; this token cannot invent it.
pub fn[I] borrow_request_effect_plan_input(
  owner : ClientRequestPreparation[I],
  input : I,
  static_models~ : Bool = false,
  project_file~ : Bool = false,
) -> Result[
  @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
  ClientRequestPreparationIssue,
] {
  let (r, e) = match request_effect_plan_quote(owner, input) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let capacity = owner.effect_capacity.unwrap()
  let prepared = owner.compiled_effect.unwrap()
  let reserved = owner.phase == EffectPlanReserved
  if project_file && (reserved || static_models) {
    return Err(WrongPhase)
  }
  let (r, e) = if reserved {
    match @resources.preparation_capacity_working_extents(capacity, input) {
      Err(issue) => return Err(Capacity(issue))
      Ok(value) => value
    }
  } else {
    (r, e)
  }
  // The Project shares its physical file. Reserve its positional Source and
  // write-demand controls and the immutable identity before constructing them.
  let (r, e) = if project_file {
    let targets = @publication_host.prepared_client_effect_update_target_count(
      prepared,
    )
    guard targets is Some(targets) &&
      @publication_host.client_effect_direct_acquisition_count(
        prepared,
        @publication_host.client_standard_effect_computation_limits().effects.max_work,
      )
      is Ok(sources) &&
      @publication_host.client_request_identity_construction_inventory()
      is Some((identity_retained, identity_work)) &&
      @execution.preparation_representation_cost({
        record_headers: 122L +
        24L * sources.to_int64() +
        48L * targets.to_int64(),
        reference_slots: 177L +
        40L * sources.to_int64() +
        88L * targets.to_int64(),
        scalar_words: 184L +
        64L * sources.to_int64() +
        100L * targets.to_int64(),
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
      is Some(controls) &&
      @execution.preparation_representation_cost(identity_retained)
      is Some(identity_r) &&
      @execution.preparation_representation_cost(identity_work)
      is Some(identity_e) &&
      @execution.checked_preparation_add_product(r, controls + identity_r, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(
        e,
        controls + identity_r + identity_e,
        1L,
      )
      is Some(e) else {
      return Err(Policy)
    }
    (r, e)
  } else {
    (r, e)
  }
  // The installed static reader retains its metadata inventory before any
  // occurrence/vector/closure is exposed. Normal and Native callers retain
  // their original quote. This adds no body, Run, permission or capacity owner.
  let (r, e) = if static_models {
    let bytes = match request_effect_static_model_controls_bytes(prepared) {
      Some(value) => value
      None => return Err(Policy)
    }
    guard @execution.checked_preparation_add_product(r, bytes, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) else {
      return Err(Policy)
    }
    (r, e)
  } else {
    (r, e)
  }
  owner.phase = Selecting
  let result = @resources.reserve_preparation_construction_input(
    capacity, input, prepared, r, e,
  )
  owner.phase = if result is Ok(_) || reserved {
    EffectPlanReserved
  } else {
    EffectPlanQuoted
  }
  result.map_err(issue => Capacity(issue))
}

///|
/// Bind the selected original Model to this preparation's existing census
/// before completing its Plan or issuing Source/read children. The caller
/// retains the selected original. Fund this Owner's Scope records and the
/// Resource-owned census-slot delta before binding; runtime Model/body and
/// complete physical Host/provider overlap remain their separate domains.
/// The returned Scope must remain with that owner through adoption refusal
/// and receive its actual cleanup acknowledgement before parent retirement.
pub fn[I] prepare_request_effect_model_read_scope(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledEffectManagedPlan,
  quantity_limits~ : @resources.QuantityAmounts? = None,
) -> Result[
  @publication_host.ClientModelReadScope,
  ClientInstalledManagedRunIssue,
] {
  if plan.model is Some(selected) && selected.components is Some(_) {
    return Err(ForeignOriginal)
  }
  prepare_request_effect_model_scopes_owned(
    owner,
    input,
    plan,
    quantity_limits,
    (selected, ledger, identity) => {
      @publication_host.bind_client_model_read_scope(
        selected.compiled,
        selected.definition,
        selected.graph,
        ledger,
        identity,
        model_limits=Some(selected.model_limits),
      )
    },
  )
}

///|
pub fn[I] prepare_request_effect_models_read_scopes(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledEffectManagedPlan,
  quantity_limits~ : @resources.QuantityAmounts? = None,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  ClientInstalledManagedRunIssue,
] {
  guard plan.model is Some(selected) else { return Err(ForeignOriginal) }
  if selected.components is None {
    return prepare_request_effect_model_read_scope(
      owner,
      input,
      plan,
      quantity_limits~,
    ).map(scope => [scope])
  }
  prepare_request_effect_model_scopes_owned(
    owner,
    input,
    plan,
    quantity_limits,
    (selected, ledger, identity) => {
      let originals = selected.components.unwrap()
      @publication_host.bind_client_effect_model_read_scopes(
        selected._compilation,
        selected.compiled,
        selected.definition,
        ledger,
        identity,
        originals.map(value => value.read_retained_bytes),
        originals.map(value => value.read_execution_bytes),
      )
    },
  )
}

///|
fn[I, T] prepare_request_effect_model_scopes_owned(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledEffectManagedPlan,
  quantity_limits : @resources.QuantityAmounts?,
  bind : (
    ClientInstalledEffectModelDemand,
    @resources.Ledger,
    @resources.OriginalLedgerIdentity,
  ) -> Result[T, @publication_host.ClientModelReadPreparationIssue],
) -> Result[T, ClientInstalledManagedRunIssue] {
  let quoted = owner.phase == EffectModelScopeQuoted
  guard (
      (
        owner.phase == EffectPlanReserved &&
        owner.effect_plan is None &&
        owner.program_domain_quote is None
      ) ||
      (
        quoted &&
        owner.effect_plan is Some(selected_plan) &&
        physical_equal(selected_plan, plan) &&
        owner.program_domain_quote is Some(_)
      )
    ) &&
    owner.effect_capacity is Some(capacity) &&
    owner.compiled_effect is Some(prepared) &&
    physical_equal(plan.prepared, prepared) &&
    owner.input is Some(original) &&
    physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  guard plan.model is Some(selected) else { return Err(Unsupported) }
  if !installed_effect_model_demand_complete(selected) {
    return Err(ForeignOriginal)
  }
  match check_preparation_owned_effect_limits(owner.initial, input, capacity) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !quoted {
    let quote = match
      request_model_scope_construction_quote(
        capacity,
        input,
        selected.max_reservations,
        selected.max_holdings,
        selected.max_delegations,
        model_count=selected.components
          .map(value => value.length())
          .unwrap_or(1),
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    // Keep the original Plan and absolute quote before current can fail.
    // A retry consumes this same quote, never another relative increment.
    owner.effect_plan = Some(plan)
    owner.program_domain_quote = Some(quote)
  }
  let (r, e) = owner.program_domain_quote.unwrap()
  owner.phase = Selecting
  // The original six input/borrower slots already exist. Growing this same
  // census retains their backing and the selected Model maxima; it never
  // replaces preparation history with a new pristine inventory.
  let quantities_ready : Result[Unit, ClientInstalledManagedRunIssue] = match
    quantity_limits {
    None => Ok(())
    Some(installed) => {
      let quantities = match
        request_model_group_quantity_limits(
          selected.graph,
          None,
          installed,
          effect_models=selected.components,
        ) {
        None => return Err(InsufficientCapacity)
        Some(value) => value
      }
      // Same preparation-only Resource entrance as Pure Model. An identical
      // retry observes its original configuration; it never resets history.
      if @resources.quantity_configuration_matches(
          owner.ledger,
          Some(quantities),
        ) {
        Ok(())
      } else {
        @resources.configure_quantities(owner.ledger, quantities).map_err(issue => {
          Ledger(issue)
        })
      }
    }
  }
  if owner.phase != Selecting {
    return match quantities_ready {
      Err(issue) => Err(issue)
      Ok(_) => Err(ForeignOriginal)
    }
  }
  let result : Result[T, ClientInstalledManagedRunIssue] = match
    quantities_ready {
    Err(issue) => Err(issue)
    Ok(_) =>
      match
        @resources.grow_preparation_capacity_inventory(
          capacity,
          input,
          r,
          e,
          Int32::max(
            request_preparation_borrow_limit,
            selected.max_reservations,
          ),
          selected.max_holdings,
          selected.max_delegations,
        ) {
        Err(issue) => Err(Preparation(issue))
        Ok(_) => {
          guard owner.phase == Selecting &&
            owner.input is Some(original_input) &&
            physical_equal(original_input, input) &&
            owner.effect_capacity is Some(original_capacity) &&
            physical_equal(original_capacity, capacity) &&
            owner.effect_plan is Some(original_plan) &&
            physical_equal(original_plan, plan) &&
            owner.program_domain_quote is Some(current_quote) &&
            current_quote.0 == r &&
            current_quote.1 == e else {
            if owner.phase == Selecting {
              owner.phase = EffectModelScopeQuoted
            }
            return Err(ForeignOriginal)
          }
          match
            @resources.preparation_capacity_inventory_original(capacity, input) {
            Err(issue) => Err(Preparation(issue))
            Ok(identity) =>
              bind(selected, owner.ledger, identity).map_err(issue => {
                ModelRead(issue)
              })
          }
        }
      }
  }
  if result is Ok(_) {
    owner.program_domain_quote = None
  }
  owner.phase = if result is Ok(_) {
    EffectPlanReserved
  } else {
    EffectModelScopeQuoted
  }
  result
}

///|
/// Complete with the actual original selected Plan. No independently rebuilt
/// plan, request, configuration or prepared computation can stand in for it.
pub fn[I] complete_request_effect_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledEffectManagedPlan,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.phase == EffectPlanReserved &&
    owner.effect_capacity is Some(capacity) &&
    owner.compiled_effect is Some(prepared) &&
    physical_equal(plan.prepared, prepared) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if owner.effect_plan is Some(original) && !physical_equal(original, plan) {
    return Err(ForeignOriginal)
  }
  let (r, e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => return Err(Capacity(issue))
    Ok(value) => value
  }
  if owner.effect_plan is None {
    owner.effect_plan = Some(plan)
  }
  owner.program_body_attempted = true
  owner.phase = Selecting
  let result = @resources.complete_preparation_capacity(
    capacity, input, plan, r, e,
  )
  owner.phase = if result is Ok(_) { EffectBodyReady } else { EffectBodyFailed }
  result.map_err(issue => Capacity(issue))
}

///|
pub fn[I] borrow_request_effect_preparation(
  owner : ClientRequestPreparation[I],
) -> Result[
  @resources.PreparationBodyBorrow[ClientInstalledEffectManagedPlan],
  ClientRequestPreparationIssue,
] {
  guard owner.phase == EffectBodyReady &&
    owner.effect_capacity is Some(capacity) else {
    return Err(WrongPhase)
  }
  owner.phase = Selecting
  let result = @resources.borrow_preparation_body(capacity)
  owner.phase = EffectBodyReady
  result.map_err(issue => Capacity(issue))
}

///|
pub(all) enum ClientEffectRequestAdoptionIssue {
  Preparation(ClientRequestPreparationIssue)
  Adoption(ClientInstalledManagedRunIssue)
}

///|
/// Complete and adopt the selected Effect plan on its original Request.
/// Callers that issued Model scopes retain them before this transition so
/// they can retire them even if the completion or adoption fails.
pub fn[I] complete_and_adopt_request_effect_run(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  scopes : Array[@publication_host.ClientModelReadScope],
) -> Result[ClientInstalledManagedRun, ClientEffectRequestAdoptionIssue] {
  complete_request_effect_preparation(owner, input, plan)
  .map_err(issue => ClientEffectRequestAdoptionIssue::Preparation(issue))
  .bind(_ => {
    let adopted = match scopes {
      [] => begin_request_effect_managed_run(owner, request)
      [scope] => begin_request_effect_model_managed_run(owner, request, scope)
      [scope, ..] =>
        begin_request_effect_model_managed_run(
          owner,
          request,
          scope,
          scopes=Some(scopes),
        )
    }
    adopted.map_err(issue => Adoption(issue))
  })
}

///|
/// Transfer this recovery Request to its checked Effect Plan. Its working
/// reservation already owns restoration of the authenticated compiler. The
/// ordinary Effect Scope and managed adoption still own their reservations.
pub fn[I] adopt_request_recovered_effect_model_run(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  materials : @publication_host.ClientEffectRunMaterials,
  compiled : @publication_host.ClientCompiledRun,
  plan : ClientInstalledEffectManagedPlan,
  quantities : @resources.QuantityAmounts,
  retain_scopes : (Array[@publication_host.ClientModelReadScope]) -> Unit,
) -> Result[ClientInstalledManagedRun, ClientEffectRequestAdoptionIssue] {
  let refusal = ClientEffectRequestAdoptionIssue::Preparation(ForeignOriginal)
  guard physical_equal(plan.request, request) &&
    physical_equal(plan.prepared, materials.prepared) &&
    physical_equal(materials.run_definition, definition) &&
    materials.request is Some(original_request) &&
    @publication_host.client_request_identity_relation(
      original_request, request,
    )
    is SameRequest &&
    @publication_host.client_compiled_run_matches_effect(
      compiled,
      materials.prepared,
      materials.compilation,
    ) &&
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_) &&
    plan.model is Some(model) &&
    physical_equal(model.compiled, compiled) &&
    physical_equal(model.definition, definition) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None &&
    owner.effect_plan is None &&
    owner.program_domain_quote is None else {
    return Err(refusal)
  }
  match request_model_recovery_ledger(owner, input, request, definition) {
    Err(issue) => return Err(Preparation(issue))
    Ok(_) => ()
  }
  owner.phase = Selecting
  let continuation = match
    @resources.continue_preparation_capacity(owner.capacity, input) {
    Err(issue) => {
      owner.phase = ModelRecovery
      return Err(Preparation(Capacity(issue)))
    }
    Ok(continuation) => continuation
  }
  owner.compiled_effect = Some(materials.prepared)
  owner.effect_capacity = Some(continuation)
  owner.phase = EffectPlanReserved
  prepare_request_effect_models_read_scopes(
    owner,
    input,
    plan,
    quantity_limits=Some(quantities),
  )
  .map_err(issue => Adoption(issue))
  .bind(scopes => {
    retain_scopes(scopes)
    complete_and_adopt_request_effect_run(owner, input, plan, request, scopes)
  })
}

///|
/// The existing Effect Run adopts this SAME initial admission and original
/// Plan body. Existing current permission, dispatch and retirement duties stay.
pub fn[I] begin_request_effect_managed_run(
  owner : ClientRequestPreparation[I],
  request : @publication_host.ClientRequestIdentity,
) -> Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue] {
  guard owner.phase == EffectBodyReady &&
    owner.input is Some(input) &&
    owner.effect_capacity is Some(capacity) &&
    owner.compiled_effect is Some(prepared) &&
    owner.effect_plan is Some(plan) else {
    return Err(ForeignOriginal)
  }
  owner.phase = Selecting
  let result = begin_preparation_owned_installed_effect_managed_run_original(
    owner.initial,
    input,
    capacity,
    prepared,
    request,
    plan,
  )
  finish_request_effect_run_adoption(owner, result)
}

///|
/// Adopt the SAME completed Model Plan and previously retained Scope. The
/// ordinary entry above still rejects Model; neither entry chooses a purpose
/// from caller DATA or starts another Node child/bootstrap reservation.
pub fn[I] begin_request_effect_model_managed_run(
  owner : ClientRequestPreparation[I],
  request : @publication_host.ClientRequestIdentity,
  scope : @publication_host.ClientModelReadScope,
  scopes~ : Array[@publication_host.ClientModelReadScope]? = None,
) -> Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue] {
  guard owner.phase == EffectBodyReady &&
    owner.input is Some(input) &&
    owner.effect_capacity is Some(capacity) &&
    owner.compiled_effect is Some(prepared) &&
    owner.effect_plan is Some(plan) else {
    return Err(ForeignOriginal)
  }
  owner.phase = Selecting
  let result = begin_preparation_owned_installed_effect_model_run(
    owner.initial,
    input,
    capacity,
    prepared,
    request,
    plan,
    owner.ledger,
    scope,
    scopes~,
  )
  finish_request_effect_run_adoption(owner, result)
}

///|
fn[I] finish_request_effect_run_adoption(
  owner : ClientRequestPreparation[I],
  result : Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue],
) -> Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue] {
  match result {
    Err(issue) => {
      owner.phase = EffectBodyReady
      Err(issue)
    }
    Ok(run) => {
      owner.effect_capacity = None
      owner.compiled_effect = None
      owner.effect_plan = None
      owner.program_data = None
      owner.program_plan_quote = None
      owner.program_domain_quote = None
      owner.program_domain_compilation_inputs = None
      owner.native_parameters = None
      owner.native_query_declarations = None
      owner.native_parameters_ready = false
      owner.held_program = None
      clear_request_source_input(owner)
      owner.submitted_intent = None
      owner.intent_base = None
      owner.intent_peak_live = false
      owner.input = None
      owner.query_syntax = None
      owner.phase = Selected
      Ok(run)
    }
  }
}
