///|
pub fn admits_installed_sheets_effect(writes : @decode.Cursor) -> Bool {
  sheets_range_profile_choice(writes) is Some(_) ||
  admits_installed_sheets_append(writes)
}

///|
/// Classify the alternative already admitted by the Profile reader.
pub fn installed_sheets_effect_supports_kind(
  writes : @decode.Cursor,
  kind : String,
) -> Bool {
  let original_kind = if @decode.array_length(writes) is Some(_) {
    "create"
  } else {
    "command"
  }
  kind == original_kind
}

///|
fn read_published_sheets_range(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  clear : Bool,
) -> Result[
  (
    @catalog.SheetsSourcePublication,
    @local.RowDeclaration,
    @installed_effect.InstalledEffectMappingSelection,
  ),
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  sheets_effect_publication_wire(input)
  .bind(wire => {
    read_installed_sheets_effect_publication(
      wire,
      input.connector_id,
      input.site.origin,
      input.site.fields,
      input.fund,
    )
  })
  .bind(publication => {
    sheets_range_effect_declaration(
      publication,
      input.connector_id,
      input.site.origin,
      clear,
      sheets_range_original_limits(),
      input.fund,
    ).bind(original => {
      guard original.0.catalog_cid == publication.catalog_cid else {
        return Err(InvalidConfiguration)
      }
      Ok((publication, original.0, original.1))
    })
  })
}

///|
pub fn installed_sheets_effect_declaration(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  visible : (String) -> Bool,
) -> Result[
  @installed_effect.InstalledHttpEffectPublishedDeclaration,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard sheets_range_profile_choice(input.writes) is Some(clear) else {
    return read_published_sheets_append(input).map(original => {
      let mapping = original.mapping
      @installed_effect.installed_http_effect_published_declaration(
        original.declaration,
        if visible(mapping.resource) {
          Some([mapping.body])
        } else {
          None
        },
      )
    })
  }
  read_published_sheets_range(input, clear).map(original => {
    @installed_effect.installed_http_effect_published_declaration(
      original.1,
      if visible(original.2.resource) {
        Some([])
      } else {
        None
      },
    )
  })
}

///|
pub fn installed_sheets_effect_delivery(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  environment : @environment.WireEnvironment,
  kind : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  delivery : @installed_effect.InstalledEffectMutationDeliveryLimits,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard kind == "command" else {
    return installed_sheets_append_delivery(
      input,
      environment,
      kind,
      selection,
      delivery.max_saved_response_bytes,
    )
  }
  guard sheets_range_profile_choice(input.writes) is Some(clear) &&
    input.project_scope is Some(scope) else {
    return Err(InvalidConfiguration)
  }
  read_published_sheets_range(input, clear).bind(original => {
    let (publication, _, command) = original
    guard selection.resource == "sheet_range" &&
      selection.mapping_ref == command.mapping_ref &&
      selection.mapping_cid == command.mapping_cid &&
      sheets_range_binding_cid(
        publication,
        input.site.origin,
        scope.managed_root,
        input.site.principal,
        input.site.site_key,
        input.site.site_generation,
        input.site.namespace_id,
        input.site.environment,
        scope.issuer,
        scope.signing_key,
        sheets_range_original_limits(),
      )
      is Some(binding_cid) else {
      return Err(InvalidConfiguration)
    }
    installed_sheets_range_codec(
      publication,
      input.site.origin,
      input.connector_id,
      command,
      binding_cid,
      clear,
      delivery.max_saved_response_bytes,
      input.fund,
    )
  })
}
