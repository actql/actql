///|
pub(all) enum ClientPublicationDeliveryRecordIssue[E] {
  Read(E)
  MissingRecord
  MissingReceipt
  ChangedOriginal
  Contract(@publication.PublicationContractIssue)
  Issuance(@publication.DeliveryIssuanceIssue)
}

///|
/// Observe the record of the selected Attempt in the caller's original Read.
/// A canonical terminal head proves a result only with its immutable record
/// and, on success, the exact receipt. The point callback takes the maximum
/// body extent before copying. None represents a complete absent point.
pub fn[E] observe_client_publication_delivery_record(
  attempt : @publication.PublicationContract,
  head : ClientJournalPhysicalRow,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  read : (String, String, Int32) -> Result[ClientJournalPhysicalRow?, E],
  require_streaming_original~ : Bool = false,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract?),
  ClientPublicationDeliveryRecordIssue[E],
] {
  let attempt_cid = @publication.publication_contract_identity(attempt)
  guard head.key == attempt_cid &&
    head.revision >= 0L &&
    head.body.length() <= max_wire_bytes else {
    return Err(ChangedOriginal)
  }
  let wire = @utf8.decode(head.body) catch { _ => return Err(ChangedOriginal) }
  let record = match
    @publication.admit_publication_contract(
      "delivery_record", wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Contract(issue))
  }
  let projection = match @publication.project_delivery_record(record) {
    Ok(value) => value
    Err(issue) => return Err(Issuance(issue))
  }
  guard projection.delivery_attempt_cid == attempt_cid else {
    return Err(ChangedOriginal)
  }
  let streaming = projection.state == "streaming"
  let require_original_rows = !streaming || require_streaming_original
  if require_original_rows {
    let revision = if streaming { 0L } else { 1L }
    guard head.revision == revision &&
      wire == @publication.publication_contract_json(record) else {
      return Err(ChangedOriginal)
    }
  }
  let receipt = if projection.result_delivery_receipt_cid is Some(key) {
    let row = match
      read(
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        key,
        max_wire_bytes,
      ) {
      Err(issue) => return Err(Read(issue))
      Ok(None) => return Err(MissingReceipt)
      Ok(Some(row)) => row
    }
    guard row.key == key &&
      row.revision >= 0L &&
      row.body.length() <= max_wire_bytes else {
      return Err(ChangedOriginal)
    }
    let receipt_wire = @utf8.decode(row.body) catch {
      _ => return Err(ChangedOriginal)
    }
    let receipt = match
      @publication.admit_publication_contract(
        "result_delivery_receipt", receipt_wire, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Contract(issue))
    }
    guard @publication.publication_contract_identity(receipt) == key &&
      (
        !require_original_rows ||
        (
          row.revision == 0L &&
          receipt_wire == @publication.publication_contract_json(receipt)
        )
      ) else {
      return Err(ChangedOriginal)
    }
    match
      @publication.validate_delivery_success_evidence(attempt, receipt, record) {
      Err(issue) => return Err(Issuance(issue))
      Ok(_) => Some(receipt)
    }
  } else {
    None
  }
  if require_original_rows {
    let key = @publication.publication_contract_identity(record)
    match
      read(
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        key,
        head.body.length(),
      ) {
      Err(issue) => return Err(Read(issue))
      Ok(None) => return Err(MissingRecord)
      Ok(Some(row)) if row.key == key &&
        row.revision == 0L &&
        row.body == head.body => ()
      Ok(Some(_)) => return Err(ChangedOriginal)
    }
  }
  Ok((record, receipt))
}
