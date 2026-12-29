///|
test "Node Preparing keeps the admitted clock floor and visits one guarded append group" {
  let original = append_original_record()
  let epoch = client_submission_reference_record_epoch(original.reference)
  let authority = inventory_row(
    "authority",
    epoch_authority_fixture_body("0"),
    revision=5L,
  )
  let issued = inventory_row("issued", b"0", revision=7L)
  let usage = inventory_row("retained", b"0:0", revision=7L)
  let custody = admit_client_submission_epoch_custody(authority.body).unwrap()
  let selected = select_client_node_submission_epoch_clock(
    custody,
    epoch,
    1200L,
    None,
  ).unwrap()
  let reads : Array[(String, String, Int64)] = []
  fn plan(custody, clock, authority, retained) {
    prepare_client_node_submission_preparing(
      custody,
      clock,
      original.reference,
      original.intent,
      authority,
      issued,
      usage,
      1024,
      67108864L,
      (namespace_name, key, bound) => {
        reads.push((namespace_name, key, bound))
        if namespace_name == "client_submitted_intents" &&
          key == append_request_id {
          Ok(retained)
        } else if (
            namespace_name == "client_submitted_intent_retirement" &&
            key == "retired"
          ) ||
          (namespace_name == "client_submission_restarts" && key == "issued") {
          Ok(None)
        } else {
          Err("unexpected read")
        }
      },
      _ => Ok(()),
      _ => Err(CustodyLost),
      (_, _, _) => Ok(()),
      "foreign",
    )
  }
  guard plan(custody, selected, authority, None) is Ok(InsertPreparing(group)) else {
    fail("expected original first Preparing plan")
  }
  let encoded_reference = client_submission_reference_record_wire(
    original.reference,
  )
  let reopened_reference = admit_client_submission_reference_record(
    encoded_reference,
  ).unwrap()
  assert_true(
    client_node_submission_preparing_matches_reference(
      group, reopened_reference,
    ),
  )
  let other_reference = prepare_client_submission_reference_record(
    epoch, "same-epoch-foreign-nonce",
  ).unwrap()
  assert_false(
    client_node_submission_preparing_matches_reference(group, other_reference),
  )
  let guards = client_node_submission_preparing_guards(group)
  assert_eq(guards.map(row => (row.namespace_name, row.row.revision)), [
    ("client_submission_epoch", 5L),
    ("client_submitted_intent_custody", 7L),
    ("client_submitted_intent_usage", 7L),
  ])
  let writes : Array[(String, String, Int64?, Bytes)] = []
  assert_true(
    visit_client_node_submission_preparing_writes(group, (
      table,
      key,
      revision,
      body,
    ) => {
      writes.push((table, key, revision, body))
      true
    }),
  )
  assert_eq(writes.map(row => (row.0, row.1, row.2)), [
    ("client_submission_epoch", "authority", Some(5L)),
    ("client_submitted_intent_custody", "issued", Some(7L)),
    ("client_submitted_intent_usage", "retained", Some(7L)),
    ("client_submitted_intents", append_request_id, None),
  ])
  assert_eq(writes[0].3, epoch_authority_fixture_body("1200"))
  let accepted = writes[3].3
  assert_eq(
    accepted,
    client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(original.reference),
      original.intent,
    ).unwrap(),
  )
  assert_eq(
    client_node_submission_preparing_point_bounds(1024),
    Some((4096L, 4L, 24L)),
  )
  assert_eq(reads, [
    ("client_submitted_intent_retirement", "retired", 4L),
    ("client_submitted_intents", append_request_id, 262144L),
    ("client_submission_restarts", "issued", 24L),
  ])
  let successor = writes.map(item => {
    let next_revision = item.2.map(revision => revision + 1L).unwrap_or(0L)
    (item.0, inventory_row(item.1, item.3, revision=next_revision))
  })
  fn confirm(rows) {
    confirm_client_node_submission_preparing(
      group,
      reopened_reference,
      (namespace_name, key, _) => inventory_read(rows, namespace_name, key),
      "foreign",
    )
  }
  assert_true(
    confirm_client_node_submission_preparing(
      group,
      other_reference,
      (_, _, _) => Err("unexpected read"),
      "foreign",
    )
    is Err("foreign"),
  )
  assert_eq(confirm(successor).unwrap().unwrap().body, accepted)
  let original_authority = successor[0]
  successor[0] = (
    original_authority.0,
    inventory_row(
      "authority",
      epoch_authority_fixture_body("1700"),
      revision=7L,
    ),
  )
  assert_eq(confirm(successor).unwrap().unwrap().body, accepted)
  successor[0] = (
    original_authority.0,
    inventory_row(
      "authority",
      epoch_authority_fixture_body("1700"),
      revision=6L,
    ),
  )
  assert_true(confirm(successor) is Err("foreign"))
  successor[0] = original_authority
  let original_receipt = successor[3]
  successor[3] = (
    original_receipt.0,
    inventory_row(append_request_id, Bytes::makei(accepted.length(), _ => 65)),
  )
  assert_true(confirm(successor) is Err("foreign"))
  successor[3] = original_receipt
  let counter = successor[1]
  let original_usage = successor[2]
  let used = client_submitted_journal_usage(original_usage.1, 1, 1024).unwrap()
  successor[1] = (counter.0, inventory_row("issued", b"2", revision=9L))
  successor[2] = (
    original_usage.0,
    inventory_row(
      "retained",
      client_submitted_journal_usage_body(2, used + 1L, 1024).unwrap(),
      revision=9L,
    ),
  )
  assert_eq(confirm(successor).unwrap().unwrap().body, accepted)

  let reopened = inventory_row("authority", writes[0].3, revision=6L)
  let reopened_custody = admit_client_submission_epoch_custody(reopened.body).unwrap()
  let within = select_client_node_submission_epoch_clock(
    reopened_custody,
    epoch,
    1500L,
    Some(selected),
  ).unwrap()
  guard plan(reopened_custody, within, reopened, None)
    is Ok(InsertPreparing(unchanged_floor)) else {
    fail("the existing interval should still permit fresh admission")
  }
  writes.clear()
  assert_true(
    visit_client_node_submission_preparing_writes(unchanged_floor, (
      table,
      key,
      revision,
      body,
    ) => {
      writes.push((table, key, revision, body))
      true
    }),
  )
  assert_eq(writes.length(), 3)
  assert_eq(writes[2].3, accepted)

  let expired = select_client_node_submission_epoch_clock(
    reopened_custody,
    epoch,
    2000L,
    Some(within),
  ).unwrap()
  guard plan(reopened_custody, expired, reopened, None)
    is Ok(RefuseEpoch(Expired, refused)) else {
    fail("the new expired submission needs only the authority floor")
  }
  writes.clear()
  assert_true(
    visit_client_node_submission_preparing_writes(refused, (
      table,
      key,
      revision,
      body,
    ) => {
      writes.push((table, key, revision, body))
      true
    }),
  )
  assert_eq(writes, [
    (
      "client_submission_epoch",
      "authority",
      Some(6L),
      epoch_authority_fixture_body("2000"),
    ),
  ])
  let retained = inventory_row(append_request_id, accepted)
  guard plan(reopened_custody, expired, reopened, Some(retained))
    is Ok(RetainedSubmission(snapshot)) else {
    fail("the same accepted Preparing must remain observable after expiry")
  }
  assert_eq(client_saved_submission_row(snapshot).body, accepted)
  assert_true(
    plan(custody, within, authority, None) is Err(Observation("foreign")),
  )
  let changed = inventory_row(
    "authority",
    epoch_authority_fixture_body("1201"),
    revision=6L,
  )
  assert_true(
    plan(reopened_custody, within, changed, None) is Err(Observation("foreign")),
  )
}

///|
test "the accepted Preparing transaction lends the actual first submit attempt after restart" {
  let original = append_original_record()
  let epoch = client_submission_reference_record_epoch(original.reference)
  let authority = inventory_row(
    "authority",
    epoch_authority_fixture_body("0"),
    revision=5L,
  )
  let custody = admit_client_submission_epoch_custody(authority.body).unwrap()
  let clock = select_client_node_submission_epoch_clock(
    custody,
    epoch,
    1200L,
    None,
  ).unwrap()
  guard prepare_client_node_submission_preparing(
      custody,
      clock,
      original.reference,
      original.intent,
      authority,
      inventory_row("issued", b"0", revision=7L),
      inventory_row("retained", b"0:0", revision=7L),
      1024,
      67108864L,
      (_, _, _) => Ok(None),
      _ => Ok(()),
      _ => Ok(()),
      (_, _, _) => Ok(()),
      "foreign",
    )
    is Ok(InsertPreparing(accepted)) else {
    fail("expected a new Preparing")
  }
  let selected = "original-attempt-受付🔖"
  let group = bind_client_node_submission_preparing_attempt(
    accepted,
    "local",
    selected,
    (_, _, _) => Ok(()),
  ).unwrap()
  assert_true(
    bind_client_node_submission_preparing_attempt(
      group,
      "local",
      "retry-attempt",
      (_, _, _) => Ok(()),
    )
    is Err(Encoding),
  )
  assert_true(
    bind_client_node_submission_preparing_attempt(
      accepted,
      "local",
      "bad\nsecond",
      (_, _, _) => Ok(()),
    )
    is Err(Encoding),
  )
  assert_true(
    bind_client_node_submission_preparing_attempt(accepted, "local", selected, (
      _,
      _,
      _,
    ) => Err(CapacityExceeded))
    is Err(CapacityExceeded),
  )
  let rows = []
  assert_true(
    visit_client_node_submission_preparing_writes(group, (
      table,
      key,
      revision,
      body,
    ) => {
      rows.push(
        (
          table,
          inventory_row(
            key,
            body,
            revision=revision.map(value => value + 1L).unwrap_or(0L),
          ),
        ),
      )
      true
    }),
  )
  assert_eq(rows.length(), 5)
  assert_eq(rows[3].0, "client_submitted_intents")
  assert_eq(rows[4].0, CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE)
  assert_eq(
    rows[3].1.body,
    client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(original.reference),
      original.intent,
    ).unwrap(),
  )
  fn read_from(snapshot, table, key, _) {
    inventory_read(snapshot, table, key)
  }
  fn verify(snapshot) {
    confirm_client_node_submission_preparing(
      group,
      original.reference,
      (table, key, max) => read_from(snapshot, table, key, max),
      "foreign",
    )
  }
  let copy = rows.copy()
  assert_true(verify(copy) is Ok(Some(_)))
  // A subsequent issue and standalone retirement each move both physical
  // generations. Only the issue increases cumulative issued count.
  let after_retirement = rows.map(item => {
    let (namespace_name, row) = item
    if namespace_name == "client_submitted_intent_custody" {
      (namespace_name, { ..row, body: b"2", revision: 10L, })
    } else if namespace_name == "client_submitted_intent_usage" {
      (namespace_name, { ..row, revision: 10L, })
    } else {
      item
    }
  })
  after_retirement.push(
    (CLIENT_SUBMISSION_RETIREMENT_NAMESPACE, inventory_row("retired", b"1")),
  )
  assert_true(verify(after_retirement) is Ok(Some(_)))
  let usage = after_retirement[2]
  after_retirement[2] = (usage.0, { ..usage.1, revision: 11L, })
  assert_true(verify(after_retirement) is Err("foreign"))
  assert_eq(
    read_client_submission_preparing_attempt(
      "local",
      original.reference,
      original.intent,
      (table, key, max) => read_from(copy, table, key, max),
      "foreign",
    ).unwrap(),
    Some(selected),
  )
  assert_true(
    read_client_submission_preparing_attempt(
      "foreign",
      original.reference,
      original.intent,
      (table, key, max) => read_from(copy, table, key, max),
      "foreign",
    )
    is Err("foreign"),
  )
  let foreign = prepare_client_submission_reference_record(
    epoch, "foreign-nonce",
  ).unwrap()
  assert_true(
    read_client_submission_preparing_attempt(
      "local",
      foreign,
      original.intent,
      (_, _, _) => Ok(Some(copy[4].1)),
      "foreign",
    )
    is Err("foreign"),
  )
  let (table, row) = copy[4]
  copy[4] = (table, { ..row, revision: 1L, })
  assert_true(verify(copy) is Err("foreign"))
  copy[4] = (
    table,
    {
      ..row,
      body: prepare_client_submission_preparing_attempt(
        "local",
        original.reference,
        client_submitted_intent_cid(original.intent),
        "retry-attempt",
        (_, _, _) => Ok(()),
      ).unwrap().body,
    },
  )
  assert_true(verify(copy) is Err("foreign"))
  assert_true(verify(rows.filter(row => row.0 != table)) is Err("foreign"))
}

///|
test "an initial checker refusal keeps the same reference, attempt and row codec" {
  let original = append_original_record()
  let reference = original.reference
  let epoch = client_submission_reference_record_epoch(reference)
  let authority = inventory_row(
    "authority",
    epoch_authority_fixture_body("0"),
    revision=5L,
  )
  let custody = admit_client_submission_epoch_custody(authority.body).unwrap()
  let clock = select_client_node_submission_epoch_clock(
    custody,
    epoch,
    1200L,
    None,
  ).unwrap()
  let problem = ("ClientProgramInvalidInput", "invalid_input")
  let no_rows : Array[(String, ClientJournalPhysicalRow)] = []
  fn prepare(rows) {
    prepare_client_node_submission_preparing(
      custody,
      clock,
      reference,
      original.intent,
      authority,
      inventory_row("issued", b"0", revision=7L),
      inventory_row("retained", b"0:0", revision=7L),
      1024,
      67108864L,
      (namespace_name, key, _) => inventory_read(rows, namespace_name, key),
      _ => Ok(()),
      _ => Err(CustodyLost),
      (_, _, _) => Ok(()),
      "foreign",
      initial_problem=Some({
        namespace_id: "local",
        attempt_id: "exact-checker-attempt",
        problem,
      }),
    )
  }
  guard prepare(no_rows) is Ok(InsertPreparing(group)) else {
    fail("expected initial checker problem and attempt")
  }
  let staged = []
  assert_true(
    visit_client_node_submission_preparing_writes(group, (
      namespace_name,
      key,
      revision,
      body,
    ) => {
      staged.push(
        (
          namespace_name,
          inventory_row(
            key,
            body,
            revision=revision.map(value => value + 1L).unwrap_or(0L),
          ),
        ),
      )
      true
    }),
  )
  assert_eq(staged.length(), 5)
  assert_eq(staged[3].0, "client_submitted_intents")
  assert_eq(staged[4].0, "client_submission_preparing_attempt")
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    original.intent,
    preparation_problem=Some(problem),
  ).unwrap()
  assert_eq(staged[3].1.body, body)
  let read = (namespace_name, key, _) => {
    inventory_read(staged, namespace_name, key)
  }
  assert_eq(
    confirm_client_node_submission_preparing(group, reference, read, "foreign")
    .unwrap()
    .unwrap().body,
    body,
  )
  assert_true(prepare([staged[4]]) is Err(Observation("foreign")))
  let stored = read_client_saved_submission(
      reference,
      (namespace_name, key) => inventory_read(staged, namespace_name, key),
      _ => abort("an initial refusal has no Run"),
      "foreign",
    )
    .unwrap()
    .unwrap()
  assert_eq(client_saved_submission_public_phase(stored), "not_accepted")
  assert_eq(
    client_saved_submission_record(stored).preparation_problem,
    Some(problem),
  )
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored, "local", read, "foreign",
    ),
    Ok(()),
  )
  assert_eq(
    confirm_client_saved_initial_problem_attempt(
      stored,
      "local",
      (namespace_name, key, _) => {
        inventory_read([staged[3]], namespace_name, key)
      },
      "foreign",
    ),
    Err("foreign"),
  )
  let already_preparing = inventory_row(
    append_request_id,
    client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      original.intent,
    ).unwrap(),
  )
  guard prepare([("client_submitted_intents", already_preparing)])
    is Ok(RetainedSubmission(retained)) else {
    fail("must retain the already accepted Preparing")
  }
  assert_eq(client_saved_submission_public_phase(retained), "preparing")
  let failed = { ..staged[3].1, revision: 1L, }
  guard prepare([("client_submitted_intents", failed)])
    is Ok(RetainedSubmission(retained)) else {
    fail("must retain the existing post-accept preparation failure")
  }
  assert_eq(
    client_saved_submission_public_phase(retained),
    "preparation_failed",
  )
}
