///|
/// Physical custody within the original Client journal. The common
/// Checkpoint Owner supplies closure, transition and resume-intent identities.
/// This record is neither a provider-send permit nor a cleanup receipt.
type NativeClientCheckpointRecord = @host.ClientCheckpointJournalRecord

///|
pub(all) enum NativeClientCheckpointIssue {
  InvalidMaterial
  StaleRevision
  ConflictingResolution
  Expired
  NeedsOriginalContinuation
  CurrentEffectWriteDenied
  State(@checkpoint.RunStateWireIssue)
  Signature(@effect_resolution.NativeResidentEffectResolutionIssue)
  Resume(@checkpoint.ResumeIssue)
  Ledger(@effect.EffectLedgerIssue)
  EffectBinding(@host.ClientEffectCheckpointBindingIssue)
}

///|
fn native_checkpoint_limits() -> @checkpoint.WireLimits {
  { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, }
}

///|
fn checkpoint_cursor(wire : String) -> @decode.Cursor? {
  @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 262144,
    max_nodes: 4096,
    max_depth: 64,
  })
  .to_option()
  .bind(source => {
    @decode.admit(source, {
      max_nodes: 4096,
      max_depth: 64,
      max_string_bytes: 262144,
      max_total_string_bytes: 262144,
    }).to_option()
  })
}

///|
fn checkpoint_record_body(
  record : NativeClientCheckpointRecord,
) -> Result[String, NativeClientCheckpointIssue] {
  @host.client_checkpoint_journal_row_body(record).map_err(_ => InvalidMaterial)
}

///|
fn read_checkpoint_record(
  wire : String,
  definition : @publication.PublicationContract,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
  cancelled_review~ : (() -> Bool)? = None,
) -> Result[NativeClientCheckpointRecord, NativeClientCheckpointIssue] {
  @host.decode_client_checkpoint_journal_row(
    wire,
    definition,
    native_client_effect_ledger_limits(),
    expired_review_marker~,
    cancelled_review~,
  ).map_err(_ => InvalidMaterial)
}

///|
pub fn native_client_run_checkpoint_state(
  record : NativeClientRunRecord,
) -> @checkpoint.RunStateView? {
  record.checkpoint.map(value => value.state)
}

///|
/// Persist the already-confirmed original Checkpoint and waiting projection
/// with the Run revision. Its retained continuation remains owned by Store;
/// no continuation is reconstructed from a current configuration or row index.
pub fn NativeClientRunJournal::wait_checkpoint(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  persisted : @checkpoint.PersistedCheckpoint,
  expected_revision : Int64,
  binding : @checkpoint.ResumeBinding,
  unknown_effects : Array[String],
  updated_at : String,
  current : () -> Bool,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  self.wait_original_checkpoint(
    request,
    persisted,
    expected_revision,
    binding,
    unknown_effects,
    updated_at,
    current,
    definition => {
      if @host.check_client_compiled_run_definition(compiled, definition)
        is Err(_) {
        return Err(Checkpoint(InvalidMaterial))
      }
      Ok(@host.client_compiled_run_result_names(compiled))
    },
    operations=standalone_journal_access(self.database),
    source_update=None,
  )
}

///|
/// The actual checked Effect Run supplies its original unit and Result
/// inventory. The shared Checkpoint Owner admits its sealed review; the same
/// Client transaction commits waiting and independent custody. This is not a
/// Preview persistence proof, approval, reconstructed continuation or send.
pub fn NativeClientRunJournal::wait_effect_checkpoint(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  persisted : @checkpoint.PersistedCheckpoint,
  expected_revision : Int64,
  binding : @checkpoint.ResumeBinding,
  unknown_effects : Array[String],
  updated_at : String,
  current : () -> Bool,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  self.wait_effect_checkpoint_with_operations(
    request,
    allowed,
    persisted,
    expected_revision,
    binding,
    unknown_effects,
    updated_at,
    current,
    operations=standalone_journal_access(self.database),
    source_update=None,
  )
}

///|
// Same checked Owner and transition; optional original I/O changes no law.
fn NativeClientRunJournal::wait_effect_checkpoint_with_operations(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  persisted : @checkpoint.PersistedCheckpoint,
  expected_revision : Int64,
  binding : @checkpoint.ResumeBinding,
  unknown_effects : Array[String],
  updated_at : String,
  current : () -> Bool,
  operations~ : NativeClientJournalOperationAccess,
  target~ : @host.ClientEffectReadWaiting? = None,
  stage_review~ : (() -> Result[Unit, NativeClientRunJournalIssue])? = None,
  source_update~ : @host.ClientSourceReviewProgressUpdate?,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  self.wait_original_checkpoint(
    request,
    persisted,
    expected_revision,
    binding,
    unknown_effects,
    updated_at,
    current,
    definition => {
      let prepared = @host.client_effect_compilation_owner(allowed.compilation)
      let identity = @host.prepared_client_effect_identity(prepared)
      if @host.client_request_program_cid(request) !=
        identity.program_definition_cid ||
        @host.client_request_parameters_cid(request) !=
        identity.parameter_values_cid {
        return Err(Checkpoint(InvalidMaterial))
      }
      if target is Some(waiting) {
        guard waiting.matches_run(
            request,
            allowed,
            definition,
            persisted.artifact,
            binding,
          ) &&
          stage_review is Some(_) else {
          return Err(Checkpoint(InvalidMaterial))
        }
      } else {
        match
          @host.admit_client_effect_review_checkpoint_binding(
            allowed,
            definition,
            persisted.artifact.wire,
            native_checkpoint_limits(),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Checkpoint(EffectBinding(issue)))
        }
      }
      let stages = @syntax.stages(
        @host.prepared_client_effect_computation_source(prepared),
      )
      if unknown_effects.any(name => {
          !stages.any(stage => @syntax.effect_names(stage).contains(name))
        }) {
        return Err(Checkpoint(InvalidMaterial))
      }
      let results : Array[String] = []
      for index in 0..<@host.prepared_client_effect_result_count(prepared) {
        guard @host.prepared_client_effect_result_name(prepared, index)
          is Some(name) else {
          return Err(Checkpoint(InvalidMaterial))
        }
        results.push(name)
      }
      Ok(results)
    },
    operations~,
    stage_review~,
    source_update~,
    target~,
  )
}

///|
/// Family-specific checked owners validate the exact retained definition and
/// supply their declared Results inside this single original transaction.
fn NativeClientRunJournal::wait_original_checkpoint(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  persisted : @checkpoint.PersistedCheckpoint,
  expected_revision : Int64,
  binding : @checkpoint.ResumeBinding,
  unknown_effects : Array[String],
  updated_at : String,
  current : () -> Bool,
  validate_owner : (@publication.PublicationContract) -> Result[
    Array[String],
    NativeClientRunJournalIssue,
  ],
  operations~ : NativeClientJournalOperationAccess,
  target~ : @host.ClientEffectReadWaiting? = None,
  stage_review~ : (() -> Result[Unit, NativeClientRunJournalIssue])? = None,
  source_update~ : @host.ClientSourceReviewProgressUpdate?,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if unknown_effects.length() > 128 ||
    unknown_effects.any(value => value.length() > 65536) {
    return Err(Checkpoint(InvalidMaterial))
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      let record = match self.retained(request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if record.revision != expected_revision {
        return Err(Checkpoint(StaleRevision))
      }
      let artifact = persisted.artifact
      let declared_results = match validate_owner(record.definition) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.run_definition_run_id(record.definition) is Ok(run_id) &&
        artifact.checkpoint.run_id() == Some(run_id) &&
        artifact.checkpoint.run_definition_cid() ==
        Some(@publication.publication_contract_identity(record.definition)) &&
        record.physical_start_claimed &&
        !record.cancellation_requested() else {
        return Err(Checkpoint(InvalidMaterial))
      }
      if record.checkpoint is Some(_) {
        return Err(Checkpoint(NeedsOriginalContinuation))
      }
      let checkpoint = match
        @host.prepare_client_waiting_checkpoint_record(
          record.definition,
          persisted,
          declared_results,
          unknown_effects,
          binding,
          updated_at,
          native_checkpoint_limits(),
          target~,
        ) {
        Ok((value, _)) => value
        Err(Expired) => return Err(Checkpoint(Expired))
        Err(State(issue)) => return Err(Checkpoint(State(issue)))
        Err(InvalidMaterial) => return Err(Checkpoint(InvalidMaterial))
      }
      if stage_review is Some(stage) && stage() is Err(issue) {
        return Err(issue)
      }
      let source_progress = match source_update {
        None => record.source_progress
        Some(update) => {
          guard target is Some(waiting) &&
            waiting.review.source_continuation() is Some(continuation) &&
            continuation.matches_body_update(update) &&
            record.source_progress is Some(original) &&
            update.matches_before(original) else {
            return Err(CustodyLost)
          }
          Some(update.wire)
        }
      }
      let next = { ..record, checkpoint: Some(checkpoint), source_progress, }
      if target is None {
        match
          insert_client_journal_value(
            self.database,
            "client_effect_custody",
            @host.client_request_scope_cid(request),
            effect_ledger_custody_body(next).unwrap(),
            operations,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      self.save_with_operations(next, operations~)
    },
    reads~,
  )
}

///|
/// Verify installed Native Host signatures and current reviewer authority,
/// then commit closure, Run projection and the common resume identity in one
/// original journal transaction. Returning Resuming is not permission to send.
pub fn NativeClientRunJournal::resolve_effect_checkpoint(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  crypto : @crypto.Library,
  verified_wire : String,
  authentication : @checkpoint.HostAuthentication,
  reviewers : Array[@checkpoint.ReviewerAuthority],
  keys : Array[@effect_resolution.NativeEffectHostAuthority],
  current : () -> Bool,
  now : () -> String,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  self.resolve_effect_checkpoint_with_operations(
    request,
    crypto,
    verified_wire,
    authentication,
    reviewers,
    keys,
    current,
    now,
    standalone_journal_access(self.database),
  )
}

///|
// The same original operation, with its existing bounded SQL/constructor
// routes. None preserves the unchanged public legacy codec profile.
fn NativeClientRunJournal::resolve_effect_checkpoint_with_operations(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  crypto : @crypto.Library,
  verified_wire : String,
  authentication : @checkpoint.HostAuthentication,
  reviewers : Array[@checkpoint.ReviewerAuthority],
  keys : Array[@effect_resolution.NativeEffectHostAuthority],
  current : () -> Bool,
  now : () -> String,
  operations : NativeClientJournalOperationAccess,
  preflight_scope~ : String? = None,
  retire_expired~ : ((
    NativeClientRunRecord,
    NativeClientCheckpointRecord,
    String,
  ) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue])? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, operations.reads.database) {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)
  let before = match self.lookup_with_reads(request, true, reads~) {
    Ok(Retained(value)) => value
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard before.checkpoint is Some(original) else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let verified = match
    @effect_resolution.admit_native_effect_resolution(
      crypto,
      original.artifact,
      verified_wire,
      authentication,
      reviewers,
      keys,
      current,
      native_checkpoint_limits(),
      preflight_scope~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Checkpoint(Signature(issue)))
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  self
  .transaction_with_reads(
    () => {
      let record = match self.retained(request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if record.revision != before.revision {
        return Err(Checkpoint(StaleRevision))
      }
      guard record.checkpoint is Some(checkpoint) else {
        return Err(Checkpoint(InvalidMaterial))
      }
      let updated_at = now()
      match
        checkpoint.prepare_verified_answer(
          verified,
          updated_at,
          native_checkpoint_limits(),
          check_commit_deadline=true,
          cancellation_requested=record.cancellation_requested(),
        ) {
        Ok(RetainCheckpointAnswer) => Ok(Some(record))
        Ok(WriteCheckpointAnswer(next)) =>
          self
          .save_with_operations(
            { ..record, checkpoint: Some(next), },
            operations~,
          )
          .map(value => Some(value))
        Err(ConflictingCheckpointAnswer) =>
          Err(Checkpoint(ConflictingResolution))
        Err(ExpiredCheckpointAnswer) =>
          match retire_expired {
            Some(retire) =>
              retire(record, checkpoint, updated_at).map(_ => None)
            None => Err(Checkpoint(Expired))
          }
        Err(CancelledCheckpointApproval) =>
          Err(Checkpoint(NeedsOriginalContinuation))
        Err(InvalidCheckpointAnswerTransition) =>
          Err(Checkpoint(InvalidMaterial))
        Err(CheckpointAnswerState(issue)) => Err(Checkpoint(State(issue)))
      }
    },
    reads~,
  )
  .bind(record => {
    match record {
      Some(value) => Ok(value)
      None => Err(Checkpoint(Expired))
    }
  })
}
