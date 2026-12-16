///|
test "staging can retain an exact immutable insert only after a confirmed conflict" {
  let target = {
    namespace_name: @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
    key: "schema",
  }
  let insert : ClientJournalPhysicalMutation = {
    target,
    expected_revision: None,
    body: b"original",
  }
  let mut matches = 0
  fn same_original(
    original : ClientJournalPhysicalExactRow,
  ) -> Result[Bool, String] {
    matches += 1
    Ok(
      original.namespace_name == target.namespace_name &&
      original.row.key == "schema" &&
      original.row.revision == 0L &&
      original.row.body == b"original",
    )
  }
  assert_true(
    stage_client_journal_mutations(
      [insert],
      _ => Err("count unavailable"),
      same_original,
      "conflict",
    )
    is Err("count unavailable"),
  )
  assert_eq(matches, 0)
  assert_true(
    stage_client_journal_mutations(
      [{ ..insert, expected_revision: Some(0L), }],
      _ => Ok(false),
      same_original,
      "conflict",
    )
    is Err("conflict"),
  )
  assert_eq(matches, 0)
  assert_true(
    stage_client_journal_mutations(
      [insert],
      _ => Ok(false),
      same_original,
      "conflict",
    )
    is Ok(_),
  )
  assert_eq(matches, 1)
}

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

///|
test "Manifest use retains the original JSON and UTF-8 attempt key" {
  let cid = "sha256:" + "c".repeat(64)
  let grant = "{\"purpose\":\"é\"}"
  let regular = "a\"\\\n\u{b}/é🙂"
  let unpaired = String::from_array([
    '\\',
    (0xD800).unsafe_to_char(),
    '"',
    'x',
    (0xDC00).unsafe_to_char(),
    '🙂',
  ])
  let regular_quote =
    #|"a\"\\\n\u000b/é🙂"
  let unpaired_quote =
    #|"\\\ud800\"x\udc00🙂"
  for
    (attempt, quote, key_source) in [
      (regular, regular_quote, regular),
      (unpaired, unpaired_quote, "\\\u{fffd}\"x\u{fffd}🙂"),
    ] {
    let expected = "{\"manifestReadGrantCid\":\"" +
      cid +
      "\",\"attemptId\":" +
      quote +
      "}"
    let mut funded = 0L
    let plan = prepare_client_manifest_read_use(
      "manifest_read_grant",
      cid,
      grant,
      attempt,
      1L,
      bytes => {
        funded = bytes
        true
      },
    ).unwrap()
    assert_eq(
      funded,
      (@utf8.encode(expected).length() + @utf8.encode(grant).length()).to_int64(),
    )
    assert_eq(plan.exact[0].row.body, @utf8.encode(grant))
    assert_eq(plan.exact[1].row.body, @utf8.encode(expected))
    assert_eq(
      plan.exact[1].row.key,
      cid + "/" + @sha.hex(@utf8.encode(key_source)),
    )
  }
}

///|
test "Manifest use replays the exact saved grant and attempt without another mutation" {
  let cid = "sha256:" + "9".repeat(64)
  let plan = prepare_client_manifest_read_use(
    "manifest_read_grant",
    cid,
    "{}",
    "original",
    1L,
    _ => true,
  ).unwrap()
  let grant = plan.exact[0]
  let usage = plan.exact[1]
  for corrupt in [false, true] {
    let reads : Array[ClientJournalPhysicalKey] = []
    let comparisons : Array[FixedArray[ClientJournalPhysicalExactRow]] = []
    let result = plan.stage(
      target => {
        guard target is ReadKey(key) else {
          abort("replayed use opened a cursor")
        }
        reads.push(key)
        guard key.namespace_name == usage.namespace_name &&
          key.key == usage.row.key else {
          abort("replayed use observed a foreign point")
        }
        Some({
          key: usage.row.key,
          revision: 0L,
          body_bytes: usage.row.body.length().to_int64(),
        })
      },
      exact => {
        comparisons.push(exact)
        let saved_body = if corrupt {
          @utf8.encode(
            "{\"manifestReadGrantCid\":\"" +
            cid +
            "\",\"attemptId\":\"foreign\"}",
          )
        } else {
          usage.row.body
        }
        exact[0].row.body == grant.row.body && exact[1].row.body == saved_body
      },
      _ => abort("a saved use was written again"),
    )
    assert_eq(reads.length(), 1)
    assert_eq(comparisons.length(), 1)
    let exact = comparisons[0]
    assert_eq(exact.length(), 2)
    for i in 0..<exact.length() {
      assert_eq(exact[i].namespace_name, plan.exact[i].namespace_name)
      assert_eq(exact[i].row.key, plan.exact[i].row.key)
      assert_eq(exact[i].row.revision, 0L)
      assert_eq(exact[i].row.body, plan.exact[i].row.body)
    }
    if corrupt {
      assert_true(result is Err(ManifestReadAttemptConflict))
    } else {
      assert_true(result is Ok(_))
    }
  }
}

///|
test "Manifest use counts only the selected grant and refuses one extra use" {
  let cid = "sha256:" + "9".repeat(64)
  let unrelated = "sha256:" + "a".repeat(64) + "/" + "1".repeat(64)
  let prefix = cid + "/"
  let previous = prefix + "1".repeat(64)
  let selected = prefix + "2".repeat(64)
  let plan = prepare_client_manifest_read_use(
    "manifest_read_grant",
    cid,
    "{}",
    "next",
    3L,
    _ => true,
  ).unwrap()
  for exceeded in [false, true] {
    let cursors : Array[ClientJournalPhysicalKey] = []
    let comparisons : Array[FixedArray[ClientJournalPhysicalExactRow]] = []
    let mutations : Array[ClientJournalPhysicalMutation] = []
    let result = plan.stage(
      target => {
        match target {
          ReadKey(key) if key.key == plan.exact[1].row.key => None
          ReadKey(key) if key.key == cid =>
            Some({ key: cid, revision: 0L, body_bytes: 2L, })
          ReadAfter(key) => {
            cursors.push(key)
            let next = if key.key == prefix {
              previous
            } else if key.key == previous {
              selected
            } else {
              if key.key != selected {
                abort("read past the selected grant")
              }
              if exceeded {
                prefix + "3".repeat(64)
              } else {
                unrelated
              }
            }
            Some({ key: next, revision: 0L, body_bytes: 1L, })
          }
          _ => abort("read outside the selected grant")
        }
      },
      exact => {
        comparisons.push(exact)
        true
      },
      write => mutations.push(write),
    )
    assert_eq(cursors.map(key => key.key), [prefix, previous, selected])
    assert_true(
      cursors.all(key => key.namespace_name == "manifest_read_grant_use"),
    )
    assert_eq(comparisons.length(), 1)
    let exact = comparisons[0]
    assert_eq(exact.length(), 1)
    assert_eq(exact[0].namespace_name, "publication_contract")
    assert_eq(exact[0].row.key, cid)
    assert_eq(exact[0].row.body, b"{}")
    if exceeded {
      assert_true(result is Err(ManifestReadGrantUseLimit))
      assert_eq(mutations.length(), 0)
    } else {
      assert_true(result is Ok(_))
      assert_eq(mutations.length(), 1)
      assert_eq(mutations[0].target.key, plan.exact[1].row.key)
      assert_eq(mutations[0].expected_revision, None)
      assert_eq(mutations[0].body, plan.exact[1].row.body)
    }
  }
}
