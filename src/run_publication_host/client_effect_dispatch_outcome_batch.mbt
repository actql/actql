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
pub struct ClientEffectUnsettledDispatch {
  member_index : Int32
  row_index : Int32
  dispatch : @effect.EffectLedgerEntry
  response : ClientEffectJournalResponse?
}

///|
pub struct ClientEffectSavedResponseRead {
  member_index : Int32
  canonical_request_cid : String
  metadata : Bytes
  dispatches : Array[String]
}

///|
fn client_effect_dispatch_heads(
  ledger : Array[@effect.EffectLedgerEntry],
) -> (
  Map[String, @effect.EffectLedgerEntry],
  Map[String, @effect.EffectLedgerEntry],
) {
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  let dispatches : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in ledger {
    heads[entry.logical_item_locator_cid] = entry
    if entry.state is @effect.Dispatching {
      dispatches[entry.logical_item_locator_cid] = entry
    }
  }
  (heads, dispatches)
}

///|
/// Look for saved HTTP response metadata for a row that still needs an
/// outcome. Recovery authenticates the body and projects the terminal outcome.
pub fn[E] ClientEffectClosedOriginal::has_unsettled_http_response(
  self : Self,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
) -> Result[Bool, ClientEffectDispatchWriteIssue[E]] {
  guard self.current is Some((_, (run, _, _))) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  has_unsettled_effect_http_response(run, self.checkpoint.effect_ledger, read)
}

///|
fn[E] has_unsettled_effect_http_response(
  run : ClientRunJournalEncoding,
  entries : Array[@effect.EffectLedgerEntry],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  include_settled~ : Bool = false,
) -> Result[Bool, ClientEffectDispatchWriteIssue[E]] {
  let (heads, dispatches) = client_effect_dispatch_heads(entries)
  let scope = client_request_scope_cid(run.request)
  let read_original = (table, key, bound) => {
    read(table, key, bound).map_err(cause => DispatchRead(cause))
  }
  for locator, head in heads {
    let unsettled = head.state is (@effect.Dispatching | @effect.Unknown)
    guard unsettled || include_settled else { continue }
    guard dispatches.get(locator) is Some(dispatch) else {
      if unsettled {
        return Err(DispatchOriginalChanged)
      }
      continue
    }
    let original = read_client_effect_response_original(
      scope,
      dispatch.cid,
      CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
      client_effect_receipt_wire_limits(),
      read_original,
      DispatchOriginalChanged,
    )
    match original {
      Ok(Some({ selection: EffectHttpResponseBody(_, _), .. })) =>
        return Ok(true)
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(false)
}

///|
fn[E] unsettled_effect_dispatch_targets(
  run : ClientRunJournalEncoding,
  entries : Array[@effect.EffectLedgerEntry],
  preview : String,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
) -> Result[
  Array[(Int32, Int32, @effect.EffectLedgerEntry)],
  ClientEffectDispatchWriteIssue[E],
] {
  let (heads, dispatches) = client_effect_dispatch_heads(entries)
  let targets = []
  let scope = client_request_scope_cid(run.request)
  let selected : Set[String] = Set([])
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
            !selected.contains(dispatch.cid) else {
            return Err(DispatchOriginalChanged)
          }
          selected.insert(dispatch.cid)
          targets.push((member_index, row_index, dispatch))
        }
        _ => ()
      }
    }
  }
  Ok(targets)
}

///|
/// Select stored response metadata without borrowing the provider bodies.
fn[E] select_saved_effect_response_reads(
  run : ClientRunJournalEncoding,
  entries : Array[@effect.EffectLedgerEntry],
  preview : String,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
) -> Result[
  FixedArray[ClientEffectSavedResponseRead],
  ClientEffectDispatchWriteIssue[E],
] {
  unsettled_effect_dispatch_targets(run, entries, preview, members).bind(targets => {
    let scope = client_request_scope_cid(run.request)
    let selected : Array[ClientEffectSavedResponseRead] = []
    let groups : Map[(String, String), Int32] = Map([])
    for target in targets {
      let (member_index, _, dispatch) = target
      let original = read_client_effect_response_original(
        scope,
        dispatch.cid,
        CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
        client_effect_receipt_wire_limits(),
        (table, key, bound) => {
          read(table, key, bound).map_err(cause => DispatchRead(cause))
        },
        DispatchOriginalChanged,
        check_orphan=false,
      )
      match original {
        Err(cause) => return Err(cause)
        Ok(Some({ metadata, selection: EffectHttpResponseBody(_, response), })) => {
          let key = (
            dispatch.canonical_request_cid,
            response.credential_use_cid,
          )
          if groups.get(key) is Some(index) {
            let prior = selected[index]
            guard prior.metadata == metadata else {
              return Err(DispatchOriginalChanged)
            }
            prior.dispatches.push(dispatch.cid)
          } else {
            groups[key] = selected.length()
            selected.push({
              member_index,
              canonical_request_cid: dispatch.canonical_request_cid,
              metadata,
              dispatches: [dispatch.cid],
            })
          }
        }
        Ok(_) => ()
      }
    }
    Ok(FixedArray::from_array(selected))
  })
}

///|
/// Read the admitted attempts and their exact authorized response bodies.
fn[E] read_unsettled_effect_dispatches(
  owner : ClientEffectLedgerOwner,
  run : ClientRunJournalEncoding,
  key : String,
  entries : Array[@effect.EffectLedgerEntry],
  checkpoint : ClientCheckpointJournalRecord?,
  preview : String,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  authorized : FixedArray[ClientEffectSavedResponseRead],
) -> Result[
  FixedArray[ClientEffectUnsettledDispatch],
  ClientEffectDispatchWriteIssue[E],
] {
  unsettled_effect_dispatch_targets(run, entries, preview, members).bind(targets => {
    if targets.is_empty() {
      return Ok([])
    }
    let allowed : Map[String, Bytes] = Map([])
    for original in authorized {
      for dispatch in original.dispatches {
        allowed[dispatch] = original.metadata
      }
    }
    let selected : ClientEffectResponseSelection = {
      dispatches: Map([]),
      bodies: Map([]),
      allowed,
    }
    for target in targets {
      let (_, _, dispatch) = target
      selected.dispatches[dispatch.cid] = None
    }
    read_effect_ledger_witness(
      owner,
      run,
      entries,
      checkpoint,
      key,
      read,
      responses=Some(selected),
    ).bind(_ => {
      for dispatch, _ in allowed {
        guard selected.dispatches.get(dispatch) is Some(Some(_)) else {
          return Err(DispatchOriginalChanged)
        }
      }
      Ok(
        FixedArray::from_array(
          targets.map(target => {
            let (member_index, row_index, dispatch) = target
            let response = selected.dispatches.get(dispatch.cid).unwrap_or(None)
            { member_index, row_index, dispatch, response, }
          }),
        ),
      )
    })
  })
}

///|
pub fn[E] ClientEffectClosedOriginal::select_saved_response_reads(
  self : Self,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
) -> Result[
  FixedArray[ClientEffectSavedResponseRead],
  ClientEffectDispatchWriteIssue[E],
] {
  guard self.current is Some((_, (run, _, _))) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  select_saved_effect_response_reads(
    run,
    self.checkpoint.effect_ledger,
    self.checkpoint.artifact.checkpoint.required_artifact_cid,
    members,
    read,
  )
}

///|
pub fn[E] ClientEffectClosedOriginal::read_unsettled_dispatches(
  self : Self,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  authorized~ : FixedArray[ClientEffectSavedResponseRead],
) -> Result[
  FixedArray[ClientEffectUnsettledDispatch],
  ClientEffectDispatchWriteIssue[E],
] {
  guard self.current is Some((row, (run, _, _))) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  let checkpoint = self.checkpoint
  read_unsettled_effect_dispatches(
    CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid),
    run,
    row.key,
    checkpoint.effect_ledger,
    Some(checkpoint),
    checkpoint.artifact.checkpoint.required_artifact_cid,
    members,
    read,
    authorized,
  )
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
        HttpOutcome(response, outcome.outcome_wire),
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
  priv catalog_outcome : ClientCatalogEffectFinalOutcome?
}

///|
pub struct ClientCatalogEffectFinalOutcome {
  priv entries : FixedArray[@effect.EffectLedgerEntry]
  priv write : ClientJournalPhysicalWritePlan
}

///|
/// The final uncertain head and the Run's reconciliation state must advance
/// together. An observed response alone can be saved before this Write.
pub fn ClientEffectClosedOriginal::hold_final_catalog_outcome(
  self : Self,
  entries : FixedArray[@effect.EffectLedgerEntry],
  write : ClientJournalPhysicalWritePlan?,
) -> ClientCatalogEffectFinalOutcome? {
  guard write is Some(write) else { return None }
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in self.checkpoint.effect_ledger {
    heads[entry.logical_item_locator_cid] = entry
  }
  for entry in entries {
    heads[entry.logical_item_locator_cid] = entry
  }
  if heads
    .iter()
    .any(pair => pair.1.state is (@effect.Dispatching | @effect.Unknown)) {
    None
  } else {
    Some({ entries, write, })
  }
}

///|
/// Verify the retained receipt set against the old read and the staged
/// successor of its last uncertain dispatch. The successor is not yet stored.
pub fn[E] ClientEffectClosedOriginal::read_catalog_dispatch_receipt_set(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  staged : ClientCatalogEffectFinalOutcome?,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientEffectDispatchReceiptSet, ClientEffectDispatchWriteIssue[E]] {
  guard staged is Some(staged) else {
    return self.read_dispatch_receipt_set(preview, members, read, fund)
  }
  guard self.current is Some((row, _)) &&
    staged.write.guards is [expected] &&
    expected.namespace_name == "client_runs" &&
    expected.row.key == row.key &&
    expected.row.revision == row.revision &&
    expected.row.body == row.body &&
    staged.write.exact_replacement is Some(witness) else {
    return Err(DispatchOriginalChanged)
  }
  let selected = {
    ..self,
    checkpoint: {
      ..self.checkpoint,
      effect_ledger: self.checkpoint.effect_ledger
      .iter()
      .concat(staged.entries.iter())
      .collect(),
    },
  }
  selected
  .read_dispatch_receipt_set(
    preview,
    members,
    (namespace_name, key, bound) => {
      if namespace_name == witness.original.namespace_name &&
        key == witness.original.row.key {
        return Ok(
          Some({ key, revision: witness.revision, body: witness.body, }),
        )
      }
      for mutation in staged.write.mutations {
        if mutation.target.namespace_name == namespace_name &&
          mutation.target.key == key {
          return Ok(
            Some({
              key,
              revision: mutation.successor_revision(),
              body: mutation.body,
            }),
          )
        }
      }
      read(namespace_name, key, bound)
    },
    fund,
  )
  .map(receipts => { ..receipts, catalog_outcome: Some(staged), })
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
    { members, outcomes, original: self, witness, catalog_outcome: None, }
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
  file_original~ : ClientRunObservationOriginals? = None,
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
      file_original~,
      file_preview=Some(preview),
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
fn ClientEffectDispatchReceiptSet::terminal_plan(
  self : Self,
  row : ClientJournalPhysicalRow,
  body : Bytes,
) -> ClientJournalPhysicalWritePlan {
  let plan = effect_run_checkpoint_plan(row, body, [
    { namespace_name: "client_runs", row, },
    { namespace_name: "client_effect_custody", row: self.witness, },
  ])
  guard self.catalog_outcome is Some(staged) else { return plan }
  let mutations = plan.mutations
    .iter()
    .concat(
      staged.write.mutations
      .iter()
      .filter(mutation => mutation.target.namespace_name != "client_runs"),
    )
    .collect()
  {
    guards: staged.write.guards,
    exact_replacement: staged.write.exact_replacement,
    mutations: FixedArray::from_array(mutations),
  }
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
pub(all) enum ClientEffectTerminalOwner {
  ResumedEffect(String, @checkpoint.ResumeClaim, @checkpoint.ResumeBinding)
  CatalogEffectReconciliation(String, ClientJournalPhysicalRow)
}

///|
/// The reconciliation observation and its Checkpoint share the Run row.
pub fn ClientEffectClosedOriginal::matches_catalog_reconciliation(
  self : Self,
  checkpoint_cid : String,
  expected : ClientJournalPhysicalRow,
) -> Bool {
  self.companion &&
  self.current is Some((row, _)) &&
  row.key == expected.key &&
  row.revision == expected.revision &&
  row.body == expected.body &&
  self.checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
  self.checkpoint.state.status == @publication.NeedsReconciliation
}

///|
fn ClientEffectDispatchReceiptSet::terminal_checkpoint(
  self : Self,
  owner : ClientEffectTerminalOwner,
  now : Int64,
  published : Bool,
) -> Result[ClientCheckpointJournalRecord, ClientEffectResolutionOriginalIssue] {
  let checkpoint = self.original.checkpoint
  match owner {
    ResumedEffect(intent_id, claim, binding) => {
      guard self.original.current is Some((_, (run, _, _))) &&
        checkpoint.binding == binding &&
        checkpoint.resume_intent_id == Some(intent_id) &&
        checkpoint.state.status == @publication.Resuming &&
        (
          !published ||
          (!checkpoint.settlement_only && !run.cancellation_requested())
        ) &&
        checkpoint.resume_intent is Some(intent) else {
        return Err(InvalidOriginal)
      }
      guard @checkpoint.decide_resume_fence(intent, claim, now) ==
        @checkpoint.FenceCurrent else {
        return Err(ResumeFenceStale)
      }
      Ok({
        ..checkpoint,
        resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
      })
    }
    CatalogEffectReconciliation(checkpoint_cid, expected) => {
      guard self.original.matches_catalog_reconciliation(
        checkpoint_cid, expected,
      ) else {
        return Err(InvalidOriginal)
      }
      Ok({ ..checkpoint, unknown_effects: [], })
    }
  }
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
  self.prepare_unpublished_run_with_owner(
    ResumedEffect(intent_id, claim, binding),
    now,
    before_encode,
  )
}

///|
pub fn ClientEffectDispatchReceiptSet::prepare_unpublished_run_with_owner(
  self : Self,
  owner : ClientEffectTerminalOwner,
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
  if owner is CatalogEffectReconciliation(_, _) && disposition == 1 {
    return Ok(None)
  }
  guard self.original.current is Some((row, (run, policy, observation))) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(InvalidOriginal)
  }
  let checkpoint = match self.terminal_checkpoint(owner, now, false) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let unknown_effects = if disposition == 1 {
    guard @publication.effect_set_apply_reconciliation_effects(self.outcomes)
      is Ok(effects) else {
      return Err(InvalidOriginal)
    }
    effects
  } else {
    []
  }
  let next = match
    complete_unpublished_effect_checkpoint(checkpoint, at, unknown_effects) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    next,
    Some(before_encode),
    companion=self.original.companion,
  ).map(body => Some(self.terminal_plan(row, body)))
}

///|
/// Construct the unpublished state from the owner's known Effect outcomes.
pub fn complete_unpublished_effect_checkpoint(
  checkpoint : ClientCheckpointJournalRecord,
  at : String,
  unknown_effects : Array[String],
) -> Result[ClientCheckpointJournalRecord, ClientEffectResolutionOriginalIssue] {
  let limits = client_checkpoint_journal_limits()
  let run_id = checkpoint.state.run_id
  let declared = checkpoint.declared_results
  let wire = if unknown_effects.is_empty() {
    @checkpoint.issue_lifecycle_run_state(run_id, Failed, at, declared, limits)
  } else {
    @checkpoint.issue_waiting_exit_run_state(
      run_id, at, declared, unknown_effects, limits,
    )
  }
  wire
  .bind(body => @checkpoint.admit_run_state_wire(body, limits))
  .map(state => { ..checkpoint, state, updated_at: at, unknown_effects, })
  .map_err(issue => State(issue))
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
  self.prepare_published_run_with_owner(
    ResumedEffect(intent_id, claim, binding),
    evidence,
    publication,
    view,
    now,
    before_encode,
  )
}

///|
pub fn ClientEffectDispatchReceiptSet::prepare_published_run_with_owner(
  self : Self,
  owner : ClientEffectTerminalOwner,
  evidence : @publication.EffectfulFinalRunEvidence,
  publication : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  now : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard self.terminal_checkpoint(owner, now, true) is Ok(checkpoint) else {
    return Err(InvalidOriginal)
  }
  let limits = client_checkpoint_journal_limits()
  guard self.original.current is Some((row, (run, policy, observation))) &&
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
  let next = { ..checkpoint, state, updated_at: at, }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    next,
    Some(before_encode),
    companion=self.original.companion,
  ).map(body => self.terminal_plan(row, body))
}
