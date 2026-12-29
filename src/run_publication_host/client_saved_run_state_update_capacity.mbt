///|
// Back the candidate that will outlive the journal callbacks. The Read still
// owns its physical copies and point-read fences. These bounds are the existing
// legacy limits of the submitted row, RunState original and admission codecs.
pub fn client_saved_run_state_update_construction_capacity() -> (Int64, Int64)? {
  client_run_state_update_capacity(65536, 8192)
}

///|
// The two saved-status inputs are already available as text. Quote their
// construction without changing what the RunState codec admits. A JSON
// escape uses at most six bytes per UTF-16 unit. The only added state fields
// are the numeric revision and the fixed RunControl object (at most 128 B).
// Existing value nodes each consume an input unit. Escapes increase the
// output byte count, not the number of nodes.
fn client_saved_status_update_construction_capacity(
  snapshot : ClientSavedSubmissionSnapshot,
  state_wire : String,
) -> (Int64, Int64)? {
  let units = Int32::max(
    state_wire.length(),
    snapshot.record.run_state_original.map(wire => wire.length()).unwrap_or(0),
  )
  let bytes = Int64::min(65536L, 6L * units.to_int64() + 128L).to_int()
  let nodes = Int64::min(8192L, units.to_int64() + 16L).to_int()
  client_run_state_update_capacity(bytes, nodes)
}

///|
fn client_run_state_update_capacity(
  state_bytes : Int32,
  state_nodes : Int32,
  submitted_bytes~ : Int32 = CLIENT_SUBMITTED_JOURNAL_BODY_BYTES,
) -> (Int64, Int64)? {
  let extent = submitted_bytes.to_int64()
  let snapshot = client_submitted_journal_retained_inventory(
    submitted_bytes,
    3L * extent + 4096L,
  )
  guard @publication.run_state_observation_construction_inventory(
      state_bytes, state_nodes, 64,
    )
    is Some((state, codec)) &&
    @encode.text_writer_construction_inventory(131072, 8, 1)
    is Some(original_writer) &&
    @encode.text_writer_construction_inventory(submitted_bytes, 16, 2)
    is Some(row_writer) &&
    @encode.text_writer_construction_inventory(8192, 8, 2)
    is Some(admission_writer) &&
    @encode.text_writer_construction_inventory(4096, 32, 2)
    is Some(request_writer) else {
    return None
  }
  guard client_saved_run_state_update_retention(extent, extent, 4096L, 65536L)
    is Some(retained) else {
    return None
  }
  let working = @execution.preparation_representation_cost({
    // The saved snapshot, the live state/projection and original state
    // validation can coexist with the candidate. Quote the nested writers
    // and their returned text until the update constructor returns.
    record_headers: snapshot.record_headers +
    state.record_headers +
    codec.record_headers +
    original_writer.record_headers +
    row_writer.record_headers +
    admission_writer.record_headers +
    request_writer.record_headers +
    32L,
    reference_slots: snapshot.reference_slots +
    state.reference_slots +
    codec.reference_slots +
    original_writer.reference_slots +
    row_writer.reference_slots +
    admission_writer.reference_slots +
    request_writer.reference_slots +
    64L,
    scalar_words: snapshot.scalar_words +
    state.scalar_words +
    codec.scalar_words +
    original_writer.scalar_words +
    row_writer.scalar_words +
    admission_writer.scalar_words +
    request_writer.scalar_words +
    32L,
    owned_utf16_units: snapshot.owned_utf16_units +
    state.owned_utf16_units +
    codec.owned_utf16_units +
    original_writer.owned_utf16_units +
    row_writer.owned_utf16_units +
    admission_writer.owned_utf16_units +
    request_writer.owned_utf16_units,
    // Temporary UTF-8 for the wrapped State limit check. The actual immutable
    // submitted Row and its predecessor are in the retained charge below.
    owned_wire_bytes: state.owned_wire_bytes + codec.owned_wire_bytes + 131072L,
  })
  working.bind(amount => {
    @execution.checked_preparation_add_product(amount, retained, 1L).map(execution => {
      (retained, execution)
    })
  })
}

///|
pub fn client_saved_run_state_update_retention(
  prior_bytes : Int64,
  new_bytes : Int64,
  key_units : Int64,
  state_units : Int64,
) -> Int64? {
  @execution.preparation_representation_cost({
    // Update, its optional reference and the two byte/text pairs, with the
    // projection's original control and success carriers, plus the optional
    // original Read reference and serial. The mark, request and Definition CID
    // are borrowed from their existing owners.
    record_headers: 10L,
    reference_slots: 15L,
    scalar_words: 13L,
    owned_utf16_units: key_units + state_units,
    owned_wire_bytes: prior_bytes + new_bytes,
  })
}

///|
// The caller already reserved the ordinary state and row construction. Use
// the same accounting for growth, against the observed original and the
// writer's next extent. The Write still authenticates the exact predecessor.
fn fund_saved_run_state_row(
  original : ClientSavedSubmissionSnapshot,
  fund : (Int64, Int64) -> Bool,
) -> (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue] {
  let prior = original.submission.body.length()
  let grant = Ref(CLIENT_SUBMITTED_JOURNAL_BODY_BYTES)
  (bytes, _, _) => {
    let required = Int32::max(prior, bytes)
    if required <= grant.val {
      return Ok(())
    }
    guard client_run_state_update_capacity(
        65536,
        8192,
        submitted_bytes=required,
      )
      is Some((retained, working)) &&
      fund(retained, working) else {
      return Err(CapacityExceeded)
    }
    grant.val = required
    Ok(())
  }
}
