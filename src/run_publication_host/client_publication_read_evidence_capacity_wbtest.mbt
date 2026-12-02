///|
test "read evidence accounts for one actual row and bytes per logical request" {
  assert_eq(client_publication_read_evidence_limits().rows, 64L)
  assert_eq(client_publication_read_evidence_limits().body_bytes, 65536L)
  assert_true(
    client_publication_read_evidence_append_fits(
      { rows: 63L, body_bytes: 65535L, },
      1L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: 64L, body_bytes: 64L, },
      1L,
    ),
  )
  assert_false(
    client_publication_read_evidence_append_fits(
      { rows: 63L, body_bytes: 65535L, },
      2L,
    ),
  )
  assert_true(
    client_publication_read_evidence_append_fits(
      { rows: 0L, body_bytes: 0L, },
      65536L,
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
      maximum.rows != 64L ||
      maximum.body_bytes != 65536L {
      return Err("wrong original scope query")
    }
    calls.val += 1
    Ok({ rows: 63L, body_bytes: 65535L, })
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
    (65536L, 1L),
  )
  assert_eq(
    (reserved.maximum.reserved_bytes, reserved.maximum.reserved_objects),
    (67108864L, 1024L),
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
  assert_eq(calls.val, 2)
  assert_true(
    prepare_client_publication_read_evidence_reservation(scope, 1024L, 1L, (
      _,
      _,
    ) => Err("physical refusal"))
    is Err("physical refusal"),
  )
}
