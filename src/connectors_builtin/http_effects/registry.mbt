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
pub struct InstalledPublishedMutationRegistration {
  has_profile : (@decode.Cursor) -> Bool
  references : (@decode.Cursor, Bytes) -> (String, String)?
  admit_target : (@connector.InstalledHttpEffectPublishedTargetInput) -> Result[
    @connector.InstalledHttpEffectMissingTarget?,
    @connector.InstalledHttpEffectDeclarationIssue,
  ]
}

///|
priv enum InstalledHttpEffectRegistration {
  Create(InstalledCreateRegistration)
  SavedMutation(@connector.InstalledHttpEffectSavedOriginalAdmitter)
  PublishedMutation(InstalledPublishedMutationRegistration)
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
  (
    "salesforce",
    PublishedMutation({
      has_profile: @salesforce.salesforce_catalog_effect_profile,
      references: @salesforce.salesforce_effect_profile_references,
      admit_target: @salesforce.admit_installed_salesforce_effect_target,
    }),
  ),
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

///|
pub fn installed_published_effect_mutation(
  registration : String,
) -> InstalledPublishedMutationRegistration? {
  match installed_http_effect_registrations.get(registration) {
    Some(PublishedMutation(mutation)) => Some(mutation)
    _ => None
  }
}
