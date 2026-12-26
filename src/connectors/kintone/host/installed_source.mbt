///|
fn kintone_original_form_body(
  cursor : @decode.Cursor,
  connector_id : String,
  app_id : String,
  origin : String,
) -> String? {
  let text = @decode.nonempty_text_field
  guard @decode.closed_object(cursor, [
      "version", "connectorId", "appId", "apiOrigin", "formBody",
    ])
    is Ok(metadata) &&
    text(metadata, "version") == Some("actql-kintone-record-metadata/0.1") &&
    text(metadata, "connectorId") == Some(connector_id) &&
    text(metadata, "appId") == Some(app_id) &&
    text(metadata, "apiOrigin") == Some(origin) else {
    return None
  }
  @decode.required(metadata, "formBody").bind(@decode.text).to_option()
}

///|
fn kintone_source_declaration(
  adoption : @local.InstalledHttpSourceAdoption,
  profile : KintoneSourceReadProfile,
  origin : String,
) -> Result[RecordDeclaration, @local.InstalledHttpSourceInstallationIssue] {
  guard adoption.files.get(profile.metadata_path) is Some(file) &&
    kintone_original_form_body(
      file.cursor,
      profile.connector_id,
      profile.app_id,
      origin,
    )
    is Some(encoded) else {
    return Err(Profile)
  }
  let body = match
    adoption.decode_base64_body(encoded, profile.form.max_bytes, (bytes, units) => {
      let field_units = profile.fields.fold(init=0L, (total, field) => {
        total + field.length().to_int64()
      })
      guard field_units <= 2147483647L else { return None }
      record_read_declaration_construction_capacity(
        bytes,
        units,
        profile.fields.length(),
        field_units.to_int(),
        profile.app_id.length(),
        profile.resource.length(),
        profile.connector_id.length(),
        "kintone/0.1".length(),
        profile.form,
        profile.values,
        profile.declaration,
      )
    }) {
    Ok(body) => body
    Err(InvalidEncoding) => return Err(Profile)
    Err(BodyLimit | Capacity) => return Err(Limits)
  }
  guard @catalog.project_form_fields(body, profile.app_id, profile.form)
    is Ok(form) else {
    return Err(Profile)
  }
  declare_records(
    form,
    None,
    profile.fields,
    profile.connector_id,
    "kintone/0.1",
    profile.resource,
    profile.values,
    profile.declaration,
  ).map_err(_ => @local.InstalledHttpSourceInstallationIssue::Profile)
}

///|
pub fn kintone_rest_authentication() -> @io.RestAuth {
  @io.rest_auth("x-cybozu-api-token", "").unwrap()
}

///|
fn kintone_source_operation(
  target : KintoneHttpTarget,
  metadata : @local.InstalledHttpSourceMetadataAuthorization,
) -> @local.InstalledHttpSourceOperation {
  {
    name: target.operation,
    route: FixedPath(target.path, ExactPath),
    verb: JsonPost,
    metadata,
    request_headers: target.method_override
    .map(value => [("x-http-method-override", value)])
    .unwrap_or([]),
    response_headers: [],
  }
}

///|
pub fn admit_kintone_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = match kintone_source_read_profile(adoption.profile) {
    Ok(profile) => profile
    Err(issue) => return Err(issue)
  }
  let guest = match adoption.site_fields.get("guestSpaceId") {
    None => None
    Some(original) => {
      guard @decode.text(original) is Ok(id) && kintone_positive_identifier(id) else {
        return Err(Site)
      }
      Some(id)
    }
  }
  let original = match
    kintone_source_declaration(adoption, profile, adoption.origin) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let form = kintone_http_target(FormRead, guest)
  let records = kintone_http_target(RecordsRead, guest)
  @local.admit_installed_prepared_http_list(
    adoption,
    {
      catalog: AdoptedDeclaration(record_declaration(original)),
      authentication: kintone_rest_authentication(),
      operations: [
        kintone_source_operation(form, ConfiguredMetadataResource),
        kintone_source_operation(records, NoMetadataAuthorization),
      ],
      quota_refusal: None,
      max_page_size: Some(500),
    },
    selection => {
      guard selection.columns() is Some(columns) else {
        return Err(InvalidResponse)
      }
      let selected = []
      for index, name in columns {
        guard selection.column_contract(index) is Some(contract) else {
          return Err(InvalidResponse)
        }
        selected.push((name, contract))
      }
      installed_kintone_read(profile, original, selected, form, records)
    },
    metadata_limit_fields=kintone_source_metadata_limits,
  )
}
