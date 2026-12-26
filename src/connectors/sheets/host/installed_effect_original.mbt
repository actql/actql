///|
fn read_installed_sheets_effect_publication(
  wire : String,
  connector_id : String,
  origin : String,
  site_fields : Map[String, @decode.Cursor],
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @catalog.SheetsSourcePublication,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  // The old publication and installed Effect Site use these same file and
  // grid limits, independent of the client's Run limit.
  guard @scalar.admit_utf8_length(wire, 1048576) is Ok(bytes) && bytes > 0 else {
    return Err(InvalidConfiguration)
  }
  let limits : @catalog.Limits = {
    max_bytes: bytes,
    max_nodes: bytes,
    max_depth: 32,
    max_cells: 6400,
  }
  guard sheets_decoded_construction(bytes, bytes, limits.max_depth)
    is Some(parsed) &&
    sheets_constructor_capacity([
      { ..parsed, owned_wire_bytes: bytes.to_int64(), },
    ])
    is Some(capacity) &&
    fund(capacity.retained_bytes, capacity.execution_bytes) else {
    return Err(ConfigurationCapacity)
  }
  guard @catalog.read_sheets_source_publication(
      wire,
      origin,
      connector_id,
      site_fields,
      limits,
      max_page_rows=100,
    )
    is Some(publication) else {
    return Err(InvalidConfiguration)
  }
  Ok(publication)
}

///|
pub struct InstalledSheetsRangeOriginal {
  publication : @catalog.SheetsSourcePublication
  declaration : @rows.RowDeclaration
  command : @installed_effect.InstalledEffectMappingSelection
  binding_cid : String
}

///|
/// Restore the Command and its ResourceRef authority from the selected Site
/// and original Catalog. This uses the same Account context as the Source
/// that supplied the command target.
pub fn restore_installed_sheets_range(
  wire : String,
  connector_id : String,
  origin : String,
  site_fields : Map[String, @decode.Cursor],
  site : @local.InstalledHttpSourceSiteRead,
  clear : Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  InstalledSheetsRangeOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let publication = match
    read_installed_sheets_effect_publication(
      wire, connector_id, origin, site_fields, fund,
    ) {
    Ok(publication) => publication
    Err(issue) => return Err(issue)
  }
  let limits : @catalog.Limits = {
    max_bytes: 2000000,
    max_nodes: 200000,
    max_depth: 32,
    max_cells: 6400,
  }
  guard @rows.project_relation_declaration_input(
      publication.views(true),
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(views) else {
    return Err(InvalidConfiguration)
  }
  let declaration = match
    @rows.restore_funded_relation_row_declaration(
      connector_id,
      "sheets",
      "sheets/0.1",
      views,
      None,
      units => {
        guard @execution.preparation_representation_cost(units) is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(@installed_effect.ConfigurationCapacity)
        }
        Ok(())
      },
      _ => @installed_effect.InvalidConfiguration,
    ) {
    Ok(declaration) => declaration
    Err(issue) => return Err(issue)
  }
  let declared : Json = {
    "catalog": Json(declaration.catalog),
    "contracts": Json::array(declaration.contracts.map(Json::string)),
  }
  guard publication.range_binding(origin) is Object(binding) &&
    sheets_range_declaration_construction_capacity(
      @utf8.encode(publication.columns_wire()).length(),
      publication.columns.length(),
      @utf8.encode(binding["read_grid"].stringify()).length(),
      @utf8.encode(connector_id).length(),
      @utf8.encode(declared.stringify()).length(),
    )
    is Some(quote) &&
    fund(quote.retained_bytes, quote.execution_bytes) else {
    return Err(ConfigurationCapacity)
  }
  guard publication.restore_range_command(
      connector_id,
      declaration.catalog,
      declaration.contracts,
      clear,
      limits,
    )
    is Some((mapping_ref, mapping_cid)) &&
    sheets_range_original_binding(publication, origin, site, limits)
    is Some(binding_cid) else {
    return Err(InvalidConfiguration)
  }
  Ok({
    publication,
    declaration,
    command: { resource: "range_target", mapping_ref, mapping_cid, },
    binding_cid,
  })
}

///|
fn sheets_range_original_binding(
  publication : @catalog.SheetsSourcePublication,
  origin : String,
  site : @local.InstalledHttpSourceSiteRead,
  limits : @catalog.Limits,
) -> String? {
  guard site.site.origin == origin &&
    site.managed_root is Some(root) &&
    @catalog.range_source_account_context(root, site.principal, limits)
    is Ok(context) else {
    return None
  }
  let credential = site.site.credential
  @catalog.range_site_binding_cid(
    context,
    publication.range_binding(origin),
    credential.site_key,
    credential.site_generation,
    credential.namespace_id,
    credential.environment,
    credential.issuer,
    credential.signing_key,
    limits,
  ).to_option()
}
