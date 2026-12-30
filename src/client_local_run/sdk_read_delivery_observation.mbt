///|
/// Original same-Store delivery metadata, never a payload/replay permit.
priv struct LocalSDKReadDeliveryObservation {
  grant : @publication.PublicationContract
  attempt : @publication.PublicationContract
  record : @publication.PublicationContract?
  receipt : @publication.PublicationContract?
}

///|
pub(all) enum LocalSDKReadDeliveryObservationIssue[E] {
  Store(LocalSDKReadStoreIssue)
  Observation(E)
  MissingOriginal
  ChangedOriginal
  Contract(@publication.PublicationContractIssue)
  Issuance(@publication.DeliveryIssuanceIssue)
  Usage(@publication.DeliveryGrantUsageIssue)
}

///|
fn[E] sdk_delivery_stored_contract(
  kind : String,
  key : String,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  @publication.PublicationContract,
  LocalSDKReadDeliveryObservationIssue[E],
] {
  let row = match read(@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(MissingOriginal)
    Ok(Some(row)) => row
  }
  if row.key != key || row.revision < 0L || row.body.length() > 65536 {
    return Err(ChangedOriginal)
  }
  let wire = @utf8.decode(row.body) catch { _ => return Err(ChangedOriginal) }
  let contract = match
    @publication.admit_publication_contract(kind, wire, 65536, 8192, 64) {
    Ok(contract) => contract
    Err(issue) => return Err(Contract(issue))
  }
  if @publication.publication_contract_identity(contract) != key ||
    row.revision != 0L ||
    wire != @publication.publication_contract_json(contract) {
    return Err(ChangedOriginal)
  }
  Ok(contract)
}

///|
fn[E] observe_sdk_delivery_grant_use(
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  grant_cid : String,
  row : @host.ClientJournalPhysicalRow,
) -> Result[Unit, LocalSDKReadDeliveryObservationIssue[E]] {
  if row.key != grant_cid || row.revision < 0L || row.body.length() > 65536 {
    return Err(ChangedOriginal)
  }
  let usage_wire = @utf8.decode(row.body) catch {
    _ => return Err(ChangedOriginal)
  }
  let usage = match
    @publication.prepare_delivery_grant_usage_claim(
      grant,
      Some(usage_wire),
      attempt,
      65536,
      8192,
      64,
    ) {
    Ok(usage) => usage
    Err(issue) => return Err(Usage(issue))
  }
  if @publication.delivery_grant_usage_claim_is_new(usage) {
    // A proposed successor is not evidence that the original use was saved.
    return Err(MissingOriginal)
  }
  Ok(())
}

///|
fn[E] observe_sdk_delivery_continuation(
  attempt : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  (@publication.PublicationContract?, @publication.PublicationContract?),
  LocalSDKReadDeliveryObservationIssue[E],
] {
  let attempt_cid = @publication.publication_contract_identity(attempt)
  let grant_cid = @publication.publication_contract_identity(grant)
  let row = match
    read(@publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE, grant_cid, 65536) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(MissingOriginal)
    Ok(Some(row)) => row
  }
  match observe_sdk_delivery_grant_use(attempt, grant, grant_cid, row) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (record, receipt) = match
    read(
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      attempt_cid,
      65536,
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(MissingOriginal)
    Ok(Some(head)) =>
      match
        @host.observe_client_publication_delivery_record(
          attempt,
          head,
          65536,
          8192,
          64,
          read,
          require_streaming_original=true,
        ) {
        Ok((record, receipt)) => (Some(record), receipt)
        Err(Read(issue)) => return Err(Observation(issue))
        Err(MissingRecord | MissingReceipt) => return Err(MissingOriginal)
        Err(ChangedOriginal) => return Err(ChangedOriginal)
        Err(Contract(issue)) => return Err(Contract(issue))
        Err(Issuance(issue)) => return Err(Issuance(issue))
      }
  }
  let action = @publication.prepare_existing_delivery_attempt(record)
  if action == @publication.DeliveryConfirmSucceededRecord && receipt is None {
    return Err(MissingOriginal)
  }
  Ok((record, receipt))
}

///|
fn[E] sdk_delivery_lookup_wire(
  observed : LocalSDKReadDeliveryObservation,
) -> Result[String, LocalSDKReadDeliveryObservationIssue[E]] {
  match
    @host.client_delivery_attempt_lookup_wire(
      observed.attempt,
      observed.record,
      observed.receipt,
    ) {
    Some(wire) => Ok(wire)
    None => Err(Store(Preparation(Codec(CapacityExceeded))))
  }
}
