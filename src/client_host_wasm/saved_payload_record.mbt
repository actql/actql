///|
fn saved_payload_record_original(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
) -> Result[
  (StoredSubmissionProjection, StoredSavedResultRead, StoredRunConfiguration),
  Int,
] {
  guard record.source is SavedResult(parent, saved) &&
    saved_result_export_parent(value, record.request)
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
  guard saved.source is Some(source) &&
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
      sdk_run_journal_port(value, current, 1, table, key)
    })
    match read("payload_record", key) {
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
    Bool,
  ) -> Result[T, Int],
) -> Result[T, Int] {
  guard current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(reader) else {
    return Err(-32)
  }
  let encoded = @utf8.encode(key)
  let targets = [
    (b"payload_record", encoded, SAVED_PAYLOAD_ROW_BYTES),
    (b"publication_payload_allocation", encoded, SAVED_PAYLOAD_ROW_BYTES),
  ]
  let request_bytes = 24 +
    targets[0].0.length() +
    targets[1].0.length() +
    2 * encoded.length()
  let response_bytes = 48 + 2 * (encoded.length() + SAVED_PAYLOAD_ROW_BYTES)
  let working = (2 * response_bytes + request_bytes + 4096).to_int64()
  let source = if saved_result_source_coordinates(saved)
    is Some((run, _, index_key, revision, body)) &&
    saved_delivery_source_facts(run, index_key, revision, body) is Some(facts) {
    Some((facts, run.body))
  } else {
    None
  }
  fn read_rows(source : (FixedArray[Byte], Bytes)?) -> Result[T, Int] {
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
      reader.physical,
      targets,
      request_bytes,
      response_bytes,
      _ => -41,
      saved_source=source,
    ).bind(rows => {
      match phase_current() {
        Err(code) => return Err(code)
        Ok(_) => ()
      }
      let mut ordinal = 0
      consume(
        (table, wanted) => {
          guard ordinal < targets.length() &&
            @utf8.encode(table) == targets[ordinal].0 &&
            wanted == key else {
            return Err(-41)
          }
          let row = rows[ordinal]
          ordinal += 1
          row
        },
        true,
      )
    })
    match @resources.settle_capacity(value.root, reserve) {
      Ok(_) => record.saved_transport_capacity = None
      Err(_) =>
        if result is Ok(_) || result is Err(SAVED_SOURCE_BUNDLE_UNMATCHED) {
          return Err(-4)
        }
    }
    result
  }
  if source is Some(_) {
    match saved_result_read_current(value, parent, current, saved.result_name) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
    match read_rows(source) {
      Err(SAVED_SOURCE_BUNDLE_UNMATCHED) => ()
      outcome => return outcome
    }
  }
  // Raw suppliers and changed source diagnostics use the original checked
  // point path. Only a qualified physical match can admit the descriptor.
  let admitted = match
    validate_saved_delivery_source(
      value,
      parent,
      current,
      saved,
      closed_read_phase=true,
    ) {
    Err(code) => return Err(code)
    Ok(value) => value
  }
  if !admitted {
    match physical_journal_begin_saved_read(reader.physical) {
      1 => ()
      0 =>
        return consume(
          (table, key) => sdk_run_journal_port(value, current, 1, table, key),
          false,
        )
      _ => return Err(-41)
    }
  }
  read_rows(None)
}

///|
fn load_saved_payload_record(
  value : Instance,
  record : StoredPayloadRecord,
  configuration : Int,
) -> Result[Unit, Int] {
  let (parent, saved, current) = match
    saved_payload_record_original(value, record, configuration) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  guard saved.source is Some(source) &&
    saved.owner is Some(owner) &&
    saved.view is Some(view) else {
    return Err(-32)
  }
  let material = match
    owner.observed_result_read_materials(view, saved.result_name, 8) {
    Ok(value) => value
    Err(_) =>
      return validate_saved_delivery_source(value, parent, current, saved).bind(_ => {
          Err(-32)
        },
      )
  }
  let key = material.read.material_generation_cid
  fn consume(
    read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
    same_reader : Bool,
  ) -> Result[Unit, Int] {
    if record.closing || parent.output_closed {
      return Err(-5)
    }
    if record.restore_invoked {
      return Err(-33)
    }
    record.restore_invoked = true
    let row = match read("payload_record", key) {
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
    if same_reader {
      Ok(())
    } else {
      observe_saved_payload_record(value, record, configuration).map(_ => ())
    }
  }
  with_saved_payload_descriptor_rows(
    value, record, parent, saved, current, key, consume,
  )
}

///|
const SAVED_PAYLOAD_NAMES_BYTES : Int = 1024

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
  let result = load_saved_payload_record(value, record, configuration)
  record.pending = false
  match result {
    Err(code) => return code
    Ok(_) => ()
  }
  guard record.saved_row is Some((generation, original)) &&
    record.record is Some(selected) else {
    return -32
  }
  let raw = match @payload.publication_payload_record_durable_json(selected) {
    Ok(wire) => @utf8.encode(wire)
    Err(_) => return -32
  }
  let names = match saved_payload_file_facts(record) {
    Ok(wire) => @utf8.encode(wire)
    Err(code) => return code
  }
  if raw != original {
    return -41
  }
  if raw.is_empty() ||
    raw.length() > @payload.publication_payload_record_transport_bytes ||
    names.is_empty() ||
    names.length() > SAVED_PAYLOAD_NAMES_BYTES {
    return -4
  }
  let wire = Bytes::makei(12 + raw.length() + names.length(), index => {
    if index < 8 {
      (generation >> (8 * index)).to_int().to_byte()
    } else if index < 12 {
      (raw.length() >> (8 * (index - 8))).to_byte()
    } else if index < 12 + raw.length() {
      raw[index - 12]
    } else {
      names[index - 12 - raw.length()]
    }
  })
  let code = status(
    @buffers.supply_buffer_output(value.pool, record.slot, wire),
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
    saved_result_export_parent(value, record.request)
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
    return code.to_int64()
  }
  guard value.host_currents.get(current) is Some(reader) else { return -32L }
  let serial = physical_journal_saved_reader(reader.physical)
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

///|
fn saved_payload_file_facts(
  record : StoredPayloadRecord,
) -> Result[String, Int] {
  guard record.record is Some(original) &&
    record.saved_allocation is Some((_, _, allocation)) &&
    @payload.publication_payload_allocation_ownership(allocation)
    is Some(directory) &&
    @payload.publication_payload_record_ownership(original) is Some(file) else {
    return Err(-32)
  }
  let request = @payload.publication_payload_record_request(original)
  try {
    let writer = @encode.writer(SAVED_PAYLOAD_NAMES_BYTES, 32, 1)
    @encode.begin_object(writer)
    for
      (name, text) in [
        ("object_name", @payload.publication_payload_object_name(request)),
        (
          "material_generation_cid",
          @payload.publication_payload_material_identity(request),
        ),
        (
          "store_authority_cid",
          @payload.publication_payload_request_store_authority(request),
        ),
        ("object_device", file.device.to_string()),
        ("object_inode", file.inode.to_string()),
        (
          "object_bytes",
          @payload.publication_payload_record_actual_bytes(original).to_string(),
        ),
        ("object_sha256", @payload.publication_payload_record_digest(original)),
        (
          "allocation_name",
          @payload.publication_payload_allocation_name(allocation),
        ),
        ("allocation_device", directory.device.to_string()),
        ("allocation_inode", directory.inode.to_string()),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, text)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(-34)
  }
}
