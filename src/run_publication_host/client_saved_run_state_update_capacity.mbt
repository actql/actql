///|
// Back the candidate that will outlive the journal callbacks. The Read still
// owns its physical copies and point-read fences. These bounds are the existing
// legacy limits of the submitted row, RunState original and admission codecs.
pub fn client_saved_run_state_update_construction_capacity(
  row_bytes? : Int = CLIENT_SUBMITTED_JOURNAL_LEGACY_BODY_BYTES,
) -> (Int64, Int64)? {
  guard row_bytes >= CLIENT_SUBMITTED_JOURNAL_LEGACY_BODY_BYTES &&
    row_bytes <= CLIENT_SUBMITTED_JOURNAL_BODY_BYTES else {
    return None
  }
  let snapshot = client_submitted_journal_retained_inventory(
    row_bytes,
    3L * row_bytes.to_int64() + 4096L,
  )
  guard @publication.run_state_observation_construction_inventory(
      65536, 8192, 64,
    )
    is Some((state, codec)) &&
    @encode.text_writer_construction_inventory(
      CLIENT_RUN_STATE_ORIGINAL_BYTES,
      8,
      1,
    )
    is Some(original_writer) &&
    @encode.text_writer_construction_inventory(row_bytes, 16, 2)
    is Some(row_writer) &&
    @encode.text_writer_construction_inventory(8192, 8, 2)
    is Some(admission_writer) &&
    @encode.text_writer_construction_inventory(4096, 32, 2)
    is Some(request_writer) else {
    return None
  }
  guard client_saved_run_state_update_retention(
      row_bytes.to_int64(),
      row_bytes.to_int64(),
      4096L,
      65536L,
    )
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
    owned_wire_bytes: state.owned_wire_bytes +
    codec.owned_wire_bytes +
    CLIENT_RUN_STATE_ORIGINAL_BYTES.to_int64(),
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
/// The successor extent a saved status update reserves: the prior row, which
/// keeps its admitted intent, plus the new state original built from this
/// manifest and state wire, each escaped once into the original and once into
/// the row. Rows within the former 256 KiB profile keep it. A larger actual
/// emission refuses at the writer limit; it is never written unfunded.
pub fn client_saved_run_state_update_row_bytes(
  prior_bytes : Int,
  manifest : @publication.PublicationContract?,
  state_wire : String,
) -> Int {
  let manifest_units = manifest
    .map(value => @publication.publication_contract_json(value).length())
    .unwrap_or(0)
  let original = Int64::min(
    CLIENT_RUN_STATE_ORIGINAL_BYTES.to_int64(),
    2L * (manifest_units.to_int64() + state_wire.length().to_int64()) + 4096L,
  )
  let needed = prior_bytes.to_int64() + 2L * original + 4096L
  if needed <= CLIENT_SUBMITTED_JOURNAL_LEGACY_BODY_BYTES.to_int64() {
    CLIENT_SUBMITTED_JOURNAL_LEGACY_BODY_BYTES
  } else {
    Int64::min(CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(), needed).to_int()
  }
}
