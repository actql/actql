///|
test "GCS original Catalog keeps the published listing/content identity and exact locator spelling" {
  let limits : GcsSourceReadLimits = {
    listing_items: 3,
    examined_items: 9,
    pages: 4,
    attempts: 4,
    listing_bytes: 32768,
    duration_ms: Some(10000L),
    path_bytes: 1024,
    page_bytes: 8192,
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
  assert_true(with_upload.upload_publication_data((_, _) => false) is None)
  let (publication, mapping) = with_upload
    .upload_publication_data((_, _) => true)
    .unwrap()
  let document = @json.parse(publication)
  assert_true(
    document is Object(fields) && fields["catalog"] == Json(collection.catalog),
  )
  assert_eq(mapping, collection.mapping)
  assert_eq(
    object_collection_identity_cid(collection.binding),
    "sha256:d456e25d1d2a07499d9db78c5ed926b321dc6150977c6b31cda0b07dbbe3eb7b",
  )
  assert_eq(
    @sha.hex(@utf8.encode(collection.mapping)),
    "ab54ebe3931687b4b05ef13d12357db4e72cab6dff354259f840f1f96a922d3c",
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
  let profile_prefix =
    #|{"version":"actql-installed-gcs-source/0.1","connectorId":"storage","project":"fixture-project","bucket":"actql-fixture","prefix":"test/","mediaType":"application/pdf","siteProfilePath":"/adopted/site.json","accountConfigurationWire":"{}"
  let explicit_limits =
    #|,"limits":{"maxResponseBytes":8192,"maxTotalResponseBytes":32768,"maxNodes":512,"maxDepth":16,"maxRows":3,"maxPages":4,"maxRequests":4,"perPage":1,"maxTargetBytes":4096,"maxRequestBytes":4096,"maxIdentityBytes":1024,"maxCursorBytes":1024,"maxValueNodes":128,"maxValueTextBytes":8192,"maxRowsWireBytes":8192,"maxRowsWireNodes":512,"maxRowsWireDepth":16,"maxDeclarationBytes":65536,"maxDeclarationNodes":4096,"maxSecretBytes":128}}
  let site = @local.admit_installed_http_source_site_with_fields(
    gcs_adoption_cursor(site_wire),
    "actql-installed-gcs-site/0.1",
    [],
    fixed_origin=gcs_source_origin,
  ).unwrap()
  let read_profile = wire => {
    @local.installed_http_source_profile(
      gcs_adoption_cursor(wire),
      origin_units=site.origin.length(),
    )
  }
  let profile = read_profile(profile_prefix + explicit_limits)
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
  let catalog = restore_gcs_read_catalog(
    scope,
    {
      listing_items: 3,
      examined_items: 3,
      pages: 4,
      attempts: 4,
      listing_bytes: 32768,
      duration_ms: None,
      path_bytes: 1024,
      page_bytes: 8192,
    },
    true,
    (_, _) => true,
  ).unwrap()
  let result = match admit_gcs_registered_http_source(adoption, original) {
    Ok(result) => result
    Err(Profile) => abort("GCS profile refused")
    Err(Limits) => abort("GCS limits refused")
    Err(Site) => abort("GCS Site refused")
  }
  assert_false(
    result.definition.declaration.catalog.contains("max_listing_duration_ms"),
  )
  let timed_limits = explicit_limits.replace(
    old="\"maxDepth\":16",
    new="\"maxDepth\":16,\"maxListingDurationMs\":45000",
  )
  let timed = admit_gcs_registered_http_source(
    { ..adoption, profile: read_profile(profile_prefix + timed_limits), },
    original,
  ).unwrap()
  assert_true(
    timed.definition.declaration.catalog.contains(
      "\"max_listing_duration_ms\":45000",
    ),
  )
  let invalid_duration = timed_limits.replace(old="45000", new="0")
  assert_true(
    admit_gcs_registered_http_source(
      { ..adoption, profile: read_profile(profile_prefix + invalid_duration), },
      original,
    )
    is Err(Limits),
  )
  for value in ["0", "-1", "0.5", "4294975488"] {
    let invalid_limits = explicit_limits.replace(
      old="\"maxResponseBytes\":8192",
      new="\"maxResponseBytes\":\{value}",
    )
    assert_true(
      admit_gcs_registered_http_source(
        { ..adoption, profile: read_profile(profile_prefix + invalid_limits), },
        original,
      )
      is Err(Limits),
    )
  }
  let default_profile = read_profile(profile_prefix + "}")
  let defaulted = admit_gcs_registered_http_source(
    { ..adoption, profile: default_profile, },
    original,
  ).unwrap()
  assert_true(defaulted.listing is Some(("files", _)))
  assert_true(defaulted.keyed_content is Some(_))
  let legacy_profile = read_profile(
    profile_prefix + ",\"limits\":{\"maxListingItems\":3}}",
  )
  assert_true(
    admit_gcs_registered_http_source(
      { ..adoption, profile: legacy_profile, },
      original,
    )
    is Err(Limits),
  )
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
  let resource_contract = @contract.read_checked(
    metadata_cursor(
      @utf8.encode(
        (
          #|{"type":"resource_ref","nullable":false,"resource_kind":"file"}
        ),
      ),
      {
        max_bytes: 4096,
        max_nodes: 64,
        max_depth: 4,
        max_metadata_entries: 64,
      },
    ).unwrap(),
    { max_nodes: 64, max_depth: 4, max_text_bytes: 4096, },
  ).unwrap()
  let issuer = @admitted.bind_scoped_resource_reference_issuer(
    keyed.reference_scope,
    _ => true,
  )
  let wire = collection_json(key.resource, gcs_catalog_json_limits).unwrap()
  let reference = @admitted.issue_reference(issuer, resource_contract, wire, {
    max_bytes: 4096,
    max_nodes: 64,
    max_depth: 4,
    max_text_units: 4096,
  }).unwrap()
  guard reference.value is @admitted.Reference(reference) else {
    abort("GCS file reference")
  }
  assert_eq(@admitted.reference_wire(reference), wire)
  let first = (keyed.prepare)(key, path).unwrap()
  assert_eq(
    first.request.path,
    "/storage/v1/b/actql-fixture/o/test%2Fitem.pdf?generation=9007199254740993&ifGenerationMatch=9007199254740993",
  )
  let metadata : @http.Receipt = {
    use_cid: "metadata-use",
    response: {
      accepted: true,
      status: 200,
      headers: [],
      body: (
        #|{"bucket":"actql-fixture","name":"test/item.pdf","generation":"9007199254740993","metageneration":"7","size":"9","contentType":"application/pdf","crc32c":"4waSgw=="}
      )
      |> @utf8.encode,
    },
  }
  let media = (first.accept)(metadata).unwrap()
  assert_eq(
    media.request.path,
    first.request.path + "&alt=media&ifMetagenerationMatch=7",
  )
  let foreign_header = {
    ..metadata,
    response: {
      ..metadata.response,
      headers: [("x-goog-metageneration", "8")],
    },
  }
  assert_true((first.accept)(foreign_header) is Err(IdentityMismatch))
  let foreign_generation = {
    ..metadata,
    response: {
      ..metadata.response,
      body: @utf8.encode(
        (
          #|{"bucket":"actql-fixture","name":"test/item.pdf","generation":"9007199254740994","metageneration":"7","size":"9","contentType":"application/pdf","crc32c":"4waSgw=="}
        ),
      ),
    },
  }
  assert_true((first.accept)(foreign_generation) is Err(IdentityMismatch))
  let invalid_generation = {
    ..metadata,
    response: {
      ..metadata.response,
      body: @utf8.encode(
        (
          #|{"bucket":"actql-fixture","name":"test/item.pdf","generation":"invalid","metageneration":"7","size":"9","contentType":"application/pdf","crc32c":"4waSgw=="}
        ),
      ),
    },
  }
  assert_true((first.accept)(invalid_generation) is Err(InvalidResponse))
  assert_true((keyed.prepare)(key, "test/other.pdf") is Err(IdentityMismatch))
  assert_true(
    admit_gcs_registered_http_source(
      { ..adoption, origin: "https://foreign.example", },
      original,
    )
    is Err(Site),
  )
}
