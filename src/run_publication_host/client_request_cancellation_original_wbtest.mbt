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
fn verify_saved_request_cancellation_transfer(
  original : ClientLocalNodeValuesAdmission,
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
  let current = () => true
  let pending_receipt = inspect_client_request_cancellation_target(
    preparing_target, read, current,
  ).unwrap()
  let pending : Result[
    ClientRequestCancellationJournalWrite,
    ClientRequestCancellationTransferIssue[String],
  ] = prepare_client_request_cancellation_before_run(
    preparing_target, pending_receipt, current,
  )
  let pending = pending.unwrap()
  assert_eq(
    client_request_cancellation_journal_write_outcome(pending),
    (AcceptCancellation, None),
  )
  let (pending_guards, pending_writes) = client_request_cancellation_journal_write_rows(
    pending,
  )
  assert_eq(pending_guards.length(), 2)
  assert_eq(pending_guards[0].row.body, preparing.body)
  assert_eq(pending_guards[1].row.body, attempt.body)
  assert_eq(pending_writes.length(), 1)
  assert_true(pending_writes[0].expected_revision is None)
  let request_row = inventory_row(key, pending_writes[0].body)
  let staged_pending = (table, point, _) => {
    if table == CLIENT_REQUEST_CANCELLATION_NAMESPACE && point == key {
      Ok(Some(request_row))
    } else {
      Err("unexpected receipt read")
    }
  }
  let retained = inspect_client_request_cancellation_target(
    preparing_target, staged_pending, current,
  ).unwrap()
  assert_true(retained is None)
  let retried : Result[
    ClientRequestCancellationJournalWrite,
    ClientRequestCancellationTransferIssue[String],
  ] = prepare_client_request_cancellation_before_run(
    preparing_target, retained, current,
  )
  let retried = retried.unwrap()
  assert_eq(
    client_request_cancellation_journal_write_outcome(retried),
    (AlreadyRequested, None),
  )
  assert_true(
    client_request_cancellation_journal_write_rows(retried).1.is_empty(),
  )
  let admitted : Result[
    ClientRequestCancellationJournalWrite,
    ClientRequestCancellationTransferIssue[String],
  ] = prepare_client_request_cancellation_before_run(
    target, pending_receipt, current,
  )
  assert_true(admitted is Err(CustodyLost))

  // A retained pre-migration journal carries the two original rows and a
  // Run head. Both the inventory and the cold reader still admit them.
  let before = read("client_runs", key, 131072L).unwrap().unwrap()
  let definition_cid = @publication.publication_contract_identity(
    original.definition,
  )
  let revision = before.revision + 1L
  let body = client_request_cancellation_transfer_body(
    key,
    request_row.body,
    definition_cid,
    revision,
  )
  let transfer_row = inventory_row(@sha.hex(body), body)
  let head = { record_key: transfer_row.key, observed_revision: revision, }
  let (original_run, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    before.body,
  ).unwrap()
  let successor = client_run_journal_row_body(
    { ..original_run, cancellation_head: Some(head), debug_park: None, },
    local_run_policy_originals=policy,
    run_observation_originals=observation,
  ).unwrap()
  let returned = accepted.map(entry => {
    if entry.0 == "client_runs" {
      (entry.0, { ..before, revision, body: successor, })
    } else {
      entry
    }
  })
  returned.push((CLIENT_REQUEST_CANCELLATION_NAMESPACE, request_row))
  returned.push((CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE, transfer_row))
  returned.push(("client_cancel_custody", inventory_row("issued", b"0")))
  fn audit(inventory, run_coverage) {
    inspect_client_cancellation_journal_inventory_original(
      16,
      (table, cursor) => inventory_scan(inventory, table, cursor),
      (table, selected) => {
        if selected == transfer_row.key {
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
    entry.0 != CLIENT_REQUEST_CANCELLATION_NAMESPACE ||
    entry.1.key != request_row.key
  })
  assert_true(audit(missing_witness, None) is Err("missing"))
  let missing_transfer = returned.filter(entry => {
    entry.0 != CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE ||
    entry.1.key != transfer_row.key
  })
  assert_true(audit(missing_transfer, None) is Err("missing"))
  missing_transfer.push((CLIENT_REQUEST_CANCELLATION_NAMESPACE, transfer_row))
  assert_true(audit(missing_transfer, None) is Err("missing"))
  missing_witness.push(
    (CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE, request_row),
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
