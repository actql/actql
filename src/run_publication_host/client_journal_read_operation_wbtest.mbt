///|
test "invalidated Journal Read facts still block nested entry until return" {
  let idle = client_journal_read_operation_idle()
  assert_false(idle.is_entered())
  assert_false(idle.may_reuse())
  assert_false(idle.is_invalidated())
  let entered = idle.invalidate().try_enter().unwrap()
  assert_true(entered.is_entered())
  assert_true(entered.may_reuse())
  assert_false(entered.is_invalidated())
  assert_true(entered.try_enter() is None)
  let invalidated = entered.invalidate()
  assert_true(invalidated.is_entered())
  assert_false(invalidated.may_reuse())
  assert_true(invalidated.is_invalidated())
  assert_true(invalidated.invalidate().try_enter() is None)
  let next = client_journal_read_operation_idle().try_enter().unwrap()
  assert_true(next.may_reuse())
}
