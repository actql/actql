///|
/// Pre-Run identity only. Selection does not authorize an answer or a start.
struct NativeLocalPreparationSelection {
  reference : NativeClientSubmissionReference
  request : @host.ClientRequestIdentity
  namespace_id : String
  checkpoint_id : String
  checkpoint_cid : String
}

///|
pub fn NativeLocalPreparationSelection::checkpoint_cid(self : Self) -> String {
  self.checkpoint_cid
}

///|
fn NativeLocalPreparationSelection::matches(
  self : Self,
  original : @host.ClientPreparationOriginal,
) -> Bool {
  original.record.request == self.request &&
  original.record.artifact.checkpoint_cid == self.checkpoint_cid &&
  original.record.artifact.checkpoint.checkpoint_id == self.checkpoint_id &&
  @host.client_submission_reference_record_wire(original.submission.reference) ==
  native_client_submission_reference_wire(self.reference)
}

///|
/// The scoped locator chooses the owner. An absent Run never implies
/// preparation, and an incoming signed body never selects the attempt.
pub fn NativeLocalJournalCapture::lookup_preparation_by_id_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  namespace_id : String,
  id : String,
) -> Result[NativeLocalPreparationSelection?, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let authority = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = match
      self.operation_scope(host, authority, principal, connection) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let access = queries.access()
    let current = () => {
      self.original_run_operation_allowed(
        host, authority, principal, connection, scope, "read",
      )
      is Ok(true)
    }
    queries.with_original_journal_snapshot(access, () => {
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let original = match
        host.journal.read_preparation_original_locked(
          namespace_id,
          scope,
          id,
          Some(access),
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Ok(None)
        Err(issue) => return Err(Journal(issue))
      }
      let reference = native_submission_reference_record(
        original.submission.reference,
      )
      if host.journal.verify_submission_locked(
          host.epoch,
          reference,
          scope,
          current(),
          reads=Some(access),
        )
        is Err(issue) {
        return Err(Journal(issue))
      }
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      Ok(
        Some({
          reference,
          request: original.record.request,
          namespace_id,
          checkpoint_id: id,
          checkpoint_cid: original.record.artifact.checkpoint_cid,
        }),
      )
    })
  })
}

///|
priv struct NativeLocalPreparationSigningOriginal {
  capture : NativeLocalJournalCapture
  selection : NativeLocalPreparationSelection
  policy : NativeLocalRunPolicyBinding
  context : @host.ClientPreparationContext
  record : @host.ClientPreparationCheckpoint
  material : @host.ClientPreparationMaterial
  cancelled : Bool
}

///|
fn NativeLocalJournalCapture::reopen_preparation_in_snapshot(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  queries : NativeLocalJournalReadQueries,
  original : @host.ClientPreparationOriginal,
  continuation : Bytes,
  review : Bytes,
) -> Result[
  (@host.ClientPreparationContext, @host.ClientPreparationMaterial),
  NativeClientRunJournalIssue,
] {
  let host = authority.host
  let record = original.record
  let artifact = record.artifact
  let reference = native_submission_reference_record(
    original.submission.reference,
  )
  let scope = @host.client_request_authority_scope_cid(record.request)
  guard artifact.checkpoint.kind == @checkpoint.RunScope &&
    artifact.checkpoint.prepare_attempt_id() is Some(attempt_id) &&
    authority.current_for_checkpoint_review(
      host.journal,
      record.request,
      @checkpoint.RunScope,
    ) else {
    return Err(AuthorizationDenied)
  }
  if host.journal.verify_submission_locked(
      host.epoch,
      reference,
      scope,
      true,
      reads=Some(queries.access()),
    )
    is Err(issue) {
    return Err(issue)
  }
  let context : @host.ClientPreparationContext = {
    namespace_id,
    request: record.request,
    reference: original.submission.reference,
    intent: original.submission.intent,
    attempt_id,
    principal: authority.principal,
    connection: authority.connection,
    account: host.session.configuration,
    reviewer: record.reviewer,
  }
  let fund = (bytes, nodes, depth) => {
    self.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
    )
    is Ok(_)
  }
  guard context.reopen(
      artifact,
      continuation,
      review,
      @publication.EvidenceLeaf.limit(),
      fund,
    )
    is Some(material) &&
    material.binding == record.binding else {
    return Err(CustodyLost)
  }
  if !authority.current_for_checkpoint_review(
      host.journal,
      record.request,
      @checkpoint.RunScope,
    ) {
    return Err(AuthorizationDenied)
  }
  Ok((context, material))
}

///|
fn NativeLocalJournalCapture::read_preparation_review_in_snapshot(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  namespace_id : String,
  checkpoint_cid : String,
  maximum : Int32,
  at : String,
  current : () -> Bool,
  queries : NativeLocalJournalReadQueries,
  read : @publication_store.NativePublicationRead,
  key : Bytes,
  original : @host.ClientPreparationOriginal,
  bytes : BytesView,
) -> Result[Result[String, String], NativeClientRunJournalIssue] {
  let artifact = original.record.artifact
  guard current() &&
    artifact.checkpoint_cid == checkpoint_cid &&
    authority.current_for_checkpoint_review(
      authority.host.journal,
      original.record.request,
      @checkpoint.RunScope,
    ) else {
    return Err(AuthorizationDenied)
  }
  if original.cancelled ||
    @checkpoint.checkpoint_expired_at(artifact, at) != Ok(false) {
    return Ok(Err("CheckpointReviewUnavailable"))
  }
  if bytes.length() > maximum {
    return Ok(Err("CheckpointReviewTooLarge"))
  }
  let fund = size => queries.fund_read_metadata(size, size) is Ok(_)
  read
  .read_invocation_checkpoint_continuation(artifact, self.crypto, key, fund)
  .map_err(issue => PublicationObservation(issue))
  .bind(continuation => {
    let wire_bytes = match
      self.fund_checkpoint_public_review_wire(
        queries,
        bytes.length(),
        retain_output=true,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    self
    .reopen_preparation_in_snapshot(
      authority,
      namespace_id,
      queries,
      original,
      continuation,
      bytes.to_owned(),
    )
    .bind(pair => {
      if !current() {
        return Err(AuthorizationDenied)
      }
      checkpoint_public_review_wire(
        checkpoint_cid,
        pair.1.artifact.checkpoint.review_projection_cid,
        bytes,
        wire_bytes,
      )
    })
  })
}

///|
/// Reopen the private holdings under the same Account, Store and active
/// Read. The initial signer and the resume owner both require this join.
fn NativeLocalJournalCapture::preparation_signing_original(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalPreparationSelection,
  store : @publication_store.Store,
) -> Result[NativeLocalPreparationSigningOriginal, NativeLocalAdoptionIssue] {
  let (principal, connection) = policy.subjects()
  guard policy.https_write is None &&
    self.admit_run_read_in_original_read(principal, connection) is Ok(authority) &&
    self.preflight_reviewer(principal, connection, kind=@checkpoint.RunScope)
    is Some(reviewer) else {
    return Err(Journal(AuthorizationDenied))
  }
  let namespace_id = selection.namespace_id
  self.with_checkpoint_original_read(authority, namespace_id, store, (
    queries,
    read,
    _,
    key,
    current,
  ) => {
    let saved = match
      authority.host.journal.read_preparation_original_locked(
        namespace_id,
        authority.run_read_scope(),
        selection.checkpoint_id,
        Some(queries.access()),
      ) {
      Ok(Some(value)) if selection.matches(value) &&
        value.record.reviewer == reviewer => value
      Err(issue) => return Err(issue)
      _ => return Err(AuthorizationDenied)
    }
    if !current() {
      return Err(AuthorizationDenied)
    }
    read
    .read_invocation_waiting_holdings(saved.record.artifact, self.crypto, key, bytes => {
      queries.fund_read_metadata(bytes, bytes) is Ok(_)
    })
    .map_err(issue => PublicationObservation(issue))
    .bind(pair => {
      self
      .reopen_preparation_in_snapshot(
        authority,
        namespace_id,
        queries,
        saved,
        pair.0,
        pair.1,
      )
      .map(opened => {
        capture: self,
        selection,
        policy,
        context: opened.0,
        record: saved.record,
        material: opened.1,
        cancelled: saved.cancelled,
      })
    })
  })
}

///|
/// The Account delegates the tuple, while an adopted Run policy may bound
/// the review to a shorter window than the Checkpoint itself.
fn NativeLocalPreparationSigningOriginal::review_current(self : Self) -> Bool {
  let context = self.context
  @authorization.evaluate_account(context.account, {
    principal: context.principal,
    connection: context.connection,
    resource: "source-free-values",
    operation: "write",
  })
  is @authorization.Delegate(matched) &&
  self.policy.delegated_run_decision(
    matched,
    self.selection.namespace_id,
    context.request,
  )
  is ReviewRun
}

///|
fn NativeLocalPreparationSigningOriginal::active(
  self : Self,
  now : Double,
) -> Bool {
  self.record.revision == 0L &&
  self.record.verified_wire is None &&
  self.record.admitted_definition is None &&
  !self.cancelled &&
  self.capture.original_host() is Some(host) &&
  physical_equal(self.policy.host, host) &&
  self.review_current() &&
  self.context.account.configuration_cid() ==
  host.session.configuration.configuration_cid() &&
  self.context.request == self.record.request &&
  self.record.artifact == self.material.artifact &&
  self.context.reviewer == self.record.reviewer &&
  @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) &&
  @checkpoint.checkpoint_expired_at(self.record.artifact, at) == Ok(false)
}
