///|
pub(all) enum CalendarSourceInstallationIssue {
  Profile
  Limits
  Site
}

///|
pub struct CalendarSourceProfile {
  connector_id : String
  site_path : String
  account : String
  read : CalendarListReadLimits
  max_declaration_bytes : Int32
  max_declaration_nodes : Int32
  max_secret_bytes : Int32
  max_ca_bytes : Int32
}

///|
pub struct CalendarSourceSite {
  origin : String
  credential : @credential.InstalledCredentialSite
  ca_path : String?
  public_key_path : String?
  secret_path : String?
}

///|
fn calendar_profile_text(fields : @decode.ObjectView, name : String) -> String? {
  @credential.installed_credential_site_text(fields, name)
}

///|
fn calendar_profile_path(fields : @decode.ObjectView, name : String) -> String? {
  calendar_profile_text(fields, name).filter(path => path.has_prefix("/"))
}

///|
pub fn admit_calendar_source_profile(
  profile : @decode.Cursor,
) -> Result[CalendarSourceProfile, CalendarSourceInstallationIssue] {
  guard @decode.closed_object(profile, [
      "version", "connectorId", "siteProfilePath", "accountConfigurationWire", "limits",
    ])
    is Ok(fields) &&
    calendar_profile_text(fields, "version") ==
    Some("actql-installed-calendar-source/0.1") &&
    calendar_profile_text(fields, "connectorId") is Some(connector_id) &&
    calendar_profile_path(fields, "siteProfilePath") is Some(site_path) &&
    @decode.required(fields, "accountConfigurationWire").bind(@decode.text)
    is Ok(account) &&
    @decode.lookup(fields, "limits") is Some(limits) else {
    return Err(Profile)
  }
  let names = [
    "maxResponseBytes", "maxNodes", "maxDepth", "maxPages", "maxRows", "maxRequests",
    "perPage", "maxCursorUnits", "maxValueNodes", "maxValueTextBytes", "maxRowsWireBytes",
    "maxRowsWireNodes", "maxRowsWireDepth", "maxDeclarationBytes", "maxDeclarationNodes",
    "maxSecretBytes", "maxCaBytes",
  ]
  guard @decode.closed_object(limits, names) is Ok(limits) else {
    return Err(Limits)
  }
  let bounds = []
  for key in names {
    guard @decode.required(limits, key).bind(@decode.int32) is Ok(value) &&
      value > 0 &&
      value < 2147483647 else {
      return Err(Limits)
    }
    bounds.push(value)
  }
  guard bounds
    is [
      max_bytes,
      max_nodes,
      max_depth,
      max_pages,
      max_rows,
      max_requests,
      page_size,
      max_cursor_units,
      max_value_nodes,
      max_value_text_bytes,
      wire_bytes,
      wire_nodes,
      wire_depth,
      max_declaration_bytes,
      max_declaration_nodes,
      max_secret_bytes,
      max_ca_bytes,
    ] &&
    page_size <= 250 &&
    max_pages <= max_requests else {
    return Err(Limits)
  }
  Ok({
    connector_id,
    site_path,
    account,
    read: {
      response: {
        max_bytes,
        max_nodes,
        max_depth,
        max_rows: page_size,
        max_cursor_units,
        max_value_nodes,
        max_value_text_bytes,
      },
      progress: { max_pages, max_requests, max_rows, page_size, },
      wire_bytes,
      wire_nodes,
      wire_depth,
    },
    max_declaration_bytes,
    max_declaration_nodes,
    max_secret_bytes,
    max_ca_bytes,
  })
}

///|
pub fn admit_calendar_source_site(
  site : @decode.Cursor,
) -> Result[CalendarSourceSite, CalendarSourceInstallationIssue] {
  guard @decode.closed_object(site, [
      "version", "apiOrigin", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
      "environment", "journalRoot", "namespaceId", "siteGeneration", "siteKey", "caPath",
      "credentialPublicKeyPath", "credentialSecretPath",
    ])
    is Ok(fields) &&
    calendar_profile_text(fields, "version") ==
    Some("actql-installed-calendar-site/0.1") &&
    calendar_profile_text(fields, "apiOrigin") is Some(origin) &&
    @credential.valid_origin(origin) &&
    !origin.contains("\\") &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(credential) &&
    credential.site_generation <= 2147483647L else {
    return Err(Site)
  }
  let ca_path = calendar_profile_path(fields, "caPath")
  let public_key_path = calendar_profile_path(fields, "credentialPublicKeyPath")
  let secret_path = calendar_profile_path(fields, "credentialSecretPath")
  if (!(@decode.field(fields, "caPath") is Missing) && ca_path is None) ||
    (
      !(@decode.field(fields, "credentialPublicKeyPath") is Missing) &&
      public_key_path is None
    ) ||
    (
      !(@decode.field(fields, "credentialSecretPath") is Missing) &&
      secret_path is None
    ) {
    return Err(Site)
  }
  Ok({ origin, credential, ca_path, public_key_path, secret_path, })
}
