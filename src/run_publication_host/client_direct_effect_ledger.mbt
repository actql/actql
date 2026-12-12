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
  priv witness : ClientJournalPhysicalRow
  priv entries : Array[@effect.EffectLedgerEntry]
  priv suffix : String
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
  let (run, policy, _) = match
    read_claimed_effect_waiting_run(
      request,
      materials.run_definition,
      before,
      publication.body,
      Some(before_decode),
    ) {
    Ok(original) => original
    Err(_) => return Err(InvalidEffectDispatch)
  }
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
  guard client_effect_ledger_base_text_for_owner(
      owner,
      run.request,
      run.definition,
      entries,
    )
    is Some(witness) &&
    witness.length().to_int64() <= CLIENT_EFFECT_LEDGER_WITNESS_BYTES else {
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
  for entry in entries {
    mutations.push(client_effect_ledger_entry_mutation(scope, owner_cid, entry))
  }
  Ok({
    anchor_cid: owner_cid,
    run_row: before,
    run,
    policy,
    binding: publication.body,
    owner,
    preview_cid: subject,
    witness,
    entries,
    suffix: "",
    write: {
      guards: [{ namespace_name: "client_runs", row: before, }],
      mutations: FixedArray::from_array(mutations),
      exact_replacement: None,
    },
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
  let scope = self.run_row.key
  match
    plan_prepared_effect_ledger_batch(
      scope,
      self.preview_cid,
      self.entries,
      claims,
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
) -> Result[ClientDirectEffectLedgerPlan, ClientEffectRowDispatchIssue] {
  let scope = self.run_row.key
  let all = self.entries + entries
  let limit = CLIENT_EFFECT_LEDGER_WITNESS_BYTES.to_int()
  let witness_bytes = 216 + 72 * all.length() + suffix.length()
  if all.length() > CLIENT_EFFECT_LEDGER_COMPANION_RECORDS ||
    witness_bytes > limit {
    return Err(EffectDispatchCapacity)
  }
  let mut extent = witness_bytes
  for entry in entries {
    // Entry bodies are already admitted and contain the bounded wire.
    guard @scalar.admit_utf8_length(
        entry.wire,
        client_effect_ledger_wire_limits().max_wire_bytes,
      )
      is Ok(bytes) else {
      return Err(EffectDispatchCapacity)
    }
    extent += bytes + 3 * 71 + 2
  }
  guard before_encode(extent, 4 * entries.length() + 4, 4) is Ok(_) &&
    client_effect_ledger_base_text_for_owner(
      self.owner,
      self.run.request,
      self.run.definition,
      all,
    )
    is Some(base) &&
    @scalar.utf8_length_within(base + suffix, limit) is Some(_) else {
    return Err(EffectDispatchCapacity)
  }
  let witness : ClientJournalPhysicalRow = {
    key: scope,
    revision: self.witness.revision + entries.length().to_int64(),
    body: @utf8.encode(base + suffix),
  }
  Ok({
    ..self,
    entries: all,
    suffix,
    witness,
    write: {
      guards: [{ namespace_name: "client_runs", row: self.run_row, }],
      mutations: FixedArray::makei(entries.length(), index => {
        client_effect_ledger_entry_mutation(
          scope,
          self.anchor_cid,
          entries[index],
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
) -> Result[
  (FixedArray[@effect.EffectLedgerEntry], ClientDirectEffectLedgerPlan?),
  ClientEffectDispatchWriteIssue[E],
] {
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
/// Recovered ledger originals are observations only. They contain no live
/// execution owner and provide no route back to a Prepared send claim.
pub struct ClientObservedDirectEffectLedger {
  anchor_cid : String
  entries : FixedArray[@effect.EffectLedgerEntry]
}

///|
/// Check the original run and evidence before issuing a restored observation.
/// The caller must already have authenticated both retained evidence roles.
pub fn[E] read_client_direct_effect_ledger(
  run : ClientRunJournalEncoding,
  preview : @publication.EffectPreviewIdentity,
  continuation_cid : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  ClientObservedDirectEffectLedger?,
  ClientEffectDispatchWriteIssue[E],
] {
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
  guard witness.body.length().to_int64() <= CLIENT_EFFECT_LEDGER_WITNESS_BYTES &&
    run.checkpoint is None &&
    @publication.effect_preview_run_identity(preview) == definition &&
    client_direct_effect_owner(definition, scope, preview_cid, continuation_cid)
    is Some(original) &&
    original.witness_header() == owner.witness_header() &&
    fund(witness.body.length(), CLIENT_EFFECT_LEDGER_COMPANION_RECORDS, 2)
    is Ok(_) else {
    return Err(invalid)
  }
  let text = @utf8.decode(witness.body) catch { _ => return Err(invalid) }
  let lines = text.split("\n")
  let _ = lines.next()
  guard lines.next().map(StringView::to_owned) == Some(definition) &&
    lines.next().map(StringView::to_owned) == Some(scope) else {
    return Err(invalid)
  }
  let anchor_cid = owner.companion_cid()
  let entries : Array[@effect.EffectLedgerEntry] = []
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  let limits = client_effect_ledger_wire_limits()
  for line in lines {
    if line == "response" || line == "receipt" {
      break
    }
    let cid = line.to_owned()
    guard entries.length() < CLIENT_EFFECT_LEDGER_COMPANION_RECORDS &&
      valid_client_request_cid(cid) else {
      return Err(invalid)
    }
    let key = client_effect_ledger_entry_key(scope, anchor_cid, cid)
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
      fund(row.body.length() * 3, limits.max_nodes, limits.max_depth) is Ok(_) &&
      admit_client_effect_ledger_entry_original(row.body, scope, cid)
      is Some(entry) &&
      entry.effect_preview_cid == preview_cid &&
      @effect.effect_ledger_entry_follows(
        heads.get(entry.logical_item_locator_cid),
        entry,
      ) else {
      return Err(invalid)
    }
    entries.push(entry)
    heads[entry.logical_item_locator_cid] = entry
  }
  if entries.is_empty() {
    return Err(invalid)
  }
  read_effect_ledger_witness(owner, run, entries, None, scope, (
    table,
    key,
    bound,
  ) => {
    if table == "client_effect_custody" && key == scope {
      Ok(Some(witness))
    } else {
      read(table, key, bound)
    }
  }).map(_ => Some({ anchor_cid, entries: FixedArray::from_array(entries), }))
}

///|
pub fn ClientDirectEffectLedgerPlan::publication_definition(
  self : Self,
) -> @publication.PublicationContract {
  self.run.definition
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
  guard self.witness.revision == receipts.witness.revision &&
    self.witness.body == receipts.witness.body &&
    @publication.effect_set_apply_receipt_disposition(receipts.outcomes) == 0 &&
    physical_equal(
      @publication.effectful_final_run_evidence_outcomes(evidence),
      receipts.outcomes,
    ) else {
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
