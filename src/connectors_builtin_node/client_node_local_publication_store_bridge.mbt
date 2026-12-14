///|
fn node_local_publication_store_physical(
  words : FixedArray[Double],
) -> @publication_host.ClientLocalPublicationStorePhysical? {
  guard words.length() == 12 &&
    node_local_journal_fixed_identity(words, 0) is Some(installation_root) &&
    node_local_journal_fixed_identity(words, 4) is Some(managed_root) &&
    node_local_journal_fixed_identity(words, 8) is Some(database) else {
    return None
  }
  Some({ installation_root, managed_root, database, })
}

///|
#export_name("clientSelectNodeLocalPublicationStore")
pub fn client_select_node_local_publication_store(
  installation : ClientNodeLocalJournalInstallation,
  namespace_id : String,
  authority_cid : String,
  observed_authority_cid : String,
  words : FixedArray[Double],
) -> Result[
  @publication_host.ClientLocalPublicationStoreOriginal,
  @publication_host.ClientLocalPublicationStoreIssue,
] {
  guard node_local_publication_store_physical(words) is Some(physical) else {
    return Err(@publication_host.ForeignStore)
  }
  @publication_host.select_client_local_publication_store(
    installation.installation,
    namespace_id,
    authority_cid,
    observed_authority_cid,
    physical,
  )
}

///|
#export_name("clientNodeLocalPublicationStoreMatchesRun")
pub fn client_node_local_publication_store_matches_run(
  original : @publication_host.ClientLocalPublicationStoreOriginal,
  installation : ClientNodeLocalJournalInstallation,
  request : @publication.PublicationContract,
  retained_request_cid : String,
  retained_binding : String,
  observed_authority_cid : String,
  words : FixedArray[Double],
) -> Bool {
  guard node_local_publication_store_physical(words) is Some(physical) else {
    return false
  }
  @publication_host.client_local_publication_store_matches_run(
    original,
    installation.installation,
    request,
    retained_request_cid,
    retained_binding,
    observed_authority_cid,
    physical,
  )
}

///|
fn client_node_publication_observes_same_store(
  original : @publication_host.ClientLocalPublicationStoreOriginal,
  installation : ClientNodeLocalJournalInstallation,
  namespace_id : String,
  binding : String,
  authority_cid : String,
  words : FixedArray[Double],
) -> Bool {
  guard node_local_publication_store_physical(words) is Some(physical) else {
    return false
  }
  @publication_host.client_local_publication_store_observes_binding(
    original,
    installation.installation,
    namespace_id,
    binding,
    authority_cid,
    physical,
  )
}

///|
/// Select the existing physical holding kinds the combined Store owns.
#export_name("clientNodeAdmitsPhysicalHoldingNamespace")
pub fn client_node_admits_physical_holding_namespace(
  namespace_name : String,
) -> Bool {
  match namespace_name {
    "publication-private" | "content" | "remote-transfer" => true
    _ => false
  }
}
