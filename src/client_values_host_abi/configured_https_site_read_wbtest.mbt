///|
extern "js" fn absent_configured_https_site() -> NodeConfiguredHttpsSite =
  #| () => undefined

///|
test "HTTPS without an adopted Site decodes an absent physical port" {
  assert_true(absent_configured_https_site().physical_ports() is None)
}

///|
async test "HTTPS Site returns the same cleanup after the physical acknowledgement" {
  let closes = Ref(0)
  let retire = retry_site_physical_close(() => {
    @js_async.Promise::from_async(() => {
      closes.val += 1
      closes.val == 2
    })
  })
  assert_false(retire())
  assert_false(retire())
  @async.sleep(1)
  assert_eq(closes.val, 1)
  assert_false(retire())
  assert_false(retire())
  @async.sleep(1)
  assert_eq(closes.val, 2)
  assert_true(retire())
  assert_true(retire())
  assert_eq(closes.val, 2)
}
