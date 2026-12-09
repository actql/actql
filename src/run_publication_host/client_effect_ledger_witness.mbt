///|
/// Original physical framing shared with the journal writer. A dispatched
/// ledger still needs its independent response and receipt suffixes.
pub fn client_effect_ledger_base_witness(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
) -> Bytes? {
  guard checkpoint.effect_ledger.length() <= 128 else { return None }
  let body = checkpoint.artifact.checkpoint_cid +
    "\n" +
    @publication.publication_contract_identity(definition) +
    "\n" +
    client_request_scope_cid(request) +
    "\n" +
    checkpoint.effect_ledger
    .map(entry => @effect.effect_ledger_entry_cid(entry))
    .join("\n")
  Some(@utf8.encode(body))
}

///|
/// Rebuild the independent witness from authenticated responses and receipts
/// borrowed on one Store snapshot. The response reader returns the original
/// metadata after checking it against the original payload and dispatch.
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
) -> Result[(Bytes, Int32), E] {
  guard client_effect_ledger_base_witness(request, definition, checkpoint)
    is Some(base) else {
    return Err(custody_lost)
  }
  let mut body = @utf8.decode(base) catch { _ => return Err(custody_lost) }
  let mut responses = 0
  for entry in checkpoint.effect_ledger {
    match @effect.effect_ledger_entry_state_code(entry) {
      1 =>
        match read_response(entry) {
          Ok(Some(metadata)) => {
            body += "\nresponse\n" + entry.cid + "\n" + @sha.hex(metadata)
            responses += 1
          }
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
      2 | 3 | 4 => {
        let receipt = match read_receipt(entry) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard @publication.effect_row_outcome_receipt_dispatch_identity(receipt)
          is Some(dispatch_cid) &&
          checkpoint.effect_ledger
          .iter()
          .find_first(original => {
            original.cid == dispatch_cid &&
            @effect.effect_ledger_entry_state_code(original) == 1 &&
            original.logical_item_locator_cid == entry.logical_item_locator_cid &&
            original.attempt_sequence == entry.attempt_sequence
          })
          is Some(dispatch) else {
          return Err(custody_lost)
        }
        match read_response(dispatch) {
          Ok(Some(_)) => ()
          Ok(None) => return Err(custody_lost)
          Err(issue) => return Err(issue)
        }
        body += "\nreceipt\n" +
          entry.cid +
          "\n" +
          @publication.publication_contract_identity(receipt)
      }
      _ => ()
    }
  }
  Ok((@utf8.encode(body), responses))
}

///|
/// Verify the first checkpoint's independent empty Ledger witness within
/// the same original Store read. The caller admits the checkpoint and funds
/// this bounded comparison. A nonempty Ledger needs full response custody.
pub fn[E] confirm_client_empty_effect_ledger_witness(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  guard checkpoint.effect_ledger.is_empty() else { return Err(custody_lost) }
  let key = client_request_scope_cid(request)
  match read("client_effect_custody", key) {
    Err(issue) => Err(issue)
    Ok(Some(row)) if row.key == key &&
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
