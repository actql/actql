///|
fn gcs_effect_original_profile(
  body : Map[String, Json],
) -> @decode.Cursor raise {
  let wire = @utf8.encode(canonical(Json::object(body)))
  let parsed = @source.parse_json_bytes_preserving(wire, {
    max_input_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }).unwrap()
  @decode.admit(parsed, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap()
}

///|
test "selected GCS DELETE Mapping owns its exact target GET and bodyless conditional request" {
  let (profile, account, site, publication, _) = gcs_effect_original_fixture([
    (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
    (@gcs.PatchMetadata, ["storage.objects.get", "storage.objects.update"]),
  ])
  let original = gcs_effect_original_read(profile, account, site, publication).unwrap()
  let limits : @gcs.ObjectRequestLimits = {
    metadata: {
      max_bytes: 8192,
      max_nodes: 1000,
      max_depth: 16,
      max_metadata_entries: 10,
    },
    max_path_bytes: 4096,
    max_body_bytes: 8192,
    max_identity_bytes: 16384,
  }
  let installation = "sha256:" + "a".repeat(64)
  let mapping = original.members[0]
  let bind = (target, reference, cid) => {
    original.delete_binding(target, reference, cid, installation, limits)
  }
  let binding = bind(mapping.target, mapping.mapping_ref, mapping.mapping_cid).unwrap()
  let patch = original.members[1]
  assert_true(
    bind(patch.target, patch.mapping_ref, patch.mapping_cid)
    is Err(ForeignBinding),
  )
  assert_true(
    bind(
      "connector://foreign/objects",
      mapping.mapping_ref,
      mapping.mapping_cid,
    )
    is Err(ForeignBinding),
  )
  assert_true(
    bind(mapping.target, mapping.mapping_ref, patch.mapping_cid)
    is Err(ForeignBinding),
  )

  let name = "in/é%2F.csv"
  let path = "/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv"
  assert_eq(@gcs.object_mutation_metadata_path(binding, name), Ok(path))
  assert_true(
    @gcs.object_mutation_metadata_path(binding, "other/file") is Err(_),
  )
  let bytes = @utf8.encode(
    (
      #|{"bucket":"bucket","name":"in/é%2F.csv","generation":"9007199254740993","metageneration":"2","size":"7"}
    ),
  )
  let headers = [
    ("x-goog-generation", "9007199254740993"),
    ("x-goog-metageneration", "2"),
  ]
  let observed = @gcs.admit_object_mutation_target_observation(
    binding, name, 200, bytes, headers,
  ).unwrap()
  let request = @gcs.prepare_object_delete(binding, observed).unwrap()
  let cid = @gcs.object_mutation_cid(request)
  assert_eq(@gcs.object_mutation_method(request), "DELETE")
  assert_eq(@gcs.object_mutation_body(request), "")
  assert_eq(
    @gcs.object_mutation_path(request),
    path +
    "?generation=9007199254740993&ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2",
  )
  let rebound = bind(mapping.target, mapping.mapping_ref, mapping.mapping_cid).unwrap()
  let restored = @gcs.restore_object_mutation_value_wire(
    rebound,
    name,
    200,
    headers,
    bytes,
    @sha.hex(bytes),
    b"{}",
    "",
    cid,
  ).unwrap()
  assert_eq(@gcs.object_mutation_cid(restored), cid)
  assert_eq(
    @gcs.object_mutation_path(restored),
    @gcs.object_mutation_path(request),
  )
}

///|
type GcsEffectFixturesValidator = (
  @decode.Cursor,
  Bytes,
  (String, Bytes, String),
  (String, Bytes),
  @environment.Limits,
  Int32,
) -> Result[
  @gcs.GcsInstalledEffectOriginal,
  @gcs.GcsInstalledEffectOriginalIssue,
]

///|
fn gcs_effect_original_registry() -> @connector.InstalledEffectProfiles[
  GcsEffectFixturesValidator,
] {
  let declaration : @connector.ProfileBundle[
    Unit,
    Unit,
    GcsEffectFixturesValidator,
  ] = {
    bundle: {
      name: "gcs",
      acquisition: Some((_, _) => ()),
      fixed_compute: None,
      effect: Some((_, _) => @gcs.read_installed_gcs_effect_original),
    },
    acquisition_profile: Some("actql-installed-gcs-source/0.1"),
    effect_profile: Some(@gcs.installed_gcs_effect_profile_version),
  }
  @connector.install_effect_profiles([declaration], 1, 128).unwrap()
}

///|
fn gcs_effect_original_fixture(
  writes : Array[(@gcs.ObjectMutationKind, Array[String])],
) -> (
  Map[String, Json],
  Bytes,
  (String, Bytes, String),
  (String, Bytes),
  String,
) raise {
  let scope = cid({
    "version": "actql-gcs-resource-scope/0.1",
    "project": "project",
    "bucket": "bucket",
    "prefix": "in/",
  })
  let (publication, evidence, catalog) = mutation_common_environment(
    writes,
    listing_scope=Some(scope),
  )
  let site = canonical({
    "version": "actql-installed-gcs-site/0.1",
    "credentialAuthorityId": "gcs-authority",
    "credentialKeyId": "gcs-key",
    "credentialPrivateKeyPath": "/keys/gcs-private.pem",
    "environment": "test",
    "journalRoot": "/state/gcs-credential",
    "namespaceId": "mutation-site",
    "siteGeneration": 1,
    "siteKey": "gcs-fixture",
    "tokenEnvironment": "GCS_FIXTURE_TOKEN",
  })
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[]}
  (
    Map([
      ("version", "actql-installed-gcs-effect/0.1"),
      ("connectorId", "exports"),
      ("accountConfigurationWire", Json(account)),
      ("siteProfilePath", "/adopted/gcs-site.json"),
      ("publicationPath", "/adopted/gcs-environment.json"),
      ("publicationEvidenceCid", Json(evidence)),
      ("catalogCid", Json(catalog)),
      ("project", "project"),
      ("bucket", "bucket"),
      ("prefix", "in/"),
    ]),
    @utf8.encode(account),
    (
      "/adopted/gcs-site.json",
      @utf8.encode(site),
      "sha256:" + @sha.hex(@utf8.encode(site)),
    ),
    ("/adopted/gcs-environment.json", publication),
    scope,
  )
}

///|
fn gcs_effect_original_read(
  profile : Map[String, Json],
  account : Bytes,
  site : (String, Bytes, String),
  publication : (String, Bytes),
) -> Result[
  @gcs.GcsInstalledEffectOriginal,
  @gcs.GcsInstalledEffectOriginalIssue,
] raise {
  let cursor = gcs_effect_original_profile(profile)
  guard @decode.lookup_original_field(cursor, "version").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(version) &&
    gcs_effect_original_registry().select(version) is Some(read) else {
    return Err(InvalidProfile)
  }
  read(
    cursor,
    account,
    site,
    publication,
    { ..caps(), max_bytes: 65536, },
    100000,
  )
}

///|
test "funded GCS Effect validates the same selected originals and stops at each declined phase" {
  let (profile, account, site, publication, scope) = gcs_effect_original_fixture([
      (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
      (@gcs.PatchMetadata, ["storage.objects.get", "storage.objects.update"]),
    ],
  )
  let cursor = gcs_effect_original_profile(profile)
  let limits = { ..caps(), max_bytes: 65536, }
  let funded = fn(fund) {
    @gcs.read_funded_installed_gcs_effect_original(
      cursor, account, site, publication, limits, 100000, fund,
    )
  }
  let calls : Array[(Int64, Int64)] = []
  let observed = funded((retained, working) => {
    calls.push((retained, working))
    true
  }).unwrap()
  assert_eq(observed.scope_cid, scope)
  assert_eq(observed.members.length(), 2)
  assert_true(calls.length() > 6)
  assert_true(
    calls.all(call => call.0 >= 0L && call.1 >= call.0 && call.1 > 0L),
  )
  for refusal in 0..<calls.length() {
    let next = Ref(0)
    let same = Ref(true)
    assert_true(
      funded((retained, working) => {
        let index = next.val
        next.val = index + 1
        same.val = same.val && (retained, working) == calls[index]
        index < refusal
      })
      is Err(ConstructionLimit),
    )
    assert_eq(next.val, refusal + 1)
    assert_true(same.val)
  }
  let mut original_retained = 0L
  let mut original_peak = 0L
  for (retained, working) in calls {
    original_peak = Int64::max(original_peak, original_retained + working)
    original_retained += retained
  }
  for execution in [original_peak, original_peak - 1L] {
    let ledger = @resources.create_ledger({
      planning_work: 1,
      attempts: 1,
      holdings: 1,
      transfer_bytes: 0L,
      retained_bytes: original_retained,
      execution_bytes: execution,
    }).unwrap()
    let reservation = @resources.reserve_capacity(ledger, 0L, 0L).unwrap()
    let live = Ref(0L)
    let peak = Ref(0L)
    let outcome = funded((retained, working) => {
      let required = Int64::max(peak.val, live.val + working)
      if @resources.grow_capacity_reservation(
          ledger,
          reservation,
          live.val + retained,
          required,
        )
        is Err(_) {
        return false
      }
      live.val += retained
      peak.val = required
      true
    })
    if execution == original_peak {
      assert_eq(outcome.unwrap().members.length(), 2)
    } else {
      assert_true(outcome is Err(ConstructionLimit))
    }
    @resources.settle_capacity(ledger, reservation).unwrap()
    assert_false(
      @resources.ledger_usage_has_pending_resources(
        @resources.ledger_usage(ledger),
      ),
    )
  }
}

///|
test "GCS Effect selects the exact adopted Site and both Common mutation Mappings" {
  let (profile, account, site, publication, scope) = gcs_effect_original_fixture([
      (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
      (@gcs.PatchMetadata, ["storage.objects.get", "storage.objects.update"]),
    ],
  )
  let original = match
    gcs_effect_original_read(profile, account, site, publication) {
    Ok(value) => value
    Err(issue) => fail("expected selected original: " + @debug.to_string(issue))
  }
  assert_eq(original.connection, "gcs:project/bucket")
  assert_eq(original.authority, "gcs-authority")
  assert_eq(original.resource_origin, "https://storage.googleapis.com")
  assert_eq(original.site_cid, site.2)
  assert_eq(original.scope_cid, scope)
  assert_eq(Json(original.catalog_cid), profile["catalogCid"])
  guard profile["publicationEvidenceCid"] is String(evidence) else {
    fail("expected evidence CID")
  }
  let environment = @environment.read(publication.1, evidence, caps()).unwrap()
  let mappings = @environment.check_mapping_contract_shapes(
    environment,
    caps(),
    100000,
  ).unwrap()
  assert_eq(original.members.length(), 2)
  for
    index, (kind, mapping_ref) in [
      (@gcs.DeleteObject, "mapping:exports.gcs.objects.delete.v1"),
      (@gcs.PatchMetadata, "mapping:exports.gcs.objects.metadata.v1"),
    ] {
    let row = original.members[index]
    let mapping = @environment.mapping_shape_for(mappings, mapping_ref).unwrap()
    assert_eq(row.kind, kind)
    assert_eq(row.target, "connector://exports/objects")
    assert_eq(row.mapping_ref, mapping_ref)
    assert_eq(row.mapping_cid, @environment.mapping_shape_cid(mapping))
  }
  profile["version"] = "actql-installed-gcs-source/0.1"
  assert_true(
    gcs_effect_original_read(profile, account, site, publication)
    is Err(InvalidProfile),
  )
}

///|
test "GCS Effect refuses a changed original file Account Catalog or exact scope" {
  let (profile, account, site, publication, _) = gcs_effect_original_fixture([
    (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
  ])
  assert_eq(
    gcs_effect_original_read(profile, account, site, publication).unwrap().members.length(),
    1,
  )
  for
    (field, replacement, expected) in [
      ("project", "other-project", @gcs.ForeignScope),
      ("bucket", "other-bucket", @gcs.ForeignScope),
      ("prefix", "in/foreign/", @gcs.ForeignScope),
      ("catalogCid", "sha256:" + "f".repeat(64), @gcs.ForeignCatalog),
      (
        "publicationEvidenceCid",
        "sha256:" + "f".repeat(64),
        @gcs.InvalidPublication,
      ),
    ] {
    let original = profile[field]
    profile[field] = Json(replacement)
    assert_true(
      gcs_effect_original_read(profile, account, site, publication)
      is Err(issue) &&
      issue == expected,
    )
    profile[field] = original
  }
  let changed = @utf8.encode(
    @utf8.decode(site.1).replace(
      old="\"siteGeneration\":1",
      new="\"siteGeneration\":2",
    ),
  )
  assert_true(changed != site.1)
  assert_true(
    gcs_effect_original_read(
      profile,
      account,
      (site.0, changed, site.2),
      publication,
    )
    is Err(ForeignSite),
  )
  assert_true(
    gcs_effect_original_read(
      profile,
      account,
      ("/foreign/gcs-site.json", site.1, site.2),
      publication,
    )
    is Err(InvalidProfile),
  )
  assert_true(
    gcs_effect_original_read(
      profile,
      account,
      site,
      ("/foreign/gcs-environment.json", publication.1),
    )
    is Err(InvalidProfile),
  )
  assert_true(
    gcs_effect_original_read(profile, b"{}", site, publication)
    is Err(InvalidProfile),
  )
}

///|
test "GCS Effect refuses a checked Mapping with broader permissions" {
  let (profile, account, site, publication, _) = gcs_effect_original_fixture([
    (
      @gcs.DeleteObject,
      [
        "storage.objects.delete", "storage.objects.get", "storage.objects.update",
      ],
    ),
  ])
  assert_true(
    gcs_effect_original_read(profile, account, site, publication)
    is Err(ForeignMapping),
  )
}
