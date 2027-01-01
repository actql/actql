///|
// Only Row Work retains this wrapper. The existing Values access record and
// its SourceFree current/fence closure shapes remain unchanged. This is a
// closed original-purpose projection, never another routing or Account owner.
priv struct NativeLocalRelationOriginalAccess {
  base : NativeLocalValuesOriginalAccess
  source : NativeLocalWorkSourceOriginal
}

///|
fn NativeLocalRelationOriginalAccess::current(
  self : NativeLocalRelationOriginalAccess,
) -> Bool {
  self.base.current(source=self.source)
}

///|
fn NativeLocalRelationOriginalAccess::lookup(
  self : NativeLocalRelationOriginalAccess,
) -> Result[NativeClientRunLookup, NativeClientValuesWorkIssue] {
  self.base.lookup(source=self.source)
}

///|
fn NativeLocalRelationOriginalAccess::claim(
  self : NativeLocalRelationOriginalAccess,
  definition : @publication.PublicationContract,
  sources : @strategy_view.BoundSourceDecisions,
) -> Result[NativeClientWorkFirstStart, NativeClientValuesWorkIssue] {
  self.base.claim(
    FirstStartSourceInventory(self.base.request, definition, sources),
    source=self.source,
  )
}

///|
fn NativeLocalRelationOriginalAccess::require_execution_current(
  self : NativeLocalRelationOriginalAccess,
  start : NativeValuesWorkStart,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  self.base
  .require_execution_scope()
  .bind(_ => {
    self.base.require_work_current(
      start,
      source=self.source,
      observe_fresh_run=true,
    )
  })
}

///|
/// This is the acknowledgement of one original Source entry, kept beside its
/// capture. Later writes to the Run cannot replace this revision.
priv struct NativeBoundSourceStart {
  run_definition_cid : String
  ordinal : Int32
  address : @strategy_view.SourceOccurrenceAddress
  revision : Int64
}

///|
// Provider entry needs the acknowledgement of this occurrence on the same
// Run. A failed or ambiguous Write never gives the caller an entry token.
fn NativeLocalRelationOriginalAccess::enter_source_acquisition(
  self : Self,
  start : NativeValuesWorkStart,
  decisions : @strategy_view.BoundSourceDecisions,
  ordinal : Int32,
) -> Result[NativeBoundSourceStart, NativeClientValuesWorkIssue] {
  let journal = self.base.host.journal
  guard @host.client_request_identity_relation(
      start.request(),
      self.base.request,
    )
    is SameRequest else {
    return Err(Start(Journal(ForeignRun)))
  }
  self.base
  .in_original_read(
    (operations, current) => {
      if current() is Err(issue) {
        return Err(issue)
      }
      if start is FirstValuesStart(first) &&
        first.pending_source_handoff() is Some((claim, original)) {
        guard physical_equal(decisions, original.decisions) &&
          decisions.at(ordinal) is Some(decision) else {
          return Err(Start(Journal(ForeignRun)))
        }
        let address = decision.occurrence_address()
        let permit = match self.base.source_read_grant {
          ParkedSourceReadGrant(source) => Some(source.approval)
          _ => None
        }
        let result = journal.transaction_with_reads(
          () => {
            self.base.operation.receiver.capture.stage_source_read_handoff(
              self.base.host,
              operations,
              first,
              claim,
              original,
              FirstSourceEntry(address, permit),
              () => {
                current().map_err(issue => {
                  issue.journal_authorization_issue(AuthorizationDenied)
                })
              },
            )
          },
          reads=Some(operations.reads),
        )
        return result
          .map(revision => {
            first.acknowledge_source_handoff(claim, revision)
            {
              run_definition_cid: first.definition_cid,
              ordinal,
              address,
              revision,
            }
          })
          .map_err(issue => issue.values_authorization_issue())
      }
      journal
      .enter_bound_source_acquisition(
        start,
        decisions,
        ordinal,
        self.base.source_read_grant,
        operations,
        () => {
          current().map_err(issue => {
            issue.journal_authorization_issue(AuthorizationDenied)
          })
        },
      )
      .map_err(issue => issue.values_authorization_issue())
    },
    source=self.source,
  )
  .map(entry => {
    start.acknowledge_bound_source_write(entry.revision)
    entry
  })
}

///|
// A refused or uncertain write never advances the live owner's stamps.
fn NativeValuesWorkStart::acknowledge_bound_source_write(
  self : Self,
  revision : Int64,
) -> Unit {
  match self {
    FirstValuesStart(start) => {
      match start.origin {
        ModelEffectContinuation(owner) => owner.ledger_revision = Some(revision)
        TargetReadContinuation(claim) if claim.ledger_revision is Some(_) =>
          claim.ledger_revision = Some(revision)
        _ => ()
      }
      start.observed_revision = revision
    }
    ResumedModelValuesStart({ owner: SettledOwner(settled), .. }) if settled.continuation
      is ResumeFileModel(current) &&
      revision == current + 1L =>
      settled.continuation = ResumeFileModel(revision)
    _ => ()
  }
}

///|
fn NativeClientRunJournal::enter_bound_source_acquisition(
  journal : Self,
  start : NativeValuesWorkStart,
  decisions : @strategy_view.BoundSourceDecisions,
  ordinal : Int32,
  grant : NativeLocalSourceReadGrant,
  operations : NativeClientJournalOperationAccess,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[NativeBoundSourceStart, NativeClientRunJournalIssue] {
  guard decisions.at(ordinal) is Some(decision) else { return Err(ForeignRun) }
  let address = decision.occurrence_address()
  let transition : @host.ClientRunSourceTransition = match grant {
    ParkedSourceReadGrant(source) =>
      EnterApprovedAcquisition(address, source.approval)
    _ => EnterAcquisition(address)
  }
  journal.transaction_with_reads(
    () => {
      journal
      .stage_bound_source_progress(
        start,
        decisions,
        transition,
        operations,
        _ => Ok(()),
        current,
      )
      .map(saved => {
        run_definition_cid: @publication.publication_contract_identity(
          saved.definition,
        ),
        ordinal,
        address,
        revision: saved.revision,
      })
    },
    reads=Some(operations.reads),
  )
}

///|
// The caller owns an active original Journal Write. Validate the transition
// before staging its evidence, then save the successor in that same Write.
// Its revision is an entry or receipt acknowledgement only after COMMIT.
fn NativeClientRunJournal::stage_bound_source_progress(
  journal : Self,
  start : NativeValuesWorkStart,
  decisions : @strategy_view.BoundSourceDecisions,
  transition : @host.ClientRunSourceTransition,
  operations : NativeClientJournalOperationAccess,
  stage_original : (@publication.PublicationContract) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ],
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  journal
  .bound_source_write_original(start, operations)
  .bind(original => {
    journal
    .prepare_bound_source_run_update(
      original, decisions, transition, operations,
    )
    .bind(successor => {
      stage_original(original.definition).bind(_ => {
        journal
        .save_observed_run(successor, original, operations)
        .bind(saved => {
          guard saved.revision == original.revision + 1L else {
            return Err(CustodyLost)
          }
          current().bind(_ => {
            if start.owns_source_write(original) {
              Ok(saved)
            } else {
              Err(ForeignRun)
            }
          })
        })
      })
    })
  })
}

///|
/// A body from the original physical response and its acknowledged entry.
/// The ordinal refers to the checked acquisition inventory, not a Task or
/// the position of this capture among the receipts that happen to be saved.
priv struct NativeBoundSourceReceipt {
  entry : NativeBoundSourceStart
  capture : @publication_store.NativeModelWaitingSourceCapture?
}

///|
// A receipt cannot outlive an uncommitted body or acknowledge a different
// attempt. The caller's original Write owns both mutations and its ACK.
fn NativeClientRunJournal::stage_bound_source_receipt(
  journal : Self,
  start : NativeValuesWorkStart,
  decisions : @strategy_view.BoundSourceDecisions,
  receipt : NativeBoundSourceReceipt,
  store : @publication_store.Store,
  write : @sqlite.NativeStoreWrite,
  crypto : @crypto.Library,
  key : Bytes?,
  operations : NativeClientJournalOperationAccess,
  fund : (Int64) -> Bool,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Int64, NativeClientRunJournalIssue] {
  guard decisions.at(receipt.entry.ordinal) is Some(decision) &&
    decision.occurrence_address() == receipt.entry.address else {
    return Err(ForeignRun)
  }
  journal
  .stage_bound_source_progress(
    start,
    decisions,
    @host.SaveAcquisitionReceipt(
      decision.occurrence_address(),
      receipt.entry.revision,
      receipt.capture.map(body => body.cid),
    ),
    operations,
    definition => {
      guard @publication.publication_contract_identity(definition) ==
        receipt.entry.run_definition_cid else {
        return Err(ForeignRun)
      }
      let saved = match (receipt.capture, key) {
        (None, None) =>
          store.require_empty_run_source_slot_in_journal_write(
            write,
            definition,
            receipt.entry.ordinal,
          )
        (Some(body), Some(key)) =>
          store
          .stage_captured_model_source_in_journal_write(
            write,
            definition,
            receipt.entry.ordinal,
            body,
            crypto,
            key,
            fund,
          )
          .map(_ => ())
        _ => return Err(CustodyLost)
      }
      saved.map_err(issue => PublicationObservation(issue))
    },
    current,
  )
  .map(saved => saved.revision)
}

///|
fn[T] NativeLocalStoreOperation::with_original_source_receipt_read(
  self : Self,
  save : (NativeLocalJournalCapture) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeClientSourceWorkIssue] {
  let refuse = (issue : NativeLocalStoreOperationIssue) => {
    NativeClientSourceWorkIssue::OriginalOperation(
      NativeClientValuesWorkIssue::OriginalOperation(None, issue),
    )
  }
  let saved = (result : Result[T, NativeLocalAdoptionIssue]) => {
    result.map_err(issue => {
      match issue {
        Journal(original) => NativeClientSourceWorkIssue::Journal(original)
        _ => refuse(StoreOperationCapture(issue))
      }
    })
  }
  let receiver = self.receiver
  if receiver.borrowed_read {
    return self
      .with_original_work_read(save, _ => Ok(()), () => ())
      .map_err(refuse)
      .bind(pair => {
        saved(pair.0).bind(value => pair.1.map(_ => value).map_err(refuse))
      })
  }
  // Direct and keyed Effect work may already have returned to this Read after
  // the transport ACK. Keep the same receiver without borrowing it again.
  guard receiver.domain is StoreBusinessDomain(_) &&
    self.bridge is Some(bridge) &&
    receiver.ready &&
    receiver.primary is None &&
    receiver.capture.read_operation.is_entered() else {
    return Err(refuse(StoreOperationUnavailable))
  }
  receiver
  .originals(receiver.library, false)
  .map_err(refuse)
  .bind(pair => {
    guard receiver.holds_original_work_read(pair.1) else {
      return Err(refuse(StoreOperationUnavailable))
    }
    match bridge.pending_scope() {
      Ok(false) => ()
      Ok(true) => return Err(refuse(StoreOperationUnavailable))
      Err(issue) => return Err(refuse(StoreOperationSqlite(issue)))
    }
    saved(
      receiver.capture
      .check_current_in_original_read()
      .bind(_ => save(receiver.capture)),
    )
  })
}

///|
// Borrow the actual Store Write from this Work's original Read. The body was
// produced while the same Source Read still held the completed input.
fn NativeLocalRelationOriginalAccess::save_source_receipt(
  self : Self,
  start : NativeValuesWorkStart,
  decisions : @strategy_view.BoundSourceDecisions,
  receipt : NativeBoundSourceReceipt,
  store : @publication_store.Store,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  self.base.operation.with_original_source_receipt_read(capture => {
    capture.with_borrowed_journal_in_original_read(
      () => Err(Journal(ForeignRun)),
      (host, material, operations, write) => {
        guard physical_equal(self.base.host, host) &&
          physical_equal(start.journal(), host.journal) &&
          @host.client_request_identity_relation(
            start.request(),
            self.base.request,
          )
          is SameRequest else {
          return Err(Journal(ForeignRun))
        }
        let current = fn() -> Result[Unit, NativeClientRunJournalIssue] {
          if self.base.work_authorization_in_original_read(
              self.source,
              capture,
              host,
              material,
            )
            is Ok(_) {
            Ok(())
          } else {
            Err(AuthorizationDenied)
          }
        }
        current()
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        .bind(_ => {
          let key = if receipt.capture is Some(_) {
            capture
            .read_saved_model_evidence_key(host, operations.reads)
            .map(value => Some(value))
          } else {
            Ok(None)
          }
          key
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          .bind(key => {
            host.journal
            .transaction_with_reads(
              () => {
                host.journal.stage_bound_source_receipt(
                  start,
                  decisions,
                  receipt,
                  store,
                  write.rows,
                  capture.crypto,
                  key,
                  operations,
                  bytes => capture.fund_model_captured_input_store(bytes),
                  current,
                )
              },
              reads=Some(operations.reads),
            )
            .map(revision => start.acknowledge_bound_source_write(revision))
            .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          })
        })
      },
    )
  })
}

///|
fn NativeClientRunJournal::bound_source_write_original(
  journal : Self,
  start : NativeValuesWorkStart,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  guard physical_equal(start.journal(), journal) && journal.transaction_active else {
    return Err(ForeignRun)
  }
  journal.invalidate_cached_run_relationship()
  journal
  .retained(
    start.request(),
    reads=Some(operations.reads),
    observe_fresh_run=true,
  )
  .bind(selected => {
    guard selected is Some(original) && start.owns_source_write(original) else {
      return Err(ForeignRun)
    }
    Ok(original)
  })
}

///|
/// An active signed continuation can acquire a new Source when its checked
/// Task is ready. An observation-only recovery never gains dispatch rights.
fn NativeValuesWorkStart::owns_source_write(
  self : Self,
  original : NativeClientRunRecord,
) -> Bool {
  match self {
    FirstValuesStart(start) => {
      let may_enter = match start.origin {
        FirstPhysicalStart(_, _) | ModelEffectContinuation(_) => true
        TargetReadContinuation(claim) =>
          claim.entered || claim.source_handoff is SourceHandoffRecorded
        ObservedModelTerminal => false
      }
      may_enter &&
      original.revision == start.observed_revision &&
      start.matches_original_claim(original)
    }
    ResumedModelValuesStart(start) =>
      start.owner.permits_source_entry() &&
      original.publication_binding == Some(start.binding) &&
      !original.cancellation_requested() &&
      start.owner.owns_recorded_model_response(original, (start.clock)())
    ResumedTargetReadValuesStart(_) => false
  }
}

///|
fn NativeClientRunJournal::prepare_bound_source_run_update(
  journal : Self,
  original : NativeClientRunRecord,
  decisions : @strategy_view.BoundSourceDecisions,
  transition : @host.ClientRunSourceTransition,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let fund = submitted_encode_construction(journal.database, operations)
  original
  .journal_encoding(None)
  .advance_source_progress(
    original.revision,
    decisions,
    transition,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    (bytes, nodes, depth) => {
      match fund {
        None => true
        Some(reserve) => reserve(bytes, nodes, depth) is Ok(_)
      }
    },
  )
  .map_err(issue => {
    match issue {
      CapacityExceeded => NativeClientRunJournalIssue::CapacityExceeded
      _ => NativeClientRunJournalIssue::CustodyLost
    }
  })
  .map(progress => { ..original, source_progress: Some(progress), })
}

///|
// One original Read validates the Run and Account for a synchronous response
// census. Each retained child still checks its own RowRun and transport, with
// no new Journal read while this exact flight is borrowed.
fn NativeLocalRelationOriginalAccess::keyed_response_read_scope(
  self : Self,
  journal : NativeLocalJournalCapture,
  start : NativeValuesWorkStart,
  owner_current~ : () -> Bool = () => true,
  outside_read~ : () -> Bool = () => true,
) -> (() -> Bool, (() -> Unit) -> Bool) {
  let borrowed : Ref[NativeLocalJournalOriginalResources?] = Ref(None)
  let borrowed_current = (original : NativeLocalJournalOriginalResources) => {
    owner_current() &&
    journal.original_resources is Some(active) &&
    physical_equal(active, original) &&
    self.base.operation.bridge is Some(bridge) &&
    self.base.matches_original_read_flight(original, bridge) &&
    journal.check_original_read_lifetime() is Ok(_)
  }
  let current = () => {
    if borrowed.val is Some(original) {
      return borrowed_current(original)
    }
    owner_current() &&
    outside_read() &&
    self.base.require_work_current(
      start,
      source=self.source,
      observe_fresh_run=true,
    )
    is Ok(_)
  }
  let with_read = (observe : () -> Unit) => {
    guard borrowed.val is None && owner_current() && outside_read() else {
      return false
    }
    let use_read = () => {
      guard journal.original_resources is Some(original) &&
        borrowed_current(original) else {
        return false
      }
      borrowed.val = Some(original)
      defer {
        borrowed.val = None
      }
      observe()
      borrowed_current(original)
    }
    let result = match start {
      FirstValuesStart(original) =>
        self.base.with_start_current(
          original,
          use_read,
          source=self.source,
          observe_fresh_run=true,
        )
      ResumedModelValuesStart(original) =>
        self.base.with_resumed_values_current(
          original,
          source=self.source,
          use_read,
        )
      ResumedTargetReadValuesStart(_) => Err(Configuration)
    }
    result is Ok(true) && owner_current() && outside_read()
  }
  (current, with_read)
}

///|
/// A waiting continuation signs only the CIDs from these committed Run rows.
/// Physical Store access uses the checked occurrence's original ordinal.
priv struct NativeRunSourceReference {
  address : @strategy_view.SourceOccurrenceAddress
  cid : String
}

///|
fn native_source_progress_issue(
  issue : @host.ClientRunSourceProgressIssue,
) -> NativeClientRunJournalIssue {
  match issue {
    CapacityExceeded => CapacityExceeded
    _ => CustodyLost
  }
}
