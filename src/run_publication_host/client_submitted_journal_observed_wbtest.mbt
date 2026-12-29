///|
test "observed cold row retains exact original identity and same-parse geometry" {
  let original = decode_client_submitted_journal_row(
    @utf8.encode(saved_submission_preparing),
  ).unwrap()
  let wire = "{\"input\":{\"text\":\"" +
    "é\\r\\n".repeat(45000) +
    "\"},\"kind\":\"aql\",\"parameters\":null}"
  let intent = prepare_client_submitted_intent(wire, 1000000, 64, 8).unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(original.reference),
    intent,
    before_construction=Some((_, _, _) => Ok(())),
  ).unwrap()
  let observed : Array[ClientSubmittedJournalConstruction] = []
  let restored = decode_client_submitted_journal_row(
    body,
    before_construction=Some(stage => {
      observed.push(stage)
      Ok(())
    }),
  ).unwrap()
  assert_eq(restored.intent, intent)
  assert_true(body.length() > 262144)
  assert_true(decode_client_submitted_journal_row(body) is Err(CustodyLost))
  assert_submitted_decode_handoffs(observed, 1)
  guard observed[1]
    is SubmittedJournalIntent(row_bytes, intent_bytes, nodes, depth) else {
    fail("Expected measured intent grammar")
  }
  assert_eq(row_bytes, body.length())
  assert_true(intent_bytes > 0 && intent_bytes < row_bytes)
  assert_true(nodes > 0 && nodes < 64)
  assert_true(depth > 0 && depth < 8)
  let snapshot = read_client_saved_submission(
      original.reference,
      (table, key) => {
        if table == "client_submitted_intents" {
          Ok(Some({ key, revision: 7L, body, }))
        } else {
          Ok(None)
        }
      },
      _ => Err(ClientJournalDecodingIssue::CustodyLost),
      ClientJournalDecodingIssue::CustodyLost,
      before_construction=Some(_ => Ok(())),
    )
    .unwrap()
    .unwrap()
  assert_eq(client_saved_submission_revision(snapshot), 7L)
  assert_eq(client_saved_submission_record(snapshot).intent, intent)
}

///|
test "funded structured submission restores more than the legacy node window" {
  let reference = decode_client_submitted_journal_row(
      @utf8.encode(saved_submission_preparing),
    ).unwrap().reference
  let count = 100000
  let prefix =
    #|{"input":{"version":"actql/0.1","id":"numeric-scale","stages":[{"id":"main","inputs":{},"steps":[{"as":"v","values":{"schema":{"v0":{"type":"number","nullable":false}},"rows":[
  let suffix =
    #|]}}],"results":{"rows":{"from":"v","fields":["v0"]}}}],"results":{"answer0":{"from":{"stage":"main","result":"rows"}}}},"kind":"program","parameters":null}
  let input = StringBuilder()
  input.write_string(prefix)
  for index in 0..<count {
    if index > 0 {
      input.write_char(',')
    }
    input.write_string("{\"v0\":")
    input.write_string(index.to_string())
    input.write_char('}')
  }
  input.write_string(suffix)
  let wire = input.to_string()
  let intent = prepare_client_submitted_intent(
    wire,
    wire.length(),
    wire.length(),
    64,
  ).unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    before_construction=Some((_, _, _) => Ok(())),
  ).unwrap()
  let stages : Array[ClientSubmittedJournalConstruction] = []
  let record = decode_client_submitted_journal_row(
    body,
    before_construction=Some(stage => {
      stages.push(stage)
      if client_submitted_journal_decode_construction(stage) is Some(_) {
        Ok(())
      } else {
        Err(CustodyLost)
      }
    }),
  ).unwrap()
  assert_submitted_decode_handoffs(stages, 1)
  guard stages[1] is SubmittedJournalIntent(row, wire, nodes, depth) else {
    fail("Expected the funded original grammar")
  }
  assert_eq(row, body.length())
  assert_eq(wire, intent.wire_bytes)
  assert_eq(wire, 1289220)
  assert_eq(nodes, 2 * count + 29)
  assert_eq(depth, 9)
  guard client_submitted_journal_decode_construction(stages[1])
    is Some((_, intent_execution, funded_nodes)) else {
    fail("Expected the original grammar construction quote")
  }
  assert_eq(funded_nodes, nodes)
  assert_true(intent_execution > wire.to_int64())
  assert_eq(
    client_submitted_journal_decode_construction(
      SubmittedJournalIntent(row, nodes - 1, nodes, 9),
    ),
    None,
  )
  assert_eq(record.intent, intent)
  assert_eq(record.reference.wire, reference.wire)
  assert_true(decode_client_submitted_journal_row(body) is Err(CustodyLost))
  stages.clear()
  assert_true(
    decode_client_submitted_journal_row(
      body,
      before_construction=Some(stage => {
        stages.push(stage)
        let (_, required, _) = client_submitted_journal_decode_construction(
          stage,
        ).unwrap()
        if required > intent_execution - 1L {
          Err(CustodyLost)
        } else {
          Ok(())
        }
      }),
    )
    is Err(CustodyLost),
  )
  assert_eq(stages.length(), 2)
  assert_true(stages[1] is SubmittedJournalIntent(_, _, _, _))
}

///|
test "observed cold row resource refusal cannot replace canonical admission" {
  let bytes = @utf8.encode(saved_submission_preparing)
  let mut calls = 0
  assert_true(
    decode_client_submitted_journal_row(
      bytes,
      before_construction=Some(_ => {
        calls += 1
        Err(CustodyLost)
      }),
    )
    is Err(CustodyLost),
  )
  assert_eq(calls, 1)
  let mut canonical_calls = 0
  assert_true(
    decode_client_submitted_journal_row(
      bytes,
      before_construction=Some(stage => {
        match stage {
          SubmittedJournalParse(_) | SubmittedJournalIntent(_, _, _, _) =>
            Ok(())
          SubmittedJournalCanonical(_, _, _, _) => {
            canonical_calls += 1
            Err(CustodyLost)
          }
          SubmittedJournalRetained(_, _, _, _)
          | SubmittedJournalStateManifest(_, _, _, _, _) =>
            abort("refused decode cannot hand off")
        }
      }),
    )
    is Err(CustodyLost),
  )
  assert_eq(canonical_calls, 1)
  let mut intent_calls = 0
  assert_true(
    decode_client_submitted_journal_row(
      bytes,
      before_construction=Some(stage => {
        match stage {
          SubmittedJournalParse(_) => Ok(())
          SubmittedJournalIntent(_, _, _, _) => {
            intent_calls += 1
            Err(CustodyLost)
          }
          SubmittedJournalCanonical(_, _, _, _)
          | SubmittedJournalRetained(_, _, _, _)
          | SubmittedJournalStateManifest(_, _, _, _, _) =>
            abort("refused intent grammar cannot reach canonical admission")
        }
      }),
    )
    is Err(CustodyLost),
  )
  assert_eq(intent_calls, 1)
  for
    invalid in [
      b" " + bytes,
      bytes + b" ",
      b"{}",
      b"{\"intent\":\"{}\",\"intent\":\"{}\"}",
    ] {
    assert_true(
      decode_client_submitted_journal_row(
        invalid,
        before_construction=Some(stage => {
          if stage is SubmittedJournalRetained(_, _, _, _) {
            abort("noncanonical row cannot hand off")
          }
          Ok(())
        }),
      )
      is Err(CustodyLost),
    )
  }
}

///|
/// Every complete observed Submitted decode quotes outer Parse and then the
/// observed intent grammar. After canonical comparison it hands the identical
/// Canonical geometry back as Retained so its owner keeps only the retained
/// representation and returns the decode scratch.
fn assert_submitted_decode_handoffs(
  stages : Array[ClientSubmittedJournalConstruction],
  decodes : Int32,
) -> Unit raise {
  assert_eq(stages.length(), decodes * 4)
  for index in 0..<decodes {
    guard stages[index * 4] is SubmittedJournalParse(row) &&
      stages[index * 4 + 1]
      is SubmittedJournalIntent(outer, inner, upper_nodes, upper_depth) &&
      stages[index * 4 + 2]
      is SubmittedJournalCanonical(bytes, text, nodes, depth) &&
      stages[index * 4 + 3] is SubmittedJournalRetained(b, t, n, d) else {
      fail("Submitted decode stages are not Parse, Intent, Canonical, Retained")
    }
    assert_eq(outer, row)
    assert_eq(bytes, row)
    assert_true(inner > 0 && inner <= row)
    assert_true(upper_nodes >= nodes)
    assert_true(upper_depth >= depth)
    assert_eq((b, t, n, d), (bytes, text, nodes, depth))
    guard client_submitted_journal_decode_construction(stages[index * 4 + 2])
      is Some((retained, working, _)) &&
      client_submitted_journal_decode_construction(stages[index * 4 + 3])
      is Some((held, handoff, _)) else {
      fail("Submitted decode stage has no construction inventory")
    }
    // The handoff holds exactly the retained representation, never more than
    // the Canonical working quote it replaces.
    assert_eq(held, retained)
    assert_eq(handoff, retained)
    assert_true(retained <= working)
  }
}

///|
test "funded submission above the unfunded extent obeys the selected retention budget" {
  let original = append_original_record()
  let input = "{\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1 " +
    " ".repeat(300000) +
    "\"},\"kind\":\"aql\",\"parameters\":null}"
  let intent = prepare_client_submitted_intent(input, 400000, 64, 8).unwrap()
  let rows = [
    ("client_submitted_intent_custody", inventory_row("issued", b"0")),
  ]
  let quote = intent.wire_bytes.to_int64()
  let append = available => {
    prepare_client_submitted_journal_append(
      original.reference,
      intent,
      @request_scope.Admissible,
      8,
      (table, cursor) => inventory_scan(rows, table, cursor),
      (table, key) => inventory_read(rows, table, key),
      _ => Err("unexpected retained row"),
      _ => Err("unexpected Run"),
      "original custody",
      before_construction=Some((_, _, _) => Ok(())),
      max_retained_intent_bytes=available,
    )
  }
  assert_true(append(quote - 1L) is Err(CapacityExceeded))
  guard append(quote) is Ok(Append(plan)) else {
    fail("the selected budget must hold the exact retained intent")
  }
  let (_, bytes, _, _) = client_submitted_journal_append_rows(plan)
  assert_true(bytes.length() > CLIENT_SUBMITTED_JOURNAL_BODY_BYTES)
  let restored = decode_client_submitted_journal_row(
    bytes,
    before_construction=Some(_ => Ok(())),
  ).unwrap()
  assert_eq(restored.reference.wire, original.reference.wire)
  assert_eq(restored.intent, intent)
}
