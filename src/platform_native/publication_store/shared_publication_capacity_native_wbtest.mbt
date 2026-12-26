///|
#cfg(target="native")
test "Values, keyed Raw and Effect capture share both Store limits until each return is confirmed" {
  let label = "shared-values-raw-effect"
  let (authority, library, root) = native_payload_test_location(label).unwrap()
  let crypto = store_private_result_test_crypto().unwrap()
  let limit = 65536L
  let store = open_store(library, root, authority, limit, 5L, 65536L).unwrap()
  let usage = () => {
    let current = store.capacity_usage().unwrap()
    (current.reserved_bytes, current.reserved_objects)
  }
  let allocate = (name, size) => {
    store.begin_payload(native_payload_request(authority, name, size))
  }
  let values = native_commit_fixture(store, authority, label)
  let raw = raw_native_custody(store, authority, crypto)
  raw.reserve().unwrap()
  raw.persist(200, b"original").unwrap()
  // The sealed Values allocation and the Raw descriptor and response
  // remain live throughout both admission failures.
  let base = 64L + 5728L
  assert_eq(usage(), (base, 3L))
  let holding = @publication.effect_computation_record_holding_cid(
    values.run_definition,
    authority,
  ).unwrap()
  let cid = @publication.publication_contract_identity(values.captured_run)
  let wire = @publication.publication_contract_json(values.captured_run)
  let key = Bytes::make(32, 0x32)
  let effect = prepare_private_effect_custody(
    store, holding, "effect_capture", cid, wire, "effect_capture_custody", "effect-capture",
    "retired", crypto, key,
  ).unwrap()
  let available = limit - base - effect.reserved_bytes()
  assert_true(available > 1L)
  let excess = allocate("values-first", available + 1L).unwrap()
  assert_true(
    store.with_write(write => effect.persist(write))
    is Err(Database(@sqlite.CapacityExceeded)),
  )
  assert_eq(usage(), (base + available + 1L, 4L))
  assert_true(
    store.database.read("effect_capture_custody", holding)
    is Err(@sqlite.NotFound),
  )
  excess.cancel().unwrap()
  store.with_write(write => effect.persist(write)).unwrap()
  let encrypted = stored_private_receipt(effect)
  let used = base + encrypted.length().to_int64()
  assert_eq(usage(), (used, 4L))
  assert_eq(
    crypto.open_private_evidence(key, "effect_capture", cid, encrypted).unwrap(),
    @utf8.encode(wire),
  )
  assert_true(
    crypto.open_private_evidence(
      raw.private_custody.key,
      "effect_capture",
      cid,
      encrypted,
    )
    is Err(@signature.CipherRejected),
  )
  assert_true(
    allocate("one-byte-over", limit - used + 1L)
    is Err(Database(@sqlite.CapacityExceeded)),
  )
  let last = allocate("last-object", 1L).unwrap()
  assert_eq(usage(), (used + 1L, 5L))
  assert_true(
    allocate("over-objects", 1L) is Err(Database(@sqlite.CapacityExceeded)),
  )

  // A durable terminal marker alone cannot lend the reservation to Values.
  store.allocation_failure.val = Some(step => {
    if step == "effect-capture-before-capacity-release" {
      Some(StateCollision)
    } else {
      None
    }
  })
  let retire = () => store.with_write(write => effect.retry_cleanup(write))
  assert_true(retire() is Err(StateCollision))
  assert_eq(usage(), (used + 1L, 5L))
  assert_true(
    allocate("still-held", 1L) is Err(Database(@sqlite.CapacityExceeded)),
  )
  store.allocation_failure.val = None
  assert_true(retire().unwrap())
  assert_false(retire().unwrap())
  assert_eq(usage(), (base + 1L, 4L))
  let exact = allocate("returned-slot", limit - base - 1L).unwrap()
  assert_eq(usage(), (limit, 5L))
  assert_eq(raw.confirm().unwrap().body, b"original")
  exact.cancel().unwrap()
  last.cancel().unwrap()
  assert_eq(usage(), (base, 3L))
  assert_true(raw.retry_cleanup().unwrap())
  assert_eq(usage(), (64L, 1L))
  store.reclaim_payload(values.material_generation_cid).unwrap()
  assert_eq(usage(), (0L, 0L))
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}
