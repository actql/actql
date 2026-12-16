///|
extern "js" fn read_node_delivery_evidence_usage(
  rows : @node_journal.WriteRows,
  scope : String,
  max_rows : Int64,
  max_bytes : Int64,
  receive : (Int64, Int64) -> @publication_host.ClientJournalPhysicalInventory,
) -> @publication_host.ClientJournalPhysicalInventory =
  #|(loan, scope, rows, bodyBytes, receive) => {
  #|  const used = loan.readPublicationEvidenceUsage(scope, {rows, bodyBytes});
  #|  return receive(used.rows, used.bodyBytes);
  #|}

///|
priv struct NodeDeliveryNamespaceUsage {
  bytes : Int64
  objects : Int64
  count : Int64
}

///|
priv struct NodeDeliveryCapacityUsage {
  in_namespace : NodeDeliveryNamespaceUsage?
  total : Int64
  records_present : Bool
  payload_bytes_present : Bool
}

///|
extern "js" fn delivery_read_loan(
  rows : @node_journal.WriteRows,
) -> @node_journal.ReadRows = "(rows) => rows"

///|
extern "js" fn read_node_delivery_capacity(
  rows : @node_journal.ReadRows,
  namespace_name : String,
  absent : NodeDeliveryCapacityUsage?,
  empty : (Int64, Bool, Bool) -> NodeDeliveryCapacityUsage?,
  receive : (Int64, Int64, Int64, Int64, Bool, Bool) -> NodeDeliveryCapacityUsage?,
) -> NodeDeliveryCapacityUsage? =
  #|(rows, namespace, absent, empty, receive) => {
  #|  const usage = rows.namespaceUsage(namespace);
  #|  const total = rows.storeUsage(1n);
  #|  if (total === undefined) return absent;
  #|  const {reservations, records, payloadBytes} = total;
  #|  return usage === undefined ? empty(reservations, records !== null, payloadBytes !== null) :
  #|    receive(usage.bytes, usage.objects, usage.reservations, reservations, records !== null, payloadBytes !== null);
  #|}

///|
fn read_node_journal_capacity(
  rows : @node_journal.WriteRows,
  namespace_name : String,
) -> NodeDeliveryCapacityUsage? {
  read_node_journal_capacity_snapshot(delivery_read_loan(rows), namespace_name)
}

///|
fn read_node_journal_capacity_snapshot(
  rows : @node_journal.ReadRows,
  namespace_name : String,
) -> NodeDeliveryCapacityUsage? {
  fn usage(in_namespace, total, records_present, payload_bytes_present) {
    Some({ in_namespace, total, records_present, payload_bytes_present, })
  }
  read_node_delivery_capacity(
    rows,
    namespace_name,
    None,
    (total, records, payload) => usage(None, total, records, payload),
    (bytes, objects, count, total, records, payload) => {
      usage(Some({ bytes, objects, count, }), total, records, payload)
    },
  )
}

///|
extern "js" fn insert_node_delivery_reservation(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  key : String,
  bytes : Int64,
  objects : Int64,
) -> Unit =
  #|(rows, namespace, key, bytes, objects) => {
  #|  rows.insertReservation({namespace, key}, {bytes, objects});
  #|}

///|
extern "js" fn replace_node_journal_reservation(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  key : String,
  before_bytes : Int64,
  before_objects : Int64,
  bytes : Int64,
  objects : Int64,
) -> Unit =
  #|(rows, namespace, key, beforeBytes, beforeObjects, bytes, objects) => {
  #|  rows.replaceReservation({namespace, key}, {bytes: beforeBytes, objects: beforeObjects}, {bytes, objects});
  #|}

///|
extern "js" fn insert_node_delivery_namespace_usage(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
  count : Int64,
) -> Unit = "(rows, namespace, bytes, objects, reservations) => { rows.insertNamespaceUsage(namespace, {bytes, objects, reservations}); }"

///|
extern "js" fn advance_node_delivery_namespace_usage(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  old_bytes : Int64,
  old_objects : Int64,
  old_count : Int64,
  bytes : Int64,
  objects : Int64,
  count : Int64,
) -> Unit =
  #|(rows, namespace, oldBytes, oldObjects, oldCount, bytes, objects, reservations) => {
  #|  rows.replaceNamespaceUsage(namespace, {bytes: oldBytes, objects: oldObjects, reservations: oldCount},
  #|    {bytes, objects, reservations});
  #|}

///|
extern "js" fn advance_node_delivery_total(
  rows : @node_journal.WriteRows,
  before : Int64,
  after : Int64,
) -> Unit =
  #|(rows, before, after) => {
  #|  rows.replaceStoreUsage(1n, {reservations: before, records: null, payloadBytes: null},
  #|    {reservations: after, records: null, payloadBytes: null});
  #|}

///|
fn reserve_node_delivery_evidence(
  rows : @node_journal.WriteRows,
  reservation : @publication_host.ClientPublicationReadEvidenceReservation,
) -> Bool {
  let { namespace_name, key, } = reservation.key
  let amount = reservation.amount
  let prior = node_read_publication_reservation(
    delivery_read_loan(rows),
    namespace_name,
    key,
    None,
    (bytes, objects) => Some({ bytes, objects, }),
  )
  if !reservation.insert_required {
    return prior is Some(actual) &&
      actual.bytes == amount.reserved_bytes &&
      actual.objects == amount.reserved_objects
  }
  guard prior is None &&
    read_node_journal_capacity(rows, namespace_name) is Some(usage) &&
    !usage.records_present &&
    !usage.payload_bytes_present else {
    return false
  }
  let original = usage.in_namespace.unwrap_or({
    bytes: 0L,
    objects: 0L,
    count: 0L,
  })
  let maximum = reservation.maximum
  if original.count != original.objects ||
    original.count > usage.total ||
    amount.reserved_objects != 1L ||
    !@capacity_arithmetic.journal_reservation_fits(
      (original.bytes, original.objects),
      (amount.reserved_bytes, amount.reserved_objects),
      (maximum.reserved_bytes, maximum.reserved_objects),
    ) ||
    !@capacity_arithmetic.journal_reservation_fits(
      (usage.total, 0L),
      (1L, 0L),
      (maximum.reserved_objects, 0L),
    ) {
    return false
  }
  guard @capacity_arithmetic.journal_reservation_totals_after(
      (original.count, original.bytes, original.objects),
      None,
      Some((amount.reserved_bytes, amount.reserved_objects)),
    )
    is Ok((count, bytes, objects)) else {
    return false
  }
  insert_node_delivery_reservation(
    rows,
    namespace_name,
    key,
    amount.reserved_bytes,
    amount.reserved_objects,
  )
  if usage.in_namespace is Some(_) {
    advance_node_delivery_namespace_usage(
      rows,
      namespace_name,
      original.bytes,
      original.objects,
      original.count,
      bytes,
      objects,
      count,
    )
  } else {
    insert_node_delivery_namespace_usage(
      rows, namespace_name, bytes, objects, count,
    )
  }
  advance_node_delivery_total(rows, usage.total, usage.total + 1L)
  true
}
