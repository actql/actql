///|
test "initial Model continuation needs the captured first response and an untouched suffix" {
  let attempt : NativeRecoveredModelAttempt = {
    cid: "sha256:" + "a".repeat(64),
    has_ordinal: true,
  }
  let inspect = (slots : FixedArray[NativeRecoveredModelSlot], reservation) => {
    @model.model_call_recovery_inventory(slots.length(), reservation, slot => {
      Ok(
        match slots[slot] {
          Untouched => (None, 0L)
          Pending(_) => (Some(false), 7L)
          Settled(_) => (Some(true), 12L)
        },
      )
    }).map(inventory => {
      let original : NativeModelRecoveryInventory = { inventory, slots, }
      (original.has_replayable_prefix(), original.is_complete())
    })
  }
  assert_eq(
    inspect([Settled(attempt), Untouched], Some((12L, 2L))).unwrap(),
    (true, false),
  )
  assert_eq(
    inspect([Settled(attempt)], Some((12L, 2L))).unwrap(),
    (false, true),
  )
  assert_eq(inspect([Untouched], None).unwrap(), (false, false))
  assert_eq(
    inspect([Settled(attempt), Pending(attempt), Untouched], Some((19L, 3L))).unwrap(),
    (true, false),
  )
  assert_eq(
    inspect([Pending(attempt), Untouched], Some((7L, 1L))).unwrap(),
    (false, false),
  )
  assert_eq(
    inspect([Settled(attempt), Pending(attempt)], Some((19L, 3L))).unwrap(),
    (false, false),
  )
  assert_eq(
    inspect(
      [Settled({ ..attempt, has_ordinal: false, }), Untouched],
      Some((12L, 2L)),
    ).unwrap(),
    (false, false),
  )
  assert_true(
    inspect([Settled(attempt), Untouched], Some((12L, 3L)))
    is Err(ForeignOriginal),
  )
}
