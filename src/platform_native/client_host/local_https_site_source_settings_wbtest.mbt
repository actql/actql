///|
test "HTTPS Site configuration retains its provider wire and needs its selected Site document" {
  let profile = "{ \"version\": \"actql-installed-notion-source/0.1\" }"
  let body = Json::object({
    "version": "actql-config/0.1",
    "native": {
      "source": {
        "kind": "https_site",
        "profile_wire": Json::string(profile),
        "site_file": "notion-site.json",
      },
    },
  }).stringify()
  let original = @utf8.encode(body)
  let source = admit_native_local_source_original("source.json", original)
  guard source.profile is SiteProfile(site) else {
    fail("selected HTTPS Site original")
  }
  assert_eq(site.sites[0].profile_wire, profile)
  assert_eq(
    site.sites[0].profile_version,
    Some("actql-installed-notion-source/0.1"),
  )
  assert_eq(source.original_configuration(), ("source.json", original))
  assert_true(source.site_file_is_selected(["notion-site.json"]))
  assert_false(source.site_file_is_selected(["foreign-site.json"]))
}

///|
test "adopted HTTPS Source settings enforce their exact byte and JSON bounds" {
  let configuration = (profile : String) => {
    Json::object({
      "version": "actql-config/0.1",
      "native": {
        "source": {
          "kind": "https_site",
          "profile_wire": Json::string(profile),
          "site_file": "site.json",
        },
      },
    }).stringify()
  }
  let body = configuration("{\"version\":\"actql-test-source/0.1\"}")
  let original = body + " ".repeat(65536 - body.length())
  let bytes = @utf8.encode(original)
  assert_eq(bytes.length(), 65536)
  let source = admit_native_local_source_original("source.json", bytes)
  assert_eq(source.original_configuration(), ("source.json", bytes))
  let funded_single = try {
    admit_native_local_source_original(
      "source.json",
      @utf8.encode(original + " "),
      funding=(_, _) => true,
    )
    |> ignore
    "accepted"
  } catch {
    NativeLocalOperatorSettingsIssue(issue) => issue
  }
  assert_eq(funded_single, "LocalSourceConfigurationByteLimit")
  for
    (wire, expected) in [
      (original + " ", "LocalSourceConfigurationByteLimit"),
      ("", "LocalInputNotAdmitted"),
      (configuration(""), "InvalidLocalSourceInstallation"),
      (configuration("{\"version\":"), "LocalInputNotAdmitted"),
    ] {
    let actual = try {
      admit_native_local_source_original("source.json", @utf8.encode(wire))
      |> ignore
      "accepted"
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    }
    assert_eq(actual, expected)
  }
}

///|
test "HTTPS Site configuration rejects paths and reserved originals" {
  for
    name in [
      "/tmp/site.json", "../site.json", "elsewhere/site.json", "source.json", "host.json",
    ] {
    let body = Json::object({
      "version": "actql-config/0.1",
      "native": {
        "source": {
          "kind": "https_site",
          "profile_wire": "{}",
          "site_file": Json::string(name),
        },
      },
    }).stringify()
    let refused = Ok(
      admit_native_local_source_installation("source.json", body),
    ) catch {
      issue => Err(issue)
    }
    assert_true(
      refused
      is Err(
        NativeLocalOperatorSettingsIssue(
          "InvalidLocalHttpsSiteSourceInstallation",
        ),
      ),
    )
  }
}

///|
test "adopted HTTPS Site aliases lower SQL against the same checking Catalog" {
  let declaration = relation_snapshot_fixture_declaration()
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let view = declaration.views[0]
  for source_ref in [view.source_ref, "connector://uninstalled/main/records#v"] {
    let profile : Json = {
      "name": "日本語",
      "queryAliases": [
        {
          "name": "fixture.records",
          "sourceRef": Json::string(source_ref),
          "sourceViewContractCid": Json::string(view.view_cid),
          "schemaContractCid": Json::string(view.carrier_schema_cid),
        },
      ],
    }
    let selected : Json = {
      "version": "actql-config/0.1",
      "native": {
        "source": {
          "kind": "https_site",
          "profile_wire": Json::string(profile.stringify()),
          "site_file": "site.json",
        },
      },
    }
    let publish = fn(text : String) raise {
      let original = admit_native_local_source_original(
        "source.json",
        @utf8.encode(text),
      )
      guard original.profile is SiteProfile(_) else {
        fail("adopted HTTPS Site")
      }
      let publication = native_local_request_source_publication(
        environment,
        None,
        installed=Some({ originals: [original], row_read_bindings: None, }),
      )
      (original, publication)
    }
    let text = selected.stringify()
    let (original, publication) = publish(text)
    if source_ref == view.source_ref {
      let (prepared, body) = publication.unwrap()
      let (changed, changed_publication) = publish(
        text.replace(old="fixture.records", new="fixture.entries"),
      )
      let (_, changed_body) = changed_publication.unwrap()
      assert_true(
        @source_publication.prepared_published_query_environment_publication_matches(
          prepared, environment, body,
        ),
      )
      assert_false(
        @source_publication.prepared_published_query_environment_publication_matches(
          prepared, environment, changed_body,
        ),
      )
      // Keep the file generation and length fixed to isolate the alias bytes.
      let crypto = epoch_test_crypto()
      let manifest_cid = fn(source : NativeLocalSourceInstallation) {
        let (name, bytes) = source.original_configuration()
        let file = select_native_local_configuration_file(
          name,
          bytes,
          {
            device: 1UL,
            inode: 2UL,
            size: @utf8.encode(text).length().to_int64(),
          },
          crypto,
        ).unwrap()
        let settings = @host.prepare_client_local_journal_settings_original(
          [file.original],
          None,
        ).unwrap()
        local_adoption_digest(crypto, settings.manifest()).unwrap()
      }
      assert_true(manifest_cid(original) != manifest_cid(changed))
      let (lowered, _) = @source_publication.lower_prepared_published_query(
        prepared,
        environment,
        "SELECT id FROM fixture.records",
        @frontend.Sql,
        None,
      ).unwrap()
      assert_true(lowered.program is Some(_))
    } else {
      assert_true(publication is Err(Publication(_)))
    }
  }
}

///|
let installed_source_inventory_profile_version : String = "actql-installed-github-source/0.1"

///|
test "adopted HTTPS inventory retains both exact Site selections" {
  let selection = (connector : String, file : String) => {
    let provider : Json = {
      "version": Json::string(installed_source_inventory_profile_version),
      "connectorId": Json::string(connector),
    }
    let site_selection : Json = {
      "site_file": Json::string(file),
      "profile_wire": Json::string(provider.stringify()),
    }
    site_selection
  }
  let first = selection("gh-hello", "github-site.json")
  let second = selection("gh-copy", "github-site-copy.json")
  let configured = (sites : Array[Json]) => {
    let body : Json = {
      "version": "actql-config/0.1",
      "native": {
        "source": { "kind": "https_site", "sites": Json::array(sites) },
      },
    }
    body.stringify()
  }
  let wire = @utf8.encode(configured([first, second]))
  let original = admit_native_local_source_original("source.json", wire)
  guard original.profile is SiteProfile(site) else {
    fail("selected HTTPS Site inventory")
  }
  assert_eq(original.original_configuration(), ("source.json", wire))
  assert_eq(site.sites.map(site_selection => site_selection.connector_id), [
    Some("gh-hello"),
    Some("gh-copy"),
  ])
  assert_eq(site.sites.map(site_selection => site_selection.profile_version), [
    Some(installed_source_inventory_profile_version),
    Some(installed_source_inventory_profile_version),
  ])
  assert_false(original.site_file_is_selected(["github-site.json"]))
  assert_false(original.site_file_is_selected(["github-site-copy.json"]))
  assert_true(
    original.site_file_is_selected(["github-site-copy.json", "github-site.json"]),
  )
  let operator : Json = {
    "account_config": "account.json",
    "version": "actql-config/0.1",
    "native": {
      "local": {
        "account_id": "operator",
        "principal": "operator",
        "connection": "cli",
        "state_parent": "/test/local",
        "state_name": "state",
        "managed_root": "/test/local",
        "sqlite_library": "/test/libsqlite.dylib",
        "signature_library": "/test/libcrypto.dylib",
        "submission_ttl_ms": 60000,
        "journal_record_limit": 8,
        "journal_snapshot_bytes": 8388608,
        "installation_files": [
          "github-site-copy.json", "github-site.json", "profile.json", "read-installation.json",
          "retention.json", "run-installation.json", "runtime.json", "store.json",
        ],
        "source_file": "config.json",
      },
      "source": { "kind": "https_site", "sites": [first, second] },
    },
  }
  let operator_text = operator.stringify()
  let settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, operator_text),
  )
  let files = settings.selected_configuration_names(
    "config.json", "environment.json",
  )
  assert_eq(files.length(), 10)
  let mixed = operator_text
    .replace(
      old="\"source_file\":\"config.json\"",
      new="\"source_file\":\"source-installation.json\"",
    )
    .replace(
      old="\"github-site-copy.json\",\"github-site.json\"",
      new="\"github-site.json\",\"source-installation.json\"",
    )
    .replace(
      old=Json::array([first, second]).stringify(),
      new=Json::array([first]).stringify(),
    )
  let mixed_settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, mixed),
  )
  assert_eq(mixed_settings.source_configurations, [
    "source-installation.json", "config.json",
  ])
  let mixed_files = mixed_settings.selected_configuration_names(
    "config.json", "environment.json",
  )
  assert_eq(mixed_files.length(), files.length())
  assert_true(mixed_files.contains("source-installation.json"))
  assert_true(mixed_files.contains("github-site.json"))
  let file : Json = {
    "kind": "declared_file",
    "connections": "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"files\":{\"connector\":\"local-file\"}}}",
    "catalog": "{\"connections\":{\"files\":{}}}",
    "data_file": "/test/local/source/files.json",
  }
  let file_document : Json = {
    "version": "actql-config/0.1",
    "native": { "source": file },
  }
  let file_bytes = @utf8.encode(file_document.stringify())
  let operator_bytes = @utf8.encode(mixed)
  let combined = mixed_settings.admit_source_originals("config.json", name => {
    if name == "config.json" {
      operator_bytes
    } else {
      file_bytes
    }
  })
  assert_eq(combined.configuration_originals(), [
    ("source-installation.json", file_bytes),
    ("config.json", operator_bytes),
  ])
  let inline_site : Json = { "kind": "https_site", "sites": [first] }
  let reversed = mixed.replace(
    old=inline_site.stringify(),
    new=file.stringify(),
  )
  let reversed_settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, reversed),
  )
  let combined = reversed_settings.admit_source_originals("config.json", name => {
    if name == "config.json" {
      @utf8.encode(reversed)
    } else {
      @utf8.encode(configured([first]))
    }
  })
  assert_true(
    combined.declared_file() is Some(file) && file.name == "config.json",
  )
  assert_true(
    combined.https_site() is Some(site) &&
    site.name == "source-installation.json",
  )
  // The same adopted pair must not bind a File-only Model to the
  // unselected primary document. Effects keep the installation binding.
  let selected : NativeLocalModelSource = {
    declarations: Some(native_local_project_file_sources([], None)),
    site: None,
    resident: None,
    project: None,
  }
  assert_eq(
    combined.model_approval_configuration(reversed_settings, Some(selected)),
    Some(("config.json", @utf8.encode(reversed))),
  )
  assert_eq(
    combined.model_approval_configuration(reversed_settings, None),
    Some(("source-installation.json", @utf8.encode(configured([first])))),
  )
  assert_true(
    combined.model_approval_configuration(
      reversed_settings,
      Some({ ..selected, declarations: None, }),
    )
    is None,
  )
  assert_true(
    combined.model_approval_configuration(
      {
        ..reversed_settings,
        source_configurations: ["config.json", "source-installation.json"],
      },
      Some(selected),
    )
    is None,
  )
  let missing = mixed.replace(
    old="\"source_file\":\"source-installation.json\"",
    new="\"source_file\":\"missing.json\"",
  )
  assert_eq(
    try {
      admit_native_local_operator_settings(
        native_local_operator_settings_cursor(None, missing),
      )
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    },
    "LocalSourceOriginalNotSelected",
  )
  let operator_wire = @utf8.encode(operator_text)
  let inline = admit_native_local_source_original(
    "config.json",
    operator_wire,
    operator_configuration=true,
  )
  guard inline.profile is SiteProfile(inline_site) else {
    fail("operator-selected HTTPS Site inventory")
  }
  assert_eq(inline.original_configuration(), ("config.json", operator_wire))
  assert_eq(
    inline_site.sites.map(site => site.profile_wire),
    site.sites.map(site => site.profile_wire),
  )
  assert_eq(inline_site.sites.map(site => site.site_file), [
    "github-site.json", "github-site-copy.json",
  ])
  assert_false(inline.site_file_is_selected(["github-site.json"]))
  assert_true(inline.site_file_is_selected(settings.installation_files))
  for
    invalid in [
      configured([]),
      configured([first, selection("gh-copy", "host.json")]),
    ] {
    let refused = Ok(
      admit_native_local_source_installation("source.json", invalid),
    ) catch {
      issue => Err(issue)
    }
    assert_true(
      refused
      is Err(
        NativeLocalOperatorSettingsIssue(
          "InvalidLocalHttpsSiteSourceInstallation",
        ),
      ),
    )
  }
}
