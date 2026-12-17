///|
test "managed Store ports preserve current Read and the original cleanup route" {
  let routes : Array[Int32] = []
  let current = Ref(false)
  let cleanup = Ref(false)
  let pending = Ref(true)
  let publication_attempts = Ref(0)
  let original = managed_pinned_store_operation({
    route: tag => {
      routes.push(tag)
      0
    },
    read_current: () => current.val,
    pending: () => pending.val,
    cleanup_only: () => cleanup.val,
    close_original: () => !pending.val,
    prepare_publication: (_, _, _, _) => {
      publication_attempts.val += 1
      0
    },
    prepare_delivery: _ => 0,
    prepare_workspace: (_, _, _, _) => 0,
  })
  original.activate().unwrap()
  assert_true(
    original.prepare_publication_construction(8L, 8L, 0L, true) is Err(_),
  )
  assert_eq(publication_attempts.val, 0)
  current.val = true
  original.prepare_publication_construction(8L, 8L, 0L, true).unwrap()
  assert_eq(publication_attempts.val, 1)
  original.enter_cleanup_work().unwrap()
  original.leave_store().unwrap()
  cleanup.val = true
  original.enter_cleanup_work().unwrap()
  original.leave_store().unwrap()
  assert_eq(routes, [-1, 0, 3, 4, 3])
  assert_eq(original.pending_scope().unwrap(), true)
  assert_true(original.close_checked() is Err(_))
  pending.val = false
  original.close_checked().unwrap()
}
