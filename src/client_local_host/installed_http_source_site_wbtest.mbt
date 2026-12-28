///|
fn http_source_site_fixture(
  site_generation : String,
  extra_fields : String,
  origin_fields~ : String = "\"apiOrigin\":\"https://service.example\",",
) -> @decode.Cursor {
  let prefix =
    $|{"version":"test-site/0.1",\{origin_fields}"credentialAuthorityId":"authority","credentialKeyId":"key","credentialPrivateKeyPath":"/original/key","environment":"test","journalRoot":"/original/journal","namespaceId":"ns","siteKey":"site","siteGeneration":
  @decode.admit(
    @source.parse_json_bytes(
      @utf8.encode(prefix + site_generation + extra_fields + "}"),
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
test "HTTP Source origin accepts the declared default or a valid explicit override" {
  let default = "https://declared.example"
  let absent = http_source_site_fixture("0", "", origin_fields="")
  let explicit = http_source_site_fixture("0", "")
  let invalid = http_source_site_fixture(
    "0",
    "",
    origin_fields="\"apiOrigin\":null,",
  )
  let admit = (site, origin) => {
    admit_installed_http_source_site_with_fields(
      site,
      "test-site/0.1",
      [],
      origin~,
    )
  }
  assert_eq(admit(absent, Default(default)).unwrap().origin, default)
  assert_eq(
    admit(explicit, Default(default)).unwrap().origin,
    "https://service.example",
  )
  assert_eq(admit(absent, Fixed(default)).unwrap().origin, default)
  assert_true(admit(explicit, Fixed(default)) is Err(Site))
  assert_true(admit(invalid, Fixed(default)) is Err(Site))
  assert_true(admit(invalid, Default(default)) is Err(Site))
  assert_true(admit(absent, Configured) is Err(Site))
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
    fields in [
      ",\"caPath\":null", ",\"credentialPublicKeyPath\":\"relative\"", ",\"resourceClassifications\":null",
      ",\"resourceClassifications\":[]", ",\"resourceClassifications\":{\"entry\":\"team-only\"}",
    ] {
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
test "installed HTTP Source Site binds the same serialized HTTPS authority on both targets" {
  for
    origin in [
      "https://service.example", "https://service.example:8443", "https://127.0.0.1:8443",
      "https://site-with-dash.example", "https://198.51.100.4", "https://xn--bcher-kva.example",
      "https://service.example.", "https://[::1]", "https://[::1]:8443", "https://[::]",
      "https://[2001:db8::1:0:0:1]", "https://[2001:db8:0:1:2:3:4:5]", "https://[::ffff:c000:280]",
    ] {
    assert_true(@http.rest_https_origin_valid(origin), msg=origin)
  }
  for
    origin in [
      "http://service.example", "https://Service.example", "https://service.example:443",
      "https://service.example:08443", "https://service.example:65536", "https://service.example/",
      "https://service.example\\path", "https://user@service.example", "https://service.example?query",
      "https://%73ervice.example", "https://bücher.example", "https://0x7f000001",
      "https://127.1", "https://127.0.0.01", "https://127.0.0.1.", "https://[0:0:0:0:0:0:0:1]",
      "https://[2001:db8:0:0:1::1]", "https://[2001:db8:::1]", "https://[::0:1]",
      "https://[::1]:443", "https://[::1]:08443", "https://[::1]junk", "https://[::ffff:192.0.2.128]",
      "https://[2001:DB8::1]", "https://[2001:0db8::1]", "https://[fe80::1%25zone]",
      "https://[1:2:3:4:5:6:7::]", "https://[2001:db8:1:2:3:4:5]", "https://[::1",
      "https://[1::2::3]", "https://[]", "https://name!part.example", "https://.example",
      "https://name..example",
    ] {
    assert_false(@http.rest_https_origin_valid(origin), msg=origin)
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

///|
test "the installed HTTP key remains conditional on the exact eligible view columns" {
  let limits : @row_source_host.RowDeclarationLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_views: 1,
    max_fields: 3,
  }
  let project = (extra, fund) => {
    let profile = installed_http_source_profile(
      http_source_site_fixture("1", extra),
    )
    let adoption : InstalledHttpSourceAdoption = {
      profile,
      origin: "https://service.example",
      site_fields: Map([]),
      files: Map([]),
      project_store_command: None,
      fund,
    }
    adoption.relation_key(
      @decode.open_object(http_source_site_fixture("1", extra)).unwrap(),
      limits,
    )
  }
  assert_true(project("", (_, _) => false) is Ok(None))
  let observed = Ref(0)
  let key = project(",\"key\":[\"ID\",\"VERSION\"]", (retained, execution) => {
      observed.val += 1
      retained > 0L && execution >= retained
    })
    .unwrap()
    .unwrap()
  assert_eq(observed.val, 1)
  assert_eq(
    key.wire,
    "{\"relation_keys\":{\"candidate_keys\":[[\"ID\",\"VERSION\"]]}}",
  )
  assert_eq(key.nodes, 6)
  assert_true(
    key.matches_columns(name => {
      if name == "ID" || name == "VERSION" {
        Some(@contract.primitive(Signed64Type, nullable=false))
      } else {
        None
      }
    }),
  )
  assert_false(
    key.matches_columns(name => {
      if name == "ID" {
        Some(@contract.primitive(Signed64Type, nullable=false))
      } else {
        None
      }
    }),
  )
  assert_false(
    key.matches_columns(_ => {
      Some(@contract.primitive(Signed64Type, nullable=true))
    }),
  )
  assert_true(project(",\"key\":[\"ID\"]", (_, _) => false) is Err(Limits))
  for extra in [",\"key\":[]", ",\"key\":[\"ID\",\"ID\"]", ",\"key\":[0]"] {
    assert_true(project(extra, (_, _) => true) is Err(Profile))
  }
}
