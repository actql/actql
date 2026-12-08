///|
pub(all) enum EffectResponseSettlementIssue[Cause] {
  InvalidOutcome
  Store(Cause)
}

///|
pub(all) enum EffectResponseProjection {
  Unverified
  ProviderResponse
  TerminalResponse
}

///|
pub fn effect_response_needs_confirmation(
  projection : EffectResponseProjection,
  has_provider_evidence : () -> Bool,
) -> Bool {
  projection is ProviderResponse && has_provider_evidence()
}

///|
/// Project only the response returned by the original durable write.
/// Callers without a projector retain the original physical observation.
pub fn[Stored, Projection] project_recorded_effect_response(
  physical : Projection,
  stored : Stored,
  project : ((Stored) -> Projection)?,
) -> Projection {
  match project {
    Some(project) => project(stored)
    None => physical
  }
}

///|
pub(all) enum EffectRecoveredProjection[Projection] {
  RetainedOutcome
  Reprojected(Projection)
}

///|
/// A saved outcome resumes the original terminal transition. A failed
/// commit propagates its error before recovery can read the provider again.
pub fn[Projection, Cause] recover_effect_response_projection(
  confirmation_available : Bool,
  outcome_is_recorded : () -> Bool,
  commit_original : () -> Result[Unit, Cause],
  project_stored : () -> Result[Projection, Cause],
) -> Result[EffectRecoveredProjection[Projection], Cause] {
  if confirmation_available && outcome_is_recorded() {
    commit_original().map(_ => RetainedOutcome)
  } else {
    project_stored().map(projected => Reprojected(projected))
  }
}

///|
/// Complete a row only from a projected terminal response. An absent or
/// unverified provider response carries no authority to write an outcome.
/// Record the checked receipt before committing the terminal transition.
pub fn[Receipt, Terminal, Cause] settle_effect_response(
  projection : EffectResponseProjection,
  outcome_state : () -> EffectRowState?,
  record : () -> Result[Receipt, Cause],
  commit : () -> Result[Terminal, Cause],
) -> Result[(Receipt, Terminal)?, EffectResponseSettlementIssue[Cause]] {
  match effect_response_has_terminal_outcome(projection, outcome_state) {
    Ok(true) => ()
    Ok(false) => return Ok(None)
    Err(_) => return Err(InvalidOutcome)
  }
  let receipt = match record() {
    Ok(receipt) => receipt
    Err(cause) => return Err(Store(cause))
  }
  commit()
  .map(terminal => Some((receipt, terminal)))
  .map_err(cause => Store(cause))
}

///|
pub fn effect_response_has_terminal_outcome(
  projection : EffectResponseProjection,
  outcome_state : () -> EffectRowState?,
) -> Result[Bool, Unit] {
  guard projection is TerminalResponse else { return Ok(false) }
  match outcome_state() {
    Some(Applied) | Some(Failed) => Ok(true)
    _ => Err(())
  }
}
