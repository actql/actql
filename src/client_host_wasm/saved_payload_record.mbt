///|
fn saved_payload_record_original(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
  awaiting_descriptor? : Bool = false,
) -> Result[
  (StoredSubmissionProjection, StoredSavedResultRead, StoredRunConfiguration),
  Int,
] {
  guard record.source is SavedResult(parent, saved) &&
    saved_result_export_parent(value, record.request, awaiting_descriptor~)
    is Some((actual, original)) &&
    physical_equal(parent, actual) &&
    physical_equal(saved, original) &&
    parent.configuration == configuration &&
    value.run_configurations.get(configuration) is Some(current) else {
    return Err(-2)
  }
  if value.closing || value.runtime_closing || record.closing {
    return Err(-5)
  }
  Ok((parent, saved, current))
}

///|
fn saved_payload_record_context(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
  source_current? : (() -> Result[Unit, Int])? = None,
) -> Result[(StoredSavedResultRead, StoredRunConfiguration), Int] {
  let (parent, saved, current) = match
    saved_payload_record_original(value, record, configuration) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  let current_source = match source_current {
    Some(check) => check()
    None =>
      validate_saved_delivery_source(value, parent, current, saved).map(_ => ())
  }
  match current_source {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  if record.closing || parent.output_closed {
    return Err(-5)
  }
  Ok((saved, current))
}

///|
fn observe_saved_payload_record(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
  read_sealed? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
  source_current? : (() -> Result[Unit, Int])? = None,
) -> Result[@publication.PublicationContract?, Int] {
  let (saved, current) = match
    saved_payload_record_context(value, record, configuration, source_current~) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  guard record.source is SavedResult(parent, _) &&
    saved.source is Some(source) &&
    saved.owner is Some(owner) &&
    saved.view is Some(view) else {
    return Err(-32)
  }
  let mut binding = None
  if record.record is Some(original) {
    guard record.saved_row is Some((revision, body)) else { return Err(-32) }
    let key = @payload.publication_payload_material_identity(
      @payload.publication_payload_record_request(original),
    )
    let read = read_sealed.unwrap_or((table, key) => {
      guard current.host_current is Some(handle) &&
        value.host_currents.get(handle) is Some(scope) else {
        return Err(-32)
      }
      physical_journal_row(
        scope.publication_ticket,
        () => {
          saved_result_read_current(value, parent, current, saved.result_name)
        },
        1,
        table,
        key,
      )
    })
    match read(@payload.PUBLICATION_PAYLOAD_NAMESPACE, key) {
      Ok(Some(row)) if row.key == key &&
        row.revision == revision &&
        row.body == body => ()
      Err(code) => return Err(code)
      _ => return Err(-41)
    }
    guard record.saved_allocation
      is Some((allocation_revision, allocation_body, _)) else {
      return Err(-32)
    }
    match read("publication_payload_allocation", key) {
      Ok(Some(row)) if row.key == key &&
        row.revision == allocation_revision &&
        row.body == allocation_body => ()
      Err(code) => return Err(code)
      _ => return Err(-41)
    }
    // Consume this invocation's original validator result once, after the
    // physical row fences. It is not cached across calls or Store snapshots.
    binding = Some(
      match
        @local_run.validate_local_sdk_saved_payload_record(
          source,
          current.account,
          owner,
          view,
          saved.result_name,
          original,
        ) {
        Err(_) => return Err(-32)
        Ok(value) => value
      },
    )
  }
  if record.closing {
    Err(-5)
  } else {
    Ok(binding)
  }
}

///|
fn saved_payload_record_current(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
) -> Bool {
  if record.pending {
    return false
  }
  record.pending = true
  let result = observe_saved_payload_record(value, record, configuration)
  record.pending = false
  result is Ok(_) && !record.closing
}

///|
const SAVED_PAYLOAD_ROW_BYTES : Int = 65536

///|
/// Read the original record and allocation together. Common still admits the
/// record before it uses the allocation, and the order of refusals follows
/// those two owners.
fn[T] with_saved_payload_descriptor_rows(
  value : Instance,
  record : StoredPayloadRecord,
  parent : StoredSubmissionProjection,
  saved : StoredSavedResultRead,
  current : StoredRunConfiguration,
  key : String,
  consume : (
    (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
    () -> Result[Unit, Int],
  ) -> Result[T, Int],
) -> Result[T, Int] {
  guard current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(reader) else {
    return Err(-32)
  }
  let (targets, request_bytes, response_bytes) = match
    sdk_body_bundle_geometry([
      (@payload.PUBLICATION_PAYLOAD_NAMESPACE, key, SAVED_PAYLOAD_ROW_BYTES),
      ("publication_payload_allocation", key, SAVED_PAYLOAD_ROW_BYTES),
    ]) {
    Err(code) => return Err(code)
    Ok(geometry) => geometry
  }
  let working = (2 * response_bytes + request_bytes + 4096).to_int64()
  fn read_rows() -> Result[T, Int] {
    guard record.saved_transport_capacity is None else { return Err(-4) }
    let reserve = match @resources.reserve_capacity(value.root, 0L, working) {
      Ok(capacity) => capacity
      Err(_) => return Err(-4)
    }
    record.saved_transport_capacity = Some(reserve)
    let phase_current = saved_journal_phase_current(
      value, parent, current, handle, reader,
    )
    let result = read_sdk_delivery_body_bundle(
      reader.publication_ticket,
      { targets, exact: [], max_response_bytes: response_bytes.to_int64(), },
      request_bytes,
      _ => -41,
    ).bind(rows => {
      match phase_current() {
        Err(code) => return Err(code)
        Ok(_) => ()
      }
      let mut ordinal = 0
      consume(
        (table, wanted) => {
          guard ordinal < targets.length() &&
            table == targets[ordinal].key.namespace_name &&
            wanted == key else {
            return Err(-41)
          }
          guard ordinal < rows.length() else { return Err(-41) }
          let row = rows[ordinal]
          ordinal += 1
          row
        },
        phase_current,
      )
    })
    match @resources.settle_capacity(value.root, reserve) {
      Ok(_) => record.saved_transport_capacity = None
      Err(_) => if result is Ok(_) { return Err(-4) }
    }
    result
  }
  let admitted = match
    observe_saved_result_source_points(value, parent, current, saved, true) {
    Err(code) => return Err(code)
    Ok(value) => value
  }
  if !admitted {
    return Err(-41)
  }
  read_rows()
}

///|
fn load_saved_payload_record(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
) -> Result[Unit, Int] {
  let (parent, saved, current) = match
    saved_payload_record_original(
      value,
      record,
      configuration,
      awaiting_descriptor=true,
    ) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  guard saved.owner is Some(owner) && saved.view is Some(view) else {
    return Err(-32)
  }
  fn finish_metadata(check : () -> Result[Unit, Int]) -> Result[Unit, Int] {
    if saved.metadata is AwaitingCurrent {
      saved.metadata = Refused
      finish_saved_result_read(value, parent, current, check)
    } else {
      check()
    }
  }
  let material = match
    owner.observed_result_read_materials(view, saved.result_name, 8) {
    Ok(value) => value
    Err(_) =>
      return observe_saved_result_source_points(
          value, parent, current, saved, false,
        )
        .bind(_ => {
          finish_metadata(() => {
            saved_result_read_current(value, parent, current, saved.result_name)
          })
        })
        .bind(_ => Err(-32))
  }
  let key = material.read.material_generation_cid
  fn consume(
    read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
    current_check : () -> Result[Unit, Int],
  ) -> Result[Unit, Int] {
    if record.closing || parent.output_closed {
      return Err(-5)
    }
    // Run/index current precedes both installation of the retained read
    // source and interpretation of the already-selected physical rows.
    match finish_metadata(current_check) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
    guard saved.source is Some(source) else { return Err(-32) }
    let row = match read(@payload.PUBLICATION_PAYLOAD_NAMESPACE, key) {
      Ok(Some(row)) if row.key == key &&
        row.revision >= 0L &&
        row.body.length() <= SAVED_PAYLOAD_ROW_BYTES => row
      Err(code) => return Err(code)
      _ => return Err(-41)
    }
    record.saved_row = Some((row.revision, row.body))
    let (original, _) = match
      @local_run.restore_local_sdk_saved_payload_record(
        source,
        current.account,
        owner,
        view,
        saved.result_name,
        row.body,
      ) {
      Ok(value) => value
      Err(_) => return Err(-32)
    }
    if row.revision !=
      @payload.publication_payload_record_revision(original).to_int64() {
      return Err(-41)
    }
    record.record = Some(original)
    let allocation_row = match read("publication_payload_allocation", key) {
      Ok(Some(row)) if row.key == key &&
        row.revision >= 0L &&
        row.body.length() <= SAVED_PAYLOAD_ROW_BYTES => row
      Err(code) => return Err(code)
      _ => return Err(-41)
    }
    let allocation = match
      @payload.admit_publication_payload_allocation(
        @payload.publication_payload_record_request(original),
        allocation_row.body,
      ) {
      Ok(value) => value
      Err(_) => return Err(-32)
    }
    // The allocation owns its directory. The Sealed record owns the file.
    // Neither of these durable rows replaces the subsequent FD observation.
    if @payload.publication_payload_allocation_ownership(allocation) is None {
      return Err(-32)
    }
    if record.closing || parent.output_closed {
      return Err(-5)
    }
    record.saved_allocation = Some(
      (allocation_row.revision, allocation_row.body, allocation),
    )
    record.confirmed = true
    if current.host_current is Some(handle) &&
      value.host_currents.get(handle) is Some(scope) &&
      retain_saved_source_point(
        scope.publication_read,
        @payload.PUBLICATION_PAYLOAD_NAMESPACE,
        row,
      )
      is Some(payload_point) &&
      retain_saved_source_point(
        scope.publication_read,
        "publication_payload_allocation",
        allocation_row,
      )
      is Some(allocation_point) {
      record.saved_points = Some((payload_point, allocation_point))
    }
    Ok(())
  }
  with_saved_payload_descriptor_rows(
    value, record, parent, saved, current, key, consume,
  )
}

///|
const SAVED_PAYLOAD_NAMES_BYTES : Int = 1024

///|
const SAVED_PAYLOAD_DESCRIPTOR_HEADER_BYTES : Int = 72

///|
fn saved_payload_descriptor_word(
  wire : FixedArray[Byte],
  offset : Int,
  word : UInt64,
) -> Unit {
  for index in 0..<8 {
    wire[offset + index] = (word >> (8 * index)).to_byte()
  }
}

///|
fn produce_saved_payload_record(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
) -> Int {
  if record.pending || record.closing {
    return -5
  }
  record.pending = true
  record.restore_invoked = true
  let result = load_saved_payload_record(value, record, configuration)
  record.pending = false
  match result {
    Err(code) => return code
    Ok(_) => ()
  }
  guard record.source is SavedResult(_, saved) &&
    saved.metadata is Available &&
    record.saved_row is Some((generation, raw)) &&
    record.record is Some(selected) &&
    record.saved_allocation is Some((_, _, allocation)) &&
    @payload.publication_payload_allocation_ownership(allocation)
    is Some(directory) &&
    @payload.publication_payload_record_ownership(selected) is Some(file) else {
    return -32
  }
  // The durable decoder and restore already checked these exact bytes.
  let extent = @payload.publication_payload_record_actual_bytes(selected)
  if raw.is_empty() ||
    raw.length() > @payload.publication_payload_record_transport_bytes ||
    extent < 0L {
    return -4
  }
  let request = @payload.publication_payload_record_request(selected)
  let fields = [
    @payload.publication_payload_object_name(request),
    @payload.publication_payload_record_digest(selected),
    @payload.publication_payload_material_identity(request),
    @payload.publication_payload_request_store_authority(request),
    @payload.publication_payload_allocation_name(allocation),
  ]
  let names : Array[Bytes] = []
  let mut names_extent = 0
  for field in fields {
    if field.is_empty() ||
      field.length() > SAVED_PAYLOAD_NAMES_BYTES - names_extent {
      return -4
    }
    let bytes = @utf8.encode(field)
    if bytes.is_empty() ||
      bytes.length() > SAVED_PAYLOAD_NAMES_BYTES - names_extent {
      return -4
    }
    names_extent += bytes.length()
    names.push(bytes)
  }
  let header = SAVED_PAYLOAD_DESCRIPTOR_HEADER_BYTES
  let wire : FixedArray[Byte] = FixedArray::make(
    header + raw.length() + names_extent,
    0,
  )
  saved_payload_descriptor_word(wire, 0, generation.reinterpret_as_uint64())
  bundle_put_u32(wire, 8, raw.length())
  wire[12] = saved.result_ordinal.to_byte()
  wire[13] = saved.binding_ordinal.to_byte()
  saved_payload_descriptor_word(
    wire,
    14,
    saved.expires_at.reinterpret_as_uint64(),
  )
  saved_payload_descriptor_word(wire, 22, file.device)
  saved_payload_descriptor_word(wire, 30, file.inode)
  saved_payload_descriptor_word(wire, 38, extent.reinterpret_as_uint64())
  saved_payload_descriptor_word(wire, 46, directory.device)
  saved_payload_descriptor_word(wire, 54, directory.inode)
  let mut offset = header
  for byte in raw {
    wire[offset] = byte
    offset += 1
  }
  for index, bytes in names {
    wire[62 + 2 * index] = bytes.length().to_byte()
    wire[63 + 2 * index] = (bytes.length() >> 8).to_byte()
    for byte in bytes {
      wire[offset] = byte
      offset += 1
    }
  }
  let code = status(
    @buffers.supply_buffer_output(
      value.pool,
      record.slot,
      wire.unsafe_reinterpret_as_bytes(),
    ),
  )
  if code == 0 {
    record.produced = true
  }
  code
}

///|
/// Resolve the descriptor under this exact Saved parent and Reader. The
/// retained graph selects the file. The actual Run, index, Sealed record and
/// allocation are observed in the same synchronous preparation.
pub fn read_saved_payload_descriptor(
  nonce : Int64,
  handle : Int,
  current : Int,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.payload_records.get(handle) is Some(record) &&
    record.source is SavedResult(parent, saved) &&
    saved_result_export_parent(value, record.request, awaiting_descriptor=true)
    is Some((actual, original)) &&
    physical_equal(parent, actual) &&
    physical_equal(saved, original) &&
    value.run_configurations.get(parent.configuration) is Some(configuration) &&
    configuration.host_current == Some(current) else {
    return -2L
  }
  if record.restore_invoked || record.produced || record.pending {
    return -33L
  }
  let code = produce_saved_payload_record(value, record, parent.configuration)
  if code != 0 {
    if saved.metadata is AwaitingCurrent {
      saved.metadata = Refused
    }
    return code.to_int64()
  }
  guard value.host_currents.get(current) is Some(reader) else { return -32L }
  let serial = saved_payload_evidence_reader(reader)
  if serial < 0L {
    return -41L
  }
  record.saved_descriptor_reader = serial
  guard @buffers.buffer_wire(value.pool, record.slot) is Some(wire) else {
    return -33L
  }
  let offset = journal_bytes_offset(wire)
  if offset <= 0 {
    return -5L
  }
  (wire.length().to_int64() << 32) | offset.to_int64()
}

///|
fn saved_payload_evidence_reader(reader : StoredHostCurrent) -> Int64 {
  match reader.installed_read {
    Some((serial, stamp, _)) if stamp.same_original_data(stamp) => serial
    Some(_) => -41L
    None => physical_journal_saved_reader(reader.physical)
  }
}

///|
fn saved_payload_binding(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
  read_sealed? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
  source_current? : (() -> Result[Unit, Int])? = None,
) -> Result[@publication.PublicationContract, Int] {
  if !record.confirmed || record.pending || record.closing {
    return Err(-32)
  }
  record.pending = true
  let result = observe_saved_payload_record(
    value,
    record,
    configuration,
    read_sealed~,
    source_current~,
  )
  record.pending = false
  if record.closing {
    return Err(-5)
  }
  match result {
    Ok(Some(binding)) => Ok(binding)
    Ok(None) => Err(-32)
    Err(code) => Err(code)
  }
}
