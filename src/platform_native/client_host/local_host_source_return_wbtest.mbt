///|
test "HTTP Source return keeps the original Reader and Root without retrying a returned sibling" {
  let (path, root_opening, custody) = product_staging_test_roots(
    name="source-return-siblings",
  )
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let ready = Ref(false)
  defer {
    ready.val = true
    ignore(cleanup.close())
  }
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  cleanup.retain(() => root.close() is Ok(_))
  let bytes = b"original Source"
  let generation = local_adoption_write(root, "input.txt", bytes).unwrap()
  let original = root.open_reader("input.txt", generation).unwrap()
  let attempts = Ref(0)
  cleanup.retain(() => {
    attempts.val += 1
    ready.val && original.close() is Ok(_)
  })
  let sibling = root.open_reader("input.txt", generation).unwrap()
  let sibling_closes = Ref(0)
  cleanup.retain(() => {
    sibling_closes.val += 1
    sibling.close() is Ok(_)
  })

  assert_false(cleanup.close())
  assert_false(cleanup.returned())
  assert_eq(attempts.val, 1)
  assert_eq(sibling_closes.val, 1)
  assert_true(sibling.next(1) is Err(@filesystem.ReaderClosed))
  assert_true(root.private_ownership() is Ok(_))
  assert_eq(original.next(bytes.length()).unwrap().bytes, bytes)
  original.finish().unwrap()

  ready.val = true
  assert_true(cleanup.close())
  assert_true(cleanup.returned())
  assert_true(original.next(1) is Err(@filesystem.ReaderClosed))
  assert_true(root.private_ownership() is Err(_))
  assert_true(cleanup.close())
  assert_eq(attempts.val, 2)
  assert_eq(sibling_closes.val, 1)
}

///|
test "verified HTTP return retires only that loan before the enclosing Read closes" {
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let sent_returns = Ref(0)
  let return_sent = () => {
    sent_returns.val += 1
    true
  }
  let ready = Ref(false)
  let pending_returns = Ref(0)
  let return_pending = () => {
    pending_returns.val += 1
    ready.val
  }
  assert_true(cleanup.returned())
  cleanup.retain(return_sent)
  cleanup.retain(return_pending)

  assert_true(return_sent())
  cleanup.acknowledge_returned(return_sent)
  assert_false(cleanup.returned())
  assert_false(cleanup.return_children())
  assert_false(cleanup.closing)
  assert_eq(sent_returns.val, 1)
  assert_eq(pending_returns.val, 1)

  ready.val = true
  assert_true(cleanup.return_children())
  assert_true(cleanup.returned())
  assert_false(cleanup.closing)
  assert_true(cleanup.close())
  assert_true(cleanup.closing)
  assert_eq(sent_returns.val, 1)
  assert_eq(pending_returns.val, 2)
}
