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
  let observed : Array[(Int, Int64, Int, Int)] = []
  let restored = decode_client_submitted_journal_row(
    body,
    before_construction=Some(stage => {
      match stage {
        SubmittedJournalParse(bytes) => observed.push((bytes, 0L, 0, 0))
        SubmittedJournalCanonical(bytes, text, nodes, depth) =>
          observed.push((bytes, text, nodes, depth))
        SubmittedJournalRetained(bytes, text, nodes, depth) =>
          observed.push((bytes, text, nodes, depth))
        // A small intent completes within the Parse backing; no growth.
        SubmittedJournalIntentParse(_, _, _) => abort("unexpected growth")
      }
      Ok(())
    }),
  ).unwrap()
  assert_eq(restored.intent, intent)
  assert_true(body.length() > 262144)
  assert_true(decode_client_submitted_journal_row(body) is Err(CustodyLost))
  assert_eq(observed.length(), 3)
  assert_eq(observed[0], (body.length(), 0L, 0, 0))
  assert_true(observed[1].2 > 0 && observed[1].2 < 64)
  assert_true(observed[1].3 > 0 && observed[1].3 < 8)
  assert_eq(observed[2], observed[1])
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
          SubmittedJournalParse(_) | SubmittedJournalIntentParse(_, _, _) =>
            Ok(())
          SubmittedJournalCanonical(_, _, _, _) => {
            canonical_calls += 1
            Err(CustodyLost)
          }
          SubmittedJournalRetained(_, _, _, _) =>
            abort("refused decode cannot hand off")
        }
      }),
    )
    is Err(CustodyLost),
  )
  assert_eq(canonical_calls, 1)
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
/// Every complete observed Submitted decode quotes Parse, then Canonical from
/// that same parse, and after the row compared equal hands the identical
/// Canonical geometry back as Retained so its owner keeps only the retained
/// representation and returns the decode scratch.
fn assert_submitted_decode_handoffs(
  stages : Array[ClientSubmittedJournalConstruction],
  decodes : Int,
) -> Unit raise {
  assert_eq(stages.length(), decodes * 3)
  for index in 0..<decodes {
    guard stages[index * 3] is SubmittedJournalParse(row) &&
      stages[index * 3 + 1]
      is SubmittedJournalCanonical(bytes, text, nodes, depth) &&
      stages[index * 3 + 2] is SubmittedJournalRetained(b, t, n, d) else {
      fail("Submitted decode stages are not Parse, Canonical, Retained")
    }
    assert_eq(bytes, row)
    assert_eq((b, t, n, d), (bytes, text, nodes, depth))
    guard client_submitted_journal_decode_construction(stages[index * 3 + 1])
      is Some((retained, working, _)) &&
      client_submitted_journal_decode_construction(stages[index * 3 + 2])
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
