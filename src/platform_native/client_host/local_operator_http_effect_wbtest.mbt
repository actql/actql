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
test "GCS selected-original reader refuses its actual Read funding and changed publication" {
  let source = "/test/installed/source"
  let account =
    #|{"account_id":"effect-fixture","entries":[],"version":"actql-execution-account-config/0.1"}
  let cid = "sha256:" + "a".repeat(64)
  let profile : Json = {
    "version": "actql-installed-gcs-effect/0.1",
    "connectorId": "exports",
    "project": "project",
    "bucket": "bucket",
    "prefix": "in/",
    "accountConfigurationWire": Json(account),
    "siteProfilePath": Json(source + "/site.json"),
    "publicationPath": Json(source + "/published.json"),
    "publicationEvidenceCid": Json(cid),
    "catalogCid": Json(cid),
  }
  let site =
    #|{"version":"actql-installed-gcs-site/0.1","credentialAuthorityId":"fixture-issuer","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/test/absent.key","environment":"test","journalRoot":"/test/credential-journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"fixture-site","tokenEnvironment":"ACTQL_TEST_UNUSED_PROVIDER_TOKEN"}
  let crypto = epoch_test_crypto()
  let selected_file = fn(name : String, body : Bytes, inode : UInt64) {
    select_native_local_configuration_file(
      name,
      body,
      { device: 1UL, inode, size: body.length().to_int64(), },
      crypto,
    ).unwrap()
  }
  let site = selected_file("site.json", @utf8.encode(site), 1UL)
  let publication = selected_file("published.json", b"[]", 2UL)
  let cursor = local_operator_http_effect_cursor(
    @utf8.encode(profile.stringify()),
    (_, _) => true,
  ).unwrap()
  assert_true(
    selected_sdk_http_effect_profile(cursor) is RegisteredProfile("gcs", None),
  )
  let handler = @http_effects.installed_http_effect_profile_handler("gcs").unwrap()
  let selected = native_registered_http_effect_contract(handler)
  let effect : NativeLocalHttpEffectFiles = {
    profile: "effect.json",
    site: "site.json",
    publication: "published.json",
    issuer: None,
  }
  let original : NativeLocalOperatorHttpEffectSelection = {
    profile: selected_file(
      "effect.json",
      @utf8.encode(profile.stringify()),
      3UL,
    ),
    site,
    publication,
    custody: ProfileDocuments,
  }
  let files = [original.profile, publication, site]
  let settings_original = @host.prepare_client_local_journal_settings_original(
    files.map(file => file.original),
    None,
  ).unwrap()
  let manifest = settings_original.manifest()
  let read : NativeRegisteredEffectInstallationRead = {
    original,
    effect,
    settings: {
      files,
      managed: None,
      manifest,
      manifest_cid: local_adoption_digest(crypto, manifest).unwrap(),
      original: settings_original,
      operator_host: None,
      execution_site_host: Ok(None),
      model_providers: None,
      selected_calendar: false,
    },
    cursor,
    registration: "gcs",
    source_path: source,
    account: @utf8.encode(account),
    fund: (_, _) => true,
    issuer_subject: None,
  }
  let extra : NativeLocalHttpEffectFiles = {
    profile: "unused-effect.json",
    site: "unused-site.json",
    publication: "unused-publication.json",
    issuer: None,
  }
  let extra_profile = profile
    .stringify()
    .replace(old=source + "/site.json", new=source + "/" + extra.site)
    .replace(
      old=source + "/published.json",
      new=source + "/" + extra.publication,
    )
    .replace(old="exports", new="unused-exports")
  let extra_files = [
    selected_file(extra.profile, @utf8.encode(extra_profile), 4UL),
    selected_file(extra.publication, publication.body, 5UL),
    selected_file(extra.site, site.body, 6UL),
  ]
  let plural_files = files.copy()
  plural_files.append(extra_files)
  let plural_original = @host.prepare_client_local_journal_settings_original(
    plural_files.map(file => file.original),
    None,
  ).unwrap()
  let plural_manifest = plural_original.manifest()
  let plural_settings = {
    ..read.settings,
    files: plural_files,
    manifest: plural_manifest,
    manifest_cid: local_adoption_digest(crypto, plural_manifest).unwrap(),
    original: plural_original,
  }
  for
    (effects, settings) in [
      ([effect], read.settings),
      ([effect, extra], plural_settings),
    ] {
    let settings_original = settings.original
    let owner : NativeLocalReadMetadata = { retained: 0L, }
    let loan = NativeRegisteredEffectDocumentLoan::open()
    let constructions = Ref(0)
    let tracked_fund = (retained, execution) => {
      constructions.val += 1
      retained >= 0L && execution >= retained
    }
    let load_documents = () => {
      loan_local_sdk_https_effects(effects, settings, "operator", tracked_fund)
    }
    let first = loan
      .documents(OperationOwner(owner), settings_original, load_documents)
      .unwrap()
    assert_eq(first.length(), effects.length())
    let documents = first[0]
    let first_profile = documents.account_profile(read.account).unwrap()
    let first_site = documents.site_in_read(tracked_fund).unwrap()
    let first_publication = documents.publication_in_read(tracked_fund).unwrap()
    let funded = constructions.val
    assert_true(funded > 0)
    let second = loan
      .documents(OperationOwner(owner), settings_original, load_documents)
      .unwrap()
    assert_true(physical_equal(first, second))
    assert_true(
      physical_equal(
        first_profile,
        second[0].account_profile(read.account).unwrap(),
      ),
    )
    assert_true(
      physical_equal(first_site, second[0].site_in_read(tracked_fund).unwrap()),
    )
    assert_true(
      physical_equal(
        first_publication,
        second[0].publication_in_read(tracked_fund).unwrap(),
      ),
    )
    assert_eq(constructions.val, funded)
    assert_true(second[0].account_profile(b"{}") is None)
    let other : NativeLocalReadMetadata = { retained: 0L, }
    assert_true(
      loan.documents(OperationOwner(other), settings_original, load_documents)
      is Err(CustodyLost),
    )
    let foreign = if effects.length() == 1 {
      plural_original
    } else {
      read.settings.original
    }
    assert_true(
      loan.documents(OperationOwner(owner), foreign, load_documents)
      is Err(CustodyLost),
    )
    assert_eq(constructions.val, funded)
  }
  let attempts = Ref(0)
  let refuse = (retained, peak) => {
    attempts.val += 1
    retained >= 0L && peak > 0L && attempts.val < 4
  }
  assert_true(
    (selected.admit)({ ..read, fund: refuse, }) is Err(ConfigurationLimit),
  )
  assert_eq(attempts.val, 4)
  assert_true((selected.admit)(read) is Err(CustodyLost))
}

///|
test "saved HTTP Effect borrows its original Site issuer and connection from the registered Source" {
  let decode = wire => {
    local_operator_http_effect_cursor(@utf8.encode(wire), (_, _) => true).unwrap()
  }
  let source = @http_sources.installed_http_source_registration(
    @http_sources.installed_http_source_profile_version("gcs"),
  ).unwrap()
  let profile = decode("{\"project\":\"project\",\"bucket\":\"bucket\"}")
  let site =
    #|{"version":"actql-installed-gcs-site/0.1","credentialAuthorityId":"fixture-issuer","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/test/absent.key","environment":"test","journalRoot":"/test/credential-journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"fixture-site","tokenEnvironment":"ACTQL_TEST_UNUSED_PROVIDER_TOKEN"}
  let original = admit_local_effect_http_site(
    source,
    "exports",
    profile,
    decode(site),
  ).unwrap()
  assert_eq(original.connection, "gcs:project/bucket")
  assert_eq(original.origin, "https://storage.googleapis.com")
  assert_eq(original.authority, "fixture-issuer")
  assert_eq(original.credential_environment, "ACTQL_TEST_UNUSED_PROVIDER_TOKEN")
  for
    changed in [
      site.replace(
        old="actql-installed-gcs-site",
        new="actql-installed-github-site",
      ),
      site.replace(
        old="\"tokenEnvironment\":\"ACTQL_TEST_UNUSED_PROVIDER_TOKEN\"",
        new="\"credentialSecretPath\":\"/test/foreign.key\"",
      ),
    ] {
    assert_true(
      admit_local_effect_http_site(source, "exports", profile, decode(changed))
      is Err(_),
    )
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
    is Ok(_),
  )
  crypto.close_checked().unwrap()
}

///|
test "Operator HTTP Effect selection requires its adopted originals" {
  let expected : NativeLocalHttpEffectFiles = {
    profile: "effect.json",
    site: "site.json",
    publication: "published.json",
    issuer: None,
  }
  let usual = [
    "config.json", "environment.json", "runtime.json", "profile.json", "run.json",
    "read.json", "retention.json", "store.json", "file-read.json",
  ]
  let names = usual + [expected.profile, expected.site, expected.publication]
  assert_true(local_adoption_configuration_supported(usual, None))
  assert_true(local_adoption_configuration_supported(names, None))
  assert_true(
    local_adoption_configuration_supported(
      names,
      None,
      effect_http=Some([expected]),
    ),
  )
  assert_false(
    local_adoption_configuration_supported(
      names,
      None,
      effect_http=Some([{ ..expected, site: "unselected-site.json", }]),
    ),
  )
  assert_false(
    local_adoption_configuration_supported(
      names,
      None,
      effect_http=Some([{ ..expected, site: expected.profile, }]),
    ),
  )
  let with_issuer = { ..expected, issuer: Some("runtime.json"), }
  assert_true(local_http_effect_files_selected(names, with_issuer))
  assert_true(
    local_adoption_configuration_supported(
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
}

///|
test "Operator HTTP Effect selection preserves declared order" {
  let first =
    #|{"profile_file":"z-effect.json","site_file":"z-site.json","publication_file":"z-publication.json","issuer_file":"issuer.json"}
  let second =
    #|{"profile_file":"a-effect.json","site_file":"a-site.json","publication_file":"a-publication.json","issuer_file":"issuer.json"}
  let files = [
    "config.json", "environment.json", "runtime.json", "profile.json", "run.json",
    "read.json", "z-effect.json", "z-site.json", "z-publication.json", "a-effect.json",
    "a-site.json", "a-publication.json", "host.json", "issuer.json",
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
    local_adoption_configuration_supported(
      files,
      None,
      effect_http=Some(effects),
    ),
  )
  assert_true(
    local_adoption_configuration_supported(
      files + ["retention.json"],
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
        execution_site_host: Ok(None),
        model_providers: None,
        selected_calendar: false,
      },
      source,
      @utf8.encode(account),
      (_, _) => true,
    ).map(selected => {
      (selected.profile.body, selected.site.body, selected.publication.body)
    })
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
  let select_version = version => {
    select(
      salesforce.replace(
        old="actql-installed-salesforce-effect/0.1",
        new=version,
      ),
      salesforce_site,
      salesforce_publication,
      account,
    )
  }
  assert_true(
    select_version("actql-installed-hubspot-effect/0.1") is Err(InvalidInput),
  )
  assert_true(select_version("unregistered") is Err(CustodyLost))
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
  for wire in ["HEAD", "put"] {
    assert_eq({ ..request, verb: wire, }.physical_method(), None)
  }
  assert_eq({ ..request, verb: "DELETE", }.physical_method(), None)
  let delete = { ..request, verb: "DELETE", body: "", }
  assert_true(delete.matches_operation_method(@http.Delete, true))
  assert_false(delete.matches_operation_method(@http.Delete, false))
  assert_false(delete.matches_operation_method(@http.Get, true))
}

///|
async test "registered DELETE uses the exact Local credential, with refusal before physical entry" {
  let (database, cleanup) = open_test_pinned_journal(
    "registered-delete-credential",
  )
  defer cleanup()
  let cid = "sha256:" + "a".repeat(64)
  let path = "/storage/v1/b/bucket/o/in%2Fitem?ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2"
  let scope : @credential.LocalCredentialScope = {
    account_configuration_cid: cid,
    account_id: "operator",
    attempt_id: "original-delete",
    authority_scope_cid: cid,
    connector_registration: "gcs",
    connector_revision: "gcs/0.1",
    fence_claimant: "original-host",
    fence_generation: 1L,
    fence_intent_cid: cid,
    host_adoption_cid: cid,
    operation: "gcs:object:delete",
    operation_occurrence_cid: cid,
    principal: "operator",
    request_body_cid: @credential.local_credential_request_body_cid(b"").unwrap(),
    request_cid: cid,
    request_method: "DELETE",
    request_path: path,
    resource_origin: "https://storage.googleapis.com",
    run_invocation_cid: cid,
    submission_scope_cid: cid,
    unit_definition_cid: cid,
  }
  let grant = @credential.prepare_local_credential_grant(
    "local-authority", scope, 2000000000000L, 1,
  ).unwrap()
  let grant_cid = @credential.local_credential_grant_cid(grant)
  let permitted = Ref(false)
  let service = @credential_resource.install_native_local_credential_exchange_service(
    database,
    [
      {
        resource_origin: scope.resource_origin,
        operation: scope.operation,
        path,
        credential: SecretFile("installed-token"),
        verb: @http.Delete,
        max_request_bytes: 0,
        request_headers: None,
        response_headers: None,
      },
    ],
    auth => permitted.val && auth.grant_cid == grant_cid && auth.scope == scope,
  ).unwrap()
  let sends = Ref(0)
  let exchange : @credential_resource.NativeLocalCredentialExchange[String] = (
    request,
    current,
  ) => {
    guard current() &&
      request.grant_cid == grant_cid &&
      request.verb is @http.Delete &&
      request.body == b"" &&
      request.url == scope.resource_origin + path &&
      request.credential is SecretFile("installed-token") else {
      return Err(@effect.DefinitelyNotSent("changed original"))
    }
    let bounded = request.bounded_http_request(128)
    guard bounded.path == path &&
      bounded.verb.name() == "DELETE" &&
      bounded.headers == [("accept", "application/json")] else {
      return Err(@effect.DefinitelyNotSent("changed request projection"))
    }
    sends.val += 1
    Ok({ status: 204, body: b"", headers: [], })
  }
  let perform = async fn(
    next : @credential.LocalCredentialScope,
    body : Bytes,
  ) noraise {
    @credential_resource.observe_native_local_credential_exchange(
      service,
      grant,
      "delete-use",
      next,
      body,
      () => true,
      exchange,
    )
  }
  assert_true(perform(scope, b"") is Err(@effect.DefinitelyNotSent(_)))
  permitted.val = true
  assert_true(perform(scope, b"{}") is Err(@effect.DefinitelyNotSent(_)))
  assert_true(
    perform({ ..scope, request_method: "GET", }, b"")
    is Err(@effect.DefinitelyNotSent(_)),
  )
  assert_true(
    perform({ ..scope, request_path: path + "0", }, b"")
    is Err(@effect.DefinitelyNotSent(_)),
  )
  assert_eq(sends.val, 0)
  let response = perform(scope, b"").unwrap()
  assert_eq(response.status, 204)
  assert_eq(response.body, b"")
  assert_true(perform(scope, b"") is Err(@effect.PossiblySent(_)))
  assert_eq(sends.val, 1)
  let saved = @credential_resource.query_native_local_credential_use(
    service, grant, "delete-use", scope,
  ).unwrap()
  assert_eq(saved.use_cid, response.use_cid)
  assert_eq(saved.outcome, "succeeded")
  assert_eq(saved.status, Some(204))
}

///|
test "adopted SDK lends named Salesforce record write profiles" {
  let profile =
    #|{"accountConfigurationWire":"{}","connectorId":"crm-main","publicationPath":"/fixture/effect-publication.json","siteProfilePath":"/fixture/site.json","version":"actql-installed-salesforce-effect/0.1","writes":[{"resource":"Test_Record__c","kind":"update","fields":["Name"]}]}
  let registration = wire => {
    local_operator_http_effect_cursor(@utf8.encode(wire), (_, _) => true)
    .to_option()
    .map(selected_sdk_http_effect_profile)
  }
  assert_true(
    registration(profile) is Some(RegisteredProfile("salesforce", Some(_))),
  )
  let create = profile.replace(
    old="\"kind\":\"update\",\"fields\":[\"Name\"]",
    new="\"kind\":\"createFromResult\",\"sources\":[{\"target\":\"Name\",\"field\":\"id\",\"nullBehavior\":\"reject\"}]",
  )
  assert_true(
    registration(create) is Some(RegisteredProfile("salesforce", Some(_))),
  )
  let upsert = profile.replace(
    old="\"kind\":\"update\",\"fields\":[\"Name\"]",
    new="\"kind\":\"upsert\",\"fields\":[\"Name\"],\"key\":\"External_Key__c\"",
  )
  assert_true(
    registration(upsert) is Some(RegisteredProfile("salesforce", Some(_))),
  )
  for
    wire in [
      profile.replace(old="\"fields\":[\"Name\"]", new="\"fields\":[]"),
      profile.replace(old="\"update\"", new="\"upsert\""),
      upsert.replace(old="\"External_Key__c\"", new="\"\""),
    ] {
    assert_true(registration(wire) is Some(NoRegisteredProfile))
  }
  let unbound_source = profile.replace(
    old="actql-installed-salesforce-effect/0.1",
    new="actql-installed-hubspot-effect/0.1",
  )
  assert_true(registration(unbound_source) is Some(MissingLinkedSource))
}

///|
test "registered Effect target checks only borrow the exact declared resource and exchange" {
  let declaration : @connector_io.Request = {
    operation: "provider:subject:read",
    verb: Post,
    path: "/subject",
    headers: [],
    response_headers: [],
    body: b"",
    max_request_bytes: 128,
    max_response_bytes: 128,
  }
  let request : NativeOperatorEffectHttpRequest = {
    operation: declaration.operation,
    verb: declaration.verb.name(),
    path: declaration.path,
    body: "{}",
  }
  let authorized = registered_declared_target_read_matches
  let target = RowCheck(0, checks_target=true)
  let declared = Some(("subject", declaration))
  assert_true(authorized(target, "subject", request, declared))
  assert_false(authorized(target, "subject", request, None))
  assert_false(authorized(target, "other", request, declared))
  assert_false(authorized(MemberCheck(0), "subject", request, declared))
  assert_false(
    authorized(RowCheck(0, checks_target=false), "subject", request, declared),
  )
  assert_false(
    authorized(
      target,
      "subject",
      { ..request, operation: "provider:write", },
      declared,
    ),
  )
  assert_false(
    authorized(target, "subject", { ..request, path: "/other", }, declared),
  )
  assert_false(
    authorized(target, "subject", { ..request, verb: "GET", }, declared),
  )
}

///|
test "registered Effect keeps its original binding with Host-owned credential fields" {
  let site = local_operator_http_effect_cursor(
    @utf8.encode(
      (
        #|{"credentialAuthorityId":"authority","credentialKeyId":"key","credentialPrivateKeyPath":"/test/key","environment":"prod","journalRoot":"/test/journal","namespaceId":"e\u0301東京","siteGeneration":17,"siteKey":"published"}
      ),
    ),
    (_, _) => true,
  ).unwrap()
  let credentials = @credential.InstalledCredentialSite::admit(
    @decode.open_object(site).unwrap(),
    path => path.has_prefix("/"),
  ).unwrap()
  let provider : Map[String, Json] = {
    "version": "actql-installed-test-effect-binding/0.1",
    "contextCid": Json("sha256:" + "a".repeat(64)),
    "apiOrigin": "https://api.example.test",
    "repository": { "id": 9007199254740991, "node_id": "R_original" },
    "owner": Json("café"),
    "repo": "hello",
  }
  let expected = Some(
    "sha256:b62bcd9bfc8cd4af7b79fcfdcf1ff5822923c4c36a93f696eaa5b4ba21041e91",
  )
  assert_eq(native_registered_site_binding_cid(provider, credentials), expected)
  assert_false(provider.contains("credentialKeyId"))
  provider["credentialKeyId"] = "other"
  assert_eq(native_registered_site_binding_cid(provider, credentials), None)
}

///|
test "linked HTTP Effect borrows the adopted Source Site and connection" {
  let source_wire =
    #|{"version":"actql-installed-hubspot-source/0.1","connectorId":"crm","accountConfigurationWire":"{}"}
  let site_wire =
    #|{"version":"actql-installed-hubspot-site/0.1","apiOrigin":"https://hubspot.example","credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/fixture/key","namespaceId":"test","environment":"test","siteKey":"site","siteGeneration":1,"journalRoot":"/fixture/journal","tokenEnvironment":"HUBSPOT_FIXTURE"}
  let cursor = wire => {
    local_operator_http_effect_cursor(@utf8.encode(wire), (_, _) => true).unwrap()
  }
  let source = cursor(source_wire)
  let site = cursor(site_wire)
  let selected = select_local_linked_effect_http_site(
    "hubspot", "crm", source, site,
  ).unwrap()
  assert_eq(selected.origin, "https://hubspot.example")
  assert_eq(selected.authority, "issuer")
  assert_eq(selected.connection, "hubspot:crm")
  assert_eq(selected.credential_environment, "HUBSPOT_FIXTURE")
  assert_true(registered_effect_profile_account_matches(source, b"{}"))
  assert_false(registered_effect_profile_account_matches(source, b"{ }"))
  assert_true(
    select_local_linked_effect_http_site("github", "crm", source, site)
    is Err(InvalidInput),
  )
  let foreign_site = cursor(
    site_wire.replace(
      old="actql-installed-hubspot-site/0.1",
      new="actql-installed-github-site/0.1",
    ),
  )
  assert_true(
    select_local_linked_effect_http_site("hubspot", "crm", source, foreign_site)
    is Err(HttpSourceConfiguration(Site)),
  )
  let dual_credentials = cursor(
    site_wire.replace(
      old="\"tokenEnvironment\":\"HUBSPOT_FIXTURE\"",
      new="\"tokenEnvironment\":\"HUBSPOT_FIXTURE\",\"credentialSecretPath\":\"/fixture/other\"",
    ),
  )
  assert_true(
    select_local_linked_effect_http_site(
      "hubspot", "crm", source, dual_credentials,
    )
    is Err(HttpSourceConfiguration(Site)),
  )
}

///|
test "Source checks keep the selected publication with its original Read even when no Mapping is visible" {
  let environment = preparation_environment()
  let first = NativeLocalReadMetadata::{ retained: 0L, }
  let other = NativeLocalReadMetadata::{ retained: 0L, }
  let checked = empty_registered_effect_check(
    environment,
    environment,
    Some((first, NoPublishedSites)),
  )
  let unrelated = empty_registered_effect_check(
    environment,
    environment,
    Some((other, NoPublishedSites)),
  )
  let unchecked = NativeLocalRegisteredEffectCheck::without_mappings(
    environment,
  )
  assert_true(
    unrelated.sites_for_source_read(Some(other)) is Ok(NoPublishedSites),
  )
  assert_true(
    checked.sites_for_source_read(Some(first)) is Ok(NoPublishedSites),
  )
  assert_true(unrelated.sites_for_source_read(Some(first)) is Err(CustodyLost))
  assert_true(checked.sites_for_source_read(None) is Err(CustodyLost))
  assert_true(unchecked.sites_for_source_read(Some(first)) is Err(CustodyLost))
  assert_true(
    checked.sites_for_source_read(Some(first)) is Ok(NoPublishedSites),
  )
}

///|
test "published HTTP Effect borrows its Site and exact Account before provider projection" {
  let decode = wire => {
    local_operator_http_effect_cursor(@utf8.encode(wire), (_, _) => true).unwrap()
  }
  let profile = decode(
    (
      #|{"version":"fixture-effect/0.1","connectorId":"crm","siteProfilePath":"/install/site.json","publicationPath":"/install/publication.json","accountConfigurationWire":"{\"account\":\"original\"}","writes":[{"resource":"Account","kind":"update","fields":["Name"]}]}
    ),
  )
  assert_true(
    registered_effect_profile_account_matches(
      profile, b"{\"account\":\"original\"}",
    ),
  )
  assert_false(
    registered_effect_profile_account_matches(
      profile, b"{\"account\": \"original\"}",
    ),
  )
  assert_false(
    registered_effect_profile_account_matches(
      profile, b"{\"account\":\"other\"}",
    ),
  )
  let source : @http_sources.InstalledHttpSourceRegistration = {
    name: "service",
    site_version: "fixture-site/0.1",
    site_fields: ["tenant", "revision"],
    connection: SiteField("tenant"),
    keyless_resource: None,
    selected_files: None,
    project_profile_parameters: [],
    reader: Custom(Configured, (_, _) => Err(Profile)),
    publication_profile_fields: [],
    publication: None,
  }
  let site =
    #|{"version":"fixture-site/0.1","apiOrigin":"https://example.invalid","revision":"revision-a","credentialAuthorityId":"issuer-a","credentialKeyId":"fixture-key","credentialPrivateKeyPath":"/install/key","environment":"test","journalRoot":"/install/journal","namespaceId":"namespace-a","tenant":"tenant-a","siteGeneration":1,"siteKey":"service-site","resourceClassifications":{"Account":"internal"}}
  let admitted = admit_local_registered_effect_site(
    source,
    "crm",
    profile,
    decode(site),
  ).unwrap()
  assert_eq(admitted.connection, "service:tenant-a")
  assert_eq(admitted.site.origin, "https://example.invalid")
  assert_eq(admitted.site.credential.issuer, "issuer-a")
  assert_true(admitted.site.secret is Resolver)
  assert_eq(admitted.fields.length(), 2)
  assert_false(admitted.fields.contains("credentialPrivateKeyPath"))
  assert_false(admitted.fields.contains("credentialAuthorityId"))
  let publication = admitted.publication_site("operator")
  assert_eq(publication.principal, "operator")
  assert_eq(
    publication.original.resource_classification("Account"),
    admitted.site.resource_classification("Account"),
  )
  assert_true(
    publication.original.resource_classification("Account")
    is @environment.Internal,
  )
  assert_true(
    publication.original.resource_classification("Other")
    is @environment.Unknown,
  )
  let matches = wire => {
    let other = admit_local_registered_effect_site(
      source,
      "crm",
      profile,
      decode(wire),
    ).unwrap()
    admitted.matches_source(other.site, other.fields, other.connection)
  }
  assert_true(matches(site.replace(old=",", new=", ")))
  for
    (current, foreign) in [
      ("revision-a", "revision-b"),
      ("issuer-a", "issuer-b"),
      ("tenant-a", "tenant-b"),
      ("service-site", "other-site"),
      ("fixture-key", "other-key"),
      ("/install/key", "/install/other"),
    ] {
    assert_false(matches(site.replace(old=current, new=foreign)))
  }
  let legacy = site.replace(old="\"apiOrigin\"", new="\"instanceOrigin\"")
  let both = "{\"instanceOrigin\":\"https://example.invalid\"," +
    site[1:].to_owned()
  for wire in [legacy, both] {
    assert_true(
      admit_local_registered_effect_site(source, "crm", profile, decode(wire))
      is Err(HttpSourceConfiguration(_)),
    )
  }
}

///|
test "published Source and Effect compare typed Site fields without lending a port" {
  let source = @http_sources.installed_http_source_registration(
    @http_sources.installed_http_source_profile_version("sheets"),
  ).unwrap()
  let decode = wire => {
    local_operator_http_effect_cursor(@utf8.encode(wire), (_, _) => true).unwrap()
  }
  let profile = decode("{}")
  let admit = wire => {
    admit_local_registered_effect_site(
      source,
      "sheet-book",
      profile,
      decode(wire),
    ).unwrap()
  }
  let columns =
    #|[{"name":"text","nullable":false,"type":"string"},{"name":"amount","nullable":true,"type":"number"}]
  let reversed =
    #|[{"name":"amount","nullable":true,"type":"number"},{"name":"text","nullable":false,"type":"string"}]
  let grid =
    #|{"endColumn":2,"endRow":4,"sheetId":0,"startColumn":0,"startRow":0}
  let reordered =
    #|{"sheetId":0,"startColumn":0,"endColumn":2,"endRow":4,"startRow":0}
  let wire =
    #|{"version":"actql-installed-sheets-site/0.1","apiOrigin":"https://sheet.example:8443","credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/install/key","environment":"test","journalRoot":"/install/journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"sheet-site","spreadsheetId":"book","appendSheetId":7,"gridRange":GRID,"columns":COLUMNS}
  let site = wire
    .replace(old="GRID", new=grid)
    .replace(old="COLUMNS", new=columns)
  let effect = admit(site)
  let matches = body => {
    let read = admit(body)
    effect.matches_source(read.site, read.fields, read.connection)
  }
  assert_true(matches(site))
  assert_true(matches(site.replace(old=grid, new=reordered)))
  for
    (before, after) in [
      (
        grid, "{\"endColumn\":2,\"endRow\":5,\"sheetId\":0,\"startColumn\":0,\"startRow\":0}",
      ),
      (
        grid, "{\"endColumn\":2,\"endRow\":4,\"sheetId\":0,\"startColumn\":0,\"other\":0}",
      ),
      ("\"siteGeneration\":1", "\"siteGeneration\":2"),
      (grid, "null"),
      (columns, reversed),
      (columns, "[]"),
      ("false", "true"),
      ("false", "\"false\""),
      ("\"appendSheetId\":7", "\"appendSheetId\":8"),
      ("\"appendSheetId\":7", "\"appendSheetId\":\"7\""),
    ] {
    assert_false(matches(site.replace(old=before, new=after)))
  }
}

///|
test "registered HTTP body reserves its encoding before grant even on a zero-byte wire" {
  let charges = []
  let fund = (retained, execution, placement) => {
    charges.push((retained, execution, placement))
    Ok(())
  }
  let empty = registered_effect_http_body("", 0, Some(fund)).unwrap()
  assert_eq(empty.length(), 0)
  assert_eq(charges.length(), 1)
  let (retained, execution, placement) = charges[0]
  assert_true(retained > 0L && execution >= retained)
  assert_true(@resources.valid_working_placement(placement))
  assert_eq(placement, @resources.managed_byte_buffer_placement(0L))
  assert_true(
    registered_effect_http_body("x", 0, Some(fund)) is Err(CapacityExceeded),
  )
  assert_true(
    registered_effect_http_body("é", 1, Some(fund)) is Err(CapacityExceeded),
  )
  assert_eq(charges.length(), 1)
  assert_eq(
    registered_effect_http_body("é", 2, Some(fund)).unwrap(),
    b"\xc3\xa9",
  )
  assert_eq(charges.length(), 2)
  assert_true(charges[1].0 > retained && charges[1].1 > execution)
  assert_eq(charges[1].2, @resources.managed_byte_buffer_placement(2L))
  assert_true(registered_effect_http_body("", 0, None) is Err(CapacityExceeded))
  assert_true(
    registered_effect_http_body("", 0, Some((_, _, _) => Err(CapacityExceeded)))
    is Err(CapacityExceeded),
  )
  assert_true(
    registered_effect_http_body("x", 1, Some((_, _, _) => Err(CustodyLost)))
    is Err(CustodyLost),
  )
}

///|
async test "registered GET retains the exact query under its path-only Local grant" {
  let (database, cleanup) = open_test_pinned_journal("registered-read-query")
  defer cleanup()
  let cid = "sha256:" + "a".repeat(64)
  let origin = "https://provider.test"
  let path = "/v1/files/source%3Fitem"
  let original = path + "?fields=title%2Crows&alt=json"
  let changed = path + "?fields=title%2Crows&alt=media"
  let selected = @connector_io.credential_request_target(original).unwrap()
  assert_eq(selected.path(), path)
  let body_cid = @credential.local_credential_request_body_cid(b"").unwrap()
  let request : NativeOperatorEffectHttpRequest = {
    operation: "fixture:grid:read",
    verb: "GET",
    path: original,
    body: "",
  }
  let check = fn(target : String) {
    registered_effect_check_request_cid(
      cid,
      "original-host",
      1L,
      cid,
      origin,
      { ..request, path: target, },
      body_cid,
      MemberCheck(0),
    ).unwrap()
  }
  let request_cid = check(original)
  assert_not_eq(request_cid, check(changed))
  assert_not_eq(request_cid, check(path))
  let scope : @credential.LocalCredentialScope = {
    account_configuration_cid: cid,
    account_id: "operator",
    attempt_id: request_cid,
    authority_scope_cid: cid,
    connector_registration: "fixture",
    connector_revision: "fixture/0.1",
    fence_claimant: "original-host",
    fence_generation: 1L,
    fence_intent_cid: cid,
    host_adoption_cid: cid,
    operation: request.operation,
    operation_occurrence_cid: request_cid,
    principal: "operator",
    request_body_cid: body_cid,
    request_cid,
    request_method: "GET",
    request_path: path,
    resource_origin: origin,
    run_invocation_cid: cid,
    submission_scope_cid: cid,
    unit_definition_cid: cid,
  }
  let grant = @credential.prepare_local_credential_grant(
    "local-authority", scope, 2000000000000L, 1,
  ).unwrap()
  assert_true(
    @credential.prepare_local_credential_grant(
      "local-authority",
      { ..scope, request_path: original, },
      2000000000000L,
      1,
    )
    is Err(InvalidCredentialGrant),
  )
  let cid = @credential.local_credential_grant_cid(grant)
  let install = fn(target : String, chosen : @credential.LocalCredentialGrant) {
    let expected = @credential.local_credential_grant_cid(chosen)
    let bound = @credential.local_credential_grant_scope(chosen)
    @credential_resource.install_native_local_credential_exchange_service(
      database,
      [
        {
          resource_origin: origin,
          operation: request.operation,
          path: target,
          credential: SecretFile("installed-token"),
          verb: @http.Get,
          max_request_bytes: 0,
          request_headers: None,
          response_headers: None,
        },
      ],
      auth => auth.grant_cid == expected && auth.scope == bound,
    ).unwrap()
  }
  let service = install(original, grant)
  let sends = Ref(0)
  let exchange : @credential_resource.NativeLocalCredentialExchange[String] = (
    physical,
    current,
  ) => {
    sends.val += 1
    guard current() &&
      physical.grant_cid == cid &&
      physical.local_scope == Some(scope) &&
      physical.operation == request.operation &&
      physical.verb is @http.Get &&
      physical.url == origin + original &&
      physical.bounded_http_request(128).path == original &&
      physical.body.is_empty() else {
      return Err(@effect.DefinitelyNotSent("changed original"))
    }
    Ok({ status: 200, body: b"{}", headers: [], })
  }
  let perform = async fn(
    next : @credential.LocalCredentialScope,
    target : String,
  ) noraise {
    @credential_resource.observe_native_local_credential_exchange(
      service,
      grant,
      request_cid,
      next,
      b"",
      () => true,
      exchange,
      exact_read=@connector_io.credential_request_target(target).unwrap(),
    )
  }
  for
    target in [path, changed, original + "&alt=json", "/elsewhere?fields=title"] {
    assert_true(perform(scope, target) is Err(@effect.DefinitelyNotSent(_)))
  }
  for
    foreign in [
      { ..scope, resource_origin: "https://foreign.test", },
      { ..scope, request_path: "/elsewhere", },
      { ..scope, operation: "another:read", },
      { ..scope, request_cid: check(changed), },
    ] {
    assert_true(perform(foreign, original) is Err(@effect.DefinitelyNotSent(_)))
  }
  // Even a valid grant for a different path must stop before the physical
  // callback when its query and operation match the registered GET.
  let elsewhere = { ..scope, request_path: "/elsewhere", }
  let other = @credential.prepare_local_credential_grant(
    "local-authority", elsewhere, 2000000000000L, 1,
  ).unwrap()
  assert_true(
    @credential_resource.observe_native_local_credential_exchange(
      install(original, other),
      other,
      request_cid,
      elsewhere,
      b"",
      () => true,
      exchange,
      exact_read=selected,
    )
    is Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied))),
  )
  assert_eq(sends.val, 0)
  let response = perform(scope, original).unwrap()
  assert_eq(response.status, 200)
  assert_true(perform(scope, original) is Err(@effect.PossiblySent(_)))
  assert_true(
    @credential_resource.query_native_local_credential_use(
      install(changed, grant),
      grant,
      request_cid,
      scope,
    )
    is Err(Journal(Collision)),
  )
  let restored = @credential_resource.query_native_local_credential_use(
    install(original, grant),
    grant,
    request_cid,
    scope,
  ).unwrap()
  assert_eq(restored.use_cid, response.use_cid)
  assert_eq(restored.outcome, "succeeded")
  assert_eq(sends.val, 1)
}
