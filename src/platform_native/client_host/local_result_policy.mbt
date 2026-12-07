///|
/// Resolve the committed Artifact's Policy from the original installed Store,
/// then select its retained checked original. This grants no delivery and
/// mutates neither the Run's control revision nor its original custody.
fn NativeLocalHostConnection::resolve_result_policy_original_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
  committed_result~ : @publication_store.NativeCommittedResult? = None,
) -> Result[
  @publication.CapturedEffectDependencyBody,
  NativeClientRunJournalIssue,
] {
  let reads = Some(operations.reads)
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      request,
      ReadResultPolicy(facts.request.result_name),
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if facts.request.principal_id != principal ||
    facts.request.authority_scope_cid != authority.scope {
    return Err(AuthorizationDenied)
  }
  let record = match self.journal.lookup_with_reads(request, true, reads~) {
    Ok(Retained(value)) => value
    Ok(UnresolvedHistory) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  match require_installed_result_store(store, record, facts.request) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let resolved = match committed_result {
    Some(exact) => exact
    None =>
      match
        read_or_reuse_committed_result(
          store,
          facts.request.namespace_id,
          authority.scope,
          facts.request.run_definition_cid,
          facts.request.result_name,
          capture~,
          () => {
            operations.publication.read.with_read(store, read => {
              observe_committed_result_in_read(
                read,
                facts.request.namespace_id,
                authority.scope,
                facts.request.run_definition_cid,
                facts.request.result_name,
              )
            })
          },
        ).bind(require_resolved_committed_result) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  if !authority.current_for(self.journal, request) {
    return Err(AuthorizationDenied)
  }
  if !committed_result_matches_facts(resolved, facts) {
    return Err(ForeignRun)
  }
  self.journal.lookup_publication_policy_original(
    request,
    resolved.read.effective_data_policy_cid,
    authority,
    reads~,
  )
}
