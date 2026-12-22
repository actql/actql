///|
#cfg(target="js")
test "the pinned Journal retires an exact body above its default mutation ceiling" {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let database = open_host_journal(root + "/journal.sqlite3", true, 131072L).unwrap()
  defer database.close()
  let original = Bytes::makei(200880, index => index.to_byte())
  let different = Bytes::makei(200880, index => (index + 1).to_byte())
  let extent = original.length().to_int64()
  let write = database.enter_store_operation(None).unwrap()
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  write
  .insert_with_body_extent("evidence", "original", original, extent)
  .unwrap()
  |> ignore
  database.commit().unwrap()
  assert_true(
    write.remove_exact_with_body_extent(
      "evidence", "original", 0L, original, extent,
    )
    is Err(_),
  )
  database.begin_immediate().unwrap()
  assert_true(
    write.remove_exact("evidence", "original", 0L, original)
    is Err(BodyTooLarge),
  )
  assert_true(
    write.remove_exact_with_body_extent(
      "evidence",
      "original",
      0L,
      original,
      extent - 1L,
    )
    is Err(InvalidLimit),
  )
  assert_true(
    write.remove_exact_with_body_extent(
      "evidence", "original", 1L, original, extent,
    )
    is Err(Collision),
  )
  assert_true(
    write.remove_exact_with_body_extent(
      "evidence", "original", 0L, different, extent,
    )
    is Err(Collision),
  )
  write
  .remove_exact_with_body_extent("evidence", "original", 0L, original, extent)
  .unwrap()
  database.rollback().unwrap()
  let header = database.observe_body_extent("evidence", "original").unwrap()
  assert_eq(
    database.read_exact_body_extent("evidence", "original", header).unwrap().body,
    original,
  )
  database.begin_immediate().unwrap()
  write
  .remove_exact_with_body_extent("evidence", "original", 0L, original, extent)
  .unwrap()
  database.commit().unwrap()
  assert_true(
    database.observe_body_extent("evidence", "original") is Err(NotFound),
  )
}
