///|
fn request_cancellation_fixture_attempt(
  original : ClientLocalNodeValuesAdmission,
) -> ClientJournalPhysicalRow {
  inventory_row(
    client_request_scope_cid(original.request),
    prepare_client_submission_preparing_attempt(
      @publication.run_definition_namespace(original.definition).unwrap(),
      original.reference,
      client_submitted_intent_cid(original.intent),
      "physical-first-submit-attempt",
      (_, _, _) => Ok(()),
    ).unwrap().body,
  )
}

///|
fn request_cancellation_fixture_row(
  original : ClientLocalNodeValuesAdmission,
) -> ClientJournalPhysicalRow {
  inventory_row(
    client_request_scope_cid(original.request),
    client_request_cancellation_body(
      original.reference,
      original.intent,
      request_cancellation_fixture_attempt(original).body,
    ),
  )
}

///|
fn verify_request_cancellation_run_transfer(
  original : ClientLocalNodeValuesAdmission,
  installed : ClientLocalNodeValuesInstalledPolicy,
  rows : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let namespace_id = @publication.run_definition_namespace(original.definition).unwrap()
  let scope = client_request_authority_scope_cid(original.request)
  let request = client_request_caller_id(original.request)
  let key = client_request_scope_cid(original.request)
  let attempt = request_cancellation_fixture_attempt(original)
  let accepted = rows.copy()
  accepted.push((CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE, attempt))
  fn read(table, point, _) {
    inventory_read(accepted, table, point)
  }
  let target = read_client_request_cancellation_target(
      namespace_id,
      scope,
      request,
      read,
      _ => Ok(()),
      _ => true,
      reference => reference.wire == original.reference.wire,
      () => true,
    )
    .unwrap()
    .unwrap()
  // The internal Run is already admitted. A Publishing commit need not
  // wait for the outer Ready CAS to win its race with cancellation.
  let preparing = inventory_row(
    request,
    client_submitted_intent_journal_row_body(
      original.reference.wire,
      original.intent,
    ).unwrap(),
  )
  let preparing_target = read_client_request_cancellation_target(
      namespace_id,
      scope,
      request,
      (table, key, extent) => {
        if table == "client_submitted_intents" && key == request {
          Ok(Some(preparing))
        } else {
          read(table, key, extent)
        }
      },
      _ => Ok(()),
      _ => true,
      reference => reference.wire == original.reference.wire,
      () => true,
    )
    .unwrap()
    .unwrap()
  let before = read("client_runs", key, 131072L).unwrap().unwrap()
  let calls = Ref(0)
  fn observe_terminal(checked_run) {
    let (bound_request, bound_definition, bound_store) = client_request_cancellation_run_publication_originals(
      checked_run,
    )
    if client_request_scope_cid(bound_request) != key ||
      @publication.publication_contract_identity(bound_definition) !=
      @publication.publication_contract_identity(original.definition) ||
      bound_store is None {
      return Err("wrong publication original")
    }
    calls.val += 1
    Ok(true)
  }
  assert_true(
    prepare_client_request_cancellation_run_transfer(
      preparing_target,
      before,
      observe_terminal,
      (_, _, _) => Ok(None),
      _ => Ok(()),
      (_, _, _) => Ok(()),
      () => true,
      installed,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      "2026-07-01T00:00:00.000Z",
      _ => true,
    )
    is Err(CustodyLost),
  )
  assert_eq(calls.val, 0)
  assert_true(
    prepare_client_request_cancellation_run_transfer(
      preparing_target,
      before,
      observe_terminal,
      read,
      _ => Ok(()),
      (_, _, _) => Ok(()),
      () => true,
      installed,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      "2026-07-01T00:00:00.000Z",
      _ => true,
    )
    is Ok((AlreadyTerminal, None)),
  )
  assert_eq(calls.val, 1)
  assert_true(
    prepare_client_request_cancellation_run_transfer(
      preparing_target,
      before,
      _ => Err("publication currentness lost"),
      read,
      _ => Ok(()),
      (_, _, _) => Ok(()),
      () => true,
      installed,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      "2026-07-01T00:00:00.000Z",
      _ => true,
    )
    is Err(Observation("publication currentness lost")),
  )
  fn absence(table, selected, extent) {
    if table == "client_runs" {
      Ok(None)
    } else {
      read(table, selected, extent)
    }
  }
  fn plan(target, observed, terminal) {
    prepare_client_request_cancellation_journal_write(
      target,
      observed,
      terminal,
      _ => Ok(()),
      (_, _, _) => Ok(()),
      () => true,
      installed,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      "2026-07-01T00:00:00.000Z",
      _ => true,
    )
  }
  let pending = plan(preparing_target, absence, _ => {
    Err("no terminal read before Run")
  }).unwrap()
  assert_eq(
    client_request_cancellation_journal_write_outcome(pending),
    (AcceptCancellation, None),
  )
  let (pending_guards, pending_writes) = client_request_cancellation_journal_write_rows(
    pending,
  )
  assert_eq(pending_guards.length(), 2)
  assert_eq(pending_guards[1].row.body, attempt.body)
  assert_eq(pending_guards[0].row.body, preparing.body)
  assert_eq(pending_writes.length(), 1)
  assert_true(pending_writes[0].expected_revision is None)
  assert_true(plan(target, absence, observe_terminal) is Err(CustodyLost))
  assert_true(
    confirm_client_request_cancellation_journal_write(
      pending, preparing_target, absence, "missing",
    )
    is Err("missing"),
  )
  let staged_pending = (table, point, extent) => {
    let expected = pending_writes[0]
    if table == expected.target.namespace_name && point == expected.target.key {
      Ok(Some(inventory_row(point, expected.body)))
    } else {
      absence(table, point, extent)
    }
  }
  assert_true(
    confirm_client_request_cancellation_journal_write(
      pending, preparing_target, staged_pending, "missing",
    )
    is Ok(_),
  )
  assert_true(
    confirm_client_request_cancellation_journal_write(
      pending, target, staged_pending, "missing",
    )
    is Err("missing"),
  )
  assert_true(
    confirm_client_request_cancellation_journal_write(
      pending,
      preparing_target,
      (table, key, extent) => {
        if table == "client_runs" {
          read(table, key, extent)
        } else {
          staged_pending(table, key, extent)
        }
      },
      "missing",
    )
    is Err("missing"),
  )
  let retried = plan(preparing_target, staged_pending, observe_terminal).unwrap()
  assert_eq(
    client_request_cancellation_journal_write_outcome(retried),
    (AlreadyRequested, None),
  )
  assert_true(
    client_request_cancellation_journal_write_rows(retried).1.is_empty(),
  )
  let terminal = plan(preparing_target, read, _ => Ok(true)).unwrap()
  assert_eq(
    client_request_cancellation_journal_write_outcome(terminal),
    (
      AlreadyTerminal,
      Some(
        (
          @publication.publication_contract_identity(original.definition),
          before.revision,
        ),
      ),
    ),
  )
  assert_true(
    client_request_cancellation_journal_write_rows(terminal).1.is_empty(),
  )
  let active = plan(preparing_target, read, _ => Ok(false)).unwrap()
  assert_eq(
    client_request_cancellation_journal_write_outcome(active),
    (
      AcceptCancellation,
      Some(
        (
          @publication.publication_contract_identity(original.definition),
          before.revision + 1L,
        ),
      ),
    ),
  )
  let (active_guards, active_writes) = client_request_cancellation_journal_write_rows(
    active,
  )
  assert_eq(active_guards.map(row => row.namespace_name), [
    "client_submitted_intents",
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE,
    "client_runs",
  ])
  assert_eq(active_writes.map(write => write.target.namespace_name), [
    CLIENT_REQUEST_CANCELLATION_NAMESPACE,
    CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE,
    "client_runs",
  ])
  assert_eq(active_writes[2].expected_revision, Some(before.revision))
  let request_row = inspect_client_request_cancellation_target(target, read, () => {
      true
    })
    .unwrap()
    .unwrap()
  fn select(physical, terminal, read, allowed) {
    prepare_client_request_cancellation_run_transfer(
      target,
      physical,
      _ => Ok(terminal),
      read,
      _ => Ok(()),
      (_, _, _) => Ok(()),
      allowed,
      installed,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      "2026-07-01T00:00:00.000Z",
      _ => true,
    )
  }
  assert_true(
    select(before, true, read, () => true) is Ok((AlreadyTerminal, None)),
  )
  assert_true(select(before, false, read, () => false) is Err(Unauthorized))
  assert_true(
    select(before, false, (_, _, _) => Ok(None), () => true) is Err(CustodyLost),
  )
  assert_true(
    select({ ..before, key: "other", }, false, read, () => true)
    is Err(CustodyLost),
  )
  let maximum = 2147483647L
  let last = { ..before, revision: maximum - 1L, }
  let exhausted = { ..before, revision: maximum, }
  guard select(last, false, read, () => true)
    is Ok((AcceptCancellation, Some(last_transfer))) else {
    fail("last representable revision must be admitted")
  }
  let (_, last_successor, _) = client_request_cancellation_run_transfer_rows(
    last_transfer,
  )
  let (last_run, _, _) = decode_client_run_journal_row_with_observation_originals(
    last_successor.body,
  ).unwrap()
  assert_eq(last_run.cancellation_head.unwrap().observed_revision, maximum)
  assert_eq(last_successor.expected_revision, Some(maximum - 1L))
  assert_true(select(exhausted, false, read, () => true) is Err(CustodyLost))
  assert_true(
    select(exhausted, true, read, () => true) is Ok((AlreadyTerminal, None)),
  )
  guard select(before, false, read, () => true)
    is Ok((AcceptCancellation, Some(transfer))) else {
    fail("missing transfer")
  }
  let (original_run, successor, receipt) = client_request_cancellation_run_transfer_rows(
    transfer,
  )
  assert_eq(original_run.body, before.body)
  assert_eq(successor.expected_revision, Some(before.revision))
  assert_eq(receipt.expected_revision, None)
  assert_eq(receipt.target.key, @sha.hex(receipt.body))
  let (run, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    successor.body,
  ).unwrap()
  let (prior, original_policy, original_observation) = decode_client_run_journal_row_with_observation_originals(
    before.body,
  ).unwrap()
  assert_eq(policy, original_policy)
  assert_eq(observation, original_observation)
  assert_eq(run.publication_binding, prior.publication_binding)
  guard run.cancellation_head is Some(head) else {
    fail("missing accepted head")
  }
  assert_eq(head.record_key, receipt.target.key)
  assert_eq(head.observed_revision, before.revision + 1L)
  assert_true(
    confirm_client_request_cancellation_run_transfer(
      target, transfer, read, "missing",
    )
    is Err("missing"),
  )
  let returned = accepted.copy()
  for index, entry in returned {
    if entry.0 == "client_runs" {
      returned[index] = (
        entry.0,
        { ..before, revision: before.revision + 1L, body: successor.body, },
      )
    }
  }
  returned.push(
    (
      request_row.target.namespace_name,
      inventory_row(request_row.target.key, request_row.body),
    ),
  )
  returned.push(
    (
      receipt.target.namespace_name,
      inventory_row(receipt.target.key, receipt.body),
    ),
  )
  let after = {
    ..before,
    revision: before.revision + 1L,
    body: successor.body,
  }
  let read_after = (table, key, _) => inventory_read(returned, table, key)
  assert_true(
    confirm_client_request_cancellation_run_transfer(
      target, transfer, read_after, "missing",
    )
    is Ok(_),
  )
  assert_true(
    select(after, false, read_after, () => true) is Ok((AlreadyRequested, None)),
  )
  assert_true(
    confirm_client_request_cancellation_journal_write(
      active, target, read_after, "missing",
    )
    is Ok(_),
  )
  assert_true(
    confirm_client_request_cancellation_journal_write(
      active, target, read, "missing",
    )
    is Err("missing"),
  )
  assert_true(select(after, false, read, () => true) is Err(CustodyLost))
  returned.push(("client_cancel_custody", inventory_row("issued", b"0")))
  fn audit(inventory, run_coverage) {
    inspect_client_cancellation_journal_inventory_original(
      16,
      (table, cursor) => inventory_scan(inventory, table, cursor),
      (table, selected) => {
        if selected == receipt.target.key {
          return Err("duplicate transfer read")
        }
        inventory_read(inventory, table, selected)
      },
      (row, _) => {
        guard decode_client_run_journal_row_with_observation_originals(row.body)
          is Ok((value, _, _)) else {
          return Err("missing")
        }
        Ok({
          request: value.request,
          definition: value.definition,
          cancellation_head: value.cancellation_head,
        })
      },
      "missing",
      None,
      run_coverage,
    )
  }
  assert_true(audit(returned, None) is Ok((0, 0L)))
  let run_issued = inventory_read(returned, "client_run_custody", "issued")
    .unwrap()
    .unwrap()
  assert_true(audit(returned, Some((1, run_issued.revision, 1))) is Ok((0, 0L)))
  assert_true(
    audit(returned, Some((1, run_issued.revision, 0))) is Err("missing"),
  )
  let missing_witness = returned.filter(entry => {
    entry.0 != request_row.target.namespace_name ||
    entry.1.key != request_row.target.key
  })
  assert_true(audit(missing_witness, None) is Err("missing"))
  let missing_transfer = returned.filter(entry => {
    entry.0 != receipt.target.namespace_name ||
    entry.1.key != receipt.target.key
  })
  assert_true(audit(missing_transfer, None) is Err("missing"))
  missing_transfer.push(
    (
      CLIENT_REQUEST_CANCELLATION_NAMESPACE,
      inventory_row(receipt.target.key, receipt.body),
    ),
  )
  assert_true(audit(missing_transfer, None) is Err("missing"))
  missing_witness.push(
    (
      CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE,
      inventory_row(request_row.target.key, request_row.body),
    ),
  )
  assert_true(audit(missing_witness, None) is Err("missing"))
  let orphan = returned.map(entry => {
    if entry.0 == "client_runs" {
      (entry.0, before)
    } else {
      entry
    }
  })
  assert_true(audit(orphan, None) is Err("missing"))
  let changed_submission = returned.map(entry => {
    if entry.0 != "client_submitted_intents" {
      entry
    } else {
      let (table, row) = entry
      (table, { ..row, body: b"damaged", })
    }
  })
  assert_true(audit(changed_submission, None) is Err("missing"))
  let snapshot = read_client_saved_run_reference(
    namespace_id,
    scope,
    @publication.publication_contract_identity(original.definition),
    (table, key) => inventory_read(returned, table, key),
    row => {
      inspect_client_saved_run_original(original.reference, row, "missing").map(
        client_saved_source_free_run_inspection,
      )
    },
    "missing",
  ).unwrap()
  assert_true(
    confirm_client_saved_submission_cancellation(
      snapshot,
      (table, key) => inventory_read(returned, table, key),
      "missing",
    )
    is Ok(true),
  )
  assert_true(
    confirm_client_saved_submission_cancellation(
      snapshot,
      (table, key) => inventory_read(rows, table, key),
      "missing",
    )
    is Err("missing"),
  )
}

///|
test "request cancellation reads one genuine accepted request and immutable receipt" {
  let reference = named_original_reference()
  let intent = named_original_intent()
  let scope = reference.epoch.authority_scope_cid
  let request = reference.request_id
  let attempt_key = client_preparing_attempt_point(reference).unwrap().key
  let attempt = inventory_row(
    attempt_key,
    prepare_client_submission_preparing_attempt(
      "local",
      reference,
      client_submitted_intent_cid(intent),
      "actual-submitter",
      (_, _, _) => Ok(()),
    ).unwrap().body,
  )
  let submission = inventory_row(
    request,
    client_submitted_intent_journal_row_body(reference.wire, intent).unwrap(),
  )
  let attempts = Ref(0)
  let points : Array[String] = []
  fn select(
    namespace_id,
    authority,
    key,
    retained,
    allowed,
    accepted,
    funded,
  ) -> Result[
    ClientRequestCancellationTarget?,
    ClientRequestCancellationTargetIssue[String],
  ] {
    read_client_request_cancellation_target(
      namespace_id,
      authority,
      key,
      (table, actual, _) => {
        points.push(table)
        if table == CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE &&
          actual == attempt_key {
          attempts.val += 1
          Ok(accepted)
        } else if table == "client_submitted_intents" && actual == key {
          Ok(retained)
        } else {
          Err("incorrect request key")
        }
      },
      _ => Ok(()),
      bytes => funded && bytes == CLIENT_REQUEST_CANCELLATION_BODY_BYTES,
      value => allowed && value.wire == reference.wire,
      () => allowed,
    )
  }
  assert_true(
    select("local", scope, request, None, true, Some(attempt), true) is Ok(None),
  )
  assert_eq(attempts.val, 0)
  assert_true(
    select(
      "local",
      scope,
      request,
      Some(submission),
      false,
      Some(attempt),
      true,
    )
    is Err(Unauthorized),
  )
  assert_eq(points, ["client_submitted_intents"])
  assert_true(
    select(
      "local",
      "sha256:" + "a".repeat(64),
      request,
      Some(submission),
      true,
      Some(attempt),
      true,
    )
    is Err(CustodyLost),
  )
  assert_eq(attempts.val, 0)
  assert_true(
    select(
      "foreign",
      scope,
      request,
      Some(submission),
      true,
      Some(attempt),
      true,
    )
    is Err(CustodyLost),
  )
  assert_true(
    select("local", scope, request, Some(submission), true, None, true)
    is Err(CustodyLost),
  )
  assert_true(
    select(
      "local",
      scope,
      request,
      Some(submission),
      true,
      Some(attempt),
      false,
    )
    is Err(CapacityExceeded),
  )
  let target = select(
      "local",
      scope,
      request,
      Some(submission),
      true,
      Some(attempt),
      true,
    )
    .unwrap()
    .unwrap()
  let retained = client_request_cancellation_target_submission(target)
  assert_eq(retained.key, submission.key)
  assert_eq(retained.revision, submission.revision)
  assert_eq(retained.body, submission.body)
  let original : Result[
    ClientJournalPhysicalMutation?,
    ClientRequestCancellationTargetIssue[String],
  ] = inspect_client_request_cancellation_target(
    target,
    (_, _, _) => Ok(None),
    () => true,
  )
  let mutation = original.unwrap().unwrap()
  assert_eq(mutation.target.namespace_name, "client_request_cancellations")
  assert_eq(mutation.expected_revision, None)
  assert_eq(mutation.body.length(), CLIENT_REQUEST_CANCELLATION_BODY_BYTES)
  let row = inventory_row(mutation.target.key, mutation.body)
  fn observe(
    retained,
    allowed,
  ) -> Result[
    ClientJournalPhysicalMutation?,
    ClientRequestCancellationTargetIssue[String],
  ] {
    inspect_client_request_cancellation_target(
      target,
      (table, key, bytes) => {
        if table == mutation.target.namespace_name &&
          key == mutation.target.key &&
          bytes == CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64() {
          Ok(Some(retained))
        } else {
          Err("incorrect cancellation target")
        }
      },
      () => allowed,
    )
  }
  assert_true(observe(row, true) is Ok(None))
  assert_true(observe({ ..row, revision: 1L, }, true) is Err(CustodyLost))
  assert_true(observe({ ..row, body: b"altered", }, true) is Err(CustodyLost))
  assert_true(observe(row, false) is Err(Unauthorized))
}
