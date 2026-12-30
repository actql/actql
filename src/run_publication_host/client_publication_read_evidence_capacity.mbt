///|
/// Wire bound of one indexed four-string packet. The aggregate belongs to
/// the selected Store, across requests and attempts.
pub const CLIENT_READ_EVIDENCE_PACKET_BYTES : Int32 = 65536

///|
pub struct ClientPublicationReadEvidenceReservation {
  key : ClientJournalPhysicalKey
  previous : ClientJournalPhysicalCapacity
  amount : ClientJournalPhysicalCapacity
  maximum : ClientJournalPhysicalCapacity
}

///|
pub fn client_read_evidence_charge_matches(
  used : ClientJournalPhysicalCapacity,
  charge : ClientJournalPhysicalCapacity,
) -> Bool {
  used.reserved_bytes > 0L &&
  used.reserved_objects == 0L &&
  charge.reserved_objects == 0L &&
  charge.reserved_bytes == used.reserved_bytes
}

///|
pub fn[E] prepare_client_publication_read_evidence_reservation(
  request_scope : String,
  maximum : ClientJournalPhysicalCapacity,
  body_bytes : Int64,
  observe_usage : (String, ClientJournalPhysicalInventory) -> Result[
    ClientJournalPhysicalInventory,
    E,
  ],
) -> Result[ClientPublicationReadEvidenceReservation?, E] {
  if request_scope.is_empty() ||
    maximum.reserved_objects <= 0L ||
    body_bytes <= 0L ||
    body_bytes > maximum.reserved_bytes ||
    body_bytes > CLIENT_READ_EVIDENCE_PACKET_BYTES.to_int64() {
    return Ok(None)
  }
  // Every packet is nonempty. Bound inventory by available bytes, not by
  // the number of Results the operator permits the Store to retain.
  observe_usage(request_scope, {
    rows: maximum.reserved_bytes,
    body_bytes: maximum.reserved_bytes,
  }).map(used => {
    if (used.rows == 0L) != (used.body_bytes == 0L) ||
      used.rows > used.body_bytes ||
      !@journal_capacity.journal_reservation_fits(
        (used.rows, used.body_bytes),
        (1L, body_bytes),
        (maximum.reserved_bytes, maximum.reserved_bytes),
      ) {
      None
    } else {
      Some({
        key: {
          namespace_name: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
          key: request_scope,
        },
        previous: { reserved_bytes: used.body_bytes, reserved_objects: 0L, },
        amount: { reserved_bytes: body_bytes, reserved_objects: 0L, },
        maximum,
      })
    }
  })
}

///|
/// The three custody ledgers spend one Store allocation.
pub fn client_store_capacity_peers(namespace_name : String) -> Array[String] {
  let evidence = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  if namespace_name == evidence {
    ["publication_payload", "model_evidence_custody"]
  } else if namespace_name == "publication_payload" {
    ["model_evidence_custody", evidence]
  } else if namespace_name == "model_evidence_custody" {
    ["publication_payload", evidence]
  } else {
    []
  }
}
