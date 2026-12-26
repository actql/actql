///|
fn NativeLocalJournalCapture::effect_review_reader_selected(
  self : Self,
  authority : NativeLocalPolicyAuthority,
) -> Bool {
  guard self.opening is JournalAcquired(host) else { return false }
  if host.session.retained_product is Some(opening) &&
    opening.operator_settings is Some(_) {
    return opening.effect_review_readers.contains(authority.principal)
  }
  // Built-in Mock startup selects the same default Preview reader as the
  // Native operator bootstrap. The scoped read still checks the current
  // Account, original Run and checkpoint before disclosing its stored body.
  let (principal, connection) = @host.client_local_product_default_control()
  self.sdk_mock_project_selected() &&
  host.session.configuration.bootstrap_profile() ==
  Some(@authorization.local_mock_profile_identity()) &&
  host.session.configuration.account_id() == principal &&
  authority.principal == principal &&
  authority.connection == connection
}

///|
fn NativeLocalJournalCapture::read_effect_review_in_snapshot(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  checkpoint_cid : String,
  maximum : Int32,
  at : String,
  current : () -> Bool,
  queries : NativeLocalJournalReadQueries,
  original : @host.ClientEffectCheckpointOriginal,
  bytes : BytesView,
) -> Result[Result[String, String], NativeClientRunJournalIssue] {
  let (request, artifact, unanswered) = match original {
    @host.PendingEffect(waiting) =>
      (waiting.run.request, waiting.checkpoint.artifact, true)
    @host.ClosedEffect(closed) if closed.checkpoint.resolution_cid is Some(_) =>
      (closed.request, closed.checkpoint.artifact, false)
    _ => return Err(AuthorizationDenied)
  }
  let host = authority.host
  guard @host.client_effect_run_checkpoint(artifact) &&
    artifact.checkpoint_cid == checkpoint_cid &&
    current() &&
    authority.current_for_checkpoint_review(
      host.journal,
      request,
      artifact.checkpoint.kind,
    ) else {
    return Err(AuthorizationDenied)
  }
  if unanswered && @checkpoint.checkpoint_expired_at(artifact, at) == Ok(true) {
    return Ok(Err("CheckpointReviewUnavailable"))
  }
  if bytes.length() > maximum {
    return Ok(Err("CheckpointReviewTooLarge"))
  }
  let limits = saved_effect_review_wire_limits(maximum)
  let wire = @utf8.decode(bytes) catch { _ => return Err(CustodyLost) }
  let resources = queries.original
  let cursor = match
    self.admit_effect_wire_in_original_read(
      wire,
      limits,
      resources.metadata_retained(),
      retained => resources.retain_metadata_total(retained),
      current,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let usage = @decode.admission_usage(cursor)
  guard self.prepare_model_entry_construction(
      Some(bytes.length()),
      nodes=usage.nodes,
      depth=usage.depth,
      retain_output=true,
    )
    is Ok(_) else {
    return Err(CapacityExceeded)
  }
  let artifact_cid = match
    original.confirm_review_original(checkpoint_cid, wire, limits) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let wire_bytes = match
    self.fund_checkpoint_public_review_wire(
      queries,
      bytes.length(),
      retain_output=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard current() &&
    authority.current_for_checkpoint_review(
      host.journal,
      request,
      artifact.checkpoint.kind,
    ) else {
    return Err(AuthorizationDenied)
  }
  checkpoint_public_review_wire(checkpoint_cid, artifact_cid, bytes, wire_bytes)
}
