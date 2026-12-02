///|
/// Bounds for retained evidence of the same original logical request.
/// These measure actual rows and bytes separately from reserved space.
pub fn client_publication_read_evidence_limits() -> ClientJournalPhysicalInventory {
  {
    rows: CLIENT_PUBLICATION_READ_EVIDENCE_ROWS,
    body_bytes: CLIENT_PUBLICATION_READ_EVIDENCE_BYTES,
  }
}

///|
/// One evidence row per first Result read of a Run. The former 64-row, 64 KiB
/// profile refused the 65th Result; these keep about 4x headroom over the
/// documented 100-result publication (rows of at most 1 KiB each). Bounds
/// remain fixed; deriving them from the admitted request is left to the
/// shared operation layer.
const CLIENT_PUBLICATION_READ_EVIDENCE_ROWS : Int64 = 512L

///|
const CLIENT_PUBLICATION_READ_EVIDENCE_BYTES : Int64 = 524288L

///|
/// One evidence body keeps the former 64 KiB ceiling; only the per-Run
/// inventory above grows.
pub fn client_publication_read_evidence_row_bytes() -> Int64 {
  65536L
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
    body_bytes > client_publication_read_evidence_row_bytes() {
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
