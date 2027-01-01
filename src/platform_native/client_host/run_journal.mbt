///|
// The exact compiler correspondence. It contains no current Account, saved
// row or permission and can travel with a temporarily returned Read.
priv struct NativePreparedRunBinding {
  prepared : @host.PreparedClientProgram
  compiled : @host.ClientCompiledRun
  definition_cid : String
  program_cid : String
  parameters_cid : String
}

///|
/// Physical rows for the existing Client request/start Owner. A retained
/// admission is not an execution continuation. The caller owns format
/// inspection, fresh bootstrap, current authorization and database cleanup.
struct NativeClientRunJournal {
  database : @sqlite.Database
  max_records : Int32
  max_retained_intent_bytes : Int64
  mut authorization_observer : ((String, String, String) -> Unit)?
  mut accepted_observer : ((String, String, String, String) -> Unit)?
  mut cleanup_observer : ((
    String,
    String,
    String,
    @resources.LedgerLimits,
    @resources.LedgerUsage,
  ) -> Unit)?
  mut fenced : Bool
  // Same actual Database format; only acknowledged maintenance advances it.
  mut append_schema : Int32
  mut observed_evidence_schema : Int32?
  // Physical transaction ownership only; this is not a Run control revision.
  mut operation_active : Bool
  mut transaction_active : Bool
  // Fully admitted selected target of the closed public command. Internal
  // trusted reads consume it until a relevant mutation/failure or command end.
  mut operation_record : NativeClientRunRecord?
  // Same selected Submission and Run relationship for this closed command.
  // Relevant row mutation, failure and operation end retire the typed pair.
  mut operation_submission : (
    NativeClientSubmittedIntentRecord,
    NativeClientRunRecord?,
  )?
  // The SQLite snapshot that admitted both slots for Checkpoint projection.
  mut operation_checkpoint_version : (UInt32, Int64)?
  // The acknowledged prefix borrowed by this exact Effect transaction.
  mut effect_ledger_operation : (
    Ref[NativeEffectLedgerTip?],
    NativeEffectLedgerTip?,
  )?
  mut admitted_record : @host.ClientJournalRunRowObservation[
    NativeClientRunRecord,
  ]?
  mut admitted_run_decode : NativeLocalRunDecodeLoan?
  // Immutable header/compiler DATA for this operation, not a retained row or
  // authority. New revisions still admit the outer row and changed metadata.
  mut operation_run_identity : (
    String,
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
    NativeClientStoredRunObservation?,
  )?
  // Pure immutable compilation correspondence, not row custody or permission.
  // Own row revisions do not change it; operation failure/end retires it.
  mut operation_prepared_binding : NativePreparedRunBinding?
  admitted_publications : Array[
    (String, Array[@publication.CapturedEffectDependencyBody]),
  ]
  // Read-only lookup may join this journal's own publication fence. Mutating
  // nested operations still fail instead of acquiring another transaction.
  mut publication_read_locked : Bool
  mut admitted_adoption : @host.ClientLocalAdoptionCurrentObservation[
    @sqlite.Database,
  ]?
}

///|
pub(all) enum NativeLocalRuntimeBindingIssue {
  EnvironmentMismatch
  CapacityPolicyMismatch
  SourceOriginalChanged
  InstalledAssetsMismatch
}

///|
pub(all) enum NativeClientRunJournalIssue {
  RuntimeBinding(NativeLocalRuntimeBindingIssue)
  CustodyLost
  CapacityExceeded
  AuthorizationDenied
  ChangedIntent
  ForeignRun
  Fenced
  JournalStepFailed(
    NativeClientJournalStepFailure,
    NativeClientRunJournalIssue?,
  )
  Encoding
  Physical(@sqlite.NativeSqliteIssue)
  Start(@host.ClientRunStartIssue)
  Epoch(NativeClientEpochIssue)
  InvalidSubmission
  RequestCancelled
  SubmissionReferenceUsed
  NamedSubmission(@host.ClientSubmittedNameIssue)
  SubmissionEpochRejected(@scope.SubmissionEpochValidity)
  UnsupportedPreparation
  MissingEffectMaterialOriginal
  ChangedEffectMaterialOriginal
  PublicationPolicy(@checked.LocalDependencyBodyIssue)
  Checkpoint(NativeClientCheckpointIssue)
  CancellationIdentity(@host.ClientCancellationIdentityIssue)
  CancellationOperation(@host.ClientCancellationOperationIssue)
  PublicationObservation(@publication_store.NativePublicationStoreIssue)
  ExplanationProjection(@host.ClientRetainedExplanationIssue)
  RunIdIndexIncomplete
  SourceAccountDenied
}

///|
pub fn NativeClientRunJournalIssue::requires_transaction_reconciliation(
  self : Self,
) -> Bool {
  match self {
    JournalStepFailed(step, _) => step.requires_reconciliation()
    Epoch(issue) => issue.requires_transaction_reconciliation()
    _ => false
  }
}

///|
struct NativeClientRunRecord {
  request : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
  dispatch_reserved : Bool
  physical_start_claimed : Bool
  cancellation_head : @host.ClientAcceptedCancellationHead?
  publication_binding : String?
  publication_policy_originals : String?
  effect_material_originals : String?
  task_materials_cid : String?
  source_progress : String?
  local_run_policy_originals : String?
  run_observation_originals : String?
  observation_original : NativeClientStoredRunObservation?
  debug_park : @host.ClientDebugPark?
  revision : Int64
  checkpoint : NativeClientCheckpointRecord?
  checkpoint_companion : Bool
}

///|
pub enum NativeClientRunLookup {
  // No retained record is not evidence of non-execution or resend permission.
  UnresolvedHistory
  Retained(NativeClientRunRecord)
}

///|
pub fn native_client_run_definition(
  record : NativeClientRunRecord,
) -> @publication.PublicationContract {
  record.definition
}

///|
pub fn native_client_run_record_revision(
  record : NativeClientRunRecord,
) -> Int64 {
  record.revision
}

///|
fn NativeClientRunRecord::cancellation_requested(self : Self) -> Bool {
  self.cancellation_head is Some(_)
}

///|
fn run_record_body(
  record : NativeClientRunRecord,
  progress~ : @host.ClientEffectLedgerProgress? = None,
  before_companion_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    @host.ClientJournalEncodingIssue,
  ])? = None,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  native_timing_count(45)
  let checkpoint = match record.checkpoint {
    Some(value) => {
      let encoded = if record.checkpoint_companion {
        match
          prepare_native_effect_checkpoint_companion_body(
            value, before_companion_construction,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        @host.client_checkpoint_journal_companion_row_body(value, progress~).map_err(_ => {
            NativeClientCheckpointIssue::InvalidMaterial
          },
        )
      } else {
        checkpoint_record_body(value)
      }
      match encoded {
        Ok(body) => Some(body)
        Err(_) => return Err(Encoding)
      }
    }
    None => None
  }
  @host.client_run_journal_row_body(
    record.journal_encoding(checkpoint),
    local_run_policy_originals=record.local_run_policy_originals,
    run_observation_originals=record.run_observation_originals,
    checkpoint_companion=record.checkpoint_companion,
    before_construction~,
  ).map_err(issue => {
    match issue {
      Encoding => Encoding
      CapacityExceeded => CapacityExceeded
    }
  })
}

///|
fn NativeClientRunRecord::journal_encoding(
  self : Self,
  checkpoint : String?,
) -> @host.ClientRunJournalEncoding {
  {
    request: self.request,
    definition: self.definition,
    dispatch_reserved: self.dispatch_reserved,
    physical_start_claimed: self.physical_start_claimed,
    cancellation_head: self.cancellation_head,
    publication_binding: self.publication_binding,
    publication_policy_originals: self.publication_policy_originals,
    effect_material_originals: self.effect_material_originals,
    task_materials_cid: self.task_materials_cid,
    source_progress: self.source_progress,
    checkpoint,
    debug_park: self.debug_park,
  }
}

///|
fn read_run_record(
  row : @sqlite.NativeJournalValue,
  companion_read~ : (@sqlite.Database, NativeClientJournalReadAccess?)? = None,
  legacy~ : NativeLegacyCancellationRead? = None,
  before_construction~ : ((@host.ClientRunJournalConstruction) -> Result[
    Unit,
    @host.ClientJournalDecodingIssue,
  ])? = None,
  before_metadata_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  read_run_record_in_mode(
    row,
    @host.ValidatePublication,
    companion_read~,
    legacy~,
    before_construction~,
    before_metadata_construction~,
  )
}

///|
// A small deferred comparison result, never a permission or retained Record.
priv enum RunPolicyRequestComparison {
  OriginalRequest
  ChangedOriginalIntent
  ForeignOriginalRequest
}

///|
fn read_run_record_in_mode(
  row : @sqlite.NativeJournalValue,
  mode : @host.ClientJournalRunRowPolicyValidation,
  journal~ : NativeClientRunJournal? = None,
  identity~ : (@host.ClientRequestIdentity, @publication.PublicationContract)? = None,
  observation~ : NativeClientStoredRunObservation? = None,
  companion_read~ : (@sqlite.Database, NativeClientJournalReadAccess?)? = None,
  legacy~ : NativeLegacyCancellationRead? = None,
  before_construction~ : ((@host.ClientRunJournalConstruction) -> Result[
    Unit,
    @host.ClientJournalDecodingIssue,
  ])? = None,
  before_metadata_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  native_timing_count(25)
  let decoded = @host.decode_native_client_run_journal_row_with_checkpoint_companion(
    row.body,
    identity,
    before_construction~,
  )
  let (
    decoded,
    local_run_policy_originals,
    run_observation_originals,
    checkpoint_companion,
    legacy_cancellation,
  ) = match decoded {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let request = decoded.request
  let definition = decoded.definition
  let cancellation_head = if legacy_cancellation is Some(true) {
    guard companion_read is Some((database, reads)) else {
      return Err(CustodyLost)
    }
    let original = match (legacy, journal) {
      (Some(value), _) if physical_equal(value.database, database) => value
      (None, Some(value)) if physical_equal(value.database, database) =>
        native_legacy_cancellation_read(database, value.max_records, reads)
      _ => return Err(CustodyLost)
    }
    match original.select(request, definition, row.revision) {
      Ok(head) => Some(head)
      Err(issue) => return Err(issue)
    }
  } else {
    decoded.cancellation_head
  }
  let physical_start_claimed = decoded.physical_start_claimed
  match mode {
    @host.ValidatePublication =>
      if decoded.publication_policy_originals is Some(wire) {
        let policies = match journal {
          None => read_run_policy_originals(wire)
          Some(original) => original.publication_originals(wire)
        }
        if policies is Err(_) {
          return Err(CustodyLost)
        }
      }
    @host.DeferPublicationWire => ()
  }
  if decoded.effect_material_originals is Some(wire) &&
    (
      decoded.task_materials_cid is Some(_) ||
      @host.client_effect_material_journal_locator_cid(
        wire,
        @host.client_request_scope_cid(request),
        @publication.publication_contract_identity(definition),
      )
      is None
    ) {
    return Err(CustodyLost)
  }
  let checkpoint = match decoded.checkpoint {
    None => None
    Some(wire) if checkpoint_companion => {
      guard companion_read is Some((database, reads)) else {
        return Err(CustodyLost)
      }
      match
        prepare_native_effect_checkpoint_companion_read(
          wire,
          run_metadata_construction(database, reads),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let scope = @host.client_request_scope_cid(request)
      match
        @host.decode_client_checkpoint_journal_companion_row(
          wire,
          definition,
          NativeClientRunJournalIssue::CustodyLost,
          (checkpoint, previous) => {
            read_native_client_effect_ledger_entry(
              database, scope, checkpoint, previous, reads,
            )
          },
        ) {
        Ok(value) => {
          // Native registered Effects use the original signed approval in
          // the companion. A completed cancellation also belongs to this
          // Run's earlier accepted cancellation Write.
          if value.state.status is @publication.Cancelled &&
            value.artifact.checkpoint.kind is @checkpoint.EffectSet &&
            value.resolution_cid is Some(_) &&
            value.effect_authorization is None &&
            !(cancellation_head is Some(head) &&
            head.observed_revision < row.revision) {
            return Err(CustodyLost)
          }
          Some(value)
        }
        Err(issue) => return Err(issue)
      }
    }
    Some(wire) => {
      let expired_review_marker = companion_read.map(owner => {
        artifact => {
          native_expired_effect_review_marker(owner.0, owner.1, artifact)
          is Ok(true)
        }
      })
      let cancelled_review = companion_read.map(owner => {
        () => {
          @host.confirm_client_unanswered_review_cancellation(
            decoded,
            row.revision,
            (table, key) => {
              client_journal_read(owner.0, table, key, reads=owner.1)
            },
            CustodyLost,
          )
        }
      })
      match
        read_checkpoint_record(
          wire,
          definition,
          expired_review_marker~,
          cancelled_review~,
        ) {
        Ok(value) => Some(value)
        Err(_) => return Err(CustodyLost)
      }
    }
  }
  let observation_original = match run_observation_originals {
    None => None
    Some(wire) => {
      let program = Some(@host.client_request_program_cid(request))
      match observation {
        Some(original) if original.matches(wire, definition, program) =>
          Some(original)
        _ =>
          match
            read_native_stored_run_observation(
              wire,
              definition,
              program,
              before_construction=before_metadata_construction,
            ) {
            Ok(original) => Some(original)
            Err(_) => return Err(CustodyLost)
          }
      }
    }
  }
  let record : NativeClientRunRecord = {
    request,
    definition,
    dispatch_reserved: decoded.dispatch_reserved,
    physical_start_claimed,
    cancellation_head,
    publication_binding: decoded.publication_binding,
    publication_policy_originals: decoded.publication_policy_originals,
    effect_material_originals: decoded.effect_material_originals,
    task_materials_cid: decoded.task_materials_cid,
    source_progress: decoded.source_progress,
    local_run_policy_originals,
    run_observation_originals,
    observation_original,
    debug_park: decoded.debug_park,
    revision: row.revision,
    checkpoint,
    checkpoint_companion,
  }
  if record.checkpoint is Some(_) && !physical_start_claimed {
    return Err(CustodyLost)
  }
  if record.checkpoint is Some(checkpoint) &&
    checkpoint.effect_ledger.any(entry => {
      @effect.effect_ledger_entry_scope_cid(entry) !=
      @host.client_request_scope_cid(request)
    }) {
    return Err(CustodyLost)
  }
  // The Common decoder already compared its complete canonical outer body
  // with this exact row. Every field above is copied from that admitted row;
  // the Native Checkpoint reader independently checked its nested wire too.
  // No callback or mutation intervenes, so reconstructing the same outer
  // JSON here adds no validation. Native Policy/Effect/observation checks above
  // remain distinct and mandatory.
  Ok(record)
}

///|
fn client_journal_scan(
  database : @sqlite.Database,
  table_name : String,
  cursor : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
  match scan_client_journal_value(database, table_name, cursor, reads) {
    Ok(row) =>
      Ok(Some({ key: row.key, body: row.body, revision: row.revision, }))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn client_journal_read(
  database : @sqlite.Database,
  table_name : String,
  key : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
  match read_client_journal_value(database, table_name, key, reads) {
    Ok(row) => Ok(Some({ key, body: row.body, revision: row.revision, }))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn run_journal_custody(
  database : @sqlite.Database,
  max_records : Int32,
  reads~ : NativeClientJournalReadAccess? = None,
  observe~ : ((String, NativeClientRunRecord) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[(Int32, Int64), NativeClientRunJournalIssue] {
  let legacy = native_legacy_cancellation_read(database, max_records, reads)
  let mut expected_entries = 0L
  let task_original : @host.ClientTaskMaterialsOriginal[Unit]? = None
  let inventory = @host.inspect_client_run_journal_inventory_with_task_original(
    max_records,
    (table, cursor) => {
      scan_native_cancellation_inventory(database, table, cursor, reads)
    },
    (table, key) => {
      read_native_cancellation_inventory(database, table, key, reads)
    },
    row => {
      let record = match
        read_run_record(
          { body: row.body, revision: row.revision, },
          companion_read=Some((database, reads)),
          legacy=Some(legacy),
          before_construction=run_decode_construction(database, reads),
          before_metadata_construction=run_metadata_construction(
            database, reads,
          ),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if row.key != @host.client_request_scope_cid(record.request) {
        return Err(CustodyLost)
      }
      let ledger = match
        confirm_effect_ledger_custody(database, record, reads~) {
        Ok(ledger) => ledger
        Err(issue) => return Err(issue)
      }
      if (record.checkpoint_companion || record.checkpoint is None) &&
        ledger is Some(entries) {
        expected_entries += entries.length().to_int64()
      }
      if observe is Some(visit) {
        match visit(row.key, record) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      Ok({
        request: record.request,
        definition: record.definition,
        checkpoint: ledger,
        cancellation_head: record.cancellation_head,
        task_materials_cid: match record.effect_material_originals {
          Some(wire) =>
            @host.client_effect_material_journal_locator_cid(
              wire,
              row.key,
              @publication.publication_contract_identity(record.definition),
            )
          None => record.task_materials_cid
        },
      })
    },
    () => Err(CustodyLost),
    CustodyLost,
    task_original,
    validate_cancellation_run=Some((row, identity) => {
      validate_native_cancellation_inventory_run(row, identity, legacy)
    }),
  )
  match inventory {
    Err(issue) => Err(issue)
    Ok(value) =>
      confirm_native_effect_ledger_entry_inventory(
        database, reads, expected_entries,
      ).map(_ => value)
  }
}

///|
fn confirm_task_material_original_custody(
  database : @sqlite.Database,
  record : NativeClientRunRecord,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match record.task_materials_cid {
    None => Ok(())
    Some(cid) =>
      @host.read_client_task_material_original(
        @host.client_request_scope_cid(record.request),
        cid,
        (table, key) => client_journal_read(database, table, key, reads~),
        CustodyLost,
      ).map(_ => ())
  }
}

///|
// Ordinary operations authenticate only their selected rows. This monotonic
// issuance anchor bounds append capacity without enumerating unrelated Runs.
// Its revision advances once with each issued record in the same transaction.
fn client_journal_issuance_anchor(
  database : @sqlite.Database,
  table_name : String,
  max_records : Int32,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[(Int32, Int64), NativeClientRunJournalIssue] {
  let row = match
    read_client_journal_value(database, table_name, "issued", reads) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  let count = match @host.client_journal_issuance_count(row.body, max_records) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  if row.revision != count.to_int64() {
    return Err(CustodyLost)
  }
  Ok((count, row.revision))
}

///|
pub fn open_native_client_run_journal(
  database : @sqlite.Database,
  max_records : Int32,
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[NativeClientRunJournal, NativeClientRunJournalIssue] {
  open_native_client_run_journal_with_reads(
    database,
    max_records,
    max_retained_intent_bytes~,
  )
}

///|
fn open_native_client_run_journal_with_reads(
  database : @sqlite.Database,
  max_records : Int32,
  reads~ : NativeClientJournalReadAccess? = None,
  max_retained_intent_bytes~ : Int64 = 67108864L,
) -> Result[NativeClientRunJournal, NativeClientRunJournalIssue] {
  if client_journal_transaction_fenced(database, reads) {
    return Err(Fenced)
  }
  if max_records < 1 || max_retained_intent_bytes < 0L {
    return Err(CapacityExceeded)
  }
  let append_schema = match
    client_journal_run_definition_schema(database, reads) {
    Ok(value) if value == 0 || value == 1 => value
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  match
    client_journal_issuance_anchor(
      database,
      "client_run_custody",
      max_records,
      reads~,
    ) {
    Ok(_) =>
      Ok({
        database,
        max_records,
        max_retained_intent_bytes,
        append_schema,
        observed_evidence_schema: None,
        fenced: false,
        publication_read_locked: false,
        transaction_active: false,
        operation_active: false,
        admitted_publications: [],
        operation_record: None,
        operation_submission: None,
        operation_checkpoint_version: None,
        effect_ledger_operation: None,
        admitted_record: None,
        admitted_run_decode: None,
        operation_run_identity: None,
        operation_prepared_binding: None,
        admitted_adoption: None,
        authorization_observer: None,
        accepted_observer: None,
        cleanup_observer: None,
      })
    Err(issue) => Err(issue)
  }
}

///|
fn[T] NativeClientRunJournal::transaction(
  self : NativeClientRunJournal,
  work : () -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeClientRunJournalIssue] {
  self.transaction_with_reads(work)
}

///|
// Inherited local/physical fences only. This neither begins a transaction nor
// claims that a later BEGIN will succeed. Pure command metadata can consume
// its already admitted originals without manufacturing another SQL snapshot.
fn NativeClientRunJournal::check_transaction_context(
  self : NativeClientRunJournal,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if self.fenced || client_journal_transaction_fenced(self.database, reads) {
    return Err(Fenced)
  }
  if self.publication_read_locked || self.transaction_active {
    return Err(Physical(@sqlite.Busy))
  }
  Ok(())
}

///|
fn[T] NativeClientRunJournal::transaction_with_reads(
  self : NativeClientRunJournal,
  work : () -> Result[T, NativeClientRunJournalIssue],
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[T, NativeClientRunJournalIssue] {
  self.transaction_with_commit_policy(work, reads~, return_refused_write=false)
}

///|
fn[T] NativeClientRunJournal::transaction_with_commit_policy(
  self : NativeClientRunJournal,
  work : () -> Result[T, NativeClientRunJournalIssue],
  reads~ : NativeClientJournalReadAccess? = None,
  return_refused_write~ : Bool,
  commit_successor~ : () -> @host.ClientJournalPhysicalWritePlan? = () => None,
) -> Result[T, NativeClientRunJournalIssue] {
  native_timing_begin(7)
  defer native_timing_end(7)
  match self.check_transaction_context(reads~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    client_journal_transaction_operation(self.database, JournalBegin, reads) {
    Ok(_) => ()
    Err(failure) => {
      if failure.requires_reconciliation() {
        self.invalidate_operation_record()
        self.fenced = true
        fence_client_journal_transactions(self.database, reads)
      }
      return Err(JournalStepFailed(failure, None))
    }
  }
  if !self.operation_active {
    self.admitted_publications.clear()
    self.invalidate_operation_record()
    self.admitted_adoption = None
  }
  self.transaction_active = true
  // The selected operation owns its target admission and local mutation
  // checks. A transaction is not a request to audit unrelated history.
  let result = work()
  self.transaction_active = false
  if !self.operation_active {
    self.admitted_publications.clear()
    self.invalidate_operation_record()
    self.admitted_adoption = None
  }
  match result {
    Ok(value) => {
      let commit = if commit_successor() is Some(plan) {
        JournalCommitForDelivery(plan)
      } else if return_refused_write {
        JournalCommitWithOriginalRollback
      } else {
        JournalCommit
      }
      match client_journal_transaction_operation(self.database, commit, reads) {
        Ok(_) => {
          // Existing opt-in diagnostic counters: 4/5 commit success/failure,
          // 6/7 rollback success/failure. None supplies a durable ACK.
          native_timing_count(4)
          Ok(value)
        }
        Err(failure) => {
          native_timing_count(5)
          if failure is CommitSuccessorObserved(_) {
            self.invalidate_operation_observations()
            return Err(JournalStepFailed(failure, None))
          }
          // A refused COMMIT can leave the original transaction active.
          // Only its acknowledged rollback lets this owner continue.
          let stop_failure : NativeClientRunJournalIssue? = if failure
            is CommitStillActive(observation) {
            match
              client_journal_transaction_operation(
                self.database,
                JournalRollback,
                reads,
              ) {
              Ok(_) => {
                native_timing_count(6)
                // The Source's checked preparation predates this control Write.
                // Discard only observations that could have covered its changes.
                self.invalidate_operation_observations()
                return Err(
                  JournalStepFailed(CommitRolledBack(observation), None),
                )
              }
              Err(stop) => {
                native_timing_count(7)
                Some(JournalStepFailed(stop, None))
              }
            }
          } else {
            None
          }
          self.invalidate_operation_record()
          self.fenced = true
          fence_client_journal_transactions(self.database, reads)
          Err(JournalStepFailed(failure, stop_failure))
        }
      }
    }
    Err(issue) => {
      // A failed mutation/observation cannot leave a typed target describing
      // uncommitted state available after its rollback or lost return.
      self.invalidate_operation_record()
      match
        client_journal_transaction_operation(
          self.database,
          JournalRollback,
          reads,
        ) {
        Ok(_) => {
          native_timing_count(6)
          Err(issue)
        }
        Err(failure) => {
          native_timing_count(7)
          self.fenced = true
          fence_client_journal_transactions(self.database, reads)
          Err(JournalStepFailed(failure, Some(issue)))
        }
      }
    }
  }
}

///|
fn NativeClientRunJournal::invalidate_operation_record(
  self : NativeClientRunJournal,
) -> Unit {
  self.invalidate_operation_observations()
  self.operation_prepared_binding = None
}

///|
fn NativeClientRunJournal::invalidate_operation_observations(
  self : NativeClientRunJournal,
) -> Unit {
  self.invalidate_operation_run()
  self.invalidate_operation_submission()
  self.observed_evidence_schema = None
}

///|
// A deferred Policy lookup may already have observed this exact row. Full
// admission can consume those immutable bytes instead of selecting them again.
// The same mutation/failure/end invalidation clears this existing row slot.
fn NativeClientRunJournal::operation_row(
  self : NativeClientRunJournal,
  key : String,
) -> @sqlite.NativeJournalValue? {
  if self.operation_active &&
    @host.select_client_journal_run_row(self.admitted_record, key) is Some(row) {
    Some({ body: row.body, revision: row.revision, })
  } else {
    None
  }
}

///|
// Reuse the admitted row in the unchanged operation or SQLite snapshot. A
// newly observed row must match its exact revision and bytes before reuse.
// Relevant mutation, failure and operation/transaction end invalidate the
// slot; a retained value supplies no physical cleanup acknowledgement.
fn NativeClientRunJournal::admit_retained_record(
  self : NativeClientRunJournal,
  key : String,
  row : @sqlite.NativeJournalValue,
  mode~ : @host.ClientJournalRunRowPolicyValidation = @host.ValidatePublication,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if @host.match_client_journal_run_row(
      self.admitted_record,
      self.transaction_active || self.operation_active,
      key,
      row.body,
      row.revision,
    )
    is Some(original) {
    if original.requires_publication_validation(mode) {
      if original.record.publication_policy_originals is Some(wire) {
        match self.publication_originals(wire) {
          Ok(_) => ()
          Err(_) => return Err(CustodyLost)
        }
      }
      self.admitted_record = Some(
        @host.client_journal_run_row_observation(
          key,
          original.body,
          original.revision,
          @host.ValidatePublication,
          original.record,
        ),
      )
    }
    if self.borrow_admitted_run_decode(reads) is Err(issue) {
      return Err(issue)
    }
    native_timing_count(36)
    return Ok(original.record)
  }
  let (identity, observation) = if self.transaction_active ||
    self.operation_active {
    match self.operation_run_identity {
      Some((original, request, definition, observation)) if original == key =>
        (Some((request, definition)), observation)
      _ => (None, None)
    }
  } else {
    (None, None)
  }
  let decode = () => {
    read_run_record_in_mode(
      row,
      mode,
      journal=Some(self),
      identity~,
      observation~,
      companion_read=Some((self.database, reads)),
      before_construction=run_decode_construction(self.database, reads),
      before_metadata_construction=run_metadata_construction(
        self.database,
        reads,
      ),
    )
  }
  let decoded = match reads {
    Some({ run_read_ownership: BorrowedRun(original), .. }) =>
      original.lend_run_decode(decode).map(pair => (pair.0, Some(pair.1)))
    _ => decode().map(value => (value, None))
  }
  let (record, decode_loan) = match decoded {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // A refreshed row can reuse the exact request, definition or parsed
  // observation. Their original quote includes the enclosing decode, so
  // keep that owner funded when any of these aliases actually survives.
  let inherited = match (identity, observation) {
    (Some((request, definition)), _) if physical_equal(request, record.request) ||
      physical_equal(definition, record.definition) => true
    (_, Some(old)) if record.observation_original is Some(current) &&
      physical_equal(old, current) => true
    _ => false
  }
  if inherited && self.admitted_run_decode is Some(_) {
    if self.transfer_admitted_run_decode_to_parent(reads) is Err(issue) {
      if decode_loan is Some(loan) {
        loan.retire()
      }
      return Err(issue)
    }
  }
  if self.transaction_active || self.operation_active {
    if self.admitted_run_decode is Some(_) {
      self.invalidate_cached_run_relationship()
    }
    self.replace_admitted_run(
      Some(
        @host.client_journal_run_row_observation(
          key,
          row.body,
          row.revision,
          mode,
          record,
        ),
      ),
      decode_loan,
    )
    self.operation_run_identity = Some(
      (key, record.request, record.definition, record.observation_original),
    )
  }
  if !(self.transaction_active || self.operation_active) &&
    decode_loan is Some(loan) {
    loan.retire()
  }
  Ok(record)
}

///|
fn NativeClientRunJournal::retained(
  self : NativeClientRunJournal,
  requested : @host.ClientRequestIdentity,
  reads~ : NativeClientJournalReadAccess? = None,
  observe_fresh_run~ : Bool = false,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[NativeClientRunRecord?, NativeClientRunJournalIssue] {
  self
  .retained_with_issuance(requested, reads~, observe_fresh_run~, ledger_write~)
  .map(value => value.0)
}

///|
// A currentness check consumes the Run inside the original Journal callback.
fn NativeClientRunJournal::retained_for_run_observation(
  self : Self,
  requested : @host.ClientRequestIdentity,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientRunRecord?, NativeClientRunJournalIssue] {
  let scoped = match reads.run_read_ownership {
    Parent(original) => { ..reads, run_read_ownership: BorrowedRun(original), }
    _ => reads
  }
  self.retained(requested, reads=Some(scoped))
}

///|
// A target miss and the following append share this actual issuance row in
// the caller's transaction. The coordinate never outlives this synchronous
// call and does not replace the final capacity check or original CAS.
fn NativeClientRunJournal::retained_with_issuance(
  self : NativeClientRunJournal,
  requested : @host.ClientRequestIdentity,
  reads~ : NativeClientJournalReadAccess? = None,
  observe_fresh_run~ : Bool = false,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[
  (NativeClientRunRecord?, (Int32, Int64)?),
  NativeClientRunJournalIssue,
] {
  if reads is Some(access) && !physical_equal(access.database, self.database) {
    return Err(Physical(@sqlite.Collision))
  }
  if self.fenced || client_journal_transaction_fenced(self.database, reads) {
    return Err(Fenced)
  }
  if ledger_write is None &&
    self.operation_active &&
    self.operation_record is Some(original) &&
    @host.client_request_scope_cid(requested) ==
    @host.client_request_scope_cid(original.request) {
    return match
      @host.client_request_identity_relation(requested, original.request) {
      SameRequest =>
        self.borrow_admitted_run_decode(reads).map(_ => (Some(original), None))
      ChangedIntent => Err(ChangedIntent)
      DifferentRequest => Err(CustodyLost)
    }
  }
  let issuance = match
    client_journal_issuance_anchor(
      self.database,
      "client_run_custody",
      self.max_records,
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = @host.client_request_scope_cid(requested)
  // A different connection can commit cancellation during File Work.
  // Reobserve the physical row. The normal admission can still reuse a
  // charged record when the key, revision and body all match that observation.
  let cached_row = match
    (
      ledger_write,
      observe_fresh_run,
      self.operation_row(key),
      reads.bind(access => access.match_run_row),
    ) {
    (None, false, row, _) => row
    (None, true, Some(row), Some(matches)) =>
      match matches({ key, revision: row.revision, body: row.body, }) {
        Ok(true) => Some(row)
        Ok(false) => None
        Err(issue) => return Err(Physical(issue))
      }
    _ => None
  }
  let row = match cached_row {
    Some(value) => value
    None =>
      match
        read_client_journal_value(self.database, "client_runs", key, reads) {
        Ok(value) => value
        Err(@sqlite.NotFound) => return Ok((None, Some(issuance)))
        Err(issue) => return Err(Physical(issue))
      }
  }
  let resumed = match (ledger_write, reads) {
    (Some(write), Some(access)) if self.transaction_active =>
      match write.reuse_prefix(key, row, access) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    (Some(_), _) => return Err(CustodyLost)
    (None, _) => None
  }
  let retained = match resumed {
    Some(original) => original
    None =>
      match self.admit_retained_record(key, row, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  match
    confirm_task_material_original_custody(self.database, retained, reads~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    confirm_effect_ledger_custody(
      self.database,
      retained,
      reads~,
      ledger_write~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match @host.client_request_identity_relation(requested, retained.request) {
    SameRequest => {
      if ledger_write is Some(write) {
        // A no-op observation can return the same admitted prefix on COMMIT.
        // A later Run CAS in this transaction replaces this tentative tip.
        write.staged = Some((retained, row.body))
      } else if self.operation_active {
        self.operation_record = Some(retained)
      }
      Ok((Some(retained), Some(issuance)))
    }
    ChangedIntent => Err(ChangedIntent)
    DifferentRequest => Err(CustodyLost)
  }
}

///|
fn extract_admitted_run_policy_wire(
  record : NativeClientRunRecord,
  requested : @host.ClientRequestIdentity,
) -> Result[(String?, RunPolicyRequestComparison), NativeClientRunJournalIssue] {
  let comparison = match
    @host.client_request_identity_relation(requested, record.request) {
    SameRequest => OriginalRequest
    ChangedIntent => ChangedOriginalIntent
    DifferentRequest => ForeignOriginalRequest
  }
  Ok((record.publication_policy_originals, comparison))
}

///|
// Select the original row or reuse its existing operation fact in the same
// transaction. Only lookup work consumes this private raw-wire extraction.
fn NativeClientRunJournal::retained_policy_wire(
  self : NativeClientRunJournal,
  requested : @host.ClientRequestIdentity,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[(String?, RunPolicyRequestComparison), NativeClientRunJournalIssue] {
  if reads is Some(access) && !physical_equal(access.database, self.database) {
    return Err(Physical(@sqlite.Collision))
  }
  if self.fenced || client_journal_transaction_fenced(self.database, reads) {
    return Err(Fenced)
  }
  if self.operation_active &&
    self.operation_record is Some(original) &&
    @host.client_request_scope_cid(requested) ==
    @host.client_request_scope_cid(original.request) {
    return self
      .borrow_admitted_run_decode(reads)
      .bind(_ => extract_admitted_run_policy_wire(original, requested))
  }
  let key = @host.client_request_scope_cid(requested)
  let row = match self.operation_row(key) {
    Some(value) => value
    None =>
      match
        read_client_journal_value(self.database, "client_runs", key, reads) {
        Ok(value) => value
        Err(@sqlite.NotFound) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
  }
  let record = match
    self.admit_retained_record(
      @host.client_request_scope_cid(requested),
      row,
      mode=@host.DeferPublicationWire,
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  extract_admitted_run_policy_wire(record, requested)
}

///|
pub fn NativeClientRunJournal::lookup(
  self : NativeClientRunJournal,
  requested : @host.ClientRequestIdentity,
  current_authorization : Bool,
) -> Result[NativeClientRunLookup, NativeClientRunJournalIssue] {
  self.lookup_with_reads(requested, current_authorization)
}

///|
fn NativeClientRunJournal::lookup_with_reads(
  self : NativeClientRunJournal,
  requested : @host.ClientRequestIdentity,
  current_authorization : Bool,
  reads~ : NativeClientJournalReadAccess? = None,
  observe_fresh_run~ : Bool = false,
) -> Result[NativeClientRunLookup, NativeClientRunJournalIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if observe_fresh_run {
    self.invalidate_cached_run_relationship()
  }
  let lookup = fn() -> Result[
    NativeClientRunLookup,
    NativeClientRunJournalIssue,
  ] {
    self
    .retained(requested, reads~, observe_fresh_run~)
    .map(record => {
      match record {
        Some(value) => Retained(value)
        None => UnresolvedHistory
      }
    })
  }
  // This closed operation already owns its original Read and selected facts.
  // A pure lookup must not manufacture another SQLite transaction/frame.
  let result = if self.publication_read_locked || self.operation_active {
    lookup()
  } else {
    self.transaction_with_reads(lookup, reads~)
  }
  if observe_fresh_run && !(result is Ok(Retained(_))) {
    self.invalidate_operation_run()
  }
  result
}

///|
/// Persist one checked Run binding and its independent issuance count in the
/// same transaction. Compilation and request intent are rechecked by Owners.
/// This method does not record Submission receipt or authorize physical work.
pub fn NativeClientRunJournal::bind_run(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  current_authorization : Bool,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  match
    self.validate_prepared_run_binding(request, prepared, compiled, definition) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.transaction(() => {
    self.bind_run_locked(
      request,
      definition,
      operations=standalone_journal_access(self.database),
    )
  })
}

///|
/// Both ordinary Run binding and original Submission acceptance use the same
/// checked compilation and definition owner; no alternate admission path.
fn validate_native_client_run_binding(
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[Unit, NativeClientRunJournalIssue] {
  native_timing_begin(21)
  defer native_timing_end(21)
  match
    @host.validate_client_run_binding(request, prepared, compiled, definition) {
    Ok(_) => Ok(())
    Err(ChangedIntent) => Err(ChangedIntent)
    Err(ForeignRun) => Err(ForeignRun)
  }
}

///|
// Only the unchanged pure join is retained. Callers still observe current
// authorization, actual rows and durable claims at their existing boundaries.
fn NativeClientRunJournal::validate_prepared_run_binding(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if self.fenced {
    self.operation_prepared_binding = None
    return Err(Fenced)
  }
  let program = @host.client_request_program_cid(request)
  let parameters = @host.client_request_parameters_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  if self.operation_active &&
    self.operation_prepared_binding is Some(binding) &&
    physical_equal(binding.prepared, prepared) &&
    physical_equal(binding.compiled, compiled) &&
    binding.definition_cid == definition_cid &&
    binding.program_cid == program &&
    binding.parameters_cid == parameters {
    return Ok(())
  }
  self.operation_prepared_binding = None
  match
    validate_native_client_run_binding(request, prepared, compiled, definition) {
    Err(issue) => Err(issue)
    Ok(_) => {
      if self.operation_active {
        self.operation_prepared_binding = Some({
          prepared,
          compiled,
          definition_cid,
          program_cid: program,
          parameters_cid: parameters,
        })
      }
      Ok(())
    }
  }
}

///|
/// The caller holds the existing journal transaction and has validated the
/// exact checked binding. This helper neither begins nor commits a transaction.
fn NativeClientRunJournal::bind_run_locked(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  run_observation_originals~ : String? = None,
  observation_original~ : NativeClientStoredRunObservation? = None,
  task_materials_cid~ : String? = None,
  publication_policy_originals~ : String? = None,
  inserted~ : Ref[Bool]? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if observation_original is Some(original) &&
    !(run_observation_originals is Some(wire) &&
    original.matches(
      wire,
      definition,
      Some(@host.client_request_program_cid(request)),
    )) {
    return Err(ForeignRun)
  }
  let reads = Some(operations.reads)
  let issuance = match self.retained_with_issuance(request, reads~) {
    Err(issue) => return Err(issue)
    Ok((Some(retained), _)) => {
      if @publication.publication_contract_identity(definition) !=
        @publication.publication_contract_identity(retained.definition) {
        return Err(ForeignRun)
      }
      return Ok(retained)
    }
    Ok((None, Some(original))) => original
    Ok((None, None)) => return Err(CustodyLost)
  }
  if self.append_schema != 1 {
    return Err(CustodyLost)
  }
  let (count, _) = issuance
  if count == self.max_records {
    return Err(CapacityExceeded)
  }
  let record : NativeClientRunRecord = {
    request,
    definition,
    dispatch_reserved: false,
    physical_start_claimed: false,
    cancellation_head: None,
    publication_binding: None,
    publication_policy_originals,
    effect_material_originals: None,
    task_materials_cid,
    source_progress: None,
    debug_park: None,
    local_run_policy_originals: None,
    run_observation_originals,
    observation_original,
    revision: 0L,
    checkpoint: None,
    checkpoint_companion: false,
  }
  native_timing_count(45)
  let append = match
    @host.prepare_client_run_journal_initial_append(
      request,
      definition,
      issuance,
      run_observation_originals~,
      task_materials_cid~,
      publication_policy_originals~,
      before_construction=submitted_encode_construction(
        self.database,
        operations,
      ),
    ) {
    Ok(value) => value
    Err(@host.Encoding) => return Err(Encoding)
    Err(@host.CapacityExceeded) => return Err(CapacityExceeded)
  }
  let (issued, run) = append.admission_writes()
  let revision = match
    apply_client_journal_mutation(self.database, issued.physical(), operations) {
    Ok(_) =>
      match
        apply_client_journal_mutation(self.database, run.physical(), operations) {
        Ok(value) => value
        Err(@sqlite.Collision) =>
          return Err(
            self.classify_run_definition_collision(request, definition, reads~),
          )
        Err(issue) => return Err(Physical(issue))
      }
    Err(issue) => return Err(Physical(issue))
  }
  if inserted is Some(flag) {
    flag.val = true
  }
  if self.transaction_active || self.operation_active {
    self.operation_run_identity = Some(
      (
        @host.client_request_scope_cid(request),
        request,
        definition,
        observation_original,
      ),
    )
  }
  Ok({ ..record, revision, })
}

///|
// The ordinary successful insert has already enforced uniqueness and needs no
// second lookup. Only its typed Collision selects the exact indexed candidate
// to preserve the original logical ForeignRun refusal. No history is scanned,
// no admission is retried and the surrounding transaction still rolls back.
fn NativeClientRunJournal::classify_run_definition_collision(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  reads~ : NativeClientJournalReadAccess? = None,
) -> NativeClientRunJournalIssue {
  if !self.transaction_active || self.append_schema != 1 {
    return CustodyLost
  }
  let definition_cid = @publication.publication_contract_identity(definition)
  let key = match
    client_journal_run_definition_key(self.database, definition_cid, reads) {
    Ok(Some(value)) => value
    Ok(None) => return Physical(@sqlite.Collision)
    Err(issue) => return Physical(issue)
  }
  let row = match
    read_client_journal_value(self.database, "client_runs", key, reads) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return CustodyLost
    Err(issue) => return Physical(issue)
  }
  let original = match self.admit_retained_record(key, row, reads~) {
    Ok(value) => value
    Err(issue) => return issue
  }
  if @host.client_request_scope_cid(original.request) != key ||
    @publication.publication_contract_identity(original.definition) !=
    definition_cid ||
    @host.client_request_scope_cid(request) == key {
    return CustodyLost
  }
  match confirm_effect_ledger_custody(self.database, original, reads~) {
    Ok(_) => ForeignRun
    Err(issue) => issue
  }
}

///|
fn NativeClientRunJournal::save_with_operations(
  self : NativeClientRunJournal,
  record : NativeClientRunRecord,
  operations~ : NativeClientJournalOperationAccess,
  ledger_write~ : NativeEffectLedgerWrite? = None,
  accepted_cancellation~ : @host.ClientCancellationJournalAppend[
    NativeClientRunRecord,
  ]? = None,
  model_producer_stop~ : @host.ClientRetainedRunStateOriginal? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  match self.read_run_before_save(record, reads, ledger_write~) {
    Ok(before) =>
      self.save_observed_run(
        record,
        before,
        operations,
        ledger_write~,
        accepted_cancellation~,
        model_producer_stop~,
      )
    Err(issue) => Err(issue)
  }
}

///|
fn NativeClientRunJournal::read_run_before_save(
  self : NativeClientRunJournal,
  record : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess?,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if !self.transaction_active {
    return Err(CustodyLost)
  }
  match
    read_client_journal_value(
      self.database,
      "client_runs",
      @host.client_request_scope_cid(record.request),
      reads,
    ) {
    Ok(current) if ledger_write is Some(write) &&
      write.original is Some(original) =>
      if current.revision == record.revision &&
        current.revision == original.revision &&
        current.body == original.body {
        Ok(record)
      } else {
        Err(Physical(@sqlite.Collision))
      }
    Ok(current) if current.revision == record.revision =>
      self.admit_retained_record(
        @host.client_request_scope_cid(record.request),
        current,
        reads~,
      )
    Ok(_) => Err(Physical(@sqlite.Collision))
    Err(issue) => Err(Physical(issue))
  }
}

///|
// Effect mutations observe the physical Run before changing its witness in
// this same transaction. The witness write invalidates the shared operation
// facts, but it does not change the Run just read. The original Run CAS still
// checks the revision, and the next witness is independently validated below.
fn NativeClientRunJournal::save_observed_run(
  self : NativeClientRunJournal,
  record : NativeClientRunRecord,
  before : NativeClientRunRecord,
  operations : NativeClientJournalOperationAccess,
  ledger_write~ : NativeEffectLedgerWrite? = None,
  accepted_cancellation~ : @host.ClientCancellationJournalAppend[
    NativeClientRunRecord,
  ]? = None,
  model_producer_stop~ : @host.ClientRetainedRunStateOriginal? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  native_timing_count(20)
  if !self.transaction_active ||
    record.revision != before.revision ||
    record.cancellation_head != before.cancellation_head ||
    !(@host.client_request_identity_relation(record.request, before.request)
    is SameRequest) {
    return Err(CustodyLost)
  }
  let record = match accepted_cancellation {
    None => record
    Some(plan) => {
      // Only the existing cancellation Writer supplies a plan issued for this
      // exact Run in the current transaction. Its receipt remains atomic with
      // this CAS, including when SQLite cannot acknowledge COMMIT.
      guard before.cancellation_head is None &&
        physical_equal(@host.client_cancellation_append_original(plan), record) &&
        @host.client_cancellation_append_accepted_head(plan) is Some(head) else {
        return Err(CustodyLost)
      }
      let checkpoint = match record.checkpoint {
        Some(paused) if (
            @host.client_effect_run_checkpoint(paused.artifact) &&
            record.effect_material_originals is Some(_)
          ) ||
          (
            paused.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
            model_producer_stop is Some(_)
          ) => {
          let cancellation = @host.client_cancellation_append_record(plan)
          let model_stop_confirmed = () => {
            model_producer_stop.bind(original => {
              original.checkpoint_producer_stopped_revision(paused)
            }) ==
            Some(before.revision)
          }
          guard @values.epoch_milliseconds_timestamp(
              @env.now().reinterpret_as_int64(),
            )
            is Some(at) else {
            return Err(Encoding)
          }
          match
            @host.client_cancel_paused_checkpoint_record(
              paused,
              () => @host.client_cancellation_intent_cid(cancellation.identity),
              () => at,
              model_stop_confirmed,
            ) {
            Ok(Some(exited)) => Some(exited)
            Ok(None) => Some(paused)
            Err(@host.CapacityExceeded) => return Err(CapacityExceeded)
            Err(@host.Encoding) => return Err(Encoding)
          }
        }
        retained => retained
      }
      { ..record, checkpoint, cancellation_head: Some(head), debug_park: None, }
    }
  }
  let reads = Some(operations.reads)
  if record.task_materials_cid != before.task_materials_cid {
    return Err(CustodyLost)
  }
  match confirm_task_material_original_custody(self.database, before, reads~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    confirm_effect_ledger_custody(self.database, record, reads~, ledger_write~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let checkpoint_companion = match
    persist_native_client_effect_ledger_entries(
      self.database,
      before,
      record,
      operations,
      ledger_write~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let record = { ..record, checkpoint_companion, }
  let body = match
    run_record_body(
      record,
      progress=ledger_write.bind(write => write.progress),
      before_companion_construction=run_metadata_construction(
        self.database,
        reads,
      ),
      before_construction=submitted_encode_construction(
        self.database,
        operations,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.invalidate_operation_run()
  let revision = match
    compare_exchange_client_journal_value(
      self.database,
      "client_runs",
      @host.client_request_scope_cid(record.request),
      record.revision,
      body,
      operations,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  // An unrelated field's CAS spends its own row admission, not the unchanged
  // compiler metadata. Use only the actual pre-CAS reader's typed originals;
  // a copied candidate field cannot supply this retention.
  let observation_original = before.observation_original.filter(original => {
    record.run_observation_originals is Some(wire) &&
    original.matches(
      wire,
      record.definition,
      Some(@host.client_request_program_cid(record.request)),
    )
  })
  let next = { ..record, revision, observation_original, }
  match self.save_checkpoint_id_index(before, next, operations) {
    Err(issue) => Err(issue)
    Ok(_) => {
      // These opaque identities already belong to the emitted record. Keep
      // them separately from row admission: changed metadata still needs its
      // reader, while equal headers need no second parse or CID validation.
      self.operation_run_identity = Some(
        (
          @host.client_request_scope_cid(next.request),
          next.request,
          next.definition,
          next.observation_original,
        ),
      )
      // A control-only CAS without a Checkpoint changes flags and revision,
      // not its admitted Run or Policy originals. Retain that typed result with
      // the bytes just written; foreign metadata still takes full admission.
      // Rollback, lost COMMIT and operation end clear this same existing slot.
      if run_record_originals_unchanged(before, next) {
        self.admitted_record = Some(
          @host.client_journal_run_row_observation(
            @host.client_request_scope_cid(next.request),
            body,
            revision,
            @host.ValidatePublication,
            next,
          ),
        )
      }
      if ledger_write is Some(write) {
        write.staged = Some((next, body))
      }
      Ok(next)
    }
  }
}

///|
// This is a reuse selection for an already admitted record, not admission of
// changed metadata. Identity checks on opaque originals avoid decoding their
// unchanged wire. The existing reader remains responsible for every fallback.
fn run_record_originals_unchanged(
  before : NativeClientRunRecord,
  after : NativeClientRunRecord,
) -> Bool {
  physical_equal(before.request, after.request) &&
  physical_equal(before.definition, after.definition) &&
  before.publication_binding == after.publication_binding &&
  before.publication_policy_originals == after.publication_policy_originals &&
  before.effect_material_originals == after.effect_material_originals &&
  before.local_run_policy_originals == after.local_run_policy_originals &&
  before.run_observation_originals == after.run_observation_originals &&
  before.checkpoint is None &&
  after.checkpoint is None &&
  (!after.physical_start_claimed || after.dispatch_reserved)
}

///|
fn NativeClientRunJournal::reserve_dispatch_with_operations(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : Bool,
  operations~ : NativeClientJournalOperationAccess,
  debug_entry~ : NativeDebugEntry? = None,
) -> Result[@host.ClientRunStartAction, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  self.transaction_with_reads(
    () => {
      let retained = match debug_entry {
        None => self.retained(request, reads~)
        Some(entry) => self.read_debug_entry_original(entry, operations.reads)
      }
      let record = match retained {
        Ok(Some(record)) => record
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let action = match
        @host.prepare_client_run_start(
          request,
          record.request,
          record.definition,
          @publication.publication_contract_identity(record.definition),
          record.dispatch_reserved,
          current_authorization,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Start(issue))
      }
      if action == @host.ReserveDispatch {
        match self.has_pre_dispatch_refusal_locked(record, operations.reads) {
          Ok(false) => ()
          Ok(true) => return Ok(@host.ReconcileReservedDispatch)
          Err(issue) => return Err(issue)
        }
        let reserved = { ..record, dispatch_reserved: true, }
        let next = match debug_entry {
          None => reserved
          Some(entry) =>
            match
              self.park_reserved_debug_entry(reserved, entry, operations.reads) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
        }
        match self.save_with_operations(next, operations~) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      Ok(action)
    },
    reads~,
  )
}

///|
/// The returned true is available only after the durable physical-start claim
/// commits. A claimed/unknown dispatch can never obtain another true here.
pub fn NativeClientRunJournal::claim_physical_start(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : Bool,
) -> Result[Bool, NativeClientRunJournalIssue] {
  self.claim_physical_start_with_operations(
    request,
    current_authorization,
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::claim_physical_start_with_operations(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : Bool,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[Bool, NativeClientRunJournalIssue] {
  self
  .claim_physical_start_action(
    request,
    current_authorization,
    NoPendingSourceInventory,
    operations~,
  )
  .map(action => action is PhysicalStartClaimed(_))
}

///|
/// The same installed Source decisions used by the receiving Tasks. Work
/// with no acquisition still uses the original first physical claim.
pub enum NativeFirstStartSources {
  NoPendingSourceInventory
  FirstStartSourceInventory(
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
    @strategy_view.BoundSourceDecisions,
  )
}

///|
priv enum NativeClientPhysicalStartAction {
  PhysicalStartClaimed(Int64)
  PhysicalStartCancelled
  PhysicalStartUnavailable
}

///|
fn NativeClientRunJournal::claim_physical_start_action(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : Bool,
  sources : NativeFirstStartSources,
  operations~ : NativeClientJournalOperationAccess,
  debug_start~ : (NativeDebugEntry, Int64, @host.ClientJournalPhysicalMutation)? = None,
) -> Result[NativeClientPhysicalStartAction, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  self.transaction_with_reads(
    () => {
      // Another owner can commit cancellation or park after reservation.
      // Read the Run in this Write before evaluating or changing its claim.
      self.invalidate_cached_run_relationship()
      let retained = match debug_start {
        Some((entry, _, _)) =>
          self.read_debug_entry_original(entry, operations.reads)
        None => self.retained(request, reads~, observe_fresh_run=true)
      }
      let record = match retained {
        Ok(Some(record)) => record
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      // Only the exact parked command may release this Run. Its receipt,
      // both Run revisions and the Sample start share this transaction.
      let record = if debug_start is Some((entry, expected, _)) {
        guard entry.resume_command is Some(command) &&
          record.dispatch_reserved &&
          !record.physical_start_claimed &&
          record.revision == expected - 2L else {
          return Err(CustodyLost)
        }
        let at = match entry.epoch.debug_observed_at(operations.reads) {
          Ok(at) => at
          Err(issue) => return Err(issue)
        }
        match
          self.consume_debug_entry(
            record,
            entry.accepted.intent,
            command,
            at,
            entry.current,
            operations,
          ) {
          Ok(released) => released
          Err(issue) => return Err(issue)
        }
      } else {
        record
      }
      let eligible = match
        @host.prepare_client_run_physical_start(
          request,
          record.request,
          record.definition,
          @publication.publication_contract_identity(record.definition),
          record.dispatch_reserved,
          !record.physical_start_claimed,
          current_authorization,
          cancellation_requested=record.cancellation_requested(),
          debug_park=record.debug_park,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Start(issue))
      }
      if !eligible {
        if debug_start is Some(_) {
          return Err(CustodyLost)
        }
        if record.cancellation_requested() && !record.physical_start_claimed {
          return Ok(PhysicalStartCancelled)
        }
        return Ok(PhysicalStartUnavailable)
      }
      // A waiting/resuming continuation is owned by its original Checkpoint;
      // the initial physical-start seam cannot dispatch it again.
      if record.checkpoint is Some(_) {
        return Err(Checkpoint(NeedsOriginalContinuation))
      }
      match self.has_pre_dispatch_refusal_locked(record, operations.reads) {
        Ok(false) => ()
        Ok(true) if debug_start is Some(_) => return Err(CustodyLost)
        Ok(true) => return Ok(PhysicalStartUnavailable)
        Err(issue) => return Err(issue)
      }
      let original_sources = match sources {
        NoPendingSourceInventory => None
        FirstStartSourceInventory(original_request, definition, source_plan) => {
          guard @host.client_request_identity_relation(
              original_request,
              record.request,
            )
            is SameRequest &&
            @publication.publication_contract_identity(definition) ==
            @publication.publication_contract_identity(record.definition) else {
            return Err(ForeignRun)
          }
          Some(source_plan)
        }
      }
      let fund = submitted_encode_construction(self.database, operations)
      let source_progress = match
        record
        .journal_encoding(None)
        .initial_source_progress(
          original_sources,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
          (bytes, nodes, depth) => {
            match fund {
              None => true
              Some(reserve) => reserve(bytes, nodes, depth) is Ok(_)
            }
          },
        ) {
        Ok(wire) => Some(wire)
        Err(CapacityExceeded) => return Err(CapacityExceeded)
        Err(_) => return Err(CustodyLost)
      }
      self
      .save_with_operations(
        { ..record, physical_start_claimed: true, source_progress, },
        operations~,
      )
      .bind(saved => {
        if debug_start is Some((entry, revision, sample)) {
          guard saved.revision == revision &&
            sample.target.key == @host.client_request_scope_cid(saved.request) &&
            (entry.current)() else {
            return Err(CustodyLost)
          }
          if apply_client_journal_mutation(self.database, sample, operations)
            is Err(issue) {
            return Err(Physical(issue))
          }
          guard (entry.current)() else { return Err(AuthorizationDenied) }
        }
        Ok(PhysicalStartClaimed(saved.revision))
      })
    },
    reads~,
  )
}

///|
fn NativeClientRunJournal::invalidate_operation_submission(
  self : NativeClientRunJournal,
) -> Unit {
  self.operation_submission = None
  self.operation_checkpoint_version = None
}

///|
// A Run mutation changes the retained relationship, not the already admitted
// Submission row. Reuse its immutable intent/reference and observe only the
// new Run before returning the pair again.
fn NativeClientRunJournal::invalidate_operation_run(
  self : NativeClientRunJournal,
) -> Unit {
  self.invalidate_cached_run_relationship()
  self.replace_admitted_run(None, None)
  self.operation_run_identity = None
}

///|
fn NativeClientRunJournal::replace_admitted_run(
  self : Self,
  record : @host.ClientJournalRunRowObservation[NativeClientRunRecord]?,
  decode : NativeLocalRunDecodeLoan?,
) -> Unit {
  if self.admitted_run_decode is Some(original) {
    original.retire()
  }
  self.admitted_record = record
  self.admitted_run_decode = decode
}

///|
fn NativeClientRunJournal::borrow_admitted_run_decode(
  self : Self,
  reads : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match (self.admitted_run_decode, reads) {
    (None, _) => Ok(())
    (Some(loan), Some({ run_read_ownership: BorrowedRun(original), .. })) if physical_equal(
        loan.original,
        original,
      ) => Ok(())
    _ => self.transfer_admitted_run_decode_to_parent(reads)
  }
}

///|
fn NativeClientRunJournal::transfer_admitted_run_decode_to_parent(
  self : Self,
  reads : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.admitted_run_decode is Some(loan) else { return Ok(()) }
  let original = match reads {
    Some({ run_read_ownership: Parent(original) | BorrowedRun(original), .. }) =>
      original
    _ => loan.original
  }
  guard physical_equal(loan.original, original) && loan.transfer_to_parent() else {
    return Err(CustodyLost)
  }
  self.admitted_run_decode = None
  loan.retire()
  Ok(())
}

///|
// A selected saved-state read discards the old row observation, but can
// still use its immutable identity while validating the fresh physical row.
fn NativeClientRunJournal::invalidate_run_observation_preserving_identity(
  self : Self,
) -> Unit {
  if self.operation_active {
    self.invalidate_cached_run_relationship()
    self.admitted_record = None
  } else {
    self.invalidate_operation_run()
  }
}

///|
fn NativeClientRunJournal::invalidate_cached_run_relationship(
  self : NativeClientRunJournal,
) -> Unit {
  self.operation_record = None
  self.operation_checkpoint_version = None
  if self.operation_submission is Some((original, _)) {
    self.operation_submission = Some((original, None))
  }
}
