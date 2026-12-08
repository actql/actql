///|
#external
priv type NodeModelInputDecipher

///|
#module("node:crypto")
extern "js" fn node_model_input_decipher(
  algorithm : String,
  key : Bytes,
  nonce : Bytes,
) -> NodeModelInputDecipher = "createDecipheriv"

///|
extern "js" fn NodeModelInputDecipher::aad(self : Self, aad : Bytes) -> Unit = "(cipher, aad) => { cipher.setAAD(aad); }"

///|
extern "js" fn NodeModelInputDecipher::tag(self : Self, tag : Bytes) -> Unit = "(cipher, tag) => { cipher.setAuthTag(tag); }"

///|
extern "js" fn NodeModelInputDecipher::update(
  self : Self,
  bytes : Bytes,
) -> Bytes = "(cipher, bytes) => cipher.update(bytes)"

///|
extern "js" fn NodeModelInputDecipher::finish(self : Self) -> Bytes = "cipher => cipher.final()"

///|
type NodeModelInputReceipt = @publication_host.ClientModelCapturedInputReceipt

///|
pub(all) struct ClientNodeModelInputRun {
  current : () -> Bool
  fund_body : (Int64) -> Bool
  fund_run : ClientNodeJournalDecodeFunding
  max_reservations : Int64
}

///|
let model_captured_input_wire_limit : Int32 = @publication.private_evidence_record_bytes(
  @publication.PrivateEvidenceExtent::limit(@publication.ModelInput),
  extent=@publication.ModelInput,
).unwrap()

///|
fn model_captured_input_key(receipt : NodeModelInputReceipt) -> String {
  "captured-input:" + receipt.run_definition_cid + ":" + receipt.cid
}

///|
fn read_node_model_captured_input_original(
  rows : @node_journal.ReadRows,
  receipt : NodeModelInputReceipt,
  aad : Bytes,
  storage : ClientNodeModelEvidenceStorage,
  cover : (Int64) -> Bool,
) -> Bytes? {
  let key = model_captured_input_key(receipt)
  let maximum = model_captured_input_wire_limit.min(storage.max_record_bytes)
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    extent => cover(7L * extent + 512L),
    None,
  )
  guard read.point(model_evidence_namespace, key, maximum.to_int64())
    is Ok(Some(row)) &&
    row.revision == 0L &&
    observe_node_model_scope(rows, {
      namespace_name: model_evidence_quota,
      key: model_evidence_reservation_key(key),
    })
    is Some(reservation) &&
    reservation.bytes == row.body.length().to_int64() &&
    reservation.objects == 1L &&
    @publication.decode_private_evidence_envelope(
      row.body,
      extent=@publication.ModelInput,
    )
    is Some(encoded) else {
    return None
  }
  let end = encoded.length() - 16
  let cipher = node_model_input_decipher(
    "aes-256-gcm",
    storage.key,
    encoded[0:12].to_owned(),
  )
  cipher.aad(aad)
  cipher.tag(encoded[end:].to_owned())
  let bytes = cipher.update(encoded[12:end].to_owned())
  let body = bytes + cipher.finish()
  let original = @publication_host.client_model_captured_input_receipt(
    receipt.run_id,
    receipt.run_definition_cid,
    body,
  )
  if original.cid == receipt.cid {
    Some(body)
  } else {
    None
  }
}

///|
#export_name("clientRetainNodeModelCapturedInput")
pub fn client_retain_node_model_captured_input(
  journal : @node_journal.Journal,
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  run : ClientNodeModelInputRun,
  storage : ClientNodeModelEvidenceStorage,
  run_id : String,
  run_definition_cid : String,
  wire : String,
) -> Result[NodeModelInputReceipt, @node_journal.HostError] {
  let invalid = node_publication_coded_error("InvalidModelInputCustody")
  guard @publication_host.client_model_captured_input_extent(wire)
    is Some(bytes) &&
    @publication.private_evidence_record_bytes(
      bytes,
      extent=@publication.ModelInput,
    )
    is Some(quoted) &&
    quoted <= storage.max_record_bytes else {
    return Err(invalid)
  }
  let extent = quoted.to_int64()
  let plain = bytes.to_int64()
  let peak = 4L * plain + 3L * extent + 512L
  guard (storage.fund)(peak) else { return Err(invalid) }
  let body = @utf8.encode(wire)
  let receipt = @publication_host.client_model_captured_input_receipt(
    run_id, run_definition_cid, body,
  )
  guard receipt.aad() is Some(aad) else { return Err(invalid) }
  let key = model_captured_input_key(receipt)
  let target : NodeModelQuota = {
    namespace_name: model_evidence_namespace,
    key,
  }
  let outcome = journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      let run_key = @publication_host.client_model_captured_input_run_key(first)
      guard client_bind_node_publication_read(reader, run.fund_body, None).point(
          run_key.namespace_name,
          run_key.key,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(original)) &&
        @publication_host.client_model_captured_input_matches_run(
          first,
          run_id,
          run_definition_cid,
          original,
          value => client_fund_node_run_journal_decode(value, run.fund_run),
        ) else {
        @node_journal.abort_write(invalid)
        return None
      }
      guard reader.matches(model_evidence_namespace, key, None) else {
        if read_node_model_captured_input_original(
            delivery_read_loan(rows),
            receipt,
            aad,
            storage,
            needed => plain + needed <= peak || (storage.fund)(plain + needed),
          )
          is None {
          @node_journal.abort_write(invalid)
        }
        return None
      }
      guard reserve_node_model_evidence(
          rows,
          storage,
          (extent, 1L),
          run.max_reservations,
        )
        is Ok(_) &&
        seal_node_model_evidence_bytes(
          storage.key,
          aad,
          body,
          extent=@publication.ModelInput,
        )
        is Some(encrypted) else {
        @node_journal.abort_write(invalid)
        return None
      }
      insert_node_delivery_reservation(
        rows,
        model_evidence_quota,
        model_evidence_reservation_key(key),
        extent,
        1L,
      )
      Some({
        guards: [],
        mutations: [{ target, expected_revision: None, body: encrypted, }],
        exact_replacement: None,
      })
    },
    () => if !(run.current)() { @node_journal.abort_write(invalid) },
  )
  match outcome {
    Committed(_) => Ok(receipt)
    Conflict(cause)
    | Unavailable(cause)
    | DefinitelyNotCommitted(cause)
    | OutcomeUnknown(_, Some(cause)) => Err(cause)
    OutcomeUnknown(_, None) => Err(invalid)
  }
}

///|
#export_name("clientReadNodeModelCapturedInput")
pub fn client_read_node_model_captured_input(
  journal : @node_journal.Journal,
  receipt : NodeModelInputReceipt,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[Bytes, @node_journal.HostError] {
  let invalid = node_publication_coded_error("InvalidModelInputCustody")
  guard receipt.aad() is Some(aad) else { return Err(invalid) }
  journal
  .read((rows, _) => {
    read_node_model_captured_input_original(
      rows,
      receipt,
      aad,
      storage,
      storage.fund,
    )
  })
  .bind(value => {
    match value {
      Some(bytes) => Ok(bytes)
      None => Err(invalid)
    }
  })
}
