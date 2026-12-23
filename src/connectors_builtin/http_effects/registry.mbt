///|
pub struct InstalledCreateRegistration {
  originals : @connector.InstalledHttpEffectOriginalsAdmitter
  target : @connector.InstalledHttpEffectTargetAdmitter
  admit : @connector.InstalledHttpEffectCreateAdmitter
  declaration : (
    @decode.Cursor,
    @decode.Cursor,
    @decode.Cursor,
    Bytes,
    (String, String) -> Bool,
    (Int64, Int64) -> Bool,
  ) -> Result[
    (@rows.RowDeclaration, Array[@rows.RowMapping])?,
    @connector.InstalledHttpEffectDeclarationIssue,
  ]
}

///|
priv enum InstalledHttpEffectRegistration {
  Create(InstalledCreateRegistration)
  SavedMutation(@connector.InstalledHttpEffectSavedOriginalAdmitter)
}

///|
let installed_http_effect_registrations : Map[
  String,
  InstalledHttpEffectRegistration,
] = Map([
  (
    "github",
    Create({
      originals: @github.admit_installed_comment_originals,
      target: @github.admit_installed_comment_target,
      admit: @github.admit_installed_comment_create,
      declaration: @github.installed_comment_declaration,
    }),
  ),
  ("gcs", SavedMutation(@gcs.admit_installed_gcs_saved_effect)),
])

///|
pub fn installed_create_registration(
  registration : String,
) -> InstalledCreateRegistration? {
  match installed_http_effect_registrations.get(registration) {
    Some(Create(create)) => Some(create)
    _ => None
  }
}

///|
pub fn installed_saved_effect_original(
  registration : String,
) -> @connector.InstalledHttpEffectSavedOriginalAdmitter? {
  match installed_http_effect_registrations.get(registration) {
    Some(SavedMutation(admit)) => Some(admit)
    _ => None
  }
}
