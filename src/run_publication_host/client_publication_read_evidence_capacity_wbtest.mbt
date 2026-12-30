///|
test "read evidence charges actual bytes without consuming retained Result slots" {
  let capacity : ClientJournalPhysicalCapacity = {
    reserved_bytes: 709200L,
    reserved_objects: 1L,
  }
  fn plan(
    rows : Int64,
    bytes : Int64,
    delta : Int64,
  ) -> ClientPublicationReadEvidenceReservation? {
    prepare_client_publication_read_evidence_reservation(
      "request",
      capacity,
      delta,
      (_, _) => {
        (
          Ok({ rows, body_bytes: bytes, }) :
          Result[ClientJournalPhysicalInventory, Unit])
      },
    ).unwrap()
  }
  let fit = plan(199L, 705654L, 3546L).unwrap()
  assert_eq(
    (fit.amount.reserved_bytes, fit.amount.reserved_objects),
    (3546L, 0L),
  )
  assert_true(plan(199L, 705654L, 3547L) is None)
  assert_true(plan(1025L, 705654L, 1L) is Some(_))
  assert_true(plan(200L, 199L, 1L) is None)
  assert_true(plan(0L, 0L, 65536L) is Some(_))
  assert_true(plan(0L, 0L, 0L) is None)
  assert_true(plan(-1L, 0L, 1L) is None)
  assert_true(plan(1L, 9223372036854775807L, 1L) is None)
}

///|
test "first evidence reservation preserves exact scope inventory and profile bounds" {
  let scope = "sha256:" + "a".repeat(64)
  let maximum : ClientJournalPhysicalCapacity = {
    reserved_bytes: 100000L,
    reserved_objects: 1024L,
  }
  let calls = Ref(0)
  let result = prepare_client_publication_read_evidence_reservation(
      scope,
      maximum,
      1L,
      (name, limit) => {
        if name != scope ||
          limit.rows != maximum.reserved_bytes ||
          limit.body_bytes != maximum.reserved_bytes {
          return Err("wrong scope")
        }
        calls.val += 1
        Ok({ rows: 63L, body_bytes: 65535L, })
      },
    )
    .unwrap()
    .unwrap()
  assert_eq(result.key.key, scope)
  assert_eq(calls.val, 1)
  let measured = result.previous
  assert_true(client_read_evidence_charge_matches(measured, measured))
  assert_false(
    client_read_evidence_charge_matches(measured, {
      ..measured,
      reserved_bytes: 65536L,
    }),
  )
  assert_false(
    client_read_evidence_charge_matches(measured, {
      ..measured,
      reserved_objects: 1L,
    }),
  )
  assert_false(
    client_read_evidence_charge_matches(measured, {
      reserved_bytes: 65536L,
      reserved_objects: 1L,
    }),
  )
  assert_true(
    prepare_client_publication_read_evidence_reservation(scope, maximum, 1L, (
      _,
      _,
    ) => Err("physical refusal"))
    is Err("physical refusal"),
  )
}
