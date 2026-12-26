///|
/// The original adopted Account is retained as the Host policy in the
/// checked Run authorization. This read-only evidence cannot grant a write.
fn ClientRunObservationOriginals::direct_effect_account(
  self : Self,
  run : ClientRunJournalEncoding,
) -> String? {
  let authorization = @publication.run_evidence_value_data(self.authorization)
  guard self.definition_cid ==
    @publication.publication_contract_identity(run.definition) &&
    @canonical.object_field(authorization, "execution_context_cid")
    is Some(@canonical.String(context)) &&
    context == client_request_authority_scope_cid(run.request) &&
    @canonical.object_field(authorization, "host_policy_cid")
    is Some(@canonical.String(account)) &&
    valid_client_request_cid(account) else {
    return None
  }
  Some(account)
}

///|
fn ClientRunObservationOriginals::matches_direct_file_response(
  self : Self,
  run : ClientRunJournalEncoding,
  dispatch : @effect.EffectLedgerEntry,
  response : @publication.EffectFileOperationReceipt,
) -> Bool {
  let operation = response.operation
  run.checkpoint is None &&
  dispatch.state is @effect.Dispatching &&
  operation.authority is FileAccountAllow(account) &&
  self.direct_effect_account(run) == Some(account) &&
  operation.authorization_context_cid ==
  client_request_authority_scope_cid(run.request) &&
  operation.effect_preview_cid == dispatch.effect_preview_cid &&
  operation.member_preview_cid == dispatch.original_membership_cid &&
  operation.row_preview_cid == dispatch.intent_fingerprint_cid &&
  operation.canonical_request_cid == dispatch.canonical_request_cid &&
  operation.dispatch_entry_cid == dispatch.cid
}

///|
/// Bind the current Allow to the compiler evidence of the same claimed Run.
/// The Host must still check every physical gate against the current Account.
pub fn ClientDirectEffectLedgerPlan::bind_original_file_account(
  self : Self,
  allowed : ClientEffectAllowedRun,
  account_cid : String,
) -> Result[Self, ClientEffectRowDispatchIssue] {
  guard self.entries.all(entry => entry.state is @effect.Prepared) &&
    self.file_original is None &&
    capture_client_effect_run_observation_originals(
      allowed.compilation.owner,
      allowed,
      self.run.definition,
    )
    is Ok(original) &&
    original.direct_effect_account(self.run) == Some(account_cid) else {
    return Err(InvalidEffectDispatch)
  }
  let progress = client_effect_ledger_progress(
    self.anchor_cid,
    self.preview_cid,
    self.entries,
    self.run_row.key,
    original.definition_cid,
    Some(self.bundle),
    self.suffix,
    self.witness.revision,
    Map([]),
  )
  Ok({ ..self, file_original: Some(original), file_progress: Some(progress), })
}

///|
// The first-start owner discards this working prefix on cancellation,
// a refused CAS or an uncertain COMMIT. Staging a successor consumes the
// previous generation even if a caller retains its old plan.
fn ClientDirectEffectLedgerPlan::current_prefix(self : Self) -> Bool {
  guard self.file_progress is Some(progress) else { return true }
  progress.matches_prefix(self.anchor_cid, self.preview_cid, self.entries) &&
  progress.bundle is Some(frame) &&
  frame.cid == self.bundle.cid &&
  progress.revision == self.witness.revision &&
  progress.suffix == self.suffix
}

///|
/// The replacement has already returned. Append its exact bytes, operation
/// receipt, row receipt and terminal entry under the original dispatch CAS.
/// No physical mutation or second send is available from this plan.
pub fn ClientDirectEffectLedgerPlan::prepare_file_outcome(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  claim : ClientEffectDispatchClaim,
  dispatch : @effect.EffectLedgerEntry,
  saved : @publication.EffectFileOperationReceipt,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[Self, ClientEffectRowDispatchIssue] {
  let bounds = client_effect_receipt_wire_limits()
  guard self.file_progress is Some(progress) &&
    self.current_prefix() &&
    self.file_original is Some(original) &&
    original.matches_direct_file_response(self.run, dispatch, saved) &&
    @publication.effect_preview_run_identity(preview) ==
    @publication.publication_contract_identity(self.run.definition) &&
    @publication.effect_preview_semantic_identity(preview) == self.preview_cid &&
    claim.belongs_to(self.run_row.key, self.preview_cid) &&
    @effect.effect_ledger_entry_matches_basis(dispatch, claim.basis) &&
    progress.head(claim.locator.cid) is Some(head) &&
    head.cid == dispatch.cid &&
    head.wire == dispatch.wire else {
    return Err(InvalidEffectDispatch)
  }
  let body = saved.replacement_bytes()
  guard body.length() <= CLIENT_EFFECT_SAVED_RESPONSE_BYTES &&
    before_encode(
      body.length() + 2 * bounds.max_wire_bytes,
      2 * bounds.max_nodes,
      bounds.max_depth,
    )
    is Ok(_) else {
    return Err(EffectDispatchCapacity)
  }
  let ledger = client_effect_ledger_wire_limits()
  guard @effect.issue_effect_row_receipt_and_terminal_entry(
      preview,
      member_index,
      row_index,
      client_request_logical_scope(self.run.request),
      claim.locator,
      claim.key,
      head,
      progress.history(claim.locator.cid),
      dispatch,
      FileOutcome(saved),
      (bounds.max_wire_bytes, bounds.max_nodes, bounds.max_depth),
      (ledger.max_wire_bytes, ledger.max_nodes, ledger.max_depth),
    )
    is Ok((receipt, terminal)) &&
    terminal.state is @effect.Applied &&
    terminal.outcome_receipt_cid is Some(receipt_cid) else {
    return Err(InvalidEffectDispatch)
  }
  let metadata = @utf8.encode(
    @publication.effect_file_operation_receipt_wire(saved),
  )
  let wire = @publication.publication_contract_json(receipt)
  let suffix = client_effect_file_evidence(
    self.suffix,
    dispatch.cid,
    metadata,
    terminal.cid,
    receipt_cid,
  )
  self
  .stage_entries([terminal], suffix, before_encode, responses=1L)
  .map(next => {
    let mutations = next.write.mutations.iter().collect()
    for
      (namespace_name, key, body) in [
        ("client_effect_response_meta", dispatch.cid, metadata),
        ("client_effect_response_bytes", dispatch.cid, body),
        ("client_effect_row_receipt", receipt_cid, @utf8.encode(wire)),
      ] {
      mutations.push({
        target: { namespace_name, key, },
        expected_revision: None,
        body,
      })
    }
    {
      ..next,
      write: { ..next.write, mutations: FixedArray::from_array(mutations), },
    }
  })
}
