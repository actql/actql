///|
/// Borrow the existing Plan's checked Direct inventory. This is immutable
/// occurrence DATA, not a new selection, current observation or read grant.
pub fn prepared_installed_effect_source_occurrences(
  plan : ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @publication_host.ClientDirectAcquisitionOccurrences?,
  ClientInstalledManagedRunIssue,
] {
  if !physical_equal(plan.prepared, prepared) ||
    !physical_equal(plan.request, request) {
    return Err(ForeignOriginal)
  }
  match plan.direct_occurrences {
    Some(selected) => {
      // A Program with a Lookup but no Direct reads owns an empty inventory.
      // It is still an installed Source plan with its bound receiving port.
      if plan.graph.bound_source_decisions() is Err(_) ||
        !installed_direct_occurrences_match_owner(selected, Effect(prepared)) {
        return Err(ForeignOriginal)
      }
      Ok(Some(selected))
    }
    None =>
      if plan.transport_bytes.is_empty() &&
        plan.transport_execution_bytes.is_empty() {
        Ok(None)
      } else {
        Err(ForeignOriginal)
      }
  }
}

///|
/// Borrow the same decisions before the first physical claim. An admitted
/// source-free Plan has no pending Source inventory to record.
pub fn prepared_installed_effect_source_decisions(
  plan : ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[@graph.BoundSourceDecisions?, ClientInstalledManagedRunIssue] {
  prepared_installed_effect_source_occurrences(plan, prepared, request).bind(occurrences => {
    match occurrences {
      Some(_) =>
        plan.graph
        .bound_source_decisions()
        .map(value => Some(value))
        .map_err(_ => ForeignOriginal)
      None => Ok(None)
    }
  })
}

///|
/// A saved Source can enter only the receiver of its original bound read.
pub(all) enum ClientSavedSourceReceiver {
  RestoredWhole(ClientInstalledWholeSourceCapacity)
  RestoredQuery(@planning.QueryRequirement, ClientInstalledCaptureCapacity)
}

///|
/// Borrow the checked receipt receiver without opening any physical provider.
pub fn prepared_installed_effect_saved_source_receiver(
  plan : ClientInstalledEffectManagedPlan,
  occurrence : Int32,
) -> Result[ClientSavedSourceReceiver, ClientInstalledManagedRunIssue] {
  installed_effect_bound_source_receiver(plan, occurrence).map(pair => pair.1)
}

///|
/// Borrow the admitted delivery and its receipt contract from the same plan.
fn installed_effect_bound_source_receiver(
  plan : ClientInstalledEffectManagedPlan,
  occurrence : Int32,
) -> Result[
  (@graph.SourceDelivery, ClientSavedSourceReceiver),
  ClientInstalledManagedRunIssue,
] {
  guard plan.graph.direct_source_decision(occurrence) is Ok(decision) else {
    return Err(ForeignOriginal)
  }
  match decision.delivery {
    @graph.Completed(_, _) => {
      guard installed_effect_source_capture_index(plan, occurrence)
        is Some(index) &&
        plan.captures.get(index) is Some(capacity) &&
        installed_pending_query_original(decision, capacity.requirement)
        is Some(_) else {
        return Err(ForeignOriginal)
      }
      Ok((decision.delivery, RestoredQuery(capacity.requirement, capacity)))
    }
    @graph.Supply(_) | @graph.OrderedCandidate(_) => {
      guard plan.whole_sources.get(occurrence) is Some(Some((_, capacity))) &&
        decision.matches_whole_read(capacity.original) else {
        return Err(ForeignOriginal)
      }
      Ok((decision.delivery, RestoredWhole(capacity)))
    }
    @graph.Lookup(_, _, _) => Err(ForeignOriginal)
  }
}

///|
/// Borrow the Query original for either a Row or native capture slot. Whole
/// inputs retain their distinct acquisition; this observation grants no read.
pub fn prepared_installed_effect_managed_query_requirement(
  plan : ClientInstalledEffectManagedPlan,
  occurrence : Int32,
) -> Result[@planning.QueryRequirement, ClientInstalledManagedRunIssue] {
  match prepared_installed_effect_saved_source_receiver(plan, occurrence) {
    Ok(RestoredQuery(requirement, _)) => Ok(requirement)
    _ => Err(ForeignOriginal)
  }
}

///|
/// The same parent/Plan's exact Source slot, without a new whole-inventory
/// walk. Existing current/read gates remain mandatory at the actual entry.
pub fn installed_effect_managed_source_occurrence(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  slot : Int32,
) -> Result[(Int32, Int32, Int32), ClientInstalledManagedRunIssue] {
  guard installed_effect_managed_source_decisions(owner, prepared, request)
    is Ok(decisions) &&
    decisions.direct(slot) is Ok(decision) &&
    decision.direct_opening_task() is Some(task) else {
    return Err(ForeignOriginal)
  }
  let subject = @checked.source_execution_subject(decision.original)
  Ok((subject.stage, subject.input, task))
}

///|
/// Borrow the same admitted source decisions from the installed Effect Run.
pub fn installed_effect_managed_source_decisions(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[@graph.BoundSourceDecisions, ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.ledger is Some(_) &&
    physical_equal(owner.request, request) &&
    owner.preparation is Some(PlannedEffectManaged(_, plan)) &&
    prepared_installed_effect_source_decisions(plan, prepared, request)
    is Ok(Some(decisions)) else {
    return Err(ForeignOriginal)
  }
  Ok(decisions)
}

///|
/// The same managed Plan selects the Source's declaration, requirement,
/// acquisition and complete reader capacity before its original child starts.
/// The returned tuple is DATA on that existing owner, not another Resource
/// issuer, grant, permission or physical cleanup acknowledgement.
pub fn begin_installed_effect_managed_source_read(
  owner : ClientInstalledManagedRun,
  declaration : @row_source_host.RowDeclaration,
  occurrence : Int32,
) -> Result[
  (
    ClientInstalledSourceRead,
    @planning.QueryRequirement,
    @row_source_host.RowAcquisition,
    ClientInstalledCaptureCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  guard owner.preparation is Some(PlannedEffectManaged(_, original_plan)) else {
    return Err(Unsupported)
  }
  let prepared = original_plan.prepared
  let request = owner.request
  let plan = match
    installed_effect_managed_operation_plan(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(plan) => plan
  }
  let (selected, requirement, acquisition, capacity) = match
    prepared_installed_effect_managed_source(plan, occurrence) {
    Err(issue) => return Err(issue)
    Ok(original) => original
  }
  guard physical_equal(selected, declaration) &&
    capacity.acquisition is Some(original) &&
    physical_equal(original, acquisition) &&
    physical_equal(capacity.requirement, requirement) else {
    return Err(ForeignOriginal)
  }
  // Base installed row reads (including the original Mock file reader) use
  // the Plan's complete acquisition capture. A provider-backed reader must
  // additionally retain its same selected provider capacity; neither branch
  // admits caller numbers or substitutes another equal acquisition.
  if capacity.provider is Some((_, provider)) &&
    !installed_provider_row_capture_capacity_matches(
      capacity, acquisition, provider,
    ) {
    return Err(ForeignOriginal)
  }
  // The Run retains this same partially attached read before any later
  // current check can fail. Failure never issues a replacement read or Root.
  guard installed_effect_managed_source_occurrence(
      owner, prepared, request, occurrence,
    )
    is Ok((stage, input, task)) &&
    plan.graph.direct_source_decision(occurrence)
    is Ok({ delivery: @graph.Completed(_, _), .. }) else {
    return Err(ForeignOriginal)
  }
  let read = match
    begin_installed_managed_run_source_read_owned(
      owner,
      occurrence,
      Some((stage, input, task)),
    ) {
    Err(issue) => return Err(issue)
    Ok(read) => read
  }
  match
    attach_installed_source_read_acquisition(
      read, declaration, requirement, acquisition, stage, input,
    ) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  match installed_effect_managed_operation_plan(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(original) if physical_equal(original, plan) => ()
    Ok(_) => return Err(ForeignOriginal)
  }
  Ok((read, requirement, acquisition, capacity))
}

///|
/// Lend the exact Effect Plan occurrence through the shared row reader.
pub fn begin_installed_effect_original_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  occurrence : Int32,
  coordinates : (Int32, Int32, Int32),
) -> Result[ClientInstalledOriginalSourceRead, ClientInstalledManagedRunIssue] {
  let expected = match
    installed_effect_managed_source_occurrence(
      owner, prepared, request, occurrence,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if expected != coordinates {
    return Ok(SourceOccurrenceMismatch)
  }
  begin_installed_selected_original_source_read(
    owner,
    Effect(prepared),
    request,
    declaration,
    occurrence,
  )
}

///|
#derive(Eq, Debug)
pub(all) enum ClientInstalledEffectSourceInputKind {
  WholeSourceInput
  QuerySourceInput
}

///|
/// Immutable variant and owner correspondence only; opening a physical read
/// remains the separate current-fenced managed read entrance.
pub fn installed_effect_managed_source_input_kind(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  occurrence : Int32,
) -> Result[
  ClientInstalledEffectSourceInputKind,
  ClientInstalledManagedRunIssue,
] {
  installed_original_source_input_kind(
    owner,
    Effect(prepared),
    request,
    occurrence,
  )
}

///|
pub fn begin_installed_effect_managed_whole_source_read(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  declaration : @row_source_host.RowDeclaration,
  occurrence : Int32,
) -> Result[
  (
    ClientInstalledSourceRead,
    @sourceviews.SourceAcquisition,
    @row_source_host.RowInputAcquisition,
    ClientInstalledWholeSourceCapacity,
  ),
  ClientInstalledManagedRunIssue,
] {
  let plan = match
    installed_effect_managed_operation_plan(owner, prepared, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard plan.whole_sources.get(occurrence) is Some(Some((selected, source))) &&
    physical_equal(selected, declaration) &&
    installed_effect_managed_source_occurrence(
      owner, prepared, request, occurrence,
    )
    is Ok((stage, input, task)) &&
    plan.graph.direct_source_decision(occurrence) is Ok(decision) &&
    decision.whole_read_ports(source.original) is Some(_) &&
    @publication_host.client_source_acquisition_matches_effect_program(
      prepared,
      stage,
      input,
      source.original,
    ) &&
    @row_source_host.check_row_input_acquisition_original(
      source.acquisition,
      declaration,
      source.original,
    )
    is Ok(_) else {
    return Err(ForeignOriginal)
  }
  let read = match
    begin_installed_managed_run_source_read_owned(
      owner,
      occurrence,
      Some((stage, input, task)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  read.declaration = Some(declaration)
  read.whole_input = Some(source)
  let ledger = match
    require_installed_effect_operation_plan(owner, prepared, request) {
    Ok((current, ledger)) if physical_equal(current, plan) => ledger
    Ok(_) => return Err(ForeignOriginal)
    Err(issue) => return Err(issue)
  }
  guard check_installed_source_read_retained_ledger(read, ledger) is Ok(_) &&
    read.whole_input is Some(actual_source) &&
    physical_equal(actual_source, source) &&
    read.declaration is Some(actual_declaration) &&
    physical_equal(actual_declaration, declaration) else {
    return Err(ForeignOriginal)
  }
  Ok((read, source.original, source.acquisition, source))
}

///|
/// Borrow this Plan's original finite Ledger. Readers are checked at the
/// actual occurrence that supplies a Source.
pub fn installed_effect_source_acquisition_ledger(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  require_installed_effect_operation_plan(owner, prepared, request).bind(pair => {
    require_installed_effect_source_capacity(owner, pair.0, pair.1)
  })
}

///|
fn require_installed_effect_source_capacity(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledEffectManagedPlan,
  ledger : @resources.Ledger,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  if installed_effect_managed_limits_fit(owner, plan, ledger) {
    Ok(ledger)
  } else {
    Err(InsufficientCapacity)
  }
}

///|
/// Lend only the live reader that produced this occurrence. Later checked
/// Sources stay unopened until their receiving Task asks for them.
pub fn installed_effect_received_source_ledger(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  occurrence : Int32,
) -> Result[@resources.Ledger, ClientInstalledManagedRunIssue] {
  let (plan, ledger) = match
    require_installed_effect_operation_plan(owner, prepared, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  check_installed_effect_source_ledger_slot(owner, plan, ledger, occurrence).bind(_ => {
      require_installed_effect_source_capacity(owner, plan, ledger)
    },
  )
}

///|
fn check_installed_effect_source_ledger_slot(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledEffectManagedPlan,
  ledger : @resources.Ledger,
  occurrence : Int32,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  guard owner.reads.length() == plan.whole_sources.length() &&
    plan.whole_sources.get(occurrence) is Some(selected) &&
    owner.reads.get(occurrence) is Some(Some(read)) &&
    check_installed_source_read_retained_ledger(read, ledger) is Ok(_) &&
    read.managed_run is Some((original_owner, original_slot)) &&
    physical_equal(original_owner, owner) &&
    original_slot == occurrence else {
    return Err(ForeignOriginal)
  }
  match selected {
    Some((declaration, source)) => {
      guard read.declaration is Some(actual_declaration) &&
        physical_equal(actual_declaration, declaration) &&
        read.whole_input is Some(actual_source) &&
        physical_equal(actual_source, source) &&
        read.requirement is None &&
        read.acquisition is None else {
        return Err(ForeignOriginal)
      }
    }
    None => {
      guard installed_effect_source_capture_index(plan, occurrence)
        is Some(index) &&
        plan.captures.get(index) is Some(capacity) &&
        capacity.original_input &&
        installed_effect_source_row_index(plan, occurrence) is Some(row) &&
        read.declaration is Some(declaration) &&
        physical_equal(declaration, plan.declarations[row]) &&
        read.requirement is Some(requirement) &&
        physical_equal(requirement, capacity.requirement) &&
        read.acquisition is Some(acquisition) &&
        capacity.acquisition is Some(original) &&
        physical_equal(acquisition, original) &&
        plan.acquisitions.get(row) is Some(selected) &&
        physical_equal(selected, acquisition) else {
        return Err(ForeignOriginal)
      }
      if capacity.provider is Some((selected, provider)) &&
        (
          !physical_equal(selected, acquisition) ||
          !installed_provider_row_capture_capacity_matches(
            capacity, acquisition, provider,
          )
        ) {
        return Err(ForeignOriginal)
      }
    }
  }
  Ok(())
}
