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
    @connector.InstalledLinkedEffectSourceReference,
    @connector.InstalledLinkedEffectConfigurationIssue,
  ]
  site_reference : (
    @connector.InstalledLinkedEffectSourceReference,
    @decode.Cursor,
    Bytes,
  ) -> Result[
    @connector.InstalledLinkedEffectSiteReference,
    @connector.InstalledLinkedEffectConfigurationIssue,
  ]
  original_site : (
    @connector.InstalledLinkedEffectSourceReference,
    @connector.InstalledLinkedEffectSiteReference,
    @decode.Cursor,
    @decode.Cursor,
  ) -> Result[
    @connector.InstalledLinkedEffectSite,
    @connector.InstalledLinkedEffectConfigurationIssue,
  ]
  mapping : (@decode.Cursor, @decode.Cursor, @decode.Cursor, String, String) -> @connector.InstalledLinkedEffectMapping?
  mapping_path : (@connector.InstalledLinkedEffectMapping) -> String
  recovery_kind : String
  recovery_rows : (@decode.Cursor, String, String, Int32) -> @decode.Cursor?
  bind_row : (
    @connector.InstalledLinkedEffectMapping,
    @decode.Cursor,
    @connector.InstalledLinkedEffectApprovedRow,
  ) -> @connector.InstalledLinkedEffectBoundRow?
  transports : (
    String,
    String,
    String,
    @http.CredentialRequestHeaders?,
    @http.CredentialResponseHeaderNames?,
  ) -> Bool
}

///|
priv enum InstalledHttpEffectRegistration {
  Create(InstalledCreateRegistration)
  SavedMutation(@connector.InstalledHttpEffectSavedOriginalAdmitter)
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
      catalog_connection: @salesforce.installed_effect_catalog_connection,
      project_catalog: @salesforce.project_installed_effect_catalog,
    }),
  ),
  (
    "hubspot",
    LinkedMutation({
      select_source: @hubspot.installed_update_source_reference,
      site_reference: @hubspot.read_installed_update_site_reference,
      original_site: @hubspot.read_installed_update_site,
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

///|
pub fn installed_linked_effect_mutation(
  registration : String,
) -> InstalledLinkedMutationRegistration? {
  match installed_http_effect_registrations.get(registration) {
    Some(LinkedMutation(mutation)) => Some(mutation)
    _ => None
  }
}
