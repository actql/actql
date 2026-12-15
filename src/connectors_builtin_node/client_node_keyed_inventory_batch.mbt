///|
const KeyedInventoryVersion = "actql-installed-captured-content-inventory/0.1"

///|
pub struct NodeKeyedInventoryBatch {
  priv mut ready : Bool
  priv mut pending : @js_async.Promise[NodeKeyedRecoveryConfirmation]?
}

///|
pub(all) struct NodeKeyedInventoryPorts {
  inventory_growing : Bool
  cleaned : Bool
  cleanup_active : Bool
  entry_active : Bool
  existing_count : () -> Double
  existing_units : () -> Int64
  reserve : (Double, Int64) -> Unit
  clear_inventory : () -> Unit
  assert_not_aborted : () -> Unit
  live : () -> Bool
  recover_entry : (String, String, () -> @js_async.Promise[Unit]) -> @js_async.Promise[
    Unit,
  ]
}

///|
priv struct NodeKeyedInventoryEntry {
  reference_wire : String
  capture_authority_cid : String
}

///|
extern "js" fn NodeKeyedRecoveryInventory::keys(self : Self) -> String =
  #|value => value !== null && typeof value === 'object' && !Array.isArray(value)
  #|  ? Object.keys(value).sort().join(',') : ''

///|
extern "js" fn NodeKeyedRecoveryInventory::field(
  self : Self,
  key : String,
) -> Self = "(value, key) => value[key]"

///|
extern "js" fn NodeKeyedRecoveryInventory::matches(
  self : Self,
  value : String,
) -> Bool = "(original, value) => original === value"

///|
extern "js" fn NodeKeyedRecoveryInventory::is_array(self : Self) -> Bool = "value => Array.isArray(value)"

///|
extern "js" fn NodeKeyedRecoveryInventory::is_string(self : Self) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn NodeKeyedRecoveryInventory::is_function(self : Self) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn NodeKeyedRecoveryInventory::array_length(self : Self) -> Double = "value => value.length"

///|
extern "js" fn NodeKeyedRecoveryInventory::entry(
  self : Self,
  index : Int32,
) -> Self = "(value, index) => value[index]"

///|
extern "js" fn NodeKeyedRecoveryInventory::text(self : Self) -> String = "value => value"

///|
extern "js" fn NodeKeyedRecoveryInventory::verifier(
  self : Self,
) -> () -> @js_async.Promise[Unit] = "value => value"

///|
extern "js" fn keyed_reference_byte_length(value : String) -> Double = "value => Buffer.byteLength(value)"

///|
extern "js" fn no_node_keyed_inventory_batch() -> @js_async.Promise[
  NodeKeyedRecoveryConfirmation,
] = "() => undefined"

///|
extern "js" fn track_node_keyed_inventory_batch(
  confirmation : @js_async.Promise[NodeKeyedRecoveryConfirmation],
  finish : (@js_async.Promise[NodeKeyedRecoveryConfirmation]) -> Unit,
) -> @js_async.Promise[NodeKeyedRecoveryConfirmation] =
  #|(confirmation, finish) => {
  #|  const pending = confirmation.finally(() => finish(pending));
  #|  return pending;
  #|}

///|
#export_name("clientCreateNodeKeyedInventoryBatch")
pub fn client_create_node_keyed_inventory_batch() -> NodeKeyedInventoryBatch {
  { ready: true, pending: None, }
}

///|
#export_name("clientNodeKeyedInventoryReady")
pub fn NodeKeyedInventoryBatch::client_node_keyed_inventory_ready(
  self : NodeKeyedInventoryBatch,
) -> Bool {
  self.ready
}

///|
#export_name("clientNodeKeyedInventoryPending")
pub fn NodeKeyedInventoryBatch::client_node_keyed_inventory_pending(
  self : NodeKeyedInventoryBatch,
) -> @js_async.Promise[NodeKeyedRecoveryConfirmation] {
  self.pending.unwrap_or_else(no_node_keyed_inventory_batch)
}

///|
fn keyed_inventory_mismatch() -> NodeKeyedRecoveryFailure {
  NodeKeyedRecoveryHostFailure(
    @node_journal.type_error("InstalledKeyedContentInventoryMismatch"),
  )
}

///|
fn read_node_keyed_inventory_entry(
  value : NodeKeyedRecoveryInventory,
  max_bytes : Double,
) -> (String, String) raise NodeKeyedRecoveryFailure {
  guard value.keys() == "captureAuthorityCid,referenceWire" else {
    raise keyed_inventory_mismatch()
  }
  let wire = value.field("referenceWire")
  let authority = value.field("captureAuthorityCid")
  guard wire.is_string() &&
    keyed_reference_byte_length(wire.text()) <= max_bytes &&
    authority.is_string() &&
    authority.text().length().to_double() <= max_bytes else {
    raise keyed_inventory_mismatch()
  }
  (wire.text(), authority.text())
}

///|
fn assert_node_keyed_inventory_original(
  original : NodeKeyedRecoveryInventory,
  entries : NodeKeyedRecoveryInventory,
  count : Int32,
) -> Unit raise NodeKeyedRecoveryFailure {
  guard original.field("entries").same(entries) &&
    entries.array_length() == count.to_double() else {
    raise keyed_inventory_mismatch()
  }
}

///|
fn restore_node_keyed_inventory_batch(
  batch : NodeKeyedInventoryBatch,
  options : NodeKeyedRecoveryInventory,
  acquisition : NodeKeyedRecoveryInventory,
  definition : String,
  max_bytes : Double,
  ports : NodeKeyedInventoryPorts,
) -> @js_async.Promise[NodeKeyedRecoveryConfirmation] raise NodeKeyedRecoveryFailure {
  let original = options.field("inventory")
  guard !ports.inventory_growing &&
    !ports.cleaned &&
    !ports.cleanup_active &&
    !ports.entry_active &&
    batch.pending is None &&
    options.field("keyedAcquisition").same(acquisition) &&
    options.field("verifyRead").is_function() &&
    original.keys() == "entries,runDefinitionCid,version" &&
    original.field("version").matches(KeyedInventoryVersion) &&
    original.field("runDefinitionCid").matches(definition) else {
    raise keyed_inventory_mismatch()
  }
  let entries = original.field("entries")
  guard entries.is_array() && entries.array_length() <= 2147483647.0 else {
    raise keyed_inventory_mismatch()
  }
  let count = entries.array_length().to_int()
  // Measure borrowed input without allocating another inventory. The same
  // reservation must cover the retained originals and the incoming snapshot.
  let mut units = 0L
  for index in 0..<count {
    let (wire, _) = read_node_keyed_inventory_entry(
      entries.entry(index),
      max_bytes,
    )
    units += wire.length().to_int64()
  }
  assert_node_keyed_inventory_original(original, entries, count)
  let receiving_count = Double::max(
    (ports.existing_count)() + count.to_double(),
    2.0 * count.to_double(),
  )
  let receiving_units = Int64::max((ports.existing_units)() + units, 2L * units)
  (ports.reserve)(receiving_count, receiving_units)
  assert_node_keyed_inventory_original(original, entries, count)
  guard original.field("version").matches(KeyedInventoryVersion) &&
    original.field("runDefinitionCid").matches(definition) else {
    raise keyed_inventory_mismatch()
  }
  let seen : Set[String] = Set([])
  let snapshot : Array[NodeKeyedInventoryEntry] = []
  let mut copied_units = 0L
  for index in 0..<count {
    let (wire, authority) = read_node_keyed_inventory_entry(
      entries.entry(index),
      max_bytes,
    )
    copied_units += wire.length().to_int64()
    guard !seen.contains(wire) && copied_units <= units else {
      raise keyed_inventory_mismatch()
    }
    seen.insert(wire)
    snapshot.push({ reference_wire: wire, capture_authority_cid: authority, })
  }
  guard copied_units == units else { raise keyed_inventory_mismatch() }
  assert_node_keyed_inventory_original(original, entries, count)
  let verify = options.field("verifyRead").verifier()
  batch.ready = false
  (ports.clear_inventory)()
  let confirmation = @js_async.Promise::from_async(() => {
    try {
      confirm_node_keyed_inventory_current(verify, ports)
      for entry in snapshot {
        await_keyed_recovery_port(() => {
          (ports.recover_entry)(
            entry.reference_wire,
            entry.capture_authority_cid,
            verify,
          )
        })
      }
      confirm_node_keyed_inventory_current(verify, ports)
      batch.ready = true
      confirmed_node_keyed_recovery()
    } catch {
      NodeKeyedRecoveryHostFailure(cause) => reject_node_keyed_recovery(cause)
    }
  })
  let pending = track_node_keyed_inventory_batch(confirmation, settled => {
    if batch.pending is Some(current) && physical_equal(current, settled) {
      batch.pending = None
    }
  })
  batch.pending = Some(pending)
  pending
}

///|
async fn confirm_node_keyed_inventory_current(
  verify : () -> @js_async.Promise[Unit],
  ports : NodeKeyedInventoryPorts,
) -> Unit raise NodeKeyedRecoveryFailure {
  await_keyed_recovery_port(verify)
  call_keyed_recovery_port(ports.assert_not_aborted)
  guard call_keyed_recovery_port(ports.live) else {
    raise NodeKeyedRecoveryHostFailure(
      node_keyed_recovery_authority_unavailable(),
    )
  }
}

///|
#export_name("clientRestoreNodeKeyedInventoryBatch")
pub fn client_restore_node_keyed_inventory_batch(
  batch : NodeKeyedInventoryBatch,
  options : NodeKeyedRecoveryInventory,
  acquisition : NodeKeyedRecoveryInventory,
  definition : String,
  max_bytes : Double,
  ports : NodeKeyedInventoryPorts,
) -> @js_async.Promise[NodeKeyedRecoveryConfirmation] {
  restore_node_keyed_inventory_batch(
    batch, options, acquisition, definition, max_bytes, ports,
  ) catch {
    NodeKeyedRecoveryHostFailure(cause) => {
      @node_journal.abort_write(cause)
      no_node_keyed_inventory_batch()
    }
  }
}
