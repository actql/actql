///|
test "Result staging commits once and reclaims only an unpublished original" {
  let pending = b"pending"
  let committed = b"committed"
  let changed = b"changed"
  assert_true(
    publication_result_staging_commit_needed(0L, pending, committed) is Ok(true),
  )
  assert_true(
    publication_result_staging_commit_needed(1L, committed, committed)
    is Ok(false),
  )
  assert_true(
    publication_result_staging_commit_needed(1L, changed, committed)
    is Err(StateCollision),
  )
  assert_true(publication_result_staging_recovery_matches(0L, pending, None))
  assert_false(publication_result_staging_recovery_matches(1L, committed, None))
  assert_true(
    publication_result_staging_recovery_matches(
      1L,
      committed,
      Some(() => committed),
    ),
  )
  assert_false(
    publication_result_staging_recovery_matches(
      1L,
      changed,
      Some(() => committed),
    ),
  )
  assert_false(
    publication_result_staging_recovery_matches(
      0L,
      pending,
      Some(() => committed),
    ),
  )
}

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
