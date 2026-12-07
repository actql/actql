///|
#derive(Eq, Debug)
pub(all) enum ClientPublicationStoreBindingIssue {
  Encoding
}

///|
/// Identity of the installed Store, independent of the original file loan.
struct ClientLocalStoreId {
  value : String
}

///|
fn client_local_store_id_from_nonce(nonce : String) -> ClientLocalStoreId {
  {
    value: "sha256:" +
    @sha.hex(@utf8.encode("actql-local-state-store\u0000" + nonce)),
  }
}

///|
struct ClientPublicationLogicalStoreBinding {
  original : String
}

///|
/// Pure existing Native physical binding bytes, not a grant or publication ACK.
/// Only the trusted Host supplies namespace/authority and actual original Store
/// file identity. Admission/current and the original Run journal remain separate.
pub fn client_publication_store_binding_body(
  namespace_id : String,
  authority : String,
  device : UInt64,
  inode : UInt64,
) -> Result[String, ClientPublicationStoreBindingIssue] {
  publication_store_binding_body([
    namespace_id,
    authority,
    device.to_string(),
    inode.to_string(),
  ])
}

///|
pub fn client_publication_logical_store_binding(
  store_id : ClientLocalStoreId,
  namespace_id : String,
  authority : String,
) -> Result[
  ClientPublicationLogicalStoreBinding,
  ClientPublicationStoreBindingIssue,
] {
  publication_store_binding_body([namespace_id, authority, store_id.value]).map(original => {
      original,
    },
  )
}

///|
/// The configured Node Store already retains an authority for its original
/// root and owner. It has no combined Journal installation id.
pub fn client_publication_configured_store_binding(
  authority : String,
) -> Result[
  ClientPublicationLogicalStoreBinding,
  ClientPublicationStoreBindingIssue,
] {
  guard valid_client_request_cid(authority) else { return Err(Encoding) }
  publication_store_binding_body(["local", authority]).map(original => {
    original,
  })
}

///|
pub fn ClientPublicationLogicalStoreBinding::wire(
  self : ClientPublicationLogicalStoreBinding,
) -> String {
  self.original
}

///|
fn publication_store_binding_body(
  fields : ArrayView[String],
) -> Result[String, ClientPublicationStoreBindingIssue] {
  try {
    let writer = @encode.writer(4096, 8, 2)
    @encode.begin_array(writer)
    for value in fields {
      @encode.string_value(writer, value)
    }
    @encode.end_array(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(Encoding)
  }
}
