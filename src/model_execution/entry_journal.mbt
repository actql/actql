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
  entry_identity : @publication.RunEvidenceValue,
  maximum : Int64,
) -> Int32? {
  // Fixed syntax and the longest slot spelling. Every escaped UTF-16 unit
  // of a borrowed field occupies at most six bytes in the existing writer.
  let fixed = "{\"attempt\":\"\",\"authority\":\"\",\"call\":\"\",\"entry_identity_cid\":\"sha256:0000000000000000000000000000000000000000000000000000000000000000\",\"entry_identity_wire\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"slot\":2147483647,\"version\":\"actql-native-model-call-original/0.1\"}"
    .length()
    .to_int64()
  let units = @publication.run_evidence_value_json(call).length().to_int64() +
    @publication.run_evidence_value_json(attempt).length().to_int64() +
    @publication.run_evidence_value_json(authority).length().to_int64() +
    @publication_host.client_request_scope_cid(request).length().to_int64() +
    @publication.publication_contract_identity(definition).length().to_int64()
  guard @encode.quoted_string_construction_extent(
      @publication.run_evidence_value_json(entry_identity),
    )
    is Some((identity_bytes, _)) &&
    @relation.checked_preparation_add_product(
      fixed + identity_bytes - 2L,
      units,
      6L,
    )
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
  entry_identity : @publication.RunEvidenceValue,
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
    @encode.key(writer, "entry_identity_cid")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_identity(entry_identity),
    )
    @encode.key(writer, "entry_identity_wire")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_json(entry_identity),
    )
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
  entry_identity : @publication.RunEvidenceValue,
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
      entry_identity,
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
  settled_at : Int64,
  maximum : Int32,
) -> Result[ModelCallSettlementJournalRecord, ModelCallEntryJournalIssue] {
  guard @admitted.epoch_milliseconds_timestamp(settled_at) is Some(at) else {
    return Err(ForeignOriginal)
  }
  let holdings = Array(capacity=leaves.length())
  encode_model_call_settlement_index(
    request,
    definition,
    slot,
    scope_cid,
    slot_cid,
    attempt_cid,
    authority,
    binding,
    entry_digest,
    leaves,
    maximum,
    settled_at=Some(at),
    collect=(holding, original) => holdings.push((holding, original)),
  ).map(body => { body, holdings, })
}

///|
/// Encode the same settlement index and holding identities for both local
/// callers. The installed timestamped index supplies its admitted time;
/// the existing native index omits it. Only the writer that needs holdings
/// for staging collects them.
pub fn encode_model_call_settlement_index(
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
  settled_at~ : String? = None,
  collect~ : (String, @publication.RunEvidenceValue) -> Unit = (_, _) => (),
) -> Result[Bytes, ModelCallEntryJournalIssue] {
  try {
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
    if settled_at is Some(at) {
      @encode.key(writer, "settled_at")
      @encode.string_value(writer, at)
    }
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
      collect(holding, original)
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
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(Limit)
    _ => Err(Encoding)
  }
}

///|
/// The current Run row, owned Entry projection and existing Store key selected
/// for a first write. No state here acknowledges the write or permits send.
priv enum ModelCallEntryJournalOriginal {
  LiveEntry(ModelCallEntryJournalProjection)
  ReconciledEntry(ModelResponseReconciliation)
}

///|
struct ModelCallEntryJournalWrite {
  original_run : @publication_host.ClientJournalPhysicalRow
  target : @publication_host.ClientJournalPhysicalKey
  ordinal : @publication_host.ClientJournalPhysicalMutation
  meter_scope : String
  slot : Int32
  count : Int32
  restored_prefix : ModelRestoredEntryPrefix?
  body : Bytes
  original : ModelCallEntryJournalOriginal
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
  let deferred = match resume_claim {
    Some((lease, at_ms)) => {
      guard lease.entry_identity_admission(
          actual,
          @publication.model_invocation_scope_cid(scope),
          at_ms,
        )
        is Some(facts) else {
        return Err(ForeignOriginal)
      }
      Some(facts)
    }
    None => None
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_originals",
    key: @publication.run_evidence_value_identity(attempt),
  }
  if !absent(target) {
    return Ok(None)
  }
  // The Entry has its own timestamp and Run deadline inside this Write.
  // Account and egress send authorization belong to the invocation's gate.
  guard @publication_host.observe_client_infer_dispatch_time(entry.admission)
    is Ok(observed_at) &&
    model_call_entry_current(entry, prepared) else {
    return Err(ForeignOriginal)
  }
  let (admitted_at, model_grant_expires_at, admission) = match deferred {
    Some(facts) => facts
    None => {
      let until = @publication.model_invocation_scope_valid_until(scope)
      (
        observed_at,
        until,
        @publication.Immediate(
          Json::object({
            "run_valid_until": Json::string(until),
            "dispatch_valid_until": Json::string(until),
            "parent_resume_fence": Json::null(),
          }),
        ),
      )
    }
  }
  guard @publication_host.client_seal_model_journal_entry_identity(scope, {
      ordinal: slot,
      attempt_index: 1L,
      attempt_cid: target.key,
      dispatch_authority_cid: @publication.run_evidence_value_identity(
        authority,
      ),
      admitted_at,
      model_grant_expires_at,
      admission,
    })
    is Ok(entry_identity) else {
    return Err(ForeignOriginal)
  }
  guard model_call_entry_journal_bound(
      request,
      definition,
      call,
      attempt,
      authority,
      entry_identity,
      MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Some(bound) &&
    before_construction(bound + target.key.length()) else {
    return Err(Limit)
  }
  project_model_call_entry_journal(
    entry,
    prepared,
    entry.admission,
    request,
    definition,
    entry_identity,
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
      body: projection.body,
      original: LiveEntry(projection),
    })
  })
}

///|
/// A provider response may settle its saved Entry after restart. The original
/// ordinal, attempt and authority are still required, and this proof cannot
/// serve as the acknowledgement of a first Entry Write.
pub fn prepare_reconciled_model_call_entry_journal_original(
  prepared : ModelPreparedCallSet,
  request : @publication_host.ClientRequestIdentity,
  run : @publication_host.ClientJournalPhysicalRow,
  saved_entry : @publication_host.ClientJournalPhysicalRow,
  slot : Int32,
  fund : (Int64) -> Bool,
) -> Result[ModelCallEntryJournalWrite, ModelCallEntryJournalIssue] {
  let state = prepared.owner.state
  guard prepared_model_current(prepared) &&
    prepared.scope is Some(scope) &&
    prepared_model_call_count(prepared) is Some(count) &&
    state.response_reconciliations.get(slot) is Some(token) &&
    token.adopted &&
    physical_equal(token.prepared, prepared) &&
    run.key == @publication_host.client_request_scope_cid(request) else {
    return Err(ForeignOriginal)
  }
  let saved = match
    read_saved_model_call_entry(scope, slot, request, saved_entry, fund) {
    Ok(saved) => saved
    Err(issue) => return Err(issue)
  }
  guard @publication.run_evidence_value_json(saved.attempt) ==
    @publication.run_evidence_value_json(token.attempt) &&
    @publication.run_evidence_value_json(saved.authority) ==
    @publication.run_evidence_value_json(token.authority) else {
    return Err(ForeignOriginal)
  }
  Ok({
    original_run: run,
    target: {
      namespace_name: "client_model_call_originals",
      key: saved_entry.key,
    },
    ordinal: {
      target: model_call_entry_journal_ordinal_key(scope, slot),
      expected_revision: None,
      body: @utf8.encode(saved_entry.key),
    },
    meter_scope: @publication.model_invocation_scope_cid(scope),
    slot,
    count,
    restored_prefix: state.restored_entry_prefix,
    body: saved_entry.body,
    original: ReconciledEntry(token),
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
    { target: selected.target, expected_revision: None, body: selected.body, },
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
  guard selected.original is LiveEntry(projection) else { return false }
  model_call_entry_journal_matches_saved(
    projection,
    projection.entry,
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
  guard model_call_settlement_slot(settlement) == Some(selected.slot) else {
    return false
  }
  match selected.original {
    LiveEntry(_) =>
      matches_issued_model_call_entry(
        selected,
        settlement.owner,
        scope_cid,
        attempt_cid,
      )
    ReconciledEntry(token) =>
      physical_equal(settlement.owner, token.prepared.owner) &&
      settlement.owner.state.response_reconciliations.get(selected.slot)
      is Some(current) &&
      physical_equal(token, current) &&
      token.adopted &&
      selected.meter_scope == scope_cid &&
      selected.target.key == attempt_cid
  }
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
/// Borrow the scope of this exact entered call after its execution has stopped.
/// The retained scope does not make the prepared inventory current again.
pub fn stopped_model_call_entry_scope(
  execution : ModelExecution,
  selected : ModelCallEntryJournalWrite,
) -> @publication.BoundModelInvocationScope? {
  guard selected.original is LiveEntry({ entry, .. }) else { return None }
  guard !execution.state.reclaimed &&
    @bounded.session_stopped(execution.session) &&
    entry.prepared.scope is Some(scope) &&
    matches_issued_model_call_entry(
      selected,
      execution,
      @publication.model_invocation_scope_cid(scope),
      selected.target.key,
    ) else {
    return None
  }
  Some(scope)
}

///|
fn matches_issued_model_call_entry(
  selected : ModelCallEntryJournalWrite,
  execution : ModelExecution,
  scope_cid : String,
  attempt_cid : String,
) -> Bool {
  guard selected.original is LiveEntry({ entry, .. }) else { return false }
  physical_equal(execution, entry.prepared.owner) &&
  execution.state.attempts.get(entry.slot) is Some(trace) &&
  physical_equal(trace, entry.trace) &&
  entry.gate_issued &&
  entry.send_started &&
  selected.meter_scope == scope_cid &&
  selected.target.key == attempt_cid
}
