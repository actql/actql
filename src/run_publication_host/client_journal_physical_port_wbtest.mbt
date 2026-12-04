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

///|
test "physical body reply bounds ordered prefixes and rejects extent overflow" {
  assert_eq(client_journal_physical_body_response_extent(0, 0L, 0L), Some(16L))
  assert_eq(client_journal_physical_body_response_extent(1, 0L, 0L), Some(48L))
  assert_eq(client_journal_physical_body_response_extent(2, 1L, 3L), Some(84L))
  assert_eq(client_journal_physical_body_response_extent(3, 2L, 5L), Some(119L))
  assert_eq(
    client_journal_physical_body_response_extent(1, 0L, 9223372036854775759L),
    Some(9223372036854775807L),
  )
  assert_eq(
    client_journal_physical_body_response_extent(1, 0L, 9223372036854775760L),
    None,
  )
  assert_eq(client_journal_physical_body_response_extent(1, -1L, 0L), None)
  assert_eq(client_journal_physical_body_response_extent(-1, 0L, 0L), None)
  assert_eq(client_journal_physical_body_response_extent(0, 1L, 0L), None)
}

///|
test "Publication reads one bounded point and retains the original outcome" {
  let target : ClientJournalPhysicalBodyTarget = {
    key: { namespace_name: "result_schema", key: "selected", },
    max_body_bytes: 2L,
  }
  let requested : Array[ClientJournalPhysicalBodyTarget] = []
  let read = (point : ClientJournalPhysicalBodyTarget) => {
    requested.push(point)
    Ok(Some({ key: "selected", revision: 0L, body: b"{}", }))
  }
  assert_eq(
    read_client_publication_store_wire(
      read,
      ReadPublicationSchema("selected", 2L, Some(0L)),
      "changed",
    ),
    Ok(Some("{}")),
  )
  assert_eq(requested.length(), 1)
  assert_true(requested[0].key == target.key)
  assert_eq(requested[0].max_body_bytes, 2L)
  assert_eq(
    read_client_publication_store_wire(
      read,
      ReadPublicationSchema("selected", 2L, Some(1L)),
      "changed",
    ),
    Err("changed"),
  )
  assert_eq(
    read_client_publication_store_wire(
      _ => Err("store failed"),
      ReadPublicationSchema("selected", 2L, None),
      "changed",
    ),
    Err("store failed"),
  )
}

///|
test "delivery lookup reads the same revision-zero attempt pointer once" {
  let cid = "sha256:" + "a".repeat(64)
  let key = @publication.delivery_attempt_storage_key("attempt")
  for revision in [0L, 1L] {
    let reads : Array[ClientJournalPhysicalBodyTarget] = []
    let found = read_client_publication_attempt_pointer(
      point => {
        reads.push(point)
        Ok(Some({ key, revision, body: @utf8.encode(cid), }))
      },
      "attempt",
      "changed",
    )
    assert_eq(reads.length(), 1)
    assert_eq(
      reads[0].key.namespace_name,
      @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
    )
    assert_eq(reads[0].key.key, key)
    assert_eq(reads[0].max_body_bytes, 71L)
    assert_eq(
      found,
      if revision == 0L {
        Ok(Some(cid))
      } else {
        Err("changed")
      },
    )
  }
}
