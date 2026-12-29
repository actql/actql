///|
/// Immutable Pure Source occurrence from the existing admitted parent Plan.
/// No new selection, current observation, read or resource grant is issued.
pub fn installed_managed_source_occurrence(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  slot : Int32,
) -> Result[(Int32, Int32, Int32), ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.ledger is Some(_) &&
    physical_equal(owner.request, request) else {
    return Err(ForeignOriginal)
  }
  if owner.preparation is Some(PreparationContentManaged(_, actual)) {
    guard physical_equal(actual, prepared) &&
      owner.content is KeyedContent(selected, _) &&
      physical_equal(selected.prepared, prepared) &&
      @publication_host.client_keyed_direct_acquisition_coordinates(
        selected.keyed,
      )
      is Some((stage, input, task)) &&
      stage == selected.direct_stage &&
      input == selected.direct_input &&
      task == slot else {
      return Err(ForeignOriginal)
    }
    return Ok((stage, input, task))
  }
  guard owner.preparation is Some(PureManaged(_, actual)) &&
    physical_equal(actual, prepared) &&
    installed_managed_run_direct_occurrence(owner, slot) is Some(coordinate) else {
    return Err(ForeignOriginal)
  }
  Ok(coordinate)
}

///|
/// Select once during backed Plan construction, never while opening a read.
fn installed_direct_occurrences_owned(
  owner : ClientLocalSequenceOwner,
  max_work~ : Int32 = 1000000,
) -> Result[
  @publication_host.ClientDirectAcquisitionOccurrences,
  ClientInstalledManagedRunIssue,
] {
  let selected = match owner {
    Pure(prepared) =>
      @publication_host.select_client_direct_acquisition_occurrences(
        prepared, max_work,
      )
    Effect(prepared) =>
      @publication_host.select_client_effect_direct_acquisition_occurrences(
        prepared, max_work,
      )
  }
  selected.map_err(issue => {
    match issue {
      WorkLimit => InsufficientCapacity
      InvalidLimits
      | ForeignRequest
      | UnsupportedShape
      | DuplicateCapture
      | MissingCapture => Unsupported
    }
  })
}

///|
fn installed_direct_occurrences_match_owner(
  selected : @publication_host.ClientDirectAcquisitionOccurrences,
  owner : ClientLocalSequenceOwner,
) -> Bool {
  match owner {
    Pure(prepared) =>
      @publication_host.client_direct_acquisition_occurrences_match_program(
        selected, prepared,
      )
    Effect(prepared) =>
      @publication_host.client_direct_acquisition_occurrences_match_effect_program(
        selected, prepared,
      )
  }
}

///|
/// Callback-free lookup into the same funded Plan. Complete inputs retain
/// their checked Source slots without claiming completed Query task outputs.
fn installed_managed_run_direct_occurrence(
  run : ClientInstalledManagedRun,
  task : Int32,
) -> (Int32, Int32, Int32)? {
  let owner = match installed_managed_run_owner(run) {
    Ok(value) => value
    Err(_) => return None
  }
  let selected = match run.preparation {
    Some(PureManaged(_, prepared)) => {
      guard run.captured_preparation is Some(plan) &&
        physical_equal(plan.prepared, prepared) &&
        physical_equal(plan.request, run.request) else {
        return None
      }
      plan.direct_occurrences
    }
    Some(PlannedEffectManaged(_, plan)) => {
      if !physical_equal(plan.request, run.request) {
        return None
      }
      plan.direct_occurrences
    }
    _ => None
  }
  guard selected is Some(selected) &&
    installed_direct_occurrences_match_owner(selected, owner) else {
    return None
  }
  @publication_host.client_direct_acquisition_occurrence_at(selected, task)
}
