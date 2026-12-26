///|
fn test_file_footprint(
  member_id : String,
  keys : Array[Json],
  name~ : String = "data.json",
  path~ : Array[String] = ["accounts", "rows"],
  identity~ : String = "id",
  resource~ : String = "Account",
) -> @effect.EffectMemberFootprint raise {
  let selection : @row_file.NativeRelationFileSelection = {
    directory: "/mock",
    name,
    resource,
    items_path: path,
    key_path: Some([identity]),
    primary_identity: identity,
  }
  let digest = fn(value : Json) -> String raise NativeLocalEffectPreviewIssue {
    try {
      let body = @canonical.from_json(value, 4096, 32, 65536, data_keys=true)
      @canonical.cid_value(body, 65536, 4096, 32)
    } catch {
      _ => raise NativeLocalEffectPreviewIssue::EncodingUnavailable
    }
  }
  guard native_file_effect_footprint(selection, Json(identity), keys, digest)
    is Object(fields) &&
    fields.get("kind") is Some(String("exact_targets")) &&
    fields.get("provider_object_identity_cids") is Some(Array(targets)) else {
    fail("File row keys require an exact target footprint")
  }
  let ids : Array[String] = []
  for item in targets {
    guard item is String(cid) else { fail("missing object identity") }
    ids.push(cid)
  }
  {
    effect_id: member_id,
    kind: @effect.ExactTargets,
    provider_namespace: effect_preview_text(fields, "provider_namespace").unwrap(),
    provider_boundary_cid: effect_preview_text(fields, "provider_boundary_cid").unwrap(),
    resource_identity_scheme_cid: effect_preview_text(
      fields, "resource_identity_scheme_cid",
    ).unwrap(),
    resource_kind: effect_preview_text(fields, "resource_kind").unwrap(),
    provider_object_identity_cids: ids,
  }
}

///|
test "File conflict detection uses the selected collection and row across Mapping and alias changes" {
  let update = test_file_footprint("update", ["a2"])
  // These CIDs are independent canonical JSON vectors.
  assert_eq(update.provider_namespace, "json_file")
  assert_eq(
    update.provider_boundary_cid,
    "sha256:eb3fc4dcf90f9d93fce7ff117897a8cfdc63900a65af8a66c192f5fa268a6e13",
  )
  assert_eq(
    update.resource_identity_scheme_cid,
    "sha256:0e795b0447ab3c15de10e5fb54eab72d63bd8bc19ed04940eb21be7d1166d850",
  )
  assert_eq(update.provider_object_identity_cids, [
    "sha256:52e5110ee5a7b7bd5d10911b68281da3b5ff573a036637a14ce27394f5cae364",
  ])
  let admit = fn(other : @effect.EffectMemberFootprint) {
    @effect.check_effect_set_footprint_conflicts([update, other], 2, 4, 6)
  }
  let overlapping = test_file_footprint(
    "delete",
    ["a1", "a2"],
    resource="Alias",
  )
  assert_true(admit(overlapping) is Err(OverlappingTarget))
  admit(test_file_footprint("delete", ["a1"])).unwrap()
  admit(test_file_footprint("delete", ["a2"], name="other.json")).unwrap()
  admit(test_file_footprint("delete", ["a2"], path=["accounts/rows"])).unwrap()
  assert_true(
    admit(test_file_footprint("delete", ["a1"], identity="other"))
    is Err(UnprovenIndependence),
  )
  assert_true(
    admit(test_file_footprint("delete", ["a1", "a1"])) is Err(OverlappingTarget),
  )
}

///|
test "File target identity preserves ordered tuple structure and funds each retained CID" {
  let first = test_file_footprint("first", [["west", "2"]])
  assert_eq(first.provider_object_identity_cids, [
    "sha256:1c29a5c6428fea804dfa22323e7450918938bd4a2af9cf45daf05e684cb6e2af",
  ])
  let reversed = test_file_footprint("next", [["2", "west"]])
  @effect.check_effect_set_footprint_conflicts([first, reversed], 2, 2, 4).unwrap()
  let same = test_file_footprint("other", [["west", "2"]])
  assert_true(
    @effect.check_effect_set_footprint_conflicts([first, same], 2, 2, 4)
    is Err(OverlappingTarget),
  )
  assert_true(native_file_effect_footprint_backing(-1) is None)
  assert_true(
    native_file_effect_footprint_backing(2).unwrap() >
    native_file_effect_footprint_backing(1).unwrap(),
  )
}
