///|
test "read evidence accounts for one actual row and bytes per logical request" {
  assert_eq(client_publication_read_evidence_limits().rows, 512L)
  assert_eq(client_publication_read_evidence_limits().body_bytes, 524288L)
  assert_true(
    client_publication_read_evidence_append_fits(
      { rows: 511L, body_bytes: 524287L, },
      1L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: 512L, body_bytes: 512L, },
      1L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: 511L, body_bytes: 524287L, },
      2L,
    ),
  )
  assert_true(
    client_publication_read_evidence_append_fits(
      { rows: 0L, body_bytes: 0L, },
      524288L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: 0L, body_bytes: 0L, },
      0L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: -1L, body_bytes: 0L, },
      1L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: 1L, body_bytes: 9223372036854775807L, },
      1L,
    ),
  )
}

///|
test "first evidence reservation preserves exact scope inventory and profile bounds" {
  let scope = "sha256:" + "a".repeat(64)
  let calls = Ref(0)
  fn observed(
    scope_input : String,
    maximum : ClientJournalPhysicalInventory,
  ) -> Result[ClientJournalPhysicalInventory, String] {
    if scope_input != scope ||
      maximum.rows != 512L ||
      maximum.body_bytes != 524288L {
      return Err("wrong original scope query")
    }
    calls.val += 1
    Ok({ rows: 511L, body_bytes: 524287L, })
  }
  let reserved = prepare_client_publication_read_evidence_reservation(
      scope, 1024L, 1L, observed,
    )
    .unwrap()
    .unwrap()
  assert_eq(reserved.key.key, scope)
  assert_false(reserved.insert_required)
  assert_eq(
    (reserved.amount.reserved_bytes, reserved.amount.reserved_objects),
    (524288L, 1L),
  )
  assert_eq(
    (reserved.maximum.reserved_bytes, reserved.maximum.reserved_objects),
    (536870912L, 1024L),
  )
  assert_true(
    prepare_client_publication_read_evidence_reservation(
      scope, 1024L, 2L, observed,
    )
    is Ok(None),
  )
  assert_true(
    prepare_client_publication_read_evidence_reservation(
      scope, 9223372036854775807L, 1L, observed,
    )
    is Ok(None),
  )
  // One evidence body keeps its own 64 KiB ceiling: one byte above refuses
  // before the scope inventory is queried.
  assert_true(
    prepare_client_publication_read_evidence_reservation(
      scope, 1024L, 65537L, observed,
    )
    is Ok(None),
  )
  assert_eq(calls.val, 2)
  assert_true(
    prepare_client_publication_read_evidence_reservation(scope, 1024L, 1L, (
      _,
      _,
    ) => Err("physical refusal"))
    is Err("physical refusal"),
  )
}
