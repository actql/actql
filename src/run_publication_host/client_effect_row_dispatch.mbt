///|
pub(all) enum ClientEffectRowDispatch {
  AppendEffectDispatch(
    Array[@effect.EffectLedgerEntry],
    @effect.EffectLedgerEntry,
  )
  RetainEffectDispatch(@effect.EffectLedgerEntry)
}

///|
pub(all) enum ClientEffectRowDispatchIssue {
  InvalidEffectDispatch
  EffectDispatchLedger(@effect.EffectLedgerIssue)
  EffectDispatchCapacity
}

///|
/// Plan a transition from the admitted original Ledger. Physical dispatch
/// still requires an acknowledged write and the provider's live admission.
pub fn client_plan_effect_row_dispatch(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
) -> Result[ClientEffectRowDispatch, ClientEffectRowDispatchIssue] {
  guard basis.effect_preview_cid ==
    checkpoint.artifact.checkpoint.required_artifact_cid &&
    basis.effect_preview_cid == key.effect_preview_cid &&
    basis.logical_request_scope_cid == client_request_scope_cid(request) &&
    basis.logical_item_locator_cid == locator.cid &&
    basis.dispatch_key_cid == key.cid else {
    return Err(InvalidEffectDispatch)
  }
  let prior = client_checkpoint_ledger_head(
    checkpoint.effect_ledger,
    locator.cid,
  )
  if prior is Some(entry) &&
    !@effect.effect_ledger_entry_matches_basis(entry, basis) {
    return Err(InvalidEffectDispatch)
  }
  let action = @effect.effect_row_recovery_action_for_entry(
    locator,
    basis.intent_fingerprint_cid,
    key,
    basis.canonical_request_cid,
    prior,
    false,
  )
  let limits = client_effect_ledger_wire_limits()
  let prepared = match (action, prior) {
    (@effect.PersistPrepared, None) =>
      match
        @effect.issue_prepared_effect_ledger_entry(
          basis,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(entry) => entry
        Err(issue) => return Err(EffectDispatchLedger(issue))
      }
    (@effect.ClaimPrepared, Some(entry)) => entry
    (
      @effect.ReconcilePossibleDispatch
      | @effect.ReconcileUnknown
      | @effect.ReturnApplied
      | @effect.ReturnAccepted
      | @effect.ReturnFailed,
      Some(entry),
    ) => return Ok(RetainEffectDispatch(entry))
    _ => return Err(InvalidEffectDispatch)
  }
  @effect.issue_next_effect_ledger_entry(
    prepared,
    "dispatching",
    None,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  .map_err(issue => EffectDispatchLedger(issue))
  .bind(dispatching => {
    let entries = checkpoint.effect_ledger.copy()
    if prior is None {
      entries.push(prepared)
    }
    entries.push(dispatching)
    if entries.length() > 128 {
      Err(EffectDispatchCapacity)
    } else {
      Ok(AppendEffectDispatch(entries, dispatching))
    }
  })
}
