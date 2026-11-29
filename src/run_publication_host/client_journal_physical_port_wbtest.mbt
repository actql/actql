///|
test "Local physical journal 64-bit words preserve both signed and unsigned limits" {
  for
    (bits, low, high, signed) in [
      (0UL, 0U, 0U, 0L),
      (0x1FFFFFFFFFFFFFUL, 0xFFFFFFFFU, 0x1FFFFFU, 9007199254740991L),
      (0x20000000000000UL, 0U, 0x200000U, 9007199254740992L),
      (0x20000000000001UL, 1U, 0x200000U, 9007199254740993L),
      (0x7FFFFFFFFFFFFFFFUL, 0xFFFFFFFFU, 0x7FFFFFFFU, 9223372036854775807L),
      (0x8000000000000000UL, 0U, 0x80000000U, -9223372036854775807L - 1L),
      (0xFFFFFFFFFFFFFFFFUL, 0xFFFFFFFFU, 0xFFFFFFFFU, -1L),
    ] {
    let words = client_journal_physical_split_word64(bits)
    assert_eq(words, { low, high, })
    assert_eq(client_journal_physical_join_word64(words), bits)
    assert_eq(
      client_journal_physical_join_word64(words).reinterpret_as_int64(),
      signed,
    )
  }
}
