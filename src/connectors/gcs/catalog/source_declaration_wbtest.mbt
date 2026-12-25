///|
test "GCS original Catalog keeps the published listing/content identity and exact locator spelling" {
  let limits : GcsSourceReadLimits = {
    listing_items: 3,
    examined_items: 9,
    pages: 4,
    attempts: 4,
    listing_bytes: 32768,
    duration_ms: 10000,
    path_bytes: 1024,
    page_bytes: 8192,
    page_items: 9,
    request_bytes: 4096,
    content_bytes: 4096,
  }
  let scope : GcsSourceScope = {
    connector: "storage",
    project: "fixture-project",
    bucket: "actql-fixture",
    prefix: "test/e\u0301/",
    media_type: "application/pdf",
  }
  let original = restore_gcs_read_catalog(scope, limits, false, (_, _) => true).unwrap()
  assert_eq(
    original.declaration.catalog_cid,
    "sha256:8f89f35c41829a021e74d721c0be3fb6b8512fb8fdc10e2647abc1c66eafc5cf",
  )
  let path = "test/e\u0301/readme.pdf"
  let resource = original.file_reference(path).unwrap()
  let keyed : @reader.KeyedFileContentKey = {
    resource,
    version: "9007199254740993",
  }
  assert_true(original.check_file_locator(keyed, path))
  assert_false(original.check_file_locator(keyed, "test/e\u0301/other.pdf"))
  assert_false(original.check_file_locator(keyed, "test/é/readme.pdf"))
  assert_false(
    original.check_file_locator({ ..keyed, version: "not-a-generation", }, path),
  )
  let with_upload = restore_gcs_read_catalog(scope, limits, true, (_, _) => true).unwrap()
  assert_eq(
    with_upload.declaration.catalog_cid,
    "sha256:d16a7f74af76e51f2bed4b5e624d5429d66a4d88632b015808b3d8dc0e64ee86",
  )
  assert_eq(
    with_upload.catalog_cid,
    "sha256:8ecd5b2bbf9f77ec23cc68e99362e8e896d7d3d5d50f164225e513aeb4187395",
  )
  assert_false(with_upload.check_file_locator(keyed, path))
  let installation = "sha256:" + "a".repeat(64)
  assert_true(
    original.prepare_upload_collection(installation, (_, _) => true) is None,
  )
  assert_true(
    with_upload.prepare_upload_collection(installation, (_, _) => false) is None,
  )
  let collection = with_upload
    .prepare_upload_collection(installation, (_, _) => true)
    .unwrap()
  assert_eq(
    object_collection_identity_cid(collection.binding),
    "sha256:d456e25d1d2a07499d9db78c5ed926b321dc6150977c6b31cda0b07dbbe3eb7b",
  )
  assert_eq(
    @sha.hex(@utf8.encode(collection.mapping)),
    "b02e0d4bb4c8f968ee693c62a9495b90178d54fe7ea9073a22860ba96008ea3a",
  )
  let published = with_upload.file_reference(path).unwrap()
  assert_true(
    published is Object(fields) &&
    fields.get("boundary_cid") == Some(Json(with_upload.catalog_cid)),
  )
  assert_true(
    with_upload.check_file_locator({ ..keyed, resource: published, }, path),
  )
}

///|
fn gcs_adoption_cursor(wire : String) -> @decode.Cursor {
  @decode.admit(
    @source.parse_json(wire, {
      max_input_bytes: 8192,
      max_nodes: 1024,
      max_depth: 16,
    }).unwrap(),
    {
      max_nodes: 1024,
      max_depth: 16,
      max_string_bytes: 8192,
      max_total_string_bytes: 8192,
    },
  ).unwrap()
}

///|
test "GCS shared admission retains the adopted Site and prepares an exact keyed request" {
  let site_wire =
    #|{"version":"actql-installed-gcs-site/0.1","credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/adopted/key","environment":"test","journalRoot":"/adopted/journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"storage","tokenEnvironment":"FIXTURE_GCS_TOKEN"}
  let profile_wire =
    #|{"version":"actql-installed-gcs-source/0.1","connectorId":"storage","project":"fixture-project","bucket":"actql-fixture","prefix":"test/","mediaType":"application/pdf","siteProfilePath":"/adopted/site.json","accountConfigurationWire":"{}","limits":{"maxListingItems":3,"maxExaminedItems":9,"maxPages":4,"maxAttempts":4,"maxListingBytes":32768,"maxDurationMs":10000,"maxPathBytes":1024,"maxPageBytes":8192,"maxPageItems":1,"maxRequestBytes":4096,"maxContentBytes":4096}}
  let site = @local.admit_installed_http_source_site_with_fields(
    gcs_adoption_cursor(site_wire),
    "actql-installed-gcs-site/0.1",
    [],
    fixed_origin=gcs_source_origin,
  ).unwrap()
  let profile = @local.installed_http_source_profile(
    gcs_adoption_cursor(profile_wire),
  )
  let original : @local.InstalledHttpSourceSiteRead = {
    site,
    principal: "operator",
    managed_root: Some("/adopted"),
  }
  let adoption : @local.InstalledHttpSourceAdoption = {
    profile,
    origin: site.origin,
    files: Map([]),
    site_fields: Map([]),
    fund: (_, _) => true,
  }
  let scope = match gcs_adopted_source_scope(profile) {
    Ok(scope) => scope
    Err(_) => abort("GCS scope refused")
  }
  let limits = match gcs_source_limits(profile) {
    Ok(limits) => limits
    Err(_) => abort("GCS legacy limits refused")
  }
  let catalog = match
    restore_gcs_read_catalog(scope, limits, true, (_, _) => true) {
    Some(catalog) => catalog
    None => abort("GCS generated Catalog refused")
  }
  assert_true(
    @http.encode_async_query_component(scope.bucket, limits.request_bytes)
    is Some(_),
  )
  assert_true(
    @local.installed_json_source_reader_policy(0, site.origin.length())
    is Some(_),
  )
  let result = match admit_gcs_registered_http_source(adoption, original) {
    Ok(result) => result
    Err(Profile) => abort("GCS profile refused")
    Err(Limits) => abort("GCS limits refused")
    Err(Site) => abort("GCS Site refused")
  }
  let views = result.definition.declaration.views
  assert_eq(views.length(), 3)
  for resource in ["contents", "files", "objects"] {
    assert_true(views.any(view => view.resource == resource))
  }
  let keyed = result.keyed_content.unwrap()
  assert_eq(result.published_catalog_cid, catalog.catalog_cid)
  let path = "test/item.pdf"
  let key : @reader.KeyedFileContentKey = {
    resource: catalog.file_reference(path).unwrap(),
    version: "9007199254740993",
  }
  assert_true((keyed.verify_reference)(key.resource.stringify()))
  let first = (keyed.prepare)(key, path).unwrap()
  assert_eq(
    first.request.path,
    "/storage/v1/b/actql-fixture/o/test%2Fitem.pdf?generation=9007199254740993&ifGenerationMatch=9007199254740993",
  )
  assert_true((keyed.prepare)(key, "test/other.pdf") is Err(IdentityMismatch))
  assert_true(
    admit_gcs_registered_http_source(
      { ..adoption, origin: "https://foreign.example", },
      original,
    )
    is Err(Site),
  )
}
