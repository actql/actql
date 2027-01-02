///|
priv enum NativeDirectEffectPreparationIssue {
  DirectLedgerReservationRefused
  DirectCaptureRecordCapacityExceeded
  DirectPreparationOriginal(NativeLocalAdoptionIssue)
  DirectPreparationInput(NativeLocalSavedEffectAnswerIssue)
}

///|
/// The acknowledged Model claim supplies custody of the predecessor only.
/// The direct ledger revision is recorded after the Effect Write commits.
priv struct NativeLocalModelEffectClaim {
  claim : NativeClaimedModelResume
  saved : @host.ClientModelResumePreparationOriginal
  clock : () -> String
  mut producer_stop : NativeDirectModelProducerStop?
  mut ledger_revision : Int64?
}

///|
priv struct NativeDirectModelProducerStop {
  submission_revision : Int64
  observation : (Int64, String?)
}

///|
fn NativeDirectModelProducerStop::matches(
  self : Self,
  submission_revision : Int64,
  observation : (Int64, String?)?,
) -> Bool {
  submission_revision == self.submission_revision &&
  observation == Some(self.observation)
}

///|
fn NativeLocalModelEffectClaim::require_current(
  self : Self,
) -> Result[Int64, NativeClientRunJournalIssue] {
  let at = (self.clock)()
  guard self.ledger_revision is None &&
    @values.timestamp_epoch_milliseconds(at) is Some(now) else {
    return Err(CustodyLost)
  }
  if self.claim.effect_replacement_expired(at, now) {
    Err(Checkpoint(Expired))
  } else {
    Ok(now)
  }
}

///|
fn direct_effect_ledger_construction_working(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64, Int64)? {
  if bytes == 0 {
    // The measured Run row first traverses borrowed fields. Its writer
    // controls need backing, but this pass produces no retained body.
    journal_row_construction_working(0, nodes, depth).map(working => {
      (0L, working.1, working.2)
    })
  } else {
    native_metadata_string_writer_working(bytes, bytes.to_int64(), nodes, depth)
  }
}

///|
fn NativeLocalJournalCapture::select_model_direct_effect_in_write(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  binding : String,
  first : NativeClientWorkFirstStart,
  owner : NativeLocalModelEffectClaim,
  store : @publication_store.Store,
  materials : @host.ClientEffectRunMaterials,
) -> Result[
  (
    @host.ClientJournalPhysicalRow,
    @host.ClientDirectEffectPredecessor,
    @host.ClientEffectCaptureOriginal,
  ),
  NativeClientRunJournalIssue,
] {
  let (authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  guard owner.claim.original.request == first.request &&
    owner.claim.selected.run_definition_cid() == first.definition_cid &&
    @host.select_client_local_node_values_publication_binding(
      owner.saved.definition,
      namespace_id,
      authority,
      device,
      inode,
    )
    is Some(publication) else {
    return Err(ForeignRun)
  }
  let reads = queries.access()
  let (submitted, run) = match
    host.journal.saved_run_state_locked(
      owner.claim.selected.reference(),
      first.request,
      reads=Some(reads),
    ) {
    Ok(selected) => selected
    Err(issue) => return Err(issue)
  }
  guard run.revision == first.observed_revision else {
    return Err(Checkpoint(StaleRevision))
  }
  if submitted.run_state_original is Some(_) {
    guard submitted.run_state_observation is Some(observation) else {
      return Err(CustodyLost)
    }
    // Check the live Model producer before Prepared archives its locator.
    // Only the exact saved Submission observation may be superseded on stop.
    match
      owner.claim.require_waiting_model_producer_stop(
        submitted,
        run,
        (owner.clock)(),
        reads,
      ) {
      Ok(_) =>
        owner.producer_stop = Some({
          submission_revision: submitted.revision,
          observation,
        })
      Err(issue) => return Err(issue)
    }
  } else {
    owner.producer_stop = None
  }
  self
  .read_model_effect_predecessor_in_write(
    host,
    queries,
    namespace_id,
    binding,
    owner.claim,
  )
  .bind(pair => {
    let (locator, original) = pair
    owner
    .require_current()
    .bind(now => {
      guard owner.claim.select_effect_capture_in_original_write(
          host,
          original,
          owner.saved,
          materials,
          publication,
          now,
        )
        is Some(capture) else {
        return Err(CustodyLost)
      }
      original
      .direct_effect_predecessor(owner.claim.lease, now)
      .map_err(_ => {
        NativeClientRunJournalIssue::Checkpoint(NeedsOriginalContinuation)
      })
      .map(predecessor => (locator, predecessor, capture))
    })
  })
}

///|
/// Stage the first ledger and its private continuation in the same acquired
/// Journal Write. The caller must still return its Read and acquire the
/// original row's separate dispatch ACK before issuing a physical request.
fn NativeLocalJournalCapture::stage_direct_effect_prepared_in_original_read(
  self : Self,
  first : NativeClientWorkFirstStart,
  store : @publication_store.Store,
  original : NativeLocalEffectReviewMaterials,
  computation : @publication.RetainedEffectfulComputation,
  holdings : NativeEffectCaptureHoldings,
  claims : FixedArray[@host.ClientEffectDispatchClaim],
  file_account : String?,
  limits : @checkpoint.WireLimits,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  @host.ClientDirectEffectLedgerPlan,
  NativeDirectEffectPreparationIssue,
] {
  let definition = original.materials.run_definition
  guard !(first.origin is ObservedModelTerminal) &&
    original.materials.request == Some(first.request) &&
    first.definition_cid ==
    @publication.publication_contract_identity(definition) &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) &&
    original.snapshots.length() == original.orderings.length() &&
    original.snapshots.length() == original.codec_cids.length() &&
    !claims.is_empty() else {
    return Err(DirectPreparationOriginal(Journal(ForeignRun)))
  }
  let binding = match run_observation_store_binding(store, namespace_id) {
    Ok(value) => value
    Err(issue) => return Err(DirectPreparationOriginal(Journal(issue)))
  }
  let continuation_wire = match
    self.prepare_direct_effect_continuation_wire(
      original,
      first.request,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(DirectPreparationOriginal(issue))
  }
  let capture = match
    computation.bind_capture_holding(original.store_authority) {
    Ok(value) => value
    Err(_) => return Err(DirectPreparationOriginal(CustodyLost))
  }
  guard self.original_resources is Some(resources) else {
    return Err(DirectPreparationOriginal(OriginalResourceScopePending))
  }
  let retained = resources.metadata_retained()
  let capture_wire = @publication.publication_contract_json(
    original.captured_contract(),
  )
  let count = original.snapshots.length()
  let continuation = match
    store.prepare_direct_effect_continuation(continuation_wire, layout => {
      match
        self.prepare_private_store_layouts_construction(
          count + 3,
          index => {
            match index {
              0 => Some(layout)
              1 => effect_capture_store_layout(store, capture_wire)
              2 =>
                store.private_evidence_custody_construction(
                  original.review_wire,
                )
              _ =>
                store.effect_result_payload_construction(
                  original.snapshots[index - 3],
                )
            }
          },
          additional_retained=retained,
        ) {
        Ok(_) => Ok(())
        Err(Store(issue)) => Err(issue)
        Err(_) => Err(InvalidConfiguration)
      }
    }) {
    Ok(value) => value
    Err(Database(CapacityExceeded)) =>
      return Err(DirectCaptureRecordCapacityExceeded)
    Err(issue) =>
      return Err(DirectPreparationOriginal(PublicationBootstrap(issue)))
  }
  let scope = @host.client_request_scope_cid(first.request)
  let reservation_refused = Ref(false)
  self
  .with_original_journal_entries((_, _) => Err(OriginalResourceScopePending), (
    host,
    queries,
    write,
  ) => {
    if !physical_equal(first.journal, host.journal) {
      return Err(Journal(ForeignRun))
    }
    let read = queries.access()
    let key = match native_content_evidence_key(host, read) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let prepared = host.journal.transaction_with_reads(
      () => {
        current().bind(_ => {
          let funding = Ref(None)
          let fund = (bytes, nodes, depth, held : Int32) => {
            guard direct_effect_ledger_construction_working(bytes, nodes, depth)
              is Some((r, e, raw)) else {
              return Err(@host.ClientJournalEncodingIssue::CapacityExceeded)
            }
            let reserved = queries.reserve_metadata_construction(
              r + held.to_int64(),
              e + held.to_int64(),
              raw,
              optional_limit=true,
              retain_output=bytes > 0,
            )
            if reserved is Ok(true) {
              return Ok(())
            }
            funding.val = Some(reserved)
            Err(@host.ClientJournalEncodingIssue::CapacityExceeded)
          }
          let prepared = match
            (match first.origin {
              ModelEffectContinuation(owner) => {
                let (locator, predecessor, capture) = match
                  self.select_model_direct_effect_in_write(
                    host,
                    queries,
                    namespace_id,
                    binding,
                    first,
                    owner,
                    store,
                    original.materials,
                  ) {
                  Ok(value) => value
                  Err(issue) => return Err(issue)
                }
                predecessor.prepare_direct_effect_ledger(
                  capture,
                  locator,
                  original.preview_identity,
                  continuation.cid(),
                  claims,
                  fund,
                )
              }
              TargetReadContinuation(claim) if !(claim.source_handoff
                is SourceHandoffRecorded) => {
                let (locator, prior) = match
                  self.target_resume_in_write(
                    host, queries, namespace_id, binding, first, claim,
                  ) {
                  Ok(value) => value
                  Err(issue) => return Err(issue)
                }
                prior.prepare_direct_ledger(
                  locator,
                  original.preview_identity,
                  continuation.cid(),
                  claims,
                  fund,
                )
              }
              FirstPhysicalStart(_, _) | TargetReadContinuation(_) => {
                let start = match
                  (read.read_bounded)(
                    "client_runs",
                    scope,
                    @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
                  ) {
                  Ok(row) if row.revision == first.observed_revision => row
                  Ok(_) => return Err(ForeignRun)
                  Err(issue) => return Err(Physical(issue))
                }
                @host.ClientDirectEffectLedgerPlan::prepare_original_start(
                  first.request,
                  definition,
                  { key: scope, revision: start.revision, body: start.body, },
                  binding,
                  original.preview_identity,
                  continuation.cid(),
                  claims,
                  stage => queries.prepare_run_decode(stage),
                  fund,
                )
              }
              ObservedModelTerminal => return Err(ForeignRun)
            }) {
            Ok(value) => value
            Err(EffectDispatchCapacity) => {
              if funding.val is Some(Ok(false)) {
                match current() {
                  Ok(_) => reservation_refused.val = true
                  Err(issue) => return Err(issue)
                }
              }
              return Err(CapacityExceeded)
            }
            Err(_) => return Err(CustodyLost)
          }
          let prepared = match file_account {
            None => prepared
            Some(account) => {
              // The fresh serial File owner retains the Prepared slots,
              // one dispatch per row and either its outcome or Unknown.
              // A failed acknowledgement ends this owner immediately.
              let slots = claims.length().to_int64() * 3L
              if !@host.client_effect_history_work_fits(slots) {
                return Err(CapacityExceeded)
              }
              match
                prepare_native_effect_ledger_progress(
                  run_metadata_construction(host.database, Some(read)),
                  0,
                  slots.to_int(),
                  0,
                  opening=true,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
              match
                prepared.bind_original_file_account(
                  original.materials.allowed,
                  account,
                ) {
                Ok(bound) => bound
                Err(_) => return Err(AuthorizationDenied)
              }
            }
          }
          if queries.stage_journal_write_plan(prepared.write)
            is Err(JournalStageConflict(issue) | JournalStageFailed(issue)) {
            return Err(issue)
          }
          store
          .stage_direct_effect_continuation_in_journal_write(
            write.rows,
            prepared,
            continuation,
            self.crypto,
            key,
          )
          .map_err(issue => PublicationObservation(issue))
          // Account revocation can race the Write without changing the Run.
          .bind(_ => current())
          .bind(_ => {
            match first.origin {
              ModelEffectContinuation(owner) =>
                owner.require_current().map(_ => prepared)
              TargetReadContinuation(claim) if !(claim.source_handoff
                is SourceHandoffRecorded) &&
                !claim.current_before_commit() => Err(Checkpoint(StaleRevision))
              _ => Ok(prepared)
            }
          })
        })
      },
      reads=Some(read),
    )
    match prepared {
      Err(issue) => Err(Journal(issue))
      Ok(ledger) => {
        if first.target_claim() is Some(_) ||
          first.origin is ModelEffectContinuation(_) {
          let revision = first.observed_revision + 1L
          guard ledger.matches_first_start(
            first.request,
            first.definition_cid,
            revision,
          ) else {
            return Err(CustodyLost)
          }
          match first.origin {
            TargetReadContinuation(claim) =>
              claim.ledger_revision = Some(revision)
            ModelEffectContinuation(owner) =>
              owner.ledger_revision = Some(revision)
            _ => ()
          }
        }
        // The original Store commits a Result reservation before touching
        // its file. Keep that operation outside the Prepared transaction.
        let results = original.snapshots.mapi((index, snapshot) => {
          (snapshot, original.orderings[index], original.codec_cids[index])
        })
        match
          holdings.save_in_original_write(
            store,
            write.rows,
            capture,
            original.preview_identity,
            original.review_wire,
            original.authoring_cid,
            original.store_authority,
            self.crypto,
            key,
            limits,
            results,
            current,
            direct_owner=Some(ledger),
          ) {
          Ok(_) => Ok(ledger)
          Err(Store(issue)) => Err(PublicationBootstrap(issue))
          Err(Review(Journal(issue))) => Err(Journal(issue))
          Err(_) => Err(CustodyLost)
        }
      }
    }
  })
  .map_err(issue => {
    if reservation_refused.val &&
      issue is Journal(CapacityExceeded) &&
      self.read_operation_issue is None &&
      self.check_original_read_lifetime() is Ok(_) {
      DirectLedgerReservationRefused
    } else {
      DirectPreparationOriginal(issue)
    }
  })
}

///|
pub type NativeDirectEffectHttpSend[Cause] = async (
  @effect.EffectLedgerEntry,
  (NativeLocalJournalCapture) -> Bool,
) -> Result[@connector_io.Receipt, @effect.EffectSendFailure[Cause]] noraise

///|
fn NativeLocalJournalCapture::commit_direct_effect_journal_write(
  self : Self,
  plan : @host.ClientJournalPhysicalWritePlan,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  let observed = compare_exchange_native_journal_plan(
    operation => operation(self),
    plan,
    current,
    issue => HostAttestationJournal(issue),
    issue => Some(HostAttestationOriginal(issue)),
  )
  match observed {
    @host.Committed(_) => Ok(())
    @host.Conflict(issue)
    | @host.DefinitelyNotCommitted(issue)
    | @host.Unavailable(issue) => Err(HostAttestationOriginal(issue))
    @host.OutcomeUnknown(_, Some(issue)) => Err(issue)
    @host.OutcomeUnknown(_, None) => Err(HostAttestationUnavailable)
  }
}

///|
fn NativeLocalJournalCapture::fund_direct_effect_journal_encoding(
  self : Self,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, @host.ClientJournalEncodingIssue] {
  self
  .prepare_model_entry_construction(
    Some(bytes),
    nodes~,
    depth~,
    retain_output=true,
  )
  .map_err(_ => @host.ClientJournalEncodingIssue::CapacityExceeded)
}

///|
fn[T] NativeLocalJournalCapture::read_direct_effect_journal_rows(
  self : Self,
  use_rows : (
    @host.ClientDirectEffectHttpRead[NativeLocalInitialHostAttestationIssue],
  ) -> Result[
    T,
    @host.ClientEffectDispatchWriteIssue[NativeLocalInitialHostAttestationIssue],
  ],
) -> Result[
  T,
  @host.ClientEffectDispatchWriteIssue[NativeLocalInitialHostAttestationIssue],
] {
  self
  .with_original_journal_queries((_, queries) => {
    let rows = queries.access()
    queries.with_original_journal_snapshot(rows, () => {
      Ok(
        use_rows((table, key, bound) => {
          match (rows.read_bounded)(table, key, bound) {
            Ok(row) =>
              Ok(Some({ key, body: row.body, revision: row.revision, }))
            Err(@sqlite.NotFound) => Ok(None)
            Err(issue) => Err(HostAttestationJournal(Physical(issue)))
          }
        }),
      )
    })
  })
  .map_err(issue => @host.DispatchRead(HostAttestationOriginal(issue)))
  .bind(value => value)
}

///|
/// Lend the live first-start owner's dispatch and observation Writes to the
/// common HTTP progression. The send port returns the enclosing Read before
/// performing IO. A cold ledger or an unacknowledged Write cannot enter it.
pub async fn[Cause] NativeLocalJournalCapture::drive_direct_effect_http_in_original_read(
  self : Self,
  first : NativeClientWorkFirstStart,
  store : @publication_store.Store,
  prepared : @host.ClientDirectEffectLedgerPlan,
  claim : @host.ClientEffectDispatchClaim,
  current_dispatch : (NativeLocalJournalCapture) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ],
  current_observation : () -> Result[Unit, NativeClientRunJournalIssue],
  send : NativeDirectEffectHttpSend[Cause],
  unsent : Cause,
  max_response_bytes : Int32,
) -> Result[
  @effect.EffectSendClaim[
    (
      @host.ClientDirectEffectLedgerPlan,
      @host.ClientDirectEffectHttpOutcome[Cause],
    ),
    @effect.EffectRowAction,
  ],
  @host.ClientDirectEffectHttpIssue[NativeLocalInitialHostAttestationIssue],
] {
  guard self.opening is JournalAcquired(host) &&
    physical_equal(first.journal, host.journal) &&
    first.direct_dispatch_revision() is Some(revision) &&
    prepared.matches_first_start(first.request, first.definition_cid, revision) else {
    return Err(@host.DirectHttpDispatch(InvalidEffectDispatch))
  }
  let fund = (bytes, nodes, depth) => {
    self.fund_direct_effect_journal_encoding(bytes, nodes, depth)
  }
  let mut acknowledged = None
  prepared.drive_http_row(
    claim,
    {
      commit_dispatch: (plan, dispatch) => {
        self
        .commit_direct_effect_journal_write(plan, () => current_dispatch(self))
        .map(_ => acknowledged = Some((plan, dispatch.cid)))
      },
      with_response_read: observe => {
        self.read_direct_effect_journal_rows(observe)
      },
      commit_observation: (_, next) => {
        self.commit_direct_effect_observation(store, next, current_observation)
      },
      fund_dispatch: fund,
      fund_observation: fund,
    },
    dispatch => {
      guard acknowledged is Some((plan, cid)) && cid == dispatch.cid else {
        return Err(@effect.DefinitelyNotSent(unsent))
      }
      acknowledged = None
      send(dispatch, capture => {
        capture.matches_direct_effect_owned_plan(first, plan, current_dispatch)
      })
    },
    max_response_bytes,
  )
}

///|
fn NativeLocalJournalCapture::commit_direct_effect_observation(
  self : Self,
  store : @publication_store.Store,
  next : @host.ClientDirectEffectLedgerPlan,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  guard self.opening is JournalAcquired(host) else {
    return Err(HostAttestationUnavailable)
  }
  let plan = next.write
  confirm_native_effect_response_commit(
    store,
    host.database,
    self.commit_direct_effect_journal_write(plan, current),
    Some(plan),
  )
}

///|
fn NativeLocalJournalCapture::matches_direct_effect_owned_plan(
  self : Self,
  first : NativeClientWorkFirstStart,
  plan : @host.ClientJournalPhysicalWritePlan,
  current : (NativeLocalJournalCapture) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ],
) -> Bool {
  self.with_original_journal_queries((host, queries) => {
    guard physical_equal(host.journal, first.journal) else { return Ok(false) }
    let access = queries.operation_access()
    queries.with_original_journal_snapshot(access.reads, () => {
      Ok(
        current(self) is Ok(_) &&
        plan.matches_committed_state((table, key, revision, body) => {
          (access.matches_row)(table, { key, revision, body, }) is Ok(true)
        }),
      )
    })
  })
  is Ok(true)
}

///|
fn NativeLocalJournalCapture::retain_direct_registered_http_unknown(
  self : Self,
  store : @publication_store.Store,
  ledger : @host.ClientDirectEffectLedgerPlan,
  dispatch : @effect.EffectLedgerEntry,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  (@host.ClientDirectEffectLedgerPlan, @effect.EffectItemProgress),
  NativeDirectRegisteredRowIssue,
] {
  let fund = (bytes, nodes, depth) => {
    self.fund_direct_effect_journal_encoding(bytes, nodes, depth)
  }
  match ledger.prepare_unknown([dispatch], fund) {
    Ok(Some(unknown)) =>
      self
      .commit_direct_effect_observation(store, unknown, current)
      .map(_ => (unknown, @effect.ItemUnknown))
      .map_err(issue => DirectRowJournal(@host.DirectHttpJournal(issue)))
    Ok(None) => Err(DirectRowNeedsReconciliation(Some(ledger)))
    Err(issue) => Err(DirectRowJournal(@host.DirectHttpRecord(issue)))
  }
}

///|
fn NativeLocalJournalCapture::read_direct_registered_response(
  self : Self,
  first : NativeClientWorkFirstStart,
  dispatch : @effect.EffectLedgerEntry,
  row : NativeRegisteredEffectHttpRow,
) -> Result[
  NativeRegisteredEffectSavedResponse,
  @host.ClientDirectEffectHttpIssue[NativeLocalInitialHostAttestationIssue],
] {
  let changed = HostAttestationJournal(ChangedIntent)
  guard dispatch.canonical_request_cid == row.request_cid &&
    dispatch.dispatch_key_cid == row.dispatch_key_cid else {
    return Err(@host.DirectHttpJournal(changed))
  }
  self
  .read_direct_effect_journal_rows(read => {
    @host.read_client_effect_saved_response(
      first.request,
      dispatch.cid,
      row.response_bytes,
      @host.client_effect_receipt_wire_limits(),
      read,
      changed,
    )
    .map_err(issue => @host.DispatchRead(issue))
    .bind(saved => {
      guard saved is Some(response) &&
        response.protocol is @host.HttpOriginal(use_cid, status_code) else {
        return Err(@host.DispatchOriginalChanged)
      }
      Ok({
        dispatch_key_cid: row.dispatch_key_cid,
        request_cid: row.request_cid,
        use_cid,
        status_code,
        body: response.body,
      })
    })
  })
  .map_err(issue => @host.DirectHttpRecord(issue))
}

///|
/// The provider projection is an observation of the saved response. The
/// common ledger authenticates that response again in the receipt plan, where
/// a changed response or dispatch can no longer become a terminal receipt.
fn NativeLocalJournalCapture::record_direct_registered_outcome(
  self : Self,
  store : @publication_store.Store,
  ledger : @host.ClientDirectEffectLedgerPlan,
  preview : @publication.EffectPreviewIdentity,
  outcome : @host.ClientEffectDispatchOutcome,
  response : NativeRegisteredEffectSavedResponse,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  (@host.ClientDirectEffectLedgerPlan, @effect.EffectLedgerEntry),
  @host.ClientDirectEffectHttpIssue[NativeLocalInitialHostAttestationIssue],
] {
  let fund = (bytes, nodes, depth) => {
    self.fund_direct_effect_journal_encoding(bytes, nodes, depth)
  }
  self
  .read_direct_effect_journal_rows(read => {
    ledger.prepare_outcomes(
      preview,
      [outcome],
      response.use_cid,
      response.status_code,
      response.body,
      read,
      fund,
      before_receipt_encode=fund,
    )
  })
  .map_err(issue => @host.DirectHttpRecord(issue))
  .bind(staged => {
    let (terminals, successor) = staged
    guard terminals is [terminal] else {
      return Err(@host.DirectHttpRecord(@host.DispatchOriginalChanged))
    }
    match successor {
      None => Ok((ledger, terminal))
      Some(next) =>
        self
        .commit_direct_effect_observation(store, next, current)
        .map(_ => (next, terminal))
        .map_err(issue => @host.DirectHttpJournal(issue))
    }
  })
}

///|
priv enum NativeDirectEffectDelivery {
  RegisteredRows(
    NativeRegisteredEffectSet[Unit],
    NativeLocalRegisteredEffectPorts,
  )
  FileRows(Array[NativeLocalSavedEffectFileRow])
}

///|
priv struct NativeDirectEffectRows {
  account_cid : String
  delivery : NativeDirectEffectDelivery
  claims : FixedArray[@host.ClientEffectDispatchClaim]
  by_member : FixedArray[FixedArray[@host.ClientEffectDispatchClaim]]
}

///|
priv enum NativeDirectRegisteredRowIssue {
  DirectRowApplicationChanged
  DirectRowRequest(NativeLocalInitialHostAttestationIssue)
  DirectRowResource(@local.ClientInstalledManagedRunIssue)
  DirectRowJournal(
    @host.ClientDirectEffectHttpIssue[NativeLocalInitialHostAttestationIssue],
  )
  DirectRowNotSent(
    @host.ClientDirectEffectLedgerPlan,
    NativeDirectEffectTransportIssue,
  )
  DirectRowNeedsReconciliation(@host.ClientDirectEffectLedgerPlan?)
  DirectRowReturn
}

///|
fn NativeDirectRegisteredRowIssue::application_issue(
  self : Self,
) -> NativeLocalSavedEffectAnswerIssue {
  match self {
    DirectRowRequest(issue)
    | DirectRowJournal(
      DirectHttpJournal(issue)
      | DirectHttpRecord(DispatchRead(issue)),
    ) => SavedEffectAnswerResume(issue)
    DirectRowJournal(
      DirectHttpDispatch(EffectDispatchCapacity)
      | DirectHttpRecord(DispatchPlanRefused(EffectDispatchCapacity)),
    )
    | DirectRowResource(InsufficientCapacity | MetadataCapacityUnavailable) =>
      SavedEffectAnswerResume(HostAttestationJournal(CapacityExceeded))
    DirectRowResource(Ledger(issue) | Resource(Resource(issue))) =>
      SavedEffectAnswerApplication(Resource(issue))
    DirectRowApplicationChanged => SavedEffectAnswerAdoption(CustodyLost)
    DirectRowNotSent(_, issue) => issue.application_issue()
    DirectRowReturn => SavedEffectAnswerAdoption(OriginalResourceScopePending)
    DirectRowNeedsReconciliation(_) =>
      SavedEffectAnswerAdoption(TransactionUnknown)
    DirectRowResource(_) | DirectRowJournal(_) =>
      SavedEffectAnswerResume(HostAttestationUnavailable)
  }
}

///|
/// First application and approved application borrow the same original
/// row constructors. Assemble claims in execution order for both deliveries.
fn NativeLocalFileEffectWork::prepare_direct_effect_rows(
  self : Self,
  journal : NativeLocalJournalCapture,
  original : NativeLocalEffectReviewMaterials,
  account_cid : String,
  registered : NativeLocalRegisteredEffectPorts?,
) -> Result[NativeDirectEffectRows, NativeLocalSavedEffectAnswerIssue] {
  let limits = native_checkpoint_limits()
  let preview = original.preview_identity
  guard self.preview is Some(current_preview) &&
    @host.client_effect_allowed_unit_definition_cid(
      original.materials.allowed,
      @host.client_effect_compilation_unit_id(original.materials.compilation),
    )
    is Ok(unit_cid) &&
    @scalar.utf8_length_within(original.review_wire, limits.max_wire_bytes)
    is Some(preview_bytes) else {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let held = journal.original_resources
    .map(value => value.metadata_retained())
    .unwrap_or(0L)
  match
    journal.prepare_effect_display_identity_construction(
      held,
      preview_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(SavedEffectAnswerAdoption(issue))
  }
  guard @publication.parse_effect_preview_shape(
      original.review_wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(preview_original) else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  let evidence : NativeEffectApplicationEvidence = {
    materials: original.materials,
    preview,
    preview_original,
    preview_wire: original.review_wire,
    wire_limits: limits,
    row_keys: current_preview._retained_keys,
    connector_recovery: original.connector_recovery,
  }
  let members = @publication.effect_preview_member_count(preview)
  guard current_preview.destinations.length() == members else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  let live = () => self.read_lifetime.is_live()
  let delivery : NativeDirectEffectDelivery = match registered {
    Some(ports) => {
      for index, destination in current_preview.destinations {
        guard destination.destination is RegisteredDestination(_, _, _, _) &&
          destination.matches_preview(preview, index) else {
          return Err(SavedEffectAnswerAdoption(CustodyLost))
        }
      }
      let ready = match
        journal.prepare_registered_effect_application(
          evidence,
          live,
          ports.target.transport,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard ready.members.length() == ports.target.members.length() &&
        ready.members.length() == members else {
        return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      RegisteredRows(ready, ports)
    }
    None => {
      let rows = []
      let _ = journal.prepare_effect_file_rows_in_original_read(
        evidence,
        current_preview.destinations[:],
        rows,
        live,
      ) catch {
        CapacityUnavailable =>
          return Err(
            SavedEffectAnswerResume(HostAttestationJournal(CapacityExceeded)),
          )
        _ => return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      FileRows(rows)
    }
  }
  let count = match delivery {
    RegisteredRows(ready, _) => ready.rows.length()
    FileRows(rows) => rows.length()
  }
  let size = count.to_int64()
  let member_count = members.to_int64()
  // Each retained file attempt owns its operation, optional physical child,
  // optional ACK and transfer counters until the original Work returns.
  let writes = if delivery is FileRows(_) { size } else { 0L }
  let controls : @execution.PreparationRepresentationUnits = {
    record_headers: 7L + size + 2L * member_count + 3L * writes,
    reference_slots: 16L + 8L * size + member_count + 6L * writes,
    scalar_words: 2L + 3L * writes,
    owned_utf16_units: 0L,
    owned_wire_bytes: @resources.managed_reference_array_placement(size) +
    @resources.managed_reference_array_placement(writes),
  }
  let controls = if delivery is FileRows(_) {
    native_file_frontier_construction(controls, writes)
  } else {
    controls
  }
  if journal.prepare_model_entry_construction(
      None,
      additional_controls=Some(controls),
      retain_output=true,
    )
    is Err(issue) {
    return Err(SavedEffectAnswerAdoption(issue))
  }
  let by_member = Array(capacity=members)
  let claims = Array(capacity=count)
  let scope = @host.client_request_logical_scope(self.first.request)
  let invocation = @publication.publication_contract_identity(
    original.invocation,
  )
  for member_index in 0..<members {
    guard @publication.effect_preview_member_effect_id(preview, member_index)
      is Some(effect_id) &&
      @publication.captured_run_effect_source_retention_cid(
        original.captured_contract(),
        effect_id,
      )
      is Some(retention_cid) else {
      return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
    }
    guard @publication.effect_preview_row_count(preview, member_index)
      is Some(row_count) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    let partition = Array(capacity=row_count)
    for ordinal in 0..<row_count {
      let changed = NativeLocalSavedEffectAnswerIssue::SavedEffectAnswerResume(
        HostAttestationJournal(ChangedIntent),
      )
      guard retained_effect_ordered_row_key(
          preview,
          current_preview._retained_keys,
          member_index,
          ordinal,
        )
        is Some(key) else {
        return Err(changed)
      }
      let request_cid = match delivery {
        RegisteredRows(ready, _) => {
          let selected = ready.members[member_index]
          guard selected.count == row_count &&
            selected.offset + ordinal == claims.length() &&
            ready.rows.get(claims.length()) is Some(row) &&
            @effect.effect_dispatch_key_cid(key) ==
            row.ledger_item().dispatch_key_cid else {
            return Err(changed)
          }
          row.ledger_item().canonical_request_cid
        }
        FileRows(rows) => {
          guard rows.get(claims.length()) is Some(row) &&
            row._retained_member_index == member_index &&
            row._retained_row_ordinal == ordinal else {
            return Err(changed)
          }
          row.request_cid
        }
      }
      let basis = journal.prepare_effect_application_row_basis(
        original.materials,
        preview,
        scope,
        key,
        unit_cid,
        invocation,
        member_index,
        ordinal,
        request_cid,
        retention_cid,
        // The shared basis constructor can lend a reservation; the original
        // Work can be cancelled while that callback owns the borrow.
        () => self.read_lifetime.is_live(),
      )
      match basis {
        Ok((locator, key, basis)) => {
          let claim = @host.ClientEffectDispatchClaim::{ locator, key, basis, }
          claims.push(claim)
          partition.push(claim)
        }
        Err(issue) => return Err(SavedEffectAnswerResume(issue))
      }
    }
    by_member.push(FixedArray::from_array(partition))
  }
  guard claims.length() == count else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  Ok({
    account_cid,
    delivery,
    claims: FixedArray::from_array(claims),
    by_member: FixedArray::from_array(by_member),
  })
}

///|
priv enum NativeDirectEffectApplyRefusal {
  DirectApplyCurrent
  DirectApplyPreflightRefused
  DirectApplyPreflightCapacityRefused
  DirectApplyInterrupted(NativeLocalSavedEffectAnswerIssue)
}

///|
priv struct NativeDirectEffectPrepared {
  original : NativeLocalEffectReviewMaterials
  material : NativeFileEffectFinalMaterials
  application : NativeDirectEffectRows
  ledger : @host.ClientDirectEffectLedgerPlan
  refusal : NativeDirectEffectApplyRefusal
}

///|
/// Prepare from the initial command's retained capture. No caller may drive
/// the returned ledger until this original Read loan has returned.
fn NativeLocalFileEffectWork::prepare_direct_effect_capture(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  policy : NativeLocalRunPolicyBinding,
  account_cid : String,
  registered : NativeLocalRegisteredEffectPorts?,
  connector_recovery : Array[@host.EffectConnectorRecovery],
  current : () -> Bool,
) -> Result[NativeDirectEffectPrepared, NativeDirectEffectPreparationIssue] {
  guard self.source_start is Some(first) &&
    self._retained_direct_holdings is None &&
    current() &&
    self.original_effect_materials(
      installation.store_authority_cid,
      connector_recovery,
    )
    is Some(borrow_materials) else {
    return Err(
      DirectPreparationInput(
        SavedEffectAnswerResume(HostAttestationUnavailable),
      ),
    )
  }
  let original = borrow_materials()
  let limits = native_checkpoint_limits()
  let material = match
    journal.prepare_direct_effect_final_materials(original, limits) {
    Ok(value) => value
    Err(issue) => return Err(DirectPreparationOriginal(issue))
  }
  let application = match
    self.prepare_direct_effect_rows(journal, original, account_cid, registered) {
    Ok(value) => value
    Err(issue) => return Err(DirectPreparationInput(issue))
  }
  guard !application.claims.is_empty() else {
    return Err(
      DirectPreparationInput(
        SavedEffectAnswerResume(HostAttestationUnavailable),
      ),
    )
  }
  let preview = @publication.effect_preview_semantic_identity(
    original.preview_identity,
  )
  let require_current = fn() {
    if !current() {
      return Err(NativeClientRunJournalIssue::ForeignRun)
    }
    let mut offset = 0
    for partition in application.by_member {
      if partition.is_empty() {
        continue
      }
      let (connection, resource) = match application.delivery {
        RegisteredRows(ready, _) => {
          guard ready.rows[offset] is RegisteredHttpRow(row) else {
            return Err(NativeClientRunJournalIssue::ChangedIntent)
          }
          (row.connection, row.resource)
        }
        FileRows(rows) => rows[offset].file_write_subject()
      }
      if policy.allow_direct_effect_in_original_read(
          journal,
          first.request,
          preview,
          account_cid,
          connection,
          resource,
        )
        is Err(issue) {
        return Err(issue)
      }
      offset += partition.length()
    }
    Ok(())
  }
  let holdings = NativeEffectCaptureHoldings::new()
  self._retained_direct_holdings = Some(holdings)
  journal
  .stage_direct_effect_prepared_in_original_read(
    first,
    store,
    original,
    material.computation,
    holdings,
    application.claims,
    match application.delivery {
      RegisteredRows(_, _) => None
      FileRows(_) => Some(account_cid)
    },
    limits,
    require_current,
  )
  .map(value => {
    original,
    material,
    application,
    ledger: value,
    refusal: DirectApplyCurrent,
  })
}

///|
/// Reuse the Effect receipt fold on an exact successor in the original Read.
fn NativeDirectEffectPrepared::read_original_receipts(
  self : Self,
  journal : NativeLocalJournalCapture,
) -> Result[
  @host.ClientDirectEffectReceipts,
  @host.ClientEffectDispatchWriteIssue[NativeLocalInitialHostAttestationIssue],
] {
  journal.read_direct_effect_journal_rows(read => {
    self.ledger.read_receipts(
      self.original.preview_identity,
      self.application.by_member,
      read,
      (bytes, nodes, depth) => {
        journal.fund_direct_effect_journal_encoding(bytes, nodes, depth)
      },
    )
  })
}

///|
/// The original Work has returned before this callback fills in the Run's
/// physical-stop control. The receipt partition can only describe the same
/// unpublished Effect Set and never admits another dispatch.
fn NativeDirectEffectPrepared::retain_unpublished_after_return(
  self : Self,
  capture : NativeLocalJournalCapture,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  first : NativeClientWorkFirstStart,
  received : @host.ClientDirectEffectReceipts,
  declared_results : Array[String],
  at : String,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeStoppedRun, NativeLocalAdoptionIssue] {
  let reason : @host.ClientDirectEffectUnpublishedReason = match self.refusal {
    DirectApplyPreflightRefused | DirectApplyPreflightCapacityRefused =>
      RefusedPreflight
    DirectApplyCurrent | DirectApplyInterrupted(_) => ObservedOutcomes
  }
  let guards = match self.ledger.unpublished_guards(received, reason) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  let limits = native_checkpoint_limits()
  capture
  .with_original_read(_ => {
    capture
    .prepare_unpublished_terminal_state_construction(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    .bind(_ => {
      capture.with_original_journal_loan((host, queries, write) => {
        let material = match
          capture.current_original_adoption_material(host, queries) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let journal = host.journal
        guard physical_equal(journal, first.journal) else {
          return Err(Journal(ForeignRun))
        }
        let publisher = {
          ..publisher,
          authority: { ..publisher.authority, material: Some(material), },
        }
        let operations = queries
          .operation_access()
          .with_terminal_source_owner(capture, publisher, write)
        let current = () => publisher.current_in_owned_transaction()
        journal
        .transaction_with_reads(
          () => {
            guard current() else { return Err(AuthorizationDenied) }
            for guard_row in guards.guards {
              match
                (operations.matches_row)(
                  guard_row.namespace_name,
                  guard_row.row,
                ) {
                Ok(true) => ()
                Ok(false) => return Err(CustodyLost)
                Err(issue) => return Err(Physical(issue))
              }
            }
            let (submitted, run) = match
              journal.saved_run_state_locked(
                reference,
                first.request,
                reads=Some(operations.reads),
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            guard !run.cancellation_requested() &&
              @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
              run.work_control(true) is Some(control) else {
              return Err(CustodyLost)
            }
            // A publication index or Submission can be committed without
            // advancing this Run row. Reobserve those originals inside this Write.
            let supersede_producer_stop = match
              (submitted.run_state_original, first.origin) {
              (None, ModelEffectContinuation(owner)) if owner.producer_stop
                is None => false
              (None, FirstPhysicalStart(_, _) | TargetReadContinuation(_)) =>
                false
              (
                Some(_),
                TargetReadContinuation(
                  { source_handoff: SourceHandoffRecorded, .. },
                ),
              ) if first.owns_execution(run) &&
                run.publication_binding == Some(publisher.store_binding) =>
                match
                  capture.returned_source_handoff_producer_revision(
                    host, queries, first, run, submitted,
                  ) {
                  Ok(_) => true
                  Err(issue) => return Err(issue)
                }
              (Some(_), ModelEffectContinuation(owner)) if owner.ledger_revision ==
                Some(run.revision) &&
                owner.producer_stop is Some(stop) &&
                stop.matches(
                  submitted.revision,
                  submitted.run_state_observation,
                ) => true
              _ => return Err(CustodyLost)
            }
            let publication = match
              install_native_client_cancellation_publication(
                publisher.store,
                publisher.namespace_id,
                limits.max_wire_bytes,
                limits.max_nodes,
                limits.max_depth,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            guard publication.binding == run.publication_binding else {
              return Err(CustodyLost)
            }
            match (publication.observe)(run, operations) {
              Ok(false) => ()
              Ok(true) => return Err(CustodyLost)
              Err(issue) => return Err(issue)
            }
            let outcomes = received.outcomes
            let disposition = @publication.effect_set_apply_receipt_publication_disposition(
              outcomes,
            )
            let retire_reconciled_reads = disposition is NeedsReconciliation &&
              !returned_source_credentials.is_empty()
            if retire_reconciled_reads {
              guard run.physical_start_claimed &&
                control.physical_close_confirmed else {
                return Err(CustodyLost)
              }
            }
            let wire = match (self.refusal, disposition) {
              (DirectApplyPreflightCapacityRefused, Failed) =>
                @checkpoint.issue_unsent_effect_capacity_run_state(
                  run_id, at, declared_results, limits,
                ).map_err(_ => @publication.RunStateIssue::Encoding)
              (_, NeedsReconciliation) =>
                @publication.issue_admitted_effect_reconciliation_run_state_wire(
                  outcomes,
                  run_id,
                  at,
                  declared_results,
                  limits.max_wire_bytes,
                  limits.max_nodes,
                  limits.max_depth,
                )
              (_, Failed) =>
                @publication.issue_admitted_effect_failed_run_state_wire(
                  outcomes,
                  run_id,
                  at,
                  declared_results,
                  limits.max_wire_bytes,
                  limits.max_nodes,
                  limits.max_depth,
                )
              (_, Publishable) => return Err(CustodyLost)
            }
            guard wire is Ok(wire) else { return Err(CustodyLost) }
            journal
            .retain_run_state_locked(
              submitted,
              run,
              wire,
              None,
              current,
              operations~,
              control=Some(control),
              supersede_producer_stop~,
              returned_source_credentials=if retire_reconciled_reads {
                []
              } else {
                returned_source_credentials
              },
            )
            .bind(saved => {
              guard saved.original is Some(state) else {
                return Err(CustodyLost)
              }
              // The exact Unknown Effect receipt still owns reconciliation.
              // Retire only the returned Reads, in the same Write as its stop.
              if retire_reconciled_reads &&
                journal.retire_returned_source_credentials_in_write(
                  returned_source_credentials, operations,
                )
                is Err(issue) {
                return Err(issue)
              }
              Ok(RetainedRun(run_id, state))
            })
          },
          reads=Some(operations.reads),
        )
        .map_err(issue => Journal(issue))
      })
    })
  })
  .bind(result => result)
}

///|
priv suberror NativeDirectRegisteredApplicationStop {
  DirectRegisteredLedgerReservationRefused
  DirectRegisteredCaptureRecordCapacityExceeded
  DirectRegisteredPreparation(NativeLocalSavedEffectAnswerIssue)
  DirectRegisteredApplication(NativeLocalSavedEffectAnswerIssue)
  DirectRegisteredReceipts(
    @host.ClientEffectDispatchWriteIssue[NativeLocalInitialHostAttestationIssue],
  )
}

///|
/// Advance only the original live first-start ledger. The common frontier
/// owns failure policy and ordering, and the common HTTP driver owns sends.
async fn NativeLocalFileEffectWork::apply_direct_registered(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  registered : NativeRegisteredEffectSet[Unit],
  target : NativeLocalRegisteredEffectTarget,
  prepared : NativeDirectEffectPrepared,
  current : () -> Bool,
  stop : () -> Unit,
  primitives : @filesystem.LocalRootPrimitives?,
) -> NativeDirectEffectPrepared raise NativeDirectRegisteredApplicationStop {
  let preview = prepared.original.preview_identity
  let progress = match
    registered.progress(preview, _ => @effect.ItemUnattempted) {
    Ok(value) => value
    Err(issue) => raise DirectRegisteredPreparation(issue)
  }
  let record_current = () => {
    if current() {
      Ok(())
    } else {
      Err(NativeClientRunJournalIssue::ForeignRun)
    }
  }
  let ready = match
    registered.preflight_ready(progress.frontier(), async fn(
      member_index,
      first,
      selected,
    ) noraise {
      guard target.members[member_index].direct_delivery() is Some(delivery) &&
        selected.physical is RegisteredHttp(physical) else {
        return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      selected.preflight_http(registered.rows, first, async fn(
        ordinal,
        row,
        check,
        occurrence,
      ) noraise {
        self
        .check_direct_registered_target(
          operation,
          policy,
          run,
          delivery,
          prepared,
          member_index,
          ordinal,
          physical.member_checks.length(),
          row,
          check,
          occurrence,
          record_current,
          stop,
          primitives,
        )
        .map_err(issue => issue.application_issue())
      })
    }) {
    Ok(RegisteredPreflightReady(ready)) => ready
    Ok(RegisteredPreflightRefused) =>
      return { ..prepared, refusal: DirectApplyPreflightRefused, }
    Ok(RegisteredPreflightCapacityRefused(_)) =>
      return { ..prepared, refusal: DirectApplyPreflightCapacityRefused, }
    Err(issue) => raise DirectRegisteredApplication(issue)
  }
  let mut ledger = prepared.ledger
  match
    drive_effect_application_ready_rows(progress, ready, async fn(
      member_index,
      ordinal,
    ) noraise {
      guard target.members[member_index].direct_delivery() is Some(delivery) else {
        return Err(DirectRowApplicationChanged)
      }
      self
      .drive_direct_registered_row(
        journal,
        operation,
        store,
        policy,
        run,
        delivery,
        prepared.application,
        ledger,
        member_index,
        ordinal,
        record_current,
        stop,
        primitives,
      )
      .map(pair => {
        let (next, state) = pair
        ledger = next
        state
      })
    }) {
    EffectApplicationAdvanced => ()
    EffectApplicationInvalid(issue) =>
      raise DirectRegisteredPreparation(registered_progress_issue(issue))
    EffectApplicationStopped(DirectRowApplicationChanged as issue) =>
      raise DirectRegisteredPreparation(issue.application_issue())
    EffectApplicationStopped(
      DirectRowNotSent(next, _)
      | DirectRowNeedsReconciliation(Some(next)) as stopped,
    ) =>
      return {
        ..prepared,
        ledger: next,
        refusal: DirectApplyInterrupted(stopped.application_issue()),
      }
    EffectApplicationStopped(issue) =>
      raise DirectRegisteredApplication(issue.application_issue())
  }
  { ..prepared, ledger, refusal: DirectApplyCurrent, }
}

///|
async fn[ScopeIssue] NativeLocalFileEffectWork::apply_and_publish_direct_effect(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  run : @local.ClientInstalledManagedRun,
  account_cid : String,
  registered : NativeLocalRegisteredEffectPorts?,
  connector_recovery : Array[@host.EffectConnectorRecovery],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
) -> NativeClientSavedRunState? raise Error {
  guard journal.opening is JournalAcquired(host) &&
    self.source_start is Some(first) else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let (principal, connection) = policy.subjects()
  let publisher = match
    host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      first.request,
      self.first.definition,
      policy.run_installation_name(),
      store,
      sdk_policy=policy.sdk_publication_store().map(_ => policy),
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectPublisherUnavailable(issue)
  }
  let prepared = match
    self.prepare_direct_effect_capture(
      journal, store, installation, policy, account_cid, registered, connector_recovery,
      current,
    ) {
    Ok(value) => value
    Err(DirectLedgerReservationRefused) =>
      raise DirectRegisteredLedgerReservationRefused
    Err(DirectCaptureRecordCapacityExceeded) =>
      raise DirectRegisteredCaptureRecordCapacityExceeded
    Err(DirectPreparationOriginal(issue)) =>
      raise DirectRegisteredPreparation(SavedEffectAnswerAdoption(issue))
    Err(DirectPreparationInput(issue)) =>
      raise DirectRegisteredPreparation(issue)
  }
  let completed = match prepared.application.delivery {
    RegisteredRows(rows, physical) =>
      self.apply_direct_registered(
        journal,
        operation,
        store,
        policy,
        run,
        rows,
        physical.target,
        prepared,
        current,
        physical.stop,
        ports.root_primitives,
      )
    FileRows(rows) =>
      self.apply_direct_file_rows(
        journal, store, policy, run, rows, prepared, ports, current,
      )
  }
  let receipts = match completed.read_original_receipts(journal) {
    Ok(value) => value
    Err(issue) =>
      match completed.refusal {
        DirectApplyInterrupted(refused) =>
          raise DirectRegisteredApplication(refused)
        DirectApplyCurrent
        | DirectApplyPreflightRefused
        | DirectApplyPreflightCapacityRefused =>
          raise DirectRegisteredReceipts(issue)
      }
  }
  match
    @publication.effect_set_apply_receipt_publication_disposition(
      receipts.outcomes,
    ) {
    Publishable =>
      Some(
        self.publish_direct_effect_in_original_read(
          journal,
          operation,
          reference,
          publisher,
          completed,
          receipts,
          installation.result_payload_bytes,
          (ports.clock)(),
          current,
        ),
      )
    Failed | NeedsReconciliation => {
      let result_names = []
      for
        index in 0..<@host.prepared_client_effect_result_count(
          self._retained_prepared,
        ) {
        guard @host.prepared_client_effect_result_name(
            self._retained_prepared,
            index,
          )
          is Some(name) else {
          raise FileEffectResultUnavailable
        }
        result_names.push(name)
      }
      operation.receiver.run_stop_after_return = Some(() => {
        completed
        .retain_unpublished_after_return(
          journal,
          publisher,
          reference,
          first,
          receipts,
          result_names,
          (ports.clock)(),
          self.acquisition.returned_source_credentials,
        )
        .map(stopped => {
          if first.origin is ModelEffectContinuation(_) {
            Some(stopped)
          } else {
            None
          }
        })
      })
      None
    }
  }
}

///|
fn charge_direct_registered_exchange(
  physical : @local.ClientInstalledEffectOperationBorrow,
  transfer : Int64,
  send : @credential_resource.NativeLocalCredentialExchange[Unit],
) -> @credential_resource.NativeLocalCredentialExchange[
  NativeRegisteredEffectExchangeIssue,
] {
  let observe = observe_registered_effect_exchange(send)
  async fn(request, current) noraise {
    if @local.start_installed_effect_operation(physical).bind(_ => {
        @local.charge_installed_effect_operation(
          physical,
          request.body.length().to_int64(),
        )
      })
      is Err(_) {
      return Err(@effect.DefinitelyNotSent(RegisteredExchangeResource))
    }
    match observe(request, current) {
      Ok(response) =>
        @local.charge_installed_effect_operation(
          physical,
          response.body.length().to_int64(),
        )
        .map(_ => response)
        .map_err(_ => @effect.PossiblySent(RegisteredExchangeResource))
      Err(@effect.PossiblySent(issue)) =>
        match
          @local.mark_installed_effect_operation_transfer_uncertain(
            physical, transfer,
          ) {
          Ok(_) => Err(@effect.PossiblySent(issue))
          Err(_) => Err(@effect.PossiblySent(RegisteredExchangeResource))
        }
      Err(@effect.DefinitelyNotSent(issue)) =>
        Err(@effect.DefinitelyNotSent(issue))
    }
  }
}

///|
/// Revalidate one original guard under the still-current first-start
/// authority. The declared borrow is returned before the result is accepted.
async fn NativeLocalFileEffectWork::check_direct_registered_target(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  delivery : NativeDirectRegisteredDelivery,
  prepared : NativeDirectEffectPrepared,
  member_index : Int32,
  ordinal : Int32,
  metadata_count : Int32,
  row : NativeRegisteredEffectHttpRow,
  read : NativeRegisteredEffectRead[Bool, Unit],
  occurrence : NativeRegisteredEffectCheckOccurrence,
  observe_current : () -> Result[Unit, NativeClientRunJournalIssue],
  stop : () -> Unit,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[Bool, NativeDirectRegisteredRowIssue] noraise {
  guard self.source_start is Some(first) &&
    self.preview is Some(current_preview) else {
    return Err(DirectRowRequest(HostAttestationUnavailable))
  }
  let preview_cid = @publication.effect_preview_semantic_identity(
    @strategy.captured_effect_preview_ledger_identity(current_preview.inputs),
  )
  let invocation = @publication.publication_contract_identity(
    current_preview._retained_invocation,
  )
  let (per_row, slot, index) = match occurrence {
    MemberCheck(index) =>
      (
        false,
        registered_mutation_commit_metadata_slot(metadata_count, index),
        index,
      )
    RowCheck(index, ..) => (true, delivery.first_row_check_slot + index, index)
  }
  let borrowed = match
    @local.borrow_installed_effect_operation(
      run,
      self._retained_prepared,
      first.request,
      self._retained_plan,
      member_index,
      per_row,
      slot,
      if per_row {
        ordinal
      } else {
        0
      },
      read.request.operation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(DirectRowResource(issue))
  }
  let cid = http_source_binding_cid([
    "actql-effect-before-mutation/0.1",
    invocation,
    row.dispatch_key_cid,
    row.request_cid,
    if per_row {
      index.to_string()
    } else {
      "member:" + index.to_string()
    },
  ])
  let checked = delivery.observe_direct_effect_read(
    operation,
    policy,
    first,
    invocation,
    cid,
    read,
    capture => {
      capture.matches_direct_effect_owned_plan(first, prepared.ledger.write, original => {
        observe_current().bind(_ => {
          policy.allow_direct_effect_in_original_read(
            original,
            first.request,
            preview_cid,
            prepared.application.account_cid,
            row.connection,
            row.resource,
          )
        })
      })
    },
    charge_direct_registered_exchange(
      borrowed,
      @local.installed_effect_operation_extent_transfer(read.extent),
      read.exchange,
    ),
    stop,
    primitives,
  )
  let returned = @async.protect_from_cancel(async fn() {
    (delivery.transport.return_transport)()
  }) catch {
    _ => false
  }
  let retired = match
    @local.retire_installed_effect_operation(borrowed, returned) {
    Ok(true) => Ok(())
    _ => Err(DirectRowReturn)
  }
  complete_registered_preflight_read(
    checked
    .bind(value => {
      match value {
        Some(allowed) => Ok(allowed)
        None => Err(HostAttestationUnavailable)
      }
    })
    .map_err(issue => DirectRowRequest(issue)),
    retired,
  )
}

///|
/// Lend the write occurrence already budgeted in the installed plan. The
/// Journal issues its one send only from the freshly acknowledged dispatch.
async fn NativeLocalFileEffectWork::drive_direct_registered_row(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  delivery : NativeDirectRegisteredDelivery,
  application : NativeDirectEffectRows,
  ledger : @host.ClientDirectEffectLedgerPlan,
  member_index : Int32,
  ordinal : Int32,
  observe_current : () -> Result[Unit, NativeClientRunJournalIssue],
  stop : () -> Unit,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[
  (@host.ClientDirectEffectLedgerPlan, @effect.EffectItemProgress),
  NativeDirectRegisteredRowIssue,
] noraise {
  guard self.source_start is Some(first) &&
    self.preview is Some(current_preview) &&
    application.delivery is RegisteredRows(registered, _) &&
    registered.members.get(member_index) is Some(selected) &&
    selected.physical is RegisteredHttp(owner) &&
    ordinal >= 0 &&
    ordinal < selected.count &&
    registered.rows.get(selected.offset + ordinal)
    is Some(RegisteredHttpRow(row)) &&
    application.by_member[member_index].get(ordinal) is Some(claim) else {
    return Err(DirectRowRequest(HostAttestationUnavailable))
  }
  let preview = @strategy.captured_effect_preview_ledger_identity(
    current_preview.inputs,
  )
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  let invocation = @publication.publication_contract_identity(
    current_preview._retained_invocation,
  )
  let physical = match
    @local.borrow_installed_effect_operation(
      run,
      self._retained_prepared,
      first.request,
      self._retained_plan,
      member_index,
      true,
      delivery.mutation_slot,
      ordinal,
      delivery.mutation_operation.unwrap_or(row.request.operation),
    ) {
    Ok(value) => value
    Err(issue) => return Err(DirectRowResource(issue))
  }
  let send = (owner.exchange)(ordinal, row.dispatch_key_cid, row.request_cid)
  let transfer = @local.installed_effect_operation_extent_transfer(owner.extent)
  let charged = charge_direct_registered_exchange(physical, transfer, send)
  let authorize = capture => {
    policy.allow_direct_effect_in_original_read(
      capture,
      first.request,
      preview_cid,
      application.account_cid,
      row.connection,
      row.resource,
    )
  }
  let still_current = (capture : NativeLocalJournalCapture) => {
    observe_current().bind(_ => authorize(capture))
  }
  let mut attempted = None
  let disposition = journal.drive_direct_effect_http_in_original_read(
    first,
    store,
    ledger,
    claim,
    still_current,
    observe_current,
    (dispatch, current) => {
      attempted = Some(dispatch)
      delivery.observe_direct_effect_mutation(
        operation, policy, first, invocation, row, dispatch, current, charged, stop,
        primitives,
      )
    },
    DirectEffectAuthority(HostAttestationUnavailable),
    row.response_bytes,
  ) catch {
    _ => Err(@host.DirectHttpJournal(HostAttestationUnavailable))
  }
  let returned = @async.protect_from_cancel(async fn() {
    (delivery.return_observation)()
  }) catch {
    _ => false
  }
  if !(@local.retire_installed_effect_operation(physical, returned) is Ok(true)) {
    return Err(DirectRowReturn)
  }
  let (next, dispatch) = match disposition {
    Ok(@effect.Acquired((next, @host.DirectHttpSaved(dispatch)))) =>
      (next, dispatch)
    Ok(
      @effect.Acquired(
        (
          next,
          @host.DirectHttpUnsent(
            DirectEffectResource(
              CredentialExchangePhysical(RegisteredExchangePhysical),
            ) as issue,
          ),
        ),
      ),
    ) if attempted is Some(dispatch) => {
      // The durable dispatch has no terminal receipt. Close it before the
      // frontier considers another row, even when the transport proved no send.
      guard journal.matches_direct_effect_owned_plan(
        first,
        next.write,
        still_current,
      ) else {
        return Err(DirectRowNotSent(next, issue))
      }
      return journal.retain_direct_registered_http_unknown(
        store,
        next,
        dispatch,
        () => still_current(journal),
      )
    }
    Ok(@effect.Acquired((next, @host.DirectHttpUnsent(issue)))) =>
      return Err(DirectRowNotSent(next, issue))
    Ok(
      @effect.Acquired(
        (
          next,
          @host.DirectHttpUnknown(
            BodyByteLimit
            | BodyTransport(
              DirectEffectResource(
                CredentialExchangePhysical(RegisteredExchangePhysical),
              ),
            ),
          ),
        ),
      ),
    ) if journal.matches_direct_effect_owned_plan(
        first,
        next.write,
        still_current,
      ) => return Ok((next, @effect.ItemUnknown))
    Ok(@effect.Acquired((next, @host.DirectHttpUnknown(_)))) =>
      return Err(DirectRowNeedsReconciliation(Some(next)))
    Ok(_) => return Err(DirectRowNeedsReconciliation(None))
    Err(issue) => return Err(DirectRowJournal(issue))
  }
  let response = match
    journal.read_direct_registered_response(first, dispatch, row) {
    Ok(value) => value
    Err(issue) => return Err(DirectRowJournal(issue))
  }
  let outcome = match
    observe_registered_effect_projection((owner.project)(ordinal, response)) {
    Ok(Some(RegisteredTerminal(wire))) => Some(wire)
    Ok(Some(RegisteredConfirmation(confirmation))) => {
      guard delivery.confirmation_slot is Some(slot) else {
        return Err(DirectRowRequest(HostAttestationUnavailable))
      }
      let physical = match
        @local.borrow_installed_effect_operation(
          run,
          self._retained_prepared,
          first.request,
          self._retained_plan,
          member_index,
          true,
          slot,
          ordinal,
          confirmation.request.operation,
        ) {
        Ok(value) => value
        Err(issue) => return Err(DirectRowResource(issue))
      }
      let confirmed = delivery.confirm_direct_effect_response(
        operation,
        policy,
        first,
        invocation,
        row,
        response,
        confirmation,
        capture => {
          capture.matches_direct_effect_owned_plan(first, next.write, _ => {
            observe_current()
          })
        },
        charge_direct_registered_exchange(
          physical,
          @local.installed_effect_operation_extent_transfer(confirmation.extent),
          confirmation.exchange,
        ),
        stop,
        primitives,
      )
      let returned = @async.protect_from_cancel(async fn() {
        (delivery.return_observation)()
      }) catch {
        _ => false
      }
      guard @local.retire_installed_effect_operation(physical, returned)
        is Ok(true) else {
        return Err(DirectRowReturn)
      }
      match confirmed {
        Ok(value) => value
        Err(_) => return Err(DirectRowNeedsReconciliation(Some(next)))
      }
    }
    Ok(None) => None
    Err(issue) => return Err(DirectRowRequest(issue))
  }
  guard outcome is Some(outcome_wire) else {
    guard journal.matches_direct_effect_owned_plan(
      first,
      next.write,
      still_current,
    ) else {
      return Err(DirectRowNeedsReconciliation(Some(next)))
    }
    return journal.retain_direct_registered_http_unknown(
      store,
      next,
      dispatch,
      () => still_current(journal),
    )
  }
  journal
  .record_direct_registered_outcome(
    store,
    next,
    preview,
    {
      dispatch,
      locator: claim.locator,
      key: claim.key,
      member_index,
      row_index: ordinal,
      outcome_wire,
    },
    response,
    observe_current,
  )
  .map_err(issue => DirectRowJournal(issue))
  .bind(pair => {
    let (next, terminal) = pair
    match registered_effect_terminal_progress(terminal) {
      Some(state) => Ok((next, state))
      None => Err(DirectRowNeedsReconciliation(None))
    }
  })
}
