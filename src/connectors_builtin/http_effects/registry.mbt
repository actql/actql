///|
priv struct InstalledCreateRegistration {
  target : @connector.InstalledHttpEffectTargetAdmitter
  saved : @connector.InstalledHttpEffectSavedCreateAdmitter
}

///|
let installed_create_targets : Map[String, InstalledCreateRegistration] = Map([
  (
    "github",
    {
      target: @github.admit_installed_comment_target,
      saved: @github.admit_installed_saved_comment_create,
    },
  ),
])

///|
pub fn installed_create_target(
  registration : String,
) -> @connector.InstalledHttpEffectTargetAdmitter? {
  installed_create_targets.get(registration).map(value => value.target)
}

///|
pub fn installed_saved_create(
  registration : String,
) -> @connector.InstalledHttpEffectSavedCreateAdmitter? {
  installed_create_targets.get(registration).map(value => value.saved)
}
