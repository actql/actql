///|
#cfg(target="native")
test "empty and short payload reads keep their original reservation through EOF" {
  let (store, authority, _, _) = native_payload_fixture("reader-extent", 31L).unwrap()
  for (label, bytes) in [("empty", b""), ("short", b"abcd")] {
    let request = native_payload_request(
      authority,
      label,
      31L,
      row_count=if bytes.is_empty() { 0L } else { 1L },
    )
    let writer = store.begin_payload(request).unwrap()
    if !bytes.is_empty() {
      writer.append(bytes).unwrap()
    }
    let seal = writer.seal().unwrap()
    let generation = seal.material_generation_cid
    let reader = store
      .open_payload_reader(generation, expected_seal=seal)
      .unwrap()
    let pieces : Array[Bytes] = []
    if !bytes.is_empty() {
      pieces.push(reader.next(3).unwrap().bytes)
      pieces.push(reader.next(65536).unwrap().bytes)
    }
    let end = reader.next(65536).unwrap()
    assert_true(end.eof)
    assert_eq(end.bytes, b"")
    assert_true(store.reclaim_payload(generation) is Err(ReaderBusy))
    let held = store.capacity_usage().unwrap()
    assert_eq(held.reserved_bytes, 31L)
    assert_eq(held.reserved_objects, 1L)
    reader.finish().unwrap()
    reader.close().unwrap()
    assert_true(reader.next(1) is Err(Closed))
    store.reclaim_payload(generation).unwrap()
    let released = store.capacity_usage().unwrap()
    assert_eq(released.reserved_bytes, 0L)
    assert_eq(released.reserved_objects, 0L)
    if !bytes.is_empty() {
      assert_eq(pieces, [b"abc", b"d"])
    }
  }
  assert_true(store.close().unwrap())
}
