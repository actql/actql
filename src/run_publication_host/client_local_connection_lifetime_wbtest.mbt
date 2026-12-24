///|
test "Local connection leases close independently of the Host" {
  let owner = ClientLocalConnectionOwner::new()
  let first = owner.connect().unwrap()
  let second = owner.connect().unwrap()
  assert_false(owner.begin_close())
  assert_true(first.is_open())
  assert_true(second.is_open())
  first.seal()
  assert_false(first.is_open())
  assert_true(second.is_open())
  assert_false(owner.begin_close())
  first.release()
  first.seal()
  first.release()
  assert_false(owner.begin_close())
  assert_true(second.is_open())
  second.release()
  assert_false(owner.begin_close())
  second.seal()
  second.release()
  assert_true(owner.begin_close())
  assert_true(owner.begin_close())
  assert_true(owner.connect() is None)
}

///|
async test "Host closing seals admission and waits only for actual lease returns" {
  let owner = ClientLocalConnectionOwner::new()
  let lease = owner.connect().unwrap()
  owner.stop_accepting()
  assert_true(owner.connect() is None)
  assert_false(owner.await_returns(1))
  assert_true(lease.is_open())
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      @async.sleep(1)
      lease.seal()
      lease.release()
    })
    assert_true(owner.await_returns(100))
  })
  assert_true(owner.begin_close())
}
