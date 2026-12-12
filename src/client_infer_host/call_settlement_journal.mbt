///|
/// The paid settlement index and its exact original predecessors. A
/// prepared mutation is data and grants no settlement acknowledgement.
struct ModelCallSettlementJournalWrite {
  entry : @model.ModelCallEntryJournalWrite
  guards : Array[@publication_host.ClientJournalPhysicalExactRow]
  mutation : @publication_host.ClientJournalPhysicalMutation
  holdings : Array[(String, @publication.RunEvidenceValue)]
  outcome : @model.ModelCallSettlementOutcome
}

///|
/// The installed caller offers the index with its evidence holdings under
/// the same authenticated Publisher binding.
pub fn prepare_call_settlement_journal_write(
  active : Execution,
  proof : ModelCallSettlementOriginal,
  entry : @model.ModelCallEntryJournalWrite,
  request : @publication_host.ClientRequestIdentity,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  run_row : @publication_host.ClientJournalPhysicalRow,
  entry_row : @publication_host.ClientJournalPhysicalRow,
  before_run : (@publication_host.ClientRunJournalConstruction) -> Result[
    Unit,
    @publication_host.ClientJournalDecodingIssue,
  ],
  before_index : (Int32) -> Bool,
  absent : (@publication_host.ClientJournalPhysicalKey) -> Bool,
  settle_clock : () -> Int64?,
) -> Result[ModelCallSettlementJournalWrite?, @model.ModelCallEntryJournalIssue] {
  guard check_model_evidence_write_original(
      active,
      entry,
      request,
      publisher,
      run_row,
      entry_row,
      before_run,
      if proof.settlement is Some(_) {
        ObservedSettlement
      } else {
        StoppedSettlement
      },
    )
    is Some((definition, authority, binding)) else {
    return Err(@model.ForeignOriginal)
  }
  let (_, original_entry, ordinal) = @model.model_call_entry_journal_write_rows(
    entry,
  )
  guard matches_call_settlement_entry(entry, proof) else {
    return Err(@model.ForeignOriginal)
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_settlements",
    key: proof.attempt_cid,
  }
  if !absent(target) {
    return Ok(None)
  }
  let index_limit = @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES
  if !before_index(index_limit) {
    return Err(@model.Limit)
  }
  guard matches_call_settlement_entry(entry, proof) &&
    settle_clock() is Some(settled_at) else {
    return Err(@model.ForeignOriginal)
  }
  @model.encode_model_call_settlement_journal(
    request,
    definition,
    proof.slot,
    proof.scope_cid,
    proof.slot_cid,
    proof.attempt_cid,
    authority,
    binding,
    "sha256:" + @sha.hex(entry_row.body),
    proof.leaves,
    settled_at,
    index_limit,
  ).map(encoded => {
    Some({
      entry,
      guards: [
        { namespace_name: "client_runs", row: run_row, },
        {
          namespace_name: original_entry.target.namespace_name,
          row: entry_row,
        },
        {
          namespace_name: ordinal.target.namespace_name,
          row: { key: ordinal.target.key, revision: 0L, body: ordinal.body, },
        },
      ],
      mutation: { target, expected_revision: None, body: encoded.body, },
      holdings: encoded.holdings,
      outcome: proof.outcome,
    })
  })
}

///|
pub fn ModelCallSettlementJournalWrite::outcome(
  self : Self,
) -> @model.ModelCallSettlementOutcome {
  self.outcome
}

///|
pub fn ModelCallSettlementJournalWrite::holdings(
  self : Self,
) -> Array[(String, @publication.RunEvidenceValue)] {
  self.holdings.copy()
}

///|
pub fn call_settlement_journal_write_rows(
  plan : ModelCallSettlementJournalWrite,
) -> (
  Array[@publication_host.ClientJournalPhysicalExactRow],
  @publication_host.ClientJournalPhysicalMutation,
) {
  (plan.guards.copy(), plan.mutation)
}

///|
pub fn call_settlement_journal_capacity_target(
  plan : ModelCallSettlementJournalWrite,
) -> @publication_host.ClientJournalPhysicalKey {
  @model.model_call_entry_journal_capacity_target(plan.entry)
}

///|
pub fn call_settlement_journal_capacity_successor(
  plan : ModelCallSettlementJournalWrite,
  previous : (Int64, Int64)?,
  namespace_totals : (Int64, Int64, Int64),
  store_reservations : Int64,
  maximum_scope_bytes : Int64,
  maximum_reservations : Int64,
  preceding_slot~ : ((Int32) -> Result[Bool, @model.ModelCallEntryJournalIssue])? = None,
) -> Result[
  @model.ModelCallEntryJournalCapacity,
  @model.ModelCallEntryJournalIssue,
] {
  @model.model_call_settlement_journal_capacity_successor(
    plan.entry,
    plan.mutation.body.length().to_int64(),
    previous,
    namespace_totals,
    store_reservations,
    maximum_scope_bytes,
    maximum_reservations,
    preceding_slot~,
  )
}

///|
/// A separate read observes data only, including after COMMIT uncertainty.
pub fn call_settlement_journal_matches_saved(
  plan : ModelCallSettlementJournalWrite,
  row : @publication_host.ClientJournalPhysicalRow,
) -> Bool {
  row.revision == 0L &&
  row.key == plan.mutation.target.key &&
  row.body == plan.mutation.body
}

///|
fn matches_call_settlement_entry(
  entry : @model.ModelCallEntryJournalWrite,
  proof : ModelCallSettlementOriginal,
) -> Bool {
  match proof.settlement {
    Some(settlement) =>
      @model.model_call_entry_journal_matches_settlement(
        entry,
        settlement,
        proof.scope_cid,
        proof.attempt_cid,
      )
    None =>
      @model.model_call_entry_journal_matches_stopped_attempt(
        entry,
        proof.prepared,
        proof.slot,
        proof.scope_cid,
        proof.attempt_cid,
      )
  }
}

///|
priv enum ModelEvidenceWriteKind {
  ObservedSettlement
  StoppedSettlement
  StoppedEntry
}

///|
fn check_model_evidence_write_original(
  active : Execution,
  entry : @model.ModelCallEntryJournalWrite,
  request : @publication_host.ClientRequestIdentity,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  run_row : @publication_host.ClientJournalPhysicalRow,
  entry_row : @publication_host.ClientJournalPhysicalRow,
  before_run : (@publication_host.ClientRunJournalConstruction) -> Result[
    Unit,
    @publication_host.ClientJournalDecodingIssue,
  ],
  kind : ModelEvidenceWriteKind,
) -> (@publication.PublicationContract, String, String)? {
  guard active.run_binding is Some(run) &&
    run_row.key == @publication_host.client_request_scope_cid(request) &&
    run_row.revision >= 0L &&
    run_row.body.length() <= @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES &&
    @publication_host.client_local_node_values_publication_binding_originals(
      publisher,
      run.definition,
    )
    is Some((authority, binding)) else {
    return None
  }
  let (entry_run, original_entry, _) = @model.model_call_entry_journal_write_rows(
    entry,
  )
  guard entry_run.row.key == run_row.key &&
    entry_row.key == original_entry.target.key &&
    entry_row.revision == 0L &&
    entry_row.body == original_entry.body &&
    @publication_host.decode_client_run_journal_row_with_retained_identity(
      run_row.body,
      request,
      run.definition,
      require_retained_identity=true,
      before_construction=Some(before_run),
    )
    is Ok((record, _, _)) &&
    record.dispatch_reserved &&
    record.physical_start_claimed &&
    // An already accepted response may settle this exact Entry after
    // cancellation. A stopped proof alone does not authorize settlement.
    (match kind {
      ObservedSettlement | StoppedEntry => true
      StoppedSettlement => !record.cancellation_requested()
    }) &&
    record.publication_binding == Some(binding) else {
    return None
  }
  Some((run.definition, authority, binding))
}

///|
/// Authenticate the same started Run and Entry when retaining stopped evidence.
/// This evidence can be retained after cancellation and cannot settle the call.
pub fn prepare_stopped_unknown_model_holdings(
  active : Execution,
  original : StoppedUnknownModelOriginal,
  request : @publication_host.ClientRequestIdentity,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  run_row : @publication_host.ClientJournalPhysicalRow,
  entry_row : @publication_host.ClientJournalPhysicalRow,
  before_run : (@publication_host.ClientRunJournalConstruction) -> Result[
    Unit,
    @publication_host.ClientJournalDecodingIssue,
  ],
) -> Array[(String, @publication.RunEvidenceValue)]? {
  guard check_model_evidence_write_original(
      active,
      original.entry,
      request,
      publisher,
      run_row,
      entry_row,
      before_run,
      StoppedEntry,
    )
    is Some((definition, authority, _)) else {
    return None
  }
  let holdings = Array(capacity=original.leaves.length())
  for leaf in original.leaves {
    guard @publication.model_scoped_private_holding_cid(
        definition,
        authority,
        original.scope_cid,
        original.slot_cid,
        original.attempt_cid,
        1,
        "entered",
        @publication.run_evidence_value_name(leaf),
      )
      is Some(key) else {
      return None
    }
    holdings.push((key, leaf))
  }
  Some(holdings)
}
