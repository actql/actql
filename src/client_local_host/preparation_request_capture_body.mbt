///|
let captured_run_read_slot_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 0L,
    reference_slots: 1L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
/// A selected execution Site needs this Run's original Task material.
pub(all) struct ClientCapturedTaskMaterialsSelection {
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  retain : (@publication_host.ClientLocalNodeCapturedTaskFirstWriteMaterials) -> Unit
}

///|
fn[I] construct_request_capture_task_materials(
  owner : ClientRequestPreparation[I],
  input : I,
  capacity : @resources.PreparationCapacity[
    I,
    @publication_host.PreparedClientProgram,
  ],
  plan : ClientInstalledManagedCapturePlan,
  selected : ClientCapturedTaskMaterialsSelection,
) -> @publication_host.ClientLocalNodeCapturedTaskFirstWriteMaterials raise ClientRequestProgramPlanIssue {
  guard owner.native_parameters_ready &&
    plan.compilation is Some(Tasks(_) as compilation) &&
    @publication_host.client_compiled_run_matches_pure_compilation(
      selected.compiled,
      plan.prepared,
      compilation,
    ) else {
    raise Preparation(ForeignOriginal)
  }
  let current = () => {
    owner.phase == Selecting &&
    owner.program_captured is Some(original) &&
    physical_equal(original, plan) &&
    owner.input is Some(original_input) &&
    physical_equal(original_input, input)
  }
  let material = construct_request_original_materials_owned(
    owner,
    input,
    capacity,
    current,
    fund => {
      @publication_host.issue_original_client_captured_task_run_materials(
        plan.request,
        selected.compiled,
        selected.definition,
        owner.native_parameters,
        fund,
      ).map_err(issue => TaskMaterials(issue))
    },
  )
  // The wire and the first Write's chunk bytes coexist until admission. Fund
  // the existing row constructor on the same preparation before transfer.
  owner.phase = Selecting
  let packet : Result[
    @publication_host.ClientLocalNodeCapturedTaskFirstWriteMaterials,
    ClientRequestProgramPlanIssue,
  ] = preparation_module_call(
    () => {
      let mut refusal = None
      let result = @publication_host.prepare_client_local_node_captured_task_first_write_materials(
        material,
        (retained, scratch) => {
          match
            fund_request_capture_task_packet(capacity, input, retained, scratch) {
            Ok(_) => true
            Err(issue) => {
              refusal = Some(issue)
              false
            }
          }
        },
        current,
      )
      if refusal is Some(issue) {
        return Err(Preparation(issue))
      }
      result.map_err(issue => {
        let cause : @publication_host.ClientValuesRunMaterialsIssue = match
          issue {
          CapacityExceeded => MaterialsConstructionRefused("journal_materials")
          Encoding => MaterialsMalformed
        }
        ClientRequestProgramPlanIssue::TaskMaterials(Input(cause))
      })
    },
    () => if owner.phase == Selecting { owner.phase = ProgramPlanReserved },
  )
  packet.unwrap_or_error()
}

///|
fn[I] fund_request_capture_task_packet(
  capacity : @resources.PreparationCapacity[
    I,
    @publication_host.PreparedClientProgram,
  ],
  input : I,
  retained : Int64,
  scratch : Int64,
) -> Result[Unit, ClientRequestPreparationIssue] {
  @resources.preparation_capacity_working_extents(capacity, input)
  .map_err(issue => ClientRequestPreparationIssue::Capacity(issue))
  .bind(extent => {
    guard journal_material_funding_extent(extent, retained, scratch)
      is Some((next_held, next_peak)) else {
      return Err(Policy)
    }
    @resources.reserve_working_preparation_phase(
      capacity, input, next_held, next_peak,
    ).map_err(issue => Capacity(issue))
  })
}

///|
/// Complete the actual captured Plan on the existing Pure prepared capacity.
/// The Run fields/manager borrow own its Plan dependency until actual cleanup.
fn[I] complete_request_capture_preparation(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : ClientInstalledManagedCapturePlan,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.phase == ProgramPlanReserved &&
    owner.program_capacity is Some(capacity) &&
    owner.compiled_program is Some(prepared) &&
    physical_equal(plan.prepared, prepared) else {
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
  // The retained Whole Plan counts input occurrences, while the original
  // Run's base read array was priced per captured task. Several Whole inputs
  // can feed one task. Fund just the extra slots before adopting the Run.
  let extra_reads = Int32::max(
    0,
    plan.whole_sources.length() +
    plan.captures.length() -
    @strategy.graph_captured_prefix(
      @publication_host.prepared_client_graph(prepared),
    ),
  ).to_int64()
  guard @execution.checked_preparation_add_product(
      r, extra_reads, captured_run_read_slot_bytes,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      e, extra_reads, captured_run_read_slot_bytes,
    )
    is Some(execution) else {
    return Err(Policy)
  }
  owner.program_captured = Some(plan)
  owner.phase = Selecting
  if extra_reads > 0L {
    match
      @resources.reserve_working_preparation_phase(
        capacity, input, retained, execution,
      ) {
      Err(issue) => {
        owner.phase = ProgramBodyFailed
        return Err(Capacity(issue))
      }
      Ok(_) => ()
    }
  }
  // A refused grow leaves the capacity working. The Request must abort
  // that owner after its borrowers return, as for other pre-completion errors.
  owner.program_body_attempted = true
  let result = @resources.complete_preparation_capacity(
    capacity, input, prepared, retained, execution,
  )
  owner.phase = if result is Ok(_) {
    ProgramBodyReady
  } else {
    ProgramBodyFailed
  }
  result.map_err(issue => Capacity(issue))
}

///|
pub type ClientCapturedTaskJournalVisit = (
  @publication_host.ClientRunCompilation,
  (
    @publication_host.ClientCompiledRun,
    @publication.PublicationContract,
    (String, Int32, Int32, Int32) -> Bool,
  ) -> Result[
    @publication_host.ClientCapturedTaskRunMaterials,
    @publication_host.ClientTaskRunMaterialsIssue,
  ],
) -> Bool

///|
/// Borrow the completed Task compilation before adoption transfers its
/// original parameter cursor. The returned material must be funded by the
/// caller's current Request. The constructor cannot be retained or repeated.
pub fn[I] with_request_captured_task_journal_materials(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  visit : ClientCapturedTaskJournalVisit,
) -> Result[Unit, @publication_host.ClientTaskRunMaterialsIssue] {
  guard owner.phase == ProgramBodyReady &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.native_parameters_ready &&
    owner.program_captured is Some(plan) &&
    physical_equal(plan.request, request) &&
    plan.compilation is Some(Tasks(_) as compilation) else {
    return Err(RunMismatch)
  }
  let loan = Ref(Some((owner, plan.prepared, compilation, request)))
  defer {
    loan.val = None
  }
  let mut issued = false
  let accepted = visit(compilation, (compiled, definition, fund) => {
    guard loan.val is Some((parent, prepared, original, requested)) &&
      parent.phase == ProgramBodyReady else {
      return Err(@publication_host.RunMismatch)
    }
    loan.val = None
    guard @publication_host.client_compiled_run_matches_pure_compilation(
      compiled, prepared, original,
    ) else {
      return Err(@publication_host.RunMismatch)
    }
    let result = @publication_host.issue_original_client_captured_task_run_materials(
      requested,
      compiled,
      definition,
      parent.native_parameters,
      (purpose, bytes, nodes, depth) => {
        parent.phase == ProgramBodyReady &&
        fund(purpose, bytes, nodes, depth) &&
        parent.phase == ProgramBodyReady
      },
    )
    issued = result is Ok(_)
    result
  })
  if accepted && issued && owner.phase == ProgramBodyReady {
    Ok(())
  } else {
    Err(RunMismatch)
  }
}

///|
/// Original cleanup ownership for a transferred captured Plan. A pending
/// holder cannot adopt a second Run after an interrupted transition.
struct ClientRequestCaptureTransfer[I] {
  parent : ClientRequestPreparation[I]
  mut attempted : Bool
  mut run : ClientInstalledManagedRun?
}

///|
pub fn[I] retain_request_capture_transfer(
  parent : ClientRequestPreparation[I],
) -> Result[ClientRequestCaptureTransfer[I], ClientInstalledManagedRunIssue] {
  guard parent.phase == ProgramBodyReady else { return Err(ForeignOriginal) }
  Ok({ parent, attempted: false, run: None, })
}

///|
pub fn[I] begin_request_capture_managed_run(
  owner : ClientRequestPreparation[I],
  request : @publication_host.ClientRequestIdentity,
  transfer~ : ClientRequestCaptureTransfer[I]? = None,
) -> Result[ClientInstalledManagedRun, ClientInstalledManagedRunIssue] {
  guard !owner.debug_plan_read &&
    owner.phase == ProgramBodyReady &&
    owner.input is Some(input) &&
    owner.program_capacity is Some(capacity) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_captured is Some(plan) else {
    return Err(ForeignOriginal)
  }
  if transfer is Some(original) {
    guard physical_equal(original.parent, owner) &&
      !original.attempted &&
      original.run is None else {
      return Err(ForeignOriginal)
    }
    original.attempted = true
  }
  owner.phase = Selecting
  let result = begin_preparation_owned_installed_capture_run_original(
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
      // Publish custody BEFORE clearing any original parent aliases. If the
      // caller was interrupted after adoption, only this owner can retire it.
      if transfer is Some(original) {
        original.run = Some(run)
      }
      clear_transferred_request_capture(owner)
      Ok(run)
    }
  }
}

///|
fn[I] clear_transferred_request_capture(
  owner : ClientRequestPreparation[I],
) -> Unit {
  owner.program_capacity = None
  owner.program_normalization = None
  owner.program_authoring = None
  owner.compiled_program = None
  owner.program_data = None
  owner.program_plan_quote = None
  owner.program_captured = None
  owner.program_model_direct = None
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
}

///|
/// Resolve cleanup custody on the original parent. An interrupted lower
/// adoption without an observed owner remains pending; it is never replayed.
pub fn[I] observe_request_capture_transfer(
  transfer : ClientRequestCaptureTransfer[I],
) -> Result[ClientInstalledManagedRun?, ClientInstalledManagedRunIssue] {
  let parent = transfer.parent
  match transfer.run {
    Some(run) => {
      if parent.phase == Selecting {
        clear_transferred_request_capture(parent)
      }
      guard parent.phase == Selected else { return Err(ForeignOriginal) }
      Ok(Some(run))
    }
    None =>
      if parent.phase == ProgramBodyReady {
        Ok(None)
      } else {
        Err(CleanupPending)
      }
  }
}
