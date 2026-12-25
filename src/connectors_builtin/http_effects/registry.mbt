///|
pub struct InstalledCreateRegistration {
  site_version : String
  site_fields : Array[String]
  connection : @local.InstalledHttpSiteConnection
  originals : @installed_effect.InstalledHttpEffectOriginalsAdmitter
  target : @installed_effect.InstalledHttpEffectTargetAdmitter
  admit : @installed_effect.InstalledHttpEffectCreateAdmitter
  declaration : (
    @decode.Cursor,
    @installed_effect.InstalledHttpEffectCreateSite,
    @decode.Cursor,
    (String) -> Bool,
    (Int64, Int64) -> Bool,
  ) -> Result[
    (@rows.RowDeclaration, Array[@rows.RowMapping])?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
}

///|
pub struct InstalledPublishedMutationRegistration {
  source_profile : String
  admits_writes : (@decode.Cursor) -> Bool
  admit_target : (@installed_effect.InstalledHttpEffectPublishedTargetInput) -> Result[
    @installed_effect.InstalledHttpEffectMissingTarget?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  catalog_connection : (@catalog.CatalogObservationBinding) -> String?
  project_catalog : (
    @catalog.CatalogSync,
    @catalog.LocalCatalogObservationBinding,
    String,
    String,
    String,
    String,
    Int32,
  ) -> @catalog.CatalogObservation?
}

///|
pub struct InstalledLinkedMutationRegistration {
  select_source : (@decode.Cursor) -> Result[
    @installed_effect.InstalledLinkedEffectSourceReference,
    @installed_effect.InstalledLinkedEffectConfigurationIssue,
  ]
  site_reference : (
    @installed_effect.InstalledLinkedEffectSourceReference,
    @decode.Cursor,
  ) -> Result[
    @installed_effect.InstalledLinkedEffectSiteReference,
    @installed_effect.InstalledLinkedEffectConfigurationIssue,
  ]
  check_publication : (
    @installed_effect.InstalledLinkedEffectSourceReference,
    @installed_effect.InstalledLinkedEffectSiteReference,
    String,
    @decode.Cursor,
  ) -> Result[Unit, @installed_effect.InstalledLinkedEffectConfigurationIssue]
  mapping : (@decode.Cursor, @decode.Cursor, @decode.Cursor, String, String) -> @installed_effect.InstalledLinkedEffectMapping?
  mapping_path : (@installed_effect.InstalledLinkedEffectMapping) -> String
  recovery_kind : String
  recovery_rows : (@decode.Cursor, String, String, Int32) -> @decode.Cursor?
  bind_row : (
    @installed_effect.InstalledLinkedEffectMapping,
    @decode.Cursor,
    @installed_effect.InstalledLinkedEffectApprovedRow,
  ) -> @installed_effect.InstalledLinkedEffectBoundRow?
  transports : (
    String,
    String,
    String,
    @http.CredentialRequestHeaders?,
    @http.CredentialResponseHeaderNames?,
  ) -> Bool
}

///|
pub struct InstalledSavedMutationRegistration {
  source_profile : String
  profile_fields : Array[String]
  admit : @installed_effect.InstalledHttpEffectSavedOriginalAdmitter
}

///|
priv enum InstalledHttpEffectRegistration {
  Create(InstalledCreateRegistration)
  SavedMutation(InstalledSavedMutationRegistration)
  PublishedMutation(InstalledPublishedMutationRegistration)
  LinkedMutation(InstalledLinkedMutationRegistration)
}

///|
let installed_http_effect_registrations : Map[
  String,
  InstalledHttpEffectRegistration,
] = Map([
  (
    "github",
    Create({
      site_version: @github.installed_site_version,
      site_fields: ["owner", "repo"],
      connection: HttpsAuthorityAndSiteFields(["owner", "repo"]),
      originals: @github.admit_installed_comment_originals,
      target: @github.admit_installed_comment_target,
      admit: @github.admit_installed_comment_create,
      declaration: @github.installed_comment_declaration,
    }),
  ),
  (
    "gcs",
    SavedMutation({
      source_profile: @http_sources.installed_http_source_profile_version("gcs"),
      profile_fields: @gcs.gcs_saved_effect_profile_fields,
      admit: @gcs.admit_installed_gcs_saved_effect,
    }),
  ),
  (
    "salesforce",
    PublishedMutation({
      source_profile: @http_sources.installed_http_source_profile_version(
        "salesforce",
      ),
      admits_writes: @salesforce.salesforce_catalog_effect_writes,
      admit_target: @salesforce.admit_installed_salesforce_effect_target,
      catalog_connection: @salesforce.installed_effect_catalog_connection,
      project_catalog: @salesforce.project_installed_effect_catalog,
    }),
  ),
  (
    "hubspot",
    LinkedMutation({
      select_source: @hubspot.installed_update_source_reference,
      site_reference: @hubspot.read_installed_update_site_reference,
      check_publication: @hubspot.check_installed_update_publication,
      mapping: @hubspot.registered_update_mapping_original,
      mapping_path: @hubspot.registered_update_mapping_path,
      recovery_kind: @hubspot.registered_update_recovery_kind,
      recovery_rows: @hubspot.registered_update_recovery_rows,
      bind_row: @hubspot.bind_registered_update_request,
      transports: @hubspot.registered_update_transport,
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
) -> InstalledSavedMutationRegistration? {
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

///|
pub fn installed_linked_effect_mutation(
  registration : String,
) -> InstalledLinkedMutationRegistration? {
  match installed_http_effect_registrations.get(registration) {
    Some(LinkedMutation(mutation)) => Some(mutation)
    _ => None
  }
}
