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
// Select current RunRead on the original Host before the Publication Write.
// The existing fence checks the same adoption material again inside its Write.
fn NativeAtomicValuesTerminal::read_allowed(
  self : Self,
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
) -> Bool {
  let publisher = self.publisher
  guard physical_equal(host, publisher.authority.host) &&
    @host.client_request_identity_relation(request, publisher.request) ==
    @host.SameRequest else {
    return false
  }
  let authority = {
    ..publisher.authority,
    purpose: ReadRunMaterials,
    material: Some(material),
  }
  authority.current_for(host.journal, request)
}

///|
fn NativeAtomicValuesTerminal::save_locked(
  self : Self,
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  fenced_run : NativeClientRunRecord,
  result : @native_publication.NativeRunPublicationResult,
  expected : @publication.CommittedPublicationConfirmation,
  current : () -> Bool,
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
    context.namespace_id == publisher.namespace_id &&
    context.authority_scope_cid == publisher.authority.scope &&
    context.run_definition_cid ==
    @publication.publication_contract_identity(publisher.definition) &&
    context.publication_policy_cid == publisher.policy_cid &&
    context.publication_target_cid == publisher.target_cid else {
    return Err(CustodyLost)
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
