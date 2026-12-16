///|
test "Result staging preserves its original namespace, names and record bytes" {
  let run = payload_cid("a")
  let attempt = payload_cid("b")
  let generation = payload_cid("c")
  let index_key = "d".repeat(64)
  let directory = "alloc-" + "c".repeat(64) + "-1"
  let pending = run +
    "|" +
    attempt +
    "|" +
    index_key +
    "|43|" +
    directory +
    "/payload"
  let record = PublicationResultStagingRecord::prepare(
    run, attempt, generation, index_key, 43L,
  ).unwrap()
  assert_eq(PUBLICATION_RESULT_STAGING_NAMESPACE, "publication_result_staging")
  assert_eq(record.directory(), directory)
  assert_eq(record.reservation(), "stage-" + "c".repeat(64))
  assert_eq(record.encode(), @utf8.encode(pending))
  let identity : PublicationPayloadOwnership = { device: 3UL, inode: 7UL, }
  assert_true(record.allocation_ownership(@utf8.encode(directory)) is Ok(None))
  assert_true(
    record.allocation_ownership(
      encode_publication_payload_allocation(directory, Some(identity)),
    )
    is Ok(Some({ device: 3UL, inode: 7UL, })),
  )
  for body in [directory + "|03|7", directory + "|3|", directory + "0|3|7"] {
    assert_true(
      record.allocation_ownership(@utf8.encode(body)) is Err(StateCollision),
    )
  }
  let index_cid = payload_cid("d")
  let digest = payload_cid("e")
  let committed = pending + "|" + index_cid + "|object|17|" + digest
  assert_eq(
    record.encode_committed(index_cid, "object", 17L, digest),
    @utf8.encode(committed),
  )
  for (revision, wire) in [(0L, pending), (1L, committed)] {
    let selected = PublicationResultStagingRecord::decode(
      generation,
      revision,
      @utf8.encode(wire),
    ).unwrap()
    assert_eq(selected.generation, generation)
    assert_eq(selected.encode(), record.encode())
  }
}

///|
test "Result staging refuses a foreign allocation and inconsistent revision" {
  let run = payload_cid("a")
  let attempt = payload_cid("b")
  let generation = payload_cid("c")
  let index_key = "d".repeat(64)
  let record = PublicationResultStagingRecord::prepare(
    run, attempt, generation, index_key, 43L,
  ).unwrap()
  let pending = record.encode()
  let committed = record.encode_committed(
    payload_cid("d"),
    "object",
    17L,
    payload_cid("e"),
  )
  for
    (key, revision, body) in [
      (payload_cid("f"), 0L, pending),
      (generation, 1L, pending),
      (generation, 0L, committed),
      (generation, 2L, committed),
      (
        generation,
        0L,
        @utf8.encode(
          run +
          "|" +
          attempt +
          "|" +
          index_key +
          "|043|" +
          record.directory() +
          "/payload",
        ),
      ),
    ] {
    assert_true(
      PublicationResultStagingRecord::decode(key, revision, body)
      is Err(StateCollision),
    )
  }
}

///|
test "Result staging grows only its existing reservation through the byte ceiling" {
  let record = PublicationResultStagingRecord::prepare(
    payload_cid("a"),
    payload_cid("b"),
    payload_cid("c"),
    "d".repeat(64),
    43L,
  ).unwrap()
  assert_eq(record.reserve_append(0L, 4L, 43L), Some(4L))
  assert_eq(record.reserve_append(4L, 5L, 43L), Some(8L))
  assert_eq(record.reserve_append(19L, 30L, 33L), Some(33L))
  assert_eq(record.reserve_append(33L, 43L, 43L), Some(43L))
  assert_eq(record.reserve_append(33L, 43L, 42L), None)
  assert_eq(record.reserve_append(43L, 44L, 100L), None)
  assert_eq(record.reserve_append(8L, 7L, 43L), None)
}
