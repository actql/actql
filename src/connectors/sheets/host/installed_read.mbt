///|
pub let sheets_source_profile_version : String = "actql-installed-sheets-source/0.1"

///|
fn sheets_source_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[(String, String, Bool), @local.InstalledHttpSourceInstallationIssue] {
  guard profile.fields(["connectorId", "publicationPath", "rangeCommand"])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @local.installed_http_source_absolute_path(fields, "publicationPath")
    is Some(path) else {
    return Err(Profile)
  }
  let command = match @decode.field(fields, "rangeCommand") {
    Missing => false
    Present(value) if @decode.boolean(value).to_option() == Some(true) ||
      @decode.text(value).to_option() == Some("clear") => true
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
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let (connector_id, path, command) = match
    sheets_source_profile(adoption.profile) {
    Ok(profile) => profile
    Err(issue) => return Err(issue)
  }
  guard adoption.profile.dimensions is Some(size) &&
    adoption.files.get(path) is Some(file) &&
    adoption.origin.strip_prefix("https://") is Some(authority) else {
    return Err(Profile)
  }
  let limits : @catalog.Limits = {
    max_bytes: size.declaration_bytes,
    max_nodes: size.declaration_nodes,
    max_depth: size.response_depth,
    max_cells: 6400,
  }
  guard @catalog.read_sheets_source_publication(
      file.wire,
      adoption.origin,
      connector_id,
      adoption.site_fields,
      limits,
    )
    is Some(publication) else {
    return Err(Profile)
  }
  let catalog : @local.InstalledProjectedHttpCatalog = if command {
    match
      @local.restore_installed_http_companion_relation(
        adoption,
        connector_id,
        "sheets",
        "sheets/0.1",
        publication.views(true),
      ) {
      Ok(catalog) => catalog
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
  let operation = sheets_grid_read_operation(publication.spreadsheet_id)
  @local.admit_installed_projected_http_source(
    adoption,
    {
      catalog,
      authentication: @http.rest_bearer_auth(),
      operations: [operation],
      quota_refusal: None,
      max_page_size: Some(100),
    },
    (selection, projection) => {
      guard selection.target_resource() == Some("rows") else {
        return Err(InvalidResponse)
      }
      sheets_grid_read_codec(
        publication.spreadsheet_id,
        publication.range,
        publication.columns,
        projection,
      )
    },
  ).map(definition => {
    ..@local.installed_http_source_admission(definition),
    connection_subject: Some(
      authority.to_owned() + "/" + publication.spreadsheet_id,
    ),
    companion: if command {
      Some({ catalog_cid: publication.catalog_cid, shared_resources: ["rows"], })
    } else {
      None
    },
  })
}
