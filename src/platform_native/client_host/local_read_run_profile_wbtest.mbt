///|
test "Native read selection requires an explicit exclusive finite profile alternative" {
  let cid = "sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243"
  let absolute = "\"expires_at\":\"2026-10-12T00:00:00.000Z\""
  let finite = "\"run_policy_profile_cid\":\"" +
    cid +
    "\",\"run_file\":\"custom-run.json\",\"retention_file\":\"custom-retention.json\",\"store_file\":\"custom-store.json\""
  let legacy = admit_native_local_read_selection(local_read_original_wire).unwrap()
  assert_true(legacy.expiry is Absolute("2026-10-12T00:00:00.000Z"))
  let selected = admit_native_local_read_selection(
    local_read_original_wire.replace(old=absolute, new=finite),
  ).unwrap()
  guard selected.expiry is AcceptedRunProfile(roles) else {
    fail("finite roles missing")
  }
  assert_eq(roles.profile_cid, cid)
  assert_eq(roles.run_file, "custom-run.json")
  assert_eq(roles.retention_file, "custom-retention.json")
  assert_eq(roles.store_file, "custom-store.json")
  assert_eq(selected.max_bytes, 65536)
  assert_eq(selected.max_uses, 1)
  assert_eq(selected.purpose, "inspection")
  for
    replacement in [
      absolute + "," + finite,
      finite + "," + finite,
      "\"run_policy_profile_cid\":null",
      "\"run_policy_profile_cid\":\"copied\"",
    ] {
    assert_true(
      admit_native_local_read_selection(
        local_read_original_wire.replace(old=absolute, new=replacement),
      )
      is Err(_),
    )
  }
}

///|
test "Native finite read roles are complete exclusive literal selected-file names" {
  let profile = "\"run_policy_profile_cid\":\"sha256:" + "a".repeat(64) + "\""
  let absolute = "\"expires_at\":\"2026-10-12T00:00:00.000Z\""
  let roles = [
    "\"run_file\":\"custom-run.json\"", "\"retention_file\":\"custom-retention.json\"",
    "\"store_file\":\"custom-store.json\"",
  ]
  for count in 0..<3 {
    assert_true(
      admit_native_local_read_selection(
        local_read_original_wire.replace(
          old=absolute,
          new=[profile, ..roles[:count]].join(","),
        ),
      )
      is Err(InvalidOriginal),
    )
  }
  for role in roles {
    assert_true(
      admit_native_local_read_selection(
        local_read_original_wire.replace(
          old=absolute,
          new=absolute + "," + role,
        ),
      )
      is Err(InvalidOriginal),
    )
  }
  let finite = [profile, ..roles].join(",")
  for invalid in ["", ".", "..", "a/b", "a\\\\b", "a".repeat(129)] {
    assert_true(
      admit_native_local_read_selection(
        local_read_original_wire.replace(
          old=absolute,
          new=finite.replace(old="custom-run.json", new=invalid),
        ),
      )
      is Err(InvalidOriginal),
    )
  }
}

///|
test "Native read selection without an expiry alternative cannot issue unbounded read" {
  assert_true(
    admit_native_local_read_selection(
      local_read_original_wire.replace(
        old=",\"expires_at\":\"2026-10-12T00:00:00.000Z\"",
        new="",
      ),
    )
    is Err(InvalidOriginal),
  )
}

///|
test "accepted Run Policy selection is explicit finite exclusive and closed" {
  let literal = "\"data_policy_cids\":[\"sha256:" + "a".repeat(64) + "\"]"
  let finite = local_read_original_wire.replace(
    old="\"expires_at\":\"2026-10-12T00:00:00.000Z\"",
    new="\"run_policy_profile_cid\":\"sha256:" +
      "b".repeat(64) +
      "\",\"run_file\":\"run.json\",\"retention_file\":\"retention.json\",\"store_file\":\"store.json\"",
  )
  let accepted = finite.replace(old=literal, new="\"accepted_run_policy\":true")
  assert_true(
    admit_native_local_read_selection(accepted).unwrap().policy
    is AcceptedRunPolicy,
  )
  assert_true(
    admit_native_local_read_selection(finite).unwrap().policy
    is ExplicitPolicyCids(_),
  )
  assert_true(
    admit_native_local_read_selection(local_read_original_wire).unwrap().policy
    is ExplicitPolicyCids(_),
  )
  for
    replacement in [
      "\"accepted_run_policy\":false",
      "\"accepted_run_policy\":null",
      "\"accepted_run_policy\":1",
      "\"accepted_run_policy\":\"true\"",
      "\"accepted_run_policy\":true," + literal,
      "\"data_policy_cids\":[]",
      "\"unknown_policy\":true",
      "\"accepted_run_policy\":true,\"accepted_run_policy\":true",
    ] {
    assert_true(
      admit_native_local_read_selection(
        finite.replace(old=literal, new=replacement),
      )
      is Err(_),
    )
  }
  assert_true(
    admit_native_local_read_selection(
      local_read_original_wire.replace(
        old=literal,
        new="\"accepted_run_policy\":true",
      ),
    )
    is Err(InvalidOriginal),
  )
}

///|
test "adopted SDK read matches only its finite original Result selector" {
  let profile = "sha256:" + "a".repeat(64)
  let policy = "sha256:" + "b".repeat(64)
  let foreign = "sha256:" + "c".repeat(64)
  let selected = @publication.issue_local_sdk_result_read_selection(
    profile, policy,
  ).unwrap()
  let wire = @publication.local_sdk_result_read_selection_wire(selected)
  let cid = @publication.local_sdk_result_read_selection_cid(selected)
  let body = @utf8.encode(wire)
  assert_true(
    matches_saved_sdk_read(body, cid, profile, policy, "local-cli", "local"),
  )
  assert_false(
    matches_saved_sdk_read(body, foreign, profile, policy, "local-cli", "local"),
  )
  assert_false(
    matches_saved_sdk_read(body, cid, foreign, policy, "local-cli", "local"),
  )
  assert_false(
    matches_saved_sdk_read(body, cid, profile, foreign, "local-cli", "local"),
  )
  assert_false(
    matches_saved_sdk_read(body, cid, profile, policy, "other-cli", "local"),
  )
  assert_false(
    matches_saved_sdk_read(body, cid, profile, policy, "local-cli", "other"),
  )
  let changed = @utf8.encode(wire.replace(old="jsonl", new="textx"))
  assert_eq(changed.length(), body.length())
  assert_false(
    matches_saved_sdk_read(changed, cid, profile, policy, "local-cli", "local"),
  )
  for scope in [@publication.WorkerAnswer, @publication.RequestedNamedOriginal] {
    let alternate = @publication.issue_local_sdk_result_read_selection(
      profile,
      policy,
      scope~,
    ).unwrap()
    assert_false(
      matches_saved_sdk_read(
        @utf8.encode(
          @publication.local_sdk_result_read_selection_wire(alternate),
        ),
        @publication.local_sdk_result_read_selection_cid(alternate),
        profile,
        policy,
        "local-cli",
        "local",
      ),
    )
  }
}

///|
test "adopted SDK read construction quotes bounded scratch and raw allocation" {
  let (small, small_raw) = saved_sdk_read_construction_working(1, 1).unwrap()
  let (large, large_raw) = saved_sdk_read_construction_working(8192, 8192).unwrap()
  assert_eq(large - small, 6L * 8191L)
  assert_eq(large_raw, small_raw)
  if @resources.has_managed_allocator_placement() {
    assert_true(large_raw > 2L * 8192L)
  } else {
    assert_eq(large_raw, 0L)
  }
  assert_true(saved_sdk_read_construction_working(0, 1) is None)
  assert_true(saved_sdk_read_construction_working(8193, 1) is None)
  assert_true(saved_sdk_read_construction_working(1, 8193) is None)
}
