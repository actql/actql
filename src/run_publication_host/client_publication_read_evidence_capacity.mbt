///|
/// Bounds for retained evidence of the same original logical request.
/// These measure actual rows and bytes separately from reserved space.
pub fn client_publication_read_evidence_limits() -> ClientJournalPhysicalInventory {
  { rows: 64L, body_bytes: 65536L, }
}

///|
/// Admit one new absent evidence row using the physical inventory observed
/// in its own Write. An existing attempt is observed without an append.
pub fn client_publication_read_evidence_append_fits(
  used : ClientJournalPhysicalInventory,
  body_bytes : Int64,
) -> Bool {
  let limit = client_publication_read_evidence_limits()
  body_bytes > 0L &&
  @journal_capacity.journal_reservation_fits(
    (used.rows, used.body_bytes),
    (1L, body_bytes),
    (limit.rows, limit.body_bytes),
  )
}

///|
/// The original physical Write must reserve this exact scope or confirm its
/// existing reservation, then install the proposal in that same transaction.
pub(all) struct ClientPublicationReadEvidenceReservation {
  key : ClientJournalPhysicalKey
  amount : ClientJournalPhysicalCapacity
  maximum : ClientJournalPhysicalCapacity
  insert_required : Bool
}

///|
/// Query one bounded scope inventory and select the fixed reservation from
/// the admitted profile. The physical caller still owns all effects and ACKs.
pub fn[E] prepare_client_publication_read_evidence_reservation(
  request_scope : String,
  maximum_scopes : Int64,
  body_bytes : Int64,
  observe_usage : (String, ClientJournalPhysicalInventory) -> Result[
    ClientJournalPhysicalInventory,
    E,
  ],
) -> Result[ClientPublicationReadEvidenceReservation?, E] {
  let limits = client_publication_read_evidence_limits()
  if request_scope.is_empty() ||
    maximum_scopes <= 0L ||
    maximum_scopes > 9223372036854775807L / limits.body_bytes ||
    body_bytes <= 0L ||
    body_bytes > limits.body_bytes {
    return Ok(None)
  }
  observe_usage(request_scope, limits).map(used => {
    if (used.rows == 0L) != (used.body_bytes == 0L) ||
      !client_publication_read_evidence_append_fits(used, body_bytes) {
      None
    } else {
      Some({
        key: {
          namespace_name: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
          key: request_scope,
        },
        amount: { reserved_bytes: limits.body_bytes, reserved_objects: 1L, },
        maximum: {
          reserved_bytes: maximum_scopes * limits.body_bytes,
          reserved_objects: maximum_scopes,
        },
        insert_required: used.rows == 0L,
      })
    }
  })
}
