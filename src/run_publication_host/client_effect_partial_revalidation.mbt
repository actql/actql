///|
fn client_checkpoint_ledger_heads(
  entries : Array[@effect.EffectLedgerEntry],
) -> Array[@effect.EffectLedgerEntry] {
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in entries {
    heads[entry.logical_item_locator_cid] = entry
  }
  heads.iter().map(item => item.1).collect()
}

///|
fn effect_is_partially_applied(
  heads : Array[@effect.EffectLedgerEntry],
) -> Bool {
  heads.any(@effect.EffectLedgerEntry::has_definite_receipt) &&
  heads.any(entry => entry.state is @effect.Prepared) &&
  heads.all(entry => {
    entry.has_definite_receipt() || entry.state is @effect.Prepared
  })
}

///|
/// This partition is eligible only for terminal recording, never to send.
pub fn ClientEffectClosedOriginal::has_partially_applied_effect(
  self : Self,
) -> Bool {
  effect_is_partially_applied(
    client_checkpoint_ledger_heads(self.checkpoint.effect_ledger),
  )
}

///|
/// Admit the complete Preview partition and the original receipt witness on
/// the same writer transaction that will complete the refused Run.
pub fn[E] ClientEffectClosedOriginal::prepare_partial_revalidation_refusal(
  self : Self,
  definition_cid : String,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  preview : @publication.EffectPreviewIdentity,
  clock : () -> Int64,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  (ClientEffectRevalidationReceipt, ClientJournalPhysicalWritePlan),
  ClientEffectDispatchWriteIssue[E],
] {
  let changed = DispatchOriginalChanged
  let capacity = DispatchPlanRefused(EffectDispatchCapacity)
  let checkpoint = self.checkpoint
  let heads = client_checkpoint_ledger_heads(checkpoint.effect_ledger)
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  guard self.companion &&
    checkpoint.settlement_only &&
    checkpoint.effect_authorization is Some(_) &&
    checkpoint.binding != binding &&
    checkpoint.unknown_effects.is_empty() &&
    checkpoint.artifact.checkpoint.required_artifact_cid == preview_cid &&
    self.current is Some((row, (run, policy, observation))) &&
    @publication.publication_contract_identity(run.definition) == definition_cid &&
    !run.cancellation_requested() &&
    self.owns_resume_claim(intent_id, claim) &&
    checkpoint.resume_intent is Some(intent) &&
    effect_is_partially_applied(heads) else {
    return Err(changed)
  }
  let scope = client_request_scope_cid(run.request)
  let by_key : Map[(String, String), @effect.EffectLedgerEntry] = Map([])
  for head in heads {
    let key = (head.original_membership_cid, head.dispatch_key_cid)
    guard head.logical_request_scope_cid == scope &&
      head.effect_preview_cid == preview_cid &&
      !by_key.contains(key) else {
      return Err(changed)
    }
    by_key[key] = head
  }
  let receipts : Map[String, @publication.PublicationContract] = Map([])
  let (witness, _, _) = match
    read_effect_dispatch_witness(
      run,
      checkpoint,
      row.key,
      read,
      receipt_found=Some((entry, receipt) => {
        receipts[entry.logical_item_locator_cid] = receipt
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let bounds = client_effect_receipt_wire_limits()
  let members = []
  for index in 0..<@publication.effect_preview_member_count(preview) {
    guard @publication.effect_preview_member_identity(preview, index)
      is Some(member_cid) &&
      @publication.effect_preview_row_count(preview, index) is Some(rows) else {
      return Err(changed)
    }
    let member_heads = Array(capacity=rows)
    let member_receipts = Array(capacity=rows)
    for ordinal in 0..<rows {
      guard @publication.effect_preview_row_key(preview, index, ordinal)
        is Some(key) &&
        by_key.get((member_cid, key)) is Some(head) else {
        return Err(changed)
      }
      by_key.remove((member_cid, key))
      member_heads.push(Some(head))
      member_receipts.push(receipts.get(head.logical_item_locator_cid))
    }
    if fund(bounds.max_wire_bytes, bounds.max_nodes, bounds.max_depth) is Err(_) {
      return Err(capacity)
    }
    guard @effect.issue_effect_member_receipt_from_recovered_rows(
        preview,
        index,
        member_heads,
        member_receipts,
        bounds.max_wire_bytes,
        bounds.max_nodes,
        bounds.max_depth,
        allow_prepared=true,
      )
      is Ok(member_receipt) else {
      return Err(changed)
    }
    members.push(member_receipt)
  }
  guard by_key.is_empty() else { return Err(changed) }
  if fund(bounds.max_wire_bytes, bounds.max_nodes, bounds.max_depth) is Err(_) {
    return Err(capacity)
  }
  guard @publication.issue_effect_set_apply_receipt_from_members(
      preview,
      members,
      Array::make(members.length(), false),
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
    )
    is Ok(set) else {
    return Err(changed)
  }
  let now = clock()
  guard @checkpoint.decide_resume_fence(intent, claim, now) ==
    @checkpoint.FenceCurrent &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(DispatchEncoding(ResumeFenceStale))
  }
  let limits = client_checkpoint_journal_limits()
  guard @checkpoint.issue_revalidation_failed_run_state(
      checkpoint.state.run_id,
      at,
      checkpoint.declared_results,
      [],
      limits,
    ).bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    is Ok(state) else {
    return Err(changed)
  }
  let successor = {
    ..checkpoint,
    updated_at: at,
    state,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
    settlement_only: false,
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    successor,
    Some(fund),
    companion=self.companion,
  )
  .map(body => {
    (
      { set, members, },
      effect_run_checkpoint_plan(row, body, [
        { namespace_name: "client_runs", row, },
        { namespace_name: "client_effect_custody", row: witness, },
      ]),
    )
  })
  .map_err(issue => DispatchEncoding(issue))
}
