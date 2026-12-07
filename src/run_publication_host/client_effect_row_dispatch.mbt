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
  let (suffix, responses) = match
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
  let durable_entries = checkpoint.effect_ledger
    .iter()
    .filter(entry => entry.state != @effect.Prepared)
    .count()
  guard witness.key == row.key &&
    witness.revision == (durable_entries + responses).to_int64() &&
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
