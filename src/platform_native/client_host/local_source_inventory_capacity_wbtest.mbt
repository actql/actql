///|
test "Adopted HTTPS inventory retains each Site's own bounds past 128 selections" {
  let files = Array::makei(129, index => "site-" + index.to_string() + ".json")
  let selections = Array::makei(files.length(), index => {
    let rows = if index == 128 { 7 } else { 2 }
    let pages = if index == 128 { 3 } else { 1 }
    let profile : Json = {
      "version": Json::string(installed_source_inventory_profile_version),
      "connectorId": Json::string("gh-inventory-" + index.to_string()),
      "limits": {
        "maxResponseBytes": 8192,
        "maxNodes": 2000,
        "maxDepth": 20,
        "maxRows": Json::number(rows.to_double()),
        "maxPages": Json::number(pages.to_double()),
        "maxRequests": 5,
        "perPage": 8,
        "maxTotalResponseBytes": 40960,
        "maxRequestBytes": 4096,
        "maxValueNodes": 1000,
        "maxValueTextBytes": 0,
        "maxDeclarationBytes": 20000,
        "maxDeclarationNodes": 2000,
      },
    }
    Json::object({
      "site_file": Json::string(files[index]),
      "profile_wire": Json::string(profile.stringify()),
    })
  })
  let configuration : Json = {
    "version": "actql-config/0.1",
    "native": {
      "source": { "kind": "https_site", "sites": Json::array(selections) },
    },
  }
  let original = admit_native_local_source_original(
    "source.json",
    @utf8.encode(configuration.stringify()),
  )
  guard original is HttpsSite(inventory) else {
    fail("Expected the adopted Site inventory")
  }
  assert_eq(inventory.sites.map(site => site.site_file), files)
  assert_true(original.site_file_is_selected(files))
  let missing = files.copy()
  missing.pop().unwrap() |> ignore
  assert_false(original.site_file_is_selected(missing))
  for index, selected in inventory.sites {
    let profile = @local.installed_http_source_profile(
      native_local_operator_settings_cursor(None, selected.profile_wire),
    )
    let bounds = native_local_http_source_budget(profile.dimensions.unwrap(), 1).bounds
    assert_eq(bounds.max_rows, if index == 128 { 7 } else { 2 })
    assert_eq(bounds.max_pages, if index == 128 { 3 } else { 1 })
  }
}
