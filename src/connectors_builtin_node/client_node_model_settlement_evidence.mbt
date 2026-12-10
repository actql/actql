///|
pub(all) struct ClientNodeModelEvidenceStorage {
  key : Bytes
  files : ClientNodeModelEvidenceFiles
  max_record_bytes : Int32
  remaining_capacity : () -> ClientNodePublicationCapacity
  fund : (Int64) -> Bool
}

///|
#export_name("clientNodeModelEvidenceWireLimit")
pub fn client_node_model_evidence_wire_limit(maximum : Int32) -> Int32 {
  @publication.private_evidence_plaintext_limit(maximum)
}

///|
#external
priv type NodeModelEvidenceDecipher

///|
#module("node:crypto")
extern "js" fn node_model_evidence_decipher(
  algorithm : String,
  key : Bytes,
  nonce : Bytes,
) -> NodeModelEvidenceDecipher = "createDecipheriv"

///|
extern "js" fn NodeModelEvidenceDecipher::aad(self : Self, aad : Bytes) -> Unit = "(cipher, aad) => { cipher.setAAD(aad); }"

///|
extern "js" fn NodeModelEvidenceDecipher::tag(self : Self, tag : Bytes) -> Unit = "(cipher, tag) => { cipher.setAuthTag(tag); }"

///|
extern "js" fn NodeModelEvidenceDecipher::update(
  self : Self,
  bytes : Bytes,
) -> Bytes = "(cipher, bytes) => cipher.update(bytes)"

///|
extern "js" fn NodeModelEvidenceDecipher::finish(self : Self) -> Bytes = "cipher => cipher.final()"

///|
#external
priv type NodeModelEvidenceCipher

///|
#module("node:crypto")
extern "js" fn node_model_evidence_cipher(
  algorithm : String,
  key : Bytes,
  nonce : Bytes,
) -> NodeModelEvidenceCipher = "createCipheriv"

///|
extern "js" fn NodeModelEvidenceCipher::aad(self : Self, aad : Bytes) -> Unit = "(cipher, aad) => { cipher.setAAD(aad); }"

///|
extern "js" fn NodeModelEvidenceCipher::encrypt(
  self : Self,
  bytes : Bytes,
) -> Bytes = "(cipher, bytes) => cipher.update(bytes)"

///|
extern "js" fn NodeModelEvidenceCipher::finish(self : Self) -> Bytes = "cipher => cipher.final()"

///|
extern "js" fn NodeModelEvidenceCipher::tag(self : Self) -> Bytes = "cipher => cipher.getAuthTag()"

///|
fn seal_node_model_evidence(
  key : Bytes,
  evidence : @publication.RunEvidenceValue,
) -> Bytes? {
  let role = @publication.run_evidence_value_name(evidence)
  let cid = @publication.run_evidence_value_identity(evidence)
  guard @publication.private_evidence_aad(role, cid) is Some(aad) else {
    return None
  }
  seal_node_private_evidence_bytes(
    key,
    aad,
    @utf8.encode(@publication.run_evidence_value_json(evidence)),
  )
}

///|
fn seal_node_private_evidence_bytes(
  key : Bytes,
  aad : Bytes,
  plain : Bytes,
  extent~ : @publication.PrivateEvidenceExtent = @publication.EvidenceLeaf,
) -> Bytes? {
  let nonce = node_content_random_bytes(12)
  let cipher = node_model_evidence_cipher("aes-256-gcm", key, nonce)
  cipher.aad(aad)
  let encrypted = cipher.encrypt(plain)
  let tail = cipher.finish()
  @publication.encode_private_evidence_envelope(
    nonce + encrypted + tail + cipher.tag(),
    extent~,
  )
}

///|
let model_evidence_namespace = "model_evidence_custody"

///|
let model_evidence_quota = "publication_payload"

///|
fn read_node_model_evidence_bytes(
  rows : @node_journal.ReadRows,
  key : String,
  aad : Bytes,
  storage : ClientNodeModelEvidenceStorage,
  cover : (Int64) -> Bool,
  extent~ : @publication.PrivateEvidenceExtent = @publication.EvidenceLeaf,
) -> Bytes? {
  let maximum = @publication.private_evidence_record_bytes(
      extent.limit(),
      extent~,
    )
    .unwrap()
    .min(storage.max_record_bytes)
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    cover,
    None,
  )
  guard read.point(
      model_evidence_namespace,
      key,
      MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
    )
    is Ok(Some(row)) &&
    row.revision == 0L &&
    NodeModelEvidenceFileReference::decode(row.body, maximum) is Some(reference) &&
    cover(7L * reference.bytes.to_int64() + 512L) &&
    storage.files.read(key, reference) is Ok(body) else {
    return None
  }
  open_node_private_evidence(body, aad, storage.key, extent)
}

///|
fn read_node_private_evidence_bytes(
  rows : @node_journal.ReadRows,
  original : @publication_host.ClientJournalPhysicalKey,
  reservation_key : String,
  aad : Bytes,
  storage : ClientNodeModelEvidenceStorage,
  cover : (Int64) -> Bool,
  extent~ : @publication.PrivateEvidenceExtent = @publication.EvidenceLeaf,
) -> Result[Bytes?, Unit] {
  let maximum = @publication.private_evidence_record_bytes(
      extent.limit(),
      extent~,
    )
    .unwrap()
    .min(storage.max_record_bytes)
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    extent => cover(7L * extent + 512L),
    None,
  )
  let row = match
    read.point(original.namespace_name, original.key, maximum.to_int64()) {
    Ok(Some(row)) => row
    Ok(None) => return Ok(None)
    Err(_) => return Err(())
  }
  guard row.revision == 0L &&
    observe_node_model_scope(rows, {
      namespace_name: model_evidence_quota,
      key: reservation_key,
    })
    is Some(reservation) &&
    reservation.bytes == row.body.length().to_int64() &&
    reservation.objects == 1L else {
    return Err(())
  }
  match open_node_private_evidence(row.body, aad, storage.key, extent) {
    Some(body) => Ok(Some(body))
    None => Err(())
  }
}

///|
fn open_node_private_evidence(
  body : Bytes,
  aad : Bytes,
  key : Bytes,
  extent : @publication.PrivateEvidenceExtent,
) -> Bytes? {
  guard @publication.decode_private_evidence_envelope(body, extent~)
    is Some(encoded) else {
    return None
  }
  let end = encoded.length() - 16
  let cipher = node_model_evidence_decipher(
    "aes-256-gcm",
    key,
    encoded[0:12].to_owned(),
  )
  cipher.aad(aad)
  cipher.tag(encoded[end:].to_owned())
  let bytes = cipher.update(encoded[12:end].to_owned())
  Some(bytes + cipher.finish())
}

///|
/// Seal the existing envelope before the Journal commits its reference and quota.
fn stage_node_model_settlement_evidence(
  rows : @node_journal.WriteRows,
  original : @infer_host.ModelCallSettlementJournalWrite,
  storage : ClientNodeModelEvidenceStorage,
  files : NodeModelEvidenceFilesWrite,
  max_reservations : Int64,
  held : Int64,
) -> Result[
  Array[@publication_host.ClientJournalPhysicalMutation],
  @model.ModelCallEntryJournalIssue,
] {
  let holdings = original.holdings()
  let count = holdings.length().to_int64()
  let mut retained = 0L
  let mut working = 0L
  for (_, evidence) in holdings {
    guard @publication.run_evidence_value_wire_usage(evidence)
      is Some((bytes, _, _)) &&
      @publication.private_evidence_record_bytes(bytes) is Some(quoted) &&
      quoted <= storage.max_record_bytes else {
      return Err(@model.Limit)
    }
    let envelope = quoted.to_int64()
    retained += envelope
    // The synchronous cipher workspace retires before the next leaf.
    working = working.max(4L * bytes.to_int64() + 2L * envelope + 512L)
  }
  match
    storage.files.reserve(rows, (retained, count), max_reservations, fund=() => {
      (storage.fund)(held + retained + working)
    }) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let mutations : Array[@publication_host.ClientJournalPhysicalMutation] = Array(
    capacity=holdings.length(),
  )
  let mut bytes = 0L
  for (holding, evidence) in holdings {
    guard seal_node_model_evidence(storage.key, evidence) is Some(body) else {
      return Err(@model.Encoding)
    }
    let extent = body.length().to_int64()
    bytes += extent
    guard files.stage(holding, body) is Ok(reference) else {
      return Err(@model.Encoding)
    }
    mutations.push({
      target: { namespace_name: model_evidence_namespace, key: holding, },
      expected_revision: None,
      body: reference,
    })
  }
  guard bytes == retained && (count == 0L || files.seal() is Ok(_)) else {
    return Err(@model.Encoding)
  }
  Ok(mutations)
}

///|
fn reserve_node_checkpoint_evidence(
  rows : @node_journal.WriteRows,
  storage : ClientNodeModelEvidenceStorage,
  amount : (Int64, Int64),
  max_reservations : Int64,
  fund~ : () -> Bool = () => true,
) -> Result[Unit, @model.ModelCallEntryJournalIssue] {
  let (bytes, count) = amount
  let quota = model_evidence_quota
  guard read_node_journal_capacity(rows, quota) is Some(usage) &&
    !usage.records_present &&
    !usage.payload_bytes_present else {
    return Err(@model.ForeignOriginal)
  }
  let used = usage.in_namespace.unwrap_or({ bytes: 0L, objects: 0L, count: 0L, })
  let capacity = (storage.remaining_capacity)()
  guard @capacity_arithmetic.journal_reservation_fits(
      (used.bytes, used.objects),
      amount,
      (capacity.bytes, capacity.objects),
    ) &&
    @capacity_arithmetic.journal_reservation_fits(
      (usage.total, 0L),
      (count, 0L),
      (max_reservations, 0L),
    ) &&
    fund() else {
    return Err(@model.Limit)
  }
  if usage.in_namespace is Some(_) {
    advance_node_delivery_namespace_usage(
      rows,
      quota,
      used.bytes,
      used.objects,
      used.count,
      used.bytes + bytes,
      used.objects + count,
      used.count + count,
    )
  } else {
    insert_node_delivery_namespace_usage(rows, quota, bytes, count, count)
  }
  advance_node_delivery_total(rows, usage.total, usage.total + count)
  Ok(())
}

///|
fn node_model_settlement_evidence_matches(
  rows : @node_journal.ReadRows,
  mutation : @publication_host.ClientJournalPhysicalMutation,
  storage : ClientNodeModelEvidenceStorage,
) -> Bool {
  rows.matches_exact(
    mutation.target.namespace_name,
    mutation.target.key,
    0L,
    mutation.body,
  ) &&
  NodeModelEvidenceFileReference::decode(
    mutation.body,
    storage.max_record_bytes,
  )
  is Some(reference) &&
  (storage.fund)(reference.bytes.to_int64()) &&
  storage.files.read(mutation.target.key, reference) is Ok(_)
}
