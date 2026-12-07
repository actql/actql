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
  let resolved = match
    observe_installed_committed_result(
      store,
      record,
      facts.request,
      authority.scope,
      capture,
      committed_result,
      read => operations.publication_read.with_read(store, read),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
