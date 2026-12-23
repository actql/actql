///|
fn kintone_source_declaration(
  adoption : @local.InstalledHttpSourceAdoption,
  profile : KintoneSourceReadProfile,
  origin : String,
) -> Result[RecordDeclaration, @local.InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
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
  profile : KintoneSourceReadProfile,
  metadata : String?,
  max_responses : Int32,
) -> @local.InstalledHttpSourceOperation {
  {
    name: target.operation,
    route: FixedPath(target.path, ExactPath),
    metadata_resource: metadata,
    verb: JsonPost(profile.max_request_bytes),
    max_responses,
    retry: NoRetry,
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
  let (site, secret, guest) = match kintone_source_read_site(adoption.site) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = match
    kintone_source_declaration(adoption, profile, site.origin) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  guard managed_record_construction_capacity(
      original,
      profile.page,
      profile.values,
      profile.max_contract_pairs,
      profile.page.max_rows,
      profile.max_request_bytes,
    )
    is Some(base_capacity) &&
    secret.source_capacity(base_capacity, profile.max_secret_bytes)
    is Some(capacity) else {
    return Err(Limits)
  }
  let form = kintone_http_target(FormRead, guest)
  let records = kintone_http_target(RecordsRead, guest)
  let input = @local.installed_row_input_policy(
    profile.max_rows,
    profile.page.max_bytes,
    profile.page.max_nodes,
    profile.page.max_depth,
    profile.page.max_rows,
  )
  Ok({
    site: site.credential,
    origin: site.origin,
    ca_path: site.ca_path,
    public_key_path: site.public_key_path,
    secret,
    authentication: KintoneApiToken,
    connection: "kintone:" + profile.connector_id,
    registration: "kintone",
    revision: "kintone/0.1",
    profile_site_path: profile.site_path,
    account_wire: profile.account_wire,
    declaration: record_declaration(original),
    capacity,
    input_limits: {
      ..input,
      wire: { ..input.wire, max_columns: profile.values.max_columns, },
    },
    bounds: {
      page: input.page,
      max_rows: profile.max_rows,
      max_pages: profile.max_pages,
      max_responses: profile.max_requests,
      transfer_bytes: profile.page.max_bytes.to_int64() *
      profile.max_requests.to_int64(),
      execution_bytes: profile.page.max_bytes.to_int64(),
    },
    max_secret_bytes: profile.max_secret_bytes,
    max_ca_bytes: 2147483647,
    operations: [
      kintone_source_operation(
        form,
        profile,
        Some(profile.form_resource),
        profile.max_requests,
      ),
      kintone_source_operation(records, profile, None, profile.max_pages),
    ],
    codec: selection => {
      kintone_source_codec(
        profile, original, selection, form, records, capacity,
      )
    },
  })
}
