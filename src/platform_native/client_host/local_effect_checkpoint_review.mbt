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
  namespace_id : String,
  binding : String,
  checkpoint_cid : String,
  maximum : Int32,
  at : String,
  current : () -> Bool,
  queries : NativeLocalJournalReadQueries,
  read : @publication_store.NativePublicationRead,
  key : Bytes,
) -> Result[Result[String, String], NativeClientRunJournalIssue] {
  let resources = queries.original
  let fund_store = layout => {
    self.fund_saved_model_store_read(resources, layout, retained=true) is Ok(_)
  }
  let fund = (bytes, nodes, depth) => {
    self
    .prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
    )
    .map_err(_ => NativeClientRunJournalIssue::CapacityExceeded)
  }
  let limits = native_checkpoint_limits()
  let wire = match
    read.read_effect_review_checkpoint_wire(
      checkpoint_cid,
      limits.max_wire_bytes,
      self.crypto,
      key,
      fund_store,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(AuthorizationDenied)
    Err(issue) => return Err(PublicationObservation(issue))
  }
  guard fund(wire.length() * 3, limits.max_nodes, limits.max_depth) is Ok(_) else {
    return Err(CapacityExceeded)
  }
  guard @checkpoint.admit_checkpoint_wire(wire, limits) is Ok(artifact) &&
    artifact.checkpoint_cid == checkpoint_cid else {
    return Err(CustodyLost)
  }
  guard artifact.checkpoint.kind == @checkpoint.EffectSet else {
    return Err(AuthorizationDenied)
  }
  guard artifact.checkpoint.run_definition_cid() is Some(definition_cid) &&
    @checkpoint.confirm_checkpoint_persisted(artifact, wire) is Ok(persisted) else {
    return Err(CustodyLost)
  }
  let host = authority.host
  let scope = authority.run_read_scope()
  let original = match
    self.read_scoped_checkpoint_public_review_original(
      host,
      queries,
      namespace_id,
      scope,
      binding,
      artifact.checkpoint.checkpoint_id,
      retain_output=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (request, selected, unanswered) = match original {
    Some(@host.EffectReview(@host.PendingEffect(waiting))) =>
      (waiting.run.request, waiting.checkpoint.artifact, true)
    Some(@host.EffectReview(@host.ClosedEffect(closed))) if closed.checkpoint.resolution_cid
      is Some(_) => (closed.request, closed.checkpoint.artifact, false)
    _ => return Err(AuthorizationDenied)
  }
  guard selected == artifact &&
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
  let continuation = match
    read.read_effect_review_continuation_wire(
      artifact,
      self.crypto,
      key,
      fund_store,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let parse = (wire, maximum) => {
    self
    .admit_effect_wire_in_original_read(
      wire,
      saved_effect_review_wire_limits(maximum),
      resources.metadata_retained,
      retained => resources.metadata_retained = retained,
      current,
    )
    .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
  }
  let cursor = match
    parse(
      continuation,
      self.max_snapshot_bytes
      .min(@publication.EvidenceLeaf.limit().to_int64())
      .to_int(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let fields = match saved_effect_review_fields_from_cursor(cursor) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard epoch_text(fields, "request_scope_cid") ==
    Some(@host.client_request_scope_cid(request)) &&
    epoch_text(fields, "authority_scope_cid") == Some(scope) &&
    epoch_text(fields, "review_projection_cid") ==
    Some(artifact.checkpoint.review_projection_cid) &&
    epoch_text(fields, "authoring_context_cid") is Some(authoring) else {
    return Err(CustodyLost)
  }
  let (extent, layout) = match
    read.effect_preview_restore_construction(persisted, authoring) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  if !extent.fits_review_bound(maximum) {
    return Ok(Err("CheckpointReviewTooLarge"))
  }
  guard current() && fund_store(layout) else { return Err(CapacityExceeded) }
  let bytes = match
    read.read_effect_preview_original_bytes(extent, self.crypto, key) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let byte_length = bytes.length()
  if byte_length > maximum {
    return Ok(Err("CheckpointReviewTooLarge"))
  }
  let preview = @utf8.decode(bytes) catch { _ => return Err(CustodyLost) }
  let cursor = match parse(preview, maximum) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let usage = @decode.admission_usage(cursor)
  guard self.prepare_effect_display_identity_construction(
      resources.metadata_retained,
      byte_length,
      usage.nodes,
      Int32::max(1, usage.depth),
    )
    is Ok(_) else {
    return Err(CapacityExceeded)
  }
  let preview_limits = saved_effect_review_wire_limits(maximum)
  guard @publication.admit_effect_preview_identity_cursor_with_original(
      preview,
      cursor,
      definition_cid,
      authoring,
      preview_limits.max_wire_bytes,
      preview_limits.max_nodes,
      preview_limits.max_depth,
    )
    is Ok((identity, _)) &&
    @publication.effect_preview_semantic_identity(identity) ==
    artifact.checkpoint.required_artifact_cid else {
    return Err(CustodyLost)
  }
  let wire_bytes = match
    self.fund_checkpoint_public_review_wire(
      queries,
      byte_length,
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
  checkpoint_public_review_wire(
    checkpoint_cid,
    artifact.checkpoint.review_projection_cid,
    bytes,
    wire_bytes,
  )
}
