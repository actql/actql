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
  write_fields : Array[String]
  admits_writes : (@decode.Cursor) -> Bool
  supports_kind : ((@decode.Cursor, String) -> Bool)?
  declaration : (
    @installed_effect.InstalledHttpEffectPublishedOriginalInput,
    (String) -> Bool,
  ) -> Result[
    @installed_effect.InstalledHttpEffectPublishedDeclaration,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  delivery : (
    @installed_effect.InstalledHttpEffectPublishedOriginalInput,
    @environment.WireEnvironment,
    String,
    @installed_effect.InstalledEffectMappingSelection,
    @installed_effect.InstalledEffectMutationDeliveryLimits,
  ) -> Result[
    @installed_effect.InstalledEffectMutationCodec,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ]
  credential_command : ((@installed_effect.InstalledHttpEffectPublishedSite) -> @local.InstalledHttpSourceCommandCredential?)?
  preparation_observation : String?
  admit_target : ((@installed_effect.InstalledHttpEffectPublishedTargetInput) -> Result[
    @installed_effect.InstalledHttpEffectMissingTarget?,
    @installed_effect.InstalledHttpEffectDeclarationIssue,
  ])?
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
pub fn[T] InstalledLinkedMutationOriginal::adapt(
  self : Self,
  published~ : (InstalledLinkedPublicationMutation) -> T,
  source~ : (InstalledLinkedSourceMutation) -> T,
) -> T {
  match self {
    Publication(registered) => published(registered)
    Source(registered) => source(registered)
  }
}

///|
pub struct InstalledLinkedPublicationMutation {
  mapping : (@decode.Cursor, @decode.Cursor, @decode.Cursor, String, String) -> @installed_effect.InstalledLinkedEffectMapping?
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
pub enum InstalledHttpEffectRegistration {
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
  handler : InstalledHttpEffectRegistration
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
/// Generation verifies identical profile bindings across operations. This
/// projection is for restoration only. Dispatch uses the checked Mapping.
pub fn installed_http_effect_profile_handler(
  registration : String,
) -> InstalledHttpEffectRegistration? {
  guard installed_http_effect_operations.get(registration) is Some(operations) &&
    operations is [first, ..] else {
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
  if kind == "command" {
    return select_installed_http_effect_operation(registration, kind, target)
  }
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
pub let installed_http_effect_saved_row_wire_kind : String = "standard_row_write"

///|
fn InstalledHttpEffectOperation::matches_saved_row_wire(
  self : Self,
  mapping_kind : String,
  wire_kind : String,
) -> Bool {
  self.mapping_kind == mapping_kind &&
  wire_kind == installed_http_effect_saved_row_wire_kind &&
  self.handler is Create(_)
}

///|
/// Determine whether the registered operations use this row format before
/// opening the recovery envelope. Other recovery formats have their own reader.
pub fn installed_http_effect_accepts_saved_row_wire(
  mapping_kind : String,
  wire_kind : String,
) -> Bool {
  for _, operations in installed_http_effect_operations {
    if operations.any(operation => {
        operation.matches_saved_row_wire(mapping_kind, wire_kind)
      }) {
      return true
    }
  }
  false
}

///|
/// Check the registration named by the envelope. The checked Mapping and
/// original binding still have to match before the recovered row can be used.
pub fn installed_http_effect_owns_saved_row_wire(
  registration : String,
  mapping_kind : String,
  wire_kind : String,
) -> Bool {
  installed_http_effect_operations
  .get(registration)
  .map_or(false, operations => {
    operations.any(operation => {
      operation.matches_saved_row_wire(mapping_kind, wire_kind)
    })
  })
}

///|
fn installed_create_registration(
  registration : String,
) -> InstalledCreateRegistration? {
  match installed_http_effect_profile_handler(registration) {
    Some(Create(create)) => Some(create)
    _ => None
  }
}

///|
fn installed_published_effect_mutation(
  registration : String,
) -> InstalledPublishedMutationRegistration? {
  match installed_http_effect_profile_handler(registration) {
    Some(PublishedMutation(mutation)) => Some(mutation)
    _ => None
  }
}

///|
/// Adapt a registration to the Host's custody ports. The operation selector
/// still comes from the exact checked Mapping or Command.
pub fn[T] InstalledHttpEffectRegistration::adapt(
  self : Self,
  static_rows~ : (InstalledCreateRegistration) -> T,
  saved_body~ : (InstalledSavedMutationRegistration) -> T,
  published_rows~ : (InstalledPublishedMutationRegistration) -> T,
  linked_input~ : (InstalledLinkedMutationRegistration) -> T,
) -> T {
  match self {
    Create(registration) => static_rows(registration)
    SavedMutation(registration) => saved_body(registration)
    PublishedMutation(registration) => published_rows(registration)
    LinkedMutation(registration) => linked_input(registration)
  }
}

///|
pub enum InstalledHttpEffectProfileOriginal {
  ProfileDocuments
  PublishedProfile(InstalledHttpEffectPublishedProfile)
  LinkedProfile
}

///|
pub fn InstalledHttpEffectRegistration::select_profile_original(
  self : Self,
  cursor : @decode.Cursor,
) -> InstalledHttpEffectProfileOriginal? {
  match self {
    Create(_) | SavedMutation(_) => Some(ProfileDocuments)
    PublishedMutation(handler) =>
      handler.admit_profile(cursor).map(profile => PublishedProfile(profile))
    LinkedMutation(_) => Some(LinkedProfile)
  }
}

///|
pub fn InstalledHttpEffectRegistration::has_linked_input(self : Self) -> Bool {
  self is LinkedMutation(_)
}

///|
pub fn InstalledHttpEffectRegistration::restores_source_catalog(
  self : Self,
) -> Bool {
  self is PublishedMutation(_)
}

///|
pub fn InstalledHttpEffectRegistration::publication_fields(
  self : Self,
) -> Array[String] {
  match self {
    PublishedMutation(handler) => handler.write_fields
    _ => ["writes"]
  }
}

///|
pub fn installed_effect_preparation_observation(
  registration : String,
) -> String? {
  installed_published_effect_mutation(registration).bind(handler => {
    handler.preparation_observation
  })
}
