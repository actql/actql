///|
pub(all) enum ClientEffectRowDispatch[Write] {
  AppendEffectDispatch(Write, @effect.EffectLedgerEntry)
  RetainEffectDispatch(@effect.EffectLedgerEntry)
}

///|
pub(all) enum ClientEffectRowDispatchIssue {
  InvalidEffectDispatch
  EffectDispatchLedger(@effect.EffectLedgerIssue)
  EffectDispatchCapacity
}

///|
pub(all) struct ClientEffectDispatchClaim {
  locator : @effect.LogicalItemLocator
  key : @effect.EffectDispatchKey
  basis : @effect.EffectLedgerBasis
}

///|
pub(all) enum ClientEffectDispatchBatch[Changes] {
  AppendEffectDispatchBatch(
    Changes,
    FixedArray[@effect.EffectLedgerEntry],
    FixedArray[@effect.EffectRowAction],
  )
  RetainEffectDispatchBatch(FixedArray[@effect.EffectRowAction])
}

///|
priv enum EffectRowDispatchTransition {
  ClaimRow(
    @effect.EffectRowAction,
    @effect.EffectLedgerEntry?,
    @effect.EffectLedgerEntry,
  )
  KeepRow(@effect.EffectRowAction, @effect.EffectLedgerEntry)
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
) -> Result[
  ClientEffectRowDispatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  let prior = client_checkpoint_ledger_head(
    checkpoint.effect_ledger,
    locator.cid,
  )
  match
    effect_row_dispatch_transition(
      client_request_scope_cid(request),
      checkpoint.artifact.checkpoint.required_artifact_cid,
      { locator, key, basis, },
      prior,
    ) {
    Ok(KeepRow(_, entry)) => Ok(RetainEffectDispatch(entry))
    Ok(ClaimRow(_, prepared, dispatching)) => {
      let count = if prepared is Some(_) { 2 } else { 1 }
      if checkpoint.effect_ledger.length() + count > 128 {
        return Err(EffectDispatchCapacity)
      }
      let entries = checkpoint.effect_ledger.copy()
      if prepared is Some(entry) {
        entries.push(entry)
      }
      entries.push(dispatching)
      Ok(AppendEffectDispatch(entries, dispatching))
    }
    Err(issue) => Err(issue)
  }
}

///|
fn effect_row_dispatch_transition(
  scope : String,
  preview : String,
  claim : ClientEffectDispatchClaim,
  prior : @effect.EffectLedgerEntry?,
) -> Result[EffectRowDispatchTransition, ClientEffectRowDispatchIssue] {
  let { locator, key, basis, } = claim
  guard basis.effect_preview_cid == preview &&
    basis.effect_preview_cid == key.effect_preview_cid &&
    basis.logical_request_scope_cid == scope &&
    basis.logical_item_locator_cid == locator.cid &&
    basis.dispatch_key_cid == key.cid else {
    return Err(InvalidEffectDispatch)
  }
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
    ) => return Ok(KeepRow(action, entry))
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
  .map(dispatching => {
    ClaimRow(
      action,
      if prior is None {
        Some(prepared)
      } else {
        None
      },
      dispatching,
    )
  })
}

///|
/// Claims come from one admitted physical request. A retained row leaves
/// the entire batch unchanged and preserves the actions in request order.
pub fn client_plan_effect_row_dispatch_batch(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  claims : FixedArray[ClientEffectDispatchClaim],
) -> Result[
  ClientEffectDispatchBatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  guard claims is [first, ..] else { return Err(InvalidEffectDispatch) }
  if claims.length() > CLIENT_EFFECT_DISPATCH_RUN_ROWS {
    return Err(EffectDispatchCapacity)
  }
  let scope = client_request_scope_cid(request)
  let preview = checkpoint.artifact.checkpoint.required_artifact_cid
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in checkpoint.effect_ledger {
    heads[entry.logical_item_locator_cid] = entry
  }
  let locators : Set[String] = Set([])
  let keys : Set[String] = Set([])
  let actions : Array[@effect.EffectRowAction] = []
  let new_entries : Array[@effect.EffectLedgerEntry] = []
  let dispatching : Array[@effect.EffectLedgerEntry] = []
  let mut rows = heads.length()
  for claim in claims {
    guard claim.basis.canonical_request_cid == first.basis.canonical_request_cid &&
      !locators.contains(claim.locator.cid) &&
      !keys.contains(claim.key.cid) &&
      @effect.effect_batch_rows_share_member(
        first.locator,
        first.key,
        claim.locator,
        claim.key,
      ) else {
      return Err(InvalidEffectDispatch)
    }
    locators.insert(claim.locator.cid)
    keys.insert(claim.key.cid)
    let prior = heads.get(claim.locator.cid)
    match effect_row_dispatch_transition(scope, preview, claim, prior) {
      Ok(ClaimRow(action, prepared, dispatch)) => {
        actions.push(action)
        if prepared is Some(entry) {
          rows += 1
          new_entries.push(entry)
        }
        new_entries.push(dispatch)
        dispatching.push(dispatch)
      }
      Ok(KeepRow(action, _)) => actions.push(action)
      Err(issue) => return Err(issue)
    }
  }
  let actions = FixedArray::from_array(actions)
  if dispatching.length() != claims.length() {
    return Ok(RetainEffectDispatchBatch(actions))
  }
  if rows > CLIENT_EFFECT_DISPATCH_RUN_ROWS {
    return Err(EffectDispatchCapacity)
  }
  Ok(
    AppendEffectDispatchBatch(
      new_entries,
      FixedArray::from_array(dispatching),
      actions,
    ),
  )
}

///|
pub(all) enum ClientEffectDispatchWriteIssue[E] {
  DispatchRead(E)
  DispatchOriginalChanged
  DispatchPlanRefused(ClientEffectRowDispatchIssue)
  DispatchEncoding(ClientEffectResolutionOriginalIssue)
}

///|
/// Plan both original Run changes after admission in the same Journal Write.
/// The old response and receipt suffix is authenticated once on that loan.
pub fn[E] ClientEffectClosedOriginal::prepare_dispatch_write(
  self : Self,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  ClientEffectRowDispatch[ClientJournalPhysicalWritePlan],
  ClientEffectDispatchWriteIssue[E],
] {
  guard self.current is Some((row, (run, policy, observation))) else {
    return Err(DispatchOriginalChanged)
  }
  let witness = match
    read(
      "client_effect_custody",
      row.key,
      client_effect_ledger_wire_limits().max_wire_bytes.to_int64(),
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(DispatchOriginalChanged)
    Err(issue) => return Err(DispatchRead(issue))
  }
  let checkpoint = self.checkpoint
  guard client_effect_ledger_base_text(run.request, run.definition, checkpoint)
    is Some(base) else {
    return Err(DispatchOriginalChanged)
  }
  let receipt_limits = client_effect_receipt_wire_limits()
  let (suffix, revision) = match
    client_effect_ledger_original_suffix(
      checkpoint,
      entry => {
        let response_limit = CLIENT_EFFECT_SAVED_RESPONSE_BYTES
        read(
          "client_effect_response_meta",
          entry.cid,
          receipt_limits.max_wire_bytes.to_int64(),
        )
        .bind(meta => {
          read(
            "client_effect_response_bytes",
            entry.cid,
            response_limit.to_int64(),
          ).map(body => (meta, body))
        })
        .map_err(issue => DispatchRead(issue))
        .bind(pair => {
          match pair {
            (None, None) => Ok(None)
            (Some(meta), Some(body)) if meta.revision == 0L &&
              body.revision == 0L &&
              admit_client_effect_response_protocol(
                meta.body,
                body.body,
                entry.cid,
                response_limit,
                receipt_limits,
              )
              is Some(protocol) &&
              protocol.matches_original_dispatch(
                run.request,
                Some(checkpoint),
                entry,
              ) => Ok(Some(meta.body))
            _ => Err(DispatchOriginalChanged)
          }
        })
      },
      entry => {
        guard entry.outcome_receipt_cid is Some(cid) else {
          return Err(DispatchOriginalChanged)
        }
        read(
          "client_effect_row_receipt",
          cid,
          receipt_limits.max_wire_bytes.to_int64(),
        )
        .map_err(issue => DispatchRead(issue))
        .bind(row => {
          guard row is Some(row) &&
            row.revision == 0L &&
            admit_client_effect_outcome_receipt(entry, row.body, receipt_limits)
            is Some(receipt) else {
            return Err(DispatchOriginalChanged)
          }
          Ok(receipt)
        })
      },
      DispatchOriginalChanged,
    ) {
    Ok(evidence) => evidence
    Err(issue) => return Err(issue)
  }
  guard witness.key == row.key &&
    witness.revision == revision &&
    witness.body == @utf8.encode(base + suffix) else {
    return Err(DispatchOriginalChanged)
  }
  client_plan_effect_row_dispatch(run.request, checkpoint, locator, key, basis)
  .map_err(issue => DispatchPlanRefused(issue))
  .bind(action => {
    match action {
      RetainEffectDispatch(entry) => Ok(RetainEffectDispatch(entry))
      AppendEffectDispatch(entries, dispatch) => {
        let next = { ..checkpoint, effect_ledger: entries, }
        guard client_effect_ledger_base_text(run.request, run.definition, next)
          is Some(next_base) else {
          return Err(DispatchOriginalChanged)
        }
        encode_effect_checkpoint_on_run(
          run,
          policy,
          observation,
          next,
          Some(before_encode),
        )
        .map_err(issue => DispatchEncoding(issue))
        .map(body => {
          let plan : ClientJournalPhysicalWritePlan = {
            exact_replacement: None,
            guards: [
              { namespace_name: "client_runs", row, },
              { namespace_name: "client_effect_custody", row: witness, },
            ],
            mutations: [
              {
                target: { namespace_name: "client_runs", key: row.key, },
                expected_revision: Some(row.revision),
                body,
              },
              {
                target: {
                  namespace_name: "client_effect_custody",
                  key: row.key,
                },
                expected_revision: Some(witness.revision),
                body: @utf8.encode(next_base + suffix),
              },
            ],
          }
          AppendEffectDispatch(plan, dispatch)
        })
      }
    }
  })
}
