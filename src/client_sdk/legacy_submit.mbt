///|
pub(all) enum LegacySubmitBoundary {
  BeforePreparation(String?)
  BeforeAdmission(Bool, Bool)
  AfterAdmission(Bool)
}

///|
pub(all) enum LegacySubmitIssue {
  UnavailableProfile
  MissingPreparation
  InvalidAdmission
}

///|
/// Decide only the legacy submit checks. The transport retains authority,
/// the original preparation, and the order of its physical calls.
pub fn check_legacy_submit_boundary(
  boundary : LegacySubmitBoundary,
) -> LegacySubmitIssue? {
  match boundary {
    BeforePreparation(Some("debug")) => Some(UnavailableProfile)
    BeforeAdmission(true, false) => Some(MissingPreparation)
    AfterAdmission(false) => Some(InvalidAdmission)
    _ => None
  }
}

///|
pub fn LegacySubmitIssue::code(self : Self) -> String {
  match self {
    UnavailableProfile => "ClientProgramUnsupported"
    MissingPreparation => "InvalidClientHostPreparation"
    InvalidAdmission => "InvalidClientHostAdmission"
  }
}
