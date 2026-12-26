///|
/// Original selected identity, not a disclosure of Preview, approval, a signing
/// use, a grant or a continuation. Only the same adopted Host constructs it.
struct NativeLocalCheckpointSelection {
  reference : NativeClientSubmissionReference
  request : @host.ClientRequestIdentity
  run_definition_cid : String
  checkpoint_id : String
  checkpoint_cid : String
  kind : @checkpoint.CheckpointKind
  recorded_effect_answer : Bool
}

///|
pub fn NativeLocalCheckpointSelection::reference(
  self : NativeLocalCheckpointSelection,
) -> NativeClientSubmissionReference {
  self.reference
}

///|
pub fn NativeLocalCheckpointSelection::request(
  self : NativeLocalCheckpointSelection,
) -> @host.ClientRequestIdentity {
  self.request
}

///|
/// Exact Run identity selected by the authenticated submission.
pub fn NativeLocalCheckpointSelection::run_definition_cid(
  self : NativeLocalCheckpointSelection,
) -> String {
  self.run_definition_cid
}

///|
pub fn NativeLocalCheckpointSelection::checkpoint_id(
  self : NativeLocalCheckpointSelection,
) -> String {
  self.checkpoint_id
}

///|
pub fn NativeLocalCheckpointSelection::checkpoint_cid(
  self : NativeLocalCheckpointSelection,
) -> String {
  self.checkpoint_cid
}

///|
/// Classify the exact sealed Checkpoint already selected by the Host.
pub fn NativeLocalCheckpointSelection::checkpoint_kind(
  self : NativeLocalCheckpointSelection,
) -> @checkpoint.CheckpointKind {
  self.kind
}

///|
/// Join an original Run reference to its retained, resuming Checkpoint
/// through the current scoped definition index and original Submission.
/// An admitted Run without a resuming Checkpoint can still be observed.
pub fn NativeLocalJournalCapture::lookup_resuming_checkpoint_for_run_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
  definition_cid : String,
  now : Double,
) -> Result[NativeLocalCheckpointSelection?, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    let current = () => {
      saved_run_selection_current(
        host,
        self.crypto,
        principal,
        connection,
        scope,
        capture=Some(self),
      )
    }
    if !current() {
      return Err(Journal(AuthorizationDenied))
    }
    let reads = Some(operations.reads)
    let selected_checkpoint = match
      host.journal.transaction_with_reads(
        () => {
          if !current() {
            return Err(AuthorizationDenied)
          }
          let key = match
            client_journal_run_definition_key(
              host.database,
              definition_cid,
              reads,
            ) {
            Ok(Some(value)) => value
            Ok(None) => return Err(CustodyLost)
            Err(issue) => return Err(Physical(issue))
          }
          let row = match
            read_client_journal_value(host.database, "client_runs", key, reads) {
            Ok(value) => value
            Err(issue) => return Err(Physical(issue))
          }
          let original = match
            host.journal.admit_retained_record(key, row, reads~) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard @host.client_request_scope_cid(original.request) == key &&
            @host.client_request_authority_scope_cid(original.request) == scope &&
            @publication.publication_contract_identity(original.definition) ==
            definition_cid &&
            current() else {
            return Err(ForeignRun)
          }
          guard original.checkpoint is Some(checkpoint) &&
            (
              @host.client_effect_run_checkpoint(checkpoint.artifact) ||
              checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation
            ) &&
            checkpoint.state.status == @publication.Resuming else {
            return Ok(None)
          }
          Ok(
            Some(
              (
                original.request,
                checkpoint.artifact.checkpoint.checkpoint_id,
                checkpoint.artifact.checkpoint_cid,
              ),
            ),
          )
        },
        reads~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    guard selected_checkpoint is Some((request, checkpoint_id, checkpoint_cid)) else {
      return Ok(None)
    }
    match
      host.lookup_original_checkpoint_by_id_with_operations(
        self.crypto,
        principal,
        connection,
        checkpoint_id,
        now,
        operations~,
        capture=Some(self),
        resuming_only=true,
      ) {
      Ok(Some(selected)) if selected.run_definition_cid == definition_cid &&
        selected.checkpoint_cid == checkpoint_cid &&
        @host.client_request_identity_relation(selected.request, request) ==
        @host.SameRequest &&
        current() => Ok(Some(selected))
      Ok(None) => Err(Journal(ForeignRun))
      Ok(_) => Err(Journal(CustodyLost))
      Err(issue) => Err(Journal(issue))
    }
  })
}

///|
/// Exact ID is a selector only. The locator is rejoined to the authenticated
/// original Submission, Run and Checkpoint under current RunRead. A missing
/// legacy locator stays unavailable; this never scans, backfills or prepares.
pub fn NativeLocalHostConnection::lookup_original_checkpoint_by_id(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  id : String,
  now : Double,
) -> Result[NativeLocalCheckpointSelection?, NativeClientRunJournalIssue] {
  self.lookup_original_checkpoint_by_id_with_operations(
    crypto,
    principal,
    connection,
    id,
    now,
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeLocalHostConnection::lookup_original_checkpoint_by_id_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  id : String,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
  resuming_only~ : Bool = false,
) -> Result[NativeLocalCheckpointSelection?, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if id.is_empty() || id.length() > 65536 {
    return Err(InvalidSubmission)
  }
  let scope_result = match capture {
    None => self.authority_scope_cid(principal, connection, crypto)
    Some(original) => {
      guard original.opening is JournalAcquired(host) &&
        physical_equal(host, self) else {
        return Err(AuthorizationDenied)
      }
      original.authority_scope_cid_in_original_read(principal, connection)
    }
  }
  let scope = match scope_result {
    Ok(value) => value
    Err(_) => return Err(AuthorizationDenied)
  }
  let current = () => {
    saved_run_selection_current(
      self,
      crypto,
      principal,
      connection,
      scope,
      capture~,
    )
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  let locator = match
    self.journal.transaction_with_reads(
      () => {
        if !current() {
          return Err(AuthorizationDenied)
        }
        let selected = self.journal.checkpoint_locator_by_id_locked(
          scope,
          id,
          reads~,
        )
        if !current() {
          return Err(AuthorizationDenied)
        }
        selected
      },
      reads~,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let request = locator.request
  let reference = match
    self.lookup_submission_reference_by_request_id_with_operations(
      crypto,
      principal,
      connection,
      @host.client_request_caller_id(request),
      now,
      operations~,
      capture~,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  let original = match
    self.lookup_submitted_checkpoint_metadata_with_operations(
      crypto,
      principal,
      connection,
      reference,
      request,
      now,
      operations~,
      capture~,
      resume_locator=if resuming_only { Some(locator) } else { None },
    ) {
    Ok(Some(value)) => value
    Ok(None) if resuming_only => return Ok(None)
    Err(Journal(issue)) => return Err(issue)
    _ => return Err(CustodyLost)
  }
  // Recheck the same selected CID after the existing clock/current callbacks.
  // No callback may exchange the original checkpoint between selection/reply.
  let selected = match
    self.journal.transaction_with_reads(
      () => {
        if !current() {
          return Err(AuthorizationDenied)
        }
        let actual = match
          self.journal.checkpoint_request_by_id_locked(scope, id, reads~) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        if @host.client_request_identity_relation(actual, request) !=
          @host.SameRequest {
          return Err(ForeignRun)
        }
        let record = match self.journal.retained(actual, reads~) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        guard @publication.publication_contract_identity(record.definition) ==
          original.run_definition_cid &&
          record.checkpoint is Some(checkpoint) &&
          checkpoint.artifact.checkpoint_cid == original.checkpoint_cid else {
          return Err(CustodyLost)
        }
        if resuming_only &&
          checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
          record.revision != original.revision {
          // A claim committed since selection belongs to another Work.
          return Ok(None)
        }
        if !current() {
          return Err(AuthorizationDenied)
        }
        Ok(
          Some({
            reference,
            request,
            run_definition_cid: original.run_definition_cid,
            checkpoint_id: id,
            checkpoint_cid: original.checkpoint_cid,
            kind: checkpoint.artifact.checkpoint.kind,
            recorded_effect_answer: @host.client_effect_run_checkpoint(
              checkpoint.artifact,
            ) &&
            checkpoint.verified_wire is Some(_),
          }),
        )
      },
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(selected)
}

///|
/// Project an acknowledged answer and, for a Model decision, the original
/// target eligible for the existing resume claim.
pub fn NativeLocalCheckpointSelection::project_configured_answer(
  self : Self,
  reply : @host.ClientConfiguredCheckpointReply,
) -> Result[(String, NativeLocalCheckpointSelection?), NativeLocalAdoptionIssue] {
  guard reply.client_resolution_wire(self.checkpoint_cid) is Some(wire) else {
    return Err(CustodyLost)
  }
  match reply.model_resume_target() {
    None => Ok((wire, None))
    Some((id, run)) if self.kind == @checkpoint.ModelInvocation &&
      id == self.checkpoint_id &&
      run == self.run_definition_cid => Ok((wire, Some(self)))
    Some(_) => Err(CustodyLost)
  }
}

///|
/// Borrow the existing captured checkpoint Read for either answer kind.
pub fn[T, Issue] NativeLocalStoreOperation::with_original_checkpoint_read(
  self : Self,
  perform : (@sqlite.NativeStoreRead) -> Result[T, Issue],
  map_open_issue : (NativeLocalStoreOperationIssue) -> Issue,
  map_return_issue : (NativeLocalStoreOperationIssue) -> Issue,
) -> Result[T, Issue] {
  self
  .begin_captured_journal_read()
  .map_err(map_open_issue)
  .bind(read => {
    let result = perform(read.read_access())
    let returned = self.finish_captured_journal_read().map_err(map_return_issue)
    result.bind(value => returned.map(_ => value))
  })
}
