///|
fn gcs_effect_original_profile(
  body : Map[String, Json],
) -> @decode.ObjectView raise {
  let wire = @utf8.encode(canonical(Json::object(body)))
  let parsed = @source.parse_json_bytes_preserving(wire, {
    max_input_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }).unwrap()
  let cursor = @decode.admit(parsed, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap()
  @decode.closed_object(cursor, @gcs.gcs_saved_effect_profile_fields).unwrap()
}

///|
test "selected GCS DELETE Mapping owns its exact target GET and bodyless conditional request" {
  let (profile, publication, _) = gcs_effect_original_fixture([
    (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
    (@gcs.PatchMetadata, ["storage.objects.get", "storage.objects.update"]),
  ])
  let original = gcs_effect_original_read(profile, publication).unwrap()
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

  let original_profile = gcs_effect_original_profile(profile)
  let publication_cid = match profile.get("publicationEvidenceCid") {
    Some(String(cid)) => cid
    _ => fail("missing fixture publication")
  }
  let checked_environment = @gcs.declare_gcs_installed_delete_codec(
      original_profile,
      publication,
      resource => resource == "objects",
      (_, _) => true,
    )
    .unwrap()
    .unwrap()
  assert_eq(@environment.cid(checked_environment), publication_cid)
  assert_true(
    @gcs.declare_gcs_installed_delete_codec(
      original_profile,
      publication,
      _ => false,
      (_, _) => true,
    )
    is Ok(None),
  )
  let selection : @installed_effect.InstalledEffectMappingSelection = {
    resource: "objects",
    mapping_ref: mapping.mapping_ref,
    mapping_cid: mapping.mapping_cid,
  }
  let open = (selected, installation_cid) => {
    @gcs.admit_gcs_installed_delete_original(
      original_profile,
      publication,
      installation_cid,
      mapping.target,
      selected,
      (_, _) => true,
    )
  }
  let installed = open(selection, installation).unwrap()
  let get = installed.target_request(name).unwrap()
  assert_eq(get.path, path)
  assert_eq(get.operation, "gcs:file:read")
  assert_true(installed.target_request("other/file") is Err(InvalidName))
  let receipt : @http.Response = {
    accepted: true,
    status: 200,
    headers,
    body: bytes,
  }
  let target = installed.observe_target(name, receipt).unwrap()
  assert_eq(target.version_cid, "sha256:" + @sha.hex(bytes))
  let reopened = open(selection, installation).unwrap()
  let request = reopened.restore_target(name, target.recovery_wire).unwrap()
  assert_eq(@gcs.object_mutation_cid(request), cid)
  let codec = installed.mutation_codec().unwrap()
  let selector = Json(name).stringify()
  let logical = codec.prepare_candidate("", selector, (_, _) => true).unwrap()
  assert_eq(logical.checks[0].request.path, path)
  guard (logical.checks[0].project)({ response: receipt, use_cid: "", })
    is Some(Before(_, _, Some(original))) else {
    fail("missing GCS target original")
  }
  let row : @installed_effect.InstalledEffectApprovedRow = {
    value_wire: "",
    selector_wire: selector,
    dispatch_key_cid: "sha256:" + "c".repeat(64),
    target_recovery_wire: Some(original),
    saved_request_wire: None,
  }
  let delivery = codec
    .prepare_delivery(codec.binding, row, (_, _) => true)
    .unwrap()
  let cold = reopened.mutation_codec().unwrap()
  let saved = { ..row, saved_request_wire: Some(delivery.recovery_wire), }
  let restored = cold
    .prepare_delivery(codec.binding, saved, (_, _) => true)
    .unwrap()
  assert_eq(restored.original.logical_cid, logical.logical_cid)
  assert_eq(restored.original.request_cid, cid)
  assert_eq(restored.request.path, @gcs.object_mutation_path(request))
  assert_eq(codec.recipe.writes[0].max_request_bytes, 0)
  assert_eq(delivery.request.max_request_bytes, 0)
  assert_eq(delivery.request.body, b"")
  assert_eq(cold.recipe.writes[0].max_request_bytes, 0)
  assert_eq(restored.request.max_request_bytes, 0)
  assert_eq(restored.request.body, b"")
  let accepted = { ..receipt, status: 204, headers: [], body: b"", }
  assert_eq(
    (restored.project)("", accepted),
    Some({ "state": "applied", "result": {} }),
  )
  assert_true(
    (restored.project)("", { ..accepted, accepted: false, status: 404, })
    is None,
  )
  assert_true(
    cold.prepare_delivery(
      codec.binding,
      { ..saved, target_recovery_wire: None, },
      (_, _) => true,
    )
    is Err(InvalidConfiguration),
  )
  let no_target = { ..receipt, accepted: false, status: 404, }
  assert_true(installed.observe_target(name, no_target) is Err(_))
  let changed_header = { ..receipt, headers: [("x-goog-metageneration", "3")], }
  assert_true(installed.observe_target(name, changed_header) is Err(_))
  assert_true(
    reopened.restore_target("in/different.csv", target.recovery_wire)
    is Err(ForeignBinding),
  )
  let replaced = target.recovery_wire.replace(
    old=@sha.hex(bytes),
    new="0".repeat(64),
  )
  assert_true(reopened.restore_target(name, replaced) is Err(StaleObservation))
  let foreign_site = open(selection, "sha256:" + "b".repeat(64)).unwrap()
  assert_true(foreign_site.restore_target(name, target.recovery_wire) is Err(_))
  let patch_selection = {
    ..selection,
    mapping_ref: patch.mapping_ref,
    mapping_cid: patch.mapping_cid,
  }
  assert_true(open(patch_selection, installation) is Err(InvalidConfiguration))
}

///|
fn gcs_effect_original_fixture(
  writes : Array[(@gcs.ObjectMutationKind, Array[String])],
) -> (Map[String, Json], Bytes, String) raise {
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
  (
    Map([
      ("connectorId", "exports"),
      ("publicationEvidenceCid", Json(evidence)),
      ("catalogCid", Json(catalog)),
      ("project", "project"),
      ("bucket", "bucket"),
      ("prefix", "in/"),
    ]),
    publication,
    scope,
  )
}

///|
fn gcs_effect_original_read(
  profile : Map[String, Json],
  publication : Bytes,
) -> Result[
  @gcs.GcsInstalledEffectOriginal,
  @gcs.GcsInstalledEffectOriginalIssue,
] raise {
  @gcs.read_installed_gcs_effect_original(
    gcs_effect_original_profile(profile),
    publication,
    { ..caps(), max_bytes: 65536, },
    100000,
  )
}

///|
test "funded GCS Effect validates the same selected originals and stops at each declined phase" {
  let (profile, publication, scope) = gcs_effect_original_fixture([
    (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
    (@gcs.PatchMetadata, ["storage.objects.get", "storage.objects.update"]),
  ])
  let cursor = gcs_effect_original_profile(profile)
  let limits = { ..caps(), max_bytes: 65536, }
  let funded = fn(fund) {
    @gcs.read_installed_gcs_effect_original(
      cursor,
      publication,
      limits,
      100000,
      fund~,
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
test "GCS Effect selects both Common mutation Mappings from the exact publication" {
  let (profile, publication, scope) = gcs_effect_original_fixture([
    (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
    (@gcs.PatchMetadata, ["storage.objects.get", "storage.objects.update"]),
  ])
  let original = match gcs_effect_original_read(profile, publication) {
    Ok(value) => value
    Err(issue) => fail("expected selected original: " + @debug.to_string(issue))
  }
  assert_eq(original.scope_cid, scope)
  assert_eq(Json(original.catalog_cid), profile["catalogCid"])
  guard profile["publicationEvidenceCid"] is String(evidence) else {
    fail("expected evidence CID")
  }
  let environment = @environment.read(publication, evidence, caps()).unwrap()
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
  profile["connectorId"] = ""
  assert_true(
    gcs_effect_original_read(profile, publication) is Err(InvalidProfile),
  )
}

///|
test "GCS Effect refuses a changed publication Catalog or exact scope" {
  let (profile, publication, _) = gcs_effect_original_fixture([
    (@gcs.DeleteObject, ["storage.objects.delete", "storage.objects.get"]),
  ])
  assert_eq(
    gcs_effect_original_read(profile, publication).unwrap().members.length(),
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
      gcs_effect_original_read(profile, publication) is Err(issue) &&
      issue == expected,
    )
    profile[field] = original
  }
}

///|
test "GCS Effect refuses a checked Mapping with broader permissions" {
  let (profile, publication, _) = gcs_effect_original_fixture([
    (
      @gcs.DeleteObject,
      [
        "storage.objects.delete", "storage.objects.get", "storage.objects.update",
      ],
    ),
  ])
  assert_true(
    gcs_effect_original_read(profile, publication) is Err(ForeignMapping),
  )
}
