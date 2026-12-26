///|
priv enum KintoneInstalledMutationMapping {
  Update(RecordUpdateMapping)
  Delete(RecordDeleteMapping)
  Upsert(RecordKeyUpsertMapping)
}

///|
pub struct KintoneInstalledMutationOriginal {
  priv profile : KintoneSourceReadProfile
  priv original : RecordDeclaration
  priv mapping : KintoneInstalledMutationMapping
  priv origin : String
  priv guest_space : String?
  priv form_resource : String
  priv selection : @installed_effect.InstalledEffectMappingSelection
}

///|
fn kintone_installed_write_fields(cursor : @decode.Cursor) -> Array[String]? {
  kintone_source_read_fields(cursor).filter(fields => {
    !fields.is_empty() && fields.all(field => field.length() <= 512)
  })
}

///|
/// Rebuild the Mapping from the adopted Source's exact Form, then select the
/// same ref and contract CID as the checked Environment. The Host lends only
/// files admitted for this Source and the Site of the selected Effect.
pub fn admit_kintone_installed_mutation_original(
  effect : @decode.Cursor,
  source_path : String,
  adoption : @local.InstalledHttpSourceAdoption,
  form_resource : String,
  kind : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
) -> Result[
  KintoneInstalledMutationOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  read_kintone_installed_mutation_original(
    effect,
    source_path,
    adoption,
    form_resource,
    expected_kind=Some(kind),
    expected_selection=Some(selection),
  )
}

///|
fn read_kintone_installed_mutation_original(
  effect : @decode.Cursor,
  source_path : String,
  adoption : @local.InstalledHttpSourceAdoption,
  form_resource : String,
  expected_kind~ : String? = None,
  expected_selection~ : @installed_effect.InstalledEffectMappingSelection? = None,
) -> Result[
  KintoneInstalledMutationOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let profile = match kintone_source_read_profile(adoption.profile) {
    Ok(profile) => profile
    Err(Limits) => return Err(ConfigurationCapacity)
    Err(_) => return Err(InvalidConfiguration)
  }
  let text = @decode.nonempty_text_field
  guard @decode.closed_object(effect, [
      "version", "connectorId", "sourceProfilePath", "writes",
    ])
    is Ok(fields) &&
    text(fields, "version") == Some("actql-installed-kintone-effect/0.1") &&
    text(fields, "connectorId") == Some(profile.connector_id) &&
    source_path.has_prefix("/") &&
    text(fields, "sourceProfilePath") == Some(source_path) &&
    @decode.lookup(fields, "writes") is Some(writes) &&
    @decode.array_length(writes) == Some(1) &&
    @decode.element_at(writes, 0) is Some(write) &&
    !form_resource.is_empty() &&
    form_resource != profile.resource else {
    return Err(InvalidConfiguration)
  }
  let kind = @decode.lookup_original_field(write, "kind")
    .map(field => @decode.text(field).to_option().unwrap_or(""))
    .unwrap_or("update")
  guard expected_kind is None || expected_kind == Some(kind) else {
    return Err(InvalidConfiguration)
  }
  let member_fields = match kind {
    "update" => ["resource", "fields"]
    "delete" => ["resource", "kind"]
    "upsert" => ["resource", "kind", "key", "fields"]
    _ => return Err(InvalidConfiguration)
  }
  guard @decode.closed_object(write, member_fields) is Ok(write) &&
    text(write, "resource") == Some(profile.resource) &&
    (kind == "update" || text(write, "kind") == Some(kind)) else {
    return Err(InvalidConfiguration)
  }
  let fields = if kind == "delete" {
    []
  } else {
    guard @decode.lookup(write, "fields").bind(kintone_installed_write_fields)
      is Some(fields) &&
      fields.length() <= profile.form.max_fields else {
      return Err(InvalidConfiguration)
    }
    fields
  }
  let key = if kind == "upsert" {
    guard text(write, "key") is Some(key) &&
      key.length() <= 512 &&
      !fields.contains(key) else {
      return Err(InvalidConfiguration)
    }
    Some(key)
  } else {
    None
  }
  let guest_space = match adoption.site_fields.get("guestSpaceId") {
    None => None
    Some(value) => {
      guard @decode.text(value) is Ok(guest) &&
        kintone_positive_identifier(guest) else {
        return Err(InvalidConfiguration)
      }
      Some(guest)
    }
  }
  let original = match
    kintone_source_declaration(adoption, profile, adoption.origin) {
    Ok(original) => original
    Err(Limits) => return Err(ConfigurationCapacity)
    Err(_) => return Err(InvalidConfiguration)
  }
  let limits = profile.declaration
  let input_units = fields.fold(
    init=(profile.resource.length() + profile.connector_id.length()).to_int64(),
    (total, field) => total + 2L * field.length().to_int64() + 6L,
  )
  let capacity = match key {
    Some(key) =>
      record_key_upsert_mapping_construction_capacity(
        original,
        key,
        fields.length(),
        input_units,
        limits,
      )
    None if kind == "delete" =>
      record_delete_mapping_construction_capacity(original, input_units, limits)
    None =>
      record_update_mapping_construction_capacity(
        original,
        fields.length(),
        input_units,
        limits,
      )
  }
  guard capacity is Some(capacity) &&
    (adoption.fund)(capacity.retained_bytes, capacity.execution_bytes) else {
    return Err(ConfigurationCapacity)
  }
  let sources = fields.map(field => @rows.RowMappingSource::{
    target: field,
    field,
    null_behavior: "reject",
  })
  let mapping : KintoneInstalledMutationMapping = match key {
    Some(key) => {
      guard prepare_record_key_upsert_mapping(
          original,
          profile.resource,
          key,
          sources,
          limits,
        )
        is Ok(mapping) else {
        return Err(InvalidConfiguration)
      }
      Upsert(mapping)
    }
    None if kind == "delete" => {
      guard prepare_record_delete_mapping(original, profile.resource, limits)
        is Ok(mapping) else {
        return Err(InvalidConfiguration)
      }
      Delete(mapping)
    }
    None => {
      guard prepare_record_update_mapping(
          original,
          profile.resource,
          sources,
          limits,
        )
        is Ok(mapping) else {
        return Err(InvalidConfiguration)
      }
      Update(mapping)
    }
  }
  let declared = match mapping {
    Delete(mapping) => record_delete_mapping(mapping)
    Update(mapping) => record_update_mapping(mapping)
    Upsert(mapping) => record_key_upsert_mapping(mapping)
  }
  let selection : @installed_effect.InstalledEffectMappingSelection = {
    resource: profile.resource,
    mapping_ref: declared.mapping_ref,
    mapping_cid: declared.mapping_cid,
  }
  if expected_selection is Some(expected) &&
    (
      expected.resource != selection.resource ||
      expected.mapping_ref != selection.mapping_ref ||
      expected.mapping_cid != selection.mapping_cid
    ) {
    return Err(InvalidConfiguration)
  }
  Ok({
    profile,
    original,
    mapping,
    origin: adoption.origin,
    guest_space,
    form_resource,
    selection,
  })
}
