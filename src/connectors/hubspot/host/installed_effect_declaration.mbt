///|
fn hubspot_effect_declaration_issue(
  issue : @local.InstalledHttpSourceInstallationIssue,
) -> @installed_effect.InstalledHttpEffectDeclarationIssue {
  match issue {
    Limits => ConfigurationCapacity
    _ => InvalidConfiguration
  }
}

///|
fn hubspot_effect_field(value : @decode.Cursor) -> String? {
  @decode.text(value)
  .to_option()
  .filter(value => {
    !value.is_empty() &&
    value.length() <= 256 &&
    value.iter().all(unit => unit >= '\u{0020}' && unit != '\u{007f}')
  })
}

///|
pub fn installed_hubspot_update_declaration(
  effect : @decode.Cursor,
  source : @decode.Cursor,
  metadata : @decode.Cursor,
  origin : String,
  visible : (String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@rows.RowDeclaration, Array[String])?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard @catalog.installed_update_source_reference(effect) is Ok(reference) &&
    @decode.lookup_original_field(effect, "writes") is Some(writes) &&
    @decode.array_length(writes) is Some(count) &&
    count <= 16 else {
    return Err(InvalidConfiguration)
  }
  let profile = match
    read_hubspot_source_profile(
      @local.installed_http_source_profile(source, origin_units=origin.length()),
    ) {
    Ok(profile) => profile
    Err(issue) => return Err(hubspot_effect_declaration_issue(issue))
  }
  guard profile.connector_id == reference.connector_id else {
    return Err(InvalidConfiguration)
  }
  let originals = match load_hubspot_metadata(profile, metadata, origin, fund) {
    Ok(originals) => originals
    Err(issue) => return Err(hubspot_effect_declaration_issue(issue))
  }
  let declaration = match
    hubspot_row_declaration(profile, hubspot_relation_views(originals), fund) {
    Ok(declaration) => declaration
    Err(issue) => return Err(hubspot_effect_declaration_issue(issue))
  }
  let limits : @catalog.MappingLimits = {
    max_properties: profile.metadata_limits.max_properties,
    max_fields: 100,
    max_name_bytes: 256,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 64,
  }
  guard @execution.preparation_array_representation(2L, count.to_int64(), false).bind(
      @execution.preparation_representation_cost,
    )
    is Some(bytes) &&
    fund(bytes, bytes) else {
    return Err(ConfigurationCapacity)
  }
  let bodies = Array(capacity=count)
  let seen = Array(capacity=count)
  for index in 0..<count {
    guard @decode.element_at(writes, index).bind(value => {
        @decode.closed_object(value, ["resource", "fields", "markerProperty"]).to_option()
      })
      is Some(write) &&
      @decode.nonempty_text_field(write, "resource") is Some(resource) &&
      !seen.contains(resource) &&
      originals.iter().find_first(original => original.resource == resource)
      is Some(original) &&
      @decode.lookup(write, "markerProperty").bind(hubspot_effect_field)
      is Some(marker) &&
      marker != "id" &&
      @decode.lookup(write, "fields") is Some(fields) &&
      @decode.array_length(fields) is Some(field_count) &&
      field_count > 0 &&
      field_count < limits.max_fields else {
      return Err(InvalidConfiguration)
    }
    seen.push(resource)
    let mut units = profile.connector_id.length().to_int64() +
      resource.length().to_int64() +
      declaration.manifest_entry_cid.length().to_int64()
    for field in 0..<field_count {
      guard @decode.element_at(fields, field).bind(hubspot_effect_field)
        is Some(name) &&
        name != marker &&
        name != "id" else {
        return Err(InvalidConfiguration)
      }
      units += name.length().to_int64()
    }
    guard @catalog.execution_mapping_construction_capacity(
        field_count, 0, units, limits,
      )
      is Some(capacity) &&
      fund(capacity.retained_bytes, capacity.execution_bytes) else {
      return Err(ConfigurationCapacity)
    }
    let names = Array::makei(field_count, index => {
      @decode.element_at(fields, index).bind(hubspot_effect_field).unwrap()
    })
    match
      @catalog.prepare_execution_mapping(
        original.catalog,
        profile.connector_id,
        declaration.manifest_entry_cid,
        resource,
        Update,
        names,
        [],
        limits,
      ) {
      Ok(mapping) =>
        if visible(resource) {
          bodies.push(@catalog.execution_mapping_body(mapping))
        }
      Err(BudgetExceeded) => return Err(ConfigurationCapacity)
      Err(_) => return Err(InvalidConfiguration)
    }
  }
  Ok(if bodies.is_empty() { None } else { Some((declaration, bodies)) })
}
