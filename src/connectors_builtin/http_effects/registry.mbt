///|
let installed_create_targets : Map[
  String,
  @connector.InstalledHttpEffectTargetAdmitter,
] = Map([("github", @github.admit_installed_comment_target)])

///|
pub fn installed_create_target(
  registration : String,
) -> @connector.InstalledHttpEffectTargetAdmitter? {
  installed_create_targets.get(registration)
}
