///|
/// Serialize the original report-bound delivery using the common Owner.
/// Authentication facts and the claim come from trusted callers; this bridge
/// performs no physical signature check, durable claim or Provider write.
fn prepare_coordinator_effect_resume_delivery(
  report : @remote.RemoteEffectCheckpointReport,
  resolution_wire : String,
  authentication : FixedArray[String],
  reviewer_keys : FixedArray[String],
  reviewer_ids : FixedArray[String],
  claimant : String,
  generation : Int64,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@remote.RemoteEffectResumeDelivery, @remote.DispatchIssue] {
  if authentication.length() != 6 ||
    reviewer_keys.length() != reviewer_ids.length() ||
    reviewer_keys.length() > 64 {
    return Err(@remote.InvalidDispatch)
  }
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes,
    max_nodes,
    max_depth,
  }
  let auth : @checkpoint.HostAuthentication = {
    key_id: authentication[0],
    reviewer_id: authentication[1],
    expected_authority_scope_cid: authentication[2],
    authority_context_cid: authentication[3],
    policy_cid: authentication[4],
    proof_preimage: authentication[5],
  }
  let reviewers : Array[@checkpoint.ReviewerAuthority] = []
  for index = 0; index < reviewer_keys.length(); index = index + 1 {
    reviewers.push({
      key_id: reviewer_keys[index],
      reviewer_id: reviewer_ids[index],
    })
  }
  let admitted = match
    @checkpoint.admit_attested_effect_resolution(
      @remote.remote_effect_checkpoint_report_checkpoint(report),
      resolution_wire,
      auth,
      reviewers,
      limits,
    ) {
    Ok(value) => value
    Err(_) => return Err(@remote.InvalidDispatch)
  }
  @remote.prepare_remote_effect_resume_delivery(
    report,
    admitted.resolution,
    { claimant, generation, },
    limits,
  )
}

///|
/// Serialize through the same original report-bound common Owner. This does
/// not authenticate a physical signature or establish a current send fence.
#export_name("coordinatorEffectResumeDeliveryJson")
pub fn coordinator_effect_resume_delivery_json(
  report : @remote.RemoteEffectCheckpointReport,
  resolution_wire : String,
  authentication : FixedArray[String],
  reviewer_keys : FixedArray[String],
  reviewer_ids : FixedArray[String],
  claimant : String,
  generation : Int64,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @remote.DispatchIssue] {
  match
    prepare_coordinator_effect_resume_delivery(
      report, resolution_wire, authentication, reviewer_keys, reviewer_ids, claimant,
      generation, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => Ok(@remote.remote_effect_resume_delivery_json(value))
    Err(issue) => Err(issue)
  }
}

///|
/// Serialize through the same original report-bound common Owner. This does
/// not authenticate a physical signature or establish a current send fence.
#export_name("coordinatorEffectResumePollJson")
pub fn coordinator_effect_resume_poll_json(
  report : @remote.RemoteEffectCheckpointReport,
  resolution_wire : String,
  authentication : FixedArray[String],
  reviewer_keys : FixedArray[String],
  reviewer_ids : FixedArray[String],
  claimant : String,
  generation : Int64,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @remote.DispatchIssue] {
  match
    prepare_coordinator_effect_resume_delivery(
      report, resolution_wire, authentication, reviewer_keys, reviewer_ids, claimant,
      generation, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => @remote.remote_poll_effect_resume_json(value)
    Err(issue) => Err(issue)
  }
}
