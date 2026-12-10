///|
pub(all) enum ModelCallEntryJournalIssue {
  ForeignOriginal
  Limit
  Encoding
}

///|
pub const MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES : Int32 = 65536

///|
/// Bound the existing durable Call Entry body before allocating a writer.
/// Callers fund the writer and UTF-8 output together in their original Read.
pub fn model_call_entry_journal_bound(
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  call : @publication.RunEvidenceValue,
  attempt : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
  maximum : Int64,
) -> Int32? {
  // Fixed syntax and the longest slot spelling. Every escaped UTF-16 unit
  // of a borrowed field occupies at most six bytes in the existing writer.
  let fixed = "{\"attempt\":\"\",\"authority\":\"\",\"call\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"slot\":2147483647,\"version\":\"actql-native-model-call-original/0.1\"}"
    .length()
    .to_int64()
  let units = @publication.run_evidence_value_json(call).length().to_int64() +
    @publication.run_evidence_value_json(attempt).length().to_int64() +
    @publication.run_evidence_value_json(authority).length().to_int64() +
    @publication_host.client_request_scope_cid(request).length().to_int64() +
    @publication.publication_contract_identity(definition).length().to_int64()
  guard @relation.checked_preparation_add_product(fixed, units, 6L)
    is Some(bound) &&
    bound > 0L &&
    bound < 2147483519L &&
    bound <= maximum else {
    return None
  }
  Some(bound.to_int())
}

///|
/// Emit journal data from borrowed original evidence. The Host owns the
/// current Run and original transaction. Encoding does not acknowledge it.
pub fn encode_model_call_entry_journal(
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  slot : Int32,
  call : @publication.RunEvidenceValue,
  attempt : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
  maximum : Int32,
) -> Result[Bytes, ModelCallEntryJournalIssue] {
  try {
    let writer = @encode.writer(maximum, 16, 2)
    @encode.begin_object(writer)
    @encode.key(writer, "attempt")
    @encode.string_value(writer, @publication.run_evidence_value_json(attempt))
    @encode.key(writer, "authority")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_json(authority),
    )
    @encode.key(writer, "call")
    @encode.string_value(writer, @publication.run_evidence_value_json(call))
    @encode.key(writer, "request_scope_cid")
    @encode.string_value(
      writer,
      @publication_host.client_request_scope_cid(request),
    )
    @encode.key(writer, "run_definition_cid")
    @encode.string_value(
      writer,
      @publication.publication_contract_identity(definition),
    )
    @encode.key(writer, "slot")
    @encode.number_value(writer, slot.to_double())
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-native-model-call-original/0.1")
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(Limit)
    _ => Err(Encoding)
  }
}

///|
/// Same pending Entry and its already funded canonical journal bytes.
/// This does not represent a write, saved acknowledgement or send permit.
pub struct ModelCallEntryJournalProjection {
  priv entry : ModelCallEntry
  body : Bytes
}

///|
/// Construct the body from the original Entry, never from a separately
/// supplied slot or evidence packet. The caller retains the original Run
/// request and funds the writer and projection for its full borrowed life.
pub fn project_model_call_entry_journal(
  entry : ModelCallEntry,
  prepared : ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  maximum : Int32,
) -> Result[ModelCallEntryJournalProjection, ModelCallEntryJournalIssue] {
  guard model_call_entry_persistence_owned(entry, prepared) &&
    physical_equal(entry.admission, admission) &&
    prepared.scope is Some(_) &&
    !entry.send_started &&
    @publication_host.client_infer_dispatch_run_cid(admission) ==
    @publication.publication_contract_identity(definition) else {
    return Err(ForeignOriginal)
  }
  match
    encode_model_call_entry_journal(
      request,
      definition,
      entry.slot,
      entry.trace.call,
      entry.trace.attempt,
      entry.trace.authority,
      maximum,
    ) {
    Ok(body) => Ok({ entry, body, })
    Err(issue) => Err(issue)
  }
}

///|
/// Check the physical row while the Host still owns its original Store
/// observation. The Host can acknowledge the Entry only after the read
/// closes successfully. This never acknowledges or starts transport.
pub fn model_call_entry_journal_matches_saved(
  projection : ModelCallEntryJournalProjection,
  entry : ModelCallEntry,
  prepared : ModelPreparedCallSet,
  row : @publication_host.ClientJournalPhysicalRow,
) -> Bool {
  physical_equal(projection.entry, entry) &&
  model_call_entry_persistence_owned(entry, prepared) &&
  !entry.send_started &&
  row.revision == 0L &&
  row.key == @publication.run_evidence_value_identity(entry.trace.attempt) &&
  row.body == projection.body
}

///|
pub struct ModelCallSettlementJournalRecord {
  body : Bytes
  holdings : Array[(String, @publication.RunEvidenceValue)]
}

///|
/// Encode the existing local settlement index from already admitted leaves.
/// Callers keep authentication and Store confirmation on their original Read.
pub fn encode_model_call_settlement_journal(
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  slot : Int32,
  scope_cid : String,
  slot_cid : String,
  attempt_cid : String,
  authority : String,
  binding : String,
  entry_digest : String,
  leaves : Array[@publication.RunEvidenceValue],
  maximum : Int32,
) -> Result[ModelCallSettlementJournalRecord, ModelCallEntryJournalIssue] {
  try {
    let holdings = Array(capacity=leaves.length())
    let writer = @encode.writer(maximum, 48, 4)
    @encode.begin_object(writer)
    @encode.key(writer, "attempt_cid")
    @encode.string_value(writer, attempt_cid)
    @encode.key(writer, "entry_digest")
    @encode.string_value(writer, entry_digest)
    @encode.key(writer, "request_scope_cid")
    @encode.string_value(
      writer,
      @publication_host.client_request_scope_cid(request),
    )
    @encode.key(writer, "run_definition_cid")
    @encode.string_value(
      writer,
      @publication.publication_contract_identity(definition),
    )
    @encode.key(writer, "scope_cid")
    @encode.string_value(writer, scope_cid)
    @encode.key(writer, "store_binding")
    @encode.string_value(writer, binding)
    @encode.key(writer, "version")
    @encode.string_value(
      writer, "actql-native-model-call-settlement-original/0.1",
    )
    @encode.key(writer, "slot")
    @encode.number_value(writer, slot.to_double())
    @encode.key(writer, "evidence")
    @encode.begin_array(writer)
    for original in leaves {
      let role = @publication.run_evidence_value_name(original)
      guard @publication.model_scoped_private_holding_cid(
          definition, authority, scope_cid, slot_cid, attempt_cid, 1, "settled",
          role,
        )
        is Some(holding) else {
        return Err(ForeignOriginal)
      }
      holdings.push((holding, original))
      @encode.begin_object(writer)
      @encode.key(writer, "cid")
      @encode.string_value(
        writer,
        @publication.run_evidence_value_identity(original),
      )
      @encode.key(writer, "holding_cid")
      @encode.string_value(writer, holding)
      @encode.key(writer, "role")
      @encode.string_value(writer, role)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.end_object(writer)
    Ok({ body: @utf8.encode(@encode.finish(writer)), holdings, })
  } catch {
    @encode.OutputLimit => Err(Limit)
    _ => Err(Encoding)
  }
}

///|
/// The current Run row, owned Entry projection and existing Store key selected
/// for a first write. No state here acknowledges the write or permits send.
struct ModelCallEntryJournalWrite {
  original_run : @publication_host.ClientJournalPhysicalRow
  target : @publication_host.ClientJournalPhysicalKey
  ordinal : @publication_host.ClientJournalPhysicalMutation
  meter_scope : String
  slot : Int32
  count : Int32
  restored_prefix : ModelRestoredEntryPrefix?
  projection : ModelCallEntryJournalProjection
}

///|
/// A restarted Run has its invocation scope and slot before it knows the
/// physical attempt CID. The ordinal points to the one original pre-send row.
pub fn model_call_entry_journal_ordinal_key(
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
) -> @publication_host.ClientJournalPhysicalKey {
  model_call_entry_journal_scope_ordinal_key(
    @publication.model_invocation_scope_cid(scope),
    slot,
  )
}

///|
pub fn model_call_entry_journal_scope_ordinal_key(
  scope_cid : String,
  slot : Int32,
) -> @publication_host.ClientJournalPhysicalKey {
  {
    namespace_name: "client_model_call_ordinals",
    key: scope_cid + ":" + slot.to_string(),
  }
}

///|
/// Select the same canonical AQLB point for immediate and resumed Entries.
/// Resume and Account currentness still belong to the installed caller. The
/// supplied Run came from the same live Write and is a predecessor guard.
/// An existing point is left untouched and supplies no new acknowledgement.
pub fn prepare_model_call_entry_journal_write(
  entry : ModelCallEntry,
  prepared : ModelPreparedCallSet,
  compiled : @publication_host.ClientCompiledRun,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  original_run : @publication_host.ClientJournalPhysicalRow,
  before_run : (@publication_host.ClientRunJournalConstruction) -> Result[
    Unit,
    @publication_host.ClientJournalDecodingIssue,
  ],
  absent : (@publication_host.ClientJournalPhysicalKey) -> Bool,
  before_construction : (Int32) -> Bool,
  resume_claim~ : (@publication_host.ClientModelResumeLease, Int64)? = None,
) -> Result[ModelCallEntryJournalWrite?, ModelCallEntryJournalIssue] {
  guard model_call_entry_current(entry, prepared) &&
    @publication_host.client_infer_dispatch_matches_run(
      entry.admission,
      compiled,
      definition,
    ) &&
    original_run.revision >= 0L &&
    original_run.body.length() <=
    @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES &&
    original_run.key == @publication_host.client_request_scope_cid(request) &&
    model_call_entry_persistence_originals(entry, prepared, entry.admission)
    is Some((count, slot, call, attempt, authority, scope)) else {
    return Err(ForeignOriginal)
  }
  guard @publication_host.decode_client_run_journal_row_with_retained_identity(
      original_run.body,
      request,
      definition,
      require_retained_identity=true,
      before_construction=Some(before_run),
    )
    is Ok((actual, _, _)) &&
    actual.dispatch_reserved &&
    actual.physical_start_claimed &&
    !actual.cancellation_requested() else {
    return Err(ForeignOriginal)
  }
  if resume_claim is Some((lease, at_ms)) &&
    !lease.permits_entry(
      actual,
      @publication.model_invocation_scope_cid(scope),
      at_ms,
    ) {
    return Err(ForeignOriginal)
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_originals",
    key: @publication.run_evidence_value_identity(attempt),
  }
  if !absent(target) {
    return Ok(None)
  }
  guard model_call_entry_journal_bound(
      request,
      definition,
      call,
      attempt,
      authority,
      MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Some(bound) &&
    before_construction(bound + target.key.length()) else {
    return Err(Limit)
  }
  guard model_call_entry_current(entry, prepared) else {
    return Err(ForeignOriginal)
  }
  project_model_call_entry_journal(
    entry,
    prepared,
    entry.admission,
    request,
    definition,
    bound,
  ).map(projection => {
    Some({
      original_run,
      target,
      ordinal: {
        target: model_call_entry_journal_ordinal_key(scope, slot),
        expected_revision: None,
        body: @utf8.encode(target.key),
      },
      meter_scope: @publication.model_invocation_scope_cid(scope),
      slot,
      count,
      restored_prefix: prepared.owner.state.restored_entry_prefix,
      projection,
    })
  })
}

///|
/// The original Run is a guard. The Entry and its ordinal commit together.
pub fn model_call_entry_journal_write_rows(
  selected : ModelCallEntryJournalWrite,
) -> (
  @publication_host.ClientJournalPhysicalExactRow,
  @publication_host.ClientJournalPhysicalMutation,
  @publication_host.ClientJournalPhysicalMutation,
) {
  (
    { namespace_name: "client_runs", row: selected.original_run, },
    {
      target: selected.target,
      expected_revision: None,
      body: selected.projection.body,
    },
    selected.ordinal,
  )
}

///|
/// Same-Entry readback after the caller has returned from its original
/// transaction. This is equally usable after a lost COMMIT reply, and it
/// neither acknowledges the original save nor resumes a Model call.
pub fn model_call_entry_journal_write_matches_saved(
  selected : ModelCallEntryJournalWrite,
  prepared : ModelPreparedCallSet,
  row : @publication_host.ClientJournalPhysicalRow,
) -> Bool {
  model_call_entry_journal_matches_saved(
    selected.projection,
    selected.projection.entry,
    prepared,
    row,
  )
}

///|
pub fn ModelCallEntryJournalWrite::ordinal(self : Self) -> Int32 {
  self.slot
}

///|
/// The settled Call must still own the exact Entry saved by this Write.
/// This checks lineage only and acknowledges neither record.
pub fn model_call_entry_journal_matches_settlement(
  selected : ModelCallEntryJournalWrite,
  settlement : ModelCallSettlement,
  scope_cid : String,
  attempt_cid : String,
) -> Bool {
  model_call_settlement_slot(settlement) == Some(selected.slot) &&
  matches_issued_model_call_entry(
    selected,
    settlement.owner,
    scope_cid,
    attempt_cid,
  )
}

///|
pub fn model_call_entry_journal_matches_stopped_attempt(
  selected : ModelCallEntryJournalWrite,
  prepared : ModelPreparedCallSet,
  slot : Int32,
  scope_cid : String,
  attempt_cid : String,
) -> Bool {
  slot == selected.slot &&
  @bounded.session_stopped(prepared.owner.session) &&
  matches_issued_model_call_entry(
    selected,
    prepared.owner,
    scope_cid,
    attempt_cid,
  )
}

///|
fn matches_issued_model_call_entry(
  selected : ModelCallEntryJournalWrite,
  execution : ModelExecution,
  scope_cid : String,
  attempt_cid : String,
) -> Bool {
  let entry = selected.projection.entry
  physical_equal(execution, entry.prepared.owner) &&
  execution.state.attempts.get(entry.slot) is Some(trace) &&
  physical_equal(trace, entry.trace) &&
  entry.gate_issued &&
  entry.send_started &&
  selected.meter_scope == scope_cid &&
  selected.target.key == attempt_cid
}
