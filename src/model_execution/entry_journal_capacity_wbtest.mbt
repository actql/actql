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
