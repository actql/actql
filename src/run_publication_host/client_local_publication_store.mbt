///|
/// The physical Host observes these identities for the generated Publication
/// Store location while it owns the original installation. DB size is mutable.
#derive(Eq)
pub(all) struct ClientLocalPublicationStorePhysical {
  installation_root : (UInt64, UInt64)
  managed_root : (UInt64, UInt64)
  database : (UInt64, UInt64)
}

///|
/// The selected Publication Store retains the admitted installation and the
/// exact Run binding. Its physical scopes and outcomes remain Store-owned.
struct ClientLocalPublicationStoreOriginal {
  installation : ClientLocalJournalInstallationOriginal
  physical : ClientLocalPublicationStorePhysical
  namespace_id : String
  authority_cid : String
  binding : String
  clocks : ClientPublicationClockConfirmation
}

///|
pub fn ClientLocalPublicationStoreOriginal::authority(self : Self) -> String {
  self.authority_cid
}

///|
pub fn ClientLocalPublicationStoreOriginal::publication_clocks(
  self : Self,
) -> ClientPublicationClockConfirmation {
  self.clocks
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalPublicationStoreIssue {
  ForeignInstallation
  ForeignStore
  InvalidBinding
}

///|
/// Expected namespace/authority come from the existing admitted Runtime;
/// observed authority and file identities come from its actual Store open.
pub fn select_client_local_publication_store(
  installation : ClientLocalJournalInstallationOriginal,
  namespace_id : String,
  authority_cid : String,
  observed_authority_cid : String,
  physical : ClientLocalPublicationStorePhysical,
) -> Result[
  ClientLocalPublicationStoreOriginal,
  ClientLocalPublicationStoreIssue,
] {
  if physical.installation_root != installation.installation_root {
    return Err(ForeignInstallation)
  }
  if namespace_id.is_empty() ||
    authority_cid.is_empty() ||
    authority_cid != observed_authority_cid ||
    physical.managed_root == installation.installation_root ||
    physical.managed_root == installation.state_identity {
    return Err(ForeignStore)
  }
  client_publication_store_binding_body(
    namespace_id,
    authority_cid,
    physical.database.0,
    physical.database.1,
  )
  .map(binding => {
    installation,
    physical,
    namespace_id,
    authority_cid,
    binding,
    clocks: ClientPublicationClockConfirmation::new(),
  })
  .map_err(_ => InvalidBinding)
}

///|
pub fn client_local_publication_store_binding(
  original : ClientLocalPublicationStoreOriginal,
) -> String {
  original.binding
}

///|
/// Authenticate the adopted Publication Store before probing any Run row
/// there. The retained binding comes from the validated original Run.
pub fn client_local_publication_store_observes_binding(
  original : ClientLocalPublicationStoreOriginal,
  installation : ClientLocalJournalInstallationOriginal,
  namespace_id : String,
  retained_binding : String,
  observed_authority_cid : String,
  observed : ClientLocalPublicationStorePhysical,
) -> Bool {
  physical_equal(original.installation, installation) &&
  observed == original.physical &&
  observed_authority_cid == original.authority_cid &&
  namespace_id == original.namespace_id &&
  retained_binding == original.binding
}

///|
/// Check a fresh observation of the same Store against an already admitted
/// Run binding and original Request CID. The caller holds that Store's active
/// scope and independently obtains current publication authorization.
pub fn client_local_publication_store_matches_run(
  original : ClientLocalPublicationStoreOriginal,
  installation : ClientLocalJournalInstallationOriginal,
  request : @publication.PublicationContract,
  retained_request_cid : String,
  retained_binding : String,
  observed_authority_cid : String,
  observed : ClientLocalPublicationStorePhysical,
) -> Bool {
  guard @publication.project_publication_request_context(request) is Ok(request) else {
    return false
  }
  client_local_publication_store_observes_binding(
    original,
    installation,
    request.namespace_id,
    retained_binding,
    observed_authority_cid,
    observed,
  ) &&
  request.publication_request_cid == retained_request_cid &&
  request.publication_target_cid == original.authority_cid
}
