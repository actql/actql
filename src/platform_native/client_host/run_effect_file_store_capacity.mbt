///|
// One exact approved STORE row carries this reservation across its original
// dispatch. It pays the canonical physical ACK and the current row receipt,
// independently of the prepared/dispatching/Unknown ledger entries.
priv struct NativeFileStoreResponseExtent {
  acknowledgment : @checkpoint.WireLimits
}

///|
fn native_file_store_response_extent(
  path : String,
  max_response_bytes : Int,
) -> NativeFileStoreResponseExtent? {
  guard max_response_bytes > 0 &&
    max_response_bytes <= native_client_effect_storage_profile.response_bytes &&
    @scalar.admit_utf8_length(path, 4096) is Ok(path_bytes) &&
    path_bytes > 0 else {
    return None
  }
  // Four canonical keys. Account for a CID, a safe integer and six bytes
  // per UTF-8 input byte for the worst possible JSON string escaping.
  let fixed = "{\"action\":\"stored\",\"bytes\":9007199254740991,\"path\":\"\",\"request_cid\":\"\"}".length() +
    71
  let acknowledgment_bytes = fixed + 6 * path_bytes
  if acknowledgment_bytes > max_response_bytes {
    return None
  }
  Some({
    acknowledgment: {
      max_wire_bytes: acknowledgment_bytes,
      max_nodes: 9,
      max_depth: 2,
    },
  })
}

///|
fn native_file_store_receipt_construction(
  extent : @checkpoint.WireLimits,
) -> (Int64, Int64, Int64)? {
  let bytes = extent.max_wire_bytes
  let nodes = extent.max_nodes
  let depth = extent.max_depth
  guard @local.installed_effect_contract_response_construction_capacity(
      bytes, nodes, depth,
    )
    is Some(codec) &&
    journal_row_construction_working(bytes, nodes, depth)
    is Some((row_retained, row_peak, row_raw)) &&
    native_effect_ledger_entry_admission_quote(bytes, extent)
    is Some((_, _, admission_raw)) else {
    return None
  }
  let codec_retained = @execution.execution_capacity_retained_bytes(codec)
  let codec_peak = @execution.execution_capacity_execution_bytes(codec)
  let retained = codec_retained + row_retained
  Some(
    (
      retained,
      Int64::max(codec_peak, retained + row_peak),
      Int64::max(row_raw, admission_raw),
    ),
  )
}

///|
fn prepare_native_file_store_dispatch_response(
  extent : NativeFileStoreResponseExtent,
  reserve : ((Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue])?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  // The current canonical row receipt has only fixed-width CID/digest words
  // and bounded decimal fields; the target path belongs only to the ACK.
  let receipt_extent : @checkpoint.WireLimits = {
    max_wire_bytes: 923,
    max_nodes: 29,
    max_depth: 4,
  }
  guard reserve is Some(before) &&
    native_file_store_receipt_construction(extent.acknowledgment)
    is Some((ack_retained, ack_peak, ack_raw)) &&
    native_file_store_receipt_construction(receipt_extent)
    is Some((receipt_retained, receipt_peak, receipt_raw)) &&
    @execution.preparation_representation_cost({
      record_headers: 12L,
      reference_slots: 28L,
      scalar_words: 12L,
      owned_utf16_units: 60L,
      owned_wire_bytes: 31L,
    })
    is Some(controls) &&
    @encode.hash_writer_construction_inventory(21, 2) is Some(hash) &&
    @execution.preparation_representation_cost({
      record_headers: hash.record_headers + 11L,
      reference_slots: hash.reference_slots + 31L,
      scalar_words: hash.scalar_words,
      owned_utf16_units: hash.owned_utf16_units + 131L,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(use_peak) else {
    return Err(CapacityExceeded)
  }
  before(
    ack_retained + receipt_retained + controls,
    Int64::max(use_peak, Int64::max(ack_peak, ack_retained + receipt_peak)) +
    controls,
    Int64::max(ack_raw, receipt_raw),
  )
}
