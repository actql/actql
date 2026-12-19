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
