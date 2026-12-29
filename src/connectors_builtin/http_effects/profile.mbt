///|
pub struct InstalledHttpEffectPublishedProfile {
  connector_id : String
  site_path : String
  publication_path : String
  writes : @decode.Cursor
}

///|
fn installed_http_effect_published_profile(
  cursor : @decode.Cursor,
  write_fields : Array[String],
) -> InstalledHttpEffectPublishedProfile? {
  let names = [
    "version", "connectorId", "accountConfigurationWire", "siteProfilePath", "publicationPath",
  ]
  names.append(write_fields)
  guard @decode.closed_object(cursor, names) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "siteProfilePath") is Some(site_path) &&
    @decode.nonempty_text_field(fields, "publicationPath")
    is Some(publication_path) else {
    return None
  }
  let selected = write_fields.filter_map(name => @decode.lookup(fields, name))
  guard selected is [writes] else { return None }
  Some({ connector_id, site_path, publication_path, writes, })
}

///|
pub fn InstalledPublishedMutationRegistration::admit_profile(
  self : Self,
  profile : @decode.Cursor,
) -> InstalledHttpEffectPublishedProfile? {
  installed_http_effect_published_profile(profile, self.write_fields).filter(profile => {
    (self.admits_writes)(profile.writes)
  })
}
