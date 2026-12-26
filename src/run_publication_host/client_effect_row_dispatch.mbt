///|
pub(all) enum ClientEffectRowDispatch[Write] {
  AppendEffectDispatch(Write, @effect.EffectLedgerEntry)
  RetainEffectDispatch(@effect.EffectLedgerEntry)
  NoEffectDispatch
}

///|
pub(all) enum ClientEffectRowDispatchIssue {
  InvalidEffectDispatch
  EffectDispatchLedger(@effect.EffectLedgerIssue)
  EffectDispatchCapacity
  EffectDispatchNeedsReconciliation
}

///|
pub(all) struct ClientEffectDispatchClaim {
  locator : @effect.LogicalItemLocator
  key : @effect.EffectDispatchKey
  basis : @effect.EffectLedgerBasis
}

///|
fn ClientEffectDispatchClaim::belongs_to(
  self : Self,
  scope : String,
  preview : String,
) -> Bool {
  self.basis.effect_preview_cid == preview &&
  self.basis.effect_preview_cid == self.key.effect_preview_cid &&
  self.basis.logical_request_scope_cid == scope &&
  self.basis.logical_item_locator_cid == self.locator.cid &&
  self.basis.dispatch_key_cid == self.key.cid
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
    @effect.EffectLedgerEntry,
    @effect.EffectLedgerEntry,
  )
  KeepRow(@effect.EffectRowAction, @effect.EffectLedgerEntry)
  RowNotAdmitted
}

///|
/// Plan a transition from the admitted original Ledger. Physical dispatch
/// still requires an acknowledged write and the provider's live admission.
/// Only a new dispatch needs the original approval to still be current.
pub fn client_plan_effect_row_dispatch(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  admit_new : () -> Bool,
  progress~ : ClientEffectLedgerProgress? = None,
  before_append~ : (Int32) -> Bool = _ => true,
) -> Result[
  ClientEffectRowDispatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  let prior = match progress {
    Some(index) if index.scope == client_request_scope_cid(request) &&
      index.matches(checkpoint) => index.head(locator.cid)
    Some(_) => return Err(InvalidEffectDispatch)
    None => client_checkpoint_ledger_head(checkpoint.effect_ledger, locator.cid)
  }
  match
    effect_row_dispatch_transition(
      client_request_scope_cid(request),
      checkpoint.artifact.checkpoint.required_artifact_cid,
      { locator, key, basis, },
      prior,
      admit_new,
    ) {
    Ok(KeepRow(_, entry)) => Ok(RetainEffectDispatch(entry))
    Ok(RowNotAdmitted) => Ok(NoEffectDispatch)
    Ok(ClaimRow(action, prepared, dispatching)) => {
      let persist_prepared = action is @effect.PersistPrepared
      let count = if persist_prepared { 2 } else { 1 }
      // A new dispatch must leave room for Unknown and its eventual receipt.
      if !client_effect_history_work_fits(
          checkpoint.effect_ledger.length().to_int64() + count.to_int64() + 2L,
        ) {
        return Err(EffectDispatchCapacity)
      }
      if !before_append(count) {
        return Err(EffectDispatchCapacity)
      }
      let delta = if persist_prepared {
        [prepared, dispatching]
      } else {
        [dispatching]
      }
      let entries = match progress {
        None => checkpoint.effect_ledger + delta
        Some(index) =>
          match index.append(delta) {
            Some(next) => next
            None => return Err(InvalidEffectDispatch)
          }
      }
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
  admit_new : () -> Bool,
) -> Result[EffectRowDispatchTransition, ClientEffectRowDispatchIssue] {
  let { locator, key, basis, } = claim
  guard claim.belongs_to(scope, preview) else {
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
  if !admit_new() {
    return Ok(RowNotAdmitted)
  }
  issue_effect_dispatch_successor(prepared).map(dispatching => {
    ClaimRow(action, prepared, dispatching)
  })
}

///|
fn issue_effect_dispatch_successor(
  prepared : @effect.EffectLedgerEntry,
) -> Result[@effect.EffectLedgerEntry, ClientEffectRowDispatchIssue] {
  let limits = client_effect_ledger_wire_limits()
  @effect.issue_next_effect_ledger_entry(
    prepared,
    "dispatching",
    None,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).map_err(issue => EffectDispatchLedger(issue))
}

///|
/// An observation of the same possibly-sent attempt may leave it Unknown.
/// The original terminal receipt remains the only way to settle that attempt.
pub fn client_effect_unknown_successor(
  head : @effect.EffectLedgerEntry,
) -> Result[@effect.EffectLedgerEntry, @effect.EffectLedgerIssue] {
  if head.state is @effect.Unknown {
    return Ok(head)
  }
  let limits = client_effect_ledger_wire_limits()
  @effect.issue_next_effect_ledger_entry(
    head,
    "unknown",
    None,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
}

///|
/// Only a transaction's already prepared rows can get a fresh send permit.
fn plan_prepared_effect_dispatch_batch(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  claims : FixedArray[ClientEffectDispatchClaim],
) -> Result[
  ClientEffectDispatchBatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  plan_prepared_effect_ledger_batch(
    client_request_scope_cid(request),
    checkpoint.artifact.checkpoint.required_artifact_cid,
    checkpoint.effect_ledger,
    claims,
  )
}

///|
fn plan_prepared_effect_ledger_batch(
  scope : String,
  preview : String,
  entries : Array[@effect.EffectLedgerEntry],
  claims : FixedArray[ClientEffectDispatchClaim],
  serial~ : ClientEffectLedgerProgress? = None,
) -> Result[
  ClientEffectDispatchBatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  guard claims is [first, ..] else { return Err(InvalidEffectDispatch) }
  if !client_fresh_effect_ledger_fits(claims.length().to_int64()) {
    return Err(EffectDispatchCapacity)
  }
  if serial is Some(cursor) {
    // Only a freshly prepared File owner lends this cursor. Each step
    // dispatches one row, then appends its outcome before the next send.
    // A pending dispatch or Unknown must therefore be the global head.
    guard claims.length() == 1 && !entries.is_empty() else {
      return Err(InvalidEffectDispatch)
    }
    if entries[entries.length() - 1].state
      is (@effect.Dispatching | @effect.Unknown) {
      return Err(EffectDispatchNeedsReconciliation)
    }
    // The original Prepared set admitted all four possible slots per row.
    // No dispatch can add a new locator to it.
    if !client_fresh_effect_ledger_fits(cursor.heads.length().to_int64()) {
      return Err(EffectDispatchCapacity)
    }
    return plan_effect_dispatch_from_heads(scope, preview, claims, first, locator => {
      cursor.head(locator)
    })
  }
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in entries {
    heads[entry.logical_item_locator_cid] = entry
  }
  if heads
    .iter()
    .any(pair => pair.1.state is (@effect.Dispatching | @effect.Unknown)) {
    return Err(EffectDispatchNeedsReconciliation)
  }
  let result = plan_effect_dispatch_from_heads(scope, preview, claims, first, locator => {
    heads.get(locator)
  })
  guard result is Ok(AppendEffectDispatchBatch(_, _, _)) else { return result }
  let mut projected = entries.length().to_int64()
  for _, head in heads {
    projected += client_effect_remaining_entries(Some(head.state))
  }
  if !client_effect_history_work_fits(projected) {
    return Err(EffectDispatchCapacity)
  }
  result
}

///|
fn plan_effect_dispatch_from_heads(
  scope : String,
  preview : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  first : ClientEffectDispatchClaim,
  head : (String) -> @effect.EffectLedgerEntry?,
) -> Result[
  ClientEffectDispatchBatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  let locators : Set[String] = Set([])
  let keys : Set[String] = Set([])
  let actions : Array[@effect.EffectRowAction] = []
  let dispatching : Array[@effect.EffectLedgerEntry] = []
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
    let prior = head(claim.locator.cid)
    if prior is None {
      return Err(InvalidEffectDispatch)
    }
    match
      effect_row_dispatch_transition(scope, preview, claim, prior, () => true) {
      Ok(ClaimRow(action, _, dispatch)) => {
        actions.push(action)
        dispatching.push(dispatch)
      }
      Ok(KeepRow(action, _)) => actions.push(action)
      Ok(RowNotAdmitted) => return Err(InvalidEffectDispatch)
      Err(issue) => return Err(issue)
    }
  }
  let actions = FixedArray::from_array(actions)
  if dispatching.length() != claims.length() {
    return Ok(RetainEffectDispatchBatch(actions))
  }
  Ok(
    AppendEffectDispatchBatch(
      dispatching,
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
/// Stage the complete selection and the exact counted witness on one loan.
/// The caller still owns the Run's capacity and the observed COMMIT.
pub fn[E] ClientEffectClosedOriginal::prepare_dispatch_batch_write(
  self : Self,
  claims : FixedArray[ClientEffectDispatchClaim],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  ClientEffectDispatchBatch[ClientJournalPhysicalWritePlan],
  ClientEffectDispatchWriteIssue[E],
] {
  let checkpoint = self.checkpoint
  guard self.current is Some(before) &&
    (self.companion || checkpoint.effect_ledger.is_empty()) else {
    return Err(DispatchOriginalChanged)
  }
  let (row, (run, _, _)) = before
  let (witness, _, suffix) = match
    read_effect_dispatch_witness(run, checkpoint, row.key, read) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (entries, dispatching, actions) = match
    plan_prepared_effect_dispatch_batch(run.request, checkpoint, claims) {
    Ok(AppendEffectDispatchBatch(entries, dispatching, actions)) =>
      (entries, dispatching, actions)
    Ok(RetainEffectDispatchBatch(actions)) =>
      return Ok(RetainEffectDispatchBatch(actions))
    Err(issue) => return Err(DispatchPlanRefused(issue))
  }
  stage_effect_dispatch_entries(
    before,
    checkpoint,
    entries,
    dispatching.length(),
    witness,
    suffix,
    before_encode,
  ).map(plan => AppendEffectDispatchBatch(plan, dispatching, actions))
}

///|
fn[E] stage_effect_dispatch_entries(
  before : (
    ClientJournalPhysicalRow,
    (ClientRunJournalEncoding, String?, String?),
  ),
  checkpoint : ClientCheckpointJournalRecord,
  entries : Array[@effect.EffectLedgerEntry],
  revision_count : Int32,
  witness : ClientJournalPhysicalRow,
  suffix : String,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectDispatchWriteIssue[E]] {
  let (row, (run, policy, observation)) = before
  let history = checkpoint.effect_ledger.iter().concat(entries.iter()).collect()
  let next = { ..checkpoint, effect_ledger: history, }
  let capacity = DispatchPlanRefused(EffectDispatchCapacity)
  guard client_effect_ledger_base_text(run.request, run.definition, next)
    is Some(base) else {
    return Err(capacity)
  }
  let mut extent = base.length() + suffix.length()
  if extent.to_int64() > CLIENT_EFFECT_LEDGER_WITNESS_BYTES {
    return Err(capacity)
  }
  let limits = client_effect_ledger_wire_limits()
  for entry in entries {
    guard @scalar.admit_utf8_length(entry.wire, limits.max_wire_bytes)
      is Ok(bytes) else {
      return Err(capacity)
    }
    let added = bytes + 3 * 71 + 2
    if added > 2147483647 - extent {
      return Err(capacity)
    }
    extent += added
  }
  if before_encode(extent, 4 * entries.length() + 4, 4) is Err(_) {
    return Err(capacity)
  }
  guard client_checkpoint_journal_companion_row_body(next) is Ok(wire) else {
    return Err(capacity)
  }
  let body = match
    client_run_journal_row_body(
      { ..run, checkpoint: Some(wire), },
      local_run_policy_originals=policy,
      run_observation_originals=observation,
      checkpoint_companion=true,
      measure_construction=true,
      before_construction=Some((bytes, nodes, depth) => {
        if bytes > CLIENT_RUN_JOURNAL_BODY_BYTES {
          Err(CapacityExceeded)
        } else {
          before_encode(bytes, nodes, depth)
        }
      }),
    ) {
    Ok(bytes) => bytes
    Err(CapacityExceeded) => return Err(capacity)
    Err(_) => return Err(DispatchEncoding(Encoding))
  }
  let scope = row.key
  let checkpoint_cid = checkpoint.artifact.checkpoint_cid
  let mutations : Array[ClientJournalPhysicalMutation] = [
    {
      target: { namespace_name: "client_runs", key: scope, },
      expected_revision: Some(row.revision),
      body,
    },
  ]
  for index in checkpoint.effect_ledger.length()..<history.length() {
    mutations.push(
      client_effect_ledger_entry_mutation(scope, checkpoint_cid, history, index),
    )
  }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [{ namespace_name: "client_runs", row, }],
    mutations: FixedArray::from_array(mutations),
    exact_replacement: Some({
      original: { namespace_name: "client_effect_custody", row: witness, },
      revision: witness.revision + revision_count.to_int64(),
      body: @utf8.encode(base + suffix),
    }),
  }
  Ok(plan)
}

///|
fn[E] read_effect_dispatch_witness(
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
  key : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  visit~ : ((@effect.EffectLedgerEntry, String?) -> Unit)? = None,
  receipt_found~ : ((
    @effect.EffectLedgerEntry,
    @publication.PublicationContract,
  ) -> Unit)? = None,
  responses~ : ClientEffectResponseSelection? = None,
) -> Result[
  (ClientJournalPhysicalRow, String, String),
  ClientEffectDispatchWriteIssue[E],
] {
  read_effect_ledger_witness(
    CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid),
    run,
    checkpoint.effect_ledger,
    Some(checkpoint),
    key,
    read,
    visit~,
    receipt_found~,
    responses~,
  )
}

///|
fn[E] read_effect_ledger_witness(
  owner : ClientEffectLedgerOwner,
  run : ClientRunJournalEncoding,
  entries : Array[@effect.EffectLedgerEntry],
  checkpoint : ClientCheckpointJournalRecord?,
  key : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  visit~ : ((@effect.EffectLedgerEntry, String?) -> Unit)? = None,
  receipt_found~ : ((
    @effect.EffectLedgerEntry,
    @publication.PublicationContract,
  ) -> Unit)? = None,
  responses~ : ClientEffectResponseSelection? = None,
  file_original~ : ClientRunObservationOriginals? = None,
  file_preview~ : @publication.EffectPreviewIdentity? = None,
) -> Result[
  (ClientJournalPhysicalRow, String, String),
  ClientEffectDispatchWriteIssue[E],
] {
  let witness = match
    read("client_effect_custody", key, CLIENT_EFFECT_LEDGER_WITNESS_BYTES) {
    Ok(Some(value)) => value
    Ok(None) => return Err(DispatchOriginalChanged)
    Err(issue) => return Err(DispatchRead(issue))
  }
  guard witness.key == key &&
    read_client_effect_ledger_owner(witness.body) is Some(observed) &&
    observed.witness_header() == owner.witness_header() &&
    client_effect_ledger_base_text_for_owner(
      owner,
      run.request,
      run.definition,
      entries,
    )
    is Some(base) else {
    return Err(DispatchOriginalChanged)
  }
  let receipt_limits = client_effect_receipt_wire_limits()
  let (suffix, revision) = match
    client_effect_ledger_original_suffix(
      entries,
      client_effect_witness_response_reader(
        run.request,
        checkpoint,
        CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
        receipt_limits,
        (table, key, bound) => {
          read(table, key, bound).map_err(issue => DispatchRead(issue))
        },
        DispatchOriginalChanged,
        responses,
        direct_file=file_original.map(original => {
          (dispatch, saved) => {
            owner is DirectEffectLedgerOwner(_) &&
            checkpoint is None &&
            original.matches_direct_file_response(run, dispatch, saved) &&
            entries.any(entry => {
              entry.prior_entry_cid == Some(dispatch.cid) &&
              entry.state is @effect.Applied &&
              entry.outcome_receipt_cid is Some(cid) &&
              @publication.saved_effect_file_outcome_matches(
                saved,
                cid,
                file_preview,
                receipt_limits.max_wire_bytes,
                receipt_limits.max_nodes,
                receipt_limits.max_depth,
              )
            })
          }
        }),
      ),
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
          if receipt_found is Some(accept) {
            accept(entry, receipt)
          }
          Ok(receipt)
        })
      },
      DispatchOriginalChanged,
      visit~,
    ) {
    Ok(evidence) => evidence
    Err(issue) => return Err(issue)
  }
  guard witness.revision ==
    client_effect_ledger_witness_revision(checkpoint, revision) &&
    witness.body == @utf8.encode(base + suffix) else {
    return Err(DispatchOriginalChanged)
  }
  Ok((witness, base, suffix))
}
