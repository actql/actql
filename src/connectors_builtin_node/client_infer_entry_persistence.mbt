///|
// Private installed adapter ports. These observations neither enable an async
// profile nor grant transport authority; the original Model owner does both.
#export_name("clientProgramBindInferModelEntryPersistence")
pub fn client_program_bind_infer_model_entry_persistence(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  begin : (@model.ModelCallEntry) -> @model.ModelCallEntryPersistence?,
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_model_entry_persistence(active, prepared, admission, begin)
}

///|
#export_name("clientProgramBeginInferCallEntryPersistence")
pub fn client_program_begin_infer_call_entry_persistence(
  entry : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
  start_save : (() -> Unit, () -> Unit) -> Unit,
) -> @model.ModelCallEntryPersistence? {
  @model.begin_model_call_entry_persistence(entry, prepared, start_save)
}

///|
pub(all) struct ClientNodeModelJournalRun {
  compiled : @publication_host.ClientCompiledRun
  request : @publication_host.ClientRequestIdentity
  definition : @publication.PublicationContract
  current : () -> Bool
  fund_body : (Int64) -> Bool
  fund_run : ClientNodeJournalDecodeFunding
  max_scope_bytes : Int64
  max_reservations : Int64
}

///|
#export_name("clientNodeModelJournalOriginal")
pub fn client_node_model_journal_original(
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
) -> @publication_host.ClientLocalNodeModelJournalOriginal? {
  @publication_host.client_model_journal_original(first)
}

///|
#export_name("clientNodeResumedModelJournalOriginal")
pub fn client_node_resumed_model_journal_original(
  original : ClientNodeValuesPublication,
  publication : @publication_host.ClientLocalNodeValuesPublicationBinding,
) -> @publication_host.ClientLocalNodeModelJournalOriginal? {
  original.accepted.model_journal_original(publication)
}

///|
#export_name("clientNodeEffectModelJournalOriginal")
pub fn client_node_effect_model_journal_original(
  claim : ClientNodeValuesPhysicalClaim,
  compiled : @publication_host.ClientCompiledRun,
) -> @publication_host.ClientLocalNodeModelJournalOriginal? {
  claim.step.effect_model_journal_original(compiled)
}

///|
#export_name("clientNodeEffectCaptureModelJournalOriginal")
pub fn client_node_effect_capture_model_journal_original(
  capture : @publication_host.ClientEffectCaptureOriginal,
  compiled : @publication_host.ClientCompiledRun,
) -> @publication_host.ClientLocalNodeModelJournalOriginal? {
  capture.model_journal_original(compiled)
}

///|
type NodeModelCapacity = @model.ModelCallEntryJournalCapacity

///|
type NodeModelQuota = @publication_host.ClientJournalPhysicalKey

///|
type NodeModelCapacityPlan = ((Int64, Int64)?, (Int64, Int64, Int64), Int64) -> Result[
  NodeModelCapacity,
  @model.ModelCallEntryJournalIssue,
]

///|
type NodeModelChange[Plan] = (
  Plan,
  FixedArray[@publication_host.ClientJournalPhysicalExactRow],
  FixedArray[@publication_host.ClientJournalPhysicalMutation],
  NodeModelQuota,
  NodeModelCapacityPlan,
)

///|
type NodeModelStaged[Plan] = (
  Plan,
  FixedArray[@publication_host.ClientJournalPhysicalMutation],
  NodeModelQuota,
  NodePublicationReservation,
  NodeModelCapacity,
)

///|
type NodeModelJournalWrite[Plan] = (
  () -> Result[Plan, @node_journal.HostError],
  () -> Result[Bool, @node_journal.HostError],
)

///|
fn node_model_entry_unavailable() -> @node_journal.HostError {
  node_publication_coded_error("ModelCallEntryJournalOriginalUnavailable")
}

///|
fn ClientNodeModelJournalRun::require_current(self : Self) -> Unit {
  if !(self.current)() {
    @node_journal.abort_write(node_model_entry_unavailable())
  }
}

///|
fn ClientNodeModelJournalRun::read_row(
  self : Self,
  reader : @node_sqlite.SqliteRecordLoan,
  key : NodeModelQuota,
  maximum : Int64,
) -> Result[
  @publication_host.ClientJournalPhysicalRow?,
  @model.ModelCallEntryJournalIssue,
] {
  client_bind_node_publication_read(reader, self.fund_body, None)
  .point(key.namespace_name, key.key, maximum)
  .map_err(_ => @model.ForeignOriginal)
}

///|
fn observe_node_model_scope(
  rows : @node_journal.ReadRows,
  key : NodeModelQuota,
) -> NodePublicationReservation? {
  node_read_publication_reservation(rows, key.namespace_name, key.key, None, (
    bytes,
    objects,
  ) => Some({ bytes, objects, }))
}

///|
/// The Model plan determines the debit. Apply it to the same capacity rows
/// used by Content and Result with the original record in this SQLite Write.
fn stage_node_model_capacity(
  rows : @node_journal.WriteRows,
  key : NodeModelQuota,
  select : NodeModelCapacityPlan,
) -> Result[
  (NodePublicationReservation, NodeModelCapacity),
  @model.ModelCallEntryJournalIssue,
] {
  let { namespace_name, key: record_key, } = key
  let prior = observe_node_model_scope(delivery_read_loan(rows), key)
  guard read_node_journal_capacity(rows, namespace_name) is Some(usage) &&
    !usage.records_present &&
    !usage.payload_bytes_present else {
    return Err(@model.ForeignOriginal)
  }
  let before = usage.in_namespace.unwrap_or({
    bytes: 0L,
    objects: 0L,
    count: 0L,
  })
  select(
    prior.map(value => (value.bytes, value.objects)),
    (before.count, before.bytes, before.objects),
    usage.total,
  ).map(after => {
    let (bytes, objects) = after.scope
    match prior {
      None =>
        insert_node_delivery_reservation(
          rows, namespace_name, record_key, bytes, objects,
        )
      Some(value) =>
        replace_node_journal_reservation(
          rows,
          namespace_name,
          record_key,
          value.bytes,
          value.objects,
          bytes,
          objects,
        )
    }
    let (count, used_bytes, used_objects) = after.namespace_totals
    if usage.in_namespace is None {
      insert_node_delivery_namespace_usage(
        rows, namespace_name, used_bytes, used_objects, count,
      )
    } else {
      advance_node_delivery_namespace_usage(
        rows,
        namespace_name,
        before.bytes,
        before.objects,
        before.count,
        used_bytes,
        used_objects,
        count,
      )
    }
    if usage.total != after.store_reservations {
      advance_node_delivery_total(rows, usage.total, after.store_reservations)
    }
    ({ bytes, objects, }, after)
  })
}

///|
/// A lost reply keeps the same attempt and its exact staged Plan for recovery.
fn[Plan] bind_node_model_journal_write(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepare : (@node_journal.WriteRows, @node_sqlite.SqliteRecordLoan) -> Result[
    NodeModelChange[Plan],
    @model.ModelCallEntryJournalIssue,
  ],
  confirm : (
    @node_journal.ReadRows,
    Plan,
    FixedArray[@publication_host.ClientJournalPhysicalMutation],
  ) -> Bool,
  after_save~ : (@node_journal.ReadRows) -> Bool = _ => true,
  finish_files~ : (ModelEvidenceWriteDisposition) -> Unit = _ => (),
) -> (
  () -> Result[Plan, @node_journal.HostError],
  () -> Result[Plan?, @node_journal.HostError],
  () -> Bool,
  () -> Bool,
) {
  let mut entered = false
  let mut retryable = false
  let mut write_refused = false
  let mut staged : NodeModelStaged[Plan]? = None
  let mut unknown : @node_journal.HostError? = None
  fn observe(rows : @node_journal.ReadRows, original : NodeModelStaged[Plan]) {
    run.require_current()
    let (selected, changes, quota, expected, _) = original
    confirm(rows, selected, changes) &&
    observe_node_model_scope(rows, quota) is Some(actual) &&
    actual.bytes == expected.bytes &&
    actual.objects == expected.objects
  }
  let save = () => {
    guard !entered else { return Err(node_model_entry_unavailable()) }
    entered = true
    write_refused = false
    let mut staging = false
    let mut rolled_back = false
    let result = journal.drive_write(
      (rows, stage) => {
        run.require_current()
        guard prepare(rows, rows.record_reader())
          is Ok((selected, guards, changes, key, capacity)) &&
          stage_node_model_capacity(rows, key, capacity)
          is Ok((reserved, after)) else {
          @node_journal.abort_write(node_model_entry_unavailable())
          return
        }
        staging = true
        stage({ guards, mutations: changes, exact_replacement: None, })
        staged = Some((selected, changes, key, reserved, after))
      },
      () => rolled_back = true,
      failure => JournalFailed(failure),
    )
    match result {
      Committed(_) => {
        finish_files(KeepPublishedEvidenceFiles)
        guard staged is Some(original) else {
          return Err(node_model_entry_unavailable())
        }
        match
          journal.read((rows, _) => observe(rows, original) && after_save(rows)) {
          Ok(true) => {
            original.4.acknowledge()
            Ok(original.0)
          }
          Ok(false) => Err(node_model_entry_unavailable())
          Err(cause) => Err(cause)
        }
      }
      OutcomeUnknown(Some(attempt), Some(cause)) => {
        unknown = Some(attempt)
        Err(cause)
      }
      DefinitelyNotCommitted(cause) => {
        finish_files(RemovePublishedEvidenceFiles)
        write_refused = rolled_back
        retryable = staging && rolled_back
        Err(cause)
      }
      Conflict(cause) | Unavailable(cause) => {
        finish_files(RemovePublishedEvidenceFiles)
        Err(cause)
      }
      OutcomeUnknown(_, Some(cause)) => Err(cause)
      OutcomeUnknown(_, None) => Err(node_model_entry_unavailable())
    }
  }
  let recover = () => {
    guard unknown is Some(attempt) && staged is Some(original) else {
      return Ok(None)
    }
    // Keep the original physical uncertainty if the exact Read is refused.
    match journal.recover(attempt, rows => observe(rows, original)) {
      Ok(true) => {
        finish_files(KeepPublishedEvidenceFiles)
        unknown = None
        original.4.acknowledge()
        Ok(Some(original.0))
      }
      Ok(false) | Err(_) => Err(attempt)
    }
  }
  (
    save,
    recover,
    () => {
      guard retryable else { return false }
      retryable = false
      entered = false
      staged = None
      true
    },
    () => write_refused,
  )
}

///|
pub(all) struct ClientNodeModelEntryResume {
  lease : @publication_host.ClientModelResumeLease
  claim : @checkpoint.ResumeClaim
  intent_id : String
  checkpoint_cid : String
  resolution_cid : String
  clock : () -> Int64
}

///|
#export_name("clientBindNodeModelEntryWrite")
pub fn client_bind_node_model_entry_write(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  entry : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
  fund_entry : (Int32) -> Bool,
  resumption : ClientNodeModelEntryResume?,
) -> NodeModelJournalWrite[@model.ModelCallEntryJournalWrite] {
  let run_key : NodeModelQuota = {
    namespace_name: "client_runs",
    key: @publication_host.client_request_scope_cid(run.request),
  }
  if resumption is Some(selected) &&
    !selected.lease.identifies(
      selected.claim,
      selected.intent_id,
      selected.checkpoint_cid,
      selected.resolution_cid,
    ) {
    @node_journal.abort_write(node_model_entry_unavailable())
  }
  let (save, recover, _, _) = bind_node_model_journal_write(
    journal,
    run,
    (_, reader) => {
      guard @model.prepared_model_scope(prepared) is Some(scope) else {
        return Err(@model.ForeignOriginal)
      }
      guard run.read_row(
          reader,
          run_key,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(original)) &&
        @model.prepare_model_call_entry_journal_write(
          entry,
          prepared,
          run.compiled,
          run.request,
          run.definition,
          original,
          value => client_fund_node_run_journal_decode(value, run.fund_run),
          point => reader.matches(point.namespace_name, point.key, None),
          fund_entry,
          resume_claim=resumption.map(selected => {
            (selected.lease, (selected.clock)())
          }),
        )
        is Ok(Some(selected)) else {
        return Err(@model.ForeignOriginal)
      }
      let (before, change, ordinal) = @model.model_call_entry_journal_write_rows(
        selected,
      )
      Ok(
        (
          selected,
          [before],
          [change, ordinal],
          @model.model_call_entry_journal_capacity_target(selected),
          (prior, totals, count) => {
            @model.model_call_entry_journal_capacity_successor(
              selected,
              prior,
              totals,
              count,
              run.max_scope_bytes,
              run.max_reservations,
              preceding_slot=Some(slot => {
                observe_node_model_preceding_slot(run, reader, scope, slot)
              }),
            )
          },
        ),
      )
    },
    (rows, selected, changes) => {
      let entry = changes[0]
      let ordinal = changes[1]
      rows.matches_exact(
        ordinal.target.namespace_name,
        ordinal.target.key,
        0L,
        ordinal.body,
      ) &&
      run.read_row(
        rows.record_reader(),
        entry.target,
        entry.body.length().to_int64(),
      )
      is Ok(Some(actual)) &&
      @model.model_call_entry_journal_write_matches_saved(
        selected, prepared, actual,
      )
    },
    after_save=rows => {
      if resumption is Some(claimed) {
        // A second claimant may have taken over when the Write returned.
        // Use the existing receipt Read, and keep the fixed Entry for observation.
        guard @model.prepared_model_scope(prepared) is Some(scope) &&
          run.read_row(
            rows.record_reader(),
            run_key,
            @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
          )
          is Ok(Some(actual)) &&
          @publication_host.decode_client_run_journal_row_with_retained_identity(
            actual.body,
            run.request,
            run.definition,
            require_retained_identity=true,
            before_construction=Some(value => {
              client_fund_node_run_journal_decode(value, run.fund_run)
            }),
          )
          is Ok((run_row, _, _)) &&
          claimed.lease.permits_entry(
            run_row,
            @publication.model_invocation_scope_cid(scope),
            (claimed.clock)(),
          ) else {
          return false
        }
      }
      true
    },
  )
  // Only the acknowledged Entry supplies authority to send.
  (save, () => recover().map(value => value is Some(_)))
}

///|
fn read_node_model_call_entry_point(
  run : ClientNodeModelJournalRun,
  reader : @node_sqlite.SqliteRecordLoan,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalRow,
    @publication_host.ClientJournalPhysicalRow,
  )?,
  @model.ModelCallEntryJournalIssue,
] {
  let ordinal = @model.model_call_entry_journal_ordinal_key(scope, slot)
  match run.read_row(reader, ordinal, 71L) {
    Ok(None) => Ok(None)
    Ok(Some(pointer)) => {
      let cid = @utf8.decode(pointer.body) catch {
        _ => return Err(@model.ForeignOriginal)
      }
      guard pointer.revision == 0L &&
        @publication.valid_contract_cid(cid) &&
        run.read_row(
          reader,
          { namespace_name: "client_model_call_originals", key: cid, },
          @model.MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(original)) &&
        original.revision == 0L &&
        original.body.length() > 0 else {
        return Err(@model.ForeignOriginal)
      }
      Ok(Some((pointer, original)))
    }
    Err(issue) => Err(issue)
  }
}

///|
fn read_node_model_call_entry_rows(
  run : ClientNodeModelJournalRun,
  reader : @node_sqlite.SqliteRecordLoan,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  fund_decode : (Int64) -> Bool,
) -> Result[
  (@publication_host.ClientJournalPhysicalRow, @model.SavedModelCallEntry)?,
  @node_journal.HostError,
] {
  match read_node_model_call_entry_point(run, reader, scope, slot) {
    Ok(None) => Ok(None)
    Ok(Some((_, original))) =>
      @model.read_saved_model_call_entry(
        scope,
        slot,
        run.request,
        original,
        fund_decode,
      )
      .map(saved => Some((original, saved)))
      .map_err(_ => node_model_entry_unavailable())
    Err(_) => Err(node_model_entry_unavailable())
  }
}

///|
fn observe_node_model_preceding_slot(
  run : ClientNodeModelJournalRun,
  reader : @node_sqlite.SqliteRecordLoan,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
) -> Result[Bool, @model.ModelCallEntryJournalIssue] {
  guard read_node_model_call_entry_point(run, reader, scope, slot)
    is Ok(Some((_, entry))) else {
    return Err(@model.ForeignOriginal)
  }
  match
    run.read_row(
      reader,
      { namespace_name: "client_model_call_settlements", key: entry.key, },
      @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES.to_int64(),
    ) {
    Ok(None) => Ok(false)
    Ok(Some(row)) if row.revision == 0L && row.body.length() > 0 => Ok(true)
    _ => Err(@model.ForeignOriginal)
  }
}

///|
fn observe_node_model_call_records(
  reader : @node_sqlite.SqliteRecordLoan,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  fund : (Int64) -> Bool,
) -> Result[Bool?, @model.ModelCallEntryJournalIssue] {
  observe_node_model_scope_call_records(
    reader,
    @publication.model_invocation_scope_cid(scope),
    slot,
    fund,
  )
}

///|
fn observe_node_model_scope_call_records(
  reader : @node_sqlite.SqliteRecordLoan,
  scope_cid : String,
  slot : Int32,
  fund : (Int64) -> Bool,
) -> Result[Bool?, @model.ModelCallEntryJournalIssue] {
  let ordinal = @model.model_call_entry_journal_scope_ordinal_key(
    scope_cid, slot,
  )
  let pointer = match
    reader.read(ordinal.namespace_name, ordinal.key, 71L, fund) {
    Ok(None) => return Ok(None)
    Ok(Some(pointer)) if pointer.revision == 0L => pointer
    _ => return Err(@model.ForeignOriginal)
  }
  let attempt = @utf8.decode(pointer.body) catch {
    _ => return Err(@model.ForeignOriginal)
  }
  guard @publication.valid_contract_cid(attempt) &&
    reader.observe("client_model_call_originals", attempt) is Ok(Some(entry)) &&
    entry.revision == 0L &&
    entry.body_bytes > 0L &&
    entry.body_bytes <= @model.MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES.to_int64() else {
    return Err(@model.ForeignOriginal)
  }
  match reader.observe("client_model_call_settlements", attempt) {
    Ok(None) => Ok(Some(false))
    Ok(Some(row)) if row.revision == 0L &&
      row.body_bytes > 0L &&
      row.body_bytes <= @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES.to_int64() =>
      Ok(Some(true))
    _ => Err(@model.ForeignOriginal)
  }
}

///|
#export_name("clientReadNodeModelCallEntry")
pub fn client_read_node_model_call_entry(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  slot : Int32,
) -> Result[@model.SavedModelCallEntry?, @node_journal.HostError] {
  let unavailable = node_model_entry_unavailable()
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @publication.model_invocation_scope_slot(scope, slot) is Some(_) else {
    return Err(unavailable)
  }
  journal
  .read((rows, _) => {
    run.require_current()
    read_node_model_call_entry_rows(
      run,
      rows.record_reader(),
      scope,
      slot,
      run.fund_body,
    ).map(entry => entry.map(pair => pair.1))
  })
  .bind(result => result)
}

///|
pub struct ClientNodeRefusedModelStop {
  evidence : @infer_host.ModelCallSettlementOriginal
  entry : @publication_host.ClientJournalPhysicalRow
}

///|
#export_name("clientRetainNodeStoppedUnknownModelEvidence")
pub fn client_retain_node_stopped_unknown_model_evidence(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  active : @infer_host.Execution,
  entry : @model.ModelCallEntryJournalWrite,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_model_entry_unavailable()
  guard @infer_host.prepare_stopped_unknown_model_original(active, entry)
    is Ok(proof) else {
    return Err(unavailable)
  }
  let (run_target, entry_target, ordinal) = @model.model_call_entry_journal_write_rows(
    entry,
  )
  retain_node_model_evidence_files(
    journal,
    run.current,
    run.max_reservations,
    storage,
    unavailable,
    rows => {
      let reader = rows.record_reader()
      let run_key : NodeModelQuota = {
        namespace_name: run_target.namespace_name,
        key: run_target.row.key,
      }
      guard run.read_row(
          reader,
          run_key,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(run_row)) &&
        run.read_row(
          reader,
          entry_target.target,
          entry_target.body.length().to_int64(),
        )
        is Ok(Some(entry_row)) &&
        reader.matches(
          ordinal.target.namespace_name,
          ordinal.target.key,
          Some({ revision: 0L, body: ordinal.body, }),
        ) &&
        reader.matches(
          "client_model_call_settlements",
          entry_target.target.key,
          None,
        ) &&
        @infer_host.prepare_stopped_unknown_model_holdings(
          active,
          proof,
          run.request,
          publisher,
          run_row,
          entry_row,
          value => client_fund_node_run_journal_decode(value, run.fund_run),
        )
        is Some(holdings) else {
        return None
      }
      let originals = Array(capacity=holdings.length())
      for (key, leaf) in holdings {
        guard @publication.run_evidence_value_wire_usage(leaf)
          is Some((bytes, _, _)) &&
          node_model_evidence_leaf(
            key,
            @publication.run_evidence_value_name(leaf),
            @publication.run_evidence_value_identity(leaf),
            @publication.run_evidence_value_json(leaf),
            bytes,
          )
          is Some(original) &&
          original.extent <= storage.max_record_bytes else {
          return None
        }
        originals.push(original)
      }
      Some(originals)
    },
  )
}

///|
#export_name("clientBindNodeModelSettlementWrite")
pub fn client_bind_node_model_settlement_write(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  live_entry : @model.ModelCallEntryJournalWrite?,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  capture : @model.ModelCaptureExport?,
  wire : String,
  fund_index : (Int32) -> Bool,
  evidence : ClientNodeModelEvidenceStorage,
  retain_refused_stop : ((ClientNodeRefusedModelStop) -> Unit)?,
  restored_slot : Int32?,
) -> () -> Result[(String, (() -> Unit)?), @node_journal.HostError] {
  let clock = @node_journal.host_clock()
  let files = evidence.files.begin()
  let mut stopped = None
  let (save, recover, retry_after_rollback, write_refused) = bind_node_model_journal_write(
    journal,
    run,
    (rows, reader) => {
      stopped = None
      let original : NodeModelQuota = {
        namespace_name: "client_runs",
        key: @publication_host.client_request_scope_cid(run.request),
      }
      guard run.read_row(
          reader,
          original,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(run_row)) else {
        return Err(@model.ForeignOriginal)
      }
      let observed = if capture is Some(_) {
        match @infer_host.prepare_call_settlement_original(active, prepared) {
          Ok(proof) => Some(proof)
          Err(_) => return Err(@model.ForeignOriginal)
        }
      } else {
        None
      }
      let original_scope = match observed {
        Some(proof) => Some(proof.scope)
        None => @model.prepared_model_scope(prepared)
      }
      guard original_scope is Some(scope) else {
        return Err(@model.ForeignOriginal)
      }
      let (entry, original_entry) = match (live_entry, restored_slot) {
        (Some(entry), None) => {
          let (_, target, _) = @model.model_call_entry_journal_write_rows(entry)
          guard run.read_row(
              reader,
              target.target,
              target.body.length().to_int64(),
            )
            is Ok(Some(original_entry)) else {
            return Err(@model.ForeignOriginal)
          }
          (entry, original_entry)
        }
        (None, Some(slot)) if capture is Some(_) => {
          guard read_node_model_call_entry_point(run, reader, scope, slot)
            is Ok(Some((_, original_entry))) else {
            return Err(@model.ForeignOriginal)
          }
          match
            @model.prepare_reconciled_model_call_entry_journal_original(
              prepared,
              run.request,
              run_row,
              original_entry,
              slot,
              evidence.fund,
            ) {
            Ok(entry) => (entry, original_entry)
            Err(issue) => return Err(issue)
          }
        }
        _ => return Err(@model.ForeignOriginal)
      }
      let (proof, held) = match capture {
        Some(capture) => {
          guard observed is Some(proof) && proof.settlement is Some(settlement) else {
            return Err(@model.ForeignOriginal)
          }
          match
            @model.admit_model_call_settlement_bundle(
              capture,
              settlement,
              wire,
              evidence.fund,
            ) {
            Ok((bundle, held)) => {
              proof.leaves.push(bundle)
              (proof, held)
            }
            Err(issue) => return Err(issue)
          }
        }
        None => {
          guard @infer_host.prepare_stopped_call_settlement_original(
              active,
              prepared,
              scope,
              entry.ordinal(),
            )
            is Ok(proof) else {
            return Err(@model.ForeignOriginal)
          }
          (proof, 0L)
        }
      }
      guard @infer_host.prepare_call_settlement_journal_write(
          active,
          proof,
          entry,
          run.request,
          publisher,
          run_row,
          original_entry,
          value => client_fund_node_run_journal_decode(value, run.fund_run),
          fund_index,
          point => reader.matches(point.namespace_name, point.key, None),
          () => (clock.read)(@publication_host.UnixMilliseconds).to_option(),
        )
        is Ok(Some(selected)) else {
        return Err(@model.ForeignOriginal)
      }
      let (guards, change) = @infer_host.call_settlement_journal_write_rows(
        selected,
      )
      if capture is None &&
        @publication_host.client_request_input_cid(run.request) ==
        @publication_host.source_free_caller_input_intent_cid() {
        stopped = Some({ evidence: proof, entry: original_entry, })
      }
      let leaves = match
        stage_node_model_settlement_evidence(
          rows,
          selected,
          evidence,
          files,
          run.max_reservations,
          held,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let mutations = Array(capacity=1 + leaves.length())
      mutations.push(change)
      mutations.append(leaves)
      Ok(
        (
          selected,
          FixedArray::from_array(guards),
          FixedArray::from_array(mutations),
          @infer_host.call_settlement_journal_capacity_target(selected),
          (prior, totals, count) => {
            @infer_host.call_settlement_journal_capacity_successor(
              selected,
              prior,
              totals,
              count,
              run.max_scope_bytes,
              run.max_reservations,
              preceding_slot=Some(slot => {
                observe_node_model_preceding_slot(run, reader, scope, slot)
              }),
            )
          },
        ),
      )
    },
    (rows, selected, changes) => {
      let change = changes[0]
      guard run.read_row(
          rows.record_reader(),
          change.target,
          change.body.length().to_int64(),
        )
        is Ok(Some(actual)) &&
        @infer_host.call_settlement_journal_matches_saved(selected, actual) else {
        return false
      }
      for index in 1..<changes.length() {
        if !node_model_settlement_evidence_matches(
            rows,
            changes[index],
            evidence,
          ) {
          return false
        }
      }
      true
    },
    finish_files=disposition => files.finish(disposition),
  )
  fn save_or_confirm() {
    match save() {
      Ok(saved) => Ok(saved)
      Err(cause) =>
        match recover() {
          Ok(Some(saved)) => Ok(saved)
          _ => Err(cause)
        }
    }
  }
  fn recover_refused_stop(cause) {
    if write_refused() &&
      stopped is Some(proof) &&
      retain_refused_stop is Some(retain) {
      retain(proof)
      Ok(("StoppedWriteRefused", None))
    } else {
      Err(cause)
    }
  }
  () => {
    match save_or_confirm() {
      Ok(saved) => Ok((node_model_settlement_state(saved.outcome()), None))
      Err(first) if retry_after_rollback() =>
        // Close the same response under the same live Run and Entry. The
        // caller receives the first failure even after the evidence is saved.
        match save_or_confirm() {
          Ok(saved) =>
            Ok(
              (
                node_model_settlement_state(saved.outcome()),
                Some(() => @node_journal.abort_write(first)),
              ),
            )
          Err(_) => recover_refused_stop(first)
        }
      Err(cause) => recover_refused_stop(cause)
    }
  }
}
