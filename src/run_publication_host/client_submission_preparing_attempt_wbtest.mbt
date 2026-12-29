///|
test "initial checker refusal reads only its original Submission and attempt" {
  let original = append_original_record()
  let { reference, intent, .. } = original
  let intent_cid = client_submitted_intent_cid(intent)
  let problem = ("ClientProgramInvalidInput", "invalid_input")
  let selected = "exact-checker-attempt-受付🔖"
  let counters = [
    ("client_submitted_intent_custody", inventory_row("issued", b"0")),
  ]
  let append = prepare_client_submitted_journal_append(
    reference,
    intent,
    @request_scope.Admissible,
    1024,
    (_, _) => abort("indexed append must not scan"),
    (table, key) => inventory_read(counters, table, key),
    _ => abort("unexpected retained Submission"),
    _ => abort("initial refusal does not have a Run"),
    "custody",
    usage=Some(() => Ok(Some(inventory_row("retained", b"0:0")))),
    preparation_problem=Some(problem),
  )
  guard append is Ok(Append(plan)) else {
    fail("missing initial refusal append")
  }
  let (key, body, _, _) = client_submitted_journal_append_rows(plan)
  assert_eq(
    body,
    client_submitted_intent_journal_row_body(
      reference.wire,
      intent,
      preparation_problem=Some(problem),
    ).unwrap(),
  )
  let submission = inventory_row(key, body)
  let stored = read_client_saved_submission(
      reference,
      (table, key) => {
        inventory_read([("client_submitted_intents", submission)], table, key)
      },
      _ => abort("initial refusal does not have a Run"),
      "custody",
    )
    .unwrap()
    .unwrap()
  assert_eq(client_saved_submission_public_phase(stored), "not_accepted")
  assert_eq(
    client_saved_submission_record(stored).preparation_problem,
    Some(problem),
  )
  let attempt = prepare_client_submission_preparing_attempt(
    "local",
    reference,
    intent_cid,
    selected,
    (_, _, _) => Ok(()),
  ).unwrap()
  assert_eq(attempt.expected_revision, None)
  assert_eq(
    attempt.target.namespace_name,
    "client_submission_preparing_attempt",
  )
  assert_true(
    prepare_client_submission_preparing_attempt(
      "local",
      reference,
      intent_cid,
      "bad\nsecond",
      (_, _, _) => Ok(()),
    )
    is Err(Encoding),
  )
  assert_true(
    prepare_client_submission_preparing_attempt(
      "local",
      reference,
      intent_cid,
      selected,
      (_, _, _) => Err(CapacityExceeded),
    )
    is Err(CapacityExceeded),
  )
  let original_attempt = inventory_row(attempt.target.key, attempt.body)
  fn read_exact(table, key, bound) {
    guard table == attempt.target.namespace_name &&
      key == attempt.target.key &&
      bound == CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64() else {
      return Err("foreign attempt point")
    }
    Ok(Some(original_attempt))
  }
  assert_eq(
    read_client_submission_preparing_attempt(
      "local", reference, intent, read_exact, "custody",
    ),
    Ok(Some(selected)),
  )
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored, "local", read_exact, "custody",
    ),
    Ok(()),
  )
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored, "other", read_exact, "custody",
    ),
    Err("custody"),
  )
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored,
      "local",
      (_, _, _) => Ok(None),
      "custody",
    ),
    Err("custody"),
  )
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored,
      "local",
      (_, _, _) => Ok(Some({ ..original_attempt, revision: 1L, })),
      "custody",
    ),
    Err("custody"),
  )
  let other_reference = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(reference),
    "another-attempt",
  ).unwrap()
  let other = prepare_client_submission_preparing_attempt(
    "local",
    other_reference,
    intent_cid,
    selected,
    (_, _, _) => Ok(()),
  ).unwrap()
  let foreign = { ..original_attempt, body: other.body, }
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored,
      "local",
      (_, _, _) => Ok(Some(foreign)),
      "custody",
    ),
    Err("custody"),
  )
  let later = read_client_saved_submission(
      reference,
      (_, _) => Ok(Some({ ..submission, revision: 1L, })),
      _ => abort("later preparation failure does not have a Run"),
      "custody",
    )
    .unwrap()
    .unwrap()
  assert_eq(client_saved_submission_public_phase(later), "preparation_failed")
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      later,
      "local",
      (_, _, _) => abort("only initial refusal reads its attempt"),
      "custody",
    ),
    Ok(()),
  )
}
