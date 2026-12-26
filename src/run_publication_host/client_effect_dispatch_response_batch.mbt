///|
/// Only an identified, unacknowledged response Write can be observed again.
/// Keep the original plan so the same attempt must match every successor.
pub fn[Mark, Attempt, Cause, Issue] client_effect_response_commit_reobservation(
  observation : ClientJournalCommitObservation[Mark, Attempt, Cause, Issue],
  plan : ClientJournalPhysicalWritePlan?,
) -> (Attempt, ClientJournalPhysicalWritePlan)? {
  match (observation, plan) {
    (OutcomeUnknown(Some(attempt), _), Some(original)) =>
      Some((attempt, original))
    _ => None
  }
}

///|
/// The observation must match the entire successor and return its Read before
/// it can confirm the response. This result conveys no dispatch authority.
pub fn[Issue] finish_client_effect_response_commit_observation(
  observed : Result[Bool, Issue],
  unconfirmed : Issue,
) -> Result[Unit, Issue] {
  match observed {
    Ok(true) => Ok(())
    Ok(false) => Err(unconfirmed)
    Err(issue) => Err(issue)
  }
}

///|
fn[E] client_effect_dispatched_members(
  dispatches : FixedArray[@effect.EffectLedgerEntry],
) -> Result[
  Map[String, @effect.EffectLedgerEntry],
  ClientEffectDispatchWriteIssue[E],
] {
  guard dispatches is [first, ..] else { return Err(DispatchOriginalChanged) }
  if !client_fresh_effect_ledger_fits(dispatches.length().to_int64()) {
    return Err(DispatchPlanRefused(EffectDispatchCapacity))
  }
  let targets : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in dispatches {
    let locator = entry.logical_item_locator_cid
    guard entry.state is @effect.Dispatching &&
      entry.canonical_request_cid == first.canonical_request_cid &&
      !targets.contains(locator) else {
      return Err(DispatchOriginalChanged)
    }
    targets[locator] = entry
  }
  Ok(targets)
}

///|
/// Keep the same possibly-sent attempts on the original Run. The write does
/// not acquire dispatch authority or require the old resume lease to be live.
pub fn[E] ClientEffectClosedOriginal::prepare_dispatch_batch_unknown(
  self : Self,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan?, ClientEffectDispatchWriteIssue[E]] {
  guard self.current is Some(before) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  let (row, (run, _, _)) = before
  let checkpoint = self.checkpoint
  let entries = match
    client_effect_dispatch_unknown_entries(checkpoint.effect_ledger, dispatches) {
    Ok(entries) => entries
    Err(issue) => return Err(issue)
  }
  read_effect_dispatch_witness(run, checkpoint, row.key, read).bind(original => {
    if entries.is_empty() {
      Ok(None)
    } else {
      let (witness, _, suffix) = original
      stage_effect_dispatch_entries(
        before,
        checkpoint,
        entries,
        entries.length(),
        witness,
        suffix,
        before_encode,
      ).map(plan => Some(plan))
    }
  })
}

///|
fn[E] client_effect_dispatch_unknown_entries(
  ledger : Array[@effect.EffectLedgerEntry],
  dispatches : FixedArray[@effect.EffectLedgerEntry],
) -> Result[Array[@effect.EffectLedgerEntry], ClientEffectDispatchWriteIssue[E]] {
  let targets = match client_effect_dispatched_members(dispatches) {
    Ok(targets) => targets
    Err(issue) => return Err(issue)
  }
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  for entry in ledger {
    let locator = entry.logical_item_locator_cid
    if targets.get(locator) is Some(original) &&
      (entry.wire == original.wire || heads.contains(locator)) {
      heads[locator] = entry
    }
  }
  let entries : Array[@effect.EffectLedgerEntry] = []
  for entry in dispatches {
    guard heads.get(entry.logical_item_locator_cid) is Some(head) else {
      return Err(DispatchOriginalChanged)
    }
    match client_effect_unknown_successor(head) {
      Ok(next) if next.cid != head.cid => entries.push(next)
      Ok(_) => ()
      Err(issue) => return Err(DispatchPlanRefused(EffectDispatchLedger(issue)))
    }
  }
  Ok(entries)
}

///|
/// Retain the response for exactly the rows owned by one physical send.
pub fn[E] ClientEffectClosedOriginal::prepare_dispatch_batch_response(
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
) -> Result[ClientJournalPhysicalWritePlan?, ClientEffectDispatchWriteIssue[E]] {
  let checkpoint = self.checkpoint
  guard self.current is Some((row, (run, _, _))) && self.companion else {
    return Err(DispatchOriginalChanged)
  }
  prepare_client_checkpoint_effect_http_response(
    row, run, checkpoint, dispatches, credential_use_cid, status_code, body, read,
    before_encode,
  )
}

///|
/// Shared response plan for an already authenticated Checkpoint dispatch.
/// The caller must hold its original bounded Read and apply the plan under
/// the original Journal Write. No replay or dispatch authority is returned.
pub fn[E] prepare_client_checkpoint_effect_http_response(
  row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  progress~ : ClientEffectLedgerProgress? = None,
) -> Result[ClientJournalPhysicalWritePlan?, ClientEffectDispatchWriteIssue[E]] {
  prepare_effect_ledger_batch_response(
    CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid),
    row,
    run,
    checkpoint.effect_ledger,
    Some(checkpoint),
    dispatches,
    credential_use_cid,
    status_code,
    body,
    read,
    before_encode,
    progress~,
  ).map(result => result.map(pair => pair.0))
}

///|
fn[E] prepare_effect_ledger_batch_response(
  owner : ClientEffectLedgerOwner,
  row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  entries : Array[@effect.EffectLedgerEntry],
  checkpoint : ClientCheckpointJournalRecord?,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  progress~ : ClientEffectLedgerProgress? = None,
) -> Result[
  (ClientJournalPhysicalWritePlan, String)?,
  ClientEffectDispatchWriteIssue[E],
] {
  let changed = DispatchOriginalChanged
  let capacity = DispatchPlanRefused(EffectDispatchCapacity)
  let targets = match client_effect_dispatched_members(dispatches) {
    Ok(targets) => targets
    Err(issue) => return Err(issue)
  }
  if body.length() > CLIENT_EFFECT_SAVED_RESPONSE_BYTES {
    return Err(capacity)
  }
  guard @effect.prepare_effect_response_record_metadata(
      credential_use_cid,
      status_code,
      body,
      CLIENT_EFFECT_SAVED_RESPONSE_BYTES.to_int64(),
    )
    is Some(metadata) else {
    return Err(changed)
  }
  let wire = metadata.wire()
  let digest = @sha.hex(wire)
  let body_key = client_effect_http_response_key(row.key, metadata)
  let mut suffix = ""
  let mut evidence_ordinal = -1
  let pending : Array[String] = []
  let (prior, base) = if progress is Some(index) {
    guard checkpoint is Some(checkpoint) &&
      dispatches is [dispatch] &&
      index.dispatch_index(dispatch) is Some(ordinal) &&
      index.witness(run.request, run.definition, checkpoint) is Some(current) &&
      current.key == row.key else {
      return Err(changed)
    }
    match
      read("client_effect_custody", row.key, CLIENT_EFFECT_LEDGER_WITNESS_BYTES) {
      Ok(Some(original)) if original.key == current.key &&
        original.body == current.body &&
        original.revision == current.revision => ()
      Ok(_) => return Err(changed)
      Err(issue) => return Err(DispatchRead(issue))
    }
    // A replay must still own exactly this stored pair. A missing member
    // cannot turn a saved response back into a pending insert.
    let saved = match
      read_client_effect_saved_response(
        run.request,
        dispatch.cid,
        CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
        client_effect_receipt_wire_limits(),
        (table, key, limit) => {
          read(table, key, limit).map_err(issue => DispatchRead(issue))
        },
        changed,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match (index.responses.get(dispatch.cid), saved) {
      (None, None) => ()
      (Some((previous, stored)), Some(original)) if previous.wire ==
        dispatch.wire &&
        stored == digest &&
        original.metadata == wire &&
        original.body == body &&
        original.protocol is HttpOriginal(_, _) => return Ok(None)
      _ => return Err(changed)
    }
    guard index.response_suffix(ordinal, digest) is Some(next) else {
      return Err(changed)
    }
    evidence_ordinal = Int32::max(ordinal, index.last_evidence)
    suffix = next
    pending.push(dispatch.cid)
    (
      current,
      client_effect_ledger_witness_header(
        owner,
        run.request,
        run.definition,
        index.bundle,
      ),
    )
  } else {
    let mut matched = 0
    let mut invalid = false
    let mut raw_matched = false
    let (prior, base, _) = match
      read_effect_ledger_witness(
        owner,
        run,
        entries,
        checkpoint,
        row.key,
        (table, key, bound) => {
          read(table, key, bound).bind(value => {
            if table == "client_effect_response_bytes" &&
              key == body_key &&
              value is Some(original) {
              raw_matched = original.body == body
            }
            Ok(value)
          })
        },
        visit=Some((entry, old) => {
          match targets.get(entry.logical_item_locator_cid) {
            Some(original) if original.cid == entry.cid => {
              matched += 1
              invalid = invalid || original.wire != entry.wire
              let expected = client_effect_response_witness_fragment(
                entry.cid,
                digest,
              )
              match old {
                None => pending.push(entry.cid)
                Some(fragment) => invalid = invalid || fragment != expected
              }
              suffix = extend_client_effect_evidence(suffix, expected)
            }
            _ =>
              if old is Some(fragment) {
                suffix = extend_client_effect_evidence(suffix, fragment)
              }
          }
        }),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard !invalid && matched == targets.length() else { return Err(changed) }
    if pending.is_empty() {
      return if raw_matched { Ok(None) } else { Err(changed) }
    }
    if pending.length() != matched {
      return Err(changed)
    }
    (prior, base)
  }
  let extent = base.length() + suffix.length()
  let bytes = extent.to_int64() +
    body.length().to_int64() +
    wire.length().to_int64() * pending.length().to_int64()
  if extent.to_int64() > CLIENT_EFFECT_LEDGER_WITNESS_BYTES ||
    bytes > 2147483647L ||
    before_encode(bytes.to_int(), 4 * pending.length() + 12, 4) is Err(_) {
    return Err(capacity)
  }
  let run_original : ClientJournalPhysicalExactRow = {
    namespace_name: "client_runs",
    row,
  }
  let mutations : Array[ClientJournalPhysicalMutation] = []
  if checkpoint is Some(_) {
    mutations.push({
      target: { namespace_name: "client_runs", key: row.key, },
      expected_revision: Some(row.revision),
      body: row.body,
    })
  }
  mutations.push({
    target: { namespace_name: "client_effect_response_bytes", key: body_key, },
    expected_revision: None,
    body,
  })
  for dispatch in pending {
    mutations.push({
      target: { namespace_name: "client_effect_response_meta", key: dispatch, },
      expected_revision: None,
      body: wire,
    })
  }
  // Only the caller's exclusive, discardable transaction prefix advances.
  // It becomes visible to another operation after the physical commit.
  if progress is Some(index) {
    let dispatch = dispatches[0]
    index.responses[dispatch.cid] = (dispatch, digest)
    index.last_evidence = evidence_ordinal
    index.suffix = suffix
    index.revision += 1L
  }
  Ok(
    Some(
      (
        {
          guards: if checkpoint is Some(_) {
            []
          } else {
            [run_original]
          },
          mutations: FixedArray::from_array(mutations),
          exact_replacement: Some({
            original: { namespace_name: "client_effect_custody", row: prior, },
            revision: prior.revision + pending.length().to_int64(),
            body: @utf8.encode(base + suffix),
          }),
        },
        suffix,
      ),
    ),
  )
}
