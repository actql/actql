///|
// Fixed independent submitted-row schema/identity fixture from the existing
// Common vectors. Its epoch is shape DATA, not physical authentication.
let targeted_submission_ready : String =
  #|{"intent":"{\"input\":{\"format\":\"sql\",\"text\":\"/*😀*/\\r\\nSELECT 1 AS n\"},\"kind\":\"aql\",\"parameters\":{\"é/~\":null,\"é\":{\"missing\":{}}}}","phase":"ready","reference":"{\"epoch\":{\"authenticator\":\"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"authorityScopeCid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"epochNonce\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"expiresAt\":2000,\"notBefore\":1000,\"version\":\"actql-submission-epoch/0.1\"},\"nonce\":\"original-submit\"}","run_admission":"{\"admitted_revision\":\"9007199254740993\",\"request\":\"{\\\"authority_scope_cid\\\":\\\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\\\",\\\"caller_input_intent_cid\\\":\\\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\\\",\\\"caller_request_id\\\":\\\"sha256:60829347a8a67a0290d02e6fc991daaec4bb8097d27c611bd9f6c572ba293267\\\",\\\"intent_fingerprint_cid\\\":\\\"sha256:585c858537f5e7ec79a326a54e2891d2c3fc83c2dac4047e1b63f648d9d8f010\\\",\\\"logical_request_scope_cid\\\":\\\"sha256:47ab54e0ad7e0cd507d36d08e498278f40061b8cb9bdfc49ffa8e4d5f23c1918\\\",\\\"parameter_values_cid\\\":\\\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\\\",\\\"program_definition_cid\\\":\\\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\\\"}\",\"run_definition_cid\":\"sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc\"}","version":"actql-native-client-submitted-intent-row/0.1"}

///|
fn targeted_snapshot_rows() -> Array[(String, @host.ClientJournalPhysicalRow)] {
  let submission = @host.decode_client_submitted_journal_row(
    @utf8.encode(targeted_submission_ready),
  ).unwrap()
  let request = submission.run_admission.unwrap().0
  let base = @host.decode_client_run_journal_row(
    @utf8.encode(submission_identity_wire),
  ).unwrap()
  let body = @host.client_run_journal_row_body({ ..base, request, }).unwrap()
  [
    ("client_run_custody", { key: "issued", revision: 0L, body: b"1", }),
    (
      "client_submitted_intent_custody",
      { key: "issued", revision: 0L, body: b"1", },
    ),
    ("client_cancel_custody", { key: "issued", revision: 0L, body: b"0", }),
    (
      "client_submitted_intents",
      {
        key: @host.client_submission_reference_record_request_id(
          submission.reference,
        ),
        revision: 6L,
        body: @utf8.encode(targeted_submission_ready),
      },
    ),
    (
      "client_runs",
      {
        key: @host.client_request_scope_cid(request),
        revision: 9007199254740994L,
        body,
      },
    ),
  ]
}

///|
fn targeted_row_read(
  rows : Array[(String, @host.ClientJournalPhysicalRow)],
  table : String,
  key : String,
) -> Result[@host.ClientJournalPhysicalRow?, Int32] {
  for (name, row) in rows {
    if name == table && row.key == key {
      return Ok(Some(row))
    }
  }
  Ok(None)
}

///|
fn targeted_row_scan(
  rows : Array[(String, @host.ClientJournalPhysicalRow)],
  table : String,
  cursor : String,
) -> Result[@host.ClientJournalPhysicalRow?, Int32] {
  let mut selected : @host.ClientJournalPhysicalRow? = None
  for (name, row) in rows {
    if name == table &&
      row.key > cursor &&
      (selected is None || row.key < selected.unwrap().key) {
      selected = Some(row)
    }
  }
  Ok(selected)
}

///|
fn targeted_original(
  rows : Array[(String, @host.ClientJournalPhysicalRow)],
) -> @host.ClientSavedSubmissionSnapshot {
  let submission = @host.decode_client_submitted_journal_row(
    @utf8.encode(targeted_submission_ready),
  ).unwrap()
  @host.read_client_saved_submission(
    submission.reference,
    (table, key) => targeted_row_read(rows, table, key),
    submission_append_run_inspection,
    -31,
  )
  .unwrap()
  .unwrap()
}

///|
fn targeted_observe(
  rows : Array[(String, @host.ClientJournalPhysicalRow)],
  original : @host.ClientSavedSubmissionSnapshot?,
) -> Result[@host.ClientSavedSubmissionSnapshot?, Int32] {
  submission_run_reference_snapshot(
    "scope",
    "sha256:" + "b".repeat(64),
    "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
    original,
    (table, key) => targeted_row_read(rows, table, key),
    submission_append_run_inspection,
    () => {
      @host.inspect_client_empty_cancellation_inventory(
        1024,
        (table, cursor) => targeted_row_scan(rows, table, cursor),
        (table, key) => targeted_row_read(rows, table, key),
        -31,
        -42,
      )
    },
  )
}

///|
test "saved continuation refuses an unsupported catalog before reading originals" {
  let rows = indexed_targeted_rows()
  let snapshot = targeted_original(rows)
  let publication : @host.ClientJournalPhysicalRow = {
    key: "same-publication",
    revision: 17L,
    body: b"original publication wire",
  }
  rows.push(("publication_contract", publication))
  let retained : StoredSavedResultRead = {
    snapshot,
    publication_binding: "fixture-publication-binding",
    journal_capacity: None,
    source_run_point: None,
    source_index_point: None,
    source_deletion_point: None,
    request: {
      operation: ReadResult,
      result_name: "answer",
      format: "jsonl",
      attempt_id: "original",
    },
    fences: [
      (
        "publication_contract",
        publication.key,
        publication.revision,
        publication.body,
      ),
    ],
    policy_capacity: Ref(None),
    selection_capacity: None,
    metadata_transfer_capacity: None,
    result_ordinal: -1,
    binding_ordinal: -1,
    expires_at: -1L,
    selection: None,
    finite: None,
    planning: None,
    descriptor: None,
    reader_payload: None,
  }
  let queries : Array[(String, String)] = []
  let read = (table, key) => {
    queries.push((table, key))
    targeted_row_read(rows, table, key)
  }
  let scan = (table, cursor) => {
    queries.push((table, cursor))
    targeted_row_scan(rows, table, cursor)
  }
  assert_true(rebind_saved_result_originals(retained, 1, scan, read) is Ok(_))
  assert_eq(queries.last(), Some(("publication_contract", publication.key)))
  queries.clear()
  assert_true(
    rebind_saved_result_originals(retained, 0, scan, read) is Err(-41),
  )
  assert_true(queries.is_empty())
  assert_true(
    rebind_saved_result_originals(retained, 2, scan, read) is Err(-41),
  )
  assert_true(queries.is_empty())
  assert_true(
    rebind_saved_result_originals(retained, 1, scan, (_, _) => Err(-71))
    is Err(-71),
  )
  assert_true(physical_equal(retained.snapshot, snapshot))
  assert_true(retained.planning is None)
  let index_key = "sha256:" + "a".repeat(64)
  let contract_cid = "sha256:" + "b".repeat(64)
  retained.fences.clear()
  retained.fences.push(
    ("public_index", index_key, 0L, @utf8.encode(contract_cid)),
  )
  retained.fences.push(
    ("publication_contract", contract_cid, 0L, publication.body),
  )
  queries.clear()
  let grouped = []
  let result = rebind_saved_result_originals(
    retained,
    1,
    scan,
    read,
    compare_publication=Some((_, borrow) => {
      grouped.push((queries.length(), borrow().map(row => row.namespace_name)))
      Ok(true)
    }),
  )
  assert_eq(result, Ok(()))
  assert_true(queries.length() > 0)
  assert_true(
    queries
    .iter()
    .all(item => item.0 != "public_index" && item.0 != "publication_contract"),
  )
  assert_eq(grouped, [
    (queries.length(), ["public_index", "publication_contract"]),
  ])
}

///|
test "saved rebind keeps census and fences after ordered task reads" {
  let material = "original task material"
  let cid = @host.client_task_material_original_cid(material).unwrap()
  let mut run_key = ""
  let rows = indexed_targeted_rows().map(pair => {
    let (table, row) = pair
    if table != "client_runs" {
      return pair
    }
    run_key = row.key
    let run = @host.decode_client_run_journal_row(row.body).unwrap()
    let body = @host.client_run_journal_row_body({
      ..run,
      task_materials_cid: Some(cid),
    }).unwrap()
    (table, { ..row, body, })
  })
  assert_true(!run_key.is_empty())
  let table = "client_task_run_materials"
  rows.push(
    (
      table,
      { key: run_key + ":0", revision: 0L, body: @utf8.encode(material), },
    ),
  )
  let snapshot = targeted_original(rows)
  let retained : StoredSavedResultRead = {
    snapshot,
    publication_binding: "fixture-publication-binding",
    journal_capacity: None,
    source_run_point: None,
    source_index_point: None,
    source_deletion_point: None,
    request: {
      operation: ReadResult,
      result_name: "answer",
      format: "jsonl",
      attempt_id: "original",
    },
    fences: [("publication_attempt", "original", 0L, b"fence")],
    policy_capacity: Ref(None),
    selection_capacity: None,
    metadata_transfer_capacity: None,
    result_ordinal: -1,
    binding_ordinal: -1,
    expires_at: -1L,
    selection: None,
    finite: None,
    planning: None,
    descriptor: None,
    reader_payload: None,
  }
  rows.push(
    ("publication_attempt", { key: "original", revision: 0L, body: b"fence", }),
  )
  for mode in 0..<3 {
    let ordinal_reads : Array[Int32] = []
    let census_calls = Ref(0)
    let fence_reads = Ref(0)
    let read = (name, key) => {
      if name == table {
        return Err(-99)
      }
      if name == "publication_attempt" {
        fence_reads.val += 1
      }
      targeted_row_read(rows, name, key)
    }
    let scan = (name, key) => {
      census_calls.val += 1
      targeted_row_scan(rows, name, key)
    }
    let take = (key, ordinal) => {
      if key != run_key {
        return Err(-98)
      }
      ordinal_reads.push(ordinal)
      let slot = key + ":" + ordinal.to_string()
      if mode == 1 && ordinal == 0 {
        let changed : @host.ClientJournalPhysicalRow = {
          key: slot,
          revision: 0L,
          body: b"\xff",
        }
        return Ok(Some(changed))
      }
      if mode != 0 && ordinal == 3 {
        return Err(-71)
      }
      targeted_row_read(rows, table, slot)
    }
    let actual = rebind_saved_result_originals(
      retained,
      1,
      scan,
      read,
      read_task_slots=Some((take, -32)),
    )
    assert_eq(
      actual,
      if mode == 0 {
        Ok(())
      } else if mode == 1 {
        Err(-32)
      } else {
        Err(-71)
      },
    )
    assert_eq(ordinal_reads, if mode == 1 { [0] } else { [0, 1, 2, 3] })
    assert_eq(fence_reads.val, if mode == 0 { 1 } else { 0 })
    assert_eq(census_calls.val > 0, mode == 0)
  }
  // A retained observation is usable only after matching both selected rows
  // and receiving the live same-reader result for this callback.
  for mode in 0..<4 {
    let reads : Array[String] = []
    let probes : Array[Int32] = []
    let scans = Ref(0)
    let result = rebind_saved_result_originals(
      retained,
      1,
      (name, key) => {
        scans.val += 1
        targeted_row_scan(rows, name, key)
      },
      (name, key) => {
        reads.push(name)
        if name == table {
          return Ok(Some({ key, revision: 0L, body: b"different", }))
        }
        if mode == 3 && name == "client_runs" {
          return Err(-71)
        }
        targeted_row_read(rows, name, key)
      },
      census_ticket=17,
      census_current=ticket => {
        probes.push(ticket)
        if mode == 0 {
          1L
        } else if mode == 1 {
          0L
        } else {
          -41L
        }
      },
      reuse_proven_task_material=true,
    )
    assert_eq(
      result,
      if mode == 0 {
        Ok(())
      } else if mode == 1 {
        Err(-32)
      } else if mode == 2 {
        Err(-41)
      } else {
        Err(-71)
      },
    )
    assert_eq(
      reads,
      if mode == 0 {
        ["client_submitted_intents", "client_runs", "publication_attempt"]
      } else if mode == 1 {
        ["client_submitted_intents", "client_runs", table, table, table, table]
      } else {
        ["client_submitted_intents", "client_runs"]
      },
    )
    assert_eq(probes, if mode == 3 { [] } else { [17] })
    assert_eq(scans.val, 0)
  }
}

///|
test "completed saved holder freshly reads two original rows and keeps cancellation checks" {
  let rows = indexed_targeted_rows()
  let original = targeted_observe(rows, None).unwrap().unwrap()
  let reads : Array[String] = []
  let scans : Array[String] = []
  let mut nested = 0
  for _ in 0..<2 {
    let actual = submission_run_reference_snapshot(
        "scope",
        "sha256:" + "b".repeat(64),
        "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
        Some(original),
        (table, key) => {
          let result = targeted_row_read(rows, table, key)
          if result is Ok(_) {
            reads.push(table)
          }
          result
        },
        row => {
          let result = submission_append_run_inspection(row)
          if result is Ok(_) {
            nested += 1
          }
          result
        },
        () => {
          @host.inspect_client_empty_cancellation_inventory(
            1024,
            (table, cursor) => {
              let result = targeted_row_scan(rows, table, cursor)
              if result is Ok(_) {
                scans.push(table)
              }
              result
            },
            (table, key) => {
              let result = targeted_row_read(rows, table, key)
              if result is Ok(_) {
                reads.push(table)
              }
              result
            },
            -31,
            -42,
          )
        },
      )
      .unwrap()
      .unwrap()
    assert_eq(
      @host.client_saved_submission_row(actual).body,
      @host.client_saved_submission_row(original).body,
    )
    assert_eq(
      @host.client_saved_submission_run_row(actual).unwrap().body,
      @host.client_saved_submission_run_row(original).unwrap().body,
    )
  }
  assert_eq(reads, [
    "client_submitted_intents", "client_runs", "client_cancel_custody", "client_submitted_intents",
    "client_runs", "client_cancel_custody",
  ])
  assert_eq(scans, [
    "client_cancel_custody", "client_cancel_custody", "client_cancellations", "client_cancel_originals",
    "client_cancel_custody", "client_cancel_custody", "client_cancellations", "client_cancel_originals",
  ])
  assert_eq(nested, 2)
  println(
    "ACTQL_SAME_HOLDER_WORK calls=2 completed_target_reads=4 completed_cancel_queries=10 completed_nested_validators=2 unrelated_payload_queries=0",
  )
}

///|
test "both selected reads ignore unrelated payload and preserve physical refusal" {
  let rows = indexed_targeted_rows()
  let original = targeted_original(rows)
  rows.push(
    (
      "client_runs",
      { key: "unrelated", revision: 0L, body: b"corrupt-unrelated", },
    ),
  )
  assert_true(targeted_observe(rows, None) is Ok(Some(_)))
  assert_true(targeted_observe(rows, Some(original)) is Ok(Some(_)))
  // Every target observation is still fresh, including a transport failure.
  assert_true(
    submission_run_reference_snapshot(
      "scope",
      "sha256:" + "b".repeat(64),
      "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
      Some(original),
      (_, _) => Err(-98),
      submission_append_run_inspection,
      () => Ok(()),
    )
    is Err(-98),
  )
}

///|
test "retained selection refuses changed missing and invalid nested target rows" {
  let rows = targeted_snapshot_rows()
  let original = targeted_original(rows)
  for table in ["client_runs", "client_submitted_intents"] {
    let changed = rows.map(pair => {
      let (name, row) = pair
      (
        name,
        if name == table {
          { ..row, revision: row.revision + 1L, }
        } else {
          row
        },
      )
    })
    assert_true(targeted_observe(changed, Some(original)) is Err(-32))
    let missing = rows.filter(pair => pair.0 != table)
    if table == "client_runs" {
      assert_true(targeted_observe(missing, Some(original)) is Err(-31))
    } else {
      assert_true(targeted_observe(missing, Some(original)) is Ok(None))
    }
  }
  let corrupt = rows.map(pair => {
    let (name, row) = pair
    (name, if name == "client_runs" { { ..row, body: b"{}", } } else { row })
  })
  assert_true(targeted_observe(corrupt, Some(original)) is Err(-31))
  let policy = rows.map(pair => {
    let (name, row) = pair
    if name != "client_runs" {
      return (name, row)
    }
    let record = @host.decode_client_run_journal_row(row.body).unwrap()
    (
      name,
      {
        ..row,
        body: @host.client_run_journal_row_body(
          record,
          local_run_policy_originals=Some("{}"),
        ).unwrap(),
      },
    )
  })
  assert_true(targeted_observe(policy, Some(original)) is Err(-31))
}

///|
test "retained selection keeps exact scope definition and cancellation refusal" {
  let rows = targeted_snapshot_rows()
  let original = targeted_original(rows)
  for
    (run_namespace, scope, definition) in [
      (
        "foreign",
        "sha256:" + "b".repeat(64),
        "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
      ),
      (
        "scope",
        "sha256:" + "a".repeat(64),
        "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
      ),
      ("scope", "sha256:" + "b".repeat(64), "sha256:" + "1".repeat(64)),
    ] {
    assert_true(
      submission_run_reference_snapshot(
        run_namespace,
        scope,
        definition,
        Some(original),
        (table, key) => targeted_row_read(rows, table, key),
        submission_append_run_inspection,
        () => Ok(()),
      )
      is Err(-32),
    )
  }
  let missing = rows.filter(pair => pair.0 != "client_cancel_custody")
  assert_true(targeted_observe(missing, Some(original)) is Err(-31))
  let active = rows.map(pair => {
    let (name, row) = pair
    (
      name,
      if name == "client_cancel_custody" {
        { ..row, revision: 1L, body: b"1", }
      } else {
        row
      },
    )
  })
  assert_true(targeted_observe(active, Some(original)) is Err(-42))
  rows.push(
    (
      "client_cancel_originals",
      { key: "unexpected", revision: 0L, body: b"{}", },
    ),
  )
  assert_true(targeted_observe(rows, Some(original)) is Err(-31))
}

///|
test "missing selected submission still observes cancellation before absence" {
  let original = targeted_original(targeted_snapshot_rows())
  let mut reads = 0
  let mut cancellations = 0
  for issue in [None, Some(-41), Some(-42)] {
    let result = submission_run_reference_snapshot(
      "scope",
      "sha256:" + "b".repeat(64),
      "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
      Some(original),
      (table, _) => {
        if table != "client_submitted_intents" {
          return Err(-99)
        }
        reads += 1
        Ok(None)
      },
      _ => Err(-99),
      () => {
        cancellations += 1
        match issue {
          None => Ok(())
          Some(code) => Err(code)
        }
      },
    )
    match issue {
      None => assert_true(result is Ok(None))
      Some(code) => assert_true(result is Err(actual) && actual == code)
    }
  }
  assert_eq(reads, 3)
  assert_eq(cancellations, 3)
}

///|
test "indexed saved cold lookup selects exact original without unrelated Run audit" {
  let rows = targeted_snapshot_rows()
  let ready = @host.decode_client_submitted_journal_row(
    @utf8.encode(targeted_submission_ready),
  ).unwrap()
  let run = submission_append_run_inspection(
    targeted_row_read(
      rows,
      "client_runs",
      @host.client_request_scope_cid(ready.run_admission.unwrap().0),
    )
    .unwrap()
    .unwrap(),
  ).unwrap()
  let (key, body) = @host.client_saved_run_reference_locator(
    ready.reference,
    run.request,
    run.definition,
  ).unwrap()
  rows.push(("client_run_reference_index", { key, body, revision: 0L, }))
  // Unrelated integrity inspection is not a selected read of this original.
  rows.push(
    ("client_runs", { key: "unrelated", body: b"invalid", revision: 0L, }),
  )
  let reads : Array[String] = []
  let mut nested = 0
  let mut cancellation = 0
  let actual = submission_run_reference_snapshot(
    "scope",
    "sha256:" + "b".repeat(64),
    "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
    None,
    (table, selected) => {
      reads.push(table)
      targeted_row_read(rows, table, selected)
    },
    row => {
      nested += 1
      submission_append_run_inspection(row)
    },
    () => {
      cancellation += 1
      Ok(())
    },
  )
  guard actual is Ok(Some(snapshot)) else { fail("selected original refused") }
  assert_eq(
    @host.client_submission_reference_record_wire(
      @host.client_saved_submission_record(snapshot).reference,
    ),
    @host.client_submission_reference_record_wire(ready.reference),
  )
  assert_eq(reads, [
    "client_run_reference_index", "client_submitted_intents", "client_runs",
  ])
  assert_eq(nested, 1)
  assert_eq(cancellation, 1)
}

///|
fn indexed_targeted_rows() -> Array[(String, @host.ClientJournalPhysicalRow)] {
  let rows = targeted_snapshot_rows()
  let reference = @host.decode_client_submitted_journal_row(
      @utf8.encode(targeted_submission_ready),
    ).unwrap().reference
  let request = @host.client_saved_submission_record(targeted_original(rows)).run_admission.unwrap().0
  let run = submission_append_run_inspection(
    targeted_row_read(
      rows,
      "client_runs",
      @host.client_request_scope_cid(request),
    )
    .unwrap()
    .unwrap(),
  ).unwrap()
  let (key, body) = @host.client_saved_run_reference_locator(
    reference,
    run.request,
    run.definition,
  ).unwrap()
  rows.push(("client_run_reference_index", { key, body, revision: 0L, }))
  rows
}

///|
test "indexed saved cold lookup refuses missing ambiguous corrupt and foreign original selectors" {
  let complete = indexed_targeted_rows()
  for mode in 0..<7 {
    let rows = complete
      .filter(pair => mode != 0 || pair.0 != "client_run_reference_index")
      .map(pair => {
        let (table, row) = pair
        (
          table,
          if table == "client_run_reference_index" && mode == 1 {
            { ..row, body: b"ambiguous", }
          } else if table == "client_run_reference_index" && mode == 5 {
            { ..row, revision: 1L, }
          } else if table == "client_run_reference_index" && mode == 6 {
            { ..row, body: b" " + row.body, }
          } else if table == "client_submitted_intents" && mode == 2 {
            { ..row, body: b"{}", }
          } else if table == "client_runs" && mode == 3 {
            { ..row, body: b"{}", }
          } else {
            row
          },
        )
      })
    let mut audits = 0
    let actual = submission_run_reference_snapshot(
      if mode == 4 {
        "foreign"
      } else {
        "scope"
      },
      "sha256:" + "b".repeat(64),
      "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
      None,
      (table, key) => targeted_row_read(rows, table, key),
      submission_append_run_inspection,
      () => {
        audits += 1
        Ok(())
      },
    )
    assert_true(actual is Err(-31))
    assert_eq(audits, 0)
  }
}

///|
test "indexed saved cold lookup retains original nested query and cancellation failures" {
  let rows = indexed_targeted_rows()
  for mode in 0..<3 {
    let actual = submission_run_reference_snapshot(
      "scope",
      "sha256:" + "b".repeat(64),
      "sha256:7a12ebea352eee2a7d88bf6df5c5b6d7b56d6383f7e6e5fc9231fef79412fafc",
      None,
      (table, key) => {
        if mode == 0 {
          Err(-74)
        } else {
          targeted_row_read(rows, table, key)
        }
      },
      row => {
        if mode == 1 {
          Err(-32)
        } else {
          submission_append_run_inspection(row)
        }
      },
      () => Err(-97),
    )
    let expected = if mode == 0 { -74 } else if mode == 1 { -32 } else { -97 }
    assert_true(actual is Err(code) && code == expected)
  }
}

///|
test "an absent indexed submission has no cancellation to inspect" {
  let mut audits = 0
  let audit = () => {
    audits += 1
    Err(-97)
  }
  let read = (_, _) => Err(-98)
  assert_true(confirm_submission_cancellation(None, read, audit, true) is Ok(_))
  assert_eq(audits, 0)
  assert_true(
    confirm_submission_cancellation(None, read, audit, false) is Err(-97),
  )
  assert_eq(audits, 1)
}
