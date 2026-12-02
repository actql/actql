///|
type InstalledJournalRead = (Int64, @host.ClientJournalOriginalDataStamp, Int64)

///|
const HOST_CURRENT_HEADER_BYTES : Int32 = 88

///|
/// Original input and one same-Store scoped query ticket, not Run or adoption state.
priv struct StoredHostCurrent {
  input : Int32
  borrow : Result[@buffers.BufferBorrow, @buffers.BufferIssue]
  slot : @buffers.BufferSlot
  physical : Int32
  publication_ticket : Int32
  store : Ref[Int32]
  mut invoked : Bool
  mut closing : Bool
  mut output_closed : Bool
  mut produced : Bool
  mut account : @authorization.AdmittedAccountConfiguration?
  mut account_original : Bytes?
  mut adoption_original : Bytes?
  mut generation : (UInt64, UInt64)?
  mut principal : String?
  mut connection : String?
  mut material : @host.ClientLocalAdoptedHostMaterial[Ref[Int32], Int32]?
  mut installation_handle : Int32?
  mut publication_physical : @host.ClientLocalPublicationStorePhysical?
  mut publication_authority_cid : String?
  mut read_operation : @host.ClientJournalReadOperation
  mut journal_point_owner : SDKJournalPointOwner?
  mut journal_reader : Int64?
  mut installed_read : InstalledJournalRead?
  mut journal_data_read : InstalledJournalRead?
  mut saved_attachment : StoredSavedAttachment?
  mut publication_point_owner : SDKJournalPointOwner?
  mut publication_read : InstalledJournalRead?
  // Alias only the first genuine row also retained by the original Common
  // material. Later observations never retain another body or copied payload.
  mut original_adoption_row : @host.ClientJournalPhysicalRow?
}

///|
fn host_current_physical(
  value : Instance,
  record : StoredHostCurrent,
) -> Result[Unit, Int32] {
  if value.closing ||
    value.runtime_closing ||
    record.closing ||
    record.output_closed {
    return Err(-5)
  }
  if physical_journal_current(record.physical) != 0 {
    return Err(-41)
  }
  Ok(())
}

///|
/// The physical reader confirmed the original installation on entry.
/// Common still admits the Account and authorizes every protected operation.
fn host_current_observation(
  value : Instance,
  record : StoredHostCurrent,
) -> Result[@host.ClientLocalAdoptionCurrentObservation[Ref[Int32]], Int32] {
  host_current_observe_original(
    record,
    () => value.closing || value.runtime_closing,
    _ => if record.journal_reader is Some(_) { Ok(()) } else { Err(-41) },
  )
}

///|
fn host_current_observe_original(
  record : StoredHostCurrent,
  instance_closed : () -> Bool,
  confirm : (@host.ClientJournalPhysicalExactRow) -> Result[Unit, Int32],
) -> Result[@host.ClientLocalAdoptionCurrentObservation[Ref[Int32]], Int32] {
  if instance_closed() || record.closing || record.output_closed {
    return Err(-5)
  }
  guard record.account is Some(account) &&
    record.account_original is Some(original) &&
    record.adoption_original is Some(expected) &&
    record.generation is Some(generation) else {
    return Err(-33)
  }
  if expected.is_empty() || expected.length() > 8192 {
    return Err(-32)
  }
  let account_before = record.account
  let original_before = record.account_original
  let adoption_before = record.adoption_original
  let material_before = record.material
  let row_before = record.original_adoption_row
  let store_before = record.store.val
  let principal_before = record.principal
  let connection_before = record.connection
  let invoked_before = record.invoked
  let produced_before = record.produced
  let row = match row_before {
    Some(row) => row
    None => { key: "adoption", revision: 0L, body: expected, }
  }
  // A retained row never substitutes for the bytes currently selected by
  // this original construction.
  if !physical_equal(row.body, expected) {
    return Err(-32)
  }
  match confirm({ namespace_name: "client_local_adoption", row, }) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  if instance_closed() ||
    record.closing ||
    record.output_closed ||
    !physical_equal(record.account, account_before) ||
    !physical_equal(record.account_original, original_before) ||
    !physical_equal(record.adoption_original, adoption_before) ||
    record.generation != Some(generation) ||
    !physical_equal(record.material, material_before) ||
    !physical_equal(record.original_adoption_row, row_before) ||
    record.store.val != store_before ||
    record.principal != principal_before ||
    record.connection != connection_before ||
    record.invoked != invoked_before ||
    record.produced != produced_before {
    return Err(-41)
  }
  if row_before is None {
    record.original_adoption_row = Some(row)
  }
  Ok(@host.Observed(record.store, account, original, row, generation))
}

///|
fn host_current_issue(
  issue : @host.ClientLocalAdoptedCurrentIssue[Int32],
) -> Int32 {
  match issue {
    @host.Physical(code) => code
    @host.NotAdopted => -35
    @host.CommitUnknown => -41
    @host.InvalidOriginal | @host.ForeignStore | @host.ChangedCurrent => -32
    @host.Scope(_) => -31
  }
}

///|
pub fn reserve_host_current(
  nonce : Int64,
  input : Int32,
  physical_ticket : Int32,
  publication_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.copies.get(input) is Some((input_slot, physical)) else {
    return -2
  }
  if value.closing || value.runtime_closing {
    return -5
  }
  let occupied = ticket => {
    value.copies.values().any(pair => pair.1 == ticket) ||
    value.workspaces.values().any(pair => pair.0 == ticket) ||
    value.native_commands
    .values()
    .any(command => command.physical_ticket == ticket) ||
    value.result_chunks.values().any(chunk => chunk.physical_ticket == ticket) ||
    value.host_currents
    .values()
    .any(scope => scope.publication_ticket == ticket)
  }
  if physical_ticket <= 0 ||
    publication_ticket <= 0 ||
    physical_ticket == publication_ticket ||
    value.next_handle == 2147483647 ||
    occupied(physical_ticket) ||
    occupied(publication_ticket) {
    return -3
  }
  guard @buffers.filled_raw_input_available(
    value.pool,
    input_slot,
    1048576 - 256,
  ) else {
    return -31
  }
  // The connect consumer receives only the fixed SHA-256 scope CID.
  let slot = match
    @buffers.reserve_output_buffer(value.pool, 71, physical_copy_bytes, () => {
      physical_input_cleanup(physical_ticket) == 0
    }) {
    Ok(value) => value
    Err(issue) => return issue_code(issue)
  }
  let handle = value.next_handle
  let borrow = @buffers.borrow_filled_payload_input(value.pool, input_slot, () => {
    physical_reader_stop(physical, handle) == 0
  })
  value.host_currents[handle] = {
    input,
    borrow,
    slot,
    physical: physical_ticket,
    publication_ticket,
    store: Ref(handle),
    invoked: false,
    closing: false,
    output_closed: false,
    produced: false,
    account: None,
    account_original: None,
    adoption_original: None,
    generation: None,
    principal: None,
    connection: None,
    material: None,
    installation_handle: None,
    publication_physical: None,
    publication_authority_cid: None,
    read_operation: @host.client_journal_read_operation_idle(),
    journal_point_owner: None,
    journal_reader: None,
    installed_read: None,
    journal_data_read: None,
    saved_attachment: None,
    publication_point_owner: None,
    publication_read: None,
    original_adoption_row: None,
  }
  value.copies[handle] = (slot, physical_ticket)
  value.next_handle += 1
  handle
}

///|
/// Bind actual already-committed adoption, never initialize or repair it.
pub fn bind_host_current(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.host_currents.get(handle) is Some(record) else {
    return -2
  }
  if record.material is Some(_) {
    return validate_host_current(nonce, handle)
  }
  if record.invoked {
    return -33
  }
  match host_current_physical(value, record) {
    Ok(_) => ()
    Err(code) => return code
  }
  record.invoked = true
  let borrow = match record.borrow {
    Ok(value) => value
    Err(issue) => return issue_code(issue)
  }
  guard @buffers.filled_payload_input_bytes(value.pool, borrow) is Some(packet) &&
    packet.length() >= HOST_CURRENT_HEADER_BYTES else {
    return -31
  }
  let installation_handle = bundle_get_u32(packet, 0)
  let settings_handle = bundle_get_u32(packet, 4)
  let account_bytes = bundle_get_u32(packet, 8)
  let adoption_bytes = bundle_get_u32(packet, 12)
  let principal_bytes = bundle_get_u32(packet, 16)
  let connection_bytes = bundle_get_u32(packet, 20)
  if account_bytes <= 0 ||
    account_bytes > 65536 ||
    adoption_bytes <= 0 ||
    adoption_bytes > 8192 ||
    principal_bytes <= 0 ||
    principal_bytes > 512 ||
    connection_bytes <= 0 ||
    connection_bytes > 512 ||
    HOST_CURRENT_HEADER_BYTES +
    account_bytes +
    adoption_bytes +
    principal_bytes +
    connection_bytes !=
    packet.length() {
    return -31
  }
  guard value.original_metadata.get(installation_handle)
    is Some(
      {
        kind: 1,
        produced: true,
        output_closed: false,
        installation: Some(installation),
        ..
      },
    ) &&
    value.original_metadata.get(settings_handle)
    is Some(
      {
        kind: 4,
        produced: true,
        output_closed: false,
        managed_root: Some(root),
        managed_settings_cid: Some(settings_cid),
        managed_store_authority_cid: Some(publication_authority_cid),
        ..
      },
    ) &&
    settings_cid == installation.settings_cid else {
    return -32
  }
  let position = offset => {
    (
      journal_epoch_i64(packet, offset).reinterpret_as_uint64(),
      journal_epoch_i64(packet, offset + 8).reinterpret_as_uint64(),
    )
  }
  let generation = position(24)
  let physical : @host.ClientLocalPublicationStorePhysical = {
    installation_root: position(40),
    managed_root: position(56),
    database: position(72),
  }
  if physical.managed_root != root || physical.database == generation {
    return -32
  }
  let account_at = HOST_CURRENT_HEADER_BYTES
  let adoption_at = account_at + account_bytes
  let principal_at = adoption_at + adoption_bytes
  let connection_at = principal_at + principal_bytes
  let account_original = Bytes::makei(account_bytes, index => {
    packet[account_at + index]
  })
  let adoption_original = Bytes::makei(adoption_bytes, index => {
    packet[adoption_at + index]
  })
  let account_wire = @utf8.decode(account_original) catch { _ => return -31 }
  let principal = @utf8.decode(packet[principal_at:connection_at]) catch {
    _ => return -31
  }
  let connection = @utf8.decode(packet[connection_at:]) catch {
    _ => return -31
  }
  guard @authorization.admit_account_configuration_json(account_wire)
    is Ok(account) &&
    @host.client_local_original_record_fields(adoption_original, [
      "configuration_custody_cid", "device", "inode", "intent_cid", "version",
    ])
    is Ok(adoption_fields) &&
    "sha256:" + @sha.hex(account_original) == installation.account_cid &&
    adoption_fields[3] == installation.intent_cid else {
    return -32
  }
  let (principal, connection) = match installation.standard_sdk_control {
    None => (principal, connection)
    Some(control) => {
      if control.settings_handle != settings_handle {
        return -32
      }
      (control.principal, control.connection)
    }
  }
  record.account = Some(account)
  record.account_original = Some(account_original)
  record.adoption_original = Some(adoption_original)
  record.generation = Some(generation)
  record.principal = Some(principal)
  record.connection = Some(connection)
  record.installation_handle = Some(installation_handle)
  record.publication_physical = Some(physical)
  record.publication_authority_cid = Some(publication_authority_cid)
  match
    @host.bind_client_local_adopted_host_material(record.store, () => {
      host_current_observation(value, record)
    }) {
    Ok(material) => {
      record.material = Some(material)
      0
    }
    Err(issue) => host_current_issue(issue)
  }
}

///|
pub fn validate_host_current(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.host_currents.get(handle) is Some(record) &&
    record.material is Some(material) else {
    return -33
  }
  match @host.client_local_adopted_current_account(material, record.store) {
    Ok(_) => 0
    Err(issue) => host_current_issue(issue)
  }
}

///|
/// Project original current scope metadata. It is neither Account Allow,
/// execution/read permission, Host adoption nor durable acknowledgement.
pub fn project_host_authority_scope(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.host_currents.get(handle) is Some(record) &&
    record.material is Some(material) &&
    record.principal is Some(principal) &&
    record.connection is Some(connection) else {
    return -33
  }
  let scope = match
    @host.client_local_adopted_authority_scope_cid(
      material,
      record.store,
      principal,
      connection,
      retain=false,
    ) {
    Ok(value) => value
    Err(issue) => return host_current_issue(issue)
  }
  if record.produced {
    return 0
  }
  let result = status(
    @buffers.supply_buffer_output(value.pool, record.slot, @utf8.encode(scope)),
  )
  if result == 0 {
    record.produced = true
  }
  result
}

///|
pub fn close_host_current(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.host_currents.get(handle) is Some(record) else {
    return -2
  }
  record.closing = true
  record.journal_point_owner = None
  // The logical Read marker owns no physical cleanup. A trapped export
  // cannot return it, so invalidate it before the existing loan retirement.
  record.read_operation = record.read_operation.invalidate()
  record.journal_reader = None
  record.installed_read = None
  record.journal_data_read = None
  record.publication_read = None
  record.publication_point_owner = None
  if value.run_configurations
    .values()
    .any(configuration => configuration.host_current == Some(handle)) ||
    value.original_metadata
    .values()
    .any(child => {
      child.project is Some(ModelHttpTask(model)) &&
      model.host_current == Some(handle)
    }) {
    return -9
  }
  if retire_saved_attachment(value.root, record) is Err(_) {
    return -9
  }
  if !record.output_closed {
    let result = status(@buffers.close_buffer(value.pool, record.slot))
    if result != 0 {
      return result
    }
    record.output_closed = true
  }
  let result = match record.borrow {
    Ok(borrow) => status(@buffers.return_buffer_borrow(value.pool, borrow))
    Err(_) => 0
  }
  if result == 0 {
    value.host_currents.remove(handle) |> ignore
    value.copies.remove(handle) |> ignore
  }
  result
}

///|
/// Enter the original physical reader. A Journal read enclosing a separate
/// Publication Write lends a mark only for original Journal DATA. A reuse
/// miss requests physical verification without entering a logical reader.
pub fn enter_host_current_read(
  nonce : Int64,
  handle : Int32,
  physical_ticket : Int32,
  installation_input : Int32,
  read_mode : Int32,
  reader : Int64,
  device_bits : Int64,
  inode_bits : Int64,
  data_version : Int64,
  returned : Int64,
  writer : Int64,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.host_currents.get(handle) is Some(scope) else {
    return -33
  }
  let publication = physical_ticket == scope.publication_ticket
  let available = if publication {
    installation_input == 0 &&
    scope.journal_reader is Some(_) &&
    scope.publication_read is None
  } else {
    physical_ticket == scope.physical &&
    installation_input == scope.input &&
    scope.journal_reader is None
  }
  guard !scope.closing &&
    !scope.output_closed &&
    available &&
    reader > 0L &&
    read_mode >= 0 &&
    read_mode <= 7 &&
    (read_mode == 0 || (!publication && writer >= 0L)) else {
    return -41
  }
  if !publication && writer == -1L {
    guard device_bits == 0L &&
      inode_bits == 0L &&
      data_version == 0L &&
      returned == 0L else {
      return -41
    }
    scope.journal_reader = Some(reader)
    scope.journal_point_owner = None
    return 0
  }
  guard scope.material is Some(_) &&
    sdk_live_run_read_mark(
      scope,
      reader,
      device_bits.reinterpret_as_uint64(),
      inode_bits.reinterpret_as_uint64(),
      data_version,
      returned,
      writer,
      publication~,
    )
    is Some((stamp, returned)) else {
    return -41
  }
  let entered = Some((reader, stamp, returned))
  if publication {
    scope.publication_read = entered
  } else {
    guard scope.installation_handle is Some(original) &&
      value.original_metadata.get(original)
      is Some({ installation: Some(installation), .. }) else {
      return -41
    }
    match
      stamp.observe_installation_rows_in_read(
        installation.original,
        reader,
        returned,
        () => if read_mode % 2 == 1 { Err(1) } else { Ok(()) },
        -41,
        epoch_pinned=read_mode >= 4,
      ) {
      Ok(_) => ()
      Err(code) => return code
    }
    scope.journal_reader = Some(reader)
    if read_mode % 4 < 2 {
      scope.installed_read = entered
    } else {
      scope.journal_data_read = entered
    }
  }
  0
}

///|
/// Relinquish the same physical Read before the Host releases its loan.
pub fn leave_host_current_read(
  nonce : Int64,
  handle : Int32,
  physical_ticket : Int32,
  reader : Int64,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.host_currents.get(handle) is Some(scope) else {
    return -41
  }
  if physical_ticket == scope.publication_ticket &&
    scope.publication_read is Some((entered, _, _)) &&
    entered == reader {
    scope.publication_read = None
  } else if physical_ticket == scope.physical &&
    scope.publication_read is None &&
    scope.journal_reader == Some(reader) {
    scope.journal_reader = None
    scope.installed_read = None
    scope.journal_data_read = None
  } else {
    return -41
  }
  0
}

///|
fn configuration_host_current(
  value : Instance,
  configuration : StoredRunConfiguration,
) -> StoredHostCurrent? {
  configuration.host_current.bind(handle => value.host_currents.get(handle))
}
