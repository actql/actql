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
/// Reserve the existing physical capture for an immediately allowed Run.
/// The reservation alone grants no dispatch authority.
#export_name("clientReserveNodeDirectEffectCapture")
pub fn client_reserve_node_direct_effect_capture(
  journal : @node_journal.Journal,
  claimed : ClientNodeValuesPhysicalClaim,
  preview : @publication.EffectPreviewIdentity,
  continuation_wire : String,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
  locator : ClientNodeEffectCaptureLocator,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> Result[ClientNodeDirectEffectPendingCapture, @node_journal.HostError] {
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
  reserve_node_direct_effect_prepared(
    journal,
    original,
    continuation_wire,
    capture,
    storage,
    locator,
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
#export_name("clientReserveNodeDirectResumedEffectCapture")
pub fn client_reserve_node_direct_resumed_effect_capture(
  journal : @node_journal.Journal,
  resumed : ClientNodeTargetCheckpointReplacement,
  preview : @publication.EffectPreviewIdentity,
  continuation_wire : String,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
  locator : ClientNodeEffectCaptureLocator,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[ClientNodeDirectEffectPendingCapture, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectRunJournalOriginalUnavailable",
  )
  reserve_node_direct_effect_prepared(
    journal,
    resumed.capture,
    continuation_wire,
    capture,
    storage,
    locator,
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
          guard read_node_closed_read_checkpoint(
              loan,
              target,
              @publication_host.ExactResumeBinding(input.resume_binding),
              access,
              selected=points,
            )
            is Ok(Some((closed, kind))) &&
            kind == opened.kind &&
            (
              kind != "source" ||
              closed.checkpoint.source_read_entered_generation ==
              Some(input.claim.generation)
            ) &&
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
type DirectEffectSelection = (@node_sqlite.SqliteRecordLoan, String) -> Result[
  (
    @publication_host.ClientDirectEffectLedgerPlan,
    @publication_host.ClientJournalPhysicalExactRow,
  ),
  @node_journal.HostError,
]

///|
pub struct ClientNodeDirectEffectPendingCapture {
  priv journal : @node_journal.Journal
  priv original : @publication_host.ClientEffectCaptureOriginal
  priv capture : ClientNodeEffectCheckpointCapture
  priv continuation : Bytes
  priv continuation_cid : String
  priv continuation_extent : Int32
  priv reservation : ClientNodeEffectCaptureReservation
  priv select : DirectEffectSelection
  priv assert_current : () -> Unit
}

///|
fn direct_effect_capture_point(
  prepared : @publication_host.ClientDirectEffectLedgerPlan,
) -> @publication_host.ClientJournalPhysicalKey? {
  @publication.run_definition_run_id(prepared.publication_definition())
  .to_option()
  .map(run_id => effect_checkpoint_capture_point(run_id, prepared.anchor_cid))
}

///|
fn reserve_node_direct_effect_prepared(
  journal : @node_journal.Journal,
  original : @publication_host.ClientEffectCaptureOriginal,
  continuation_wire : String,
  capture : ClientNodeEffectCheckpointCapture,
  storage : ClientNodeModelEvidenceStorage,
  locator : ClientNodeEffectCaptureLocator,
  select : DirectEffectSelection,
  assert_current : () -> Unit,
) -> Result[ClientNodeDirectEffectPendingCapture, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectRunJournalOriginalUnavailable",
  )
  let max_plaintext = @publication.private_evidence_plaintext_limit(
    storage.max_record_bytes,
  )
  guard @scalar.utf8_length_within(continuation_wire, max_plaintext)
    is Some(bytes) &&
    @publication.private_evidence_record_bytes(bytes)
    is Some(continuation_extent) &&
    (storage.fund)(
      4L * bytes.to_int64() + 3L * continuation_extent.to_int64() + 512L,
    ) else {
    return Err(invalid)
  }
  let continuation = @utf8.encode(continuation_wire)
  let continuation_cid = "sha256:" + @sha.hex(continuation)
  assert_current()
  journal
  .read_snapshot(rows => select(rows.record_reader(), continuation_cid))
  .bind(result => result)
  .bind(selected => {
    let (prepared, execution) = selected
    guard direct_effect_capture_point(prepared) is Some(key) else {
      return Err(invalid)
    }
    let guards = FixedArray::from_array(
      Array::from_iter(prepared.write.guards.iter()) +
      [execution] +
      Array::from_iter(capture.originals.iter()),
    )
    let reservation = reserve_node_effect_capture_record(
      journal, key, locator, guards, assert_current,
    )
    Ok({
      journal,
      original,
      capture,
      continuation,
      continuation_cid,
      continuation_extent,
      reservation,
      select,
      assert_current,
    })
  })
}

///|
/// Confirm the exact physical capture and record Prepared in the same Write
/// as any preceding approval's archival. An ambiguous commit lends no sender.
#export_name("clientCommitNodeDirectEffectPrepared")
pub fn client_commit_node_direct_effect_prepared(
  waiting : ClientNodeDirectEffectPendingCapture,
  confirmed : ClientNodeEffectCaptureLocator,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
) -> Result[ClientNodeDirectEffectPrepared, @node_journal.HostError] {
  let {
    journal,
    original,
    capture,
    continuation,
    continuation_cid,
    continuation_extent,
    reservation,
    select,
    assert_current,
  } = waiting
  let invalid = node_effect_journal_error(
    "ClientEffectRunJournalOriginalUnavailable",
  )
  guard confirmed.encode() == Some(reservation.exact.row.body) else {
    return Err(invalid)
  }
  let mut proposed = None
  let outcome = journal.commit_run_write(
    rows => {
      // The staging I/O can outlive a preceding approval. Check the same
      // owner and clock at this Write before changing either Run or ledger.
      let (prepared, execution) = match
        select(rows.record_reader(), continuation_cid) {
        Ok(value) => value
        Err(cause) => {
          @node_journal.abort_write(cause)
          return None
        }
      }
      let { anchor_cid, write: plan, } = prepared
      let continuation_key = effect_checkpoint_continuation_key(anchor_cid)
      let continuation_reservation = effect_checkpoint_continuation_reservation(
        anchor_cid,
      )
      guard direct_effect_capture_point(prepared) is Some(key) &&
        key.key == reservation.exact.row.key &&
        reserve_node_checkpoint_evidence(
          rows,
          storage,
          (continuation_extent.to_int64(), 1L),
          max_reservations,
        )
        is Ok(_) &&
        stage_node_checkpoint_evidence(rows, storage.key, [
          (
            continuation_key, continuation_reservation, "continuation_record", anchor_cid,
            continuation, continuation_extent,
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
          [execution, reservation.exact] +
          Array::from_iter(capture.originals.iter()),
        ),
        mutations: FixedArray::from_array(
          Array::from_iter(plan.mutations.iter()) +
          holdings +
          shares +
          [reservation.confirmation()],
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
  access : ClientNodeEffectJournalAccess,
) -> Result[Value, @node_journal.HostError] {
  let invalid = node_effect_journal_error(
    "ClientEffectDispatchOriginalUnavailable",
  )
  guard prepared.available else { return Err(invalid) }
  prepared.available = false
  let mut proposed = None
  let assert_current = () => access.assert_current()
  fn require_execution(
    write : @publication_host.ClientJournalPhysicalWritePlan,
  ) -> @publication_host.ClientJournalPhysicalWritePlan {
    {
      ..write,
      guards: FixedArray::from_array(
        Array::from_iter(write.guards.iter()) + [prepared.execution],
      ),
    }
  }
  let outcome = prepared.journal.commit_run_write(
    rows => {
      match select(rows.record_reader()) {
        Ok((value, plan)) => {
          proposed = Some((value, plan))
          plan.map(plan => require_execution(plan.write))
        }
        Err(cause) => {
          @node_journal.abort_write(cause)
          None
        }
      }
    },
    assert_current,
  )
  let outcome = match (outcome, proposed) {
    (@publication_host.Conflict(cause), Some((_, Some(next)))) =>
      prepared.journal.commit_run_write(
        rows => {
          let records = client_bind_node_publication_read(
            rows.record_reader(),
            access.fund_body,
            None,
          )
          let read = (table, key) => {
            guard node_values_cancellation_record_bound(table) is Some(extent) else {
              return Err(cause)
            }
            records.point(table, key, extent).map_err(_ => cause)
          }
          let fund_submission = access
            .submission_decoder()
            .unwrap_or(_ => Err(@publication_host.CustodyLost))
          match
            prepared.ledger.prepare_cancelled_record_retry(
              next,
              read,
              stage => {
                client_fund_node_run_journal_decode(stage, access.fund_run)
              },
              fund_submission,
              (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
              cause,
            ) {
            Ok(write) => Some(require_execution(write))
            Err(issue) => {
              @node_journal.abort_write(issue)
              None
            }
          }
        },
        assert_current,
      )
    _ => outcome
  }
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
    access,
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
    access,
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
  let commit = (fund_original : (() -> Bool) -> Bool) => {
    commit_node_direct_effect_outcomes(
      prepared, preview, outcomes, credential_use_cid, status_code, body, access,
      fund_original,
    )
  }
  match access.with_dispatch_original {
    None => commit(reserve => reserve())
    Some(with_original) => {
      let mut result = None
      with_original(fund => result = Some(commit(fund)))
      result.unwrap_or(
        Err(node_effect_journal_error("ClientEffectOutcomeOriginalUnavailable")),
      )
    }
  }
}

///|
fn commit_node_direct_effect_outcomes(
  prepared : ClientNodeDirectEffectPrepared,
  preview : @publication.EffectPreviewIdentity,
  outcomes : FixedArray[@publication_host.ClientEffectDispatchOutcome],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  access : ClientNodeEffectJournalAccess,
  fund_original : (() -> Bool) -> Bool,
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
        before_receipt_encode=(bytes, nodes, depth) => {
          if fund_original(() => (access.fund_nested)(bytes, nodes, depth)) {
            Ok(())
          } else {
            Err(@publication_host.CapacityExceeded)
          }
        },
      )
      .map_err(_ => invalid)
    },
    access,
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
pub struct ClientNodeDirectEffectCaptureObservation {
  locator : ClientNodeEffectCaptureLocator
  definition : @publication.PublicationContract
  request : @publication_host.ClientRequestIdentity
  priv saved : @publication_host.ClientLocalSavedRunOriginal
  priv witness : @publication_host.ClientJournalPhysicalRow
  priv capture : @publication_host.ClientJournalPhysicalExactRow
  priv anchor_cid : String
}

///|
/// Select only the existing direct locator for the authenticated Run.
#export_name("clientSelectNodeDirectEffectCapture")
pub fn client_select_node_direct_effect_capture(
  journal : @node_journal.Journal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  ClientNodeDirectEffectCaptureObservation?,
  ClientNodeEffectResolutionIssue,
] {
  guard saved.claimed_effect_without_checkpoint() else { return Ok(None) }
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
    guard @publication.run_definition_run_id(run.definition) is Ok(run_id) else {
      return Err(Changed)
    }
    let key = effect_checkpoint_capture_point(run_id, anchor_cid)
    guard read_confirmed_node_effect_capture_locator(records, key)
      is Some((row, locator)) else {
      return Err(Changed)
    }
    Ok(
      Some({
        locator,
        definition: run.definition,
        request: run.request,
        saved,
        witness,
        capture: { namespace_name: key.namespace_name, row, },
        anchor_cid,
      }),
    )
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
/// After the physical read, compare its original locator and Run in the
/// same Journal Read that authenticates continuation and ledger. This read
/// cannot reconstruct the executing owner or grant another dispatch.
#export_name("clientOpenNodeRecordedDirectEffect")
pub fn client_open_node_recorded_direct_effect(
  journal : @node_journal.Journal,
  selected : ClientNodeDirectEffectCaptureObservation,
  storage : ClientNodeModelEvidenceStorage,
  preview : @publication.EffectPreviewIdentity,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
) -> Result[ClientNodeRecordedEffectOriginal?, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let (original, _) = selected.saved.run()
    let reader = rows.record_reader()
    let { capture, witness, anchor_cid, .. } = selected
    guard reader.matches(
        "client_runs",
        original.key,
        Some({ revision: original.revision, body: original.body, }),
      ) &&
      reader.matches(
        capture.namespace_name,
        capture.row.key,
        Some({ revision: capture.row.revision, body: capture.row.body, }),
      ) &&
      reader.matches(
        "client_effect_custody",
        witness.key,
        Some({ revision: witness.revision, body: witness.body, }),
      ) else {
      return Err(Changed)
    }
    let records = client_bind_node_publication_read(
      reader,
      access.fund_body,
      None,
    )
    guard @publication.private_evidence_aad("continuation_record", anchor_cid)
      is Some(aad) &&
      read_node_private_evidence_bytes(
        rows,
        effect_checkpoint_continuation_key(anchor_cid),
        effect_checkpoint_continuation_reservation(anchor_cid),
        aad,
        storage,
        storage.fund,
      )
      is Ok(Some(continuation)) else {
      return Err(Changed)
    }
    selected.saved
    .open_recorded_direct_effect(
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
    )
    .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
    .bind(ledger => {
      guard ledger is Some(ledger) else { return Ok(None) }
      let continuation = @utf8.decode(continuation) catch {
        _ => return Err(Changed)
      }
      guard node_effect_capture_provider_version(continuation)
        is Some(
          "actql-installed-row-effect-continuation/0.1"
          | "actql-installed-row-effect-routing/0.1",
        ) else {
        return Ok(None)
      }
      ledger
      .read_resume_submission(
        target => {
          records
          .point(
            target.key.namespace_name,
            target.key.key,
            target.max_body_bytes,
          )
          .map_err(issue => Read(issue))
        },
        (bytes, nodes, depth) => {
          access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
        },
        peak => access.fund_saved_task(peak),
        phase => {
          client_fund_node_submitted_journal_decode(phase, fund_submission)
        },
        Changed,
        peak => access.fund_saved_task(peak),
      )
      .map(submission => {
        Some({
          owner: RecordedDirectEffect(ledger, capture),
          run: original,
          preview_cid: ledger.preview_cid,
          original: submission,
          continuation,
          capture: selected.locator,
          ledger: ledger.entries,
          final_outcome: None,
          table_catalog: false,
        })
      })
    })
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
