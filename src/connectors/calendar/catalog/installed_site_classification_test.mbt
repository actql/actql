///|
test "Calendar uses the adopted Site classification for exactly its registered View" {
  let registration = @http_sources.installed_http_source_registration(
    @http_sources.installed_http_source_profile_version("calendar"),
  ).unwrap()
  let reader = registration.reader.prepare().unwrap()
  let decode = wire => {
    let value = @source.parse_json(wire, {
      max_input_bytes: 2048,
      max_nodes: 100,
      max_depth: 8,
    }).unwrap()
    @decode.admit(value, {
      max_nodes: 100,
      max_depth: 8,
      max_string_bytes: 2048,
      max_total_string_bytes: 2048,
    }).unwrap()
  }
  let profile = decode("{\"connectorId\":\"fixture\"}")
  let view = tail => {
    let wire =
      $|{"version":"actql-installed-calendar-site/0.1","namespaceId":"ns","environment":"test","siteKey":"calendar","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","journalRoot":"/original/journal"\{tail}}
    let site = @local.admit_installed_http_source_site_with_fields(
      decode(wire),
      registration.site_version,
      registration.site_fields,
      origin=reader.origin,
    ).unwrap()
    (reader.admit)(
      {
        profile: @local.installed_http_source_profile(
          profile,
          origin_units=site.origin.length(),
        ),
        origin: site.origin,
        site_fields: Map([]),
        files: Map([]),
        project_store_command: None,
        fund: (_, _) => true,
      },
      { principal: "operator", site, managed_root: None, },
    ).unwrap().definition.declaration.views[0]
  }
  let absent = view("")
  let unrelated = view(",\"resourceClassifications\":{\"events\":\"internal\"}")
  let selected = ",\"resourceClassifications\":{\"calendars\":\"internal\"}"
  let admitted = view(selected)
  let again = view(selected)
  assert_eq(admitted.source_ref, absent.source_ref)
  assert_eq(admitted.classification, "internal")
  assert_eq(admitted.view_cid, again.view_cid)
  assert_eq(admitted.data_policy_cid, again.data_policy_cid)
  assert_eq(absent.classification, "unknown")
  assert_eq(absent.view_cid, unrelated.view_cid)
  assert_eq(absent.data_policy_cid, unrelated.data_policy_cid)
  assert_true(admitted.view_cid != absent.view_cid)
  assert_true(admitted.data_policy_cid != absent.data_policy_cid)
}
