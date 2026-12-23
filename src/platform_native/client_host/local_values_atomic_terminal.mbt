///|
/// The original publisher and Submitted reference select one terminal write.
/// The outcome is retained only after the enclosing Journal Write returns.
struct NativeAtomicValuesTerminal {
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
  mut saved : (NativeClientSavedRunState, String)?
  mut physical_stop_confirmed : Bool
  mut returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
}

///|
pub fn NativeLocalPublisherBinding::atomic_values_terminal(
  self : Self,
  reference : NativeClientSubmissionReference,
) -> NativeAtomicValuesTerminal {
  {
    publisher: self,
    reference,
    saved: None,
    physical_stop_confirmed: false,
    returned_source_credentials: [],
  }
}

///|
fn NativeAtomicValuesTerminal::observe_source_return(
  self : Self,
  work : NativeClientRelationFileWork,
  returned : Bool,
) -> Unit {
  self.physical_stop_confirmed = returned
  if returned {
    self.returned_source_credentials = work.returned_source_credentials
  }
}

///|
pub fn NativeAtomicValuesTerminal::committed(
  self : Self,
) -> (NativeClientSavedRunState, String)? {
  self.saved
}

///|
/// Read back the durable terminal through the original publisher. Its saved
/// clock and the existing workspace bounds are used by both Local callers.
pub fn NativeAtomicValuesTerminal::observe_publication(
  self : Self,
  pending : @native_publication.NativePreparedCapturedRunPublication,
  evidence_entries : Int32,
) -> Result[
  (NativeClientSavedRunState, NativeLocalObservedRunState),
  NativeLocalObservedRunStateIssue,
]? {
  guard self.committed() is Some((saved, at)) else { return None }
  Some(
    self.publisher.authority.host
    .observe_publication_run_state(
      self.publisher,
      pending,
      at,
      evidence_entries,
      16,
      1000,
    )
    .map(observed => (saved, observed)),
  )
}

///|
// Select current RunRead on the original Host before the Publication Write.
// Inside the Write the fence reuses the material to check Submit and custody.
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
  expected : @publication.CommittedPublicationConfirmation,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  retain_row : (@host.ClientJournalPhysicalExactRow) -> Unit,
) -> Result[(NativeClientSavedRunState, String), NativeClientRunJournalIssue] {
  let publisher = self.publisher
  let journal = host.journal
  guard @publication.project_publication_request_context(
      expected.publication_request(),
    )
    is Ok(context) &&
    context.namespace_id == publisher.namespace_id &&
    context.authority_scope_cid == publisher.authority.scope &&
    context.run_definition_cid ==
    @publication.publication_contract_identity(publisher.definition) &&
    context.publication_policy_cid == publisher.policy_cid &&
    context.publication_target_cid == publisher.target_cid else {
    return Err(CustodyLost)
  }
  // The fence already selected the current Run and refused cancellation in
  // this Write. The Submitted lookup still joins its exact reference to it.
  let (original, _) = match
    journal.saved_run_state_locked(
      self.reference,
      request,
      reads=Some(operations.reads),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard fenced_run.run_observation_originals is Some(_) &&
    fenced_run.publication_binding == Some(publisher.store_binding) &&
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
    is Some(at) &&
    expected.prepare_run_state(at) is Ok((definition, manifest, wire)) &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(fenced_run.definition) else {
    return Err(CustodyLost)
  }
  let control : @publication.RunControlFacts? = if self.physical_stop_confirmed {
    guard fenced_run.work_control(true) is Some(control) else {
      return Err(CustodyLost)
    }
    Some(control)
  } else {
    None
  }
  journal
  .retain_run_state_locked(
    original,
    fenced_run,
    wire,
    Some(manifest),
    current,
    operations~,
    retain_row=Some(retain_row),
    control~,
  )
  .bind(saved => {
    let access : @credential_resource.NativeSourceReadRetirementAccess = {
      database: journal.database,
      read: operations.reads.read,
      lookup_claim: operations.lookup_claim,
      remove_exact: operations.remove_exact,
    }
    for grant in self.returned_source_credentials {
      if grant.retire_in_terminal_write(access) is Err(issue) {
        return Err(Physical(issue))
      }
    }
    Ok((saved, at))
  })
}
