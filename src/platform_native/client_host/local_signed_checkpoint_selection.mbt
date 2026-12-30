///|
/// A closed answer has no active checkpoint authority. In particular a
/// repeated target answer cannot be applied to its waiting successor.
pub(all) enum NativeLocalSignedCheckpointSelection {
  AnswerPrincipalMismatch
  ActiveSignedCheckpoint(NativeLocalCheckpointSelection)
  PreparationSignedCheckpoint(NativeLocalPreparationSelection)
  RecordedSignedCheckpoint(NativeLocalSavedEffectAnswerResult)
  ArchivedSignedModelCheckpoint(@host.ClientClosedModelCheckpointOriginal)
  AnswerCheckpointCidMismatch
}

///|
priv enum NativeLocalRecordedEffect {
  ActiveEffectRecord(NativeLocalCheckpointSelection)
  ArchivedTargetRecord(@host.ClientEffectClosedOriginal)
}

///|
priv enum NativeLocalArchivedAnswer {
  ArchivedReadOriginal(@host.ClientEffectClosedOriginal)
  ArchivedModelOriginal(@host.ClientClosedModelCheckpointOriginal)
}

///|
/// Select an archived answer only by rejoining the authenticated locator to
/// its Run and submitted originals under the current RunRead.
fn NativeLocalJournalCapture::archived_checkpoint_answer(
  self : Self,
  principal : String,
  connection : String,
  namespace_id : String,
  id : String,
  cid : String,
) -> Result[NativeLocalArchivedAnswer?, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = match
      self.operation_scope(host, material, principal, connection) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let current = () => {
      self.original_run_operation_allowed(
        host, material, principal, connection, scope, "read",
      )
      is Ok(true)
    }
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      guard current() else { return Err(Journal(AuthorizationDenied)) }
      self
      .read_archived_checkpoint_answer_in_snapshot(
        host, queries, namespace_id, scope, id, cid,
      )
      .map(value => if value is Some(_) && current() { value } else { None })
    })
  })
}

///|
fn NativeLocalJournalCapture::read_archived_checkpoint_answer_in_snapshot(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  scope : String,
  id : String,
  cid : String,
) -> Result[NativeLocalArchivedAnswer?, NativeLocalAdoptionIssue] {
  let reads = queries.access()
  let locator = match
    client_journal_read(
      host.database,
      "client_checkpoint_id_index",
      @host.client_checkpoint_locator_key(scope, id),
      reads=Some(reads),
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(Journal(issue))
  }
  guard @host.decode_client_checkpoint_locator(locator) is Ok(location) &&
    location.checkpoint_id == id &&
    @host.client_request_authority_scope_cid(location.request) == scope else {
    return Err(CustodyLost)
  }
  guard location.is_archived() && location.checkpoint_cid == cid else {
    return Ok(None)
  }
  let run = match host.journal.retained(location.request, reads=Some(reads)) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(Journal(issue))
  }
  guard run.publication_binding is Some(binding) &&
    @publication.run_definition_namespace(run.definition) == Some(namespace_id) else {
    return Err(CustodyLost)
  }
  match
    self.read_checkpoint_at_locator(
      host,
      queries,
      namespace_id,
      scope,
      binding,
      locator,
      retain_output=true,
    ) {
    Ok(
      Some(
        TargetReadReview(ClosedEffect(closed))
        | SourceReadReview(ClosedEffect(closed)),
      ),
    ) if closed.current is None &&
      closed.request == location.request &&
      closed.checkpoint.artifact.checkpoint_cid == cid &&
      closed.checkpoint.verified_wire is Some(_) =>
      Ok(Some(ArchivedReadOriginal(closed)))
    Ok(Some(ClosedModelReview(closed))) if closed.request == location.request &&
      closed.checkpoint.artifact.checkpoint_cid == cid &&
      closed.checkpoint.verified_wire is Some(_) =>
      Ok(Some(ArchivedModelOriginal(closed)))
    Ok(_) => Ok(None)
    Err(issue) => Err(Journal(issue))
  }
}

///|
/// Resolve the signed answer's Checkpoint ID under the adopted Client's
/// existing RunRead. The supplied CID names the original; it supplies no grant.
pub fn NativeLocalJournalCapture::select_signed_local_checkpoint_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  checkpoint_cid : String,
  resolution_wire : String,
  approval_wire : String?,
  namespace_id : String,
  now : Double,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
  control~ : NativeLocalStoreOperation? = None,
) -> Result[NativeLocalSignedCheckpointSelection?, NativeLocalAdoptionIssue] {
  let limits = native_checkpoint_limits()
  let fund = (wire : String) => {
    let units = wire.length()
    units <= limits.max_wire_bytes &&
    self.prepare_model_entry_construction(
      Some(units * 3),
      nodes=Int32::min(units, limits.max_nodes),
      depth=limits.max_depth,
    )
    is Ok(_)
  }
  guard fund(resolution_wire) else { return Err(ConfigurationLimit) }
  guard @checkpoint.read_checkpoint_resolution_proof_input(
      resolution_wire, limits,
    )
    is Ok(proof) &&
    proof.checkpoint_reference() is Some((id, cid)) else {
    return Err(InvalidInput)
  }
  if cid != checkpoint_cid {
    return Ok(Some(AnswerCheckpointCidMismatch))
  }
  // Reject a foreign Model signer before the ID index can disclose whether
  // the Checkpoint exists. This check cannot authorize a resolution.
  if control is None &&
    approval_wire is Some(wire) &&
    self.signing_installations.any(entry => {
      entry.checkpoint_kind == @checkpoint.ModelInvocation
    }) {
    guard fund(wire) else { return Err(ConfigurationLimit) }
    if proof.declared_approval_kind(wire) == Some(@checkpoint.ModelInvocation) {
      let reviewers = match
        self.model_checkpoint_registrations_in_original_read() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let subject = match answer_origin {
        ConfiguredHttpsCheckpointAnswer(authenticated, _, _) => authenticated
        AdoptedLocalCheckpointAnswer => principal
      }
      if !reviewers.any(entry => {
          entry.principal_id == subject &&
          entry.authority.reviewer_id == proof.actor &&
          entry.authority.key_id == proof.key_id
        }) {
        return Ok(Some(AnswerPrincipalMismatch))
      }
    }
  }
  if answer_origin is AdoptedLocalCheckpointAnswer && control is None {
    match
      self.lookup_preparation_by_id_in_original_read(
        principal, connection, namespace_id, id,
      ) {
      Ok(Some(original)) if original.checkpoint_cid() == checkpoint_cid =>
        return Ok(Some(PreparationSignedCheckpoint(original)))
      Ok(Some(_)) => return Ok(None)
      Ok(None) => ()
      Err(issue) => return Err(issue)
    }
  }
  let recorded = candidate => {
    self
    .observe_recorded_effect_answer(
      candidate,
      principal,
      connection,
      resolution_wire,
      approval_wire,
      now,
      answer_origin~,
      control~,
    )
    .map(value => {
      Some(
        NativeLocalSignedCheckpointSelection::RecordedSignedCheckpoint(value),
      )
    })
  }
  match
    self.archived_checkpoint_answer(
      principal, connection, namespace_id, id, checkpoint_cid,
    ) {
    Ok(Some(ArchivedReadOriginal(closed))) =>
      return recorded(ArchivedTargetRecord(closed))
    Ok(Some(ArchivedModelOriginal(closed))) =>
      return Ok(Some(ArchivedSignedModelCheckpoint(closed)))
    Ok(None) => ()
    Err(issue) => return Err(issue)
  }
  self
  .lookup_original_checkpoint_by_id_in_original_read(
    principal, connection, id, now,
  )
  .bind(value => value.map_err(issue => Journal(issue)))
  .bind(value => {
    guard value is Some(selected) && selected.checkpoint_cid() == checkpoint_cid else {
      return Ok(None)
    }
    if selected.recorded_effect_answer {
      recorded(ActiveEffectRecord(selected))
    } else {
      Ok(Some(ActiveSignedCheckpoint(selected)))
    }
  })
}
