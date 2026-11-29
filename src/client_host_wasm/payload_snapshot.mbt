///|
/// Finish the original reader preparation on the exact sealed metadata loan.
/// Reobserve the original physical record and its current configuration.
pub fn finish_result_reader_evidence(
  nonce : Int64,
  handle : Int,
  input : Int,
  current_configuration : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.payload_records.get(handle) is Some(record) &&
    value.copies.get(input) is Some((_, physical_ticket)) &&
    physical_ticket > 0 &&
    record.reader_evidence_input == input &&
    record.reader_evidence_ticket == physical_ticket &&
    record.reader_evidence_configuration == current_configuration else {
    return -2
  }
  let prepared_reader = record.reader_evidence_serial
  record.reader_evidence_input = 0
  record.reader_evidence_ticket = 0
  record.reader_evidence_configuration = 0
  record.reader_evidence_serial = 0L
  let code = validate_original_payload_record_snapshot(
    nonce,
    handle,
    input,
    current_configuration,
    same_reader_census=false,
    prepared_reader~,
  )
  if code != 0 {
    return code
  }
  if record.source is SavedResult(parent, saved) &&
    parent.kind == INCREMENTAL_SAVED_RESULT_KIND {
    guard !record.closing &&
      !parent.output_closed &&
      parent.configuration == current_configuration &&
      saved_result_export_parent(value, record.request) is Some((actual, original)) &&
      physical_equal(actual, parent) &&
      physical_equal(original, saved) else {
      return -32
    }
    if saved.reader_payload is Some(original) && original != handle {
      return -32
    }
    // This handle selects the payload of this original read. The delivery
    // owner must still observe the current Sealed rows before issuing a write.
    saved.reader_payload = Some(handle)
  }
  0
}

///|
fn validate_original_payload_record_snapshot(
  nonce : Int64,
  handle : Int,
  input : Int,
  current_configuration : Int,
  same_reader_census~ : Bool,
  prepared_reader? : Int64 = 0L,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.payload_records.get(handle) is Some(record) &&
    record.confirmed &&
    record.record is Some(original) &&
    value.copies.get(input) is Some((slot, _)) else {
    return -2
  }
  if value.closing || value.runtime_closing || record.closing {
    return -5
  }
  if record.source is SavedResult(parent, saved) {
    // The paired entry checked both physical payload rows and their exact
    // binding before reaching the sealed metadata. Only the uninterrupted
    // original reader can carry those facts through this same invocation.
    let binding_current = if same_reader_census || prepared_reader > 0L {
      guard !record.pending &&
        saved_result_export_parent(value, record.request)
        is Some((actual, retained)) &&
        physical_equal(parent, actual) &&
        physical_equal(saved, retained) &&
        parent.configuration == current_configuration &&
        value.run_configurations.get(current_configuration) is Some(current) &&
        current.host_current is Some(current_handle) &&
        value.host_currents.get(current_handle) is Some(original_reader) else {
        return -32
      }
      // A prepared input is valid only for the same fenced physical
      // Read. Refresh authorization at handoff without reloading the rows
      // already proved before the bounded transfer.
      if prepared_reader > 0L {
        match
          saved_result_read_current(value, parent, current, saved.result_name) {
          Err(code) => return code
          Ok(_) => ()
        }
      }
      let expected = if prepared_reader > 0L { prepared_reader } else { 1L }
      match physical_journal_saved_reader(original_reader.physical) {
        0L if prepared_reader == 0L => false
        actual if actual == expected && !record.closing && !parent.output_closed =>
          true
        _ => return -32
      }
    } else {
      false
    }
    if !binding_current &&
      !saved_payload_record_current(value, record, current_configuration) {
      return -32
    }
  } else {
    match observed_live_payload_current(value, record, current_configuration) {
      Ok(_) => ()
      Err(code) => return code
    }
  }
  validate_sealed_payload_snapshot_input(value, original, slot)
}

///|
fn validate_sealed_payload_snapshot_input(
  value : Instance,
  original : @payload.PublicationPayloadRecord,
  slot : @buffers.BufferSlot,
) -> Int {
  guard input_cursor(value, slot) is Some(cursor) &&
    @decode.closed_object(cursor, [
      "store_authority_cid", "material_generation_cid", "device", "inode", "size",
      "physical_digest",
    ])
    is Ok(object) &&
    required_text(object, "store_authority_cid") is Some(store) &&
    required_text(object, "material_generation_cid") is Some(material) &&
    required_text(object, "device") is Some(device_wire) &&
    required_text(object, "inode") is Some(inode_wire) &&
    required_text(object, "size") is Some(size_wire) &&
    required_text(object, "physical_digest") is Some(digest) &&
    payload_physical_uint64(device_wire) is Some(device) &&
    payload_physical_uint64(inode_wire) is Some(inode) &&
    payload_physical_size(size_wire) is Some(size) else {
    return -31
  }
  let request = @payload.publication_payload_record_request(original)
  if store != @payload.publication_payload_request_store_authority(request) ||
    material != @payload.publication_payload_material_identity(request) {
    return -32
  }
  match
    @payload.validate_publication_payload_sealed_generation(
      original,
      { device, inode, size, },
      digest,
    ) {
    Ok(_) => 0
    Err(_) => -32
  }
}
