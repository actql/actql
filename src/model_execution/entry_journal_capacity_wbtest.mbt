///|
test "recovered Model capacity counts the exact original Entry and settlement prefix" {
  let observe = Some(slot => Ok(slot == 0))
  assert_true(
    admit_entry_capacity_predecessor(2, 0L, Some((200L, 3L)), true, observe)
    is Ok((200L, 3L)),
  )
  assert_true(
    admit_entry_capacity_predecessor(2, 1L, Some((250L, 4L)), true, observe)
    is Ok((250L, 4L)),
  )
  for invalid_count in [2L, 4L] {
    assert_true(
      admit_entry_capacity_predecessor(
        2,
        0L,
        Some((200L, invalid_count)),
        true,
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
      true,
      missing_entry,
    )
    is Err(ForeignOriginal),
  )
}
