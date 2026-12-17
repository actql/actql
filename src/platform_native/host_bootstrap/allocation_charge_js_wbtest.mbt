///|
test "managed bootstrap quotes the actual logical allocation without reserving it" {
  let original = Ref(0)
  let source = "0123456789012345678901234567890123456789"
  let recipe = Bytes::make(32, 17)
  let supplier = prepare_installed_arena_supplier(
    original,
    source,
    recipe,
    1L,
    65536L,
    {
      planning_work: 20,
      attempts: 8,
      holdings: 4,
      transfer_bytes: 0L,
      retained_bytes: 0L,
      execution_bytes: 65536L,
    },
    65536L,
  ).unwrap()
  guard supplier.acquire(original) is Ok(Acquired(host)) else {
    fail("expected the managed arena to be available")
  }
  assert_eq(host.allocation_charge(original, 17L), Err(Unavailable))
  host.claim(original, source, recipe, 1L).unwrap()
  let before = host.capacity_usage().allocated
  assert_eq(host.allocation_charge(Ref(0), 17L), Err(ForeignOriginal))
  assert_eq(host.allocation_charge(original, 17L), Ok(17L))
  assert_eq(host.capacity_usage().allocated, before)
  let allocation = host.allocate(original, 17L).unwrap()
  assert_eq(host.capacity_usage().allocated, before + 17L)
  host.retire(original, allocation).unwrap()
  assert_eq(host.capacity_usage().allocated, before)
  host.try_close(original).unwrap()
}
