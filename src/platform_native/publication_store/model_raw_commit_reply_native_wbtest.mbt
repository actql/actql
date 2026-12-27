///|
#cfg(target="native")
test "Model Raw keeps one original holding after the SQLite COMMIT reply is lost" {
  let (store, authority, library, crypto, root) = raw_native_fixture(
    "model-raw-lost-commit-reply",
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let body = b"{\xc3(}"
  let content = "sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08"
  let descriptor = "{\"http_status\":503}"
  let holding = native_payload_cid("raw-lost-reply-holding")
  let sibling_holding = native_payload_cid("raw-sibling-holding")
  let original = (
    native_payload_cid("raw-lost-reply-response"),
    holding,
    descriptor,
    content,
    4,
  )
  let sibling = (
    native_payload_cid("raw-sibling-response"),
    sibling_holding,
    descriptor,
    content,
    4,
  )
  let sibling_owner = store
    .prepare_model_raw_payload_in_scope(sibling, body, crypto, key)
    .unwrap()
  store.with_write(write => sibling_owner.persist(write)).unwrap()
  let sibling_row = store.database
    .read(sibling_owner.table, sibling_holding)
    .unwrap()
  let baseline = store.capacity_usage().unwrap()
  let pending = store
    .prepare_model_raw_payload_in_scope(original, body, crypto, key)
    .unwrap()
  test_payload_admission_lose_commit_reply(store.database, 1)
  assert_true(
    store.with_write(write => pending.persist(write))
    is Err(
      PrivateCaptureRollback(
        Database(@sqlite.Physical("injected lost transaction commit reply")),
        @sqlite.Physical(_),
      ),
    ),
  )
  assert_true(
    store.with_write(write => pending.persist(write)) is Err(CleanupPending),
  )
  assert_true(
    store.database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction),
  )
  assert_true(store.close().unwrap())

  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let saved = reopened.database.read(pending.table, holding).unwrap()
  assert_eq(saved.revision, 0L)
  assert_eq(saved.body, pending.envelope)
  let charged = reopened.capacity_usage().unwrap()
  assert_eq(charged.reserved_objects, baseline.reserved_objects + 1L)
  assert_eq(
    charged.reserved_bytes,
    baseline.reserved_bytes + pending.reserved_bytes(),
  )
  reopened
  .with_publication_read(read => {
    let (extent, _) = reopened
      .observe_entered_model_raw_extent(original, read.rows)
      .unwrap()
    read.verify_original(extent, crypto, key)
  })
  .unwrap()
  let confirmed = reopened.database.read(pending.table, holding).unwrap()
  assert_eq((confirmed.revision, confirmed.body), (saved.revision, saved.body))

  let original_owner = reopened
    .prepare_model_raw_payload_in_scope(original, body, crypto, key)
    .unwrap()
  assert_true(
    reopened.with_write(write => original_owner.retry_cleanup(write)).unwrap(),
  )
  assert_false(
    reopened.with_write(write => original_owner.retry_cleanup(write)).unwrap(),
  )
  let retained = reopened.database
    .read(sibling_owner.table, sibling_holding)
    .unwrap()
  assert_eq(
    (retained.revision, retained.body),
    (sibling_row.revision, sibling_row.body),
  )
  let remaining = reopened.capacity_usage().unwrap()
  assert_eq(
    (remaining.reserved_bytes, remaining.reserved_objects),
    (baseline.reserved_bytes, baseline.reserved_objects),
  )
  assert_true(reopened.close().unwrap())
}
