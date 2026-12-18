///|
/// Project previously admitted delivery metadata within the SDK wire limit.
pub fn client_delivery_attempt_lookup_wire(
  attempt : @publication.PublicationContract,
  record : @publication.PublicationContract?,
  receipt : @publication.PublicationContract?,
) -> String? {
  let body = (value : @publication.PublicationContract?) => {
    value.map(@publication.publication_contract_json).unwrap_or("null")
  }
  let wire = "{\"attempt\":" +
    @publication.publication_contract_json(attempt) +
    ",\"hostReleaseReceipt\":" +
    body(receipt) +
    ",\"kind\":\"found\",\"record\":" +
    body(record) +
    "}"
  if @utf8.encode(wire).length() > 8192 {
    None
  } else {
    Some(wire)
  }
}
