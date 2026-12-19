///|
// The selected Store Root supplies its own I/O representation. The closed
// records, parser and registration inventory are common to both backends.
#warnings("-unused_value")
fn captured_content_custody_inventory(
  max_record_bytes : Int32,
  active_writers : Int32,
  physical : @filesystem.LocalFileCustodyIoLayout,
  canonical_record_bytes~ : Int32? = None,
) -> @execution.PreparationRepresentationUnits? {
  if max_record_bytes <= 0 || active_writers < 0 {
    return None
  }
  let record = canonical_record_bytes.unwrap_or(max_record_bytes)
  if record <= 0 || record > max_record_bytes {
    return None
  }
  guard @encode.text_writer_construction_inventory(record, 64, 2) is Some(text) &&
    @decode.preserving_json_admission_construction_inventory(record, 8, 2)
    is Some(parsed) &&
    @shape.map_construction_extent(1L, active_writers.to_int64() + 1L)
    is Some(registration) else {
    return None
  }
  @execution.compose_preparation_representation([
    {
      record_headers: physical.record_headers,
      reference_slots: physical.reference_slots,
      scalar_words: physical.scalar_words,
      owned_utf16_units: physical.owned_utf16_units,
      owned_wire_bytes: physical.owned_wire_bytes,
    },
    {
      record_headers: parsed.record_headers,
      reference_slots: parsed.reference_slots,
      scalar_words: parsed.scalar_words,
      owned_utf16_units: parsed.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    {
      // SAME Store registration, with actual existing entry multiplicity. The
      // common Map owner includes old/new bucket backing; no private Map tariff.
      record_headers: registration.record_headers,
      reference_slots: registration.reference_slots,
      scalar_words: registration.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    {
      record_headers: 4L * text.record_headers,
      reference_slots: 4L * text.reference_slots,
      scalar_words: 4L * text.scalar_words,
      owned_utf16_units: 4L * text.owned_utf16_units,
      // Malformed/raw database bodies can still reach the configured bound.
      // Only canonical output and prechecked parser geometry use `record`.
      owned_wire_bytes: 5L * max_record_bytes.to_int64(),
    },
    {
      // Custody H1/R15/W8 plus closed purpose H1/R1/W1; five Some slots H5/R5/W5; failures + their Some
      // H4/R6/W4; generation H1/W3; chunk H1/R1/W1; four fields-array growth
      // peaks H8/R48; five retained/returned record Bytes H5; four names plus
      // suffix/replacement builder H7/R2/W2. Four record field sequences keep
      // at most three 20-character decimal originals apiece (240 UTF16).
      // Two SHA states/digest/hex construction peaks H18/R10/W186/B192/T526
      // cover persist's one-shot hash and confirm's SAME incremental hasher.
      // Fixed nested Store/FS calls, closure/Result/refusal/return controls
      // H32/R40/W32 also cover the original routing-return pending carrier.
      record_headers: 2L + 5L + 4L + 1L + 1L + 8L + 5L + 7L + 18L + 32L,
      reference_slots: 16L + 5L + 6L + 1L + 48L + 2L + 10L + 40L,
      scalar_words: 9L + 5L + 4L + 3L + 1L + 2L + 186L + 32L,
      // The original holding CID is71 characters; all private names are ASCII
      // <=128. No original candidate wire or Source content buffer is copied.
      owned_utf16_units: 4L * 128L +
      240L +
      526L +
      8L * physical.diagnostic_bytes.to_int64(),
      owned_wire_bytes: 192L,
    },
  ])
}
