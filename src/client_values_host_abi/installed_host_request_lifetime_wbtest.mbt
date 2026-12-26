///|
extern "js" fn failed_test_host_request() -> @js_async.Promise[Unit] = "() => Promise.reject(new Error('Original request refused'))"

///|
extern "js" fn original_test_host_close_reply() -> @js_async.Promise[
  InstalledHostCloseReply,
] = "() => Promise.resolve({closed: true})"

///|
async test "Host drains the original rejected request before a reentrant close" {
  let owner = client_values_host_open_requests()
  let close_calls = Ref(0)
  let refused = Ref(0)
  let joined_close = Ref(false)
  let cleared_before_close = Ref(false)
  let first_close = Ref(None)
  let close_host = () => {
    cleared_before_close.val = owner.handling.is_empty()
    close_calls.val += 1
    original_test_host_close_reply()
  }
  let request = owner.handle(
    () => {
      let original_registered = owner.handling.length() == 1
      let pending = owner.close(close_host)
      first_close.val = Some(pending)
      joined_close.val = original_registered &&
        close_calls.val == 0 &&
        physical_equal(pending, owner.close(close_host))
      failed_test_host_request()
    },
    () => abort("original request must enter"),
  )
  assert_eq(owner.handling.length(), 1)
  let request_failed = try request.wait() catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(request_failed)
  assert_true(joined_close.val)
  first_close.val.unwrap().wait() |> ignore
  assert_eq(close_calls.val, 1)
  assert_true(cleared_before_close.val)
  owner
  .handle(() => abort("a late request must not reenter the Host"), () => {
    @js_async.Promise::from_async(() => refused.val += 1)
  })
  .wait()
  assert_eq(refused.val, 1)
  assert_true(owner.handling.is_empty())
}
