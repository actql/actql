///|
const CLIENT_LOCAL_EXECUTION_OWNER_BODY_BYTES : Int32 = 4096

///|
/// The original token and physical anchor selected by the active Node owner.
pub(all) struct ClientLocalExecutionOwnerOriginal {
  token : String
  anchor_identity : String
  anchor_device : String
  anchor_inode : String
}

///|
struct ClientLocalNodeValuesExecutionOwnerReceipt {
  key : ClientJournalPhysicalKey
  body : Bytes
  owner : ClientLocalExecutionOwnerOriginal
}

///|
fn local_execution_owner_uuid(text : String) -> Bool {
  if text.length() != 36 {
    return false
  }
  for i in 0..<36 {
    let unit = text[i].to_int()
    if i == 8 || i == 13 || i == 18 || i == 23 {
      if unit != 45 {
        return false
      }
    } else if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
fn local_execution_owner_coordinate(text : String) -> Bool {
  if text.length() < 1 || text.length() > 32 {
    return false
  }
  for unit in text {
    if unit < '0' || unit > '9' {
      return false
    }
  }
  true
}

///|
fn valid_local_execution_owner(
  owner : ClientLocalExecutionOwnerOriginal,
) -> Bool {
  local_execution_owner_uuid(owner.token) &&
  local_execution_owner_uuid(owner.anchor_identity) &&
  local_execution_owner_coordinate(owner.anchor_device) &&
  local_execution_owner_coordinate(owner.anchor_inode)
}

///|
fn local_execution_owner_record_keys() -> Array[String] {
  [
    "anchor_device", "anchor_identity", "anchor_inode", "authority_scope_cid", "namespace_id",
    "run_definition_cid", "run_key", "token", "version",
  ]
}

///|
pub fn client_local_node_values_execution_owner_point(
  request : ClientRequestIdentity,
) -> (ClientJournalPhysicalKey, Int64) {
  (
    {
      namespace_name: "client_local_execution_owners",
      key: client_request_scope_cid(request),
    },
    CLIENT_LOCAL_EXECUTION_OWNER_BODY_BYTES.to_int64(),
  )
}

///|
fn encode_node_values_execution_owner(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  owner : ClientLocalExecutionOwnerOriginal,
) -> Result[
  ClientLocalNodeValuesExecutionOwnerReceipt,
  ClientLocalOriginalCodecIssue,
] {
  guard valid_local_execution_owner(owner) &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return Err(InvalidOriginal)
  }
  let (key, _) = client_local_node_values_execution_owner_point(request)
  let fields = [
    owner.anchor_device,
    owner.anchor_identity,
    owner.anchor_inode,
    client_request_authority_scope_cid(request),
    namespace_id,
    @publication.publication_contract_identity(definition),
    key.key,
    owner.token,
    "actql-local-execution-owner-receipt/0.1",
  ]
  client_local_original_record_body(
    local_execution_owner_record_keys().mapi((i, key) => (key, fields[i])),
  ).bind(body => {
    if body.length() <= CLIENT_LOCAL_EXECUTION_OWNER_BODY_BYTES {
      Ok({ key, body, owner, })
    } else {
      Err(ConfigurationLimit)
    }
  })
}

///|
/// Select the generation-zero receipt for the same physical-start CAS. The
/// Host binds the genuine active lease and writes both rows in one transaction.
pub fn prepare_client_local_node_values_execution_owner_receipt(
  step : ClientLocalNodeValuesStartStep,
  owner : ClientLocalExecutionOwnerOriginal,
) -> Result[
  ClientLocalNodeValuesExecutionOwnerReceipt,
  ClientLocalOriginalCodecIssue,
] {
  guard step.physical else { return Err(InvalidOriginal) }
  let original = step.pending.first.original
  encode_node_values_execution_owner(
    original.request,
    original.definition,
    owner,
  )
}

///|
pub fn client_local_node_values_execution_owner_row(
  receipt : ClientLocalNodeValuesExecutionOwnerReceipt,
) -> (ClientJournalPhysicalKey, Bytes) {
  (receipt.key, receipt.body)
}

///|
/// Re-admit only the same original Run's immutable generation-zero receipt.
pub fn admit_client_local_node_values_execution_owner_receipt(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  row : ClientJournalPhysicalRow,
) -> Result[
  ClientLocalNodeValuesExecutionOwnerReceipt,
  ClientLocalOriginalCodecIssue,
] {
  let (key, bound) = client_local_node_values_execution_owner_point(request)
  guard row.revision == 0L &&
    row.key == key.key &&
    row.body.length().to_int64() <= bound &&
    client_local_original_record_fields(
      row.body,
      local_execution_owner_record_keys(),
    )
    is Ok(fields) else {
    return Err(InvalidOriginal)
  }
  let owner : ClientLocalExecutionOwnerOriginal = {
    token: fields[7],
    anchor_identity: fields[1],
    anchor_device: fields[0],
    anchor_inode: fields[2],
  }
  encode_node_values_execution_owner(request, definition, owner).bind(original => {
    if original.body == row.body {
      Ok(original)
    } else {
      Err(InvalidOriginal)
    }
  })
}

///|
/// Borrow the checked original for the existing physical exclusion observer.
pub fn client_local_node_values_execution_owner_original(
  receipt : ClientLocalNodeValuesExecutionOwnerReceipt,
) -> ClientLocalExecutionOwnerOriginal {
  receipt.owner
}
