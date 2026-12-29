///|
/// These codes describe a refusal of an operation on an already admitted
/// Effect. They carry no claim about the Run's terminal state or permission
/// to retry an application or resend a write.
pub(all) enum SavedEffectApplicationRefusal {
  EffectResumeClaimStale
  EffectApplicationJournalCapacity
  EffectApplicationJournalCustodyLost
  EffectApplicationJournalChangedIntent
  EffectApplicationReadExecutionLimit
  EffectApplicationReadRetentionLimit
  EffectApplicationExecutionLimit
  EffectApplicationRetentionLimit
  EffectApplicationPublicationConstructionUnavailable
  EffectApplicationPublicationCapacity
}

///|
pub fn SavedEffectApplicationRefusal::code(self : Self) -> String {
  match self {
    EffectResumeClaimStale => "ResumeClaimStale"
    EffectApplicationJournalCapacity => "EffectApplicationJournalCapacity"
    EffectApplicationJournalCustodyLost => "EffectApplicationJournalCustodyLost"
    EffectApplicationJournalChangedIntent =>
      "EffectApplicationJournalChangedIntent"
    EffectApplicationReadExecutionLimit => "EffectApplicationReadExecutionLimit"
    EffectApplicationReadRetentionLimit => "EffectApplicationReadRetentionLimit"
    EffectApplicationExecutionLimit => "EffectApplicationExecutionLimit"
    EffectApplicationRetentionLimit => "EffectApplicationRetentionLimit"
    EffectApplicationPublicationConstructionUnavailable =>
      "EffectApplicationPublicationConstructionUnavailable"
    EffectApplicationPublicationCapacity =>
      "EffectApplicationPublicationCapacity"
  }
}

///|
let saved_effect_application_refusals : FixedArray[
  SavedEffectApplicationRefusal,
] = [
  EffectResumeClaimStale,
  EffectApplicationJournalCapacity,
  EffectApplicationJournalCustodyLost,
  EffectApplicationJournalChangedIntent,
  EffectApplicationReadExecutionLimit,
  EffectApplicationReadRetentionLimit,
  EffectApplicationExecutionLimit,
  EffectApplicationRetentionLimit,
  EffectApplicationPublicationConstructionUnavailable,
  EffectApplicationPublicationCapacity,
]

///|
/// Do not admit arbitrary diagnostic text into the public HTTP error family.
pub fn is_saved_effect_application_refusal(code : String) -> Bool {
  saved_effect_application_refusals
  .iter()
  .any(refusal => refusal.code() == code)
}
