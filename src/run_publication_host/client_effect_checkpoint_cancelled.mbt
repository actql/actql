///|
fn[E] verify_stored_effect_checkpoint(
  original : @checkpoint.SealedCheckpoint,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  stored_wire : String,
  checkpoint_issue : (@checkpoint.CheckpointIssue) -> E,
  binding_issue : (ClientEffectCheckpointBindingIssue) -> E,
) -> Result[Unit, E] {
  match @checkpoint.confirm_checkpoint_persisted(original, stored_wire) {
    Ok(_) => ()
    Err(issue) => return Err(checkpoint_issue(issue))
  }
  match
    validate_client_effect_review_checkpoint_subject(
      allowed, definition, original,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(binding_issue(issue))
  }
  match
    bind_client_effect_compiled_run(
      allowed.compilation.owner,
      allowed,
      definition,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(binding_issue(Run(issue)))
  }
  Ok(())
}

///|
pub(all) enum ClientEffectCheckpointCancelledIssue {
  Binding(ClientEffectCheckpointBindingIssue)
  Checkpoint(@checkpoint.CheckpointIssue)
  RunState(@publication.RunStateIssue)
}

///|
/// Encode confirmed whole-Run cancellation DATA for the same stored review.
/// The original Host must independently establish no grant, dispatch, unknown
/// outcome or publication and actual stopping/current/CAS. No Bool or task
/// cleanup observation is upgraded to those facts by this pure projection.
pub fn client_effect_review_checkpoint_cancelled_state(
  original : @checkpoint.SealedCheckpoint,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  stored_wire : String,
  updated_at : String,
  declared_results : Array[String],
  limits : @checkpoint.WireLimits,
) -> Result[String, ClientEffectCheckpointCancelledIssue] {
  match
    verify_stored_effect_checkpoint(
      original,
      allowed,
      definition,
      stored_wire,
      issue => ClientEffectCheckpointCancelledIssue::Checkpoint(issue),
      issue => ClientEffectCheckpointCancelledIssue::Binding(issue),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let run_id = match @publication.run_definition_run_id(definition) {
    Ok(value) => value
    Err(_) => return Err(Binding(ForeignSubject))
  }
  @publication.issue_confirmed_cancelled_unpublished_run_state_wire(
    run_id,
    updated_at,
    declared_results,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).map_err(issue => RunState(issue))
}
