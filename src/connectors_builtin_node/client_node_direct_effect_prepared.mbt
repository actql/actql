///|
/// A Prepared direct Effect owned by this invocation only. No cold reader
/// can reconstruct the execution owner carried by this value.
pub struct ClientNodeDirectEffectPrepared {
  priv journal : @node_journal.Journal
  priv execution : @publication_host.ClientJournalPhysicalExactRow
  priv mut ledger : @publication_host.ClientDirectEffectLedgerPlan
  priv mut available : Bool
}

///|
/// Seal the two original evidence rows and the Prepared ledger in the same
/// Journal write. A missing response leaves recoverable evidence only.
#export_name("clientCommitNodeDirectEffectPrepared")
pub fn client_commit_node_direct_effect_prepared(
  journal : @node_journal.Journal,
  claimed : ClientNodeValuesPhysicalClaim,
  preview : @publication.EffectPreviewIdentity,
  continuation_wire : String,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> Result[ClientNodeDirectEffectPrepared, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectRunJournalOriginalUnavailable",
  )
  guard claimed.step.effect_capture_original() is Some(original) else {
    return Err(invalid)
  }
  let (execution_key, execution_body) = @publication_host.client_local_node_values_execution_owner_row(
    claimed.receipt,
  )
  let execution : @publication_host.ClientJournalPhysicalExactRow = {
    namespace_name: execution_key.namespace_name,
    row: { key: execution_key.key, revision: 0L, body: execution_body, },
  }
  commit_node_direct_effect_prepared(
    journal,
    original,
    continuation_wire,
    capture,
    storage,
    max_reservations,
    (_, continuation_cid) => {
      claimed.step
      .prepare_direct_effect_ledger(
        preview,
        continuation_cid,
        capture.claims,
        stage => client_fund_node_run_journal_decode(stage, fund_run),
        direct_effect_output_funding(fund_encode),
      )
      .map(prepared => (prepared, execution))
      .map_err(_ => invalid)
    },
    assert_current,
  )
}

///|
/// The existing ReadAccess or Model claim lends only the original Run. This
/// entry is called after a separate immediate Effect Commit was authorized.
#export_name("clientCommitNodeDirectResumedEffectPrepared")
pub fn client_commit_node_direct_resumed_effect_prepared(
  journal : @node_journal.Journal,
  resumed : ClientNodeTargetCheckpointReplacement,
  preview : @publication.EffectPreviewIdentity,
  continuation_wire : String,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[ClientNodeDirectEffectPrepared, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectRunJournalOriginalUnavailable",
  )
  commit_node_direct_effect_prepared(
    journal,
    resumed.capture,
    continuation_wire,
    capture,
    storage,
    max_reservations,
    (loan, continuation_cid) => {
      let points = @publication_host.new_client_journal_point_selection()
      let (predecessor, request, target) = match
        (resumed.opened, resumed.model) {
        (Some(opened), None) => {
          let input = opened.input
          let target = {
            scope: input.scope,
            checkpoint_id: input.checkpoint_id,
            checkpoint_cid: input.checkpoint_cid,
            run_definition_cid: @publication.publication_contract_identity(
              opened.original.definition,
            ),
          }
          guard read_node_closed_target_checkpoint(
              loan,
              target,
              input.resume_binding,
              access,
              selected=points,
            )
            is Ok(Some(closed)) &&
            closed.direct_effect_predecessor(
              input.intent_id,
              input.claim,
              input.resume_binding,
              clock(),
            )
            is Ok(predecessor) else {
            return Err(invalid)
          }
          (predecessor, closed.request, target)
        }
        (None, Some(model)) => {
          let target = model.target
          guard read_node_configured_checkpoint_from_loan(
              loan,
              target.scope,
              target.checkpoint_id,
              access,
              @publication_host.ExactResumeBinding(model.binding),
              false,
              selected=points,
            )
            is Ok(Some(ClosedModelReview(closed))) &&
            closed.checkpoint.artifact.checkpoint_cid == target.checkpoint_cid &&
            closed.direct_effect_predecessor(model.lease, clock())
            is Ok(predecessor) else {
            return Err(invalid)
          }
          (predecessor, closed.request, target)
        }
        _ => return Err(invalid)
      }
      let locator_key = @publication_host.client_checkpoint_locator_key(
        target.scope.authority_scope_cid,
        target.checkpoint_id,
      )
      let read = node_checkpoint_reader(loan, access, selected=points)
      let records = client_bind_node_publication_read(
        loan,
        access.fund_body,
        Some(points),
      )
      let (owner_key, owner_bound) = @publication_host.client_local_node_values_execution_owner_point(
        request,
      )
      guard read("client_checkpoint_id_index", locator_key) is Ok(Some(locator)) &&
        predecessor.prepare_direct_effect_ledger(
          resumed.capture,
          locator,
          preview,
          continuation_cid,
          capture.claims,
          direct_effect_output_funding(access.fund_nested),
        )
        is Ok(prepared) &&
        records.point(owner_key.namespace_name, owner_key.key, owner_bound)
        is Ok(Some(owner)) &&
        @publication_host.admit_client_local_node_values_execution_owner_receipt(
          request,
          prepared.publication_definition(),
          owner,
        )
        is Ok(_) else {
        return Err(invalid)
      }
      Ok((prepared, { namespace_name: owner_key.namespace_name, row: owner, }))
    },
    () => access.assert_current(),
  )
}

///|
fn direct_effect_output_funding(
  fund : (Int32, Int32, Int32) -> Bool,
) -> (Int32, Int32, Int32, Int32) -> Result[
  Unit,
  @publication_host.ClientJournalEncodingIssue,
] {
  (bytes, nodes, depth, held) => {
    if fund(bytes + held, nodes, depth) {
      Ok(())
    } else {
      Err(@publication_host.CapacityExceeded)
    }
  }
}

///|
fn commit_node_direct_effect_prepared(
  journal : @node_journal.Journal,
  original : @publication_host.ClientEffectCaptureOriginal,
  continuation_wire : String,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
  select : (@node_sqlite.SqliteRecordLoan, String) -> Result[
    (
      @publication_host.ClientDirectEffectLedgerPlan,
      @publication_host.ClientJournalPhysicalExactRow,
    ),
    @node_journal.HostError,
  ],
  assert_current : () -> Unit,
) -> Result[ClientNodeDirectEffectPrepared, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectRunJournalOriginalUnavailable",
  )
  guard @publication.private_evidence_record_bytes(capture.body.length())
    is Some(capture_extent) &&
    capture_extent <= storage.max_record_bytes else {
    return Err(invalid)
  }
  let max_plaintext = @publication.private_evidence_plaintext_limit(
    storage.max_record_bytes,
  )
  guard @scalar.utf8_length_within(continuation_wire, max_plaintext)
    is Some(bytes) &&
    @publication.private_evidence_record_bytes(bytes)
    is Some(continuation_extent) &&
    continuation_extent <= storage.max_record_bytes else {
    return Err(invalid)
  }
  let extent = continuation_extent.to_int64() + capture_extent.to_int64()
  let plaintext = capture.body.length().to_int64() + bytes.to_int64()
  guard (storage.fund)(4L * plaintext + 3L * extent + 512L) else {
    return Err(invalid)
  }
  let continuation = @utf8.encode(continuation_wire)
  let continuation_cid = "sha256:" + @sha.hex(continuation)
  let mut proposed = None
  let outcome = journal.commit_run_write(
    rows => {
      let (prepared, execution) = match
        select(rows.record_reader(), continuation_cid) {
        Ok(value) => value
        Err(cause) => {
          @node_journal.abort_write(cause)
          return None
        }
      }
      let { anchor_cid, write: plan, } = prepared
      let (capture_key, capture_reservation) = effect_checkpoint_capture_point(
        anchor_cid,
      )
      let continuation_key = effect_checkpoint_continuation_key(anchor_cid)
      let continuation_reservation = effect_checkpoint_continuation_reservation(
        anchor_cid,
      )
      guard reserve_node_checkpoint_evidence(
          rows,
          storage,
          (extent, 2L),
          max_reservations,
        )
        is Ok(_) &&
        stage_node_checkpoint_evidence(rows, storage.key, [
          (
            continuation_key, continuation_reservation, "continuation_record", anchor_cid,
            continuation, continuation_extent,
          ),
          (
            capture_key,
            capture_reservation,
            "effect_capture",
            anchor_cid,
            capture.body,
            capture_extent,
          ),
        ])
        is Some(holdings) &&
        stage_node_effect_capture_source_shares(
          rows, original, capture, storage,
        )
        is Some(shares) else {
        @node_journal.abort_write(invalid)
        return None
      }
      proposed = Some((prepared, execution))
      Some({
        ..plan,
        guards: FixedArray::from_array(
          Array::from_iter(plan.guards.iter()) +
          [execution] +
          Array::from_iter(capture.originals.iter()),
        ),
        mutations: FixedArray::from_array(
          Array::from_iter(plan.mutations.iter()) + holdings + shares,
        ),
      })
    },
    assert_current,
  )
  match (outcome, proposed) {
    (@publication_host.Committed(Some(_)), Some((ledger, execution))) =>
      Ok({ journal, execution, ledger, available: true, })
    (
      @publication_host.Conflict(cause)
      | @publication_host.DefinitelyNotCommitted(cause)
      | @publication_host.Unavailable(cause)
      | @publication_host.OutcomeUnknown(_, Some(cause)),
      _,
    ) => Err(cause)
    _ => Err(node_effect_journal_error("ClientEffectPrepareCommitUnknown"))
  }
}

///|
/// Grant physical dispatch only for the successor acknowledged by this live
/// owner. An ambiguous reply fences the owner even if a later read sees it.
#export_name("clientCommitNodeDirectEffectDispatch")
pub fn client_commit_node_direct_effect_dispatch(
  prepared : ClientNodeDirectEffectPrepared,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  fund : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> Result[ClientNodeEffectDispatchBatch, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectDispatchOriginalUnavailable",
  )
  guard prepared.available else { return Err(invalid) }
  assert_current()
  let planned = prepared.ledger.prepare_dispatch(claims, (bytes, nodes, depth) => {
    if fund(bytes, nodes, depth) {
      Ok(())
    } else {
      Err(@publication_host.CapacityExceeded)
    }
  })
  let (next, entries, actions) = match planned {
    Ok(@publication_host.AppendEffectDispatchBatch(next, entries, actions)) =>
      (next, entries, actions)
    Ok(@publication_host.RetainEffectDispatchBatch(actions)) =>
      return Ok(DispatchBatchRetained(actions))
    Err(_) => return Err(invalid)
  }
  let write = {
    ..next.write,
    guards: FixedArray::from_array(
      Array::from_iter(next.write.guards.iter()) + [prepared.execution],
    ),
  }
  // Only this owner can consume the acknowledged successor, even if a
  // synchronous callback tries to enter the same operation again.
  prepared.available = false
  let outcome = prepared.journal.commit_run_write(
    _ => Some(write),
    assert_current,
  )
  match outcome {
    @publication_host.Committed(Some(_)) => {
      prepared.ledger = next
      prepared.available = true
      Ok(DispatchBatchAcknowledged(entries, actions))
    }
    @publication_host.Conflict(cause)
    | @publication_host.DefinitelyNotCommitted(cause)
    | @publication_host.Unavailable(cause)
    | @publication_host.OutcomeUnknown(_, Some(cause)) => Err(cause)
    @publication_host.Committed(None)
    | @publication_host.OutcomeUnknown(_, None) =>
      Err(node_effect_journal_error("ClientEffectDispatchCommitUnknown"))
  }
}

///|
fn[Value] commit_direct_effect_record(
  prepared : ClientNodeDirectEffectPrepared,
  select : (@node_sqlite.SqliteRecordLoan) -> Result[
    (Value, @publication_host.ClientDirectEffectLedgerPlan?),
    @node_journal.HostError,
  ],
  assert_current : () -> Unit,
) -> Result[Value, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectDispatchOriginalUnavailable",
  )
  guard prepared.available else { return Err(invalid) }
  prepared.available = false
  let mut proposed = None
  let outcome = prepared.journal.commit_run_write(
    rows => {
      match select(rows.record_reader()) {
        Ok((value, plan)) => {
          proposed = Some((value, plan))
          plan.map(plan => {
            ..plan.write,
            guards: FixedArray::from_array(
              Array::from_iter(plan.write.guards.iter()) + [prepared.execution],
            ),
          })
        }
        Err(cause) => {
          @node_journal.abort_write(cause)
          None
        }
      }
    },
    assert_current,
  )
  match (outcome, proposed) {
    (@publication_host.Committed(_), Some((value, plan))) => {
      if plan is Some(next) {
        prepared.ledger = next
      }
      prepared.available = true
      Ok(value)
    }
    (
      @publication_host.Conflict(cause)
      | @publication_host.DefinitelyNotCommitted(cause)
      | @publication_host.Unavailable(cause)
      | @publication_host.OutcomeUnknown(_, Some(cause)),
      _,
    ) => Err(cause)
    _ => Err(node_effect_journal_error("ClientEffectResponseCommitUnknown"))
  }
}

///|
#export_name("clientRecordNodeDirectEffectResponse")
pub fn client_record_node_direct_effect_response(
  prepared : ClientNodeDirectEffectPrepared,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  access : ClientNodeEffectJournalAccess,
) -> Result[Unit, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectResponseOriginalUnavailable",
  )
  commit_direct_effect_record(
    prepared,
    reader => {
      let records = client_bind_node_publication_read(
        reader,
        access.fund_body,
        None,
      )
      prepared.ledger
      .prepare_response(
        dispatches,
        credential_use_cid,
        status_code,
        body,
        (table, key, bound) => records.point(table, key, bound),
        (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
      )
      .map(plan => ((), plan))
      .map_err(_ => invalid)
    },
    () => access.assert_current(),
  )
}

///|
fn client_record_node_direct_effect_unknown(
  prepared : ClientNodeDirectEffectPrepared,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  access : ClientNodeEffectJournalAccess,
) -> Result[Unit, @node_journal.HostError] {
  commit_direct_effect_record(
    prepared,
    _ => {
      let plan : Result[
        @publication_host.ClientDirectEffectLedgerPlan?,
        @publication_host.ClientEffectDispatchWriteIssue[Unit],
      ] = prepared.ledger.prepare_unknown(dispatches, (bytes, nodes, depth) => {
        access.fund_output(bytes, nodes, depth)
      })
      plan
      .map(next => ((), next))
      .map_err(_ => {
        node_effect_journal_error("ClientEffectUnknownOriginalUnavailable")
      })
    },
    () => access.assert_current(),
  )
}

///|
#export_name("clientRecordNodeDirectEffectOutcomes")
pub fn client_record_node_direct_effect_outcomes(
  prepared : ClientNodeDirectEffectPrepared,
  preview : @publication.EffectPreviewIdentity,
  outcomes : FixedArray[@publication_host.ClientEffectDispatchOutcome],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  access : ClientNodeEffectJournalAccess,
) -> Result[FixedArray[@effect.EffectLedgerEntry], @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectResponseOriginalUnavailable",
  )
  commit_direct_effect_record(
    prepared,
    reader => {
      let records = client_bind_node_publication_read(
        reader,
        access.fund_body,
        None,
      )
      prepared.ledger
      .prepare_outcomes(
        preview,
        outcomes,
        credential_use_cid,
        status_code,
        body,
        (table, key, bound) => records.point(table, key, bound),
        (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
      )
      .map_err(_ => invalid)
    },
    () => access.assert_current(),
  )
}

///|
#export_name("clientReadNodeDirectEffectReceipts")
pub fn client_read_node_direct_effect_receipts(
  prepared : ClientNodeDirectEffectPrepared,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
) -> Result[
  @publication_host.ClientDirectEffectReceipts,
  ClientNodeEffectResolutionIssue,
] {
  guard prepared.available else { return Err(Changed) }
  prepared.journal
  .read_snapshot(rows => {
    access.assert_current()
    let reader = rows.record_reader()
    let expected = prepared.execution
    guard reader.matches(
      expected.namespace_name,
      expected.row.key,
      Some({ revision: expected.row.revision, body: expected.row.body, }),
    ) else {
      return Err(Changed)
    }
    let records = client_bind_node_publication_read(
      reader,
      access.fund_body,
      None,
    )
    prepared.ledger
    .read_receipts(
      preview,
      members,
      (table, key, bound) => records.point(table, key, bound),
      (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
    )
    .map_err(issue => Dispatch(issue))
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
/// A cold point read authenticates both evidence roles and the Run's exact
/// companion chain. It does not issue or reconstruct a live execution owner.
#export_name("clientObserveNodeDirectEffect")
pub fn client_observe_node_direct_effect(
  journal : @node_journal.Journal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  storage : ClientNodeModelEvidenceStorage,
  admit_preview : (@publication.PublicationContract, Bytes, Bytes) -> @publication.EffectPreviewIdentity?,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  @publication_host.ClientObservedDirectEffectLedger?,
  ClientNodeEffectResolutionIssue,
] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let (original, run) = saved.run()
    let reader = rows.record_reader()
    guard reader.matches(
      "client_runs",
      original.key,
      Some({ revision: original.revision, body: original.body, }),
    ) else {
      return Err(Changed)
    }
    let records = client_bind_node_publication_read(
      reader,
      access.fund_body,
      None,
    )
    let witness = match
      records.point("client_effect_custody", original.key, 117416L) {
      Ok(Some(witness)) => witness
      Ok(None) => return Ok(None)
      Err(issue) => return Err(Read(issue))
    }
    guard @publication_host.client_direct_effect_witness_anchor(witness.body)
      is Some(anchor_cid) else {
      return Ok(None)
    }
    let (capture_key, capture_reservation) = effect_checkpoint_capture_point(
      anchor_cid,
    )
    guard @publication.private_evidence_aad("continuation_record", anchor_cid)
      is Some(continuation_aad) &&
      read_node_private_evidence_bytes(
        rows,
        effect_checkpoint_continuation_key(anchor_cid),
        effect_checkpoint_continuation_reservation(anchor_cid),
        continuation_aad,
        storage,
        storage.fund,
      )
      is Ok(Some(continuation)) &&
      @publication.private_evidence_aad("effect_capture", anchor_cid)
      is Some(capture_aad) &&
      read_node_private_evidence_bytes(
        rows,
        capture_key,
        capture_reservation,
        capture_aad,
        storage,
        storage.fund,
      )
      is Ok(Some(capture)) &&
      admit_preview(run.definition, capture, continuation) is Some(preview) else {
      return Err(Changed)
    }
    @publication_host.read_client_direct_effect_ledger(
      run,
      preview,
      "sha256:" + @sha.hex(continuation),
      (table, key, bound) => {
        if table == "client_effect_custody" && key == original.key {
          Ok(Some(witness))
        } else {
          records.point(table, key, bound)
        }
      },
      (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
    ).map_err(issue => Dispatch(issue))
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
#export_name("clientDirectEffectReceiptDisposition")
pub fn client_direct_effect_receipt_disposition(
  receipts : @publication_host.ClientDirectEffectReceipts,
) -> Int32 {
  @publication.effect_set_apply_receipt_disposition(receipts.outcomes)
}

///|
#export_name("clientNodeSavedRunMayObserveDirectEffect")
pub fn client_node_saved_run_may_observe_direct_effect(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> Bool {
  saved.claimed_effect_without_checkpoint()
}
