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
  guard source is HttpsSite(site) else { fail("selected HTTPS Site original") }
  assert_eq(site.profile_wire, profile)
  assert_eq(site.registration, Some("notion"))
  assert_eq(source.original_configuration(), ("source.json", original))
  assert_true(source.site_file_is_selected(["notion-site.json"]))
  assert_false(source.site_file_is_selected(["foreign-site.json"]))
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
    guard admit_native_local_source_original(
        "source.json",
        @utf8.encode(selected.stringify()),
      )
      is HttpsSite(site) else {
      fail("adopted HTTPS Site")
    }
    let publication = native_local_https_site_source_publication(
      environment, site,
    )
    if source_ref == view.source_ref {
      let (prepared, _) = publication.unwrap()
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
