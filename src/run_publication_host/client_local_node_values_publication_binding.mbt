///|
/// The publication Store selected for this original Values Definition.
struct ClientLocalNodeValuesPublicationBinding {
  definition : @publication.PublicationContract
  authority_cid : String
  body : String
}

///|
/// The Host supplies the namespace and authority of its current adopted
/// Publisher and the original publisher database's identity.
pub fn select_client_local_node_values_publication_binding(
  definition : @publication.PublicationContract,
  namespace_id : String,
  store_authority_cid : String,
  device : UInt64,
  inode : UInt64,
) -> ClientLocalNodeValuesPublicationBinding? {
  guard @publication.run_definition_namespace(definition) is Some(_) &&
    !namespace_id.is_empty() &&
    namespace_id.length() <= 128 &&
    local_run_policy_original_cid(store_authority_cid) &&
    client_publication_store_binding_body(
      namespace_id, store_authority_cid, device, inode,
    )
    is Ok(body) else {
    return None
  }
  Some({ definition, authority_cid: store_authority_cid, body, })
}

///|
/// Borrow the selected Store's authority and persisted binding together for
/// the same Run. This data supplies no physical Store custody.
pub fn client_local_node_values_publication_binding_originals(
  selected : ClientLocalNodeValuesPublicationBinding,
  definition : @publication.PublicationContract,
) -> (String, String)? {
  if physical_equal(selected.definition, definition) {
    Some((selected.authority_cid, selected.body))
  } else {
    None
  }
}
