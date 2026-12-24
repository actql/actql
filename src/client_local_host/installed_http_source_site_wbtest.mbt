///|
fn http_source_site_fixture(
  site_generation : String,
  extra_fields : String,
  origin_field~ : String = "apiOrigin",
) -> @decode.Cursor {
  let prefix =
    #|{"version":"test-site/0.1","apiOrigin":"https://service.example","credentialAuthorityId":"authority","credentialKeyId":"key","credentialPrivateKeyPath":"/original/key","environment":"test","journalRoot":"/original/journal","namespaceId":"ns","siteKey":"site","siteGeneration":
  @decode.admit(
    @source.parse_json_bytes(
      @utf8.encode(
        prefix.replace(old="\"apiOrigin\"", new="\"\{origin_field}\"") +
        site_generation +
        extra_fields +
        "}",
      ),
      { max_input_bytes: 2048, max_nodes: 100, max_depth: 8, },
    ).unwrap(),
    {
      max_nodes: 100,
      max_depth: 8,
      max_string_bytes: 2048,
      max_total_string_bytes: 2048,
    },
  ).unwrap()
}

///|
test "installed HTTP Source Site admits exactly the credential scope generation range" {
  let site = admit_installed_http_source_site(
    http_source_site_fixture("2147483647", ""),
    "test-site/0.1",
  ).unwrap()
  assert_eq(site.credential.site_generation, 2147483647)
  assert_true(site.ca_path is None)
  for generation in ["2147483648", "4294967297", "-1", "0.5"] {
    assert_true(
      admit_installed_http_source_site(
        http_source_site_fixture(generation, ""),
        "test-site/0.1",
      )
      is Err(Site),
    )
  }
}

///|
test "installed HTTP Source Site accepts only its version and absolute optional paths" {
  let valid = http_source_site_fixture("0", ",\"caPath\":\"/original/ca\"")
  assert_eq(
    admit_installed_http_source_site(valid, "test-site/0.1").unwrap().ca_path,
    Some("/original/ca"),
  )
  assert_true(admit_installed_http_source_site(valid, "other/0.1") is Err(Site))
  for
    fields in [",\"caPath\":null", ",\"credentialPublicKeyPath\":\"relative\""] {
    assert_true(
      admit_installed_http_source_site(
        http_source_site_fixture("0", fields),
        "test-site/0.1",
      )
      is Err(Site),
    )
  }
}

///|
test "installed HTTP Source Site only allows connector fields declared by the registration" {
  let site = http_source_site_fixture("1", ",\"providerSetting\":\"value\"")
  assert_true(
    admit_installed_http_source_site(site, "test-site/0.1") is Err(Site),
  )
  let admitted = admit_installed_http_source_site_with_fields(
    site,
    "test-site/0.1",
    ["providerSetting"],
  ).unwrap()
  assert_eq(admitted.credential.site_generation, 1)
  assert_true(
    admit_installed_http_source_site_with_fields(
      http_source_site_fixture("2147483648", ",\"providerSetting\":\"value\""),
      "test-site/0.1",
      ["providerSetting"],
    )
    is Err(Site),
  )
}

///|
test "installed HTTP Source reads its declared connection identity from the Site" {
  let version = "test-site/0.1"
  let site = http_source_site_fixture("1", ",\"tenantId\":\"adopted-tenant\"")
  assert_eq(
    admit_installed_http_source_site_with_fields(site, version, ["tenantId"]).unwrap().connection_id,
    None,
  )
  let admit = cursor => {
    admit_installed_http_source_site_with_fields(
      cursor,
      version,
      ["tenantId"],
      connection_id_field=Some("tenantId"),
    )
  }
  assert_eq(admit(site).unwrap().connection_id, Some("adopted-tenant"))
  for fields in ["", ",\"tenantId\":42", ",\"tenantId\":\"\""] {
    assert_true(admit(http_source_site_fixture("1", fields)) is Err(Site))
  }
}

///|
test "installed HTTP Source reads the origin from its declared Site field" {
  let version = "test-site/0.1"
  let selected = http_source_site_fixture(
    "1",
    ",\"tenantId\":\"adopted-tenant\"",
    origin_field="instanceOrigin",
  )
  let admit = cursor => {
    admit_installed_http_source_site_with_fields(
      cursor,
      version,
      ["tenantId"],
      origin_field="instanceOrigin",
      connection_id_field=Some("tenantId"),
    )
  }
  let site = admit(selected).unwrap()
  assert_eq(site.origin, "https://service.example")
  assert_eq(site.connection_id, Some("adopted-tenant"))
  assert_true(
    admit(http_source_site_fixture("1", ",\"tenantId\":\"adopted-tenant\""))
    is Err(Site),
  )
  assert_true(
    admit(
      http_source_site_fixture(
        "1",
        ",\"tenantId\":\"adopted-tenant\",\"apiOrigin\":\"https://other.example\"",
        origin_field="instanceOrigin",
      ),
    )
    is Err(Site),
  )
}

///|
test "installed HTTP Source Site binds the same serialized HTTPS authority on both targets" {
  for
    origin in [
      "https://service.example", "https://service.example:8443", "https://127.0.0.1:8443",
      "https://site-with-dash.example", "https://198.51.100.4", "https://xn--bcher-kva.example",
      "https://service.example.",
    ] {
    assert_true(canonical_installed_http_source_origin(origin), msg=origin)
  }
  for
    origin in [
      "http://service.example", "https://Service.example", "https://service.example:443",
      "https://service.example:08443", "https://service.example:65536", "https://service.example/",
      "https://service.example\\path", "https://user@service.example", "https://service.example?query",
      "https://%73ervice.example", "https://bücher.example", "https://0x7f000001",
      "https://127.1", "https://127.0.0.01", "https://127.0.0.1.", "https://[0:0:0:0:0:0:0:1]",
      "https://[2001:db8:0:0:1::1]", "https://[2001:db8:::1]", "https://[::0:1]",
      "https://[::1]", "https://[::1]:443", "https://[::1]junk", "https://[::ffff:192.0.2.128]",
      "https://name!part.example", "https://.example", "https://name..example",
    ] {
    assert_false(canonical_installed_http_source_origin(origin), msg=origin)
  }
}

///|
test "installed HTTP Source Site selects a single credential original" {
  let read = fields => {
    admit_installed_http_source_site(
      http_source_site_fixture("1", fields),
      "test-site/0.1",
    )
  }
  assert_true(read("").unwrap().secret is Resolver)
  assert_true(
    read(",\"credentialSecretPath\":\"/original/token\"").unwrap().secret
    is File("/original/token"),
  )
  assert_true(
    read(",\"tokenEnvironment\":\"ADOPTED_SOURCE_TOKEN\"").unwrap().secret
    is Environment("ADOPTED_SOURCE_TOKEN"),
  )
  for
    fields in [
      ",\"tokenEnvironment\":null", ",\"tokenEnvironment\":\"source-token\"", ",\"credentialSecretPath\":\"/original/token\",\"tokenEnvironment\":\"ADOPTED_SOURCE_TOKEN\"",
    ] {
    assert_true(read(fields) is Err(Site))
  }
}
