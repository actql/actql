///|
pub let sheets_source_profile_version : String = "actql-installed-sheets-source/0.1"

///|
fn sheets_source_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[
  (String, String, Bool?),
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard profile.fields(["connectorId", "publicationPath", "rangeCommand"])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @local.installed_http_source_absolute_path(fields, "publicationPath")
    is Some(path) else {
    return Err(Profile)
  }
  let command = match @decode.field(fields, "rangeCommand") {
    Missing => None
    Present(value) if @decode.boolean(value).to_option() == Some(true) =>
      Some(false)
    Present(value) if @decode.text(value).to_option() == Some("clear") =>
      Some(true)
    _ => return Err(Profile)
  }
  Ok((connector_id, path, command))
}

///|
pub fn sheets_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  sheets_source_profile(profile).map(binding => [binding.1])
}

///|
pub fn admit_sheets_source(
  adoption : @local.InstalledHttpSourceAdoption,
  original : @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let (connector_id, path, clear_choice) = match
    sheets_source_profile(adoption.profile) {
    Ok(profile) => profile
    Err(issue) => return Err(issue)
  }
  guard adoption.profile.dimensions is Some(size) &&
    adoption.files.get(path) is Some(file) else {
    return Err(Profile)
  }
  let limits : @catalog.Limits = {
    max_bytes: size.declaration_bytes,
    max_nodes: size.declaration_nodes,
    max_depth: size.response_depth,
    max_cells: 2147483647,
  }
  guard @catalog.read_sheets_source_publication(
      file.wire,
      adoption.origin,
      connector_id,
      adoption.site_fields,
      limits,
      max_page_rows=Int32::min(size.rows, size.page_size),
    )
    is Some(publication) else {
    return Err(Profile)
  }
  let command = clear_choice is Some(_)
  let catalog : @local.InstalledProjectedHttpCatalog = if clear_choice
    is Some(clear) {
    match
      @local.restore_installed_http_relation_views(
        adoption,
        connector_id,
        "sheets",
        "sheets/0.1",
        publication.views(true),
      ) {
      Ok(AdoptedDeclaration(base)) => {
        guard publication.matches_range_catalog(
          connector_id,
          base.catalog,
          base.contracts,
          clear,
          limits,
        ) else {
          return Err(Profile)
        }
        AdoptedDeclaration(base)
      }
      Ok(_) => return Err(Profile)
      Err(issue) => return Err(issue)
    }
  } else {
    RestoredPrimitive(
      connector_id~,
      registration="sheets",
      revision="sheets/0.1",
      wire=publication.views(false).stringify(),
      original_catalog_cid=publication.catalog_cid,
    )
  }
  let reference = if command {
    guard original.managed_root is Some(root) &&
      @catalog.range_source_account_context(root, original.principal, limits)
      is Ok(context) else {
      return Err(Site)
    }
    guard @catalog.range_reference_construction_bounds(
        @utf8.encode(adoption.origin).length(),
        @utf8.encode(publication.spreadsheet_id).length(),
      )
      is Some(reference_bounds) &&
      @local.installed_source_construction_capacity(
        reference_bounds.reference_nodes.to_int64(),
        reference_bounds.reference_bytes.to_int64(),
        reference_bounds.reference_bytes.to_int64(),
        reference_bounds.identity_nodes.to_int64(),
        2L * reference_bounds.identity_bytes.to_int64(),
        2L * reference_bounds.identity_bytes.to_int64(),
      )
      is Some(reference_budget) &&
      (adoption.fund)(
        reference_budget.retained_bytes,
        reference_budget.execution_bytes,
      ) else {
      return Err(Limits)
    }
    let credential = original.site.credential
    guard @catalog.range_site_binding_cid(
        context,
        publication.range_binding(adoption.origin),
        credential.site_key,
        credential.site_generation,
        credential.namespace_id,
        credential.environment,
        credential.issuer,
        credential.signing_key,
        limits,
      )
      is Ok(binding) &&
      @catalog.range_reference(
        adoption.origin,
        publication.spreadsheet_id,
        publication.range,
        publication.catalog_cid,
        binding,
        limits,
      )
      is Ok(Object(value)) &&
      value.get("identity_cid") is Some(String(identity)) &&
      @catalog.canonical_range_reference(Json::object(value), limits)
      is Ok(wire) else {
      return Err(Site)
    }
    Some(@local.InstalledHttpSourceReference::{
      resource: "range_target",
      column: "target",
      kind: "sheet_range",
      wire,
      identity,
    })
  } else {
    None
  }
  let operation = sheets_grid_read_operation(publication.spreadsheet_id)
  @local.admit_installed_projected_http_source(
    adoption,
    {
      catalog,
      authentication: @http.rest_bearer_auth(),
      operations: [operation],
      quota_refusal: None,
      max_page_size: None,
    },
    (selection, projection) => {
      match selection.target_resource() {
        Some("range_target") if command =>
          sheets_range_target_codec(publication, selection, projection)
        Some("rows") =>
          sheets_grid_read_codec(
            publication.spreadsheet_id,
            publication.range,
            publication.columns,
            projection,
          )
        _ => Err(InvalidResponse)
      }
    },
  ).map(definition => {
    ..@local.installed_http_source_admission(definition),
    published_catalog_cid: publication.catalog_cid,
    resource_operations: if command {
      Map([
        (
          "range_target",
          [sheets_range_target_operation(publication.spreadsheet_id)],
        ),
      ])
    } else {
      Map([])
    },
    reference,
  })
}
