///|
/// The original publisher and Submitted reference select one terminal write.
/// The outcome is retained only after the enclosing Journal Write returns.
struct NativeAtomicValuesTerminal {
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
  mut saved : (NativeClientSavedRunState, String)?
}

///|
pub fn NativeLocalPublisherBinding::atomic_values_terminal(
  self : Self,
  reference : NativeClientSubmissionReference,
) -> NativeAtomicValuesTerminal {
  { publisher: self, reference, saved: None, }
}

///|
pub fn NativeAtomicValuesTerminal::committed(
  self : Self,
) -> (NativeClientSavedRunState, String)? {
  self.saved
}

///|
fn NativeAtomicValuesTerminal::save_locked(
  self : Self,
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  fenced_run : NativeClientRunRecord,
  result : @native_publication.NativeRunPublicationResult,
  expected : @publication.CommittedPublicationConfirmation,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  operations : NativeClientJournalOperationAccess,
) -> Result[(NativeClientSavedRunState, String), NativeClientRunJournalIssue] {
  let publisher = self.publisher
  let journal = host.journal
  let (publication_request, index) = expected.request_and_index()
  guard physical_equal(host, publisher.authority.host) &&
    @host.client_request_identity_relation(request, publisher.request) ==
    @host.SameRequest &&
    @publication.project_publication_request_context(publication_request)
    is Ok(context) &&
    @publication.publication_contract_identity(index) ==
    result.public_index_entry_cid &&
    context.publication_request_cid == result.publication_request_cid &&
    publisher.authorize_request(context, {
      stage: "return_committed",
      namespace_id: context.namespace_id,
      authority_scope_cid: context.authority_scope_cid,
      run_definition_cid: context.run_definition_cid,
      publication_request_cid: context.publication_request_cid,
      public_index_entry_cid: Some(result.public_index_entry_cid),
    }) else {
    return Err(AuthorizationDenied)
  }
  let read_authority = {
    ..publisher.authority,
    purpose: ReadRunMaterials,
    material: Some(material),
  }
  let current = () => {
    read_authority.current_for(journal, request) &&
    publisher.current_in_owned_transaction()
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  let (original, run) = match
    journal.saved_run_state_locked(
      self.reference,
      request,
      reads=Some(operations.reads),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.revision == fenced_run.revision &&
    !run.cancellation_requested() &&
    run.run_observation_originals is Some(_) &&
    run.publication_binding == Some(publisher.store_binding) &&
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) &&
    expected.prepare_run_state(at) is Ok((definition, manifest, wire)) &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(run.definition) else {
    return Err(CustodyLost)
  }
  journal
  .retain_run_state_locked(
    original,
    run,
    wire,
    Some(manifest),
    current,
    operations~,
  )
  .map(saved => (saved, at))
}
