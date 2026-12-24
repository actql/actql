///|
fn kintone_source_declaration(
  adoption : @local.InstalledHttpSourceAdoption,
  profile : KintoneSourceReadProfile,
  origin : String,
) -> Result[RecordDeclaration, @local.InstalledHttpSourceInstallationIssue] {
  let text = @decode.nonempty_text_field
  guard adoption.files.get(profile.metadata_path) is Some(file) &&
    @decode.closed_object(file.cursor, [
      "version", "connectorId", "appId", "apiOrigin", "formBody",
    ])
    is Ok(metadata) &&
    text(metadata, "version") == Some("actql-kintone-record-metadata/0.1") &&
    text(metadata, "connectorId") == Some(profile.connector_id) &&
    text(metadata, "appId") == Some(profile.app_id) &&
    text(metadata, "apiOrigin") == Some(origin) &&
    @decode.required(metadata, "formBody").bind(@decode.text) is Ok(encoded) &&
    encoded.length() % 4 == 0 else {
    return Err(Profile)
  }
  let padding = if encoded.has_suffix("==") {
    2
  } else if encoded.has_suffix("=") {
    1
  } else {
    0
  }
  let bytes = encoded.length() / 4 * 3 - padding
  if bytes > profile.form.max_bytes {
    return Err(Limits)
  }
  let units = profile.fields.fold(init=0L, (units, field) => {
    units + field.length().to_int64()
  })
  guard units <= 2147483647L &&
    record_read_declaration_construction_capacity(
      bytes,
      encoded.length(),
      profile.fields.length(),
      units.to_int(),
      profile.app_id.length(),
      profile.resource.length(),
      profile.connector_id.length(),
      "kintone/0.1".length(),
      profile.form,
      profile.values,
      profile.declaration,
    )
    is Some(quote) &&
    (adoption.fund)(quote.retained_bytes, quote.execution_bytes) else {
    return Err(Limits)
  }
  let body = @base64.decode(encoded[:]) catch { _ => return Err(Profile) }
  guard @base64.encode(body.exact_view()) == encoded &&
    @catalog.project_form_fields(body, profile.app_id, profile.form) is Ok(form) else {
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
      authentication: @io.rest_auth("x-cybozu-api-token", "").unwrap(),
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
