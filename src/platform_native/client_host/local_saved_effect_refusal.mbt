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
priv enum NativeLocalEffectCapacityBoundary {
  Read(@arena.InstalledArenaOriginalReadIssue)
  Entry(@arena.InstalledArenaNonModelWorkEntryIssue)
}

///|
// Before physical placement and during logical reservation, keep the same
// two capacity axes. Losing the original owner or its return proves neither.
fn original_effect_capacity_limit(
  boundary : NativeLocalEffectCapacityBoundary,
) -> @resources.LedgerIssue? {
  match boundary {
    Read(Read(Resource(issue)))
    | Read(Domain(Accounting(Resource(issue))))
    | Entry(Resource(issue))
    | Entry(Domain(Accounting(Resource(issue)))) if native_local_ledger_byte_limit(
        issue,
      ) => Some(issue)
    _ => None
  }
}

///|
fn saved_effect_application_read_refusal(
  issue : @arena.InstalledArenaLocalHostResourcesIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  guard issue is Read(read) else { return None }
  match original_effect_capacity_limit(Read(read)) {
    Some(ExecutionLimit) => Some(EffectApplicationReadExecutionLimit)
    Some(RetentionLimit) => Some(EffectApplicationReadRetentionLimit)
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
/// The Read and Journal refusals shared by approved Model and ReadAccess work.
/// A physical Journal fault keeps its own classification.
pub fn NativeLocalAdoptionIssue::is_approval_capacity_refusal(
  self : Self,
) -> Bool {
  match self {
    OriginalResources(issue) =>
      saved_effect_application_read_refusal(issue) is Some(_)
    Journal(issue) if !(issue is Physical(_)) =>
      saved_effect_application_journal_refusal(issue)
      is Some(EffectApplicationJournalCapacity)
    _ => false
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
  match self.saved_application_refusal() {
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
pub fn native_local_ledger_byte_limit(issue : @resources.LedgerIssue) -> Bool {
  saved_effect_application_ledger_refusal(issue) is Some(_)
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
fn saved_effect_application_store_refusal(
  issue : NativeLocalStoreOperationIssue,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match issue {
    StoreOperationCapture(original) =>
      saved_effect_application_original_refusal(original)
    StoreOperationResources(original) =>
      saved_effect_application_read_refusal(original)
    StoreOperationSqlite(CapacityExceeded) =>
      Some(EffectApplicationJournalCapacity)
    StoreOperationExecution(original) =>
      saved_effect_application_execution_refusal(original)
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
    SavedEffectAnswerResume(HostAttestationRow(row))
    | SavedEffectAnswerApplication(Resume(HostAttestationRow(row))) =>
      match row {
        ContentAuthorityRead(issue) | ProjectRead(issue) =>
          saved_effect_application_original_refusal(issue)
        WorkStore(issue) => saved_effect_application_store_refusal(issue)
        _ => None
      }
    _ => self.saved_application_refusal()
  }
}

///|
/// Keep the existing classification used to select the unsent-stop path.
/// A row-stage public reason alone gives no additional dispatch evidence.
fn NativeLocalSavedEffectAnswerIssue::saved_application_refusal(
  self : Self,
) -> @wire_policy.SavedEffectApplicationRefusal? {
  match self {
    SavedEffectAnswerResume(HostAttestationJournal(issue))
    | SavedEffectAnswerApplication(Resume(HostAttestationJournal(issue))) =>
      saved_effect_application_journal_refusal(issue)
    SavedEffectAnswerResume(HostAttestationOriginal(issue))
    | SavedEffectAnswerApplication(Resume(HostAttestationOriginal(issue))) =>
      saved_effect_application_original_refusal(issue)
    SavedEffectAnswerStoreOperation(issue)
    | SavedEffectAnswerApplication(Journal(issue)) =>
      saved_effect_application_store_refusal(issue)
    SavedEffectAnswerRequestScope(Execution(issue)) =>
      saved_effect_application_execution_refusal(issue)
    SavedEffectAnswerApplication(Entry(issue))
    | SavedEffectAnswerEntry(EffectEntry(issue)) =>
      original_effect_capacity_limit(Entry(issue)).bind(
        saved_effect_application_ledger_refusal,
      )
    SavedEffectAnswerApplication(Resource(issue))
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
