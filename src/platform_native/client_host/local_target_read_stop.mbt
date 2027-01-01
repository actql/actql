///|
/// A returned owner can report its physical outcome. A recovery observer
/// can only record the uncertainty of the same expired, entered generation.
priv enum NativeTargetReadStopOwner {
  ReturnedTargetRead(NativeLocalTargetReadClaim)
  ExpiredTargetRead(String, @checkpoint.ResumeIntentView)
}

///|
priv struct NativeResumedTargetReadStart {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  definition_cid : String
  revision : Int64
  owner : NativeTargetReadStopOwner
}

///|
fn NativeClientWorkFirstStart::effect_work_start(
  self : Self,
) -> NativeValuesWorkStart? {
  match self.origin {
    FirstPhysicalStart(_, _) | ObservedModelTerminal =>
      Some(FirstValuesStart(self))
    ModelEffectContinuation(_) => None
    TargetReadContinuation({ source_handoff: SourceHandoffRecorded, .. }) =>
      Some(FirstValuesStart(self))
    TargetReadContinuation(claim) =>
      Some(
        ResumedTargetReadValuesStart({
          journal: self.journal,
          request: self.request,
          definition_cid: self.definition_cid,
          revision: self.observed_revision,
          owner: ReturnedTargetRead(claim),
        }),
      )
  }
}

///|
fn NativeClientRunRecord::expired_entered_target(
  self : Self,
  checkpoint_cid : String,
  now : String,
) -> @checkpoint.ResumeIntentView? {
  guard !self.cancellation_requested() &&
    self.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
    checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    @host.client_effect_run_checkpoint(checkpoint.artifact) &&
    checkpoint.state.status == @publication.Resuming &&
    !checkpoint.settlement_only &&
    checkpoint.resume_intent is Some(intent) &&
    intent.state == @checkpoint.ResumeClaimed &&
    checkpoint.source_read_entered_generation == Some(intent.generation) &&
    @values.timestamp_epoch_milliseconds(now) is Some(ms) &&
    ms >= intent.lease_expires_ms else {
    return None
  }
  Some(intent)
}

///|
fn NativeResumedTargetReadStart::stopped_checkpoint(
  self : Self,
  journal : NativeClientRunJournal,
  run : NativeClientRunRecord,
  at : String,
  execution_unknown : Bool,
) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue] {
  guard physical_equal(self.journal, journal) &&
    run.request == self.request &&
    run.revision == self.revision &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.effect_material_originals is Some(_) &&
    @publication.publication_contract_identity(run.definition) ==
    self.definition_cid &&
    run.checkpoint is Some(checkpoint) &&
    @host.client_effect_run_checkpoint(checkpoint.artifact) &&
    checkpoint.verified_wire is Some(_) &&
    checkpoint.resume_intent_id is Some(_) &&
    checkpoint.resolution_cid is Some(_) else {
    return Err(CustodyLost)
  }
  match self.owner {
    ReturnedTargetRead(claim) => {
      guard physical_equal(claim.lease.journal, journal) &&
        claim.replaced_wait is None &&
        claim.owns_wait(run) else {
        return Err(Checkpoint(StaleRevision))
      }
    }
    ExpiredTargetRead(cid, intent) => {
      guard execution_unknown &&
        run.expired_entered_target(cid, at) == Some(intent) else {
        return Err(Checkpoint(StaleRevision))
      }
    }
  }
  guard checkpoint.stopped_target_read(at, execution_unknown) is Some(stopped) else {
    return Err(CustodyLost)
  }
  Ok(stopped)
}
