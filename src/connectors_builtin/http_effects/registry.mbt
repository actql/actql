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
let installed_create_registrations : Map[String, InstalledCreateRegistration] = Map([
    (
      "github",
      {
        originals: @github.admit_installed_comment_originals,
        target: @github.admit_installed_comment_target,
        admit: @github.admit_installed_comment_create,
        declaration: @github.installed_comment_declaration,
      },
    ),
  ],
)

///|
pub fn installed_create_registration(
  registration : String,
) -> InstalledCreateRegistration? {
  installed_create_registrations.get(registration)
}
