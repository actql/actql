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
  resource : String?
  operation : String
  operation_index : Int32
  has_response_extent : Bool
  projection : JsEffectRecipeValue
}

///|
pub struct AdmittedEffectRecipe {
  priv credentials : Array[AdmittedEffectCredential]
  priv catalog_constructors : RegisteredCatalogConstructors?
}

///|
priv struct RegisteredCatalogConstructors {
  capture : String
  recovery : String
  request : String
  finalized : Bool
}

///|
/// Finalized requests own separate construction and finalization extents.
/// Capture and recovery still borrow the same kind of original computation.
fn RegisteredCatalogConstructors::matches_write(
  self : Self,
  write : String,
) -> Bool {
  self.capture == self.recovery &&
  (
    (self.capture == write && self.request == write) ||
    (
      self.finalized &&
      self.capture != self.request &&
      self.capture != write &&
      self.request != write
    )
  )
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
pub struct RegisteredCatalogRead {
  slot : String?
  resource : String?
  operation : String
  checks_target : Bool
  credential : JsEffectRecipeValue
}

///|
pub struct RegisteredCatalogReads {
  members : FixedArray[RegisteredCatalogRead]
  rows : FixedArray[RegisteredCatalogRead]
}

///|
fn AdmittedEffectRecipe::registered_catalog_read_group(
  self : Self,
  capture : EffectCredentialPhase,
  apply : EffectCredentialPhase,
  resume_phase : EffectCredentialPhase,
  write : String,
  target : String?,
  target_slot : String?,
) -> FixedArray[RegisteredCatalogRead]? {
  let entered = self.credentials
    .iter()
    .filter(entry => entry.phase == capture)
    .to_array()
  let applied = self.credentials
    .iter()
    .filter(entry => entry.phase == apply)
    .to_array()
  let resumed = self.credentials
    .iter()
    .filter(entry => entry.phase == resume_phase)
    .to_array()
  guard entered.length() == applied.length() &&
    entered.length() == resumed.length() else {
    return None
  }
  let result = Array(capacity=entered.length())
  let mut targets = 0
  let mut last_entered = -1
  let mut last_applied = -1
  let mut last_resumed = -1
  for index, entry in entered {
    let applying = applied[index]
    let next = resumed[index]
    guard entry.operation != write &&
      entry.operation == applying.operation &&
      entry.operation == next.operation &&
      entry.slot == applying.slot &&
      entry.slot == next.slot &&
      entry.resource == applying.resource &&
      entry.resource == next.resource &&
      entry.has_response_extent &&
      applying.has_response_extent &&
      next.has_response_extent &&
      entry.operation_index > last_entered &&
      applying.operation_index > last_applied &&
      next.operation_index > last_resumed else {
      return None
    }
    last_entered = entry.operation_index
    last_applied = applying.operation_index
    last_resumed = next.operation_index
    let checks_target = resume_phase is ResumeTarget &&
      target == Some(next.operation) &&
      target_slot == next.slot &&
      next.resource is None
    if checks_target {
      targets += 1
    } else if (resume_phase is ResumeTarget || next.slot is Some(_)) &&
      next.resource is None {
      // Auxiliary named reads have their own declared resource.
      return None
    }
    result.push({
      slot: next.slot,
      resource: next.resource,
      operation: next.operation,
      checks_target,
      credential: next.projection,
    })
  }
  guard targets == (if target is Some(_) { 1 } else { 0 }) else { return None }
  Some(FixedArray::from_array(result))
}

///|
/// Lend resumed reads in the capture declaration's order. Each phase
/// must own the same OAuth operation and resource on distinct funded slots.
pub fn AdmittedEffectRecipe::registered_catalog_reads(
  self : Self,
  write : String,
  describe : String?,
  target : String?,
  target_slot : String?,
) -> RegisteredCatalogReads? {
  guard target != Some(write) &&
    self.catalog_constructors is Some(constructors) &&
    constructors.matches_write(write) &&
    self.find_credential(Write, None) is Some(occurrence) &&
    occurrence.operation == write else {
    return None
  }
  guard self.registered_catalog_read_group(
      CaptureDescribe,
      ApplyDescribe,
      ResumeDescribe,
      write,
      None,
      None,
    )
    is Some(members) &&
    self.registered_catalog_read_group(
      CaptureTarget,
      ApplyTarget,
      ResumeTarget,
      write,
      target,
      target_slot,
    )
    is Some(rows) &&
    (target is Some(_) || rows.is_empty()) &&
    members
    .iter()
    .find_first(read => read.resource is None)
    .map(read => read.operation) ==
    describe &&
    members.iter().all(read => Some(read.operation) != target) else {
    return None
  }
  Some({ members, rows, })
}
