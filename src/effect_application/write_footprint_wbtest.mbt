///|
fn footprint_test_cid(digit : String) -> String {
  "sha256:" + digit.repeat(64)
}

///|
fn footprint(
  effect_id : String,
  kind : EffectFootprintKind,
  boundary : String,
  scheme : String,
  targets : Array[String],
) -> EffectMemberFootprint {
  {
    effect_id,
    kind,
    provider_namespace: "salesforce-org",
    provider_boundary_cid: boundary,
    resource_identity_scheme_cid: scheme,
    resource_kind: "Record",
    provider_object_identity_cids: targets,
  }
}

///|
test "Effect Set admits disjoint exact targets in one provider boundary" {
  let members = [
    footprint(
      "first",
      ExactTargets,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [footprint_test_cid("1")],
    ),
    footprint(
      "second",
      ExactTargets,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [footprint_test_cid("2")],
    ),
  ]
  assert_true(check_effect_set_footprint_conflicts(members, 2, 2, 16) is Ok(_))
}

///|
test "Effect Set rejects overlap before any member can dispatch" {
  let members = [
    footprint(
      "first",
      ExactTargets,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [footprint_test_cid("1")],
    ),
    footprint(
      "second",
      ExactTargets,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [footprint_test_cid("1")],
    ),
  ]
  assert_true(
    check_effect_set_footprint_conflicts(members, 2, 2, 16)
    is Err(OverlappingTarget),
  )
  members[1] = footprint(
    "second",
    ExactTargets,
    footprint_test_cid("a"),
    footprint_test_cid("c"),
    [footprint_test_cid("2")],
  )
  assert_true(
    check_effect_set_footprint_conflicts(members, 2, 2, 16)
    is Err(UnprovenIndependence),
  )
}

///|
test "unproved collection or opaque independence cannot dispatch" {
  let members = [
    footprint(
      "create",
      Collection,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [],
    ),
    footprint(
      "update",
      ExactTargets,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [footprint_test_cid("1")],
    ),
  ]
  assert_true(
    check_effect_set_footprint_conflicts(members, 2, 1, 16)
    is Err(UnprovenIndependence),
  )
  members[0] = footprint(
    "command",
    Opaque,
    footprint_test_cid("a"),
    footprint_test_cid("b"),
    [],
  )
  assert_true(
    check_effect_set_footprint_conflicts(members, 2, 1, 16)
    is Err(UnprovenIndependence),
  )
  members[1] = footprint(
    "update",
    ExactTargets,
    footprint_test_cid("c"),
    footprint_test_cid("b"),
    [footprint_test_cid("1")],
  )
  assert_true(check_effect_set_footprint_conflicts(members, 2, 1, 16) is Ok(_))
}

///|
test "Effect Set footprint scan is bounded and validates every target" {
  let members = [
    footprint(
      "first",
      ExactTargets,
      footprint_test_cid("a"),
      footprint_test_cid("b"),
      [footprint_test_cid("1"), footprint_test_cid("1")],
    ),
  ]
  assert_true(
    check_effect_set_footprint_conflicts(members, 1, 2, 16)
    is Err(OverlappingTarget),
  )
  members[0] = footprint(
    "first",
    ExactTargets,
    footprint_test_cid("a"),
    footprint_test_cid("b"),
    [footprint_test_cid("1")],
  )
  assert_true(
    check_effect_set_footprint_conflicts(members, 1, 1, 1)
    is Err(CapacityExceeded),
  )
  assert_true(
    check_effect_set_footprint_conflicts(members, 1, 0, 16)
    is Err(CapacityExceeded),
  )
}

///|
test "Effect Set footprint ceilings constrain actual targets without allocating their maximum" {
  let targets = Array::makei(101, index => {
    "sha256:" + @sha.text_hex(index.to_string()).unwrap()
  })
  let entry = footprint(
    "write",
    ExactTargets,
    footprint_test_cid("a"),
    footprint_test_cid("b"),
    targets,
  )
  for ceiling in [100000, 1000000] {
    assert_true(
      check_effect_set_footprint_conflicts([entry], 1, ceiling, 10000) is Ok(_),
    )
  }
  assert_true(
    check_effect_set_footprint_conflicts([entry], 1, 100, 10000)
    is Err(CapacityExceeded),
  )
  assert_true(
    check_effect_set_footprint_conflicts([entry], 1, 1000000, 100)
    is Err(CapacityExceeded),
  )
  let overlapping = targets.copy()
  overlapping[100] = overlapping[0]
  assert_true(
    check_effect_set_footprint_conflicts(
      [{ ..entry, provider_object_identity_cids: overlapping, }],
      1,
      1000000,
      10000,
    )
    is Err(OverlappingTarget),
  )
  assert_true(
    check_effect_set_footprint_conflicts(
      [{ ..entry, provider_boundary_cid: "foreign", }],
      1,
      1000000,
      10000,
    )
    is Err(InvalidFootprint),
  )
  assert_true(
    check_effect_set_footprint_conflicts([entry], 1, -1, 10000)
    is Err(InvalidLimits),
  )
}

///|
test "Effect Set footprint conflicts retain the earliest prior member" {
  let boundary = footprint_test_cid("a")
  let scheme = footprint_test_cid("b")
  let earlier_target = footprint_test_cid("1")
  let later_target = footprint_test_cid("2")
  let first = footprint("first", ExactTargets, boundary, scheme, [
    earlier_target,
  ])
  let id_owner = footprint(
    "second",
    ExactTargets,
    footprint_test_cid("c"),
    scheme,
    [earlier_target],
  )
  let third = footprint("third", ExactTargets, boundary, scheme, [later_target])
  let overlap = footprint("second", ExactTargets, boundary, scheme, [
    later_target, earlier_target,
  ])
  // Target order is different from the order of the owning members.
  assert_true(
    check_effect_set_footprint_conflicts(
      [first, id_owner, third, overlap],
      4,
      5,
      100,
    )
    is Err(OverlappingTarget),
  )
  let later_overlap = {
    ..overlap,
    provider_object_identity_cids: [later_target],
  }
  assert_true(
    check_effect_set_footprint_conflicts(
      [first, id_owner, third, later_overlap],
      4,
      5,
      100,
    )
    is Err(InvalidMember),
  )
  let incompatible = { ..overlap, provider_namespace: "other-org", }
  assert_true(
    check_effect_set_footprint_conflicts(
      [first, id_owner, third, incompatible],
      4,
      5,
      100,
    )
    is Err(UnprovenIndependence),
  )
  assert_true(
    check_effect_set_footprint_conflicts(
      [id_owner, first, third, incompatible],
      4,
      5,
      100,
    )
    is Err(InvalidMember),
  )
  let same_prior = { ..incompatible, effect_id: first.effect_id, }
  assert_true(
    check_effect_set_footprint_conflicts([first, same_prior], 2, 3, 100)
    is Err(InvalidMember),
  )
}

///|
test "Effect Set validates each member before checking earlier members" {
  let target = footprint_test_cid("1")
  let first = footprint(
    "first",
    ExactTargets,
    footprint_test_cid("a"),
    footprint_test_cid("b"),
    [target],
  )
  let malformed = {
    ..first,
    provider_object_identity_cids: [target, "invalid"],
  }
  assert_true(
    check_effect_set_footprint_conflicts([first, malformed], 2, 4, 100)
    is Err(InvalidFootprint),
  )
  let repeated = {
    ..first,
    provider_object_identity_cids: [target, target, "invalid"],
  }
  assert_true(
    check_effect_set_footprint_conflicts([first, repeated], 2, 4, 100)
    is Err(OverlappingTarget),
  )
  assert_true(
    check_effect_set_footprint_conflicts(
      [first, { ..malformed, effect_id: "", provider_namespace: "", }],
      2,
      4,
      100,
    )
    is Err(InvalidMember),
  )
}

///|
test "Effect Set footprint work grows with the number of indexed entries" {
  let boundary = footprint_test_cid("a")
  let scheme = footprint_test_cid("b")
  for (member_count, expected_work) in [(1, 11), (10, 110), (100, 1100)] {
    let target_count = member_count * 10
    let members = Array::makei(member_count, member_index => {
      let targets = Array::makei(10, row => {
        "sha256:" +
        @sha.text_hex((member_index * 10 + row).to_string()).unwrap()
      })
      footprint(
        "write-" + member_index.to_string(),
        ExactTargets,
        boundary,
        scheme,
        targets,
      )
    })
    // Each member and target consumes one work unit, including its index checks.
    assert_eq(
      check_effect_footprint_work(members, member_count, target_count, 10000),
      Ok(expected_work),
    )
    assert_true(
      check_effect_set_footprint_conflicts(
        members, member_count, target_count, expected_work,
      )
      is Ok(_),
    )
    assert_true(
      check_effect_set_footprint_conflicts(
        members,
        member_count,
        target_count,
        expected_work - 1,
      )
      is Err(CapacityExceeded),
    )
    assert_true(
      check_effect_set_footprint_conflicts(
        members,
        member_count,
        target_count - 1,
        10000,
      )
      is Err(CapacityExceeded),
    )
  }
}

///|
test "Effect Set indexed checks preserve small input budgets" {
  let scheme = footprint_test_cid("b")
  let boundaries = Array::makei(8, index => {
    footprint_test_cid(index.to_string())
  })
  let target_cids = Array::makei(64, index => {
    "sha256:" + @sha.text_hex(index.to_string()).unwrap()
  })
  for member_count in 1..<=8 {
    let prior_members = member_count * (member_count - 1) / 2
    for targets_per_member in 0..<=8 {
      let target_count = member_count * targets_per_member
      let validations = member_count + target_count
      let within_member = targets_per_member * (targets_per_member - 1) / 2
      for shared_boundary in [false, true] {
        let members = Array::makei(member_count, member_index => {
          let boundary_index = if shared_boundary { 0 } else { member_index }
          footprint(
            "write-" + member_index.to_string(),
            ExactTargets,
            boundaries[boundary_index],
            scheme,
            Array::makei(targets_per_member, target_index => {
              target_cids[member_index * 8 + target_index]
            }),
          )
        })
        // The old check also scanned every prior member, every earlier target
        // in this member, and every pair of targets sharing a boundary.
        let old_cross_targets = if shared_boundary {
          prior_members * targets_per_member * targets_per_member
        } else {
          0
        }
        let old_work = validations +
          member_count * within_member +
          prior_members +
          old_cross_targets
        assert_eq(
          check_effect_footprint_work(
            members, member_count, target_count, old_work,
          ),
          Ok(validations),
        )
        assert_true(validations <= old_work)
        assert_true(
          check_effect_set_footprint_conflicts(
            members, member_count, target_count, validations,
          )
          is Ok(_),
        )
      }
    }
  }
}
