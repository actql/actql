///|
// The independent physical custody record is bounded in ASCII bytes.
pub const CLIENT_EFFECT_LEDGER_WITNESS_BYTES : Int64 = 117416L

///|
// Owner, Definition, scope, four bundle fields and optional evidence CID.
const CLIENT_EFFECT_LEDGER_WITNESS_FIELDS : Int32 = 8

///|
/// Separate Effect members can address the same primary key in different
/// resources. Their row idempotency keys may coincide in one Preview.
pub(all) struct ClientRegisteredEffectLedgerRow {
  original_membership_cid : String
  dispatch_key_cid : String
  canonical_request_cid : String
}

///|
pub fn ClientRegisteredEffectLedgerRow::same_item(
  self : Self,
  entry : @effect.EffectLedgerEntry,
) -> Bool {
  self.original_membership_cid == entry.original_membership_cid &&
  self.dispatch_key_cid == entry.dispatch_key_cid
}

///|
// Prepared, dispatching, possible Unknown, then terminal. A retry observes
// the original head and needs only the successors it can still append.
fn client_effect_remaining_entries(head : @effect.EffectRowState?) -> Int64 {
  match head {
    None => 4L
    Some(@effect.Prepared) => 3L
    Some(@effect.Dispatching) => 2L
    Some(@effect.Unknown) => 1L
    Some(@effect.Applied | @effect.Accepted | @effect.Failed) => 0L
  }
}

///|
// Each history visit consumes one unit of the existing Effect work
// allowance. The actual row bodies still need their original Read and
// Write reservations. No Checkpoint or witness slot count is involved.
pub fn client_effect_history_work_fits(count : Int64) -> Bool {
  count >= 0L &&
  count <=
  client_standard_effect_computation_limits().effects.max_work.to_int64()
}

///|
/// Before any physical target read or first dispatch, fund every possible
/// successor for the complete set, including independent member rows.
pub fn client_fresh_effect_ledger_fits(count : Int64) -> Bool {
  client_effect_history_work_fits(count) &&
  client_effect_history_work_fits(count * client_effect_remaining_entries(None))
}

///|
/// Project the reachable history of the registered serial owner. Each row has
/// one dispatch and at most one response and receipt. Repeated observation
/// of Unknown reuses the original head. Only the history may have more than
/// one Unknown entry on a historical row.
pub fn client_registered_effect_projected_ledger_entries(
  entries : Array[@effect.EffectLedgerEntry],
  rows : Iter[ClientRegisteredEffectLedgerRow],
) -> Result[Int32, ClientEffectRowDispatchIssue] {
  let mut growth = 0L
  let mut count = 0L
  let mut covered = 0L
  for row in rows {
    if !client_effect_history_work_fits(count + 1L) {
      return Err(EffectDispatchCapacity)
    }
    let mut head = None
    for entry in entries {
      if row.same_item(entry) {
        if entry.canonical_request_cid != row.canonical_request_cid {
          return Err(InvalidEffectDispatch)
        }
        covered += 1L
        head = Some(entry.state)
      }
    }
    count += 1L
    growth += client_effect_remaining_entries(head)
  }
  if covered != entries.length().to_int64() {
    return Err(InvalidEffectDispatch)
  }
  let projected = entries.length().to_int64() + growth
  if !client_effect_history_work_fits(projected) {
    return Err(EffectDispatchCapacity)
  }
  Ok(growth.to_int())
}

///|
fn client_effect_response_witness_fragment(
  dispatch_cid : String,
  metadata_digest : String,
) -> String {
  "\nresponse\n" + dispatch_cid + "\n" + metadata_digest
}

///|
fn client_effect_receipt_witness_fragment(
  terminal_cid : String,
  receipt_cid : String,
) -> String {
  "\nreceipt\n" + terminal_cid + "\n" + receipt_cid
}

///|
/// The journal and custody share the same ordered commitment. The custody
/// additionally binds the original response and receipt evidence.
pub fn client_effect_ledger_base_witness(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
) -> Bytes? {
  client_effect_ledger_base_text(request, definition, checkpoint).map(text => {
    @utf8.encode(text)
  })
}

///|
fn client_effect_ledger_base_text(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
) -> String? {
  client_effect_ledger_base_text_for_owner(
    CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid),
    request,
    definition,
    checkpoint.effect_ledger,
  )
}

///|
fn client_effect_ledger_base_text_for_owner(
  owner : ClientEffectLedgerOwner,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  entries : Array[@effect.EffectLedgerEntry],
) -> String? {
  let bundle = if entries.is_empty() {
    None
  } else {
    guard client_effect_ledger_bundle(owner.companion_cid(), entries)
      is Some(frame) else {
      return None
    }
    Some(frame)
  }
  Some(client_effect_ledger_witness_header(owner, request, definition, bundle))
}

///|
fn client_effect_ledger_witness_header(
  owner : ClientEffectLedgerOwner,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  bundle : ClientEffectLedgerBundle?,
) -> String {
  owner.witness_header() +
  "\n" +
  @publication.publication_contract_identity(definition) +
  "\n" +
  client_request_scope_cid(request) +
  "\n" +
  bundle.map(frame => frame.wire()).unwrap_or("")
}

///|
// Bind the exact response metadata digest or terminal receipt to its entry.
// Restore in ledger order, even when a batch persisted replies out of order.
// The empty prefix is the unsent witness. Each later prefix is one CID.
fn extend_client_effect_evidence(
  previous : String,
  fragment : String,
) -> String {
  "\nsha256:" +
  @sha.hex(
    @utf8.encode("actql-effect-ledger-evidence/0.1" + previous + fragment),
  )
}

///|
fn client_effect_file_evidence(
  previous : String,
  dispatch : String,
  metadata : Bytes,
  terminal : String,
  receipt : String,
) -> String {
  extend_client_effect_evidence(
    extend_client_effect_evidence(
      previous,
      client_effect_response_witness_fragment(dispatch, @sha.hex(metadata)),
    ),
    client_effect_receipt_witness_fragment(terminal, receipt),
  )
}

///|
/// Rebuild the independent witness from authenticated responses and receipts
/// borrowed on one Store snapshot. The response reader returns the original
/// metadata after checking it against the original payload and dispatch.
/// The second value is the revision of this exact witness.
pub fn[E] client_effect_ledger_witness(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
  read_response : (@effect.EffectLedgerEntry) -> Result[Bytes?, E],
  read_receipt : (@effect.EffectLedgerEntry) -> Result[
    @publication.PublicationContract,
    E,
  ],
  custody_lost : E,
  retain~ : ((ClientEffectLedgerProgress) -> Unit)? = None,
) -> Result[(Bytes, Int64), E] {
  let owner = CheckpointLedgerOwner(checkpoint.artifact.checkpoint_cid)
  let bundle = client_effect_ledger_bundle(
    owner.companion_cid(),
    checkpoint.effect_ledger,
  )
  if bundle is None && !checkpoint.effect_ledger.is_empty() {
    return Err(custody_lost)
  }
  let base = client_effect_ledger_witness_header(
    owner, request, definition, bundle,
  )
  let responses = Map([])
  client_effect_ledger_original_suffix(
    checkpoint.effect_ledger,
    read_response,
    read_receipt,
    custody_lost,
    responses~,
  ).map(evidence => {
    let revision = client_effect_ledger_witness_revision(
      Some(checkpoint),
      evidence.1,
    )
    if retain is Some(save) {
      save(
        client_effect_ledger_progress(
          checkpoint.artifact.checkpoint_cid,
          checkpoint.artifact.checkpoint.required_artifact_cid,
          checkpoint.effect_ledger,
          client_request_scope_cid(request),
          @publication.publication_contract_identity(definition),
          bundle,
          evidence.0,
          revision,
          responses,
        ),
      )
    }
    (@utf8.encode(base + evidence.0), revision)
  })
}

///|
// Registered refusal appends one Prepared head in its terminal custody Write.
// Older ledgers already account for all of their pre-prepared rows.
fn client_effect_ledger_witness_revision(
  checkpoint : ClientCheckpointJournalRecord?,
  revision : Int64,
) -> Int64 {
  if checkpoint is Some(original) &&
    original.artifact.checkpoint.kind == @checkpoint.EffectSet &&
    original.effect_ledger.last() is Some({ state: @effect.Prepared, .. }) &&
    original.effect_ledger.any(@effect.EffectLedgerEntry::has_definite_receipt) &&
    client_checkpoint_is_revalidation_failure(
      original.state,
      original.updated_at,
      original.declared_results,
      client_checkpoint_journal_limits(),
    ) {
    revision + 1L
  } else {
    revision
  }
}

///|
fn[E] client_effect_ledger_original_suffix(
  entries : Array[@effect.EffectLedgerEntry],
  read_response : (@effect.EffectLedgerEntry) -> Result[Bytes?, E],
  read_receipt : (@effect.EffectLedgerEntry) -> Result[
    @publication.PublicationContract,
    E,
  ],
  custody_lost : E,
  visit~ : ((@effect.EffectLedgerEntry, String?) -> Unit)? = None,
  responses~ : Map[String, (@effect.EffectLedgerEntry, String)] = Map([]),
) -> Result[(String, Int64), E] {
  if entries.is_empty() {
    return Ok(("", 0L))
  }
  let mut body = ""
  fn observe(entry : @effect.EffectLedgerEntry, fragment : String?) {
    if fragment is Some(fragment) {
      body = extend_client_effect_evidence(body, fragment)
    }
    if visit is Some(visit) {
      visit(entry, fragment)
    }
  }
  let mut prepared = 0
  for entry in entries {
    match entry.state {
      @effect.Dispatching =>
        match read_response(entry) {
          Ok(Some(metadata)) => {
            let digest = @sha.hex(metadata)
            observe(
              entry,
              Some(client_effect_response_witness_fragment(entry.cid, digest)),
            )
            responses[entry.cid] = (entry, digest)
          }
          Ok(None) => observe(entry, None)
          Err(issue) => return Err(issue)
        }
      @effect.Applied | @effect.Accepted | @effect.Failed => {
        let receipt = match read_receipt(entry) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard @publication.effect_row_outcome_receipt_dispatch_identity(receipt)
          is Some(dispatch_cid) &&
          responses.get(dispatch_cid) is Some((dispatch, _)) &&
          dispatch.logical_item_locator_cid == entry.logical_item_locator_cid &&
          dispatch.attempt_sequence == entry.attempt_sequence else {
          return Err(custody_lost)
        }
        observe(
          entry,
          Some(
            client_effect_receipt_witness_fragment(
              entry.cid,
              @publication.publication_contract_identity(receipt),
            ),
          ),
        )
      }
      @effect.Prepared => prepared += 1
      @effect.Unknown => ()
    }
  }
  let revision = (entries.length() - prepared).to_int64() +
    responses.length().to_int64()
  Ok((body, revision))
}

///|
/// The retained ledger has no started row or uncertain outcome. This only
/// classifies the record; the original claim and physical witness fence writes.
pub fn ClientCheckpointJournalRecord::has_only_unsent_effect_rows(
  self : Self,
) -> Bool {
  self.unknown_effects.is_empty() &&
  self.effect_ledger.all(entry => entry.state is @effect.Prepared)
}

///|
/// Verify the independent witness before any row enters physical dispatch.
/// A Prepared row records the approved intent and leaves the witness at zero.
pub fn[E] confirm_client_unsent_effect_ledger_witness(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  guard checkpoint.effect_ledger.all(entry => entry.state is @effect.Prepared) else {
    return Err(custody_lost)
  }
  let key = client_request_scope_cid(request)
  match read("client_effect_custody", key) {
    Err(issue) => Err(issue)
    Ok(None) if checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
      checkpoint.is_unsent_cancelled_effect() &&
      checkpoint.binding.authorization_context_cid ==
      client_request_authority_scope_cid(request) &&
      checkpoint.artifact.checkpoint.run_definition_cid() ==
      Some(@publication.publication_contract_identity(definition)) => Ok(())
    Ok(Some(row)) if checkpoint.artifact.checkpoint.kind ==
      @checkpoint.EffectSet &&
      row.key == key &&
      row.revision == 0L &&
      client_effect_ledger_base_witness(request, definition, checkpoint) ==
      Some(row.body) => Ok(())
    Ok(_) => Err(custody_lost)
  }
}

///|
/// Closed physical Effect Ledger entry profile shared by installed Hosts.
pub fn client_effect_ledger_wire_limits() -> @checkpoint.WireLimits {
  { max_wire_bytes: 65536, max_nodes: 128, max_depth: 16, }
}
