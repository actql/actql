///|
pub(all) struct ClientEffectDispatchOutcome {
  dispatch : @effect.EffectLedgerEntry
  locator : @effect.LogicalItemLocator
  key : @effect.EffectDispatchKey
  member_index : Int32
  row_index : Int32
  outcome_wire : String
}

///|
pub struct ClientEffectUnsettledResponse {
  member_index : Int32
  row_index : Int32
  dispatch : @effect.EffectLedgerEntry
  response : ClientEffectJournalResponse
}

///|
/// Return only witnessed responses whose original dispatch still lacks a
/// terminal receipt. The caller may project and record them without sending.
pub fn[E] ClientEffectClosedOriginal::read_unsettled_responses(
  self : Self,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
) -> Result[
  FixedArray[ClientEffectUnsettledResponse],
  ClientEffectDispatchWriteIssue[E],
] {
  guard self.current is Some((row, (run, _, _))) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  let checkpoint = self.checkpoint
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  let dispatches : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in checkpoint.effect_ledger {
    heads[entry.logical_item_locator_cid] = entry
    if entry.state is @effect.Dispatching {
      dispatches[entry.logical_item_locator_cid] = entry
    }
  }
  let targets = []
  let scope = client_request_scope_cid(run.request)
  let preview = checkpoint.artifact.checkpoint.required_artifact_cid
  let selected : ClientEffectResponseSelection = {
    dispatches: Map([]),
    bodies: Map([]),
  }
  for member_index, claims in members {
    for row_index, claim in claims {
      guard claim.belongs_to(scope, preview) else {
        return Err(DispatchOriginalChanged)
      }
      guard heads.get(claim.locator.cid) is Some(head) else { continue }
      guard @effect.effect_ledger_entry_matches_basis(head, claim.basis) else {
        return Err(DispatchOriginalChanged)
      }
      match head.state {
        @effect.Dispatching | @effect.Unknown => {
          guard dispatches.get(claim.locator.cid) is Some(dispatch) &&
            @effect.effect_ledger_entry_matches_basis(dispatch, claim.basis) &&
            !selected.dispatches.contains(dispatch.cid) else {
            return Err(DispatchOriginalChanged)
          }
          selected.dispatches[dispatch.cid] = None
          targets.push((member_index, row_index, dispatch))
        }
        _ => ()
      }
    }
  }
  if targets.is_empty() {
    return Ok([])
  }
  read_effect_dispatch_witness(
    run,
    checkpoint,
    row.key,
    read,
    responses=Some(selected),
  ).map(_ => {
    FixedArray::from_array(
      targets.filter_map(target => {
        let (member_index, row_index, dispatch) = target
        match selected.dispatches.get(dispatch.cid) {
          Some(Some(response)) =>
            Some({ member_index, row_index, dispatch, response, })
          _ => None
        }
      }),
    )
  })
}

///|
/// Retain the admitted receipts and their terminal Ledger entries together
/// on the Run that owns the saved response. An exact replay changes no rows.
pub fn[E] ClientEffectClosedOriginal::prepare_dispatch_batch_outcomes(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  outcomes : FixedArray[ClientEffectDispatchOutcome],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  before_receipt_encode~ : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (FixedArray[@effect.EffectLedgerEntry], ClientJournalPhysicalWritePlan?),
  ClientEffectDispatchWriteIssue[E],
] {
  let checkpoint = self.checkpoint
  guard self.current is Some(before) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  let (row, (run, _, _)) = before
  prepare_effect_ledger_outcomes(
    CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid),
    run,
    row.key,
    checkpoint.effect_ledger,
    Some(checkpoint),
    checkpoint.artifact.checkpoint.required_artifact_cid,
    preview,
    outcomes,
    credential_use_cid,
    status_code,
    body,
    read,
    before_encode,
    before_receipt_encode~,
  ).bind(delta => {
    if delta.appended.is_empty() {
      return Ok((delta.terminals, None))
    }
    stage_effect_dispatch_entries(
      before,
      checkpoint,
      delta.appended,
      delta.appended.length(),
      delta.witness,
      delta.suffix,
      before_encode,
    ).map(plan => {
      let mutations = plan.mutations
        .iter()
        .concat(delta.receipts.iter())
        .collect()
      (
        delta.terminals,
        Some({ ..plan, mutations: FixedArray::from_array(mutations), }),
      )
    })
  })
}

///|
priv struct ClientEffectLedgerOutcomeDelta {
  terminals : FixedArray[@effect.EffectLedgerEntry]
  appended : Array[@effect.EffectLedgerEntry]
  receipts : Array[ClientJournalPhysicalMutation]
  witness : ClientJournalPhysicalRow
  suffix : String
}

///|
fn[E] prepare_effect_ledger_outcomes(
  owner : ClientEffectLedgerOwner,
  run : ClientRunJournalEncoding,
  scope_key : String,
  entries : Array[@effect.EffectLedgerEntry],
  checkpoint : ClientCheckpointJournalRecord?,
  original_preview : String,
  preview : @publication.EffectPreviewIdentity,
  outcomes : FixedArray[ClientEffectDispatchOutcome],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  before_receipt_encode~ : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientEffectLedgerOutcomeDelta, ClientEffectDispatchWriteIssue[E]] {
  let changed = DispatchOriginalChanged
  let capacity = DispatchPlanRefused(EffectDispatchCapacity)
  let dispatches = outcomes.map(value => value.dispatch)
  let targets = match client_effect_dispatched_members(dispatches) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication.effect_preview_semantic_identity(preview) ==
    original_preview &&
    @effect.prepare_effect_response_record_metadata(
      credential_use_cid,
      status_code,
      body,
      CLIENT_EFFECT_SAVED_RESPONSE_BYTES.to_int64(),
    )
    is Some(metadata) else {
    return Err(changed)
  }
  let metadata_digest = @sha.hex(metadata.wire())
  let observed : Set[String] = Set([])
  let (witness, _, suffix) = match
    read_effect_ledger_witness(
      owner,
      run,
      entries,
      checkpoint,
      scope_key,
      read,
      visit=Some((entry, fragment) => {
        if targets.get(entry.logical_item_locator_cid) is Some(expected) &&
          entry.cid == expected.cid &&
          entry.wire == expected.wire &&
          fragment ==
          Some(
            client_effect_response_witness_fragment(entry.cid, metadata_digest),
          ) {
          observed.insert(entry.cid)
        }
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard observed.length() == dispatches.length() &&
    @publication.admit_effect_saved_response_evidence(
      dispatches.iter().map(entry => entry.cid).collect(),
      credential_use_cid,
      body,
      status_code,
      CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
    )
    is Ok(response) else {
    return Err(changed)
  }
  let history : Map[String, Array[@effect.EffectLedgerEntry]] = Map([])
  for locator, _ in targets {
    history[locator] = []
  }
  for entry in entries {
    if history.get(entry.logical_item_locator_cid) is Some(entries) {
      entries.push(entry)
    }
  }
  let scope = client_request_logical_scope(run.request)
  let limits = client_effect_receipt_wire_limits()
  let ledger = client_effect_ledger_wire_limits()
  // The full receipt encoder envelope belongs to this Write. The measured
  // receipt and retained terminal entry remain funded by the original caller.
  if before_receipt_encode(
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Err(_) {
    return Err(capacity)
  }
  let terminals : Array[@effect.EffectLedgerEntry] = []
  let appended : Array[@effect.EffectLedgerEntry] = []
  let receipts : Array[ClientJournalPhysicalMutation] = []
  let next_suffix = StringBuilder()
  next_suffix.write_string(suffix)
  for outcome in outcomes {
    let original = outcome.dispatch
    guard history.get(original.logical_item_locator_cid) is Some(entries) &&
      entries.last() is Some(head) else {
      return Err(changed)
    }
    guard @effect.issue_effect_row_receipt_and_terminal_entry(
        preview,
        outcome.member_index,
        outcome.row_index,
        scope,
        outcome.locator,
        outcome.key,
        head,
        entries,
        original,
        response,
        outcome.outcome_wire,
        (limits.max_wire_bytes, limits.max_nodes, limits.max_depth),
        (ledger.max_wire_bytes, ledger.max_nodes, ledger.max_depth),
      )
      is Ok((receipt, terminal)) &&
      terminal.outcome_receipt_cid is Some(receipt_cid) else {
      return Err(changed)
    }
    let receipt_wire = @publication.publication_contract_json(receipt)
    guard @scalar.admit_utf8_length(receipt_wire, limits.max_wire_bytes)
      is Ok(bytes) &&
      before_encode(
        bytes,
        Int32::min(bytes, limits.max_nodes),
        limits.max_depth,
      )
      is Ok(_) else {
      return Err(capacity)
    }
    terminals.push(terminal)
    if terminal.cid != head.cid {
      appended.push(terminal)
      receipts.push({
        target: {
          namespace_name: "client_effect_row_receipt",
          key: receipt_cid,
        },
        expected_revision: None,
        body: @utf8.encode(receipt_wire),
      })
      next_suffix.write_string(
        client_effect_receipt_witness_fragment(terminal.cid, receipt_cid),
      )
    }
  }
  Ok({
    terminals: FixedArray::from_array(terminals),
    appended,
    receipts,
    witness,
    suffix: next_suffix.to_string(),
  })
}

///|
pub struct ClientEffectDispatchReceiptSet {
  members : Array[@publication.PublicationContract]
  outcomes : @publication.EffectSetApplyReceiptEvidence
  priv original : ClientEffectClosedOriginal
  priv witness : ClientJournalPhysicalRow
}

///|
/// Aggregate the exact ordered claims against the same Read that verifies
/// the saved responses, receipt rows and ledger witness.
pub fn[E] ClientEffectClosedOriginal::read_dispatch_receipt_set(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientEffectDispatchReceiptSet, ClientEffectDispatchWriteIssue[E]] {
  let checkpoint = self.checkpoint
  guard self.current is Some((row, (run, _, _))) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  collect_effect_ledger_receipts(
    CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid),
    run,
    row.key,
    checkpoint.effect_ledger,
    Some(checkpoint),
    checkpoint.artifact.checkpoint.required_artifact_cid,
    preview,
    members,
    read,
    fund,
  ).map(collected => {
    let (members, outcomes, witness) = collected
    { members, outcomes, original: self, witness, }
  })
}

///|
fn[E] collect_effect_ledger_receipts(
  owner : ClientEffectLedgerOwner,
  run : ClientRunJournalEncoding,
  scope_key : String,
  entries : Array[@effect.EffectLedgerEntry],
  checkpoint : ClientCheckpointJournalRecord?,
  original_preview : String,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  (
    Array[@publication.PublicationContract],
    @publication.EffectSetApplyReceiptEvidence,
    ClientJournalPhysicalRow,
  ),
  ClientEffectDispatchWriteIssue[E],
] {
  let changed = DispatchOriginalChanged
  let capacity = DispatchPlanRefused(EffectDispatchCapacity)
  guard @publication.effect_preview_semantic_identity(preview) ==
    original_preview &&
    @publication.effect_preview_member_count(preview) == members.length() else {
    return Err(changed)
  }
  let bounds = client_effect_receipt_wire_limits()
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  let receipts : Map[String, @publication.PublicationContract] = Map([])
  for entry in entries {
    heads[entry.logical_item_locator_cid] = entry
  }
  let witness = match
    read_effect_ledger_witness(
      owner,
      run,
      entries,
      checkpoint,
      scope_key,
      read,
      receipt_found=Some((entry, receipt) => {
        receipts[entry.logical_item_locator_cid] = receipt
      }),
    ) {
    Err(issue) => return Err(issue)
    Ok((row, _, _)) => row
  }
  let scope = client_request_logical_scope(run.request)
  let evidence = Array(capacity=members.length())
  for index, claims in members {
    if fund(bounds.max_wire_bytes, bounds.max_nodes, bounds.max_depth) is Err(_) {
      return Err(capacity)
    }
    let count = claims.length()
    guard @effect.issue_effect_member_receipt_from_row_partition(
        preview,
        index,
        Array::make(count, scope),
        claims.iter().map(claim => claim.locator).collect(),
        claims.iter().map(claim => claim.key).collect(),
        claims.iter().map(claim => claim.basis).collect(),
        claims.iter().map(claim => heads.get(claim.locator.cid)).collect(),
        Array::make(count, false),
        claims.iter().map(claim => receipts.get(claim.locator.cid)).collect(),
        count,
        bounds.max_wire_bytes,
        bounds.max_nodes,
        bounds.max_depth,
      )
      is Ok(member_receipt) else {
      return Err(changed)
    }
    evidence.push(member_receipt)
  }
  guard @publication.issue_effect_set_apply_receipt_evidence(
      preview,
      evidence,
      Array::make(evidence.length(), false)[:],
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
    )
    is Ok(outcomes) else {
    return Err(changed)
  }
  Ok((evidence, outcomes, witness))
}

///|
pub fn ClientEffectDispatchReceiptSet::committed_publication_context(
  self : Self,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  guard self.original.current is Some((_, (run, Some(policy), _))) else {
    return Err(CommittedPublicationOriginal)
  }
  bind_client_committed_run_write_context(
    store,
    run.request,
    run.definition,
    policy,
    run.publication_binding,
    request,
    limits,
  )
}

///|
/// The exact confirmed Effect receipts can close the original continuation
/// without a publication. A known outcome remains recordable after a wait.
pub fn ClientEffectDispatchReceiptSet::prepare_unpublished_run(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  now : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  ClientJournalPhysicalWritePlan?,
  ClientEffectResolutionOriginalIssue,
] {
  let disposition = @publication.effect_set_apply_receipt_disposition(
    self.outcomes,
  )
  if disposition == 0 ||
    @publication.effect_set_apply_receipt_all_unattempted(self.outcomes) {
    return Ok(None)
  }
  let checkpoint = self.original.checkpoint
  guard self.original.current is Some((row, (run, policy, observation))) &&
    checkpoint.binding == binding &&
    checkpoint.resume_intent_id == Some(intent_id) &&
    checkpoint.state.status == @publication.Resuming &&
    checkpoint.resume_intent is Some(intent) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(InvalidOriginal)
  }
  guard @checkpoint.decide_resume_fence(intent, claim, now) ==
    @checkpoint.FenceCurrent else {
    return Err(ResumeFenceStale)
  }
  let limits = client_checkpoint_journal_limits()
  let run_id = checkpoint.state.run_id
  let declared = checkpoint.declared_results
  let (wire, unknown_effects) = if disposition == 1 {
    guard @publication.effect_set_apply_reconciliation_effects(self.outcomes)
      is Ok(effects) else {
      return Err(InvalidOriginal)
    }
    (
      @checkpoint.issue_waiting_exit_run_state(
        run_id, at, declared, effects, limits,
      ),
      effects,
    )
  } else {
    (
      @checkpoint.issue_lifecycle_run_state(
        run_id,
        Failed,
        at,
        declared,
        limits,
      ),
      [],
    )
  }
  let state = match
    wire.bind(body => @checkpoint.admit_run_state_wire(body, limits)) {
    Ok(value) => value
    Err(issue) => return Err(State(issue))
  }
  let next = {
    ..checkpoint,
    state,
    updated_at: at,
    unknown_effects,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    next,
    Some(before_encode),
    companion=self.original.companion,
  ).map(body => {
    Some(
      effect_run_checkpoint_plan(row, body, [
        { namespace_name: "client_runs", row, },
        { namespace_name: "client_effect_custody", row: self.witness, },
      ]),
    )
  })
}

///|
/// The publisher applies this Run successor in the same Write as its index.
/// Both rows used for the successful Effect Set remain guards of that Write.
pub fn ClientEffectDispatchReceiptSet::prepare_published_run(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  evidence : @publication.EffectfulFinalRunEvidence,
  publication : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  now : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  let checkpoint = self.original.checkpoint
  let limits = client_checkpoint_journal_limits()
  guard self.original.current is Some((row, (run, policy, observation))) &&
    checkpoint.binding == binding &&
    checkpoint.resume_intent_id == Some(intent_id) &&
    checkpoint.state.status == @publication.Resuming &&
    !checkpoint.settlement_only &&
    !run.cancellation_requested() &&
    checkpoint.resume_intent is Some(intent) &&
    @checkpoint.decide_resume_fence(intent, claim, now) ==
    @checkpoint.FenceCurrent &&
    @publication.effect_set_apply_receipt_disposition(self.outcomes) == 0 &&
    physical_equal(
      @publication.effectful_final_run_evidence_outcomes(evidence),
      self.outcomes,
    ) &&
    publication.view_contract(view, 3) is Ok(receipt) &&
    physical_equal(
      receipt,
      @publication.effectful_final_run_evidence_receipt(evidence),
    ) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) &&
    publication.prepare_committed_run_state_wire(
      view,
      at,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(state_wire) &&
    @checkpoint.admit_run_state_wire(state_wire, limits) is Ok(state) &&
    state.run_id == checkpoint.state.run_id else {
    return Err(InvalidOriginal)
  }
  let next = {
    ..checkpoint,
    state,
    updated_at: at,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    next,
    Some(before_encode),
    companion=self.original.companion,
  ).map(body => {
    effect_run_checkpoint_plan(row, body, [
      { namespace_name: "client_runs", row, },
      { namespace_name: "client_effect_custody", row: self.witness, },
    ])
  })
}
