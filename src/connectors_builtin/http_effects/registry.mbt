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
  publish_mappings : (@decode.Cursor, @rows.RowDeclaration) -> Result[
    Array[@rows.RowMapping],
    @rows.RowMappingIssue,
  ]
}

///|
pub struct InstalledPublishedMutationRegistration {
  source_profile : String
  admits_writes : (@decode.Cursor) -> Bool
  declaration : (
    @installed_effect.InstalledHttpEffectPublishedOriginalInput,
    (String) -> Bool,
  ) -> Result[
    (@rows.RowDeclaration, Array[String])?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  delivery : (
    @installed_effect.InstalledHttpEffectPublishedOriginalInput,
    @environment.WireEnvironment,
    String,
    @installed_effect.InstalledEffectMappingSelection,
    Int32,
  ) -> Result[
    @installed_effect.InstalledEffectMutationCodec,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  credential_command : (@installed_effect.InstalledHttpEffectPublishedSite) -> @local.InstalledHttpSourceCommandCredential?
  prior_recovery_kind : String
  recover_requests : (
    @installed_effect.InstalledHttpEffectPublishedOriginalInput,
    @environment.WireEnvironment,
    @installed_effect.InstalledHttpEffectPublishedRecoveryInput,
  ) -> Result[
    Map[String, String],
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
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
  original : InstalledLinkedMutationOriginal
}

///|
pub(all) enum InstalledLinkedMutationOriginal {
  Publication(InstalledLinkedPublicationMutation)
  Source(InstalledLinkedSourceMutation)
}

///|
pub struct InstalledLinkedPublicationMutation {
  mapping : (@decode.Cursor, @decode.Cursor, @decode.Cursor, String, String) -> @installed_effect.InstalledLinkedEffectMapping?
  mapping_path : (@installed_effect.InstalledLinkedEffectMapping) -> String
  recovery_kind : String
  recovery_rows : (@decode.Cursor, String, String, Int32) -> @decode.Cursor?
  bind_row : (
    @installed_effect.InstalledLinkedEffectMapping,
    @decode.Cursor,
    @installed_effect.InstalledEffectApprovedRow,
  ) -> @installed_effect.InstalledEffectBoundRow?
  transports : (
    String,
    String,
    String,
    @http.CredentialRequestHeaders?,
    @http.CredentialResponseHeaderNames?,
  ) -> Bool
  declaration : (
    @decode.Cursor,
    @decode.Cursor,
    @decode.Cursor,
    String,
    (String) -> Bool,
    (Int64, Int64) -> Bool,
  ) -> Result[
    (@rows.RowDeclaration, Array[String])?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  delivery : (
    @decode.Cursor,
    @decode.Cursor,
    @decode.Cursor,
    String,
    @installed_effect.InstalledEffectMappingSelection,
    Int32,
    (Int64, Int64) -> Bool,
  ) -> Result[
    @installed_effect.InstalledEffectMutationCodec,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
}

///|
pub struct InstalledLinkedSourceMutation {
  authentication : () -> @http.RestAuth
  declaration : (
    @decode.Cursor,
    String,
    @local.InstalledHttpSourceAdoption,
    String,
    (String) -> Bool,
  ) -> Result[
    (@rows.RowDeclaration, Array[String])?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  delivery : (
    @decode.Cursor,
    String,
    @local.InstalledHttpSourceAdoption,
    String,
    String,
    @installed_effect.InstalledEffectMappingSelection,
  ) -> Result[
    @installed_effect.InstalledEffectMutationCodec,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
}

///|
pub struct InstalledSavedMutationRegistration {
  source_profile : String
  profile_fields : Array[String]
  admit : @installed_effect.InstalledHttpEffectSavedOriginalAdmitter
  declaration : (
    @decode.ObjectView,
    Bytes,
    (String) -> Bool,
    (Int64, Int64) -> Bool,
  ) -> Result[
    @environment.WireEnvironment?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  delivery : (
    @decode.ObjectView,
    Bytes,
    String,
    String,
    @installed_effect.InstalledEffectMappingSelection,
    (Int64, Int64) -> Bool,
  ) -> Result[
    @installed_effect.InstalledEffectMutationCodec,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
}

///|
pub(all) enum InstalledHttpEffectRegistration {
  Create(InstalledCreateRegistration)
  SavedMutation(InstalledSavedMutationRegistration)
  PublishedMutation(InstalledPublishedMutationRegistration)
  LinkedMutation(InstalledLinkedMutationRegistration)
}

///|
priv struct InstalledHttpEffectOperation {
  name : String
  mapping_kind : String
  resource : String?
  implementation : String
  handler : InstalledHttpEffectRegistration
}

///|
pub fn installed_http_effect_operation(
  registration : String,
  operation : String,
) -> InstalledHttpEffectRegistration? {
  installed_http_effect_operations
  .get(registration)
  .bind(operations => {
    operations
    .iter()
    .find_first(candidate => candidate.name == operation)
    .map(candidate => candidate.handler)
  })
}

///|
/// Match the admitted Mapping's kind and resource against the operation table.
pub fn select_installed_http_effect_operation(
  registration : String,
  mapping_kind : String,
  resource : String,
) -> (String, InstalledHttpEffectRegistration)? {
  guard installed_http_effect_operations.get(registration) is Some(operations) else {
    return None
  }
  let mut selected = None
  for candidate in operations {
    if candidate.mapping_kind == mapping_kind &&
      (candidate.resource is None || candidate.resource == Some(resource)) {
      guard selected is None else { return None }
      selected = Some((candidate.name, candidate.handler))
    }
  }
  selected
}

///|
/// Profile admission can borrow one shared implementation to restore its
/// originals before the checked Mapping selects an operation.
fn installed_http_effect_profile_handler(
  registration : String,
) -> InstalledHttpEffectRegistration? {
  guard installed_http_effect_operations.get(registration) is Some(operations) &&
    operations is [first, ..] &&
    operations.all(operation => operation.implementation == first.implementation) else {
    return None
  }
  Some(first.handler)
}

///|
pub fn select_installed_http_effect_mapping(
  registration : String,
  kind : String,
  target : String,
) -> (String, InstalledHttpEffectRegistration)? {
  guard target.has_prefix("connector://") &&
    target.rev_find("/") is Some(separator) &&
    separator > "connector://".length() &&
    separator + 1 < target.length() else {
    return None
  }
  let resource = target.unsafe_substring(
    start=separator + 1,
    end=target.length(),
  )
  select_installed_http_effect_operation(registration, kind, resource)
}

///|
pub fn installed_create_registration(
  registration : String,
) -> InstalledCreateRegistration? {
  match installed_http_effect_profile_handler(registration) {
    Some(Create(create)) => Some(create)
    _ => None
  }
}

///|
pub fn installed_saved_effect_original(
  registration : String,
) -> InstalledSavedMutationRegistration? {
  match installed_http_effect_profile_handler(registration) {
    Some(SavedMutation(admit)) => Some(admit)
    _ => None
  }
}

///|
pub fn installed_published_effect_mutation(
  registration : String,
) -> InstalledPublishedMutationRegistration? {
  match installed_http_effect_profile_handler(registration) {
    Some(PublishedMutation(mutation)) => Some(mutation)
    _ => None
  }
}

///|
pub fn installed_linked_effect_mutation(
  registration : String,
) -> InstalledLinkedMutationRegistration? {
  match installed_http_effect_profile_handler(registration) {
    Some(LinkedMutation(mutation)) => Some(mutation)
    _ => None
  }
}
