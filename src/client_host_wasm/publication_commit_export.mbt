///|
#derive(Eq)
priv enum PublicationCommitExportProjection {
  Candidate
  StorageWindow(Int32)
  IndexKey
  ObservedIndex(Int32)
  ObservedRunState(Int32)
  SDKMeasuredRunState(Int32, Int32, Int32, Bool)
  SDKReadDeliveryStorage(Int32, Int32)
  SDKReadDeliveryLookup(Int32, Int32)
  SDKPayloadChunk(Int32, Int32, Int32)
  SDKTerminalStorage(Int32, Bool)
  InspectedDependencies
}

///|
/// Borrow the original validator's accepted candidate, never Store authority.
/// The parent retains the original commit input and completed Result custody.
priv struct StoredPublicationCommitExport {
  publication : Int32
  slot : @buffers.BufferSlot
  mut projection : PublicationCommitExportProjection?
  mut invoked : Bool
  mut pending : Bool
  mut produced : Bool
  mut closing : Bool
  mut output_closed : Bool
  mut state_borrow : @buffers.BufferBorrow?
  mut sdk_read_request : (@buffers.BufferSlot, SDKReadRequest)?
  mut sdk_read_request_capacity : @resources.CapacityReservation?
  mut sdk_first_delivery_workspace : @resources.SharedCapacity?
  mut sdk_saved_driver : @local_run.LocalSavedReadPlan?
  mut sdk_delivery_first : @local_run.LocalSDKReadDeliveryPreparation?
  mut sdk_delivery_write : (Int64, (Int32, Int64)?)
  mut sdk_payload_outcome : Result[@local_run.LocalSDKPayloadEncoding, Int32]?
  mut sdk_payload_invoked : Bool
  mut sdk_live_return : (
    @host.ClientLocalSDKLiveReturn,
    Int32,
    @resources.CapacityReservation,
  )?
  mut sdk_payload_parent : Int32?
  mut sdk_payload_confirmed : Int64?
  mut sdk_payload_record : (Int32, Int32, Int32)?
  mut sdk_payload_terminal : @local_run.LocalSDKDeliveryTerminal?
  mut sdk_run_state_update : @host.ClientSavedRunStateUpdate?
  mut sdk_run_state_update_capacity : @resources.CapacityReservation?
  mut sdk_transport_capacity : @resources.CapacityReservation?
}

///|
pub fn reserve_publication_commit_export(
  nonce : Int64,
  publication : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  reserve_bounded_publication_commit_export(
    nonce, publication, physical_ticket, 1048576, physical_copy_bytes,
  )
}

///|
/// The same output Owner admits a smaller physical field bound. This is DATA,
/// not a read grant or a larger parent allowance; production still checks the
/// original view/current and refuses a wire larger than this reserved buffer.
pub fn reserve_bounded_publication_commit_export(
  nonce : Int64,
  publication : Int32,
  physical_ticket : Int32,
  max_wire_bytes : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  if max_wire_bytes < 1 ||
    max_wire_bytes > @publication.PUBLICATION_STORE_MAX_WINDOW_BYTES {
    return -3
  }
  guard selected(nonce) is Some(value) else { return -2 }
  let live = value.publications.get(publication)
    is Some(
      {
        closing: false,
        commit_finished: true,
        commit: Some(_),
        commit_view: Some(_),
        commit_index: Some(_),
        ..
      },
    )
  if !live && saved_result_export_parent(value, publication) is None {
    return -2
  }
  if value.closing || value.runtime_closing {
    return -5
  }
  if physical_ticket <= 0 ||
    value.next_handle == 2147483647 ||
    value.copies.values().any(pair => pair.1 == physical_ticket) ||
    value.native_commands
    .values()
    .any(command => command.physical_ticket == physical_ticket) ||
    value.result_chunks
    .values()
    .any(chunk => chunk.physical_ticket == physical_ticket) ||
    value.workspaces.values().any(pair => pair.0 == physical_ticket) {
    return -3
  }
  let slot = match
    @buffers.reserve_output_buffer(
      value.pool,
      max_wire_bytes,
      physical_copy_bytes,
      () => physical_input_cleanup(physical_ticket) == 0,
      framing_bytes=Int32::max(0, max_wire_bytes - 1048576),
    ) {
    Ok(slot) => slot
    Err(issue) => return issue_code(issue)
  }
  let handle = value.next_handle
  value.commit_exports[handle] = {
    publication,
    slot,
    projection: None,
    invoked: false,
    pending: false,
    produced: false,
    closing: false,
    output_closed: false,
    state_borrow: None,
    sdk_read_request: None,
    sdk_read_request_capacity: None,
    sdk_first_delivery_workspace: None,
    sdk_saved_driver: None,
    sdk_delivery_first: None,
    sdk_delivery_write: (0L, None),
    sdk_payload_outcome: None,
    sdk_payload_invoked: false,
    sdk_live_return: None,
    sdk_payload_parent: None,
    sdk_payload_confirmed: None,
    sdk_payload_record: None,
    sdk_payload_terminal: None,
    sdk_run_state_update: None,
    sdk_run_state_update_capacity: None,
    sdk_transport_capacity: None,
  }
  value.copies[handle] = (slot, physical_ticket)
  value.next_handle += 1
  handle
}

///|
/// Every projection retains the original nominal view and rechecks current
/// Run/Source access. These facts do not grant current publisher authority.
fn publication_commit_export_view(
  value : Instance,
  parent : StoredPublication,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[
  (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
  ),
  Int32,
] {
  checked_publication_commit_view(value, parent, () => {
    if parent.file is Some(file) {
      // Each projected field reobserves the selected original Run, Task and
      // locator. The physical precommit still checks the complete journal
      // in this same writer before the Store can commit.
      let status = sdk_file_capture_publication_current(
        value,
        parent,
        file,
        account,
        selected_file_projection=true,
      )
      if status == 0 {
        Ok(())
      } else {
        Err(status)
      }
    } else if publication_current(value, parent, account) {
      Ok(())
    } else {
      Err(-32)
    }
  })
}

///|
/// Borrow the same completed view only inside a caller's original current
/// check. The check's selected purpose cannot change or advance the view.
fn checked_publication_commit_view(
  value : Instance,
  parent : StoredPublication,
  current : () -> Result[Unit, Int32],
) -> Result[
  (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
  ),
  Int32,
] {
  if value.closing || value.runtime_closing || parent.closing {
    return Err(-5)
  }
  guard parent.commit_finished &&
    !parent.commit_failed &&
    !parent.pending &&
    parent.commit is Some(commit) &&
    parent.commit_view is Some(view) &&
    parent.commit_index is Some(index_entry) else {
    return Err(-32)
  }
  current().bind(_ => {
    if commit.view_contract(view, 7) is Ok(original_index) &&
      physical_equal(original_index, index_entry) {
      Ok((commit, view))
    } else {
      Err(-32)
    }
  })
}

///|
/// Count original references, without copying contracts or observing a Store.
pub fn publication_commit_export_count(
  nonce : Int64,
  publication : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  let (commit, view) = match
    publication_commit_export_view(value, parent, current.account) {
    Ok(original) => original
    Err(code) => return code
  }
  match commit.view_count(view) {
    Ok(count) => count
    Err(_) => -32
  }
}

///|
/// Count original completed Result occurrences after the same nominal Done
/// view/current-account check. This is not a durable Store or admitted Run count.
pub fn publication_commit_export_result_count(
  nonce : Int64,
  publication : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  match publication_commit_export_view(value, parent, current.account) {
    Ok(_) => publication_result_count(parent)
    Err(code) => code
  }
}

///|
fn publication_storage_extent(
  identity : String,
  wire : String,
) -> Result[String, Int32] {
  guard @scalar.utf8_length_within(wire, 1048576) is Some(bytes) && bytes > 0 else {
    return Err(-4)
  }
  Ok(identity + ":" + bytes.to_string())
}

///|
/// Copy the actually inspected stored index, never the original candidate.
/// Current publisher is checked again; this projection is not Store ACK.
/// Field 4 describes the same admitted original used by the wire field.
pub fn produce_publication_observed_index(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
  field : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    value.publications.get(record.publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if record.closing || parent.observation_closing || parent.lookup_closing {
    return -5
  }
  match publication_commit_export_view(value, parent, current.account) {
    Err(code) => return code
    Ok(_) => ()
  }
  guard parent.observation_checked &&
    !parent.observation_failed &&
    parent.observation_index is Some(index) &&
    parent.observation_publisher is Some(publisher) else {
    return -32
  }
  if field < 0 || field > 4 {
    return -3
  }
  let auth = publication_observation_publisher(
    value,
    parent,
    publisher,
    current_configuration,
    Some(index),
  )
  if auth != 0 {
    return auth
  }
  let projection = PublicationCommitExportProjection::ObservedIndex(field)
  if record.projection is Some(original) && original != projection {
    return -33
  }
  if record.produced {
    return 0
  }
  if record.invoked || record.pending {
    return -33
  }
  let text = match field {
    0 => @publication.publication_contract_json(index)
    1 => @publication.publication_contract_name(index)
    2 => @publication.publication_contract_identity_field(index)
    3 => @publication.publication_contract_identity(index)
    _ =>
      match
        publication_storage_extent(
          @publication.publication_contract_identity(index),
          @publication.publication_contract_json(index),
        ) {
        Ok(text) => text
        Err(code) => return code
      }
  }
  record.projection = Some(projection)
  record.invoked = true
  record.pending = true
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, @utf8.encode(text)),
  )
  record.pending = false
  if result == 0 {
    record.produced = true
  }
  result
}

///|
/// Project one physical Read demand from this actual admitted index. The
/// two original dependency addresses and exact-copy mode share one output.
pub fn produce_publication_lookup_dependencies(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    value.publications.get(record.publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if record.closing || parent.lookup_closing {
    return -5
  }
  let (commit, view) = match
    publication_commit_export_view(value, parent, current.account) {
    Ok(original) => original
    Err(code) => return code
  }
  guard !parent.lookup_failed &&
    parent.lookup_input is Some(_) &&
    parent.lookup_borrow is Some(_) &&
    parent.lookup_index is Some(index) &&
    parent.lookup_identity is Some(identity) &&
    parent.lookup_publisher is Some(publisher) &&
    parent.observation_input is None else {
    return -32
  }
  let auth = publication_observation_publisher(
    value,
    parent,
    publisher,
    current_configuration,
    None,
  )
  if auth != 0 {
    return auth
  }
  let projection = PublicationCommitExportProjection::InspectedDependencies
  if record.projection is Some(original) && original != projection {
    return -33
  }
  if record.produced {
    return 0
  }
  if record.invoked || record.pending {
    return -33
  }
  guard commit.view_inspected_index_dependencies(view, identity, index)
    is Ok((request, attempt)) else {
    return -32
  }
  let exact = if original_publication_observation_contracts(
      parent, commit, view,
    )
    is Some(_) {
    "1"
  } else {
    "0"
  }
  let wire = @utf8.encode(exact + request + attempt)
  if wire.length() != 143 {
    return -32
  }
  record.projection = Some(projection)
  record.invoked = true
  record.pending = true
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, wire),
  )
  record.pending = false
  if result == 0 {
    record.produced = true
  }
  result
}

///|
/// Project the existing Owner's scoped key from the original validated index.
/// This is a physical address, not publisher permission or a durable ACK.
pub fn produce_publication_commit_index_key(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    value.publications.get(record.publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if record.closing {
    return -5
  }
  let (commit, view) = match
    publication_commit_export_view(value, parent, current.account) {
    Ok(original) => original
    Err(code) => return code
  }
  if record.projection is Some(original) && original != IndexKey {
    return -33
  }
  if record.produced {
    return 0
  }
  if record.invoked || record.pending {
    return -33
  }
  let index_entry = match commit.view_contract(view, 7) {
    Ok(contract) => contract
    Err(_) => return -32
  }
  let key = match
    @publication.publication_index_storage_key(index_entry, 32768, 256, 16) {
    Ok(key) => key
    Err(_) => return -32
  }
  record.projection = Some(IndexKey)
  record.invoked = true
  record.pending = true
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, @utf8.encode(key)),
  )
  record.pending = false
  if result == 0 {
    record.produced = true
  }
  result
}

///|
fn publication_storage_schema_field(
  value : Instance,
  parent : StoredPublication,
  current : StoredRunConfiguration,
  result : Int32,
  selected : @local_run.LocalResultSchemaField,
) -> Result[String, Int32] {
  guard result >= 0 &&
    result < publication_result_count(parent) &&
    value.publication_preflights.get(parent.preflight)
    is Some({ closing: false, .. } as preflight) else {
    return Err(-32)
  }
  match preflight.origin {
    ComputePublicationPreflight({ prepared: Some(original), .. }) =>
      @local_run.local_preflight_result_schema_field(
        original,
        result,
        parent.publications[result],
        current.account,
        selected,
      ).map_err(_ => -32)
    FilePublicationPreflight(file) =>
      with_sdk_file_payload_result(
        value,
        parent,
        file,
        result,
        current.account,
        (original, row, recheck) => {
          @local_run.local_captured_task_result_schema_field(
            original, result, row, selected, recheck,
          )
        },
      )
    SavedEffectPublicationPreflight({ prepared: Some(original), .. }) =>
      match original.result_schema(result, selected is Wire) {
        Some(wire) => Ok(wire)
        None => Err(-32)
      }
    _ => Err(-32)
  }
}

///|
fn pack_publication_storage_window(
  ordinal : Int32,
  rows : Array[@publication.PublicationStoreWindowRow],
  extent : Int32,
) -> Result[Bytes, Int32] {
  let payload : FixedArray[Byte] = FixedArray::make(extent, 0)
  bundle_put_u32(payload, 0, ordinal)
  bundle_put_u32(payload, 4, rows.length())
  let mut offset = 8
  for row in rows {
    let tag = match row.kind {
      @publication.ContractWire => 0
      @publication.ResultSchemaWire => 1
      @publication.ScopeIndexPointer => 2
    }
    let key = @utf8.encode(row.key)
    let body = @utf8.encode(row.wire)
    guard body.length() == row.wire_bytes &&
      12 + key.length() + body.length() <= extent - offset else {
      return Err(-41)
    }
    bundle_put_u32(payload, offset, tag)
    bundle_put_u32(payload, offset + 4, key.length())
    bundle_put_u32(payload, offset + 8, body.length())
    offset += 12
    for bytes in [key, body] {
      for octet in bytes {
        payload[offset] = octet
        offset += 1
      }
    }
  }
  guard offset == extent else { return Err(-41) }
  Ok(payload.unsafe_reinterpret_as_bytes())
}

///|
fn select_publication_storage_window(
  value : Instance,
  parent : StoredPublication,
  current : StoredRunConfiguration,
  ordinal : Int32,
) -> Result[(Array[@publication.PublicationStoreWindowRow], Int32), Int32] {
  publication_commit_export_view(value, parent, current.account).bind(original => {
    let (commit, view) = original
    let count = match commit.view_count(view) {
      Ok(count) => count
      Err(_) => return Err(-32)
    }
    let results = publication_result_count(parent)
    guard ordinal >= 0 &&
      results >= 0 &&
      count <= 2147483646 - results &&
      ordinal <= count + results else {
      return Err(-3)
    }
    let (rows, extent) = if ordinal < count {
      let max_rows = match parent.file {
        Some(_) => 1
        None => 16
      }
      match commit.view_store_contract_window(view, ordinal, max_rows) {
        Ok(window) => window
        Err(_) => return Err(-4)
      }
    } else {
      let row = if ordinal < count + results {
        let result = ordinal - count
        let key = match
          publication_storage_schema_field(
            value,
            parent,
            current,
            result,
            Identity,
          ) {
          Ok(key) => key
          Err(code) => return Err(code)
        }
        let wire = match
          publication_storage_schema_field(value, parent, current, result, Wire) {
          Ok(wire) => wire
          Err(code) => return Err(code)
        }
        @publication.publication_store_window_row(ResultSchemaWire, key, wire)
      } else {
        guard commit.view_contract(view, 7) is Ok(index) &&
          @publication.publication_index_storage_key(index, 32768, 256, 16)
          is Ok(key) else {
          return Err(-32)
        }
        @publication.publication_store_window_row(
          ScopeIndexPointer,
          key,
          @publication.publication_contract_identity(index),
        )
      }
      guard row is Some(row) else { return Err(-4) }
      ([row], 8 + @publication.publication_store_window_row_extent(row))
    }
    guard !rows.is_empty() &&
      extent <= @publication.PUBLICATION_STORE_MAX_WINDOW_BYTES else {
      return Err(-4)
    }
    Ok((rows, extent))
  })
}

///|
/// Measure or copy one bounded, ordered window from the original committed view.
/// The producer reserves the exact extent before copying a single byte.
pub fn produce_publication_commit_storage_window(
  nonce : Int64,
  publication : Int32,
  handle : Int32,
  current_configuration : Int32,
  ordinal : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if handle == 0 {
    return match
      select_publication_storage_window(value, parent, current, ordinal) {
      Ok((_, extent)) => extent
      Err(code) => code
    }
  }
  guard value.commit_exports.get(handle) is Some(record) &&
    record.publication == publication else {
    return -2
  }
  if record.closing || record.output_closed {
    return -5
  }
  if record.pending {
    return -33
  }
  let projection = StorageWindow(ordinal)
  record.pending = true
  let result = select_publication_storage_window(
    value, parent, current, ordinal,
  ).bind(window => {
    if record.projection is Some(original) && original != projection {
      return Err(-33)
    }
    if record.produced {
      return Ok(0)
    }
    if record.invoked {
      return Err(-33)
    }
    let (rows, extent) = window
    guard @buffers.buffer_output_limit(value.pool, record.slot)
      is Some(extent_limit) &&
      extent == extent_limit else {
      return Err(-4)
    }
    record.projection = Some(projection)
    record.invoked = true
    // The output slot owns two full wire allowances. At most one encoded
    // member coexists with the packed bytes. Charge descriptors separately.
    with_sdk_export_transport_capacity(value, record, 4096L, () => {
      pack_publication_storage_window(ordinal, rows, extent).bind(packet => {
        @buffers.supply_buffer_output(value.pool, record.slot, packet).map_err(
          issue_code,
        )
      })
    }).map(_ => {
      record.produced = true
      0
    })
  })
  record.pending = false
  match result {
    Ok(status) => status
    Err(code) => code
  }
}

///|
/// Return exact Core contract bytes after full-chain validation and current
/// Run/Source access. A Client still needs separate current publisher authority
/// and actual physical Store acceptance before reporting a durable commit.
pub fn produce_publication_commit_export(
  nonce : Int64,
  handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    value.publications.get(record.publication) is Some(parent) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if record.closing {
    return -5
  }
  let (commit, view) = match
    publication_commit_export_view(value, parent, current.account) {
    Ok(original) => original
    Err(code) => return code
  }
  if record.projection is Some(original) && original != Candidate {
    return -33
  }
  if record.produced {
    return 0
  }
  if record.invoked || record.pending {
    return -33
  }
  record.projection = Some(Candidate)
  record.invoked = true
  record.pending = true
  // Read the original completed validation chain, never recreate equivalent
  // contracts from the preflight or caller JSON. The parent retains this view
  // until every output child and original physical borrow has stopped.
  let request = match commit.view_contract(view, 5) {
    Ok(contract) => contract
    Err(_) => {
      record.pending = false
      return -32
    }
  }
  let attempt = match commit.view_contract(view, 6) {
    Ok(contract) => contract
    Err(_) => {
      record.pending = false
      return -32
    }
  }
  let index_entry = match commit.view_contract(view, 7) {
    Ok(contract) => contract
    Err(_) => {
      record.pending = false
      return -32
    }
  }
  let writer = @encode.writer(1048576, 8, 1) catch {
    _ => {
      record.pending = false
      return -34
    }
  }
  let wire = try {
    @encode.begin_object(writer)
    for
      (name, contract) in [
        ("request", request),
        ("attempt", attempt),
        ("index_entry", index_entry),
      ] {
      @encode.key(writer, name)
      @encode.string_value(
        writer,
        @publication.publication_contract_json(contract),
      )
    }
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => {
      record.pending = false
      return -34
    }
  }
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, @utf8.encode(wire)),
  )
  record.pending = false
  if result == 0 {
    record.produced = true
  }
  result
}

///|
pub fn publication_commit_export_length(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) else {
    return -2
  }
  if !record.produced || record.closing || record.output_closed {
    return -33
  }
  match @buffers.buffer_length(value.pool, record.slot) {
    Some(length) => length
    None => -33
  }
}

///|
pub fn retire_publication_sdk_delivery_output(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) else {
    return -2
  }
  if record.pending ||
    record.closing ||
    !record.produced ||
    sdk_first_delivery(record) is None ||
    !(record.projection is Some(SDKReadDeliveryStorage(_, _))) {
    return -33
  }
  if record.output_closed {
    return 0
  }
  // The same Buffer Owner retires only the transport. The actual first
  // preparation and original request loan survive until full export close.
  let code = status(@buffers.close_buffer(value.pool, record.slot))
  if code == 0 {
    record.output_closed = true
    value.copies.remove(handle) |> ignore
  }
  code
}

///|
/// This terminal entrance is called by the trusted serialized Host only
/// after synchronous unwind. Each original child still needs its physical
/// close and reservation settlement.
pub fn begin_publication_sdk_delivery_preparation_cleanup(
  nonce : Int64,
  publication : Int32,
  first_handle : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.contains(publication) else {
    return -2
  }
  retire_interrupted_sdk_delivery_preparation(value, publication, first_handle)
}

///|
fn retire_interrupted_sdk_delivery_preparation(
  value : Instance,
  publication : Int32,
  first_handle : Int32,
) -> Int32 {
  guard value.commit_exports.get(first_handle) is Some(first) &&
    first.publication == publication else {
    return -2
  }
  match first.projection {
    None if !first.pending => return 0
    Some(SDKReadDeliveryStorage(_, _)) => ()
    _ => return -2
  }
  // The emitted holder can own later payload/clock calls. Their pending
  // latch is outside this interrupted-construction entrance.
  if first.produced || first.sdk_delivery_first is Some(_) {
    return if first.pending { -33 } else { 0 }
  }
  value.closing = true
  first.closing = true
  first.pending = false
  0
}

///|
pub fn close_publication_commit_export(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) else {
    return -2
  }
  record.closing = true
  if record.pending {
    return -33
  }
  if value.commit_exports
    .values()
    .any(child => child.sdk_payload_parent == Some(handle)) {
    return -33
  }
  if !record.output_closed {
    let result = status(@buffers.close_buffer(value.pool, record.slot))
    if result != 0 {
      return result
    }
    record.output_closed = true
  }
  if record.sdk_payload_outcome is Some(Ok(encoding)) {
    encoding.cancel_frames()
  }
  record.sdk_payload_outcome = None
  if record.sdk_saved_driver is Some(driver) {
    driver.release_delivery()
    record.sdk_saved_driver = None
  }
  if record.sdk_live_return is Some((_, _, capacity)) {
    match @resources.settle_capacity(value.root, capacity) {
      Err(_) => return -4
      Ok(_) => record.sdk_live_return = None
    }
  }
  if record.state_borrow is Some(borrow) {
    let result = status(@buffers.return_buffer_borrow(value.pool, borrow))
    if result != 0 {
      return result
    }
    record.state_borrow = None
  }
  if record.sdk_transport_capacity is Some(capacity) {
    match @resources.settle_capacity(value.root, capacity) {
      Err(_) => return -4
      Ok(_) => record.sdk_transport_capacity = None
    }
  }
  record.sdk_run_state_update = None
  if record.sdk_run_state_update_capacity is Some(capacity) {
    match @resources.settle_capacity(value.root, capacity) {
      Err(_) => return -4
      Ok(_) => record.sdk_run_state_update_capacity = None
    }
  }
  if record.sdk_read_request_capacity is Some(capacity) {
    match @resources.settle_capacity(value.root, capacity) {
      Err(_) => return -4
      Ok(_) => record.sdk_read_request_capacity = None
    }
  }
  record.sdk_delivery_first = None
  record.sdk_payload_terminal = None
  record.sdk_read_request = None
  if record.sdk_first_delivery_workspace is Some(workspace) {
    match @local_run.settle_local_sdk_first_delivery_workspace(workspace) {
      Err(issue) => return issue_code(@buffers.Resource(issue))
      Ok(_) => record.sdk_first_delivery_workspace = None
    }
  }
  if value.publications.get(record.publication)
    is Some({ file: Some(file), .. }) &&
    file.state_export == Some(handle) {
    file.state_export = None
  }
  value.commit_exports.remove(handle) |> ignore
  value.copies.remove(handle) |> ignore
  0
}

///|
// The exact original output retains this synchronous construction on failure.
fn[T] with_sdk_export_transport_capacity(
  value : Instance,
  output : StoredPublicationCommitExport,
  working : Int64,
  encode : () -> Result[T, Int32],
) -> Result[T, Int32] {
  guard output.sdk_transport_capacity is None else { return Err(-4) }
  let capacity = match @resources.reserve_capacity(value.root, 0L, working) {
    Ok(capacity) => capacity
    Err(_) => return Err(-4)
  }
  output.sdk_transport_capacity = Some(capacity)
  let result = encode()
  match @resources.settle_capacity(value.root, capacity) {
    Ok(_) => output.sdk_transport_capacity = None
    Err(_) => if result is Ok(_) { return Err(-4) }
  }
  result
}
