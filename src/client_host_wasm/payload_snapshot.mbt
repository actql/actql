///|
const READER_EVIDENCE_BYTES : Int32 = 237

///|
/// Bind the exact validated physical observation to this original payload.
fn bind_result_reader_evidence(
  value : Instance,
  record : StoredPayloadRecord,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  if record.source is SavedResult(parent, saved) &&
    parent.kind == INCREMENTAL_SAVED_RESULT_KIND {
    guard !record.closing &&
      !parent.output_closed &&
      parent.configuration == current_configuration &&
      saved_result_export_parent(value, record.request)
      is Some((actual, original)) &&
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
  handle : Int32,
  input : Int32,
  current_configuration : Int32,
  same_reader_census~ : Bool,
  prepared_reader~ : Int64 = 0L,
) -> Int32 {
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
          saved_result_read_current(
            value,
            parent,
            current,
            saved.request.result_name,
          ) {
          Err(code) => return code
          Ok(_) => ()
        }
      }
      let expected = if prepared_reader > 0L { prepared_reader } else { 1L }
      let actual = if prepared_reader > 0L {
        saved_payload_evidence_reader(original_reader)
      } else {
        physical_journal_saved_reader(original_reader.physical)
      }
      match actual {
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
) -> Int32 {
  guard @buffers.buffer_wire(value.pool, slot) is Some(wire) &&
    wire.length() == READER_EVIDENCE_BYTES else {
    return -31
  }
  let device = reader_evidence_word(wire, 0)
  let inode = reader_evidence_word(wire, 8)
  let size = reader_evidence_word(wire, 16).reinterpret_as_int64()
  if size < 0L {
    return -31
  }
  let store = @utf8.decode(wire[24:95]) catch { _ => return -31 }
  let material = @utf8.decode(wire[95:166]) catch { _ => return -31 }
  let digest = @utf8.decode(wire[166:237]) catch { _ => return -31 }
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

///|
fn reader_evidence_word(wire : Bytes, offset : Int32) -> UInt64 {
  @host.client_journal_physical_join_word64({
    low: bundle_get_u32(wire, offset).reinterpret_as_uint(),
    high: bundle_get_u32(wire, offset + 4).reinterpret_as_uint(),
  })
}
