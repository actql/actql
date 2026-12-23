///|
// The shared writer owns its logical construction inventory. Native separately
// quotes the actual pinned builder's variable contiguous requests: capacity starts
// at one and doubles; UTF16 array/String/Bytes headers come from the real C ABI.
// No logical R/E deficit, policy ceiling or free-memory number becomes raw size.
fn journal_row_construction_working(
  output_bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64, Int64)? {
  guard @encode.text_writer_construction_inventory(output_bytes, nodes, depth)
    is Some(inventory) &&
    @execution.preparation_representation_cost({
      // The observed row emitter retains one existing StringEmitCursor.
      record_headers: inventory.record_headers + 1L,
      reference_slots: inventory.reference_slots + 3L,
      scalar_words: inventory.scalar_words + 2L,
      owned_utf16_units: inventory.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(execution) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: output_bytes.to_int64(),
    })
    is Some(retained) else {
    return None
  }
  let bound = output_bytes.to_int64()
  let mut capacity = 1L
  while capacity < bound {
    let next = capacity * 2L
    capacity = if next > 2147483647L { bound } else { next }
  }
  // The UTF16 builder's capacity covers the finished String and byte array.
  // Fixed writer controls stay in the original Read's finite basis.
  guard @resources.managed_text_reference_placement(capacity) is Some(raw) else {
    return None
  }
  // Only the returned Bytes escapes this constructor into the journal plan.
  // Writer/buffers/finish String remain simultaneous execution scratch; their
  // inventory must not also be charged as retained output.
  Some((retained, execution, raw))
}

///|
fn NativeLocalJournalReadQueries::prepare_row_construction(
  self : NativeLocalJournalReadQueries,
  output_bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, @host.ClientJournalEncodingIssue] {
  if self.failure is Some(_) ||
    self.original.interrupted ||
    !(self.original.active_phase is Some(@arena.HostRead)) {
    return Err(CapacityExceeded)
  }
  guard journal_row_construction_working(output_bytes, nodes, depth)
    is Some((retained, execution, raw)) else {
    return Err(CapacityExceeded)
  }
  guard @execution.checked_preparation_add_product(
      self.original.metadata_retained(),
      retained,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      self.original.metadata_retained(),
      execution,
      1L,
    )
    is Some(execution) else {
    return Err(CapacityExceeded)
  }
  match
    self.original.host.prepare_domain_original_read_construction(
      self.original.read,
      retained,
      execution,
      raw,
    ) {
    Err(issue) => {
      // Keep the actual original cause for the existing transaction/cleanup
      // caller. The codec's refusal never fabricates a new grant or ACK.
      self.failure = Some(OriginalResources(@arena.Read(issue)))
      Err(CapacityExceeded)
    }
    Ok(_) => Ok(())
  }
}
