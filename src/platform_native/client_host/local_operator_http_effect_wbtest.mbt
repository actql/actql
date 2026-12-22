///|
test "Operator HTTP Effect originals only use exact selected file paths" {
  let selected = ["effect.json", "site.json", "published.json"]
  let source = "/test/installed/source"
  assert_eq(
    local_operator_http_effect_file(selected, source, source + "/site.json"),
    Some("site.json"),
  )
  for
    path in [
      "/other/source/site.json", "/test/installed/source/../source/site.json", "/test/installed/source/unselected.json",
      "site.json",
    ] {
    assert_eq(local_operator_http_effect_file(selected, source, path), None)
  }
}

///|
test "existing Operator adoption applies the same bound before reading HTTP originals" {
  let crypto = epoch_test_crypto()
  let required = [
    "config.json", "environment.json", "runtime.json", "profile.json", "run.json",
    "read.json", "retention.json", "store.json",
  ]
  let input : NativeLocalExistingAdoptionInput = {
    parent_path: "/test/installed",
    state_name: @host.client_local_journal_state_directory(),
    source_path: "/test/installed/source",
    source_name: "account.json",
    account_id: "local-cli",
    configuration_files: required,
    managed_root_path: Some("/test/installed/results"),
  }
  assert_true(
    prepare_native_local_existing_adoption_capture_in_current_read_context(
      input, crypto, 256,
    )
    is Ok(_),
  )
  let expanded = required + ["effect.json", "site.json", "published.json"]
  assert_true(
    prepare_native_local_existing_adoption_capture_in_current_read_context(
      { ..input, configuration_files: expanded, },
      crypto,
      256,
    )
    is Err(ConfigurationLimit),
  )
  crypto.close_checked().unwrap()
}

///|
test "only the configured Operator HTTP group contributes three original slots" {
  let expected : NativeLocalHttpEffectFiles = {
    profile: "effect.json",
    site: "site.json",
    publication: "published.json",
    issuer: None,
  }
  let usual = [
    "config.json", "environment.json", "runtime.json", "profile.json", "run.json",
    "read.json", "retention.json", "store.json", "material-read.json", "file-read.json",
  ]
  let names = usual + [expected.profile, expected.site, expected.publication]
  assert_true(local_adoption_configuration_count_supported(usual, None))
  assert_false(local_adoption_configuration_count_supported(names, None))
  assert_true(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some([expected]),
    ),
  )
  assert_false(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some([{ ..expected, site: "unselected-site.json", }]),
    ),
  )
  assert_false(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some([{ ..expected, site: expected.profile, }]),
    ),
  )
  let with_issuer = { ..expected, issuer: Some("runtime.json"), }
  assert_true(local_http_effect_files_selected(names, with_issuer))
  assert_true(
    local_adoption_configuration_count_supported(
      names,
      None,
      effect_http=Some([with_issuer]),
    ),
  )
  for issuer in ["host.json", "unselected-issuer.json", expected.site] {
    assert_false(
      local_http_effect_files_selected(names, {
        ..expected,
        issuer: Some(issuer),
      }),
    )
  }
  assert_true(
    @host.client_local_configuration_selection_limits(0, 0, http_effect=true)
    is Some((8192, 146, 4)),
  )
}

///|
test "Operator HTTP Effect selection preserves order and the existing file ceiling" {
  let first =
    #|{"profile_file":"z-effect.json","site_file":"z-site.json","publication_file":"z-publication.json","issuer_file":"z-issuer.json"}
  let second =
    #|{"profile_file":"a-effect.json","site_file":"a-site.json","publication_file":"a-publication.json","issuer_file":"a-issuer.json"}
  let files = [
    "z-effect.json", "z-site.json", "z-publication.json", "z-issuer.json", "a-effect.json",
    "a-site.json", "a-publication.json", "a-issuer.json", "host.json", "config.json",
    "environment.json", "runtime.json", "profile.json", "run.json",
  ]
  let select = fn(
    text : String,
  ) -> Array[NativeLocalHttpEffectFiles] raise NativeLocalOperatorSettingsIssue {
    local_operator_http_effect_installations(
      native_local_operator_settings_cursor(None, text),
      files,
      None,
    )
  }
  let effects = select("[" + first + "," + second + "]")
  assert_eq(effects.map(effect => effect.profile), [
    "z-effect.json", "a-effect.json",
  ])
  assert_eq(select(first).map(effect => effect.profile), ["z-effect.json"])
  assert_true(
    local_adoption_configuration_count_supported(
      files,
      None,
      effect_http=Some(effects),
    ),
  )
  assert_false(
    local_adoption_configuration_count_supported(
      files + ["read.json"],
      None,
      effect_http=Some(effects),
    ),
  )
  let source = "/test/installed/source"
  for effect in effects {
    let selected = select_local_operator_http_effect_profile(
      effects,
      files,
      source,
      Some(source + "/" + effect.profile),
    ).unwrap()
    assert_eq(selected.site, effect.site)
    assert_eq(selected.publication, effect.publication)
    assert_eq(selected.issuer, effect.issuer)
  }
  assert_true(
    select_local_operator_http_effect_profile(effects, files, source, None)
    is None,
  )
  assert_true(
    select_local_operator_http_effect_profile(
      effects,
      files,
      source,
      Some(source + "/z-site.json"),
    )
    is None,
  )
  assert_true(
    select_local_operator_http_effect_profile(
      select(first),
      files,
      source,
      None,
    )
    is Some(_),
  )
  for
    invalid in [
      "[]",
      "[" + first + "," + first + "]",
      "[" +
      first +
      "," +
      second.replace(old="a-site.json", new="missing.json") +
      "]",
    ] {
    let rejected = try {
      select(invalid) |> ignore
      false
    } catch {
      NativeLocalOperatorSettingsIssue("InvalidLocalHttpEffectInstallation") =>
        true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "Operator HTTP Effect registration retains each adopted validator outcome" {
  let crypto = epoch_test_crypto()
  let source = "/test/installed/source"
  let effect : NativeLocalHttpEffectFiles = {
    profile: "effect.json",
    site: "site.json",
    publication: "published.json",
    issuer: None,
  }
  let account =
    #|{"account_id":"effect-fixture","entries":[],"version":"actql-execution-account-config/0.1"}
  let account_json = Json::string(account).stringify()
  let github =
    $|{"version":"actql-installed-github-effect/0.1","connectorId":"gh-fixture","accountConfigurationWire":\{account_json},"siteProfilePath":"\{source}/site.json","publicationPath":"\{source}/published.json","writes":[{"resource":"issue_comments","sources":[{"target":"subject_id","field":"node_id","null_behavior":"reject"},{"target":"body","field":"comment","null_behavior":"reject"}]}]}
  let github_site =
    #|{"version":"actql-installed-github-site/0.1","apiOrigin":"https://github.fixture.invalid","owner":"fixture","repo":"repository","namespaceId":"fixture","environment":"test","siteKey":"fixture-site","siteGeneration":1,"credentialAuthorityId":"fixture-issuer","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/test/absent.key","journalRoot":"/test/credential-journal","tokenEnvironment":"ACTQL_TEST_UNUSED_PROVIDER_TOKEN"}
  let github_publication =
    #|{"version":"actql-github-publication/0.1","apiOrigin":"https://github.fixture.invalid","owner":"fixture","repo":"repository","connectorId":"gh-fixture","catalogCid":"sha256:d3718dd7f7d689bf404349669cf664ebea6ac78deb48bc7e29b374fd05da008a","repository":{"id":1729,"node_id":"R_fixture"}}
  let salesforce =
    $|{"version":"actql-installed-salesforce-effect/0.1","connectorId":"crm-main","accountConfigurationWire":\{account_json},"siteProfilePath":"\{source}/site.json","publicationPath":"\{source}/published.json","writes":[{"resource":"Test_Record__c","kind":"update","fields":["Name"]}]}
  // Salesforce validates these original bodies during Effect execution.
  let salesforce_site = b"{\"version\":\"actql-installed-salesforce-site/0.1\"}"
  let salesforce_publication = b"{\"version\":\"actql-salesforce-effect-publication/0.1\"}"
  let select = (profile, site, publication, account) => {
    let files = [
      (effect.profile, @utf8.encode(profile)),
      (effect.publication, publication),
      (effect.site, site),
    ].mapi((index, file) => {
      let (name, body) = file
      select_native_local_configuration_file(
        name,
        body,
        {
          device: 1UL,
          inode: (index + 1).to_uint64(),
          size: body.length().to_int64(),
        },
        crypto,
      ).unwrap()
    })
    let original = @host.prepare_client_local_journal_settings_original(
      files.map(file => file.original),
      None,
      http_effect=true,
    ).unwrap()
    let manifest = original.manifest()
    select_local_operator_http_effect_originals(
      effect,
      {
        files,
        managed: None,
        manifest,
        manifest_cid: local_adoption_digest(crypto, manifest).unwrap(),
        original,
        operator_host: None,
        placement_host: None,
        model_providers: None,
        selected_calendar: false,
      },
      source,
      @utf8.encode(account),
      (_, _) => true,
    ).map(selected => (selected.0.body, selected.1.body, selected.2.body))
  }
  let github_site = @utf8.encode(github_site)
  let github_publication_bytes = @utf8.encode(github_publication)
  for
    (profile, site, publication) in [
      (github, github_site, github_publication_bytes),
      (salesforce, salesforce_site, salesforce_publication),
    ] {
    assert_eq(
      select(profile, site, publication, account).unwrap(),
      (@utf8.encode(profile), site, publication),
    )
    assert_true(select(profile, site, publication, "{}") is Err(CustodyLost))
    assert_true(
      select(
        profile.replace(old="/site.json", new="/foreign-site.json"),
        site,
        publication,
        account,
      )
      is Err(CustodyLost),
    )
  }
  let foreign_publication = github_publication.replace(
    old="gh-fixture",
    new="foreign-connector",
  )
  assert_true(
    select(github, github_site, @utf8.encode(foreign_publication), account)
    is Err(CustodyLost),
  )
  for version in ["actql-installed-hubspot-effect/0.1", "unregistered"] {
    assert_true(
      select(
        salesforce.replace(
          old="actql-installed-salesforce-effect/0.1",
          new=version,
        ),
        salesforce_site,
        salesforce_publication,
        account,
      )
      is Err(CustodyLost),
    )
  }
  crypto.close_checked().unwrap()
}

///|
test "registered HTTP Effect methods agree with the installed operation and original phase" {
  let request : NativeOperatorEffectHttpRequest = {
    operation: "test:row:write",
    verb: "PUT",
    path: "/records",
    body: "{}",
  }
  assert_eq(request.physical_method(), Some(@http.Put))
  assert_true(request.matches_operation_method(@http.Put, true))
  assert_false(request.matches_operation_method(@http.Put, false))
  assert_false(request.matches_operation_method(@http.Patch, true))
  let read = { ..request, verb: "GET", body: "", }
  assert_true(read.matches_operation_method(@http.Get, false))
  assert_false(read.matches_operation_method(@http.Get, true))
  for (wire, verb) in [("POST", @http.Post), ("PATCH", @http.Patch)] {
    let projected = { ..request, verb: wire, }
    assert_true(projected.matches_operation_method(verb, true))
    assert_true(projected.matches_operation_method(verb, false))
  }
  for wire in ["DELETE", "HEAD", "put"] {
    assert_eq({ ..request, verb: wire, }.physical_method(), None)
  }
}

///|
test "adopted SDK lends the single Salesforce Update profile to its installed constructor" {
  let profile =
    #|{"accountConfigurationWire":"{}","connectorId":"crm-main","publicationPath":"/fixture/effect-publication.json","siteProfilePath":"/fixture/site.json","version":"actql-installed-salesforce-effect/0.1","writes":[{"resource":"Test_Record__c","kind":"update","fields":["Name"]}]}
  let registration = wire => {
    local_operator_http_effect_cursor(@utf8.encode(wire), (_, _) => true)
    .to_option()
    .bind(local_sdk_https_effect_registration)
  }
  assert_eq(registration(profile), Some("salesforce"))
  for
    wire in [
      profile.replace(old="\"fields\":[\"Name\"]", new="\"fields\":[]"),
      profile.replace(old="\"update\"", new="\"upsert\""),
      profile.replace(
        old="\"fields\":[\"Name\"]}]",
        new="\"fields\":[\"Name\"]},{\"resource\":\"Other_Record__c\",\"kind\":\"update\",\"fields\":[\"Name\"]}]",
      ),
      profile.replace(
        old="actql-installed-salesforce-effect/0.1",
        new="actql-installed-hubspot-effect/0.1",
      ),
    ] {
    assert_eq(registration(wire), None)
  }
}
