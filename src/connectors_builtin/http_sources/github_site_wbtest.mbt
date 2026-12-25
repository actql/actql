///|
test "GitHub Site keeps the published origin with declared Site fields" {
  let selected = installed_http_source_registration(
    installed_http_source_profile_version("github"),
  ).unwrap()
  let wire =
    #|{"version":"actql-installed-github-site/0.1","apiOrigin":"https://service.example","owner":"octo","repo":"hello","namespaceId":"ns","environment":"test","siteKey":"github-read","siteGeneration":1,"credentialAuthorityId":"authority","credentialKeyId":"issuer","credentialPrivateKeyPath":"/original/key","tokenEnvironment":"GITHUB_FIXTURE_TOKEN","caPath":"/original/ca","journalRoot":"/original/journal"}
  let decode = text => {
    let value = @source.parse_json(text, {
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
  let admit = site => {
    @local.admit_installed_http_source_site_with_fields(
      site,
      selected.site_version,
      selected.site_fields,
    )
  }
  let site = admit(decode(wire)).unwrap()
  assert_eq(site.origin, "https://service.example")
  assert_eq(site.ca_path, Some("/original/ca"))
  assert_true(site.secret is Environment("GITHUB_FIXTURE_TOKEN"))
  assert_true(
    admit(decode(wire.replace(old="\"apiOrigin\"", new="\"instanceOrigin\"")))
    is Err(Site),
  )
}
