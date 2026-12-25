///|
fn collection_pair(
  original : @environment.WireEnvironment,
) -> @environment.StoreCommandBinding {
  let mapping = @environment.mapping_shape_at(
    @environment.check_mapping_contract_shapes(original, caps(), 100000).unwrap(),
    0,
  ).unwrap()
  @environment.bind_store_command(mapping, catalogs(original), 100000).unwrap()
}

///|
fn reference_limits() -> @original.CollectionReferenceLimits {
  { max_bytes: 32768, max_nodes: 4096, max_depth: 32, max_work: 100000, }
}

///|
test "GCS original collection pair issues the existing checked ResourceRef and current closure" {
  let (environment, _, collection, declared) = upload_environment_details()
  let pair = collection_pair(environment)
  let wire = @gcs.object_collection_resource_json(collection)
  let current = Ref(true)
  let validations = Ref(0)
  // Explicit contract-control Host issuer, not installed Site admission.
  let issuer = @admitted.bind_reference_issuer(
    (contract, candidate) => {
      validations.val += 1
      @value.nonnull_resource_ref_kind(contract) == Some("file_collection") &&
      candidate == wire
    },
    candidate => current.val && candidate == wire,
  )
  let checked = @original.issue_collection_reference(
    collection,
    pair,
    declared,
    "exports",
    issuer,
    reference_limits(),
  ).unwrap()
  assert_eq(validations.val, 1)
  assert_eq(
    @value.nonnull_resource_ref_kind(checked.contract),
    Some("file_collection"),
  )
  guard checked.value is @admitted.Reference(reference) else {
    abort("not an original ResourceRef")
  }
  assert_eq(@admitted.reference_wire(reference), wire)
  assert_eq(
    @admitted.reference_identity_cid(reference),
    @gcs.object_collection_identity_cid(collection),
  )
  assert_true(@admitted.reference_available(reference))
  current.val = false
  assert_false(@admitted.reference_available(reference))
  assert_true(
    @original.issue_collection_reference(
      collection,
      pair,
      declared,
      "exports",
      issuer,
      reference_limits(),
    )
    is Err(@original.ReferenceRejected(@admitted.Unauthorized)),
  )
}

///|
test "GCS original collection rejects a different scope or complete Mapping before issuer use" {
  let (environment, wire, collection, declared) = upload_environment_details()
  let calls = Ref(0)
  let issuer = @admitted.bind_reference_issuer(
    (_, _) => {
      calls.val += 1
      true
    },
    _ => true,
  )
  let catalog_cid = @environment.catalog_identity(
      @environment.command_target_catalog(
        @environment.store_command_target(collection_pair(environment)),
      ),
    ).2
  let foreign = @gcs.prepare_object_collection_binding(
    "project",
    "bucket",
    "other/",
    "connector://exports/objects",
    "file_collection",
    catalog_cid,
    "sha256:" + "b".repeat(64),
    { max_bytes: 32768, max_nodes: 4096, max_depth: 32, },
  ).unwrap()
  assert_true(
    @original.issue_collection_reference(
      foreign,
      collection_pair(environment),
      declared,
      "exports",
      issuer,
      reference_limits(),
    )
    is Err(@original.ForeignSelection),
  )
  guard @json.parse(wire) is Object(body) &&
    body["mapping_contracts"] is Array(mappings) &&
    mappings[0] is Object(mapping) else {
    abort("fixture")
  }
  mapping["resource_identity_cid"] = Json("sha256:" + "f".repeat(64))
  ignore(mapping.remove("mapping_contract_cid"))
  mapping["mapping_contract_cid"] = Json(cid(Json::object(mapping)))
  ignore(body.remove("evidence_bundle_cid"))
  let evidence = cid(Json::object(body))
  body["evidence_bundle_cid"] = Json(evidence)
  let altered = @environment.read(
    @utf8.encode(canonical(Json::object(body))),
    evidence,
    caps(),
  ).unwrap()
  assert_true(
    @original.issue_collection_reference(
      collection,
      collection_pair(altered),
      declared,
      "exports",
      issuer,
      reference_limits(),
    )
    is Err(@original.ForeignSelection),
  )
  assert_eq(calls.val, 0)
}

///|
test "GCS reference comparison refuses exhausted work or byte capacity without issuer side effects" {
  let (environment, _, collection, declared) = upload_environment_details()
  let calls = Ref(0)
  let issuer = @admitted.bind_reference_issuer(
    (_, _) => {
      calls.val += 1
      true
    },
    _ => true,
  )
  for
    limits in [
      { ..reference_limits(), max_work: 1, },
      { ..reference_limits(), max_bytes: 100, },
    ] {
    assert_true(
      @original.issue_collection_reference(
        collection,
        collection_pair(environment),
        declared,
        "exports",
        issuer,
        limits,
      )
      is Err(@original.CapacityExceeded),
    )
  }
  assert_eq(calls.val, 0)
}

///|
test "GCS equal collection bytes never replace the original issuer authorization" {
  let (environment, _, collection, declared) = upload_environment_details()
  let pair = collection_pair(environment)
  let wire = @gcs.object_collection_resource_json(collection)
  let denied = @admitted.bind_reference_issuer(
    (_, candidate) => candidate == wire,
    _ => false,
  )
  assert_true(
    @original.issue_collection_reference(
      collection,
      pair,
      declared,
      "exports",
      denied,
      reference_limits(),
    )
    is Err(@original.ReferenceRejected(@admitted.Unauthorized)),
  )
  let foreign = @admitted.bind_reference_issuer((_, _) => false, _ => true)
  assert_true(
    @original.issue_collection_reference(
      collection,
      pair,
      declared,
      "exports",
      foreign,
      reference_limits(),
    )
    is Err(@original.ReferenceRejected(@admitted.IssuerRejected)),
  )
}

///|
test "GCS collection issuance borrows the same adopted Environment and current Site issuer" {
  let source = @gcs.restore_gcs_read_catalog(
    {
      connector: "storage",
      project: "fixture-project",
      bucket: "actql-fixture",
      prefix: "test/e\u0301/",
      media_type: "application/pdf",
    },
    {
      listing_items: 3,
      examined_items: 9,
      pages: 4,
      attempts: 4,
      listing_bytes: 32768,
      duration_ms: Some(10000L),
      path_bytes: 1024,
      page_bytes: 8192,
    },
    true,
    (_, _) => true,
  ).unwrap()
  let original = source
    .prepare_upload_collection("sha256:" + "a".repeat(64), (_, _) => true)
    .unwrap()
  let catalog = @json.parse(original.catalog)
  guard catalog is Object(fields) &&
    fields["commands"] is Array(commands) &&
    fields["contracts"] is Array(contracts) else {
    abort("adopted command Catalog")
  }
  let (schemas, capabilities) = @row.row_declaration_evidence_members(
    source.declaration,
  )
  let read_members = (members : Array[String]) => {
    members.map(wire => @json.parse(wire))
  }
  let environment_fields : Map[String, Json] = Map([
    ("version", Json("actql-check-environment/0.1")),
    ("schema_snapshots", Json::array(body_sorted(read_members(schemas)))),
    (
      "connector_capabilities",
      Json::array(body_sorted(read_members(capabilities))),
    ),
    ("mapping_contracts", Json::array([@json.parse(original.mapping)])),
    (
      "source_views",
      Json::array(body_sorted(read_members(source.declaration.view_bodies))),
    ),
    ("command_contracts", Json::array(body_sorted(commands))),
    ("model_task_contracts", Json::array([])),
    ("contract_registry", Json::array(body_sorted(contracts))),
    ("connector_catalogs", Json::array([catalog])),
    ("host_policy_profile", Json::object(Map([]))),
    (
      "connector_manifest",
      {
        "version": "actql-connectors/0.1",
        "connectors": [@json.parse(source.declaration.manifest_entry)],
      },
    ),
  ])
  let expected = cid(Json::object(environment_fields))
  environment_fields["evidence_bundle_cid"] = Json(expected)
  let bytes = @utf8.encode(canonical(Json::object(environment_fields)))
  let read = () => @environment.read(bytes, expected, caps()).unwrap()
  let environment = read()
  let pair = collection_pair(environment)
  let wire = @gcs.object_collection_resource_json(original.binding)
  let invokes = Ref(0)
  let active = Ref(true)
  let issuer = @admitted.bind_reference_issuer(
    (contract, value) => {
      invokes.val += 1
      @value.nonnull_resource_ref_kind(contract) == Some("file_collection") &&
      value == wire
    },
    value => active.val && value == wire,
  )
  assert_true(
    @original.issue_adopted_collection_reference(
      original,
      collection_pair(read()),
      environment,
      issuer,
      reference_limits(),
    )
    is Err(ForeignSelection),
  )
  assert_eq(invokes.val, 0)
  let checked = @original.issue_adopted_collection_reference(
    original,
    pair,
    environment,
    issuer,
    reference_limits(),
  ).unwrap()
  assert_eq(invokes.val, 1)
  let check_environment = @checked.checking_environment(
    environment,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  let cursor = (wire : String) => {
    @decode.admit(
      @source.parse_json(wire, {
        max_input_bytes: 8192,
        max_nodes: 256,
        max_depth: 16,
      }).unwrap(),
      {
        max_nodes: 256,
        max_depth: 16,
        max_string_bytes: 8192,
        max_total_string_bytes: 8192,
      },
    ).unwrap()
  }
  let site_wire =
    #|{"version":"actql-installed-gcs-site/0.1","credentialAuthorityId":"issuer","credentialKeyId":"key","credentialPrivateKeyPath":"/adopted/key","environment":"test","journalRoot":"/adopted/journal","namespaceId":"fixture","siteGeneration":1,"siteKey":"storage","tokenEnvironment":"FIXTURE_GCS_TOKEN"}
  let site = @local.admit_installed_http_source_site_with_fields(
    cursor(site_wire),
    "actql-installed-gcs-site/0.1",
    [],
    origin=Fixed(@gcs.gcs_source_origin),
  ).unwrap()
  let profile =
    #|{"version":"actql-installed-gcs-source/0.1","connectorId":"storage","project":"fixture-project","bucket":"actql-fixture","prefix":"test/é/","mediaType":"application/pdf","siteProfilePath":"/adopted/site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":8192,"maxTotalResponseBytes":32768,"maxNodes":512,"maxDepth":16,"maxRows":3,"maxPages":4,"maxRequests":4,"perPage":9,"maxTargetBytes":4096,"maxRequestBytes":4096,"maxIdentityBytes":1024,"maxCursorBytes":1024,"maxValueNodes":128,"maxValueTextBytes":8192,"maxRowsWireBytes":8192,"maxRowsWireNodes":512,"maxRowsWireDepth":16,"maxDeclarationBytes":65536,"maxDeclarationNodes":4096,"maxSecretBytes":128,"maxListingDurationMs":10000}}
  let scope : @local.InstalledHttpSourceSiteRead = {
    principal: "operator",
    site,
    managed_root: Some("/adopted"),
  }
  let reservations : Array[(Int64, Int64)] = []
  let projecting = Ref(false)
  let projection_allowed = Ref(true)
  let adoption : @local.InstalledHttpSourceAdoption = {
    profile: @local.installed_http_source_profile(
      cursor(profile),
      origin_units=site.origin.length(),
    ),
    origin: site.origin,
    site_fields: Map([]),
    files: Map([]),
    project_store_command: Some((target, mapping, project) => {
      @publication.prepare_adopted_published_store_command(
        check_environment,
        target,
        mapping,
        catalog => {
          projecting.val = true
          defer {
            projecting.val = false
          }
          project(catalog)
        },
      )
    }),
    fund: (retained, peak) => {
      if projecting.val {
        reservations.push((retained, peak))
        projection_allowed.val && peak < 10000000L
      } else {
        true
      }
    },
  }
  let accepted = @gcs.admit_gcs_registered_http_source(adoption, scope).unwrap()
  assert_eq(reservations.length(), 1)
  let (retained_bytes, execution_bytes) = reservations[0]
  println(
    "GCS_ADOPTED_CATALOG retained=\{retained_bytes} execution=\{execution_bytes}",
  )
  projection_allowed.val = false
  assert_true(
    @gcs.admit_gcs_registered_http_source(adoption, scope) is Err(Limits),
  )
  projection_allowed.val = true
  assert_eq(accepted.published_catalog_cid, source.catalog_cid)
  let published = accepted.collection.unwrap()
  let foreign_profile = profile.replace(old="test/e\u0301/", new="other/")
  assert_true(
    @gcs.admit_gcs_registered_http_source(
      {
        ..adoption,
        profile: @local.installed_http_source_profile(
          cursor(foreign_profile),
          origin_units=site.origin.length(),
        ),
      },
      scope,
    )
    is Err(Profile),
  )
  let retained = published.issue(() => active.val).unwrap()
  let unrelated = published.issue(() => true).unwrap()
  assert_true(retained.borrow(unrelated.reference) is None)
  let selected = retained.borrow(retained.reference).unwrap()
  assert_true(
    physical_equal(
      @environment.member_environment(
        @environment.mapping_shape_member(
          @environment.store_command_mapping(selected),
        ),
      ),
      environment,
    ),
  )
  assert_true(
    @publication.prepare_adopted_published_store_command(
      check_environment,
      "connector://storage/objects",
      "mapping:storage.gcs.objects.upload.v1",
      _ => {
        Ok({
          command_ref: "command:storage.gcs.upload.v1",
          mapping_member_cid: "sha256:" + "f".repeat(64),
          resource_kind: "file_collection",
          resource_wire: wire,
        })
      },
    )
    is Err(Publication),
  )
  guard checked.value is @admitted.Reference(reference) else {
    abort("collection")
  }
  assert_eq(@admitted.reference_wire(reference), wire)
  assert_true(@admitted.reference_available(reference))
  active.val = false
  assert_false(@admitted.reference_available(reference))
  assert_true(retained.borrow(retained.reference) is None)
}
