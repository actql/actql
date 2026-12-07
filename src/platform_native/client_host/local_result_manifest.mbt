///|
type NativeClientPublicationPairRead[Issue] = (
  String,
  String,
  String,
  @publication.CommittedPublicationLimits,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  Issue,
]

///|
fn NativeClientJournalLoan::manifest_read(
  self : Self,
  store : @publication_store.Store,
) -> NativeClientPublicationPairRead[
  @publication_store.NativePublicationStoreIssue,
] {
  (namespace_id, scope, definition, limits) => {
    self.lend_write(() => Err(InvalidConfiguration), write => {
      store.inspect_committed_result_manifest_in_original_read(
        write.rows.read_access(),
        namespace_id,
        scope,
        definition,
        limits,
      )
    })
  }
}

///|
/// Observe only the original Run's committed Result names. The opaque ID
/// selection supplies identity, never permission. The existing journal joins
/// its authenticated Submission and Run before this actual Store is inspected.
/// No payload, grant, new attempt, execution or saved state is issued here.
fn NativeLocalHostConnection::lookup_original_result_names_json_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  inspect : NativeClientPublicationPairRead[
    @publication_store.NativePublicationStoreIssue,
  ],
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
  requested_name~ : String? = None,
) -> Result[String?, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      original.request,
      ReadRunMaterials,
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let definition_cid = @publication.publication_contract_identity(
    original.definition,
  )
  if namespace_id.is_empty() || original.scope != authority.scope {
    return Err(ForeignRun)
  }
  // Return only the small binding. Retire the decoded Submission/Run and
  // validation scratch before reading the index and manifest below.
  let original_binding = match
    self.journal.transaction_with_reads(
      () => {
        if !authority.current_for(self.journal, original.request) {
          return Err(AuthorizationDenied)
        }
        let (_, run) = match
          self.journal.saved_run_state_locked(
            original.reference,
            original.request,
            reads~,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if @publication.publication_contract_identity(run.definition) !=
          definition_cid {
          return Err(ForeignRun)
        }
        if !authority.current_for(self.journal, original.request) {
          return Err(AuthorizationDenied)
        }
        Ok(run.publication_binding)
      },
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (store_authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let binding = match
    installed_publication_binding(namespace_id, store_authority, device, inode) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if original_binding != Some(binding) {
    return Err(ForeignRun)
  }
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 8192,
    depth: 64,
  }
  let manifest = inspect(namespace_id, authority.scope, definition_cid, limits)
  let names = match manifest {
    Ok(None) => None
    Err(issue) => return Err(PublicationObservation(issue))
    Ok(Some((index, manifest))) =>
      match requested_name {
        None =>
          match
            @publication.public_index_manifest_result_names_json(
              index, manifest, 65536, 8192, 64,
            ) {
            Ok(value) => Some(value)
            Err(issue) =>
              return Err(PublicationObservation(DeliveryIssuance(issue)))
          }
        Some(name) =>
          match
            @publication.public_index_manifest_has_original_result(
              index, manifest, name,
            ) {
            Ok(true) => Some(name)
            Ok(false) => None
            Err(issue) =>
              return Err(PublicationObservation(DeliveryIssuance(issue)))
          }
      }
  }
  if !authority.current_for(self.journal, original.request) {
    return Err(AuthorizationDenied)
  }
  Ok(names)
}
