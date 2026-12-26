///|
pub fn kintone_effect_source_reference(
  cursor : @decode.Cursor,
) -> Result[
  @installed_effect.InstalledLinkedEffectSourceReference,
  @installed_effect.InstalledLinkedEffectConfigurationIssue,
] {
  let text = @decode.nonempty_text_field
  guard @decode.closed_object(cursor, [
      "version", "connectorId", "sourceProfilePath", "writes",
    ])
    is Ok(fields) &&
    text(fields, "version") == Some("actql-installed-kintone-effect/0.1") &&
    text(fields, "connectorId") is Some(connector_id) &&
    text(fields, "sourceProfilePath") is Some(source_path) &&
    source_path.has_prefix("/") &&
    @decode.lookup(fields, "writes").bind(@decode.array_length) == Some(1) else {
    return Err(InvalidConfiguration)
  }
  Ok({ connector_id, source_path, })
}

///|
pub fn kintone_effect_site_reference(
  selected : @installed_effect.InstalledLinkedEffectSourceReference,
  source : @decode.Cursor,
) -> Result[
  @installed_effect.InstalledLinkedEffectSiteReference,
  @installed_effect.InstalledLinkedEffectConfigurationIssue,
] {
  let text = @decode.nonempty_text_field
  guard @decode.open_object(source) is Ok(fields) &&
    text(fields, "version") == Some("actql-installed-kintone-source/0.1") &&
    text(fields, "connectorId") == Some(selected.connector_id) &&
    text(fields, "appId") is Some(scope) &&
    kintone_positive_identifier(scope) &&
    text(fields, "siteProfilePath") is Some(site_path) &&
    site_path.has_prefix("/") &&
    text(fields, "metadataPath") is Some(metadata_path) &&
    metadata_path.has_prefix("/") &&
    text(fields, "resource") is Some(resource) &&
    @decode.lookup(fields, "metadataResources") is Some(resources) &&
    @decode.closed_object(resources, ["kintone:form:read"]) is Ok(resources) &&
    text(resources, "kintone:form:read") is Some(form) &&
    form != resource else {
    return Err(InvalidConfiguration)
  }
  Ok({ scope, site_path, metadata_path, read_resources: (form, resource), })
}

///|
pub fn kintone_effect_check_publication(
  selected : @installed_effect.InstalledLinkedEffectSourceReference,
  site : @installed_effect.InstalledLinkedEffectSiteReference,
  origin : String,
  metadata : @decode.Cursor,
) -> Result[Unit, @installed_effect.InstalledLinkedEffectConfigurationIssue] {
  guard kintone_original_form_body(
      metadata,
      selected.connector_id,
      site.scope,
      origin,
    )
    is Some(_) else {
    return Err(InvalidConfiguration)
  }
  Ok(())
}

///|
pub fn declare_kintone_installed_mutation(
  effect : @decode.Cursor,
  path : String,
  adoption : @local.InstalledHttpSourceAdoption,
  form_resource : String,
  visible : (String) -> Bool,
) -> Result[
  (@rows.RowDeclaration, Array[String])?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  read_kintone_installed_mutation_original(
    effect, path, adoption, form_resource,
  ).map(original => {
    guard visible(original.profile.resource) else { return None }
    let mapping = match original.mapping {
      Delete(mapping) => record_delete_mapping(mapping)
      Update(mapping) => record_update_mapping(mapping)
      Upsert(mapping) => record_key_upsert_mapping(mapping)
    }
    Some((record_declaration(original.original), [mapping.body]))
  })
}

///|
pub fn admit_kintone_installed_mutation_codec(
  effect : @decode.Cursor,
  path : String,
  adoption : @local.InstalledHttpSourceAdoption,
  form_resource : String,
  kind : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  admit_kintone_installed_mutation_original(
    effect, path, adoption, form_resource, kind, selection,
  ).bind(KintoneInstalledMutationOriginal::mutation_codec)
}
