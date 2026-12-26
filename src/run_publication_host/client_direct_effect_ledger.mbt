///|
/// A staged first write contains Prepared facts only. Neither this plan nor
/// the same durable rows read later can authorize a physical send.
pub struct ClientDirectEffectLedgerPlan {
  anchor_cid : String
  write : ClientJournalPhysicalWritePlan
  priv run_row : ClientJournalPhysicalRow
  priv run : ClientRunJournalEncoding
  priv policy : String?
  priv binding : String
  priv owner : ClientEffectLedgerOwner
  priv preview_cid : String
  priv file_original : ClientRunObservationOriginals?
  priv file_progress : ClientEffectLedgerProgress?
  priv witness : ClientJournalPhysicalRow
  priv entries : Array[@effect.EffectLedgerEntry]
  priv bundle : ClientEffectLedgerBundle
  priv suffix : String
}

///|
/// Compare the private continuation's digest to the selected Run's anchor.
pub fn ClientDirectEffectLedgerPlan::matches_continuation(
  self : Self,
  continuation_cid : String,
) -> Bool {
  client_direct_effect_owner(
    @publication.publication_contract_identity(self.run.definition),
    self.run_row.key,
    self.preview_cid,
    continuation_cid,
  ).map(owner => owner.companion_cid()) ==
  Some(self.anchor_cid)
}

///|
/// Plan the Prepared ledger for the exact physical Run admitted by the Host.
/// The caller owns live authorization, private evidence staging, and COMMIT.
pub fn ClientLocalNodeValuesStartStep::prepare_direct_effect_ledger(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let { request, publication, .. } = self.pending
  guard self.pending.companion is Effect(materials) &&
    self.claimed_effect_row() is Some(before) else {
    return Err(InvalidEffectDispatch)
  }
  ClientDirectEffectLedgerPlan::prepare_original_start(
    request,
    materials.run_definition,
    before,
    publication.body,
    preview,
    continuation_cid,
    claims,
    before_decode,
    before_encode,
  )
}

///|
/// Build the journal plan against the Host's exact claimed Run row.
/// The plan reserves Prepared entries and carries no permission to dispatch.
pub fn ClientDirectEffectLedgerPlan::prepare_original_start(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  before : ClientJournalPhysicalRow,
  binding : String,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let (run, policy, _) = match
    read_claimed_effect_waiting_run(
      request,
      definition,
      before,
      binding,
      Some(before_decode),
    ) {
    Ok(original) => original
    Err(_) => return Err(InvalidEffectDispatch)
  }
  guard run.publication_binding == Some(binding) else {
    return Err(InvalidEffectDispatch)
  }
  prepare_direct_effect_ledger_for_run(
    before, run, policy, binding, preview, continuation_cid, claims, before_encode,
  )
}

///|
fn prepare_direct_effect_ledger_for_run(
  before : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  policy : String?,
  binding : String,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  before_encode : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let definition = @publication.publication_contract_identity(run.definition)
  let scope = client_request_scope_cid(run.request)
  let subject = @publication.effect_preview_semantic_identity(preview)
  guard before.key == scope &&
    @publication.effect_preview_run_identity(preview) == definition &&
    client_direct_effect_owner(definition, scope, subject, continuation_cid)
    is Some(owner) else {
    return Err(InvalidEffectDispatch)
  }
  if claims.is_empty() {
    return Err(InvalidEffectDispatch)
  }
  let entries = match
    prepare_effect_ledger_entries(scope, subject, claims, Some(before_encode)) {
    Ok((entries, _)) => entries
    Err(Encoding(CapacityExceeded)) => return Err(EffectDispatchCapacity)
    Err(_) => return Err(InvalidEffectDispatch)
  }
  guard client_effect_ledger_bundle(owner.companion_cid(), entries)
    is Some(bundle) else {
    return Err(EffectDispatchCapacity)
  }
  let witness = client_effect_ledger_witness_header(
    owner,
    run.request,
    run.definition,
    Some(bundle),
  )
  guard witness.length().to_int64() <= CLIENT_EFFECT_LEDGER_WITNESS_BYTES else {
    return Err(EffectDispatchCapacity)
  }
  let witness = { key: scope, revision: 0L, body: @utf8.encode(witness), }
  let mutations : Array[ClientJournalPhysicalMutation] = [
    {
      target: { namespace_name: "client_effect_custody", key: scope, },
      expected_revision: None,
      body: witness.body,
    },
  ]
  let owner_cid = owner.companion_cid()
  for index in 0..<entries.length() {
    mutations.push(
      client_effect_ledger_entry_mutation(scope, owner_cid, entries, index),
    )
  }
  Ok({
    anchor_cid: owner_cid,
    run_row: before,
    run,
    policy,
    binding,
    owner,
    preview_cid: subject,
    file_original: None,
    file_progress: None,
    witness,
    entries,
    bundle,
    suffix: "",
    write: {
      guards: [{ namespace_name: "client_runs", row: before, }],
      mutations: FixedArray::from_array(mutations),
      exact_replacement: None,
    },
  })
}

///|
/// Proof that this execution borrowed an earlier Checkpoint to reach the
/// current Effect. It carries no authority for an Effect Commit.
pub struct ClientDirectEffectPredecessor {
  priv before : ClientJournalPhysicalRow
  priv run : ClientRunJournalEncoding
  priv policy : String?
  priv observation : String?
  priv checkpoint : @checkpoint.SealedCheckpoint
}

///|
pub fn ClientEffectClosedOriginal::direct_effect_predecessor(
  self : Self,
  intent : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  clock : Int64,
) -> Result[ClientDirectEffectPredecessor, ClientEffectResumeAdmissionIssue] {
  guard self.checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    self.current is Some((before, (run, policy, observation))) else {
    return Err(ResumeOriginalUnavailable)
  }
  self
  .admit_resume(intent, claim, binding, clock)
  .map(admitted => {
    before,
    run,
    policy,
    observation,
    checkpoint: admitted.checkpoint,
  })
}

///|
pub fn ClientClosedModelCheckpointOriginal::direct_effect_predecessor(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
) -> Result[ClientDirectEffectPredecessor, ClientEffectResumeAdmissionIssue] {
  guard self.checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    self.current is Some((before, (run, policy, observation))) &&
    self.approval is Some(approval) else {
    return Err(ResumeOriginalUnavailable)
  }
  guard lease.matches_current_claim(
    self.checkpoint,
    approval,
    lease.scope_cid,
    clock,
  ) else {
    return Err(ResumeClaimStale)
  }
  Ok({ before, run, policy, observation, checkpoint: self.checkpoint.artifact, })
}

///|
/// Archive the prior approval in its existing locator and prepare the direct
/// ledger in the same Write. A previous approval can never resume this Effect.
pub fn ClientDirectEffectPredecessor::prepare_direct_effect_ledger(
  self : Self,
  capture : ClientEffectCaptureOriginal,
  locator : ClientJournalPhysicalRow,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  fund : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  if self.checkpoint.checkpoint.kind == @checkpoint.ModelInvocation &&
    (
      capture.model_effect_packet_wire is None ||
      capture.model_effect_packet_wire != self.run.effect_material_originals
    ) {
    return Err(InvalidEffectDispatch)
  }
  self.stage_direct_effect_ledger(
    capture.request,
    capture.materials.run_definition,
    capture.publication.body,
    locator,
    preview,
    continuation_cid,
    claims,
    fund,
  )
}

///|
fn ClientDirectEffectPredecessor::stage_direct_effect_ledger(
  self : Self,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  locator : ClientJournalPhysicalRow,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  fund : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let { before, run, policy, observation, checkpoint, } = self
  guard before.revision >= 0L &&
    before.revision < 9223372036854775807L &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() &&
    run.publication_binding == Some(binding) &&
    run.effect_material_originals is Some(_) &&
    client_request_identity_relation(run.request, request) == SameRequest &&
    @publication.publication_contract_identity(run.definition) ==
    @publication.publication_contract_identity(definition) &&
    run.checkpoint is Some(prior) &&
    locator.key ==
    client_checkpoint_locator_key(
      client_request_authority_scope_cid(run.request),
      checkpoint.checkpoint.checkpoint_id,
    ) else {
    return Err(InvalidEffectDispatch)
  }
  guard fund(locator.body.length(), 16, 4, 0) is Ok(_) else {
    return Err(EffectDispatchCapacity)
  }
  guard decode_client_checkpoint_locator(locator)
    is Ok({ waiting_revision, state: ActiveCheckpointLocator, .. }) &&
    waiting_revision < before.revision &&
    client_checkpoint_locator_body(run.request, checkpoint, waiting_revision) ==
    Ok(locator.body) else {
    return Err(InvalidEffectDispatch)
  }
  let archive = match
    encode_client_checkpoint_locator(
      run.request,
      checkpoint,
      waiting_revision,
      ArchivedCheckpointLocator(prior),
      fund=Some((bytes, nodes, depth) => fund(bytes, nodes, depth, 0) is Ok(_)),
    ) {
    Ok(body) => body
    Err(CheckpointLocatorCapacityExceeded) => return Err(EffectDispatchCapacity)
    Err(InvalidCheckpointLocator) => return Err(InvalidEffectDispatch)
  }
  let after = { ..run, checkpoint: None, }
  let body = match
    client_run_journal_row_body(
      after,
      local_run_policy_originals=policy,
      run_observation_originals=observation,
      measure_construction=true,
      before_construction=Some((bytes, nodes, depth) => {
        fund(bytes, nodes, depth, archive.length())
      }),
    ) {
    Ok(body) if body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES => body
    Ok(_) | Err(CapacityExceeded) => return Err(EffectDispatchCapacity)
    Err(_) => return Err(InvalidEffectDispatch)
  }
  let after_row = { key: before.key, revision: before.revision + 1L, body, }
  prepare_direct_effect_ledger_for_run(
    after_row, after, policy, binding, preview, continuation_cid, claims, fund,
  ).map(prepared => {
    let mutations = Array::from_iter(prepared.write.mutations.iter())
    mutations.push({
      target: {
        namespace_name: "client_checkpoint_id_index",
        key: locator.key,
      },
      expected_revision: Some(locator.revision),
      body: archive,
    })
    {
      ..prepared,
      write: {
        guards: [
          { namespace_name: "client_checkpoint_id_index", row: locator, },
        ],
        exact_replacement: Some({
          original: { namespace_name: "client_runs", row: before, },
          revision: after_row.revision,
          body,
        }),
        mutations: FixedArray::from_array(mutations),
      },
    }
  })
}

///|
/// Stage each original Prepared attempt as Dispatching. The loan must match
/// both the original physical Run and the exact current durable witness.
pub fn ClientDirectEffectLedgerPlan::prepare_dispatch(
  self : Self,
  claims : FixedArray[ClientEffectDispatchClaim],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  ClientEffectDispatchBatch[ClientDirectEffectLedgerPlan],
  ClientEffectRowDispatchIssue,
] {
  guard self.current_prefix() else { return Err(InvalidEffectDispatch) }
  match
    plan_prepared_effect_ledger_batch(
      self.run_row.key,
      self.preview_cid,
      self.entries,
      claims,
      serial=self.file_progress,
    ) {
    Ok(AppendEffectDispatchBatch(entries, dispatches, actions)) =>
      self
      .stage_entries(entries, self.suffix, before_encode)
      .map(next => AppendEffectDispatchBatch(next, dispatches, actions))
    Ok(RetainEffectDispatchBatch(actions)) =>
      Ok(RetainEffectDispatchBatch(actions))
    Err(issue) => Err(issue)
  }
}

///|
fn ClientDirectEffectLedgerPlan::stage_entries(
  self : Self,
  entries : Array[@effect.EffectLedgerEntry],
  suffix : String,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  responses~ : Int64 = 0L,
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let scope = self.run_row.key
  guard client_effect_history_work_fits(
    self.entries.length().to_int64() + entries.length().to_int64(),
  ) else {
    return Err(EffectDispatchCapacity)
  }
  let limit = CLIENT_EFFECT_LEDGER_WITNESS_BYTES.to_int()
  guard client_effect_ledger_bundle(
      self.anchor_cid,
      entries,
      prior=Some(self.bundle),
    )
    is Some(bundle) else {
    return Err(EffectDispatchCapacity)
  }
  let base = client_effect_ledger_witness_header(
    self.owner,
    self.run.request,
    self.run.definition,
    Some(bundle),
  )
  let mut extent = base.length() + suffix.length()
  if extent > limit {
    return Err(EffectDispatchCapacity)
  }
  let heads : FixedArray[Int32] = match self.file_progress {
    None => []
    Some(progress) => {
      guard entries is [entry] && entry.state != @effect.Prepared else {
        return Err(InvalidEffectDispatch)
      }
      progress.head_indices(entry.logical_item_locator_cid)
    }
  }
  for entry in entries.iter().concat(heads.iter().map(i => self.entries[i])) {
    // Entry bodies are already admitted and contain the bounded wire.
    guard @scalar.admit_utf8_length(
        entry.wire,
        client_effect_ledger_wire_limits().max_wire_bytes,
      )
      is Ok(bytes) else {
      return Err(EffectDispatchCapacity)
    }
    let added = bytes + 3 * 71 + 2
    if added > 2147483647 - extent {
      return Err(EffectDispatchCapacity)
    }
    extent += added
  }
  guard before_encode(extent, 4 * (entries.length() + heads.length()) + 4, 4)
    is Ok(_) else {
    return Err(EffectDispatchCapacity)
  }
  let start = self.entries.length()
  let all = match self.file_progress {
    None => self.entries + entries
    Some(progress) => {
      guard progress.append_framed(entries, bundle) is Some(all) else {
        return Err(InvalidEffectDispatch)
      }
      progress.revision += responses
      progress.suffix = suffix
      all
    }
  }
  let witness : ClientJournalPhysicalRow = {
    key: scope,
    revision: self.witness.revision + entries.length().to_int64() + responses,
    body: @utf8.encode(base + suffix),
  }
  Ok({
    ..self,
    entries: all,
    bundle,
    suffix,
    witness,
    write: {
      guards: FixedArray::makei(heads.length() + 1, i => {
        if i == 0 {
          { namespace_name: "client_runs", row: self.run_row, }
        } else {
          let prior = client_effect_ledger_entry_mutation(
            scope,
            self.anchor_cid,
            all,
            heads[i - 1],
          )
          {
            namespace_name: prior.target.namespace_name,
            row: { key: prior.target.key, revision: 0L, body: prior.body, },
          }
        }
      }),
      mutations: FixedArray::makei(entries.length(), index => {
        client_effect_ledger_entry_mutation(
          scope,
          self.anchor_cid,
          all,
          start + index,
        )
      }),
      exact_replacement: Some({
        original: {
          namespace_name: "client_effect_custody",
          row: self.witness,
        },
        revision: witness.revision,
        body: witness.body,
      }),
    },
  })
}

///|
/// Retry an already prepared response or Unknown write after an accepted
/// cancellation. No caller may use the updated Run to admit another dispatch.
pub fn[E] ClientDirectEffectLedgerPlan::prepare_cancelled_record_retry(
  self : Self,
  next : Self,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  changed : E,
) -> Result[ClientJournalPhysicalWritePlan, E] {
  let before = self.run_row
  let write = next.write
  guard self.anchor_cid == next.anchor_cid &&
    !self.run.cancellation_requested() &&
    self.run.checkpoint is None &&
    self.run.physical_start_claimed &&
    before.revision < 2147483647L &&
    write.exact_replacement is Some(ledger) &&
    ledger.original.namespace_name == "client_effect_custody" &&
    ledger.original.row.key == self.witness.key &&
    ledger.original.row.revision == self.witness.revision &&
    ledger.original.row.body == self.witness.body else {
    return Err(changed)
  }
  fn original_run(guarded : ClientJournalPhysicalExactRow) -> Bool {
    guarded.namespace_name == "client_runs" &&
    guarded.row.key == before.key &&
    guarded.row.revision == before.revision &&
    guarded.row.body == before.body
  }
  guard write.guards.iter().any(original_run) else { return Err(changed) }
  let current = match read("client_runs", before.key) {
    Ok(Some(row)) => row
    Err(issue) => return Err(issue)
    Ok(None) => return Err(changed)
  }
  guard current.key == before.key &&
    current.revision == before.revision + 1L &&
    @publication.run_definition_namespace(self.run.definition)
    is Some(namespace_id) &&
    decode_client_run_journal_row_with_retained_identity(
      current.body,
      self.run.request,
      self.run.definition,
      require_retained_identity=true,
      before_construction=Some(fund_run),
    )
    is Ok((run, policy, observation)) &&
    run.cancellation_head is Some(head) &&
    head.observed_revision == current.revision &&
    client_run_journal_row_body(
      { ..run, cancellation_head: None, },
      local_run_policy_originals=policy,
      run_observation_originals=observation,
      before_construction=Some(fund_encode),
    ) ==
    Ok(before.body) else {
    return Err(changed)
  }
  confirm_client_cancellation_head_original(
    head,
    namespace_id,
    run.request,
    run.definition,
    current.revision,
    () => {
      let request_id = client_request_caller_id(run.request)
      match read("client_submitted_intents", request_id) {
        Ok(Some(row)) if row.key == request_id && row.revision >= 0L =>
          decode_client_submitted_journal_row(
            row.body,
            before_construction=Some(fund_submission),
          ).map_err(_ => changed)
        Err(issue) => Err(issue)
        _ => Err(changed)
      }
    },
    read,
    changed,
  ).map(_ => {
    ..write,
    guards: write.guards.map(guarded => {
      if original_run(guarded) {
        { ..guarded, row: current, }
      } else {
        guarded
      }
    }),
  })
}

///|
/// Record the provider reply under its existing response keys. An expected
/// Run revision and the witness's exact before-image protect the same write.
pub fn[E] ClientDirectEffectLedgerPlan::prepare_response(
  self : Self,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan?, ClientEffectDispatchWriteIssue[E]] {
  guard self.file_progress is None else { return Err(DispatchOriginalChanged) }
  prepare_effect_ledger_batch_response(
    self.owner,
    self.run_row,
    self.run,
    self.entries,
    None,
    dispatches,
    credential_use_cid,
    status_code,
    body,
    read,
    before_encode,
  ).bind(response => {
    guard response is Some((write, suffix)) else { return Ok(None) }
    guard write.exact_replacement is Some(replacement) &&
      replacement.original.row.revision == self.witness.revision &&
      replacement.original.row.body == self.witness.body else {
      return Err(DispatchOriginalChanged)
    }
    Ok(
      Some({
        ..self,
        write,
        suffix,
        witness: {
          ..self.witness,
          revision: replacement.revision,
          body: replacement.body,
        },
      }),
    )
  })
}

///|
/// Record uncertainty for the same acknowledged dispatch. This consumes no
/// provider authorization and cannot start another attempt.
pub fn[E] ClientDirectEffectLedgerPlan::prepare_unknown(
  self : Self,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientDirectEffectLedgerPlan?, ClientEffectDispatchWriteIssue[E]] {
  guard self.current_prefix() else { return Err(DispatchOriginalChanged) }
  let history = match self.file_progress {
    None => self.entries
    Some(progress) => {
      guard dispatches is [one] else { return Err(DispatchOriginalChanged) }
      progress.history(one.logical_item_locator_cid)
    }
  }
  client_effect_dispatch_unknown_entries(history, dispatches).bind(entries => {
    if entries.is_empty() {
      Ok(None)
    } else {
      self
      .stage_entries(entries, self.suffix, before_encode)
      .map(next => Some(next))
      .map_err(issue => DispatchPlanRefused(issue))
    }
  })
}

///|
/// Return authenticated provider outcomes using the same receipts and
/// append-only transitions as a Checkpoint-owned Effect.
pub fn[E] ClientDirectEffectLedgerPlan::prepare_outcomes(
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
  (FixedArray[@effect.EffectLedgerEntry], ClientDirectEffectLedgerPlan?),
  ClientEffectDispatchWriteIssue[E],
] {
  guard self.file_progress is None else { return Err(DispatchOriginalChanged) }
  prepare_effect_ledger_outcomes(
    self.owner,
    self.run,
    self.run_row.key,
    self.entries,
    None,
    self.preview_cid,
    preview,
    outcomes,
    credential_use_cid,
    status_code,
    body,
    read,
    before_encode,
    before_receipt_encode~,
  ).bind(delta => {
    guard delta.witness.revision == self.witness.revision &&
      delta.witness.body == self.witness.body else {
      return Err(DispatchOriginalChanged)
    }
    if delta.appended.is_empty() {
      return Ok((delta.terminals, None))
    }
    self
    .stage_entries(delta.appended, delta.suffix, before_encode)
    .map_err(issue => DispatchPlanRefused(issue))
    .map(next => {
      let mutations = next.write.mutations
        .iter()
        .concat(delta.receipts.iter())
        .collect()
      let write = {
        ..next.write,
        mutations: FixedArray::from_array(mutations),
      }
      (delta.terminals, Some({ ..next, write, }))
    })
  })
}

///|
/// The same evidence needed for publication, without a Checkpoint claim.
pub struct ClientDirectEffectReceipts {
  members : Array[@publication.PublicationContract]
  outcomes : @publication.EffectSetApplyReceiptEvidence
  priv witness : ClientJournalPhysicalRow
}

///|
pub fn[E] ClientDirectEffectLedgerPlan::read_receipts(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientDirectEffectReceipts, ClientEffectDispatchWriteIssue[E]] {
  guard self.current_prefix() else { return Err(DispatchOriginalChanged) }
  collect_effect_ledger_receipts(
    self.owner,
    self.run,
    self.run_row.key,
    self.entries,
    None,
    self.preview_cid,
    preview,
    members,
    read,
    fund,
    file_original=self.file_original,
  ).bind(collected => {
    let (members, outcomes, witness) = collected
    guard witness.body == self.witness.body &&
      witness.revision == self.witness.revision else {
      return Err(DispatchOriginalChanged)
    }
    Ok({ members, outcomes, witness, })
  })
}

///|
/// An authenticated direct ledger for recorded-response recovery. This owner
/// can settle a saved response and publish, without admitting a physical send.
pub struct ClientRecordedDirectEffect {
  preview_cid : String
  entries : FixedArray[@effect.EffectLedgerEntry]
  priv ledger : ClientDirectEffectLedgerPlan
  priv snapshot : ClientSavedSubmissionSnapshot
}

///|
pub fn[E] ClientLocalSavedRunOriginal::open_recorded_direct_effect(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientRecordedDirectEffect?, ClientEffectDispatchWriteIssue[E]] {
  guard self.claimed_effect_without_checkpoint() &&
    self.publication_binding() is Some(binding) else {
    return Err(DispatchOriginalChanged)
  }
  let (run_row, run) = self.run()
  let invalid = DispatchOriginalChanged
  let scope = client_request_scope_cid(run.request)
  let witness = match
    read("client_effect_custody", scope, CLIENT_EFFECT_LEDGER_WITNESS_BYTES) {
    Ok(Some(row)) => row
    Ok(None) => return Ok(None)
    Err(issue) => return Err(DispatchRead(issue))
  }
  let owner = match read_client_effect_ledger_owner(witness.body) {
    Some(DirectEffectLedgerOwner(digest)) => DirectEffectLedgerOwner(digest)
    Some(CheckpointLedgerOwner(_)) => return Ok(None)
    None => return Err(invalid)
  }
  let definition = @publication.publication_contract_identity(run.definition)
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  guard @publication.effect_preview_run_identity(preview) == definition &&
    client_direct_effect_owner(definition, scope, preview_cid, continuation_cid)
    is Some(original) &&
    original.witness_header() == owner.witness_header() else {
    return Err(invalid)
  }
  read_direct_effect_ledger_witness(
    run,
    owner,
    witness,
    Some(preview),
    read,
    fund,
    Some(self.original.evidence.observation),
  ).bind(value => {
    let (entries, suffix, all_settled, bundle) = value
    let anchor_cid = owner.companion_cid()
    has_unsettled_effect_http_response(
      run,
      entries,
      read,
      include_settled=all_settled,
    ).map(has_response => {
      if !has_response {
        None
      } else {
        let ledger = {
          anchor_cid,
          run_row,
          run,
          policy: Some(self.run_policy_wire),
          binding,
          owner,
          preview_cid,
          file_original: Some(self.original.evidence.observation),
          file_progress: None,
          witness,
          entries,
          bundle,
          suffix,
          write: { guards: [], mutations: [], exact_replacement: None, },
        }
        Some({
          preview_cid,
          entries: FixedArray::from_array(entries),
          ledger,
          snapshot: self.snapshot,
        })
      }
    })
  })
}

///|
/// Validate a direct ledger as part of the original Run's physical custody.
/// Opening its private continuation still requires the caller's admitted
/// Preview and continuation. These entries alone lend neither.
pub fn[E] confirm_client_direct_effect_ledger_custody(
  run : ClientRunJournalEncoding,
  witness : ClientJournalPhysicalRow,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
  observation~ : ClientRunObservationOriginals? = None,
) -> Result[Array[@effect.EffectLedgerEntry], ClientEffectDispatchWriteIssue[E]] {
  guard run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.checkpoint is None &&
    run.effect_material_originals is Some(_) &&
    run.publication_binding is Some(_) &&
    read_client_effect_ledger_owner(witness.body)
    is Some(DirectEffectLedgerOwner(_) as owner) else {
    return Err(DispatchOriginalChanged)
  }
  read_direct_effect_ledger_witness(
    run,
    owner,
    witness,
    None,
    read,
    fund,
    observation,
  ).map(value => value.0)
}

///|
fn[E] read_direct_effect_ledger_witness(
  run : ClientRunJournalEncoding,
  owner : ClientEffectLedgerOwner,
  witness : ClientJournalPhysicalRow,
  file_preview : @publication.EffectPreviewIdentity?,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
  file_original : ClientRunObservationOriginals?,
) -> Result[
  (Array[@effect.EffectLedgerEntry], String, Bool, ClientEffectLedgerBundle),
  ClientEffectDispatchWriteIssue[E],
] {
  let invalid = DispatchOriginalChanged
  let scope = client_request_scope_cid(run.request)
  guard witness.key == scope &&
    witness.body.length().to_int64() <= CLIENT_EFFECT_LEDGER_WITNESS_BYTES &&
    fund(witness.body.length(), CLIENT_EFFECT_LEDGER_WITNESS_FIELDS, 2) is Ok(_) else {
    return Err(invalid)
  }
  let text = @utf8.decode(witness.body) catch { _ => return Err(invalid) }
  let lines = text.split("\n")
  let _ = lines.next()
  let definition = @publication.publication_contract_identity(run.definition)
  guard lines.next().map(StringView::to_owned) == Some(definition) &&
    lines.next().map(StringView::to_owned) == Some(scope) else {
    return Err(invalid)
  }
  let anchor_cid = owner.companion_cid()
  guard lines.next().map(StringView::to_owned) is Some(header) &&
    read_client_effect_ledger_bundle(header) is Some(bundle) else {
    return Err(invalid)
  }
  let limits = client_effect_ledger_wire_limits()
  let (entries, heads) = match
    read_client_effect_ledger_history(
      anchor_cid,
      Some(bundle),
      bundle.count,
      file_preview.map(@publication.effect_preview_semantic_identity),
      (_, previous) => {
        let key = client_effect_ledger_entry_key(scope, anchor_cid, previous)
        let row = match
          read(
            CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE,
            key,
            limits.max_wire_bytes.to_int64(),
          ) {
          Ok(row) => row
          Err(issue) => return Err(DispatchRead(issue))
        }
        guard row is Some(row) &&
          row.key == key &&
          row.revision == 0L &&
          row.body.length() <= limits.max_wire_bytes &&
          fund(row.body.length() * 3, limits.max_nodes, limits.max_depth)
          is Ok(_) &&
          admit_client_effect_ledger_entry_original(row.body, scope)
          is Some(entry) else {
          return Err(invalid)
        }
        Ok(entry)
      },
      invalid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let read = (table, key, bound) => {
    if table == "client_effect_custody" && key == scope {
      Ok(Some(witness))
    } else {
      read(table, key, bound)
    }
  }
  read_effect_ledger_witness(
    owner,
    run,
    entries,
    None,
    scope,
    read,
    file_original~,
    file_preview~,
  ).map(value => {
    let (_, _, suffix) = value
    // A previous recovery may have written all receipts before publication
    // stopped. Use that same saved reply when the complete ledger is settled.
    let all_settled = heads
      .values()
      .all(head => {
        head.state is (@effect.Applied | @effect.Accepted | @effect.Failed)
      })
    (entries, suffix, all_settled, bundle)
  })
}

///|
pub fn[E] ClientRecordedDirectEffect::read_resume_submission(
  self : Self,
  read_submission : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_policy : (Int64) -> Result[Unit, E],
  before_decode : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  changed : E,
  fund_material_read : (Int64) -> Result[Unit, E],
) -> Result[ClientEffectResumeSubmission, E] {
  read_effect_resume_submission(
    self.ledger.run_row,
    self.ledger.run,
    None,
    read_submission,
    fund,
    fund_policy,
    before_decode,
    changed,
    fund_material_read=Some(fund_material_read),
  )
}

///|
pub fn ClientRecordedDirectEffect::publication_ledger(
  self : Self,
) -> ClientDirectEffectLedgerPlan {
  self.ledger
}

///|
pub fn ClientRecordedDirectEffect::guards(
  self : Self,
) -> FixedArray[ClientJournalPhysicalExactRow] {
  [
    { namespace_name: "client_runs", row: self.ledger.run_row, },
    self.witness_guard(),
  ]
}

///|
pub fn ClientRecordedDirectEffect::witness_guard(
  self : Self,
) -> ClientJournalPhysicalExactRow {
  { namespace_name: "client_effect_custody", row: self.ledger.witness, }
}

///|
pub fn[E] ClientRecordedDirectEffect::select_saved_response_reads(
  self : Self,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
) -> Result[
  FixedArray[ClientEffectSavedResponseRead],
  ClientEffectDispatchWriteIssue[E],
] {
  let { run, entries, preview_cid, .. } = self.ledger
  select_saved_effect_response_reads(run, entries, preview_cid, members, read)
}

///|
pub fn[E] ClientRecordedDirectEffect::read_unsettled_dispatches(
  self : Self,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  authorized~ : FixedArray[ClientEffectSavedResponseRead],
) -> Result[
  FixedArray[ClientEffectUnsettledDispatch],
  ClientEffectDispatchWriteIssue[E],
] {
  let { owner, run, run_row, entries, preview_cid, .. } = self.ledger
  read_unsettled_effect_dispatches(
    owner,
    run,
    run_row.key,
    entries,
    None,
    preview_cid,
    members,
    read,
    authorized,
  )
}

///|
pub fn[E] ClientRecordedDirectEffect::prepare_outcome(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  outcome : ClientEffectDispatchOutcome,
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  before_receipt_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[
  (
    FixedArray[@effect.EffectLedgerEntry],
    (Self, ClientJournalPhysicalWritePlan)?,
  ),
  ClientEffectDispatchWriteIssue[E],
] {
  self.ledger
  .prepare_outcomes(
    preview,
    [outcome],
    credential_use_cid,
    status_code,
    body,
    read,
    before_encode,
    before_receipt_encode~,
  )
  .map(result => {
    let (terminals, next) = result
    (
      terminals,
      next.map(ledger => {
        (
          { ..self, entries: FixedArray::from_array(ledger.entries), ledger, },
          ledger.write,
        )
      }),
    )
  })
}

///|
pub fn[E] ClientRecordedDirectEffect::read_receipts(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientDirectEffectReceipts, ClientEffectDispatchWriteIssue[E]] {
  self.ledger.read_receipts(preview, members, read, fund)
}

///|
pub fn ClientRecordedDirectEffect::prepare_unpublished_run(
  self : Self,
  receipts : ClientDirectEffectReceipts,
  now : Int64,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan?, ClientSavedRunStateUpdateIssue] {
  let { snapshot, ledger, .. } = self
  let outcomes = receipts.outcomes
  guard @publication.effect_set_apply_receipt_disposition(outcomes) == 2 &&
    !@publication.effect_set_apply_receipt_all_unattempted(outcomes) else {
    return Ok(None)
  }
  guard receipts.witness.revision == ledger.witness.revision &&
    receipts.witness.body == ledger.witness.body &&
    snapshot.state_original is Some(retained) &&
    retained.resolve() is Ok(original) &&
    decode_combined_reconciliation_state(original.state_wire()) is Some(state) &&
    state.status == @publication.NeedsReconciliation &&
    @canonical.object_field(state.value, "result_availability").bind(
      @canonical.object_fields,
    )
    is Some(results) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) &&
    @publication.run_definition_run_id(ledger.run.definition) is Ok(run_id) else {
    return Err(OriginalUnavailable)
  }
  guard @checkpoint.issue_lifecycle_run_state(
      run_id,
      Failed,
      at,
      results.map(result => result.0),
      client_checkpoint_journal_limits(),
    )
    is Ok(wire) else {
    return Err(OriginalUnavailable)
  }
  prepare_client_run_state_storage_update(
    snapshot,
    snapshot,
    ledger.run.definition,
    None,
    wire,
    fund,
    project_control=true,
  ).map(candidate => candidate.map(client_run_state_storage_update_plan))
}

///|
pub fn ClientDirectEffectLedgerPlan::publication_definition(
  self : Self,
) -> @publication.PublicationContract {
  self.run.definition
}

///|
/// The physical Run key of this direct capture. It conveys no dispatch right.
pub fn ClientDirectEffectLedgerPlan::publication_request_scope(
  self : Self,
) -> String {
  self.run_row.key
}

///|
/// Compare the writer's physical Store binding with the Run's original.
pub fn ClientDirectEffectLedgerPlan::matches_publication_binding(
  self : Self,
  binding : String,
) -> Bool {
  self.binding == binding
}

///|
/// Read the Preview of the first Prepared entry in this Run's direct witness.
/// The committed publication audit compares this independent CID to the final
/// receipt before reading the stored effectful computation.
pub fn[E] ClientLocalSavedRunOriginal::read_effect_publication_preview(
  self : Self,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  changed : E,
) -> Result[String?, E] {
  if !self.claimed_effect_without_checkpoint() {
    return Ok(self.published_effect_preview())
  }
  read_direct_effect_preview(self.run().1, read, changed)
}

///|
pub fn[E] ClientRequestCancellationRun::read_direct_effect_publication_preview(
  self : Self,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  changed : E,
) -> Result[String?, E] {
  let run = self.record
  if run.checkpoint is Some(_) ||
    !run.physical_start_claimed ||
    run.effect_material_originals is None {
    return Ok(None)
  }
  read_direct_effect_preview(run, read, changed)
}

///|
fn[E] read_direct_effect_preview(
  run : ClientRunJournalEncoding,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  changed : E,
) -> Result[String?, E] {
  read_direct_effect_capture_identity(run, read, changed).map(capture => {
    Some(capture.1)
  })
}

///|
/// The direct capture anchor and its first Prepared entry's original Preview,
/// both bound to the same claimed Run. This is a custody read only.
pub fn[E] read_client_direct_effect_capture_identity(
  run : ClientRunJournalEncoding,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  changed : E,
) -> Result[(String, String), E] {
  guard run.checkpoint is None &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.effect_material_originals is Some(_) &&
    run.publication_binding is Some(_) else {
    return Err(changed)
  }
  read_direct_effect_capture_identity(run, read, changed)
}

///|
fn[E] read_direct_effect_capture_identity(
  run : ClientRunJournalEncoding,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  changed : E,
) -> Result[(String, String), E] {
  let scope = client_request_scope_cid(run.request)
  let witness = match
    read("client_effect_custody", scope, CLIENT_EFFECT_LEDGER_WITNESS_BYTES) {
    Ok(Some(value)) => value
    Ok(None) => return Err(changed)
    Err(issue) => return Err(issue)
  }
  guard witness.key == scope &&
    witness.revision >= 0L &&
    witness.body.length().to_int64() <= CLIENT_EFFECT_LEDGER_WITNESS_BYTES &&
    client_direct_effect_witness_anchor(witness.body) is Some(anchor) else {
    return Err(changed)
  }
  let wire = @utf8.decode(witness.body) catch { _ => return Err(changed) }
  let lines = wire.split("\n")
  let _ = lines.next()
  guard lines.next().map(StringView::to_owned) ==
    Some(@publication.publication_contract_identity(run.definition)) &&
    lines.next().map(StringView::to_owned) == Some(scope) &&
    lines.next().map(StringView::to_owned) is Some(header) &&
    read_client_effect_ledger_bundle(header) is Some(bundle) else {
    return Err(changed)
  }
  let key = client_effect_ledger_entry_key(scope, anchor, anchor)
  let limit = client_effect_ledger_wire_limits().max_wire_bytes.to_int64()
  read(CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE, key, limit).bind(value => {
    guard value is Some(entry) &&
      entry.key == key &&
      entry.revision == 0L &&
      entry.body.length().to_int64() <= limit &&
      admit_client_effect_ledger_entry_original(entry.body, scope)
      is Some(original) &&
      original.cid == bundle.first &&
      original.state is @effect.Prepared else {
      return Err(changed)
    }
    Ok((anchor, original.effect_preview_cid))
  })
}

///|
pub fn ClientDirectEffectLedgerPlan::install_publisher(
  self : Self,
  installed : ClientLocalNodeValuesInstalledPolicy,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> @authorization.AdmittedAccountConfiguration?,
  current : () -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  guard installed.authority_scope_cid ==
    client_request_authority_scope_cid(self.run.request) else {
    return Err(@publication.ForeignRequest)
  }
  install_client_local_node_publisher(
    self.run.request,
    self.run.definition,
    self.binding,
    installed.account,
    store,
    request,
    attempt,
    principal,
    connection,
    read_account,
    current,
    _ => true,
  )
}

///|
pub fn ClientDirectEffectLedgerPlan::committed_publication_context(
  self : Self,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  guard self.policy is Some(policy) else {
    return Err(CommittedPublicationOriginal)
  }
  bind_client_committed_run_write_context(
    store,
    self.run.request,
    self.run.definition,
    policy,
    Some(self.binding),
    request,
    limits,
  )
}

///|
pub fn ClientDirectEffectLedgerPlan::captured_result_retention(
  self : Self,
  rows : @publication.PublicationCommitStoreRows,
  fund : (ClientTaskPolicyConstructionStage) -> Bool,
) -> Result[
  ClientJournalPhysicalMutation?,
  @publication.CommittedPublicationIssue,
] {
  captured_effect_result_retention(self.run, self.policy, rows, fund)
}

///|
pub fn ClientDirectEffectLedgerPlan::publication_guards(
  self : Self,
  receipts : ClientDirectEffectReceipts,
  evidence : @publication.EffectfulFinalRunEvidence,
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard @publication.effect_set_apply_receipt_disposition(receipts.outcomes) ==
    0 &&
    physical_equal(
      @publication.effectful_final_run_evidence_outcomes(evidence),
      receipts.outcomes,
    ) else {
    return Err(InvalidOriginal)
  }
  self.receipt_guards(receipts)
}

///|
/// Retain the exact original Run and ledger for an acknowledged disposition.
pub fn ClientDirectEffectLedgerPlan::unpublished_guards(
  self : Self,
  receipts : ClientDirectEffectReceipts,
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard @publication.effect_set_apply_receipt_disposition(receipts.outcomes) !=
    0 &&
    !@publication.effect_set_apply_receipt_all_unattempted(receipts.outcomes) else {
    return Err(InvalidOriginal)
  }
  self.receipt_guards(receipts)
}

///|
fn ClientDirectEffectLedgerPlan::receipt_guards(
  self : Self,
  receipts : ClientDirectEffectReceipts,
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard self.witness.key == receipts.witness.key &&
    self.witness.revision == receipts.witness.revision &&
    self.witness.body == receipts.witness.body else {
    return Err(InvalidOriginal)
  }
  Ok({
    guards: [
      { namespace_name: "client_runs", row: self.run_row, },
      { namespace_name: "client_effect_custody", row: self.witness, },
    ],
    mutations: [],
    exact_replacement: None,
  })
}
