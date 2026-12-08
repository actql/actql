///|
fn reference_pair_value(identity : String, live : Ref[Bool]) -> Value {
  capture(
    issued_resource_value(
      select_checked_contract(
        "{\"type\":\"resource_ref\",\"nullable\":false,\"resource_kind\":\"mail/message\"}",
      ),
      identity,
      live,
    ).value,
  )
}

///|
test "prepared reference keys charge their complete canonical CIDs before comparison" {
  let live = Ref(true)
  let left = reference_pair_value(
    "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd", live,
  )
  let right = reference_pair_value(
    "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee", live,
  )
  let exact : ControlBudget = { remaining: 144, max_frames: 1, }
  let short : ControlBudget = { remaining: 143, max_frames: 1, }
  for control in [exact, short] {
    assert_true(charge_prepared_key(control, left, 1L))
  }
  assert_true(charge_prepared_key(exact, right, 1L))
  assert_false(charge_prepared_key(short, right, 1L))
  assert_eq(exact.remaining, 0)
  assert_true(compare_prepared_complete(left, left) is Ok(0))
  assert_true(compare_prepared_complete(left, right) is Ok(-1))
}

///|
test "prepared reference comparison still refuses revoked and foreign-domain keys" {
  let live = Ref(true)
  let resource = reference_pair_value(
    "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd", live,
  )
  let content = capture(
    issued_content_value(
      select_checked_contract(
        "{\"type\":\"content_ref\",\"nullable\":false,\"media_type\":\"application/json\"}",
      ),
      live,
    ).value,
  )
  assert_true(
    compare_prepared_complete(resource, content)
    is Err(Comparison(ComparisonDomainNotImplemented)),
  )
  live.val = false
  assert_true(
    compare_prepared_complete(resource, resource)
    is Err(Comparison(InvalidOperand)),
  )
}
