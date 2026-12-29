///|
fn saved_effect_application_journal_refusal(
  issue : NativeClientRunJournalIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match issue {
    Checkpoint(StaleRevision) => Some(EffectResumeClaimStale)
    CapacityExceeded | Physical(CapacityExceeded) =>
      Some(EffectApplicationJournalCapacity)
    CustodyLost => Some(EffectApplicationJournalCustodyLost)
    ChangedIntent => Some(EffectApplicationJournalChangedIntent)
    _ => None
  }
}

///|
fn saved_effect_application_read_refusal(
  issue : @arena.InstalledArenaLocalHostResourcesIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match issue {
    Read(Read(Resource(ExecutionLimit))) =>
      Some(EffectApplicationReadExecutionLimit)
    Read(Read(Resource(RetentionLimit))) =>
      Some(EffectApplicationReadRetentionLimit)
    _ => None
  }
}

///|
fn saved_effect_application_original_refusal(
  issue : NativeLocalAdoptionIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match issue {
    OriginalResources(issue) => saved_effect_application_read_refusal(issue)
    Journal(issue) => saved_effect_application_journal_refusal(issue)
    Physical(CapacityExceeded)
    | PublicationBootstrap(Database(CapacityExceeded)) =>
      Some(EffectApplicationJournalCapacity)
    _ => None
  }
}

///|
// Lend the original funding error to the existing application projection.
// The callers are constructing registered application work after signing.
fn saved_effect_application_funding_issue(
  issue : NativeLocalAdoptionIssue,
) -> NativeLocalSavedEffectAnswerIssue {
  match saved_effect_application_original_refusal(issue) {
    Some(
      EffectApplicationReadExecutionLimit
      | EffectApplicationReadRetentionLimit
      | EffectApplicationJournalCapacity,
    ) => SavedEffectAnswerResume(HostAttestationOriginal(issue))
    _ => SavedEffectAnswerAdoption(issue)
  }
}

///|
// This is the cause only. The same current claim, independent witness and
// physical return still have to prove that the Run can close as unsent.
fn NativeLocalSavedEffectAnswerIssue::application_capacity_refusal(
  self : Self,
) -> Bool {
  match self.public_application_refusal() {
    Some(
      EffectApplicationJournalCapacity
      | EffectApplicationReadExecutionLimit
      | EffectApplicationReadRetentionLimit
      | EffectApplicationExecutionLimit
      | EffectApplicationRetentionLimit
      | EffectApplicationPublicationCapacity,
    ) => true
    _ =>
      self
      is SavedEffectAnswerApplication(Resource(AttemptLimit | TransferLimit))
  }
}

///|
fn saved_effect_application_ledger_refusal(
  issue : @resources.LedgerIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match issue {
    ExecutionLimit => Some(EffectApplicationExecutionLimit)
    RetentionLimit => Some(EffectApplicationRetentionLimit)
    _ => None
  }
}

///|
fn saved_effect_application_execution_refusal(
  issue : @arena.InstalledArenaRetainedExecutionIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match issue {
    Domain(Accounting(Resource(issue))) | Child(Resource(issue)) =>
      saved_effect_application_ledger_refusal(issue)
    _ => None
  }
}

///|
/// Only application callers already authorized for the same saved Run use
/// these closed reasons. Leave authorization, signing, and ambiguous physical
/// outcomes with their existing public policy. Never inspect provider text.
pub fn NativeLocalSavedEffectAnswerIssue::public_application_refusal(
  self : Self,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match self {
    SavedEffectAnswerResume(HostAttestationJournal(issue))
    | SavedEffectAnswerApplication(Resume(HostAttestationJournal(issue))) =>
      saved_effect_application_journal_refusal(issue)
    SavedEffectAnswerResume(HostAttestationOriginal(issue))
    | SavedEffectAnswerApplication(Resume(HostAttestationOriginal(issue)))
    | SavedEffectAnswerStoreOperation(StoreOperationCapture(issue))
    | SavedEffectAnswerApplication(Journal(StoreOperationCapture(issue))) =>
      saved_effect_application_original_refusal(issue)
    SavedEffectAnswerStoreOperation(StoreOperationResources(issue))
    | SavedEffectAnswerApplication(Journal(StoreOperationResources(issue))) =>
      saved_effect_application_read_refusal(issue)
    SavedEffectAnswerStoreOperation(StoreOperationSqlite(CapacityExceeded))
    | SavedEffectAnswerApplication(
      Journal(StoreOperationSqlite(CapacityExceeded)),
    ) => Some(EffectApplicationJournalCapacity)
    SavedEffectAnswerStoreOperation(StoreOperationExecution(issue))
    | SavedEffectAnswerApplication(Journal(StoreOperationExecution(issue)))
    | SavedEffectAnswerRequestScope(Execution(issue)) =>
      saved_effect_application_execution_refusal(issue)
    SavedEffectAnswerApplication(
      Resource(issue)
      | Entry(Resource(issue) | Domain(Accounting(Resource(issue)))),
    )
    | SavedEffectAnswerEntry(
      EffectEntry(Resource(issue) | Domain(Accounting(Resource(issue)))),
    )
    | SavedEffectAnswerRequestScope(Domain(Accounting(Resource(issue)))) =>
      saved_effect_application_ledger_refusal(issue)
    SavedEffectAnswerPublication(Construction)
    | SavedEffectAnswerApplication(Publication(Construction)) =>
      Some(EffectApplicationPublicationConstructionUnavailable)
    SavedEffectAnswerPublication(Journal(CapacityExceeded))
    | SavedEffectAnswerApplication(Publication(Journal(CapacityExceeded))) =>
      Some(EffectApplicationPublicationCapacity)
    _ => None
  }
}
