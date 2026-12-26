///|
// The independent physical custody record is bounded in ASCII bytes.
pub const CLIENT_EFFECT_LEDGER_WITNESS_BYTES : Int64 = 117416L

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
fn client_effect_ledger_history_fits(count : Int64, projected : Int64) -> Bool {
  guard count >= 0L &&
    count <= projected &&
    projected <= CLIENT_EFFECT_LEDGER_COMPANION_RECORDS.to_int64() else {
    return false
  }
  // The three base fields have width 71 plus their newlines. Each entry
  // contributes another CID and separator. The two possible suffixes use
  // exactly the same ASCII delimiters and identities as the witness writers.
  let suffix_bytes : Int64 = "\nresponse\n".length().to_int64() +
    71L +
    1L +
    64L +
    "\nreceipt\n".length().to_int64() +
    71L +
    1L +
    71L
  let bytes = 216L +
    projected * 72L -
    (if projected > 0L { 1L } else { 0L }) +
    count * suffix_bytes
  bytes <= CLIENT_EFFECT_LEDGER_WITNESS_BYTES
}

///|
/// Before any physical target read or first dispatch, fund every possible
/// successor for the complete set, including independent member rows.
pub fn client_fresh_effect_ledger_fits(count : Int64) -> Bool {
  count >= 0L &&
  count <= CLIENT_EFFECT_LEDGER_COMPANION_RECORDS.to_int64() &&
  client_effect_ledger_history_fits(
    count,
    count * client_effect_remaining_entries(None),
  )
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
  let mut covered = 0
  for row in rows {
    if count >= CLIENT_EFFECT_LEDGER_COMPANION_RECORDS.to_int64() {
      return Err(EffectDispatchCapacity)
    }
    let mut head = None
    for entry in entries {
      if row.same_item(entry) {
        if entry.canonical_request_cid != row.canonical_request_cid {
          return Err(InvalidEffectDispatch)
        }
        covered += 1
        head = Some(entry.state)
      }
    }
    count += 1L
    growth += client_effect_remaining_entries(head)
  }
  if covered != entries.length() {
    return Err(InvalidEffectDispatch)
  }
  let projected = entries.length().to_int64() + growth
  if !client_effect_ledger_history_fits(count, projected) {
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
/// Original physical framing shared with the journal writer. A dispatched
/// ledger still needs its independent response and receipt suffixes.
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
  guard entries.length() <= CLIENT_EFFECT_LEDGER_COMPANION_RECORDS else {
    return None
  }
  Some(
    owner.witness_header() +
    "\n" +
    @publication.publication_contract_identity(definition) +
    "\n" +
    client_request_scope_cid(request) +
    "\n" +
    entries.map(@effect.effect_ledger_entry_cid).join("\n"),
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
) -> Result[(Bytes, Int64), E] {
  guard client_effect_ledger_base_text(request, definition, checkpoint)
    is Some(base) else {
    return Err(custody_lost)
  }
  client_effect_ledger_original_suffix(
    checkpoint.effect_ledger,
    read_response,
    read_receipt,
    custody_lost,
  ).map(evidence => {
    (
      @utf8.encode(base + evidence.0),
      client_effect_ledger_witness_revision(Some(checkpoint), evidence.1),
    )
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
) -> Result[(String, Int64), E] {
  if entries.is_empty() {
    return Ok(("", 0L))
  }
  let body = StringBuilder()
  fn observe(entry : @effect.EffectLedgerEntry, fragment : String?) {
    if fragment is Some(fragment) {
      body.write_string(fragment)
    }
    if visit is Some(visit) {
      visit(entry, fragment)
    }
  }
  let responses : Map[String, @effect.EffectLedgerEntry] = Map([])
  let mut prepared = 0
  for entry in entries {
    match entry.state {
      @effect.Dispatching =>
        match read_response(entry) {
          Ok(Some(metadata)) => {
            observe(
              entry,
              Some(
                client_effect_response_witness_fragment(
                  entry.cid,
                  @sha.hex(metadata),
                ),
              ),
            )
            responses[entry.cid] = entry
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
          responses.get(dispatch_cid) is Some(dispatch) &&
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
  let revision = entries.length() - prepared + responses.length()
  Ok((body.to_string(), revision.to_int64()))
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
