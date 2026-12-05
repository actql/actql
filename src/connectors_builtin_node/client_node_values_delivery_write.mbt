///|
fn client_node_delivery_words(values : Array[Int64]) -> Array[Double] {
  let words : Array[Double] = []
  for value in values {
    let word = @publication_host.client_journal_physical_split_word64(
      value.reinterpret_as_uint64(),
    )
    words.push(word.low.to_double())
    words.push(word.high.to_double())
  }
  words
}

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
  rows : @node_journal.WriteRows,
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
  let usage = (in_namespace, total, records_present, payload_bytes_present) => {
    Some({ in_namespace, total, records_present, payload_bytes_present, })
  }
  guard prior is None &&
    read_node_delivery_capacity(
      rows,
      namespace_name,
      None,
      (total, records, payload_bytes) => {
        usage(None, total, records, payload_bytes)
      },
      (bytes, objects, count, total, records, payload_bytes) => {
        usage(Some({ bytes, objects, count, }), total, records, payload_bytes)
      },
    )
    is Some(usage) &&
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
  insert_node_delivery_reservation(
    rows,
    namespace_name,
    key,
    amount.reserved_bytes,
    amount.reserved_objects,
  )
  let bytes = original.bytes + amount.reserved_bytes
  let objects = original.objects + 1L
  let count = original.count + 1L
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

///|
fn client_node_delivery_stage_row(
  write : @node_sqlite.SqliteRecordWriteLoan,
  table : String,
  key : String,
  expected : Int64?,
  body : Bytes,
) -> Result[Int64, ClientNodePublicationIssue] {
  if write.stage(table, key, expected, body) {
    Ok(expected.map(revision => revision + 1L).unwrap_or(0L))
  } else {
    Err(DeliveryRecordWriteRefused)
  }
}

///|
/// Stage the existing Common first delivery in the caller's original AQLP
/// Write. Only the physical return can acknowledge the retained preparation.
#export_name("clientStageNodeValuesSdkFirstDelivery")
pub fn client_stage_node_values_sdk_first_delivery(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  clock : @publication_host.ClientLocalNodeReadClock,
  requested_at : String,
  result_name : String,
  format : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  max_bytes : Int64,
  max_results : Int32,
  max_reservations : Int32,
  read : ClientNodePublicationRead,
  rows : @node_journal.WriteRows,
  write : @node_sqlite.SqliteRecordWriteLoan,
  current : () -> Bool,
) -> Result[
  @client_local_run.LocalNodeValuesSDKDelivery?,
  ClientNodePublicationWriteIssue,
] {
  let maximum = max_reservations.to_int64()
  let prepared = @client_local_run.prepare_local_node_values_sdk_first_delivery(
    saved,
    account,
    owner,
    view,
    clock,
    requested_at,
    result_name,
    format,
    principal,
    purpose,
    attempt_id,
    max_bytes,
    max_results,
    maximum,
    (namespace_name, key, bound) => {
      read.point(namespace_name, key, bound.to_int64())
    },
    (scope, limits) => {
      Ok(
        read_node_delivery_evidence_usage(
          rows,
          scope,
          limits.rows,
          limits.body_bytes,
          (rows, body_bytes) => { rows, body_bytes, },
        ),
      )
    },
    reservation => {
      if reserve_node_delivery_evidence(rows, reservation) {
        Ok(())
      } else {
        Err(EvidenceReservationRefused)
      }
    },
    (table, key, preceding, body) => {
      client_node_delivery_stage_row(write, table, key, preceding, body)
    },
    () => if current() { Ok(()) } else { Err(PublisherChanged) },
    WriteRefused,
  )
  match prepared {
    Ok(delivery) => Ok(Some(delivery))
    Err(Store(Preparation(Expired))) => Ok(None)
    Err(Observation(DeliveryRecordWriteRefused)) => Err(RecordWriteRefused)
    Err(Observation(EvidenceReservationRefused)) =>
      Err(DeliveryReservationRefused)
    Err(issue) => Err(DeliveryStartFailure(issue))
  }
}

///|
#export_name("clientNodeValuesSdkFirstWriteResult")
pub fn client_node_values_sdk_first_write_result(
  outcome : @node_sqlite.NodeSqliteWriteOutcome,
) -> Result[Unit, ClientNodePublicationWriteIssue] {
  match outcome {
    @node_sqlite.ScopeCommitted => Ok(())
    @node_sqlite.ScopeWriteRefused(cause)
    | @node_sqlite.ScopeCommitUnknown(cause) => Err(SqliteFailure(cause))
  }
}

///|
#export_name("clientAcknowledgeNodeValuesSdkFirstDelivery")
pub fn client_acknowledge_node_values_sdk_first_delivery(
  original : @client_local_run.LocalNodeValuesSDKDelivery,
  outcome : @node_sqlite.NodeSqliteWriteOutcome,
  returned : Bool,
) -> Bool {
  match outcome {
    @node_sqlite.ScopeCommitted if returned =>
      original.observe_first_commit(@client_local_run.FirstCommitConfirmed)
    @node_sqlite.ScopeCommitted | @node_sqlite.ScopeCommitUnknown(_) =>
      original.observe_first_commit(@client_local_run.FirstCommitUnknown)
    @node_sqlite.ScopeWriteRefused(_) => !returned
  }
}
