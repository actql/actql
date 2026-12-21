///|
pub(all) enum NativeRemoteJournalIssue {
  UnsupportedTarget
  Closed
  CleanupPending
  Physical(@sqlite.NativeSqliteIssue)
  TransactionFenced
  TransactionCommit(@sqlite.NativeSqliteJournalCommitFailure)
  TransactionStop(
    NativeRemoteJournalIssue?,
    @sqlite.NativeSqliteTransactionStopFailure,
  )
  Protocol(@remote.DispatchIssue)
  StaleSiteBinding
  MissingDispatch
  StateCollision
  InitializationCleanupPending(
    NativeRemoteJournalIssue?,
    NativeRemoteJournalIssue,
    CoordinatorInitializationCleanup,
  )
}

///|
/// The outcome of an exclusive start claim for one dispatch attempt. Only
/// `Won` and `AlreadyMine` let the claimant begin execution; any other side
/// must not execute and reconciles the durable record instead.
#derive(Eq, Debug)
pub(all) enum NativeRemoteStartClaim {
  /// This claimant just recorded the start.
  Won
  /// This claimant's start was already durable, for example after a lost
  /// reply. The record may need to be read again.
  AlreadyMine
  /// Another claimant (or a start without a claim, as the empty name)
  /// began this attempt.
  LostTo(String)
  /// Cancellation won the same Accepted state first.
  Cancelled
}

///|
#warnings("-struct_never_constructed")
struct RecoveredCoordinatorDispatch {
  key : String
  record : @remote.CoordinatorDispatchIntentRecord
  evidence : @remote.RemoteExecutionEvidence?
  subject : @remote.RemoteManagedOutputSubject?
  measurement : @remote.RemoteManagedOutputMeasurement?
  source_observation : @remote.RemoteSourceObservation?
}

///|
/// One exact durable Site record and its typed managed-output observation.
/// The three optional values are either all present or all absent.
///
#warnings("-struct_never_constructed")
struct RecoveredSiteDispatch {
  record : @remote.DispatchRecord
  evidence : @remote.RemoteExecutionEvidence?
  subject : @remote.RemoteManagedOutputSubject?
  measurement : @remote.RemoteManagedOutputMeasurement?
  source_observation : @remote.RemoteSourceObservation?
  file_custody : NativeOutputFileCustody?
}

///|
pub fn recovered_site_dispatch_source_observation(
  recovered : RecoveredSiteDispatch,
) -> @remote.RemoteSourceObservation? {
  recovered.source_observation
}

///|
pub fn recovered_site_dispatch_record(
  recovered : RecoveredSiteDispatch,
) -> @remote.DispatchRecord {
  recovered.record
}

///|
pub fn recovered_site_dispatch_evidence(
  recovered : RecoveredSiteDispatch,
) -> @remote.RemoteExecutionEvidence? {
  recovered.evidence
}

///|
pub fn recovered_site_dispatch_subject(
  recovered : RecoveredSiteDispatch,
) -> @remote.RemoteManagedOutputSubject? {
  recovered.subject
}

///|
pub fn recovered_site_dispatch_measurement(
  recovered : RecoveredSiteDispatch,
) -> @remote.RemoteManagedOutputMeasurement? {
  recovered.measurement
}

///|
pub fn recovered_coordinator_dispatch_key(
  recovered : RecoveredCoordinatorDispatch,
) -> String {
  recovered.key
}

///|
pub fn recovered_coordinator_dispatch_record(
  recovered : RecoveredCoordinatorDispatch,
) -> @remote.CoordinatorDispatchIntentRecord {
  recovered.record
}

///|
pub fn recovered_coordinator_dispatch_evidence(
  recovered : RecoveredCoordinatorDispatch,
) -> @remote.RemoteExecutionEvidence? {
  recovered.evidence
}

///|
pub fn recovered_coordinator_dispatch_subject(
  recovered : RecoveredCoordinatorDispatch,
) -> @remote.RemoteManagedOutputSubject? {
  recovered.subject
}

///|
pub fn recovered_coordinator_dispatch_measurement(
  recovered : RecoveredCoordinatorDispatch,
) -> @remote.RemoteManagedOutputMeasurement? {
  recovered.measurement
}

///|
pub fn recovered_coordinator_dispatch_source_observation(
  recovered : RecoveredCoordinatorDispatch,
) -> @remote.RemoteSourceObservation? {
  recovered.source_observation
}

///|
/// Persist the complete original Site response. The completion and any
/// accompanying acquisition observation share the same Coordinator revision.
pub fn CoordinatorJournal::commit_response(
  self : Self,
  record : @remote.CoordinatorDispatchIntentRecord,
  response : @remote.RemoteDispatchResponse,
) -> Result[Unit, NativeRemoteJournalIssue] {
  @remote.prepare_coordinator_response_observation(record, response)
  .map_err(issue => Protocol(issue))
  .bind(transition => {
    self.commit_transition(
      transition,
      evidence=@remote.remote_dispatch_response_evidence(response),
      subject=@remote.remote_dispatch_response_subject(response),
      measurement=@remote.remote_dispatch_response_measurement(response),
      source_observation=@remote.remote_dispatch_response_source_observation(
        response,
      ),
    )
  })
}

///|
pub fn recovered_site_dispatch_file_custody(
  recovered : RecoveredSiteDispatch,
) -> NativeOutputFileCustody? {
  recovered.file_custody
}

///|
/// The existing Site binding and SQLite Owner remain authoritative. Failure
/// after physical entry retains the same rejected or initialized Database.
pub(all) enum NativeRemoteJournalOpenError {
  RefusedBeforeAcquisition(NativeRemoteJournalIssue)
  CleanupRequired(NativeRemoteJournalOpenFailure)
}
