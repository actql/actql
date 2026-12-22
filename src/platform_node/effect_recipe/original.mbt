///|
#derive(Eq, Hash)
pub(all) enum EffectCredentialPhase {
  CaptureDescribe
  ApplyDescribe
  ResumeDescribe
  CaptureTarget
  ApplyTarget
  ResumeTarget
  CaptureCheck
  ApplyCheck
  ResumeCheck
  WriteCheck
  Write
  ApplyConfirm
  ResumeConfirm
}

///|
pub fn effect_credential_phase(name : String) -> EffectCredentialPhase? {
  match name {
    "capture-describe" => Some(CaptureDescribe)
    "apply-describe" => Some(ApplyDescribe)
    "resume-describe" => Some(ResumeDescribe)
    "capture-target" => Some(CaptureTarget)
    "apply-target" => Some(ApplyTarget)
    "resume-target" => Some(ResumeTarget)
    "capture-check" => Some(CaptureCheck)
    "apply-check" => Some(ApplyCheck)
    "resume-check" => Some(ResumeCheck)
    "write-check" => Some(WriteCheck)
    "write" => Some(Write)
    "apply-confirm" => Some(ApplyConfirm)
    "resume-confirm" => Some(ResumeConfirm)
    _ => None
  }
}

///|
fn EffectCredentialPhase::is_describe(self : Self) -> Bool {
  match self {
    CaptureDescribe | ApplyDescribe | ResumeDescribe => true
    _ => false
  }
}

///|
fn EffectCredentialPhase::is_target(self : Self) -> Bool {
  match self {
    CaptureTarget | ApplyTarget | ResumeTarget => true
    _ => false
  }
}

///|
priv struct AdmittedEffectCredential {
  phase : EffectCredentialPhase
  slot : String?
  operation : String
  has_response_extent : Bool
  projection : JsEffectRecipeValue
}

///|
pub struct AdmittedEffectRecipe {
  priv credentials : Array[AdmittedEffectCredential]
  priv catalog_constructors : (String, String, String)?
}

///|
extern "js" fn admitted_effect_recipe_result(
  projection : JsEffectRecipeValue,
  original : AdmittedEffectRecipe,
) -> JsEffectRecipeValue = "(projection, original) => [projection, original]"

///|
fn AdmittedEffectRecipe::find_credential(
  self : Self,
  phase : EffectCredentialPhase,
  slot : String?,
) -> AdmittedEffectCredential? {
  for occurrence in self.credentials {
    if occurrence.phase == phase && occurrence.slot == slot {
      return Some(occurrence)
    }
  }
  None
}

///|
/// Return the admitted occurrence with its original extent callback.
pub fn AdmittedEffectRecipe::credential(
  self : Self,
  phase : EffectCredentialPhase,
  slot : String?,
) -> JsEffectRecipeValue? {
  self.find_credential(phase, slot).map(occurrence => occurrence.projection)
}

///|
fn AdmittedEffectRecipe::matches_catalog_reads(
  self : Self,
  capture : EffectCredentialPhase,
  resume_phase : EffectCredentialPhase,
  operation : String?,
  slot : String?,
) -> Bool {
  match operation {
    None =>
      self.find_credential(capture, None) is None &&
      self.find_credential(resume_phase, None) is None
    Some(operation) =>
      self.find_credential(capture, slot) is Some(capture) &&
      capture.operation == operation &&
      capture.has_response_extent &&
      self.find_credential(resume_phase, slot) is Some(resumed) &&
      resumed.operation == operation &&
      resumed.has_response_extent
  }
}

///|
/// Admission already separates member and row phases and requires distinct
/// occurrences for each constructor and credential. Compare only the catalog's
/// operation identities and the funded response extents on those occurrences.
pub fn AdmittedEffectRecipe::matches_registered_catalog(
  self : Self,
  write : String,
  describe : String?,
  target : String?,
  target_slot : String?,
) -> Bool {
  guard describe != target &&
    describe != Some(write) &&
    target != Some(write) &&
    self.catalog_constructors is Some((capture, recovery, request)) &&
    capture == write &&
    recovery == write &&
    request == write &&
    self.find_credential(Write, None) is Some(occurrence) &&
    occurrence.operation == write else {
    return false
  }
  self.matches_catalog_reads(CaptureDescribe, ResumeDescribe, describe, None) &&
  self.matches_catalog_reads(CaptureTarget, ResumeTarget, target, target_slot)
}
