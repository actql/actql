///|
/// Borrow the original response from the current Journal transaction.
fn read_client_effect_response_record(
  database : @sqlite.Database,
  request : @host.ClientRequestIdentity,
  dispatch_cid : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@host.ClientEffectJournalResponse?, NativeClientRunJournalIssue] {
  let read_original = match reads {
    None =>
      (table, key, bound) => database.read_with_body_limit(table, key, bound)
    Some(access) if physical_equal(database, access.database) =>
      access.read_bounded
    Some(_) => return Err(Physical(@sqlite.Collision))
  }
  fn read(
    table : String,
    key : String,
    bound : Int64,
  ) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
    match read_original(table, key, bound) {
      Ok(row) => Ok(Some({ key, body: row.body, revision: row.revision, }))
      Err(@sqlite.NotFound) => Ok(None)
      Err(@sqlite.BodyTooLarge) => Err(CustodyLost)
      Err(issue) => Err(Physical(issue))
    }
  }
  @host.read_client_effect_saved_response(
    request,
    dispatch_cid,
    native_client_effect_storage_profile.response_bytes,
    native_client_effect_storage_profile.receipt,
    read,
    CustodyLost,
  )
}

///|
fn require_client_effect_response_binding(
  record : NativeClientRunRecord,
  dispatch : @effect.EffectLedgerEntry,
  response : @host.ClientEffectJournalResponse,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if response.protocol.matches_original_dispatch(
      record.request,
      record.checkpoint,
      dispatch,
    ) {
    Ok(())
  } else {
    Err(CustodyLost)
  }
}

///|
fn require_saved_effect_terminal_response(
  record : NativeClientRunRecord,
  head : @effect.EffectLedgerEntry,
  dispatch : @effect.EffectLedgerEntry,
  key : @effect.EffectDispatchKey,
  response : @host.ClientEffectJournalResponse,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  receipt : @publication.PublicationContract,
  max_response_bytes : Int32,
  limits : @checkpoint.WireLimits,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard @effect.effect_ledger_entry_state_code(dispatch) == 1 &&
    dispatch.logical_request_scope_cid == head.logical_request_scope_cid &&
    dispatch.logical_item_locator_cid == head.logical_item_locator_cid &&
    dispatch.attempt_sequence == head.attempt_sequence &&
    dispatch.dispatch_key_cid == head.dispatch_key_cid &&
    dispatch.canonical_request_cid == head.canonical_request_cid &&
    dispatch.original_membership_cid == head.original_membership_cid &&
    @effect.effect_dispatch_key_cid(key) == head.dispatch_key_cid &&
    @publication.effect_row_outcome_receipt_member_identity(receipt) ==
    Some(head.original_membership_cid) else {
    return Err(CustodyLost)
  }
  require_client_effect_response_binding(record, dispatch, response).bind(_ => {
    response
    .admit_terminal_receipt(
      preview,
      member_index,
      row_index,
      dispatch.cid,
      receipt,
      max_response_bytes,
      limits,
    )
    .map_err(_ => Checkpoint(InvalidMaterial))
  })
}

///|
/// Extend the existing witness with original saved-response identities. An
/// unsaved original keeps its exact previous witness bytes. Losing even both
/// response rows cannot turn saved history into an unsent or empty response.
fn effect_ledger_custody_with_responses(
  database : @sqlite.Database,
  record : NativeClientRunRecord,
  reads~ : NativeClientJournalReadAccess? = None,
  retain~ : ((@host.ClientEffectLedgerProgress) -> Unit)? = None,
) -> Result[(Bytes, Int64), NativeClientRunJournalIssue] {
  guard native_effect_witness_checkpoint(record) is Some(checkpoint) else {
    return Err(CustodyLost)
  }
  @host.client_effect_ledger_witness(
    record.request,
    record.definition,
    checkpoint,
    entry => {
      read_client_effect_response_record(
        database,
        record.request,
        entry.cid,
        reads~,
      ).bind(saved => {
        match saved {
          None => Ok(None)
          Some(response) =>
            require_client_effect_response_binding(record, entry, response).map(_ => {
                Some(response.metadata)
              },
            )
        }
      })
    },
    entry => read_client_effect_receipt(database, entry, reads~),
    CustodyLost,
    retain~,
  )
}

///|
/// Validate an opaque original dispatch handle while the existing journal
/// transaction is held. This is observation custody, never a new send permit.
fn NativeClientRunJournal::require_effect_dispatch_locked(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  reads~ : NativeClientJournalReadAccess? = None,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if !physical_equal(self, dispatch.journal) ||
    @effect.effect_ledger_entry_state_code(dispatch.dispatching) != 1 {
    return Err(Checkpoint(InvalidMaterial))
  }
  let record = match self.retained(dispatch.request, reads~, ledger_write~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  confirm_effect_dispatch_original(dispatch, record, ledger_write~)
}

///|
// Both the owned dispatch and its same-transaction Submission lookup validate
// the same dispatch against the actual Run they just admitted.
fn confirm_effect_dispatch_original(
  dispatch : NativeClientEffectDispatchClaim,
  record : NativeClientRunRecord,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  guard @host.client_request_identity_relation(dispatch.request, record.request)
    is SameRequest &&
    dispatch.dispatching.state is @effect.Dispatching else {
    return Err(CustodyLost)
  }
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint_cid == dispatch.checkpoint_cid &&
    checkpoint.resolution_cid == Some(dispatch.resolution_cid) &&
    (match ledger_write {
      Some(write) =>
        write.progress is Some(progress) &&
        progress.contains_dispatch(dispatch.dispatching)
      None =>
        checkpoint.effect_ledger.any(entry => {
          entry.cid == dispatch.dispatching.cid &&
          entry.wire == dispatch.dispatching.wire
        })
    }) else {
    return Err(CustodyLost)
  }
  Ok(record)
}

///|
/// Preserve an observed original response even after cancellation, authority
/// loss or lease expiry. The exact response pair and original Run witness commit
/// in the same durable transaction. A lost commit reply returns no success;
/// retry retains these bytes and cannot dispatch or classify an Effect.
pub fn NativeClientRunJournal::record_effect_row_response(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  response : @journal.NativeEffectSavedResponse,
  max_response_bytes : Int32,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self.record_effect_row_response_with_operations(
    dispatch,
    response,
    max_response_bytes,
    standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::record_effect_row_response_with_operations(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  response : @journal.NativeEffectSavedResponse,
  max_response_bytes : Int32,
  operations : NativeClientJournalOperationAccess,
  retain_staged~ : (@host.ClientJournalPhysicalWritePlan) -> Unit = _ => (),
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard physical_equal(self.database, operations.reads.database) else {
    return Err(CustodyLost)
  }
  if !physical_equal(self, dispatch.journal) {
    return Err(Checkpoint(InvalidMaterial))
  }
  if max_response_bytes < 1 ||
    max_response_bytes > native_client_effect_storage_profile.response_bytes {
    return Err(CapacityExceeded)
  }
  if response.body.length() > max_response_bytes {
    return Err(Physical(@sqlite.BodyTooLarge))
  }
  let reads = Some(operations.reads)
  self.with_effect_ledger_write(
    dispatch.ledger_tip,
    dispatch.dispatching.logical_item_locator_cid,
    operations,
    write => {
      let ledger_write = Some(write)
      let record = match
        self.require_effect_dispatch_locked(dispatch, reads~, ledger_write~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard native_effect_witness_checkpoint(record) is Some(checkpoint) else {
        return Err(CustodyLost)
      }
      let key = @host.client_request_scope_cid(record.request)
      guard write.original is Some(original) &&
        write.progress is Some(progress) &&
        write.custody is Some(custody) else {
        return Err(CustodyLost)
      }
      let row : @host.ClientJournalPhysicalRow = {
        key,
        revision: original.revision,
        body: original.body,
      }
      let (run, _, _, _, _) = match
        @host.decode_native_client_run_journal_row_with_checkpoint_companion(
          row.body,
          Some((record.request, record.definition)),
          before_construction=operations.reads.before_run_decode,
        ) {
        Ok(value) => value
        Err(_) => return Err(CustodyLost)
      }
      fn read(
        table,
        key,
        bound,
      ) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
        match (operations.reads.read_bounded)(table, key, bound) {
          Ok(value) =>
            Ok(Some({ key, revision: value.revision, body: value.body, }))
          Err(@sqlite.NotFound) => Ok(None)
          Err(issue) => Err(Physical(issue))
        }
      }
      let fund = submitted_encode_construction(self.database, operations)
      let plan = match
        @host.prepare_client_checkpoint_effect_http_response(
          row,
          run,
          checkpoint,
          [dispatch.dispatching],
          response.credential_use_cid,
          response.status_code,
          response.body,
          read,
          (bytes, nodes, depth) => {
            guard prepare_native_effect_ledger_progress(
                run_metadata_construction(self.database, reads),
                write.count,
                0,
                1,
              )
              is Ok(_) else {
              return Err(@host.CapacityExceeded)
            }
            match fund {
              Some(before) => before(bytes, nodes, depth)
              None => Ok(())
            }
          },
          progress=Some(
            (progress, { key, body: custody.body, revision: custody.revision, }),
          ),
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Ok(())
        Err(@host.DispatchRead(issue)) => return Err(issue)
        Err(@host.DispatchPlanRefused(@host.EffectDispatchCapacity)) =>
          return Err(CapacityExceeded)
        Err(_) => return Err(Checkpoint(InvalidMaterial))
      }
      let before = match
        self.read_run_before_save(record, reads, ledger_write~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self
      .stage_checkpoint_effect_http_response(
        record,
        before,
        plan,
        operations,
        write,
        dispatch.dispatching,
      )
      .map(_ => retain_staged(plan))
    },
  )
}

///|
/// The original Native transaction owns the Run save and cache invalidation.
/// The common plan supplies the immutable response pair and exact witness.
fn NativeClientRunJournal::stage_checkpoint_effect_http_response(
  self : Self,
  record : NativeClientRunRecord,
  before : NativeClientRunRecord,
  plan : @host.ClientJournalPhysicalWritePlan,
  operations : NativeClientJournalOperationAccess,
  write : NativeEffectLedgerWrite,
  dispatch : @effect.EffectLedgerEntry,
) -> Result[Unit, NativeClientRunJournalIssue] {
  // This transaction admitted the independent before-image, and no
  // mutation has run since. Only the successor needs another observation.
  guard plan.exact_replacement is Some(witness) &&
    write.custody is Some(prior) &&
    witness.original.namespace_name == "client_effect_custody" &&
    witness.original.row.key == @host.client_request_scope_cid(record.request) &&
    witness.original.row.revision == prior.revision &&
    witness.original.row.body == prior.body &&
    witness.revision == prior.revision + 1L else {
    return Err(CustodyLost)
  }
  fn same(
    original : @host.ClientJournalPhysicalExactRow,
  ) -> Result[Bool, NativeClientRunJournalIssue] {
    let { namespace_name, row, } = original
    (operations.matches_row)(namespace_name, row).map_err(issue => {
      Physical(issue)
    })
  }
  // The Run was admitted in this Write before staging the response and
  // witness. Save it through the ordinary Run CAS and successor checks.
  fn stage(
    change : @host.ClientJournalPhysicalMutation,
  ) -> Result[Bool, NativeClientRunJournalIssue] {
    let namespace_name = change.target.namespace_name
    if namespace_name == "client_runs" {
      return Ok(change.expected_revision == Some(record.revision))
    }
    guard change.expected_revision is None else { return Err(CustodyLost) }
    match apply_client_journal_mutation(self.database, change, operations) {
      Ok(_) => Ok(true)
      Err(@sqlite.Collision) => Ok(false)
      Err(issue) => Err(Physical(issue))
    }
  }
  for original in plan.guards {
    match same(original) {
      Ok(true) => ()
      Ok(false) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  }
  @host.stage_client_journal_mutations(plan.mutations, stage, same, CustodyLost).bind(_ => {
      // Check the staged pair, including its raw body digest, before the
      // conditional witness replacement. Never adopt a partial observation.
      match
        read_client_effect_response_record(
          self.database,
          record.request,
          dispatch.cid,
          reads=Some(operations.reads),
        ) {
        Ok(Some(saved)) if write.progress is Some(progress) &&
          progress.confirms_response(dispatch, saved.metadata) => ()
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let observed = witness.original
      match
        compare_exchange_client_journal_value(
          self.database,
          observed.namespace_name,
          observed.row.key,
          observed.row.revision,
          witness.body,
          operations,
        ) {
        Ok(_) =>
          self
          .save_observed_run(
            record,
            before,
            operations,
            ledger_write=Some(write),
          )
          .map(_ => ())
        Err(issue) => Err(Physical(issue))
      }
    },
  )
}

///|
/// Read the original saved response under current evidence authority, including
/// after a lease expires. The original dispatch handle and independent witness
/// must still match. Reading never renews approval, sends or changes Run state.
pub fn NativeClientRunJournal::effect_row_response(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  current : () -> Bool,
  max_response_bytes : Int32,
) -> Result[@journal.NativeEffectSavedResponse?, NativeClientRunJournalIssue] {
  self.read_effect_row_response(dispatch, current, max_response_bytes)
}

///|
priv enum NativeEffectResponseRead {
  BorrowedResponseRead(NativeClientJournalReadAccess)
  OwnedResponseRead(NativeClientJournalOperationAccess)
}

///|
// The response and terminal receipt use the same original dispatch admission.
// A caller that already owns the SQL snapshot keeps its existing return path.
fn[T] NativeClientRunJournal::with_effect_dispatch_read(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  access : NativeEffectResponseRead,
  read : (
    NativeClientRunRecord,
    @host.ClientEffectLedgerProgress?,
    NativeClientJournalReadAccess?,
  ) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeClientRunJournalIssue] {
  match access {
    BorrowedResponseRead(reads) => {
      guard physical_equal(self.database, reads.database) else {
        return Err(CustodyLost)
      }
      self
      .require_effect_dispatch_locked(dispatch, reads=Some(reads))
      .bind(record => read(record, None, Some(reads)))
    }
    OwnedResponseRead(operations) => {
      guard physical_equal(self.database, operations.reads.database) else {
        return Err(CustodyLost)
      }
      let reads = Some(operations.reads)
      self.with_effect_ledger_write(
        dispatch.ledger_tip,
        dispatch.dispatching.logical_item_locator_cid,
        operations,
        write => {
          self
          .require_effect_dispatch_locked(
            dispatch,
            reads~,
            ledger_write=Some(write),
          )
          .bind(record => read(record, write.progress, reads))
        },
      )
    }
  }
}

///|
/// With original read access, join the caller's open SQLite snapshot.
/// The caller must already have restored custody and owns returning the Read.
fn NativeClientRunJournal::read_effect_row_response(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  current : () -> Bool,
  max_response_bytes : Int32,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@journal.NativeEffectSavedResponse?, NativeClientRunJournalIssue] {
  let access = match reads {
    Some(reads) => BorrowedResponseRead(reads)
    None => OwnedResponseRead(standalone_journal_access(self.database))
  }
  self
  .read_original_effect_row_response(
    dispatch, current, max_response_bytes, access,
  )
  .bind(saved => {
    match saved {
      None => Ok(None)
      Some(response) =>
        client_effect_saved_http_response(response).map(value => Some(value))
    }
  })
}

///|
/// Copy only the bounded physical bytes before returning the Journal Read.
fn client_effect_saved_http_response(
  response : @host.ClientEffectJournalResponse,
) -> Result[@journal.NativeEffectSavedResponse, NativeClientRunJournalIssue] {
  match response.protocol {
    @host.HttpOriginal(credential_use_cid, status_code) =>
      Ok({
        credential_use_cid,
        status_code,
        body: Bytes::from_array(response.body.to_array()),
      })
    @host.FileOriginal(_) | @host.StoreOriginal(_) =>
      Err(Checkpoint(InvalidMaterial))
  }
}

///|
fn NativeClientRunJournal::read_original_effect_row_response(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  current : () -> Bool,
  max_response_bytes : Int32,
  access : NativeEffectResponseRead,
) -> Result[@host.ClientEffectJournalResponse?, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self, dispatch.journal) {
    return Err(Checkpoint(InvalidMaterial))
  }
  if max_response_bytes < 1 ||
    max_response_bytes > native_client_effect_storage_profile.response_bytes {
    return Err(CapacityExceeded)
  }
  self.with_effect_dispatch_read(dispatch, access, (_, progress, reads) => {
    let saved = match
      read_client_effect_response_record(
        self.database,
        dispatch.request,
        @effect.effect_ledger_entry_cid(dispatch.dispatching),
        reads~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if progress is Some(prefix) {
      let matches_prefix = match saved {
        Some(response) =>
          prefix.confirms_response(dispatch.dispatching, response.metadata)
        None => prefix.response_pending(dispatch.dispatching)
      }
      if !matches_prefix {
        return Err(CustodyLost)
      }
    }
    if saved is Some(response) && response.body.length() > max_response_bytes {
      return Err(Physical(@sqlite.BodyTooLarge))
    }
    if !current() {
      return Err(AuthorizationDenied)
    }
    Ok(saved)
  })
}

///|
pub(all) enum NativeClientEffectHttpObservation[Cause] {
  // The acknowledged response retains its original dispatch for receipt
  // projection and recording. It cannot authorize another send.
  EffectHttpResponseSaved(NativeClientEffectDispatchClaim)
  EffectHttpProvenUnsent(Cause)
  EffectHttpUncertain(@connector_io.HttpBodyReadIssue[Cause])
}

///|
type NativeEffectHttpObservationWrite = (
  NativeClientRunJournal,
  NativeClientJournalOperationAccess,
  (@host.ClientJournalPhysicalWritePlan) -> Unit,
) -> Result[Unit, NativeClientRunJournalIssue]

///|
// Only a newly admitted dispatch lends this pair, synchronously inside
// its Write. A retained row or Unknown cannot invoke grant retention.
priv struct NativeResumeEffectGrantDispatch {
  record : NativeClientRunRecord
  entry : @effect.EffectLedgerEntry
}

///|
type NativeResumeEffectGrantRetention = (
  NativeClientJournalOperationAccess,
  NativeResumeEffectGrantDispatch,
) -> Result[Unit, NativeClientRunJournalIssue]

///|
/// An unacknowledged reply Write can confirm its already durable response.
/// The original Read has returned. Neither this lookup nor its result
/// restores the resume claim or grants another send.
fn confirm_native_effect_response_commit(
  store : @publication_store.Store,
  database : @sqlite.Database,
  result : Result[Unit, NativeLocalInitialHostAttestationIssue],
  staged : @host.ClientJournalPhysicalWritePlan?,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  guard result is Err(unconfirmed) else { return result }
  let observation : @host.ClientJournalCommitObservation[
    Unit,
    Unit,
    Unit,
    NativeLocalInitialHostAttestationIssue,
  ] = match unconfirmed {
    HostAttestationJournal(
      JournalStepFailed(
        SqlStep(@sqlite.Commit, _)
        | ScopeStep(@sqlite.Commit, _, _),
        _,
      ),
    ) => @host.OutcomeUnknown(Some(()), None)
    _ => @host.Unavailable(unconfirmed)
  }
  guard @host.client_effect_response_commit_reobservation(observation, staged)
    is Some((_, original)) else {
    return result
  }
  let confirmed = store
    .observe_journal_plan_commit(database, original)
    .map_err(_ => unconfirmed)
  @host.finish_client_effect_response_commit_observation(confirmed, unconfirmed)
}

///|
/// Re-enter the existing dispatch Write for each call. The Journal decides
/// whether the original approved row is still eligible for its first send.
pub async fn[Cause] NativeLocalEffectResumeOriginal::drive_approved_effect_row_http(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  send : @host.ClientEffectHttpSend[Cause],
  max_response_bytes : Int32,
) -> Result[
  @effect.EffectSendClaim[
    NativeClientEffectHttpObservation[Cause],
    @effect.EffectLedgerEntry?,
  ],
  NativeLocalInitialHostAttestationIssue,
] {
  self.drive_approved_effect_row_http_with_resume_grant(
    preview, member_index, row_index, locator, key, basis, send, max_response_bytes,
  )
}

///|
/// Return to the original Journal after the physical response is available.
fn NativeLocalEffectResumeOriginal::effect_http_observation_writer(
  self : Self,
  controlled : NativeLocalStoreOperation?,
) -> ((NativeEffectHttpObservationWrite) -> Result[
  Unit,
  NativeLocalInitialHostAttestationIssue,
])? {
  guard self.subject is Some(SavedSigningSubject(read)) else { return None }
  let capture = read.owner.capture
  let store = read.owner.store
  Some(write => {
    let mut staged = None
    let result = self.with_approved_effect_read(
      () => {
        capture
        .with_original_journal_queries((host, queries) => {
          write(host.journal, queries.operation_access(), plan => {
            staged = Some(plan)
          }).map_err(issue => Journal(issue))
        })
        .map_err(issue => {
          match issue {
            Journal(cause) => HostAttestationJournal(cause)
            _ => HostAttestationOriginal(issue)
          }
        })
      },
      controlled?,
    )
    confirm_native_effect_response_commit(
      store,
      self.host.database,
      result,
      staged,
    )
  })
}

///|
fn NativeLocalEffectResumeOriginal::effect_http_unknown_continuation(
  self : Self,
  locator : @effect.LogicalItemLocator,
) -> (String, @checkpoint.ResumeClaim, @effect.LogicalItemLocator)? {
  match (self.subject, self.action) {
    (Some(SavedSigningSubject(_)), Some(Claimed(claim))) =>
      Some((claim.intent_id, claim.claim, locator))
    _ => None
  }
}

///|
fn write_native_effect_http_unknown(
  dispatch : NativeClientEffectDispatchClaim,
  abandon : (String, @checkpoint.ResumeClaim, @effect.LogicalItemLocator)?,
  complete_only_if_cancelled~ : Bool = false,
) -> NativeEffectHttpObservationWrite {
  (journal, operations, _) => {
    let abandoned = match abandon {
      None => None
      Some((intent, claim, locator)) => {
        guard @values.epoch_milliseconds_timestamp(
            @env.now().reinterpret_as_int64(),
          )
          is Some(at) else {
          return Err(Encoding)
        }
        Some((intent, claim, locator, at))
      }
    }
    journal
    .record_effect_row_unknown_with_operations(
      dispatch,
      operations,
      complete_only_if_cancelled~,
      abandoned?,
    )
    .map(_ => ())
  }
}

///|
async fn[Cause] NativeLocalEffectResumeOriginal::drive_approved_effect_row_http_with_resume_grant(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  send : @host.ClientEffectHttpSend[Cause],
  max_response_bytes : Int32,
  retain_resume_grant? : NativeResumeEffectGrantRetention,
  controlled? : NativeLocalStoreOperation,
  complete_only_if_cancelled~ : Bool = false,
) -> Result[
  @effect.EffectSendClaim[
    NativeClientEffectHttpObservation[Cause],
    @effect.EffectLedgerEntry?,
  ],
  NativeLocalInitialHostAttestationIssue,
] {
  run_native_effect_http_with_journal(
    () => {
      self.with_approved_effect_read(
        () => {
          self.dispatch_row_with_resume_grant(
            preview,
            member_index,
            row_index,
            locator,
            key,
            basis,
            retain_resume_grant?,
          )
        },
        controlled?,
      )
    },
    send,
    max_response_bytes,
    issue => HostAttestationJournal(issue),
    retain_observation=self.effect_http_observation_writer(controlled),
    abandon=self.effect_http_unknown_continuation(locator),
    complete_only_if_cancelled~,
  )
}

///|
/// The physical port supplies evidence under current destination and
/// credential authority. The original dispatch Write is closed before
/// calling it, and only an acknowledged fresh dispatch enters the port.
async fn[Cause, Issue] run_native_effect_http_with_journal(
  acquire : () -> Result[NativeClientEffectRowDispatchAction, Issue],
  send : @host.ClientEffectHttpSend[Cause],
  max_response_bytes : Int32,
  journal_issue : (NativeClientRunJournalIssue) -> Issue,
  retain_observation~ : ((NativeEffectHttpObservationWrite) -> Result[
    Unit,
    Issue,
  ])? = None,
  abandon~ : (String, @checkpoint.ResumeClaim, @effect.LogicalItemLocator)? = None,
  complete_only_if_cancelled~ : Bool = false,
) -> Result[
  @effect.EffectSendClaim[
    NativeClientEffectHttpObservation[Cause],
    @effect.EffectLedgerEntry?,
  ],
  Issue,
] {
  fn record(
    dispatch : NativeClientEffectDispatchClaim,
    write : NativeEffectHttpObservationWrite,
  ) -> Result[Unit, Issue] {
    match retain_observation {
      Some(retain) => retain(write)
      None =>
        write(
          dispatch.journal,
          standalone_journal_access(dispatch.journal.database),
          _ => (),
        ).map_err(journal_issue)
    }
  }
  @host.drive_client_effect_http_once(
    () => {
      acquire().map(action => {
        match action {
          DispatchRecorded(dispatch) => @effect.Acquired(dispatch)
          OriginalRowRetained(entry) => @effect.Retained(Some(entry))
          NoSend => @effect.Retained(None)
        }
      })
    },
    dispatch => dispatch.dispatching,
    send,
    max_response_bytes,
    journal_issue(CapacityExceeded),
    (dispatch, response) => {
      let saved : @journal.NativeEffectSavedResponse = {
        credential_use_cid: response.use_cid,
        status_code: response.response.status,
        body: response.response.body,
      }
      record(dispatch, (journal, operations, retain_staged) => {
        journal.record_effect_row_response_with_operations(
          dispatch,
          saved,
          max_response_bytes,
          operations,
          retain_staged~,
        )
      }).map(_ => EffectHttpResponseSaved(dispatch))
    },
    (_, cause) => EffectHttpProvenUnsent(cause),
    dispatch => {
      record(
        dispatch,
        write_native_effect_http_unknown(
          dispatch,
          abandon,
          complete_only_if_cancelled~,
        ),
      )
    },
    (_, cause) => EffectHttpUncertain(cause),
  )
}
