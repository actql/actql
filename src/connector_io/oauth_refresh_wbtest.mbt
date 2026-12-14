///|
async test "concurrent borrowers share one credential renewal and the same expiry" {
  let owner : OAuthRefresh[String, String] = OAuthRefresh::new()
  let now = Ref(0.0)
  let releases = @cond_var.Cond()
  let entered = @cond_var.Cond()
  let observers = Ref(0)
  let renewals = Ref(0)
  let clock = () => {
    observers.val += 1
    entered.broadcast()
    Ok(now.val)
  }
  let renew = async fn() noraise {
    renewals.val += 1
    entered.broadcast()
    releases.wait()
    Ok("example")
  }
  @async.with_task_group(group => {
    let first = group.spawn(() => owner.resolve(10.0, clock, renew))
    while renewals.val == 0 {
      entered.wait()
    }
    let second = group.spawn(() => owner.resolve(10.0, clock, renew))
    while observers.val < 2 {
      entered.wait()
    }
    releases.broadcast()
    assert_true(first.wait() is Ok("example"))
    assert_true(second.wait() is Ok("example"))
  })
  assert_true(owner.resolve(10.0, clock, renew) is Ok("example"))
  assert_eq(renewals.val, 1)
}

///|
async test "invalidation fences the original credential renewal before it is published" {
  let owner : OAuthRefresh[String, String] = OAuthRefresh::new()
  let renew : async () -> Result[String, String] noraise = fn() {
    if !owner.invalidate(None) {
      abort("expected active renewal")
    }
    Ok("old")
  }
  assert_true(owner.resolve(10.0, () => Ok(0.0), renew) is Err(Invalidated))
  assert_true(
    owner.resolve(10.0, () => Ok(0.0), fn() { Ok("new") }) is Ok("new"),
  )
  assert_false(owner.invalidate(Some("old")))
  assert_true(owner.invalidate(Some("new")))
}
