///|
test "recovered Model capacity counts the exact original Entry and settlement prefix" {
  let prefix = Some({ next: 0, rows: 0L, })
  let observe = Some(slot => Ok(slot == 0))
  assert_true(
    admit_entry_capacity_predecessor(2, 0L, Some((200L, 3L)), prefix, observe)
    is Ok((200L, 3L)),
  )
  assert_true(
    admit_entry_capacity_predecessor(2, 1L, Some((250L, 4L)), prefix, observe)
    is Ok((250L, 4L)),
  )
  for invalid_count in [2L, 4L] {
    assert_true(
      admit_entry_capacity_predecessor(
        2,
        0L,
        Some((200L, invalid_count)),
        prefix,
        observe,
      )
      is Err(ForeignOriginal),
    )
  }
  let missing_entry = Some(slot => {
    if slot == 0 {
      Ok(true)
    } else {
      Err(ModelCallEntryJournalIssue::ForeignOriginal)
    }
  })
  assert_true(
    admit_entry_capacity_predecessor(
      2,
      0L,
      Some((200L, 3L)),
      prefix,
      missing_entry,
    )
    is Err(ForeignOriginal),
  )
}

///|
test "recovered Model capacity reads each predecessor once as its owner advances" {
  let prefix = { next: 0, rows: 0L, }
  let reads = Ref(0)
  let observe = Some(slot => {
    reads.val += 1
    Ok(slot != 0)
  })
  for slot in 1..<=1000 {
    let before = slot.to_int64() * 2L - 1L
    let entry = admit_entry_capacity_predecessor(
      slot,
      0L,
      Some((1000L, before)),
      Some(prefix),
      observe,
    ).unwrap()
    assert_eq(reads.val, slot)
    let written : ModelCallEntryJournalCapacity = {
      scope: (entry.0 + 1L, entry.1 + 1L),
      namespace_totals: (1L, entry.0 + 1L, entry.1 + 1L),
      store_reservations: 1L,
      verified_prefix: Some((prefix, slot, entry.1)),
    }
    assert_eq(prefix.next, slot - 1)
    written.acknowledge()
    written.acknowledge()
    assert_true(
      admit_entry_capacity_predecessor(
        slot,
        1L,
        Some((1001L, before + 1L)),
        Some(prefix),
        observe,
      )
      is Ok(_),
    )
    assert_eq(reads.val, slot)
  }
  assert_true(
    admit_entry_capacity_predecessor(
      1000,
      1L,
      Some((1001L, 2001L)),
      Some(prefix),
      observe,
    )
    is Err(ForeignOriginal),
  )
}

///|
test "recovered Model capacity reuses the prefix already verified during restore" {
  let prefix = Some({ next: 1000, rows: 1999L, })
  let observe = Some(_ => {
    abort("The original restore already verified the prefix")
  })
  assert_true(
    admit_entry_capacity_predecessor(
      1000,
      0L,
      Some((1024L, 1999L)),
      prefix,
      observe,
    )
    is Ok((1024L, 1999L)),
  )
  assert_true(
    admit_entry_capacity_predecessor(
      1000,
      0L,
      Some((1024L, 2000L)),
      prefix,
      observe,
    )
    is Err(ForeignOriginal),
  )
}

///|
test "Model recovery keeps a partially recorded call out of the send mask" {
  let read_points : Array[(String, String)] = []
  let attempts = ["settled-attempt", "entered-attempt", "untouched-attempt"]
  let inventory = model_call_recovery_inventory(3, Some((24L, 3L)), slot => {
    let attempt = attempts[slot]
    read_model_call_recovery_points(
      attempt,
      10L,
      6L,
      slot < 2,
      point => {
        read_points.push((point.namespace_name, point.key))
        let bytes = match (slot, point.namespace_name) {
          (0, "client_model_call_originals") => 10L
          (0, "client_model_call_settlements") => 6L
          (1, "client_model_call_originals") => 8L
          _ => 0L
        }
        Ok(
          if bytes == 0L {
            None
          } else {
            Some({ key: point.key, revision: 0L, body_bytes: bytes, })
          },
        )
      },
      ForeignOriginal,
    )
  }).unwrap()
  assert_eq(read_points, [
    ("client_model_call_originals", attempts[0]),
    ("client_model_call_settlements", attempts[0]),
    ("client_model_call_originals", attempts[1]),
    ("client_model_call_settlements", attempts[1]),
    ("client_model_call_originals", attempts[2]),
    ("client_model_call_settlements", attempts[2]),
  ])
  assert_eq(inventory.entered_slots, 2)
  assert_eq(inventory.observed_rows, 3L)
  assert_true(inventory.unresolved)
  assert_eq(
    Array::makei(inventory.slots, slot => inventory.allows_new_entry(slot)),
    [false, false, true],
  )
}

///|
test "Model recovery distinguishes a three-slot saved prefix from missing evidence" {
  let inventory = model_call_recovery_inventory(3, Some((16L, 2L)), slot => {
    Ok(if slot == 0 { (Some(true), 16L) } else { (None, 0L) })
  }).unwrap()
  assert_eq(inventory.entered_slots, 1)
  assert_false(inventory.unresolved)
  assert_eq(
    Array::makei(inventory.slots, slot => inventory.allows_new_entry(slot)),
    [false, true, true],
  )
  let mismatched = model_call_recovery_inventory(3, Some((27L, 3L)), slot => {
    Ok(if slot == 0 { (Some(true), 16L) } else { (None, 0L) })
  })
  assert_true(mismatched is Err(ForeignOriginal))
}

///|
test "Model recovery refuses missing Entry and does not treat a gap as a fresh suffix" {
  let read_points : Array[String] = []
  let missing : Result[(Bool?, Int64), ModelCallEntryJournalIssue] = read_model_call_recovery_points(
    "missing-entry",
    10L,
    6L,
    true,
    point => {
      read_points.push(point.namespace_name)
      Ok(None)
    },
    ForeignOriginal,
  )
  assert_true(missing is Err(ForeignOriginal))
  assert_eq(read_points, ["client_model_call_originals"])

  let observed_slots : Array[Int32] = []
  let skipped = model_call_recovery_inventory(3, Some((16L, 2L)), slot => {
    observed_slots.push(slot)
    read_model_call_recovery_points(
      if slot == 0 {
        "missing-entry"
      } else {
        "later-entry"
      },
      10L,
      6L,
      false,
      point => {
        Ok(
          if slot == 0 {
            None
          } else {
            let bytes = if point.namespace_name == "client_model_call_originals" {
              10L
            } else {
              6L
            }
            Some({ key: point.key, revision: 0L, body_bytes: bytes, })
          },
        )
      },
      ForeignOriginal,
    )
  })
  assert_true(skipped is Err(ForeignOriginal))
  assert_eq(observed_slots, [0, 1])
}

///|
test "only a byte-exact overcount with an unanswered Entry identifies unresolved custody" {
  let inspect = (bytes, rows, settled) => {
    inspect_model_call_recovery(3, Some((bytes, rows)), slot => {
      match slot {
        0 => Ok((Some(true), 12L))
        1 => Ok((Some(settled), 7L))
        _ => Ok((None, 0L))
      }
    })
  }
  assert_true(inspect(19L, 4L, false) is Ok(UnresolvedSurplus))
  assert_true(inspect(19L, 5L, true) is Err(ForeignOriginal))
  assert_true(inspect(20L, 4L, false) is Err(ForeignOriginal))
  assert_true(inspect(19L, 2L, false) is Err(ForeignOriginal))
}
