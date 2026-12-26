///|
// The nested resume writer overlaps the Checkpoint body. The private
// ledger frame is three 71-byte CIDs, three spaces and a decimal count.
fn prepare_native_effect_checkpoint_companion_body(
  record : NativeClientCheckpointRecord,
  reserve : ((Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue])?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard reserve is Some(before) else { return Ok(()) }
  let mut units = record.artifact.wire.length().to_int64() +
    record.state.wire.length().to_int64() +
    record.updated_at.length().to_int64() +
    record.binding.authorization_context_cid.length().to_int64() +
    record.binding.environment_binding_cid.length().to_int64() +
    record.resolution_cid.map(value => value.length().to_int64()).unwrap_or(0L) +
    record.resume_intent_id
    .map(value => value.length().to_int64())
    .unwrap_or(0L) +
    record.verified_wire.map(value => value.length().to_int64()).unwrap_or(0L)
  for name in record.declared_results {
    units += name.length().to_int64()
  }
  for effect in record.unknown_effects {
    units += effect.length().to_int64()
  }
  let intent_bytes = if record.resume_intent is Some(_) { 4096L } else { 0L }
  // Field names, fixed values, delimiters, cardinality-bounded arrays and
  // immutable SHA-256 CIDs use ASCII. Other text can take six bytes per unit.
  let slots = record.declared_results.length() +
    record.unknown_effects.length() +
    1
  let bytes = Int64::min(
    262144L,
    640L +
    3L * slots.to_int64() +
    3L * 72L +
    record.effect_ledger.length().to_string().length().to_int64() +
    6L * (units + intent_bytes),
  ).to_int()
  guard native_metadata_string_writer_working(
      bytes,
      bytes.to_int64(),
      slots + 20,
      4,
    )
    is Some((retained, peak, raw)) else {
    return Err(CapacityExceeded)
  }
  if intent_bytes == 0L {
    return before(retained, peak, raw)
  }
  guard native_metadata_string_writer_working(4096, intent_bytes, 16, 2)
    is Some((_, resume_peak, resume_raw)) else {
    return Err(CapacityExceeded)
  }
  before(retained, peak + resume_peak, Int64::max(raw, resume_raw))
}

///|
// The compact row and empty history containers are live while each
// entry is separately funded. The remaining Checkpoint validators run
// with their original limits and original semantic/physical bindings.
fn prepare_native_effect_checkpoint_companion_read(
  wire : String,
  reserve : ((Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue])?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard reserve is Some(before) else { return Ok(()) }
  guard @scalar.admit_utf8_length(wire, @host.CLIENT_RUN_JOURNAL_BODY_BYTES)
    is Ok(bytes) else {
    return Err(CapacityExceeded)
  }
  // Admit the companion with the same bounds even if its bytes later fail
  // CID or row validation.
  let nodes = @host.CLIENT_EFFECT_LEDGER_COMPANION_NODES
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, nodes, 4,
    )
    is Some(parser) &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
    )
    is Some(tree) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=8L, references=4L, words=14L),
        ReferenceArrays(1L, arrays=1L, items=0L),
        Maps(1L, maps=1L, entries=0L),
      ],
      [],
      base={
        record_headers: tree.record_headers,
        reference_slots: tree.reference_slots,
        scalar_words: tree.scalar_words,
        owned_utf16_units: tree.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
    )
    is Some(controls) &&
    @execution.preparation_representation_cost(controls) is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: parser.record_headers,
      reference_slots: parser.reference_slots,
      scalar_words: parser.scalar_words,
      owned_utf16_units: parser.owned_utf16_units,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(scratch) else {
    return Err(CapacityExceeded)
  }
  let mut capacity = 1L
  while capacity < bytes.to_int64() {
    capacity *= 2L
  }
  guard @resources.managed_text_reference_placement(
      capacity,
      reference_slots=18L + 11L * nodes.to_int64(),
    )
    is Some(raw) else {
    return Err(CapacityExceeded)
  }
  before(retained, retained + scratch, raw)
}
